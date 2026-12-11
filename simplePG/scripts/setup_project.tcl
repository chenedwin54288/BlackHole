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
add_once sim_1 [file join $root sim/tb_system_axi.sv]
set_property top tb_simple_pg_output [get_filesets sim_1]
set_property top_lib xil_defaultlib [get_filesets sim_1]
set_property xsim.view {} [get_filesets sim_1]
set_property -name {xsim.simulate.runtime} -value {60us} -objects [get_filesets sim_1]
# simple_pg_load_ctrl.v was auto-disabled while nothing instantiated it (Stage 6A).
set_property is_enabled true [get_files [file join $root rtl/simple_pg_load_ctrl.v]]

# Block design: Zynq PS (100 MHz pl_clk0, DDR disabled, M_AXI_HPM0_FPD 32-bit)
# + simple_pg_output + AXI GPIO (Stage 6B).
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
    CONFIG.PSU__USE__M_AXI_GP0 1 \
    CONFIG.PSU__MAXIGP0__DATA_WIDTH 32 \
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
# ---- Stage 6B: AXI GPIO control path, all on pl_clk0 (100 MHz).
#
#   ps/M_AXI_HPM0_FPD -> ps8_0_axi_periph (AXI Interconnect) -> axi_gpio_0/S_AXI
#   axi_gpio_0 ch1 (7 out): [4:0] requested_taps, [5] load_request, [6] reset
#   axi_gpio_0 ch2 (5 in) : [4:0] applied_taps
proc cell_once {name vlnv} {
    set c [get_bd_cells -quiet $name]
    if {[llength $c] == 0} { set c [create_bd_cell -type ip -vlnv $vlnv $name] }
    return $c
}
proc net_once {from to} {
    if {[llength [get_bd_nets -quiet -of_objects [get_bd_pins $to]]] == 0} {
        connect_bd_net [get_bd_pins $from] [get_bd_pins $to]
    }
}

set rst  [cell_once rst_ps8_0_100M  xilinx.com:ip:proc_sys_reset:5.0]
set ic   [cell_once ps8_0_axi_periph xilinx.com:ip:axi_interconnect:2.1]
set gpio [cell_once axi_gpio_0      xilinx.com:ip:axi_gpio:2.0]
set_property -dict [list CONFIG.NUM_MI 1] $ic
set_property -dict [list \
    CONFIG.C_IS_DUAL 1 \
    CONFIG.C_ALL_OUTPUTS 1 \
    CONFIG.C_GPIO_WIDTH 7 \
    CONFIG.C_DOUT_DEFAULT 0x00000000 \
    CONFIG.C_ALL_INPUTS_2 1 \
    CONFIG.C_GPIO2_WIDTH 5 \
    CONFIG.C_INTERRUPT_PRESENT 0] $gpio

# Clock: everything on pl_clk0.
foreach pin {ps/maxihpm0_fpd_aclk rst_ps8_0_100M/slowest_sync_clk
             ps8_0_axi_periph/ACLK ps8_0_axi_periph/S00_ACLK ps8_0_axi_periph/M00_ACLK
             axi_gpio_0/s_axi_aclk} {
    net_once ps/pl_clk0 $pin
}
# Reset: pl_resetn0 -> Processor System Reset -> interconnect and GPIO.
net_once ps/pl_resetn0 rst_ps8_0_100M/ext_reset_in
net_once rst_ps8_0_100M/interconnect_aresetn ps8_0_axi_periph/ARESETN
foreach pin {ps8_0_axi_periph/S00_ARESETN ps8_0_axi_periph/M00_ARESETN axi_gpio_0/s_axi_aresetn} {
    net_once rst_ps8_0_100M/peripheral_aresetn $pin
}
# AXI.
if {[llength [get_bd_intf_nets -quiet -of_objects [get_bd_intf_pins ps/M_AXI_HPM0_FPD]]] == 0} {
    connect_bd_intf_net [get_bd_intf_pins ps/M_AXI_HPM0_FPD] [get_bd_intf_pins ps8_0_axi_periph/S00_AXI]
    connect_bd_intf_net [get_bd_intf_pins ps8_0_axi_periph/M00_AXI] [get_bd_intf_pins axi_gpio_0/S_AXI]
}
# GPIO channel 1 -> three Slice blocks -> named control ports.
foreach {name from to} {gpio_requested_taps 4 0  gpio_load_request 5 5  gpio_reset 6 6} {
    set sl [cell_once $name xilinx.com:ip:xlslice:1.0]
    set_property -dict [list CONFIG.DIN_WIDTH 7 CONFIG.DIN_FROM $from CONFIG.DIN_TO $to \
                             CONFIG.DOUT_WIDTH [expr {$from - $to + 1}]] $sl
    net_once axi_gpio_0/gpio_io_o $name/Din
}
net_once gpio_requested_taps/Dout output_path/requested_taps
net_once gpio_load_request/Dout   output_path/load_request
net_once gpio_reset/Dout          output_path/reset
# GPIO channel 2 <- applied_taps.
net_once output_path/applied_taps axi_gpio_0/gpio2_io_i

# Address map: AXI GPIO at the start of the HPM0_FPD window.
set seg [get_bd_addr_segs -quiet ps/Data/SEG_axi_gpio_0_Reg]
if {[llength $seg] == 0} {
    assign_bd_address [get_bd_addr_segs axi_gpio_0/S_AXI/Reg]
    set seg [get_bd_addr_segs ps/Data/SEG_axi_gpio_0_Reg]
}
set_property offset 0xA0000000 $seg
set_property range 64K $seg

validate_bd_design
save_bd_design
set bd [get_files */${system}.bd]
set_property synth_checkpoint_mode None $bd
generate_target all $bd
# Refresh the simulation copies of the block design (simplePG.ip_user_files),
# used by full-system testbenches such as tb_system_axi.
export_ip_user_files -of_objects $bd -no_script -sync -force -quiet

# The wrapper is imported into simplePG.srcs so it is committed with the project.
# It is regenerated every time so that it matches the block design ports.
make_wrapper -files $bd -top -import -force
set_property top ${system}_wrapper [get_filesets sources_1]
update_compile_order -fileset sources_1
update_compile_order -fileset sim_1
close_project
