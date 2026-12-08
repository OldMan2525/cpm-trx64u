#!/bin/sh
# Bench of the whole layer2_cpm (step 7), see sim/tb_cpm_top.v. Needs iverilog/vvp and the Verilog Z80 (T80V, as run_boot.sh). Runs from a scratch directory in which
# rtl/src/bootrom.hex and rtl/font8x16.hex exist (the relative paths cpm_mem.v and text80.v read). Takes a few minutes of wall time (a whole machine at 100 MHz plus the engine).
set -e
here=$(cd "$(dirname "$0")/.." && pwd)            # cores/cpm
T80V=${T80V:-$here/../zx/gen/t80pa.v}
[ -f "$T80V" ] || { echo "run_top.sh: set T80V to cores/zx/gen/t80pa.v of TRX64U-MultiCore"; exit 1; }
w=$(mktemp -d); trap 'rm -rf "$w"' EXIT
sh $here/sim/patch_text80.sh $w/text80p.v
mkdir -p $w/rtl/src
cp $here/rtl/src/bootrom.hex $w/rtl/src/; cp $here/rtl/src/font8x16.hex $w/rtl/font8x16.hex
cd $w
iverilog -g2012 -I $here/sim -o top.vvp -s tb_cpm_top $here/sim/tb_cpm_top.v $here/sim/ddr2_model.v $here/sim/m6551.v $here/sim/T80s_sim.v "$T80V" \
  $here/layer2_cpm.v $here/rtl/trx/*.v $w/text80p.v $here/rtl/src/dpram.v $here/rtl/src/gdc7220.v $here/rtl/src/gfx_video.v $here/rtl/src/mouse_port.v
vvp -n top.vvp $VVPARGS | tee log.txt
grep -q "TB_CPM_TOP PASS" log.txt
