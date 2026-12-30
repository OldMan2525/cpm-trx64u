# Registration on MultiCore 0.4.0 (current; the same edits as on 0.3.10)

`python3 cores/cpm/tools/register.py` (from the root of a v0.4.0 tree with cores/cpm in place) makes two edits, a second run changes nothing: `tools/check_core_id.py` PAIRS (the id of the register block
against the app's) and `host/layers.txt`, section ignore: (`cores/cpm`; ci/layers_check.sh wants every file of cores/ in one section).
0.3.10 has only diag and the DDT demo in its tree, so lines 2 to 4 of the 0.3.0 list below (logos, rtl_check case, release notes) have no neighbours to stand beside and are not applied.

Known: `tools/toml_a_list.py check cpm` (and with it `core_move.py gates cpm`) is RED on 0x181-0x183, 0x189-0x18B, 0x191-0x193, 0x199-0x19B, on 0.3.5 as on 0.3.10. cpm_regs.v takes the
range 0x180-0x19F and then answers only byte 0 of each SD.MOUNT word; the list compare reads the range alone. `tools/rtl_check.py`, which follows the logic, agrees with the TOML A (14 blocks, 46 properties).

# History: registration of the CP/M app outside cores/cpm (verified in a scratch tree of v0.3.0 + cores/cpm; nothing here is applied in the repository)

All paths are in the 0.3.0 tree. Commands run from its root.

## Lines to add (the gate is green with them)

1. `tools/check_core_id.py`, `PAIRS`: add `("cores/cpm/rtl/trx/cpm_regs.v", "cores/cpm/app/lib/cpm.cc"),` (gate: `python3 tools/check_core_id.py` answers `'CPM_' ... names 'CPM_'`).
2. `tools/core_logos/build.py` (gate: `python3 tools/core_logos/build.py --check`; its own red on `diag`, which has no logo, is upstream's):
   - `definitions()`: add `"cpm": "CP/M Plus",`
   - `icon_master()`: add `elif identity == "cpm":` / `centred_text(draw, "CP/M", 72, y_adjust=-2)` (the committed cores/cpm/logo files are exactly what this draws; checked pixel for pixel)
   - `display_items()` `order`: add `"cpm"` after `"cpc"`
   - then `python3 tools/core_logos/build.py` regenerates `tools/core_logos/contact-sheet-32.png` (its size depends on the number of cores).
3. `tests/rtl_check/test_rtl_check.py` (optional, one more case after the zxnext one): run `python3 -I tools/rtl_check.py check --design host --list ../cores/cpm/app/rtl_check_sources.tcl --top layer2_cpm --bus layer2_cpm:write=cw_we,read=cw_re,address=cw_addr,data=cw_wdata,response=cw_rdata --window 0x101A0000:0x10000 --toml-a cores/cpm/app/gateware.toml --maps app/sdkpkg/maps` and expect `13 block(s), 45 properties agree`.
4. `tools/release_notes_mc.py` (a warning at release time only, "no ROM notes for the core 'cpm'"): a `CORES` row `dict(id="cpm", match=("cp/m",), title="CP/M Plus", folder="cpm", files="none", needed="a disk image (A:)", sources="cores/cpm/app/lib/cpm.cc; cores/cpm/app/desc.toml")`, a `TREE` row and the image-type row (`.img`).

No other file lists the core: `tools/core_toml.py --check` (ok, 16 large-core descriptors), `tests/coreapp/run.sh` (it sources `cores/*/app/tests/units.sh` itself, group `cpm`), `tools/core_toml.py lanes` (cpm large) and `ci/apptests.sh` suites follow from the folder and `mono/core.toml`.

## Applying the lines

`python3 cores/cpm/tools/register.py` (from the 0.3.0 checkout's root, with cores/cpm in place) applies every line above (1 to 4: nine edits, each matched exactly once, a second run changes nothing). Nothing is applied in this repository.

## Gates that were red and are green now

- `python3 -I tools/toml_a_gen.py check --all`: `cpm_regs.v` carries the generated constants block and its decode (read and write) is written with the `R_CPM_*` constants, byte offsets as `zxn_regs.v`'s `case (off)`.
- `python3 -I tools/check_public_tree.py`: no home path under cores/cpm (the tools take the tree they sit in as the reference, the sim scripts look for the Z80 in `../zx/gen/t80pa.v`).

## rtl_check

`layer2_cpm.v` instantiates `cpm_regs`, so `rtl_check_sources.tcl` is the zxnext form (`../cores/cpm/layer2_cpm.v`, `../cores/cpm/rtl/trx/cpm_regs.v`), the top is `layer2_cpm` and the bus its five cw_* ports (command in line 3). The former shim `rtl_check_top.v` is deleted.
