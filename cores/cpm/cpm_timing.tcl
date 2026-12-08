# Timing of the CP/M core (sourced by mono/build_mono.tcl after synth_design, before opt_design; a Tcl script, not an XDC,
# for the reason cores/nes/nes_timing.tcl gives). The Z80 (T80s, instance l2/cpm/cpu) runs on cpu_clk 100 MHz with the clock
# enable z80_ce from cpm_clk.v: at most 16.8 MHz, so two enables are never closer than 5 clocks. Every flip-flop of the T80 is
# written only on that enable (T80.vhd ClkEn = CEN and not BusAck, T80_Reg/T80s on CEN; DIRSet is tied to 0), so a path from one
# T80 flip-flop to another has at least 5 clocks. Relaxed here: T80 -> T80 only, 4 clocks (hold 3). Not relaxed: paths into the
# T80 from outside (DI from the cache, WAIT_n, the enable itself) and out of it (address/control to cpm_mem and the port decode).
# First build without this: WNS -0.258 ns, all on T80-internal paths (ISet_reg -> A_reg).
set t80_cells [get_cells -quiet -hierarchical -filter {NAME =~ *cpm/cpu/* && IS_SEQUENTIAL}]
puts "=== cpm timing: T80 sequential cells [llength $t80_cells]"
if {[llength $t80_cells] == 0} {
  puts "=== cpm timing: WARNING cpm_timing.tcl matched no T80 cell (*cpm/cpu/*): nothing is relaxed"
} else {
  set_multicycle_path 4 -setup -from $t80_cells -to $t80_cells
  set_multicycle_path 3 -hold  -from $t80_cells -to $t80_cells
}

# Graphics (S9): the GDC (rtl/src/gdc7220.v, pristine) draws one dot per clock while its group cache hits, with a 32 bit accumulator add, an 18 bit EAD +- pitch +- 1 chain and a 16 bit mask rotate
# in one cycle (written for 50.4 MHz upstream); on cpu_clk it has 10 ns. NO multicycle path is set for it: its registers change every clock while it draws, so no relaxed path can be proven. If the first build
# misses timing there, the fix is a clock enable of 2 (a modified copy of gdc7220.v with every register on the enable, the host strobes stretched) and then a multicycle 2 over its cells, not a constraint on the pristine file.
