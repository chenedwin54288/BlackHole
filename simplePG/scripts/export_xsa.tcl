# Export the hardware platform (.xsa, with bitstream) for Vitis.
# Run after Generate Bitstream, either in the Vivado Tcl Console with the
# project open:
#   source <path>/simplePG/scripts/export_xsa.tcl
# or in batch mode with the project closed:
#   vivado -mode batch -source scripts/export_xsa.tcl
set root [file normalize [file join [file dirname [info script]] ..]]
set opened_here 0
if {[catch {current_project}]} {
    open_project [file join $root simplePG.xpr]
    set opened_here 1
}
if {[get_property STATUS [get_runs impl_1]] ne "write_bitstream Complete!"} {
    error "Run Generate Bitstream first (impl_1 status: [get_property STATUS [get_runs impl_1]])"
}
file mkdir [file join $root sw]
set xsa [file join $root sw system_wrapper.xsa]
write_hw_platform -fixed -include_bit -force -file $xsa
puts "Wrote $xsa"
if {$opened_here} { close_project }
