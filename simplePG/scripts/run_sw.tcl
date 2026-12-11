# Stage 6C: program the Ultra96-V2 over JTAG and run the bare-metal program.
# NOT TESTED ON HARDWARE YET.
# Usage (from the simplePG folder, board powered, boot mode = JTAG):
#   C:/Xilinx/Vitis/2020.2/bin/xsct.bat scripts/run_sw.tcl
# Open a serial terminal on the adapter's UART (115200 8N1) before running.
set root [file normalize [file join [file dirname [info script]] ..]]
set ws   [file join $root sw workspace]
set bit  [lindex [glob [file join $ws simple_pg_platform hw *.bit]] 0]
set init [file join $ws simple_pg_platform hw psu_init.tcl]
set elf  [file join $ws simple_pg_taps Debug simple_pg_taps.elf]

connect
targets -set -nocase -filter {name =~ "*PSU*"}
rst -system
after 1000

# 1. Configure the PL (bitstream).
targets -set -nocase -filter {name =~ "*PSU*"}
fpga -file $bit

# 2. Initialize the PS: clocks (pl_clk0 = 100 MHz), MIO, UART, OCM, then
#    remove the PS-PL isolation and release pl_resetn0.
source $init
psu_init
after 1000
psu_ps_pl_isolation_removal
after 1000
psu_ps_pl_reset_config

# 3. Load and start the program on Cortex-A53 #0.
targets -set -nocase -filter {name =~ "*Cortex-A53 #0*"}
rst -processor
dow $elf
con
puts "Running $elf. Use the serial terminal: g | s <0..31> | r"
