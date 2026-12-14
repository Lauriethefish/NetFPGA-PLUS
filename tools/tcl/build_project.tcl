# vivado -mode batch -source tools/tcl/build_project.tcl -tclargs DEFINITION MODE
source [file join [file dirname [info script]] netfpga_build.tcl]
if {[llength $argv] != 2} {
    error "Usage: build_project.tcl DEFINITION package|sim|bitstream"
}
lassign $argv definition mode
nfbuild::run $definition $mode
