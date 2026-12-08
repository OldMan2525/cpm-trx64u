// The CP/M Plus descriptor (cores/cpm/app/lib/cpm.cc) against a model of the register block of cores/cpm/rtl/trx/cpm_regs.v (REGS.md): the start sequence (held first, staging sector announced, released last),
// two disks A: and B: mounted with their sizes in sectors, a block served to the Z80's disk model from the right unit and a block written back into the file, the SwiftLink row down to its two registers,
// and the register bits of the settings (port $94, speed). The descriptor under test is the real one.
#include <string>
#include "check.h"
#include "fakes.h"
#include "boot.h"
#include "cores.h"
#include "cpm_regs.h"
#include "ops_glue.h"
#include "engines.h"

extern const CoreDesc cpm_desc;              // cores.h lists the shared app's cores; CP/M Plus is its own app (cores/cpm/app/lib)

struct CpmIo : FakeIo {
    uint8_t last_done = 0xEE;                              // what the last DONE write carried
    void on_wr(uint32_t reg, uint8_t v) { if (reg == CPM_MBOX_DONE) { regs[CPM_MBOX_STATUS] &= (uint8_t)~1; last_done = v; } }
    void post(bool write, int unit, uint32_t lba, uint8_t tag = 0)
    {
        regs[CPM_MBOX_STATUS] = (uint8_t)(1 | (write ? 2 : 0) | ((unit & 3) << 2) | (tag & 0xF0));
        for (int i = 0; i < 4; i++) regs[CPM_MBOX_LBA + i] = (uint8_t)(lba >> (8 * i));
    }
    bool pending() const { return regs[CPM_MBOX_STATUS] & 1; }
    // the user font registers (REGS.md 0B0-0B3): FONT_ADDR is the pointer, FONT_DATA stores / returns the byte at it and counts it up
    uint8_t font[4096] = {};
    uint32_t fptr = 0;
    int corrupt_at = -1;                                   // a store at this pointer goes wrong (a read-back mismatch)
    uint8_t rd(uint32_t reg)
    {
        if (reg == CPM_FONT_DATA) { uint8_t v = font[fptr]; fptr = (fptr + 1) & 0xFFF; return v; }
        return FakeIo::rd(reg);
    }
    void wr(uint32_t reg, uint8_t v)
    {
        FakeIo::wr(reg, v);
        if (reg == CPM_FONT_DATA) { font[fptr] = (corrupt_at == (int)fptr) ? (uint8_t)(v ^ 0x10) : v; fptr = (fptr + 1) & 0xFFF; }
        if (reg == CPM_FONT_ADDR) fptr = (fptr & 0xF00) | v;
        if (reg == CPM_FONT_ADDR + 1) fptr = (fptr & 0x0FF) | ((uint32_t)(v & 0xF) << 8);
    }
};

struct CpmRig {
    CpmIo io;
    FakeFs *fs;
    CoreCtx c;
    Settings *st;
    explicit CpmRig(FakeFs *f) : fs(f)
    {
        memset(&c, 0, sizeof(c));
        c.desc = &cpm_desc;
        c.io = &io;
        c.fs = fs;
        st = new Settings(cpm_desc.settings, cpm_desc.nsettings, cpm_desc.store, fs, "", 0);
        st->load();
        c.settings = st;
        io.regs[CPM_FEAT] = 0x01;
    }
};

static std::vector<uint8_t> image(size_t sectors, uint8_t seed)
{
    std::vector<uint8_t> v(sectors * 512);
    for (size_t i = 0; i < v.size(); i++) v[i] = (uint8_t)(seed + i * 7 + (i >> 9));
    return v;
}
static uint32_t rd32(CpmIo &io, uint32_t reg) { return io.regs[reg] | io.regs[reg + 1] << 8 | io.regs[reg + 2] << 16 | (uint32_t)io.regs[reg + 3] << 24; }
static int call(CpmRig &r, const char *op)
{
    OpResult res;
    return ops_call(&r.c, op, 0, 0, &res);
}
static int mount(CpmRig &r, const char *path, int unit)
{
    OpIn in[2] = { in_str("path", path), in_int("unit", unit) };
    OpResult res;
    return ops_call(&r.c, "sectors.mount", in, 2, &res);
}

int main()
{
    // --- the start: held first, the staging sector announced, nothing mounted (no default image), released last
    {
        FakeFs fs;
        CpmRig r(&fs);
        char msg[200];
        CHECK_EQ(cpm_desc.init(&r.c, msg, sizeof(msg)), 0);
        CHECK(!r.c.notice_pending);
        CHECK_EQ(r.io.log.front().reg, CPM_CTRL);
        CHECK_EQ(r.io.log.front().v, CPM_HOLD);
        CHECK_EQ(rd32(r.io, CPM_STAGE_BASE), 0x01F00000u);                 // REGS.md MEM.STAGE_BASE = 0x01000000 + stage_off
        CHECK_EQ(r.io.regs[CPM_SD_MOUNT], 0);
        CHECK_EQ(r.io.regs[CPM_SD_MOUNT + 8], 0);
        cpm_desc.release(&r.c, msg, sizeof(msg));
        CHECK_EQ(r.io.regs[CPM_CTRL], 0);
        // the clock: released with the time committed (no board clock in the fake: 2026-01-01 00:00:00 + uptime, a Thursday = 4 with 0 = Sunday), before the machine runs
        auto commits = [&]() { int n = 0; for (const auto &w : r.io.log) n += (w.reg == CPM_RTC_COMMIT); return n; };
        CHECK_EQ(commits(), 1);
        CHECK_EQ(r.io.regs[CPM_RTC_YEAR], 0x26);
        CHECK_EQ(r.io.regs[CPM_RTC_MONTH], 0x01);
        CHECK_EQ(r.io.regs[CPM_RTC_DAY], 0x01);
        CHECK_EQ(r.io.regs[CPM_RTC_WDAY], 4);
        CHECK_EQ(r.io.regs[CPM_RTC_HOUR], 0);
        size_t ci = 0;
        for (size_t i = 0; i < r.io.log.size(); i++) if (r.io.log[i].reg == CPM_RTC_COMMIT) ci = i;
        for (size_t i = ci + 1; i < r.io.log.size(); i++) CHECK(r.io.log[i].reg != CPM_RTC_SEC);   // the commit comes after the seven bytes
        CHECK_EQ(call(r, "cpm.service"), 0);
        CHECK_EQ(commits(), 1);                                            // not again within 3 s
        r.io.advance(3100u * 1000u);
        CHECK_EQ(call(r, "cpm.service"), 0);
        CHECK_EQ(commits(), 2);
        CHECK_EQ(r.io.regs[CPM_RTC_SEC], 0x03);                            // BCD of the uptime seconds
        r.io.advance(125u * 1000u * 1000u + 0u);
        CHECK_EQ(call(r, "cpm.rtc"), 0);                                   // the op by itself: 3 + 125 s = 02:08 (BCD minutes 0x02, seconds 0x08)
        CHECK_EQ(commits(), 3);
        CHECK_EQ(r.io.regs[CPM_RTC_MIN], 0x02);
        CHECK_EQ(r.io.regs[CPM_RTC_SEC], 0x08);
    }
    // --- two disks: sizes in sectors, units 0 and 1 at the mount_reg + 8 * u; a block read from B: and a block written into A:'s file
    {
        FakeFs fs;
        fs.put("/usb0/a.img", image(4096, 3));
        fs.put("/usb0/b.img", image(1024, 8));
        CpmRig r(&fs);
        char msg[200];
        cpm_desc.init(&r.c, msg, sizeof(msg));
        r.c.started = true;
        CHECK_EQ(mount(r, "/usb0/a.img", 0), 0);
        CHECK_EQ(mount(r, "/usb0/b.img", 1), 0);
        CHECK_EQ(r.io.regs[CPM_SD_MOUNT], 1);
        CHECK_EQ(rd32(r.io, CPM_SD_MOUNT + 4), 4096u);
        CHECK_EQ(r.io.regs[CPM_SD_MOUNT + 8], 1);
        CHECK_EQ(rd32(r.io, CPM_SD_MOUNT + 8 + 4), 1024u);
        CHECK_STR(sec_name(&r.c, 0), "a.img");
        CHECK_STR(sec_name(&r.c, 1), "b.img");
        std::vector<uint8_t> wantb = image(1024, 8);
        r.io.post(false, 1, 7, 0xA0);
        CHECK_EQ(sec_service(&r.c, 16), 1);
        CHECK(!r.io.pending());
        CHECK_EQ(r.io.last_done, 0xA0);                            // the answer carries the request's tag
        CHECK(!memcmp(&r.io.ddr[CPM_W_STAGE], &wantb[7 * 512], 512));
        for (int i = 0; i < 512; i++) r.io.ddr[CPM_W_STAGE + i] = (uint8_t)(0x40 + i);
        r.io.post(true, 0, 9, 0x30);
        CHECK_EQ(sec_service(&r.c, 16), 1);
        CHECK_EQ(r.io.last_done, 0x30);
        const std::vector<uint8_t> &f = fs.files["/usb0/a.img"];
        std::vector<uint8_t> wanta = image(4096, 3);
        CHECK_EQ(f[9 * 512], 0x40);
        CHECK_EQ(f[9 * 512 + 511], (uint8_t)(0x40 + 511));
        CHECK(!memcmp(&f[8 * 512], &wanta[8 * 512], 512) && !memcmp(&f[10 * 512], &wanta[10 * 512], 512));
        CHECK(fs.files["/usb0/b.img"] == wantb);                   // B: was only read
        // the service op serves a request too
        r.io.post(false, 0, 2, 0x10);
        CHECK_EQ(call(r, "cpm.service"), 0);
        CHECK(!r.io.pending());
        // eject B:
        OpIn in = in_int("unit", 1);
        OpResult res;
        CHECK_EQ(ops_call(&r.c, "sectors.eject", &in, 1, &res), 0);
        CHECK_EQ(r.io.regs[CPM_SD_MOUNT + 8], 0);
        CHECK_EQ(r.io.regs[CPM_SD_MOUNT], 1);
    }
    // --- the SwiftLink row: Off / $DE00 / $DF00 / $D700 -> SWIFT_EN and SWIFT_BASE (REGS.md: base 0 $DE00, 1 $DF00, 2 $D700)
    {
        FakeFs fs;
        CpmRig r(&fs);
        static const int want_en[4] = { 0, 1, 1, 1 }, want_base[4] = { 0, 0, 1, 2 };
        for (int v = 0; v < 4; v++) {
            OpIn in = in_int("value", v);
            OpResult res;
            CHECK_EQ(ops_call(&r.c, "cpm.set_swift", &in, 1, &res), 0);
            CHECK_EQ(r.io.regs[CPM_SWIFT_EN], want_en[v]);
            CHECK_EQ(r.io.regs[CPM_SWIFT_BASE], want_base[v]);
        }
        const Setting &sw = cpm_desc.settings[6];
        CHECK_STR(sw.key, "SwiftLink");
        CHECK_STR(sw.values[sw.def], "$DE00");                     // the register's reset value: on at $DE00
    }
    // --- the settings are register bits (REGS.md SETTINGS.OPTS / SPEED): the defaults are the register's reset value 0, the bits sit where the Z80's port $94 reads them
    {
        const Setting *s = cpm_desc.settings;
        struct Row { const char *key; int n; int reg; int shift; int mask; };
        static const Row rows[6] = {
            { "Screen colour", 3, CPM_OPTS, 1, 3 }, { "Chars 80-FF", 2, CPM_OPTS, 6, 1 }, { "Terminal", 2, CPM_OPTS, 7, 1 },
            { "Joystick keys", 4, CPM_OPTS, 3, 3 }, { "Joystick fire", 2, CPM_OPTS, 5, 1 }, { "CPU speed", 3, CPM_SPEED, 0, 3 },
        };
        for (int i = 0; i < 6; i++) {
            CHECK_STR(s[i].key, rows[i].key);
            CHECK_EQ(s[i].nvalues, rows[i].n);
            CHECK_EQ(s[i].def, 0);
            CHECK(s[i].bind && !s[i].apply);
            CHECK_EQ(s[i].bind->reg, rows[i].reg);
            CHECK_EQ(s[i].bind->shift, rows[i].shift);
            CHECK_EQ(s[i].bind->mask, rows[i].mask);
            CHECK_EQ(s[i].when, WHEN_LIVE);
        }
        CHECK_STR(s[0].values[2], "Amber");
        CHECK_STR(s[5].values[2], "16.8 MHz");
    }
    // --- the user font (Wyse-60): Standard / Wyse-60 -> FONT_CTRL; the file WY60.FNT (4096 bytes) goes through FONT_ADDR / FONT_DATA, is read back and only then selected
    {
        const Setting &fs_ = cpm_desc.settings[7];
        CHECK_STR(fs_.key, "Font");
        CHECK_EQ(fs_.nvalues, 2);
        CHECK_EQ(fs_.def, 0);                                      // the built-in font is the default
        CHECK_STR(fs_.values[0], "Standard");
        CHECK_STR(fs_.values[1], "Wyse-60");
        CHECK_EQ(cpm_desc.nroms, 1);
        CHECK(!cpm_desc.roms[0].required);                         // optional: the core starts without it
        CHECK_STR(cpm_desc.roms[0].names[0], "WY60.FNT");
        CHECK_EQ(cpm_desc.roms[0].sizes[0], 4096u);
        std::vector<uint8_t> fnt(4096);
        for (size_t i = 0; i < fnt.size(); i++) fnt[i] = (uint8_t)(i * 29 + (i >> 4) + 3);
        auto setfont = [&](CpmRig &r, int v, OpResult &res) { OpIn in = in_int("value", v); return ops_call(&r.c, "cpm.set_font", &in, 1, &res); };
        {   // no file: Standard stays, a clear message, the row goes back to Standard
            FakeFs fs;
            CpmRig r(&fs);
            OpResult res;
            r.st->set(7, 1);
            CHECK(setfont(r, 1, res) != OPE_OK);
            CHECK_EQ(r.io.regs[CPM_FONT_CTRL], 0);
            CHECK(r.c.notice_pending);
            CHECK(strstr(r.c.notice, "WY60.FNT") != 0);
            CHECK_EQ(r.st->value(7), 0);
        }
        {   // a file of the wrong size
            FakeFs fs;
            fs.put("/usb0/roms/cpm/WY60.FNT", std::vector<uint8_t>(2048, 0x55));
            CpmRig r(&fs);
            OpResult res;
            CHECK(setfont(r, 1, res) != OPE_OK);
            CHECK_EQ(r.io.regs[CPM_FONT_CTRL], 0);
            CHECK(r.c.notice_pending);
            printf("wrong size: %s\n", r.c.notice);
        }
        {   // the file is there: loaded, read back, selected; then Standard again
            FakeFs fs;
            fs.put("/usb0/roms/cpm/WY60.FNT", fnt);
            CpmRig r(&fs);
            OpResult res;
            CHECK_EQ(setfont(r, 1, res), OPE_OK);
            CHECK(!r.c.notice_pending);
            CHECK(memcmp(r.io.font, fnt.data(), 4096) == 0);
            CHECK_EQ(r.io.regs[CPM_FONT_CTRL], 1);
            // FONT_SEL is written last: after the last data write
            int last_data = -1, sel = -1;
            for (size_t i = 0; i < r.io.log.size(); i++) { if (r.io.log[i].reg == CPM_FONT_DATA) last_data = (int)i; if (r.io.log[i].reg == CPM_FONT_CTRL && r.io.log[i].v == 1) sel = (int)i; }
            CHECK(sel > last_data && last_data >= 0);
            CHECK_EQ(setfont(r, 0, res), OPE_OK);
            CHECK_EQ(r.io.regs[CPM_FONT_CTRL], 0);
        }
        {   // the read-back differs: not selected, the message says where
            FakeFs fs;
            fs.put("/usb0/roms/cpm/WY60.FNT", fnt);
            CpmRig r(&fs);
            r.io.corrupt_at = 0x123;
            OpResult res;
            CHECK(setfont(r, 1, res) != OPE_OK);
            CHECK_EQ(r.io.regs[CPM_FONT_CTRL], 0);
            CHECK(strstr(r.c.notice, "read-back differs") != 0 && strstr(r.c.notice, "+123") != 0);
        }
        {   // the [[rom]] put at the start: a good file is loaded (not selected), a bad one is only told and never stops the start
            FakeFs fs;
            CpmRig r(&fs);
            OpResult res;
            OpIn in = in_blob("data", fnt.data(), 4096);
            CHECK_EQ(ops_call(&r.c, "cpm.put_font", &in, 1, &res), OPE_OK);
            CHECK(memcmp(r.io.font, fnt.data(), 4096) == 0);
            CHECK_EQ(r.io.regs[CPM_FONT_CTRL], 0);
            CHECK(!r.c.notice_pending);
            OpIn bad = in_blob("data", fnt.data(), 100);
            CHECK_EQ(ops_call(&r.c, "cpm.put_font", &bad, 1, &res), OPE_OK);
            CHECK(r.c.notice_pending);
        }
    }
    printf("test_cpm: ok\n");
    return 0;
}
