# Credits

Third-party sources are listed with the exact upstream commit in `cores/cpm/rtl/NOTICE`
(pristine copies in `cores/cpm/rtl/src`, sha256 in `cores/cpm/rtl/SHA256SUMS.pristine`).

## Upstream projects (cores/cpm/rtl/src)
- **cpm-chameleon64** (omnicron-c64), commit `838e2268` (v0.7): the CP/M Plus machine this core is ported from —
  the boot monitor, text80 screen, µPD7220 drawing engine, graphics video, SN76489 sound, mouse port, the BIOS and the
  system disk design. GPL-3.0 (`cores/cpm/rtl/COPYING`).
- **T80** (Daniel Wallner, with fixes by MikeJ, Sorgelig and others), as included upstream: Z80 core, its own licence
  header in each file.
- **8x16 font** as included upstream: `cores/cpm/rtl/src/FONT_LICENSE.txt`.
- **hdmi encoder** under `cores/cpm/mono/host/hdmi_enc` (MIT / Apache-2.0, see the licence files there).

## TRX64U-MultiCore host files (Alex / Jondalar)
The files under `cores/cpm/mono/host/` are copies of the host shell of
[TRX64U-MultiCore](https://github.com/jondalar/TRX64U-MultiCore) by Alex (Jondalar) at tag v0.3.0-rc3, commit
`a7c61fc0` (see `cores/cpm/mono/host/FROM`, which also lists the two path edits). They stay under that project's licence,
with headers unchanged.

## This repository
- TRX glue (`cores/cpm/rtl/trx`: machine, DDR2 line cache, SwiftLink engine on the cartridge port, disk mailbox,
  frame writer, register block, clock), the core app `cores/cpm/app`, tools and benches: OldMan2525, with Claude
  (Anthropic) as coding assistant.
- The Wyse-60 font option uses fonts the user supplies (e.g. the WY-60 fonts by tumnus on SourceForge); no font data is
  in this repository or the `.cor`. `cores/cpm/tools/mkfont.py` only converts them.
- The SwiftLink initialisation and DSR flow control follow the author's tested Merlin 64 / Wyse-60 driver
  ([Merlin64-80column-serial](https://github.com/OldMan2525/Merlin64-80column-serial)).

## Licence
GPL-3.0 for the project (see `LICENSE`); permissive parts keep their own notices.
