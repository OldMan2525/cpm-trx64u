# Standalone out-of-context synthesis of layer2_cpm (the core side of the large build) on the XC7A50T, to read LUT / FF / BRAM / DSP before the flat build.
# Run from host/ (the working directory the skill command uses), e.g. on the VM:
#   docker run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp -v ~/TRX64U-MultiCore:/w -w /w/host vivado-env:2024.1 vivado -mode batch -nojournal -nolog -source /w/cores/cpm/synth_check.tcl 2>&1 | grep -E "ERROR|CRITICAL|=== |Finished Synth"
# Output: /w/cpm-synth-out/{utilization.rpt,utilization_hier.rpt} (= ../cpm-synth-out from host/); delete that directory afterwards. The top's ports are left as ports (no I/O buffers).
set part xc7a50tfgg484-1
set cpm ../cores/cpm
set cpm_out ../cpm-synth-out
file mkdir $cpm_out
source $cpm/core_sources.tcl
create_project -in_memory -part $part
set_property target_language Verilog [current_project]
cpm_read
read_verilog $cpm/layer2_cpm.v
synth_design -top layer2_cpm -part $part -mode out_of_context
report_utilization -file $cpm_out/utilization.rpt
report_utilization -hierarchical -hierarchical_depth 3 -file $cpm_out/utilization_hier.rpt
set fh [open $cpm_out/utilization.rpt]; set u [read $fh]; close $fh
puts "=== layer2_cpm OOC utilisation (full report: $cpm_out/utilization.rpt)"
foreach l [split $u "\n"] {
  if {[regexp {^\| (Slice LUTs|LUT as Logic|LUT as Memory|Slice Registers|Block RAM Tile|\s+RAMB36/FIFO\*|\s+RAMB18|DSPs)\s*\|} $l]} { puts "=== $l" }
}
set fh [open $cpm_out/utilization_hier.rpt]; set h [read $fh]; close $fh
puts "=== hierarchical (Instance | Module | Total LUTs | Logic LUTs | LUTRAMs | SRLs | FFs | RAMB36 | RAMB18 | DSP Blocks):"
foreach l [split $h "\n"] { if {[string match "| *" $l]} { puts "=== $l" } }
puts "=== synth_check done"
