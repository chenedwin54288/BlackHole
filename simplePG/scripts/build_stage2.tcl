# Run in Vivado 2020.2 from any working directory.
set root [file normalize [file join [file dirname [info script]] ..]]
set build_dir [file join $root build stage2]
set project_file [file join $build_dir simplePG_stage2.xpr]
set system stage2_system

if {[file exists $project_file]} {
    open_project $project_file
} else {
    set board avnet-tria:ultra96v2:part0:1.3
    if {[llength [get_board_parts -quiet $board]] != 1} {
        error "Install the Avnet Ultra96-V2 board definition version 1.3 in Vivado."
    }
    create_project simplePG_stage2 $build_dir -part xczu3eg-sbva484-1-i
    set_property board_part $board [current_project]
    set_property target_language Verilog [current_project]
}

foreach source {
    third_party/adi_hdl/library/axi_pwm_gen/axi_pwm_gen_1.v
    rtl/simple_pg_pwm.v
    rtl/simple_pg_output.v
} {
    set path [file join $root $source]
    if {[llength [get_files -quiet $path]] == 0} {
        add_files -norecurse -fileset sources_1 $path
    }
}
set xdc [file join $root constraints stage2_ultra96v2.xdc]
if {[llength [get_files -quiet $xdc]] == 0} {
    add_files -norecurse -fileset constrs_1 $xdc
}

set bd [get_files -quiet */${system}.bd]
if {[llength $bd] == 0} {
    create_bd_design $system
    set ps [create_bd_cell -type ip -vlnv xilinx.com:ip:zynq_ultra_ps_e:3.3 ps]
    apply_bd_automation -rule xilinx.com:bd_rule:zynq_ultra_ps_e \
        -config {apply_board_preset 1} $ps
} else {
    open_bd_design $bd
    set ps [get_bd_cells ps]
}

set_property -dict [list \
    CONFIG.PSU__FPGA_PL0_ENABLE 1 \
    CONFIG.PSU__CRL_APB__PL0_REF_CTRL__FREQMHZ 100 \
    CONFIG.PSU__DDRC__ENABLE 0 \
    CONFIG.PSU__USE__M_AXI_GP0 0 \
    CONFIG.PSU__USE__M_AXI_GP1 0 \
    CONFIG.PSU__USE__M_AXI_GP2 0] $ps

if {[llength [get_bd_cells -quiet output_path]] == 0} {
    create_bd_cell -type module -reference simple_pg_output output_path
    connect_bd_net [get_bd_pins ps/pl_clk0] [get_bd_pins output_path/clk100]
    connect_bd_net [get_bd_pins ps/pl_resetn0] [get_bd_pins output_path/pl_resetn]
    create_bd_port -dir O pulse_out
    connect_bd_net [get_bd_pins output_path/pulse_out] [get_bd_ports pulse_out]
}
validate_bd_design
save_bd_design
set bd [get_files */${system}.bd]

set_property synth_checkpoint_mode None $bd
generate_target all $bd
set top ${system}_wrapper
set wrapper [get_files -quiet */${top}.v]
if {[llength $wrapper] == 0} {
    set wrapper [make_wrapper -files $bd -top]
    add_files -norecurse -fileset sources_1 $wrapper
}
set_property top $top [get_filesets sources_1]
update_compile_order -fileset sources_1

reset_run synth_1
launch_runs impl_1 -to_step write_bitstream
wait_on_run impl_1
set implementation [get_runs impl_1]
if {[get_property STATUS $implementation] ne "write_bitstream Complete!"} {
    error "Stage 2 bitstream generation failed. See the implementation run log."
}

open_run impl_1
report_timing_summary -file [file join $build_dir timing.rpt]
report_io -file [file join $build_dir io.rpt]
report_drc -file [file join $build_dir drc.rpt]

set bitstream [file join [get_property DIRECTORY $implementation] ${top}.bit]
set ps_init [file join [file dirname $wrapper] .. ip ${system}_ps_0 psu_init.tcl]
file copy -force $bitstream [file join $build_dir simplePG_stage2.bit]
file copy -force $ps_init [file join $build_dir psu_init.tcl]
