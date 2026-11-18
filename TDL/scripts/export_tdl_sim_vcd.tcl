# Source in Vivado's Tcl Console after launching post-implementation timing
# simulation. A VCD is required because WCFG describes layout, not wave values.
# This script restarts XSim so every required signal is logged from time zero.

set project_dir [file normalize [file join [file dirname [info script]] ..]]
set output_dir [file join $project_dir analysis simulation]
set vcd_path [file join $output_dir tdl_waveforms.vcd]
file mkdir $output_dir

restart

set paths [list /tb_tdl_four_bank/event_in /tb_tdl_four_bank/sample_clk]
for {set bank 0} {$bank < 4} {incr bank} {
    set tdl /tb_tdl_four_bank/dut/u_tdl${bank}
    lappend paths ${tdl}/event_in_IBUF ${tdl}/CLK
    lappend paths ${tdl}/taps_raw ${tdl}/tap_regs

    # The implemented netlist connects each decoder's out input directly to
    # the TDL tap_regs bus. TDL0 has an extra retained stage-1 hierarchy.
    if {$bank == 0} {
        lappend paths /tb_tdl_four_bank/dut/sum0/u_stage1/out
    } else {
        lappend paths /tb_tdl_four_bank/dut/sum${bank}/out
    }
}

# Check the hierarchy before opening/overwriting the VCD. A behavioral
# simulation will not have these post-implementation names.
foreach path $paths {
    set objects [get_objects -quiet $path]
    if {[llength $objects] != 1} {
        error "Expected one XSim object at $path; found [llength $objects]. Run post-implementation timing simulation."
    }
}

open_vcd $vcd_path
foreach path $paths {
    log_vcd [get_objects $path]
}

# Current testbench calls $finish before 1000 ns.
run 1000ns
flush_vcd
close_vcd

if {![file exists $vcd_path] || [file size $vcd_path] == 0} {
    error "XSim did not produce a nonempty VCD at $vcd_path"
}
puts "TDL waveform VCD: $vcd_path"
