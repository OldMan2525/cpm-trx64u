# CP/M Plus core for TRX64U-MultiCore

CP/M Plus 3.0 on the Commodore 64 Ultimate: a Z80 at 4.2, 8.4 or 16.8 MHz with 16 MB of banked RAM, an 80x25 screen,
SN76489 sound, disk images, the C64U's clock, and a **SwiftLink-232 on the C64U's real cartridge port** for a serial terminal.
It is a port of [cpm-chameleon64](https://github.com/omnicron-c64/cpm-chameleon64) (v0.7) by omnicron-c64 to the
[TRX64U-MultiCore](https://github.com/jondalar/TRX64U-MultiCore) host. It is a large (flat, `.cfw`) core: host and core
are one bitstream. Credits: [CREDITS.md](CREDITS.md).

Status: experimental, core id `cpm`. On a C64 Ultimate with the 0.3.0-rc3 host, CP/M 3 boots the upstream v0.7 system
disk unchanged; disks A: and B:, DATE/TIME from the C64U clock, and a Wyse-60 in native mode at 38400 baud on a physical
SwiftLink-232 work (WordStar 4 at 80x24 and 132x42). Not yet: the µPD7220 graphics (GSX, NOEL) and mouse (in progress),
1571/1581 drives on the IEC port, disks C: and D:.

## Install
Download `cpm.cor` from the [latest release](../../releases/latest/download/cpm.cor) and put it in the cores folder of the host.

## What you must supply
The CP/M system disk is not included here. Download `CPM3A.IMG` (8 MB) from the upstream
[v0.7 release](https://github.com/omnicron-c64/cpm-chameleon64/releases/tag/v0.7) and put it on the stick. Older images
(BIOS before v1.6) boot, but have no serial device.

## Use
1. Start **CP/M Plus**, open the core menu and mount `CPM3A.IMG` in **Disk A:** (`Mount in Disk A: and reset` boots it).
2. At the boot monitor type `B`. The `A>` prompt appears.
3. **Disk B:** takes `.img` and the foreign formats `.dsk` `.cpm` `.d64` `.d71` `.d81` `.po`: the BIOS picks the format
   from the image size (Kaypro, C128 CP/M `.d64/.d71/.d81`, Apple `.dsk/.po`, ...); `SETFMT` overrides it.
   A blank 8 MB data disk in the native format can be made with cpmtools (`diskdef` in `docs/DEVELOPMENT.md`).
4. **Menu settings:** colour (white, green, amber), terminal (ADM-31 or Kaypro), characters 80-FF (Kaypro graphics or
   Latin-1), joystick keys, CPU speed, SwiftLink address.
5. **SwiftLink-232** (set the address in the menu: $DE00, $DF00 or $D700; default $DE00). The BIOS device is `SIO`:
   - `DEVICE SIO[7200]` gives **38400** baud (CP/M 3 has no 38400 code: its 7200 code is mapped to 38400),
     `DEVICE SIO[19200]` gives 19200, the other CP/M rates as they are;
   - then `DEVICE CONOUT:=SIO` (output on the terminal), `DEVICE CONOUT:=CRT,SIO` (both screens) or
     `DEVICE CONSOLE=SIO` (input and output on the terminal).
   - Flow control: the core waits while the SwiftLink's DSR handshake line says busy (status bit 5).
   - Wait a second after a reset before redirecting: output is dropped until the card has been found.
   - Full-screen programs need the terminal installed in their own setup (`WSCHANGE` for WordStar, `TINST` for Turbo
     Pascal). A Wyse-60 in native mode needs "received CR" off (`ESC e 4`; `ESC e 5` turns it back on).
6. `DATE` shows the C64U's date and time.

## Build
This repository is an overlay of a TRX64U-MultiCore **v0.3.0-rc3** tree (`cores/cpm/...`). Copy it over a checkout of that
tag on a new branch, register the core (`python3 cores/cpm/tools/register.py`), commit, and build. `build_core.sh`
packs the shared app, which has no code of this core: use `cores/cpm/tools/build_ownapp.sh cpm <checkout>` instead
(build, link the core's own app with `tools/sdk_core_app.sh`, pack with `tools/pack_large_cor.sh`; Vivado 2024.1, about
35 min). Benches: `cores/cpm/sim/run_*.sh` (iverilog). See [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).

## Versioning
A release `vX.Y.Z` is built and tested against TRX64U-MultiCore host `X.Y.Z` and runs only on that host.

| Release | Host |
|---|---|
| v0.3.0-rc3 | 0.3.0-rc3 |

## Licence
GPL-3.0, see [LICENSE](LICENSE); bundled parts keep their own notices (`cores/cpm/rtl/NOTICE`).
The host-shell copies in `cores/cpm/mono/host` are credited to Alex (Jondalar), see [CREDITS.md](CREDITS.md).

## Provenance and ROM check
Third-party and derived parts, with upstream commits and licence terms: [NOTICE](NOTICE) and [PROVENANCE.md](PROVENANCE.md).
No ROM, BIOS image or disk image is in this repository. `tools/check_no_roms.sh` (copied from TRX64U-MultiCore, unchanged)
scans the repository; it only knows Apple //e ROM hashes. The boot monitor `cores/cpm/rtl/src/bootrom.hex` is upstream's
own GPL-3.0 code, built from its source.
