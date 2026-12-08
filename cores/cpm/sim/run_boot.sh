#!/bin/sh
# Bench of the machine core (step 4). Needs iverilog/vvp and a Verilog Z80 core: no VHDL simulator is assumed, so the bench uses the GHDL-converted T80 of TRX64U-MultiCore's
# cores/zx (gen/t80pa.v) through sim/T80s_sim.v. Set T80V to that file (default: ../up/trx next to this checkout's parent, as on the build machine).
# Runs from a scratch directory in which rtl/src/bootrom.hex and rtl/font8x16.hex exist, the relative paths cpm_mem.v and text80.v read.
set -e
here=$(cd "$(dirname "$0")/.." && pwd)            # cores/cpm
T80V=${T80V:-$here/../zx/gen/t80pa.v}
[ -f "$T80V" ] || { echo "run_boot.sh: set T80V to cores/zx/gen/t80pa.v of TRX64U-MultiCore"; exit 1; }
w=$(mktemp -d); trap 'rm -rf "$w"' EXIT
sh $here/sim/patch_text80.sh $w/text80p.v
mkdir -p $w/rtl/src $w/sim
cp $here/rtl/src/bootrom.hex $w/rtl/src/; cp $here/rtl/src/font8x16.hex $w/rtl/font8x16.hex
python3 $here/sim/mkprog.py $w/sim >/dev/null
cd $w
iverilog -g2012 -o tb.vvp -s tb_cpm_boot $here/sim/tb_cpm_boot.v $here/sim/ddr2_model.v $here/sim/sio_model.v $here/sim/T80s_sim.v "$T80V" \
  $here/rtl/trx/cpm_machine.v $here/rtl/trx/cpm_mem.v $here/rtl/trx/cpm_clk.v $here/rtl/trx/cpm_snd.v $here/rtl/trx/cpm_sd.v $here/rtl/trx/cpm_gfx_mem.v \
  $w/text80p.v $here/rtl/src/dpram.v $here/rtl/src/gdc7220.v $here/rtl/src/gfx_video.v $here/rtl/src/mouse_port.v
vvp -n tb.vvp | tee log.txt
grep -q "TB_CPM_BOOT PASS" log.txt
