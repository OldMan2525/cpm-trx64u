#!/bin/sh
# Benches of step 5: cpm_sd (mailbox + Z80 port protocol), cpm_regs, cpm_pixw (text80 picture -> frame buffer), the user font (tb_cpm_font: cpm_regs font registers + text80's font RAM). Plain iverilog, no Z80 core needed.
set -e
here=$(cd "$(dirname "$0")/.." && pwd)            # cores/cpm
w=$(mktemp -d); trap 'rm -rf "$w"' EXIT
sh $here/sim/patch_text80.sh $w/text80p.v
mkdir -p $w/rtl; cp $here/rtl/src/font8x16.hex $w/rtl/font8x16.hex
cd $w
iverilog -g2012 -o sd.vvp -s tb_cpm_sd $here/sim/tb_cpm_sd.v $here/rtl/trx/cpm_sd.v $here/rtl/trx/cpm_regs.v $here/rtl/src/dpram.v
iverilog -g2012 -o regs.vvp -s tb_cpm_regs $here/sim/tb_cpm_regs.v $here/rtl/trx/cpm_regs.v
iverilog -g2012 -o pixw.vvp -s tb_cpm_pixw $here/sim/tb_cpm_pixw.v $here/rtl/trx/cpm_pixw.v $w/text80p.v $here/rtl/src/dpram.v
iverilog -g2012 -o font.vvp -s tb_cpm_font $here/sim/tb_cpm_font.v $here/rtl/trx/cpm_regs.v $w/text80p.v $here/rtl/src/dpram.v
vvp -n sd.vvp | tee log.txt; vvp -n regs.vvp | tee -a log.txt; vvp -n pixw.vvp | tee -a log.txt; vvp -n font.vvp | tee -a log.txt
grep -q "TB_CPM_SD PASS" log.txt && grep -q "TB_CPM_REGS PASS" log.txt && grep -q "TB_CPM_PIXW PASS" log.txt && grep -q "TB_CPM_FONT PASS" log.txt
