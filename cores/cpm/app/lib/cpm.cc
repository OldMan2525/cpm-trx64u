// The CP/M Plus descriptor: no required ROM (one optional file, the user font WY60.FNT) - the boot monitor is in the core's source and CP/M Plus is on the disk image the user mounts (the upstream release CPM3A.IMG boots unchanged). The images are plain files
// (block n at byte n x 512) chosen in the file browser; the disks A: and B: are served block by block through the sector mailbox (sectors.h) and every block the Z80 writes goes straight back into the file.
// The register block is cores/cpm/rtl/trx/cpm_regs.v; the picture is the core's own frame writer into the DDR2 (640 x 400, four buffers) which the host's pixel layer shows. The settings of the port $94 and the
// CPU speed are register bits (desc.toml reg_bind); only the SwiftLink row needs code (two registers).
#include "hk_defaults.h"
#include "memops.h"
#include "boot.h"
#include "engines.h"
#include "cpm_regs.h"
#include "cores.h"
#include "sectors.h"
#include "mousesink.h"
#include "romfind.h"
#include "corefolder.h"
#include "settings.h"
#include "picture.h"
#include <stdio.h>
#include <string.h>

// ---- settings ----------------------------------------------------------------------------------------------------------------
static const char *const colour_names[] = { "White", "Green", "Amber" };
static const char *const chars_names[]  = { "Kaypro graphics", "Latin-1" };
static const char *const term_names[]   = { "ADM-31 (C128)", "Kaypro" };
static const char *const joyk_names[]   = { "Cursor ^E^X^S^D", "Numbers 8 2 4 6", "I J K L", "Off" };
static const char *const fire_names[]   = { "Space", "Return" };
static const char *const speed_names[]  = { "4.2 MHz", "8.4 MHz", "16.8 MHz" };
static const char *const font_names[]   = { "Standard", "Wyse-60" };
static const char *const swift_names[]  = { "Off", "$DE00", "$DF00", "$D700" };
static const char *const video_names[]  = { "NTSC 60 Hz", "PAL 50 Hz" };

// The SwiftLink card: value 0 switches the engine off, 1..3 switch it on at $DE00 (IO1), $DF00 (IO2) or $D700 (SWIFT_BASE 0..2)
static int op_swift(CoreCtx *c, const OpArgs &a, OpOut &)
{
    int v = a.i(0);
    c->io->wr(CPM_SWIFT_BASE, (uint8_t)(v ? v - 1 : 0));
    c->io->wr(CPM_SWIFT_EN, (uint8_t)(v ? 1 : 0));
    return OPE_OK;
}
static const ArgSpec swift_arg[] = { ARG_INT("value", 0, 3) };

// ---- the user font (Wyse-60) ------------------------------------------------------------------------------------------------
// WY60.FNT, supplied by the user like a ROM (nothing of it is in the core): exactly 4096 bytes, 256 characters x 16 rows, bit 7 = the leftmost pixel, row 0 on top, the layout of the
// built-in font. It goes through the register window (FONT_ADDR, then 4096 writes of FONT_DATA, the pointer counts up), is read back through FONT_DATA and compared, and only then
// FONT_SEL is set. The [[rom]] entry has the file put at the start of the core when it is on the stick (a failure there is only told: the font is optional, it must not hold the boot);
// the setting "Font" = "Wyse-60" reads the file again and puts it (so a file copied to the stick later works), and on any failure keeps Standard and tells why.
#define FONT_BYTES 4096u
static uint8_t font_buf[FONT_BYTES], font_back[FONT_BYTES];
static void font_tell(CoreCtx *c, const char *msg)
{
    printf("[core] %s\n", msg);
    snprintf(c->notice, sizeof(c->notice), "%s", msg);
    c->notice_pending = true;
}
// put the 4096 bytes of font_buf into the font RAM and read them back; true when they came back unchanged
static bool font_put(CoreCtx *c, char *msg, int n)
{
    c->io->wr(CPM_FONT_ADDR, 0);
    c->io->wr(CPM_FONT_ADDR + 1, 0);
    for (uint32_t i = 0; i < FONT_BYTES; i++) c->io->wr(CPM_FONT_DATA, font_buf[i]);
    c->io->wr(CPM_FONT_ADDR, 0);
    c->io->wr(CPM_FONT_ADDR + 1, 0);
    for (uint32_t i = 0; i < FONT_BYTES; i++) font_back[i] = c->io->rd(CPM_FONT_DATA);
    if (memcmp(font_back, font_buf, FONT_BYTES) != 0) {
        uint32_t first = 0, nd = 0;
        for (uint32_t i = 0; i < FONT_BYTES; i++)
            if (font_back[i] != font_buf[i]) { if (!nd) first = i; nd++; }
        snprintf(msg, n, "Wyse-60 font: read-back differs, %u of %u bytes, first at +%03X (got %02X want %02X)", (unsigned)nd, FONT_BYTES, (unsigned)first, font_back[first], font_buf[first]);
        return false;
    }
    return true;
}
// find WY60.FNT as the ROM manager does (the core's own roms folder, else the roots), read it and put it; msg says what is wrong
static bool font_load(CoreCtx *c, char *msg, int n)
{
    const CoreDesc *d = c->desc;
    RomResult res[ROMS_MAX];
    char sum[400], own[96], old[96];
    const char *own_dir = rom_own_dir(c->cor_path, own, sizeof(own)) ? own : 0;
    const char *first = c->board ? c->board->rom_dir : 0;
    if (own_dir) rom_import(c->fs, d->folder, d->roms, d->nroms, own_dir, first, corefolder_old_roms(c->cor_path, old, sizeof(old)) ? old : 0);
    rom_scan(c->fs, d->folder, d->roms, d->nroms, res, sum, sizeof(sum), first, own_dir);
    const RomResult &r = res[0];
    if (r.status != ROM_FOUND) {
        if (r.why[0]) snprintf(msg, n, "%s", r.why);
        else snprintf(msg, n, "Wyse-60 font: WY60.FNT not found (4096 bytes, in the core's roms folder); keeping Standard");
        return false;
    }
    if (r.hit.size != FONT_BYTES || !rom_read(c->fs, &r.hit, font_buf)) {
        snprintf(msg, n, "Wyse-60 font: cannot read %s/%s (%u bytes, need %u); keeping Standard", r.hit.dir, r.hit.name, (unsigned)r.hit.size, FONT_BYTES);
        return false;
    }
    return font_put(c, msg, n);
}
// the setting: 0 Standard, 1 Wyse-60
static int op_font(CoreCtx *c, const OpArgs &a, OpOut &o)
{
    if (a.i(0) == 0) {
        c->io->wr(CPM_FONT_CTRL, 0);
        return OPE_OK;
    }
    char msg[200];
    if (!font_load(c, msg, sizeof(msg))) {
        c->io->wr(CPM_FONT_CTRL, 0);                           // Standard stays
        int i = c->settings ? c->settings->find("Font") : -1;
        if (i >= 0) c->settings->set(i, 0);                    // and the row shows it
        font_tell(c, msg);
        snprintf(o.msg, o.msglen, "%s", msg);
        return OPE_FAILED;
    }
    c->io->wr(CPM_FONT_CTRL, 1);
    return OPE_OK;
}
static const ArgSpec font_arg[] = { ARG_INT("value", 0, 1) };

// Video system: the HDMI picture's family (picture_set_system; no C64_VIDEOFORMAT write, which would move sys_clk, the HDMI synthesizer's reference) and
// layer 2's idle raster (VSTD), which the A/V port follows
static int op_video(CoreCtx *c, const OpArgs &a, OpOut &)
{
    picture_set_system(c, a.i(0) ? VID_SYS_PAL50 : VID_SYS_NTSC60);
    c->io->wr(CPM_VSTD, a.i(0) ? 0 : 1);                       // layer 2's idle raster: the A/V port's 50 / 60 Hz
    return OPE_OK;
}
static const ArgSpec video_arg[] = { ARG_INT("value", 0, 1) };
// the [[rom]] put at the start: the bytes are already read by the base; a bad file is only told
static int op_put_font(CoreCtx *c, const OpArgs &a, OpOut &)
{
    char msg[200];
    if (a.len(0) != FONT_BYTES) {
        snprintf(msg, sizeof(msg), "Wyse-60 font: WY60.FNT has %u bytes, need %u; keeping Standard", (unsigned)a.len(0), FONT_BYTES);
        font_tell(c, msg);
    } else {
        memcpy(font_buf, a.p(0), FONT_BYTES);
        if (!font_put(c, msg, sizeof(msg))) font_tell(c, msg);
    }
    return OPE_OK;
}
static const ArgSpec rom_arg[] = { ARG_BLOB("data") };
static const RomSpec roms[1] = {
    { "Wyse-60 font (optional)", { "WY60.FNT", 0 }, { FONT_BYTES, 0 }, false, 0, "cpm.put_font" },
};

static const RegBind b_colour = { CPM_OPTS, 1, 3, 0 }, b_chars = { CPM_OPTS, 6, 1, 0 }, b_term = { CPM_OPTS, 7, 1, 0 }, b_joyk = { CPM_OPTS, 3, 3, 0 }, b_fire = { CPM_OPTS, 5, 1, 0 };
static const RegBind b_speed = { CPM_SPEED, 0, 3, 0 };

// every bit of the port $94 and the speed are read live by the gateware (cpm_machine.v), the SwiftLink engine re-programs the card when the base changes: all rows are live
static const Setting settings[9] = {
    { "Screen colour", colour_names, 3, 0, WHEN_LIVE, 0, &b_colour, 0, 0, 0, 0, "Colour" },
    { "Chars 80-FF",   chars_names,  2, 0, WHEN_LIVE, 0, &b_chars },
    { "Terminal",      term_names,   2, 0, WHEN_LIVE, 0, &b_term },
    { "Joystick keys", joyk_names,   4, 0, WHEN_LIVE, 0, &b_joyk, 0, "input" },
    { "Joystick fire", fire_names,   2, 0, WHEN_LIVE, 0, &b_fire, 0, "input" },
    { "CPU speed",     speed_names,  3, 0, WHEN_LIVE, 0, &b_speed },
    { "SwiftLink",     swift_names,  4, 1, WHEN_LIVE, "cpm.set_swift" },
    { "Font",          font_names,   2, 0, WHEN_LIVE, "cpm.set_font" },
    { "Video system",  video_names,  2, 0, WHEN_LIVE, "cpm.set_video" },   // the HDMI picture's 50 / 60 Hz family (desc.toml)
};

// ---- real-time clock ---------------------------------------------------------------------------------------------------------
// The Z80's ports $F0-$F8 (the BIOS's TIME): the board's wall clock in BCD, committed to the gateware, which counts the seconds since (REGS.md RTC). Called when the core is released
// and then every RTC_PERIOD_MS from the service. Without a board clock (wall_time false) the fixed date of the other cores (2026-01-01) plus the uptime, as amiga.cc rtc_load.
// Weekday 0 = Sunday (the PCF2123 of the original keeps a free 0-6 numbering, upstream's BIOS does not read the register).
#define RTC_PERIOD_MS 3000u
static uint8_t rtc_bcd(unsigned v) { return (uint8_t)(((v / 10) << 4) | (v % 10)); }
static uint8_t rtc_dow(unsigned y, unsigned m, unsigned d)                  // 0 = Sunday
{
    static const uint8_t mt[12] = { 0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4 };
    unsigned yy = m < 3 ? y - 1 : y;
    return (uint8_t)((yy + yy / 4 - yy / 100 + yy / 400 + mt[m - 1] + d) % 7);
}
static uint32_t rtc_last_ms;
static bool rtc_done;
static void rtc_load(CoreCtx *c)
{
    uint8_t t[6];                                  // year 0-99, month, day, hour, minute, second
    if (!c->io->wall_time(t)) {
        uint32_t s = c->io->now_ms() / 1000;
        t[0] = 26; t[1] = 1; t[2] = 1; t[3] = (uint8_t)((s / 3600) % 24); t[4] = (uint8_t)((s / 60) % 60); t[5] = (uint8_t)(s % 60);
    }
    unsigned y = t[0] % 100, m = (t[1] >= 1 && t[1] <= 12) ? t[1] : 1, d = (t[2] >= 1 && t[2] <= 31) ? t[2] : 1;
    c->io->wr(CPM_RTC_SEC,   rtc_bcd(t[5] % 60));
    c->io->wr(CPM_RTC_MIN,   rtc_bcd(t[4] % 60));
    c->io->wr(CPM_RTC_HOUR,  rtc_bcd(t[3] % 24));
    c->io->wr(CPM_RTC_DAY,   rtc_bcd(d));
    c->io->wr(CPM_RTC_MONTH, rtc_bcd(m));
    c->io->wr(CPM_RTC_YEAR,  rtc_bcd(y));
    c->io->wr(CPM_RTC_WDAY,  rtc_dow(2000u + y, m, d));
    c->io->wr(CPM_RTC_COMMIT, 1);
    rtc_last_ms = c->io->now_ms();
    rtc_done = true;
}
static int op_rtc(CoreCtx *c, const OpArgs &, OpOut &)
{
    rtc_load(c);
    return OPE_OK;
}

// ---- control -----------------------------------------------------------------------------------------------------------------
static int cpm_init(CoreCtx *c, char *, int)
{
    engines_before_hold(c);                       // what the Z80 wrote to the disks is in the files before the machine starts over
    c->io->wr(CPM_CTRL, CPM_HOLD);
    c->io->mode_reset(true);
    for (int i = 0; i < 4; i++) {                 // the staging sector (REGS.md MEM.STAGE_BASE; its reset value already)
        c->io->wr(CPM_STAGE_BASE + i, (uint8_t)((0x01000000u + CPM_W_STAGE) >> (8 * i)));
    }
    engines_after_hold(c);
    return 0;
}

static int cpm_release(CoreCtx *c, char *, int)
{
    rtc_load(c);
    c->io->wr(CPM_CTRL, 0);
    c->io->mode_reset(false);
    return 0;
}

// The service: the sector mailbox (a disk is read block after block, so a pass that served any asks to be called again at once) and the idle sync of a written image.
static int op_service(CoreCtx *c, const OpArgs &, OpOut &o)
{
    engines_of(c);
    if (sec_service(c, 16)) {
        o.more = true;
    }
    sec_idle(c);
    if (!rtc_done || c->io->now_ms() - rtc_last_ms >= RTC_PERIOD_MS) {
        rtc_load(c);
    }
    mouse_sink_pace(c);                           // the USB mouse: at most one counter pair per interval into registers 1C0-1C2
    return OPE_OK;
}

// Choose an image for A: and start over with it.
static int op_mount_reset(CoreCtx *c, const OpArgs &a, OpOut &o)
{
    if (sec_mount(c, 0, a.s(0), o.msg, o.msglen)) {
        return OPE_FAILED;
    }
    return boot_cold_reset(c, o.msg, o.msglen) ? OPE_FAILED : OPE_OK;
}
static const ArgSpec mount_args[] = { ARG_PATH("path") };

static const SectorMediaSpec sd_card = {
    "DSK", 2, CPM_SD_MOUNT, 8, CPM_FEAT, 0x01, CPM_MBOX_STATUS, CPM_MBOX_LBA, CPM_MBOX_DONE, CPM_W_STAGE, 1000, 0xF0,
};

static const MouseSinkSpec mouse = { CPM_MOUSE_DX, CPM_MOUSE_DY, CPM_MOUSE_BTN, 4000, 127, 2, MOUSE_COUNTERS };

static const OpBind unit0[] = { B_INT("unit", 0) }, unit1[] = { B_INT("unit", 1) };
static const OpBind mnt_reset[] = { B_FILE("path") };
static const OpBind mnt_a[] = { B_FILE("path"), B_INT("unit", 0) }, mnt_b[] = { B_FILE("path"), B_INT("unit", 1) };

static const Task tasks[] = {
    { "Reset",         "machine.cold_reset", 0,     0, true },
    { "Eject Disk A:", "sectors.eject",      unit0, 1, false },
    { "Eject Disk B:", "sectors.eject",      unit1, 1, false },
};

static const FileAction img_actions[] = {
    { "Mount in Disk A: and reset", "cpm.mount_reset", mnt_reset, 1, true },
    { "Mount in Disk A:",           "sectors.mount",   mnt_a,     2, false },
    { "Mount in Disk B:",           "sectors.mount",   mnt_b,     2, false },
};
// B: also takes the foreign formats (the BIOS picks the format from the size; SETFMT overrides) as file types with one action, Mount in
// Disk B:: the slot's Mount browser offers only files that have it. A CP/M data disk has nothing to run, so T206 is waived for them in tests/test_desc.cc
static const FileAction b_actions[] = {
    { "Mount in Disk B:",           "sectors.mount",   mnt_b,     2, false },
};
static const FileType filetypes[] = {
    { ".img", img_actions, 3 },
    { ".dsk", b_actions, 1 },
    { ".cpm", b_actions, 1 },
    { ".d64", b_actions, 1 },
    { ".d71", b_actions, 1 },
    { ".d81", b_actions, 1 },
    { ".po", b_actions, 1 },
};

static const MediaSlot media[] = {
    { "Disk A:", "cpm.a.image", "sectors.eject", unit0, 1, 0, ".img", "Mount in Disk A:", 0, 0 },
    { "Disk B:", "cpm.b.image", "sectors.eject", unit1, 1, 0, ".img,.dsk,.cpm,.d64,.d71,.d81,.po", "Mount in Disk B:", 0, 0 },
};

static void cpm_register(OpRegistry &r)
{
    r.contributor("cpm");
    r.add_op("cpm.set_swift", swift_arg, 1, op_swift);
    r.add_op("cpm.set_font", font_arg, 1, op_font);
    r.add_op("cpm.set_video", video_arg, 1, op_video);
    r.add_op("cpm.put_font", rom_arg, 1, op_put_font);
    r.add_op("cpm.mount_reset", mount_args, 1, op_mount_reset);
    r.add_op("cpm.service", 0, 0, op_service);
    r.add_op("cpm.rtc", 0, 0, op_rtc);
    r.add_state("cpm.a.image", sec_state<0>);
    r.add_state("cpm.b.image", sec_state<1>);
}

// Disks and a mouse: no floppy, no tape, no cartridge: a library of another machine's media is refused here.
static const char *const caps[] = { "sdcard", "mouse" };

extern const CoreDesc cpm_desc;
const CoreDesc cpm_desc = {
    { 'C', 'P', 'M', '_' },
    "CP/M Plus",
    "CP/M Plus",
    "CPM",
    "cpm",
    "CP/M Plus Settings",
    1,
    roms, 1,
    settings, 9,
    tasks, 3,
    filetypes, 7,
    media, 2,
    // 640 x 400 at scale 2 is 1280 x 800, centred on 1920 x 1080: x0 320, y0 140; four buffers 1 MiB apart in the DDR2 window
    { 640, 400, 2, 320, 140, 0x01000000u + CPM_W_FB, 0x100000u, 4, CPM_FB_LATEST, CPM_FRAME_SEQ, CPM_FB_BASE, CPM_FB_STRIDE },
    { CPM_STATUS, CPM_ST_HELD, 200 },
    cpm_init, cpm_release, 0, 20,
    "cpm.service", 2, false,
    0, 0,
    cpm_register,
    caps, 2,
    false,
    false, 0, 0, 0, 0,
    &sd_card, &mouse, 0,
    0, 0, 0, 0, 0, 0, 0,                       // type_script, run_prg, cold_ram_bytes, cold_start, id_feat_reg, id_feat_mask, id_feat_val
    0, 0, 0, 0, 0,                             // menu_rec, menu_rec_n, core_id, report_regs, n
    0, false, 0, 0, false,                     // rawkeys, own_volume, pad, live_ms, menu_first
    0, 0, 0,                                   // media_flush, media_pending, mount_slots
    &hk_typing,                                // the default hotkey map (hk_defaults.h)
};
