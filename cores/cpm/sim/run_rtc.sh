#!/bin/sh
# Bench of the RTC path (cpm_regs -> cpm_machine -> a Z80 program on ports $F0-$F8). Needs T80V (cores/zx/gen/t80pa.v of TRX64U-MultiCore), as run_boot.sh.
set -e
here=$(cd "$(dirname "$0")/.." && pwd)            # cores/cpm
T80V=${T80V:-$here/../zx/gen/t80pa.v}
[ -f "$T80V" ] || { echo "run_rtc.sh: set T80V to cores/zx/gen/t80pa.v of TRX64U-MultiCore"; exit 1; }
w=$(mktemp -d); trap 'rm -rf "$w"' EXIT
mkdir -p $w/rtl/src $w/sim; python3 $here/sim/mkrtcprog.py $w/sim >/dev/null; cp $here/rtl/src/bootrom.hex $w/rtl/src/; cp $here/rtl/src/font8x16.hex $w/rtl/font8x16.hex
cd $w
iverilog -g2012 -o tb.vvp -s tb_cpm_rtc $here/sim/tb_cpm_rtc.v $here/sim/ddr2_model.v $here/sim/sio_model.v $here/sim/T80s_sim.v "$T80V" \
  $here/rtl/trx/cpm_machine.v $here/rtl/trx/cpm_mem.v $here/rtl/trx/cpm_clk.v $here/rtl/trx/cpm_snd.v $here/rtl/trx/cpm_sd.v $here/rtl/trx/cpm_regs.v \
  $here/rtl/src/text80.v $here/rtl/src/dpram.v
vvp -n tb.vvp | tee log.txt
grep -q "TB_CPM_RTC PASS" log.txt
