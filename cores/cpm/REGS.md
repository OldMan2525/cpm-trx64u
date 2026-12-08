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
| 0x1B0-0x1B3 | SD.READS | 4 | R | 0 | block reads started by the Z80 |
| 0x1B4-0x1B7 | SD.WRITES | 4 | R | 0 | block writes started |
| 0x1B8 | SD.LASTCMD | 1 | R | 0 | last accepted command (1 read, 2 write) |
| 0x6000-0x6FFF | page 6 | - | RW | - | forwarded to the host's pixel layer (`px_we`, `px_re`, `px_rdata`) |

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
