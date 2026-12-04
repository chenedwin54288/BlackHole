# Run from any working directory with Vivado 2020.2.
set root [file normalize [file join [file dirname [info script]] ..]]
set project_file [file join $root PulseGenerator.xpr]
set design standalone_pulse
set build_dir [file join $root build]
set setup_only [expr {[lsearch -exact $argv --setup-only] >= 0}]

# Keep generated IP local when opening a project moved to a new checkout.
file mkdir [file join $root PulseGenerator.gen sources_1] [file join $root PulseGenerator.ip_user_files]
if {[llength [get_projects -quiet]] == 0} {
    open_project $project_file
} elseif {[file normalize [get_property DIRECTORY [current_project]]] ne $root} {
    error "Close the current project before setting up PulseGenerator."
}
set_property XPM_LIBRARIES {XPM_CDC} [current_project]

foreach source [glob -directory [file join $root rtl] *] {
    if {[llength [get_files -quiet $source]] == 0} {
        add_files -norecurse $source
    }
}
set xdc [file join $root constraints pulse_generator.xdc]
if {[llength [get_files -quiet $xdc]] == 0} {
    add_files -fileset constrs_1 -norecurse $xdc
}

set bd [get_files -quiet */${design}.bd]
if {[llength $bd] == 0} {
    create_bd_design $design
    set ps [create_bd_cell -type ip -vlnv xilinx.com:ip:zynq_ultra_ps_e:3.3 ps]
    apply_bd_automation -rule xilinx.com:bd_rule:zynq_ultra_ps_e \
        -config {apply_board_preset 1} $ps
    set_property -dict [list \
        CONFIG.PSU__FPGA_PL0_ENABLE {1} \
        CONFIG.PSU__CRL_APB__PL0_REF_CTRL__FREQMHZ {100} \
        CONFIG.PSU__USE__M_AXI_GP0 {0} \
        CONFIG.PSU__USE__M_AXI_GP1 {0} \
        CONFIG.PSU__USE__M_AXI_GP2 {0}] $ps

    create_bd_cell -type module -reference pulse_generator_top generator
    set vio [create_bd_cell -type ip -vlnv xilinx.com:ip:vio:3.0 vio]
    set parameters [list CONFIG.C_NUM_PROBE_IN 7 CONFIG.C_NUM_PROBE_OUT 4]
    set outputs {cmd_phi_ps 11 0x016 cmd_cycles 16 0x0003 arm_toggle 1 0x0 path_delay_ps 16 0x07D0}
    set inputs {ready 1 busy 1 command_error 1 last_trigger_cycle 48 shot_count 16 applied_taps 9 calibration_taps 9}

    set index 0
    foreach {name width initial} $outputs {
        lappend parameters CONFIG.C_PROBE_OUT${index}_WIDTH $width \
            CONFIG.C_PROBE_OUT${index}_INIT_VAL $initial
        incr index
    }
    set index 0
    foreach {name width} $inputs {
        lappend parameters CONFIG.C_PROBE_IN${index}_WIDTH $width
        incr index
    }
    set_property -dict $parameters $vio

    connect_bd_net -net pl_clk100 [get_bd_pins ps/pl_clk0] \
        [get_bd_pins generator/clk100] [get_bd_pins vio/clk]
    connect_bd_net [get_bd_pins ps/pl_resetn0] [get_bd_pins generator/pl_resetn]
    set index 0
    foreach {name width initial} $outputs {
        connect_bd_net -net $name [get_bd_pins vio/probe_out$index] [get_bd_pins generator/$name]
        incr index
    }
    set index 0
    foreach {name width} $inputs {
        connect_bd_net -net $name [get_bd_pins generator/$name] [get_bd_pins vio/probe_in$index]
        incr index
    }
    foreach port {trigger_out reference_out} {
        create_bd_port -dir O $port
        connect_bd_net [get_bd_ports $port] [get_bd_pins generator/$port]
    }
    validate_bd_design
    save_bd_design
    set bd [get_files */${design}.bd]
} else {
    open_bd_design $bd
    set_property CONFIG.C_PROBE_OUT3_INIT_VAL 0x07D0 [get_bd_cells vio]
    validate_bd_design
    save_bd_design
}

set_property SYNTH_CHECKPOINT_MODE None $bd
generate_target all $bd
set wrapper [make_wrapper -files $bd -top]
foreach registered [get_files -quiet */${design}_wrapper.v] {
    if {![string equal -nocase [file normalize $registered] [file normalize $wrapper]]} {
        remove_files $registered
    }
}
if {[llength [get_files -quiet $wrapper]] == 0} {
    add_files -norecurse $wrapper
}
set_property top ${design}_wrapper [current_fileset]
update_compile_order -fileset sources_1

if {$setup_only} {
    puts "PulseGenerator is configured."
    return
}

set obsolete_ip_runs [get_runs -quiet ${design}_*_synth_1]
if {[llength $obsolete_ip_runs]} {
    delete_runs $obsolete_ip_runs
}
reset_run synth_1
launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} {
    error "PulseGenerator implementation did not finish. See impl_1/runme.log."
}

file mkdir $build_dir
open_run impl_1
set timing_report [report_timing_summary -return_string]
set timing_file [open [file join $build_dir timing.rpt] w]
puts $timing_file $timing_report
close $timing_file
report_clock_utilization -file [file join $build_dir clocks.rpt]
report_pulse_width -file [file join $build_dir pulse_width.rpt]
report_bus_skew -warn_on_violation -file [file join $build_dir bus_skew.rpt]
report_drc -file [file join $build_dir drc.rpt]
if {![string match {*All user specified timing constraints are met*} $timing_report]} {
    error "Setup, hold, or clock waveform timing failed. See build/timing.rpt."
}

file copy -force [file join [get_property DIRECTORY [get_runs impl_1]] ${design}_wrapper.bit] \
    [file join $build_dir PulseGenerator.bit]
write_debug_probes -force [file join $build_dir PulseGenerator.ltx]
write_hw_platform -fixed -include_bit -force -file [file join $build_dir PulseGenerator.xsa]
set ps_init [file normalize [file join [file dirname $wrapper] .. ip ${design}_ps_0 psu_init.tcl]]
file copy -force $ps_init [file join $build_dir psu_init.tcl]
