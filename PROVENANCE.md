# Provenance

Every third-party or derived part of this repository: where it comes from, under which terms, what we changed. State: 2026-12-10.
The short record is `NOTICE` (and `cores/cpm/rtl/NOTICE`, `cores/cpm/rtl/SHA256SUMS.pristine`).
Rights holders who see a problem with any part listed here: please contact us, and we remove the part concerned.

No file header is edited; credit lines stay in every file. Upstream files in `cores/cpm/rtl/src` are pristine
(`cd cores/cpm/rtl/src && sha256sum -c ../SHA256SUMS.pristine`); the build tools only rename the module `dpram`
to `cpm_dpram` and point `$readmemh` at absolute paths in temporary copies (`cores/cpm/core_sources.tcl`).
No ROM, BIOS image or disk image is in the repository (`tools/check_no_roms.sh`).

| Part | Source | Terms | Changes |
|---|---|---|---|
| `cores/cpm/rtl/src/*` (text80, gdc7220, gfx_video, sound, mouse_port, dpram, serial_port, bootrom.hex, font) | omnicron-c64/cpm-chameleon64 `838e22684ca14ce202a2a16c76473a80378c41b9` | GPL-3.0 (`cores/cpm/rtl/COPYING`); font: `FONT_LICENSE.txt` | none (pristine) |
| `cores/cpm/rtl/src/T80/*` | as in cpm-chameleon64 at that commit | T80 licence header in each file | none |
| `cores/cpm/rtl/src/cpm_mist_top.sv` | cpm-chameleon64 | GPL-3.0 | none; reference only, not built |
| `cores/cpm/mono/host/*` | Jondalar/TRX64U-MultiCore v0.3.5 `c3435dcf` | that project's licence; hdmi_enc MIT / Apache-2.0 | edits listed in `FROM` (paths, core boot ROM, x1 flash, no TRNG) |
| `tools/check_no_roms.sh` | TRX64U-MultiCore | that project's licence | none |
| everything else | this repository | GPL-3.0 | — |
