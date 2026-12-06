# Adds the board design to simplePG.xpr. Safe to run again: existing items are kept.
# Usage (Vivado 2020.2, project closed in the GUI):
#   vivado -mode batch -source scripts/setup_project.tcl
set root [file normalize [file join [file dirname [info script]] ..]]
open_project [file join $root simplePG.xpr]

proc add_once {fileset path} {
    if {[llength [get_files -quiet -of_objects [get_filesets $fileset] $path]] == 0} {
        add_files -norecurse -fileset $fileset $path
    }
}

# Design sources
add_once sources_1 [file join $root third_party/adi_hdl/library/axi_pwm_gen/axi_pwm_gen_1.v]
add_once sources_1 [file join $root rtl/simple_pg_pwm.v]
add_once sources_1 [file join $root rtl/simple_pg_channel.v]
add_once sources_1 [file join $root rtl/simple_pg_load_ctrl.v]
add_once sources_1 [file join $root rtl/simple_pg_output.v]

# Constraints
add_once constrs_1 [file join $root constraints/ultra96v2_pins.xdc]

# Simulation sources. Change the simulation top to tb_simple_pg_pwm for the Stage 1 testbench.
add_once sim_1 [file join $root sim/tb_simple_pg_pwm.sv]
add_once sim_1 [file join $root sim/tb_simple_pg_output.sv]
add_once sim_1 [file join $root sim/tb_simple_pg_load_ctrl.sv]
set_property top tb_simple_pg_output [get_filesets sim_1]
set_property top_lib xil_defaultlib [get_filesets sim_1]
set_property xsim.view {} [get_filesets sim_1]
set_property -name {xsim.simulate.runtime} -value {20us} -objects [get_filesets sim_1]

# Block design: Zynq PS (100 MHz pl_clk0, DDR disabled) + simple_pg_output.
set system system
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

update_compile_order -fileset sources_1
if {[llength [get_bd_cells -quiet output_path]] == 0} {
    create_bd_cell -type module -reference simple_pg_output output_path
    connect_bd_net [get_bd_pins ps/pl_clk0] [get_bd_pins output_path/clk100]
    connect_bd_net [get_bd_pins ps/pl_resetn0] [get_bd_pins output_path/pl_resetn]
} else {
    # Pick up port changes in simple_pg_output.v.
    update_module_reference [get_ips -quiet system_output_path_0]
}
# Stage 2-4 had a single port pulse_out. Stage 5 has ref_out and delayed_out.
if {[llength [get_bd_ports -quiet pulse_out]] != 0} {
    delete_bd_objs [get_bd_nets -quiet -of_objects [get_bd_ports pulse_out]] [get_bd_ports pulse_out]
}
foreach port {ref_out delayed_out} {
    if {[llength [get_bd_ports -quiet $port]] == 0} {
        create_bd_port -dir O $port
        connect_bd_net [get_bd_pins output_path/$port] [get_bd_ports $port]
    }
}
validate_bd_design
save_bd_design
set bd [get_files */${system}.bd]
set_property synth_checkpoint_mode None $bd
generate_target all $bd

# The wrapper is imported into simplePG.srcs so it is committed with the project.
# It is regenerated every time so that it matches the block design ports.
make_wrapper -files $bd -top -import -force
set_property top ${system}_wrapper [get_filesets sources_1]
update_compile_order -fileset sources_1
update_compile_order -fileset sim_1
close_project
