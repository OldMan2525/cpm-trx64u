#!/bin/sh
# Runs the SwiftLink engine bench (needs iverilog/vvp). Prints TB_CPM_SWIFT PASS on success.
set -e
cd "$(dirname "$0")"
mkdir -p build
iverilog -g2005 -Wall -o build/tb_cpm_swift.vvp tb_cpm_swift.v m6551.v ../rtl/trx/cpm_swift.v ../rtl/trx/cpm_swift_cdc.v
START=$(date +%s)
vvp -n build/tb_cpm_swift.vvp | tee build/swift.log
echo "wall time $(( $(date +%s) - START )) s"
grep -q "TB_CPM_SWIFT PASS" build/swift.log
