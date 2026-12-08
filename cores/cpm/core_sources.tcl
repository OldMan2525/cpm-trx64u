# CP/M Plus core: the source list of the core-side top layer2_cpm (rtl/trx glue + upstream rtl/src). Sourced from host/ (Vivado's working directory) by mono/build_mono.tcl and by
# synth_check.tcl, so the paths are relative to host/. The caller sets cpm_out (a directory that exists; this script writes rn/ there).
# Unmodified upstream files (cores/cpm/rtl/NOTICE, sha256 in rtl/SHA256SUMS.pristine): rtl/src/T80 (VHDL, T80s as the Z80), text80.v (plus rtl/text80-font.patch below), sound.v, dpram.v. NOT read: rtl/src/cpm_mist_top.sv
# (reference), serial_port.v (the SwiftLink engine replaces it). gdc7220.v, gfx_video.v and mouse_port.v are read as they are (graphics and mouse, S9).
# The design is one flat namespace: the host reads Gideon's VHDL entity `dpram`, which upstream dpram.v also defines. Every Verilog file of the list is copied into $cpm_out/rn with
# that name made cpm_dpram (whole words only; instances and definitions alike, rtl/src stays pristine). text80.v reads its font with $readmemh("rtl/font8x16.hex"), relative to
# upstream's project directory: its path becomes the absolute path of the vendored image (one more patched text).
# text80.v also gets rtl/text80-font.patch (the user-supplied font RAM, see rtl/NOTICE); the sim scripts apply the same patch (sim/patch_text80.sh).
if {![info exists cpm]} { set cpm ../cores/cpm }
set src $cpm/rtl/src
set cpm_vlist [concat \
  [lsort [glob $cpm/rtl/trx/*.v]] \
  [list $src/text80.v $src/sound.v $src/dpram.v $src/gdc7220.v $src/gfx_video.v $src/mouse_port.v]]
set cpm_font [file normalize $src/font8x16.hex]
set cpm_brom [file normalize $src/bootrom.hex]
file mkdir $cpm_out/rn
set cpm_rn {}
set cpm_i 0
foreach f $cpm_vlist {
  if {[file tail $f] eq "text80.v"} {
    # rtl/text80_font.v is rtl/src/text80.v with rtl/text80-font.patch applied, committed so the build needs no `patch` program in the Vivado
    # container (sim/patch_text80.sh --check proves they agree)
    set fh [open $cpm/rtl/text80_font.v]; set t [read $fh]; close $fh
    if {[regexp -all {\muf_sel\M} $t] != 3} { error "text80.v: the font patch is not in the patched copy as expected" }
  } else {
    set fh [open $f]; set t [read $fh]; close $fh
  }
  regsub -all {\mdpram\M} $t cpm_dpram t
  if {[file tail $f] eq "text80.v"} {
    if {[regsub -all {"rtl/font8x16\.hex"} $t "\"$cpm_font\"" t] != 1} { error "text80.v: font path not found exactly once" }
  }
  if {[file tail $f] in {cpm_mem.v cpm_machine.v}} {
    # the boot ROM image: cpm_mem.v reads it with $readmemh("rtl/src/bootrom.hex") (the path of the sim bench), cpm_machine.v passes the same string as a default parameter
    if {[regsub -all {"rtl/src/bootrom\.hex"} $t "\"$cpm_brom\"" t] != 1} { error "[file tail $f]: boot ROM path not found exactly once" }
  }
  set o [format "%s/rn/%03d_%s" $cpm_out $cpm_i [file tail $f]]
  set fh [open $o w]; puts -nonewline $fh $t; close $fh
  lappend cpm_rn $o
  incr cpm_i
}
# the Z80 (T80s; package first)
set cpm_vhdl [list $src/T80/T80_Pack.vhd $src/T80/T80_MCode.vhd $src/T80/T80_ALU.vhd $src/T80/T80_Reg.vhd $src/T80/T80.vhd $src/T80/T80s.vhd]
proc cpm_read {} {
  global cpm_rn cpm_vhdl
  read_verilog $cpm_rn
  read_vhdl -library work $cpm_vhdl
}
