#!/bin/bash
# Bench of the graphics and the mouse (step S9), see sim/tb_cpm_gfx.v. Needs iverilog/vvp and the Verilog Z80 (T80V, as run_boot.sh). The vectors sim/gfx_*.hex are committed;
# REGEN=1 rebuilds them from upstream's reference model (GDCMODEL = the directory of gdcmodel.py, default ../../../cpm-chameleon64/tools). Takes some minutes of wall time (4 frames at 100 MHz).
set -e
here=$(cd "$(dirname "$0")/.." && pwd)            # cores/cpm
T80V=${T80V:-$here/../zx/gen/t80pa.v}
[ -f "$T80V" ] || { echo "run_gfx.sh: set T80V to cores/zx/gen/t80pa.v of TRX64U-MultiCore"; exit 1; }
w=$(mktemp -d); trap 'rm -rf "$w"' EXIT
sh $here/sim/patch_text80.sh $w/text80p.v
mkdir -p $w/rtl/src $w/sim
cp $here/rtl/src/bootrom.hex $w/rtl/src/; cp $here/rtl/src/font8x16.hex $w/rtl/font8x16.hex
if [ -n "$REGEN" ]; then python3 $here/sim/mkgfx.py $w/sim; else cp $here/sim/gfx_*.hex $w/sim/; fi
cd $w
iverilog -g2012 -o gfx.vvp -s tb_cpm_gfx $here/sim/tb_cpm_gfx.v $here/sim/ddr2_model.v $here/sim/T80s_sim.v "$T80V" \
  $here/rtl/trx/cpm_machine.v $here/rtl/trx/cpm_mem.v $here/rtl/trx/cpm_clk.v $here/rtl/trx/cpm_snd.v $here/rtl/trx/cpm_gfx_mem.v $here/rtl/trx/cpm_regs.v \
  $w/text80p.v $here/rtl/src/dpram.v $here/rtl/src/gdc7220.v $here/rtl/src/gfx_video.v $here/rtl/src/mouse_port.v
vvp -n gfx.vvp | tee log.txt
grep -q "TB_CPM_GFX PASS" log.txt
