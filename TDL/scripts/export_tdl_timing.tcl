# Extract routed timing-model delays for all four 480-tap TDLs.
# Run with: vivado -mode batch -source TDL/scripts/export_tdl_timing.tcl
# Output: TDL/analysis/tdl_timing.csv and TDL/analysis/tdl_timing_export.log.

set project_dir [file normalize [file join [file dirname [info script]] ..]]
set checkpoint [file join $project_dir TDL.runs impl_1 tdl_four_bank_routed.dcp]
set output_dir [file join $project_dir analysis]
set csv_path [file join $output_dir tdl_timing.csv]
set log_path [file join $output_dir tdl_timing_export.log]
set expected_taps 480

if {![file exists $checkpoint]} {
    error "Routed checkpoint not found: $checkpoint. Run Vivado implementation first."
}
file mkdir $output_dir
open_checkpoint $checkpoint

set event_port [get_ports -quiet event_in]
if {[llength $event_port] != 1} {
    error "Expected one event_in top-level port; found [llength $event_port]."
}
if {![llength [get_clocks -quiet sample_clk]]} {
    if {![llength [get_ports -quiet sample_clk]]} {
        error "No sample_clk clock or top-level port exists in the checkpoint."
    }
    # An analysis-only clock lets Vivado report the routed capture-clock path.
    create_clock -name sample_clk -period 2.000 [get_ports sample_clk]
    puts "WARNING: The checkpoint had no sample_clk constraint; created a 2 ns analysis clock."
}

set csv [open $csv_path w]
set log [open $log_path w]
puts $csv {tdl,instance,tap,data_delay_ns,clock_delay_ns,site,bel}
puts $log "Checkpoint: $checkpoint"
puts $log "Clock: sample_clk, period [get_property PERIOD [get_clocks sample_clk]] ns"
puts $log "Data delay: maximum event_in port -> tap register D path"
puts $log "Clock delay: destination clock delay at the same tap register"
puts $log "These are timing-model values, not measured tap widths."
puts $log {tdl,instance,tap,data_delay_ns,clock_delay_ns,site,bel}

# The user-facing TDL1..TDL4 names correspond to RTL u_tdl0..u_tdl3.
foreach {tdl instance} {1 u_tdl0 2 u_tdl1 3 u_tdl2 4 u_tdl3} {
    set ffs [get_cells -hierarchical -filter "REF_NAME == FDRE && NAME =~ *${instance}/tap_regs_reg*"]
    if {[llength $ffs] != $expected_taps} {
        error "TDL$tdl ($instance): expected $expected_taps tap FFs, found [llength $ffs]."
    }

    set rows [dict create]
    set clock_min 1e99
    set clock_max -1e99
    foreach ff $ffs {
        if {![regexp {tap_regs_reg\[([0-9]+)\]$} $ff -> tap]} {
            error "Could not read tap number from $ff."
        }
        set d [get_pins -of_objects $ff -filter {REF_PIN_NAME == D}]
        set path [get_timing_paths -from $event_port -to $d -delay_type max -max_paths 1]
        if {[llength $path] != 1} {
            error "TDL$tdl tap $tap: no event_in-to-D timing path."
        }

        set data_delay [get_property DATAPATH_DELAY $path]
        set clock_delay [get_property ENDPOINT_CLOCK_DELAY $path]
        if {$data_delay eq "" || $clock_delay eq ""} {
            error "TDL$tdl tap $tap: Vivado did not report both delays."
        }
        dict set rows $tap [list $tdl $instance $tap $data_delay $clock_delay \
            [get_property LOC $ff] [get_property BEL $ff]]
        if {$clock_delay < $clock_min} {set clock_min $clock_delay}
        if {$clock_delay > $clock_max} {set clock_max $clock_delay}
    }

    # Vivado returns register names alphabetically, so write numeric tap order.
    for {set tap 0} {$tap < $expected_taps} {incr tap} {
        if {![dict exists $rows $tap]} {error "TDL$tdl is missing tap $tap."}
        set record [join [dict get $rows $tap] ,]
        puts $csv $record
        puts $log $record
    }
    set spread_ps [expr {1000.0 * ($clock_max - $clock_min)}]
    set line [format "TDL%d (%s): %d taps; clock %.3f..%.3f ns; spread %.1f ps" \
        $tdl $instance $expected_taps $clock_min $clock_max $spread_ps]
    puts $log $line
    puts $line
}

close $csv
close $log
puts "Wrote $csv_path"
puts "Wrote $log_path"
