# Development notes (CP/M Plus core)

Condensed from the plan and build-steps documents of the development repository.

## Architecture
- Core id `cpm`, large (flat, `.cfw`) core on the TRX64U-MultiCore 0.4.0 host (0.3.10 for v0.3.10, 0.3.5 for v0.3.5, 0.3.0 up to v0.3.0); descriptor `cores/cpm/mono/core.toml`.
  The core app is the 0.3.0 kind: `cores/cpm/app/{desc.toml,gateware.toml,sdk.toml,lib/cpm.cc}`, linked from the SDK.
- Machine on cpu_clk 100 MHz with clock enables (`cpm_clk.v`): T80 Z80 at 4.2 / 8.4 / 16.8 MHz (T80 -> T80 paths are
  4-clock multicycle paths, `cores/cpm/cpm_timing.tcl`), pixel 25.2 MHz, SN76489 3.58 MHz, 1 MHz timer.
- Memory: 16 MB Z80 space byte-packed in DDR2 at 0x0200_0000 behind a direct-mapped write-through line cache
  (`cpm_mem.v`); boot monitor in BRAM; frame buffers at 0x0100_0000; disk staging sector at 0x01F0_0000.
- Video: upstream `text80.v` renders 640x400, `cpm_pixw.v` writes it to the host's frame buffer (scale 2 on 1080p).
- Disks: ports $B0-$BA bit-exact to upstream over the app's sector mailbox (`cpm_sd.v`; the gateware has 4 units,
  the 0.3.0 SDK serves 2: A: and B:). Register map: `cores/cpm/REGS.md`.
- Clock: ports $F0-$F8 as upstream; the app writes the C64U's wall time at start and every 3 s.
- Serial: the Kaypro SIO ports ($00, $04, $06, $E8) keep upstream's behaviour and are backed by `cpm_swift.v`, which
  drives the C64U's physical expansion port (pin timing and buffer turnaround as the host's `slot_port_c64ref.v`; the
  host releases the port lock at app start) and talks to the SwiftLink's 6551: command 0Bh, 255-byte FIFOs both ways,
  Kaypro baud code -> 6551 control (doubled rates of the 3.6864 MHz crystal; code 0Dh = 38400), TX waits while status
  bit 5 is set (DSR handshake as wired on the SwiftLink).

## Build (on the VM)
One checkout per core (other cores' work switches the branch of a shared checkout):
```
git clone -q -b cpm-core <your TRX64U-MultiCore checkout or fork at v0.4.0> ~/trx-cpm   # or: git checkout -b cpm-core v0.4.0
rsync -a <this repository>/cores/cpm/ ~/trx-cpm/cores/cpm/
cd ~/trx-cpm && python3 cores/cpm/tools/register.py && git add -A && git commit -m "cpm core"
install -m 755 cores/cpm/tools/build_ownapp.sh ~/bin/ && build_ownapp.sh cpm ~/trx-cpm
```
`build_ownapp.sh` runs `build_core.sh`, links the core's own app (`tools/sdk_core_app.sh` in the `1541u-build` docker
image) and repacks the `.cor` (`tools/pack_large_cor.sh`); output `~/trx64-artifacts/cpm-<sha>-ownapp.cor`.
If `build_core.sh` stops with "cannot remove /srv/trx64-build/app-src", remove that folder with sudo while no other
build runs. App-only changes need no new bitstream: relink and repack with the last `cpm_mono.bit`.
Benches (iverilog): `cores/cpm/sim/run_*.sh` (bash; `T80V` points at a Verilog T80, e.g. `cores/zx/gen/t80pa.v`).

## A blank 8 MB data disk (cpmtools)
```
diskdef chameleon8m
  seclen 512
  tracks 512
  sectrk 32
  blocksize 4096
  maxdir 1024
  skew 0
  boottrk 2
  os 3
end
```
`truncate -s 8M DATA.IMG && mkfs.cpm -f chameleon8m DATA.IMG && truncate -s 8M DATA.IMG`, then
`cpmcp -f chameleon8m DATA.IMG <files> 0:` (with `DISKDEFS` pointing at that file).

## Board results (2026-12-08, host 0.3.0-rc3)
- Boots upstream v0.7 `CPM3A.IMG` (BIOS v1.6); A: and B: read and write; DATE/TIME from the C64U clock (local time).
- SwiftLink-232 at $DE00 drives a Wyse-60 in native mode at 38400; WordStar 4 at 80x24 and 132x42; at 16.8 MHz the
  Wyse only lags the HDMI picture slightly.

- v0.3.0-rc3b: µPD7220 graphics (planes in DDR2 at 0x0300_0000, fetched over the machine's DDR2 port; upstream's
  layer mixing) meet timing at 100 MHz (WNS +0.077 ns); NOEL and GSXDEMO run. The Wyse-60 font option works: a second
  4 KB font RAM in text80 (`rtl/text80-font.patch`, applied as `rtl/text80_font.v`, `sim/patch_text80.sh --check`),
  loaded by the app from `WY60.FNT` through registers 0B0-0B3 and checked by read-back.

- v0.3.0 (2026-12-10): rebuilt on the 0.3.0 release (host, contract and SDK as in rc3; WNS +0.077 ns); boot, DATE, NOEL,
  the Wyse at 38400 and the Wyse-60 font checked on the board.

## Open
- Mouse ($DC-$DF from the host's mouse counters): built, not yet tested on the board (direction of Y unverified).
- 1571/1581 on the IEC port (fast serial), disks C:/D: (needs the SDK to serve more than 2 sector units).
- v0.3.5 (2026-12-20): moved to the 0.3.5 release (host shell copy regenerated: the core's boot ROM `bootrom_core_pkg.vhd`, x1 flash,
  no TRNG); new "Video system" setting and an idle raster (501x263 / 504x312, register VSTD 0B4) so the A/V port and the menu run at
  60 Hz; WNS +0.136 ns. Tested on the C64U: works, video as expected.
- v0.3.10 (2026-12-28): moved to the 0.3.10 release, app from SDK 0.9.0. The host shell copy stays the one of v0.3.5, the last release whose `host/` can carry a
  core (reasons in `cores/cpm/tools/gen_mono.py`); WNS +0.220 ns. Tested on the C64U: works.
- v0.4.0 (2026-12-30): moved to the 0.4.0 release, app from SDK 0.10.0, files for the XC7A50T (bitstream of v0.3.10) and the XC7A100T (WNS +0.148 ns, not tested on hardware). The XC7A50T runs on the C64U.
