# CP/M core register window (cpm_regs.v)

The window the app sees through the contract's `cw_*` (cpu_clk): `cw_addr[16:0]`, `cw_wdata[7:0]`, `cw_rdata[7:0]`, `cw_we`, `cw_re`, `cw_ack`, `cw_irq`. Bit 16 set = another window (reads 0).
Bytes at the offsets below, little endian for 16/32 bit registers; multi-byte registers are written byte by byte. Layout and mailbox as `zxn_regs.v` (rc3). Unlisted offsets read 0 and are acknowledged.
Read latency: `cw_rdata` is valid with `cw_ack`, one cpu_clk after `cw_re`.

| Offset | Name | Width | R/W | Reset | Meaning |
|---|---|---|---|---|---|
| 0x000-0x003 | IDENT.ID | 4 | R | "CPM_" (0x43 0x50 0x4D 0x5F) | core ident |
| 0x004 | IDENT.CAPS | 1 | R | 0xC0 | b6 page 6 (pixel layer), b7 RGB565 pixel layer (the host's, forwarded) |
| 0x005 | IDENT.CAPS2 | 1 | R | 0x02 | b1 BUILD is there |
| 0x006 | IDENT.CONTRACT | 1 | R | 2 | layer-2 contract version |
| 0x008-0x00B | IDENT.BUILD | 4 | R | build stamp | the `build` input (USR_ACCESS) |
| 0x00C | FEATURES.FEAT | 1 | R | 0x01 | b0 the size registers are in 512-byte sectors (`feat_reg`/`feat_sectors`) |
| 0x010 | IRQ.IRQ_EN | 1 | RW | 0 | enable mask for the cause bits |
| 0x014 | IRQ.IRQ_CAUSE | 1 | RW1C | 0 | b7 page flip done, b6 video frame start, b5 a frame is complete, b4 a block request (any ev_* the top ties in; the app polls, irq optional) |
| 0x020-0x027 | DDR_CAL | 8 | R | host | the host's DDR2 calibration (as other cores) |
| 0x0A0 | MACHINE.CTRL | 1 | RW | 0x01 | b0 machine reset hold (1 = held in reset, the app releases it), b1 halt (Freeze: the Z80 stands, video and sound run) |
| 0x0A4 | MACHINE.STATUS | 1 | R | - | b0 machine in reset, b1 held (halted), b2 any unit mounted, b3 disk transfer busy |
| 0x0A8 | SETTINGS.OPTS | 1 | RW | 0x00 | the Z80's port $94: b2:1 colour (0 white, 1 green, 2 amber), b4:3 joystick keys (0 cursor ^E^X^S^D, 1 numbers 8246, 2 IJKL, 3 off), b5 fire (0 space, 1 return), b6 chars 80-FF (0 Kaypro graphics, 1 Latin-1), b7 terminal (0 ADM-31 C128, 1 Kaypro). Reset = upstream OSD defaults |
| 0x0A9 | SETTINGS.SPEED | 1 | RW | 0 | b1:0 Z80 speed: 0 4.2 MHz, 1 8.4 MHz, 2/3 16.8 MHz (the machine's `speed`) |
| 0x0AA | SETTINGS.SWIFT_EN | 1 | RW | 1 | b0 SwiftLink engine on |
| 0x0AB | SETTINGS.SWIFT_BASE | 1 | RW | 0 | b1:0 card address: 0 $DE00 (IO1), 1 $DF00 (IO2), 2 $D700, 3 reserved |
| 0x0AC-0x0AD | FRAMES | 2 | R | - | machine 70 Hz frame counter, low 16 bits (the `frames` input) |
| 0x0B0 | FONT.CTRL | 1 | RW | 0x00 | b0 FONT_SEL: 0 the text screen uses the built-in font (reset, the default), 1 the user font RAM |
| 0x0B4 | VSTD.STD | 1 | RW | 0x01 | b0 V60: layer 2's idle raster at 60 Hz, 501 x 263 (reset), 0: 50 Hz, 504 x 312; the A/V port's standard follows it ("Video system") |
| 0x0B1 | FONT.FONT_DATA | 1 | RW | - | write: store the byte at FONT_ADDR in the user font RAM, then FONT_ADDR + 1; read: the byte at FONT_ADDR, then FONT_ADDR + 1 (wraps at 4096) |
| 0x0B2-0x0B3 | FONT.FONT_ADDR | 2 | RW | 0 | 12 bit pointer (b3:0 of 0x0B3 and 0x0B2), character * 16 + row; low byte first |
| 0x0C0 | VIDEO.FB_LATEST | 1 | R | 0 | b7 valid, b1:0 buffer of the newest complete frame |
| 0x0C1 | VIDEO.FRAME_SEQ | 1 | R | 0 | changes with every complete frame |
| 0x0C2-0x0C3 | VIDEO.FB_OVERRUNS | 2 | R | 0 | lines handed over too late |
| 0x0C4-0x0C7 | VIDEO.FB_BASE | 4 | RW | 0x01000000 | DDR2 byte address of frame buffer 0 (RGB565, 640x400, 1280 bytes a row, 512 000 bytes a buffer) |
| 0x0C8-0x0CB | VIDEO.FB_STRIDE | 4 | RW | 0x00100000 | bytes between the 4 buffers (nbuf = 4) |
| 0x0D4-0x0D7 | MEM.STAGE_BASE | 4 | RW | 0x01F00000 | DDR2 byte address of the SD staging sector (16-byte aligned); must equal 0x01000000 + `stage_off` of the app's `[sector_media]` = 0xF00000 |
| 0x0E0-0x0E6 | RTC.SEC, MIN, HOUR, DAY, MONTH, YEAR, WDAY | 1 each | RW | 0 | the time in BCD (seconds 00-59, minutes, hours 00-23, day 01-31, month 01-12, year 00-99 = 2000 + n, weekday 0-6 with 0 = Sunday): a shadow, it reaches the Z80 only with a commit |
| 0x0E7 | RTC.COMMIT | 1 | W | - | any value: the shadow becomes the clock at once, a pulse on cpu_clk: the Z80's `$F7` b7 = 1 from then on and `$F8` restarts at 0 (reads 0) |
| 0x180 + 8u | SD.MOUNT (u = 0..3) | 1 | RW | 0 | b0 unit u has an image (0x180, 0x188, 0x190, 0x198) |
| 0x184 + 8u | SD.SIZE (u = 0..3) | 4 | RW | 0 | image size in 512-byte sectors (Z80 ports $B8-$BA return the low 24 bits) |
| 0x1A0 | MBOX.STATUS | 1 | R | 0 | b0 pending, b1 write, b3:2 unit (0..3), b7:4 request tag |
| 0x1A4-0x1A7 | MBOX.LBA | 4 | R | 0 | block of the pending request |
| 0x1A8 | MBOX.DONE | 1 | W | - | answers the pending request when b7:4 equals the tag read with the status (the app writes `status & 0xF0`) |
| 0x1C0 | MOUSE.DX | 1 | W | - | host mouse counters: signed x delta (right positive); latched until the DY write |
| 0x1C1 | MOUSE.DY | 1 | W | - | signed y delta (host: down positive); the write sends the pair (dx, dy) to the Z80's mouse port, which counts y UP positive (the register inverts it: `dy_up = -dy`) |
| 0x1C2 | MOUSE.BTN | 1 | RW | 0 | b0 left, b1 right, b2 middle; a write sends the buttons alone (dx = dy = 0) |
| 0x1B0-0x1B3 | SD.READS | 4 | R | 0 | block reads started by the Z80 |
| 0x1B4-0x1B7 | SD.WRITES | 4 | R | 0 | block writes started |
| 0x1B8 | SD.LASTCMD | 1 | R | 0 | last accepted command (1 read, 2 write) |
| 0x6000-0x6FFF | page 6 | - | RW | - | forwarded to the host's pixel layer (`px_we`, `px_re`, `px_rdata`) |

## User font (Wyse-60 option, registers 0B0-0B3)

A second 4 KB font RAM sits inside text80 (`rtl/text80-font.patch`, see `rtl/NOTICE`), the same layout as the built-in `font8x16.hex`: byte `char * 16 + row`, bit 7 = the leftmost of 8 pixels, row 0 on top, 256 characters (the bit-7 graphics range 0x80-0xFF is drawn by text80 itself from the code while `Chars 80-FF` = Kaypro graphics, the font is read for 0x80-0xFF only with Latin-1).
It comes up all zero and FONT_SEL = 0 (the built-in font): nothing of any font is in the bitstream. The app loads it, as it loads a ROM: `FONT_ADDR = 0`, 4096 writes of FONT_DATA (the pointer counts up), `FONT_ADDR = 0`, 4096 reads of FONT_DATA compared with the file, and only then `FONT_CTRL = 1`.
Why the register window and not the host's ROM aperture: the app's `rom_write` goes through the C64 apertures (BASIC +0, KERNAL +0x2000, CHAR +0x4000, block-relative addresses, `cores/common/dma_win.v`), which this core leaves idle (`dma_*` / `win_*` ports are tied off in `layer2_cpm.v`); 4096 byte writes through registers need no new host-facing logic, are read back through the same path and cost a few milliseconds once.
Timing: accesses are at least two cpu_clk apart (the handshake), the store happens one clock after the write and the pointer moves then; a read returns the byte registered at the pointer. FONT_SEL is a plain register on cpu_clk (text80's clock), it is not touched by the machine reset or by `CTRL` (the setting stays as the user chose it); only a new bitstream gives 0.
The app (`Font` = Standard / Wyse-60, live) reads `WY60.FNT` (exactly 4096 bytes) from the core's roms folder (`[[rom]]` in desc.toml, optional), verifies and selects; a missing or wrong file keeps Standard with a message. `tools/mkfont.py` makes the file from a font you may use.

## Real-time clock (Z80 ports $F0-$F8, upstream's semantics)

Upstream's `cpm_mist_top.sv`: `$F0-$F6` = BCD seconds, minutes, hours, day, month, year, weekday; reading `$F0` latches the seven bytes and `$F8` (so they belong together; `$F7` is read live, the BIOS tests it before `$F0`); `$F7` = 80h once a time has arrived (bit 7 only, bits 6:0 = 0; 00h before), `$F8` = seconds since it arrived, stops at 255. BIOS v1.6 `TIME` (bios3.asm `rtcread`) requires `$F7` = exactly 80h, reads `$F0-$F2`, `$F4-$F5`, `$F3` and adds `$F8` to the seconds (it ignores the weekday). Upstream restarts the age whenever the controller's 64-bit value changes (every few seconds); here the app's COMMIT does. The age counts the 1 MHz `us_ce` (1 000 000 ticks a second, parameter `US_PER_S` of `cpm_machine` for the benches). All on cpu_clk: the registers and the machine are on one clock, no crossing. A machine reset (Z80 reset) keeps the time and the age; only a new bitstream clears them. The app commits at release and every 3 s (`cpm.rtc`).

## Mailbox protocol (app side)

1. Poll `MBOX.STATUS`; if b0 is set, read the status once (tag, unit = b3:2, write = b1), then the LBA.
2. Read request: read 512 bytes of unit `u` at `lba * 512` (zeros past the end) and write them to DDR2 `0x01000000 + stage_off` (= STAGE_BASE); then write `MBOX.DONE = status & 0xF0`.
   Write request: read the 512 bytes from the staging sector, write them to the image, then write DONE.
3. Mount: write SIZE (sectors) first, then MOUNT = 1; unmount: MOUNT = 0. A Z80 command on an unmounted unit sets the error bit of port $B5 and posts nothing.

SDK note: the rc3 `sector_media` (`SEC_UNITS_MAX 2`, `sectors.cc`: `unit = (status >> 2) & 1`, `desc_check`: 1..2 units) serves two units; this block carries four (unit in b3:2). Four-unit
service needs the app/SDK to read b3:2, otherwise only A: and B: work through `[sector_media]`.

## DDR2 map used by the core

| Region | Address | Owner |
|---|---|---|
| Frame buffers 0..3 | 0x0100_0000 + n * 0x0010_0000 (512 000 bytes used each) | cpm_pixw via the host's e_* port |
| SD staging sector | 0x01F0_0000 (512 bytes) | cpm_sd via the machine's b_* port, app via its DDR2 window |
| Z80 RAM (16 MB) | 0x0200_0000-0x02FF_FFFF | cpm_mem |
| Graphics planes (128 KB) | 0x0300_0000-0x0301_FFFF | gdc7220 / gfx_video / the word port, through cpm_gfx_mem on the machine's b_* port (see below) |

## Graphics planes (µPD7220, ports $D0-$DB) and the mouse ($DC-$DF)

Upstream keeps the four planes in SDRAM "bank 255": 16 bit words at the word address `FF0000h + 4 * EAD + plane` (EAD bits 13:0, interleaved planes), 128 KB. Here that bank is a GDC-only
region of the DDR2 at **0x0300_0000** (outside the Z80's 16 MB window, which keeps its own bank 255 as 64 KB of ordinary RAM: upstream's Z80 could poke the low bytes of the plane words
through bank 255, nothing in the BIOS, GSX or the demos does, and the BIOS keeps the RAM disk out of that bank): the word `w = 4 * EAD + plane` is at the byte address `0x0300_0000 + 2 * w`, little
endian; a group of the four plane words of one EAD is 8 bytes, a 16 byte DDR2 line holds two groups (EAD even / odd) and a display line (40 EADs) is 320 bytes = 20 lines.
Access, all through the machine's raw line port b_* behind `cpm_gfx_mem` (the host's e_* port is write only; there is no e_* read data in the contract):

| Client | Job | Rate |
|---|---|---|
| gfx_video line fetch | 20 line reads (16 B) per display line, 400 lines | 8 000 reads a frame, 560 000 a second at 70 Hz = 8.96 MB/s (none while the layer is off: `$D6` b0 = 0 or GDC display off) |
| gdc7220 drawing | one group (8 B) read, one write back, per cache miss (the GDC's one group cache hits for neighbouring dots); WDAT without read writes directly | up to ~1 MB/s of jobs, only while a figure is drawn |
| word port $D8-$DB | one 2 byte write | rare |
| cpm_sd (disks) | 32 line reads or writes per sector | rare |

One job takes about 0.4 .. 0.7 us in the bench's DDR2 model (22..52 ui_clk at 75 MHz plus the handshake), so the fetch occupies the port about a third of the time while a graphics screen is shown;
the Z80's cache misses have priority over port b_* inside cpm_mem (the CPU waits at most for the job in flight). A display line (31.7 us) has 20 jobs of ~0.6 us = 12 us: margin 2.6x.
Mixing (as upstream, `cpm_machine.v`): `show_gfx = $D6[0] & GDC display enable & in the 640x400 area`, `text_wins = $D6[1] & (text foreground | (!$D6[2] & in area)) & !($D6[3] & show_gfx & colour index != 0)`,
output = text RGB if text_wins, else the palette colour if show_gfx, else black. Palette: 16 entries of 12 bit (`$D4` index, `$D5` twice: `0000RRRR`, `GGGGBBBB`), RGB666 = each nibble doubled; the
mixed 6 bit RGB is what `cpm_pixw` writes to the frame buffers (so the host's picture shows text and graphics together).
Mouse: `mouse_port.v` (upstream) is fed by the strobe of the register block (registers 1C0-1C2 above: the app's counter sink writes dx, then dy), `$DC` b7 = a packet was seen, b2:0 middle/right/left;
the read of `$DC` latches the movement since the last read for `$DD-$DF` (12 bit signed, held at +-2047, y up positive).
