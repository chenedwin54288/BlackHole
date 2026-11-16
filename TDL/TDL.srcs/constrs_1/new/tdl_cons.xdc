# Physical event input: Ultra96-V2 J5 pin 5 is HD_GPIO_1, connected to FPGA
# package pin F8 in 1.8 V PL bank 26. PACKAGE_PIN chooses the pin; IOSTANDARD
# tells Vivado the required electrical signaling level for that port.
set_property PACKAGE_PIN F8 [get_ports event_in]
set_property IOSTANDARD LVCMOS18 [get_ports event_in]

# Tell static timing analysis that the current external sample_clk input has a
# 2 ns period (500 MHz). create_clock does not generate a clock in the FPGA or
# assign a board pin. Replace this constraint when the RTL uses an internal
# PS/PL clock instead. event_in is asynchronous to this clock; without an
# external arrival specification, its path to the tap registers is not checked
# as a conventional input-to-register setup path.
create_clock -name sample_clk -period 2.000 [get_ports sample_clk]

# F8 is in clock region X0Y2 (slice rows Y120..Y179). From left to right:
# sum0 | TDL0 | sum1 | TDL1 | TDL2 | sum2 | TDL3 | sum3.
# Each TDL gets one full-height slice column for its 60 CARRY8s and 480 tap
# capture FFs. Each sum1s decoder gets an adjacent five-column slice lane.
#
# For each block: 
# - create_pblock names the region; 
# - resize_pblock sets its slice rectangle
# - add_cells_to_pblock selects the entire RTL instance hierarchy,including its descendant logic
# - IS_SOFT FALSE requires its slice logic to stay inside that rectangle. 
# These rules place cells, not the connecting nets,
# and they do not equalize the four event-input routing delays.

# Bank 0: decoder on the left of the delay chain.
create_pblock pb_sum0
resize_pblock [get_pblocks pb_sum0] -add {SLICE_X3Y120:SLICE_X7Y179}
add_cells_to_pblock [get_pblocks pb_sum0] [get_cells sum0]
set_property IS_SOFT FALSE [get_pblocks pb_sum0]

create_pblock pb_tdl0
resize_pblock [get_pblocks pb_tdl0] -add {SLICE_X8Y120:SLICE_X8Y179}
add_cells_to_pblock [get_pblocks pb_tdl0] [get_cells u_tdl0]
set_property IS_SOFT FALSE [get_pblocks pb_tdl0]

# Bank 1: decoder on the left of the delay chain.
create_pblock pb_sum1
resize_pblock [get_pblocks pb_sum1] -add {SLICE_X9Y120:SLICE_X13Y179}
add_cells_to_pblock [get_pblocks pb_sum1] [get_cells sum1]
set_property IS_SOFT FALSE [get_pblocks pb_sum1]

create_pblock pb_tdl1
resize_pblock [get_pblocks pb_tdl1] -add {SLICE_X14Y120:SLICE_X14Y179}
add_cells_to_pblock [get_pblocks pb_tdl1] [get_cells u_tdl1]
set_property IS_SOFT FALSE [get_pblocks pb_tdl1]

# Bank 2: delay chain on the left of its decoder.
create_pblock pb_tdl2
resize_pblock [get_pblocks pb_tdl2] -add {SLICE_X15Y120:SLICE_X15Y179}
add_cells_to_pblock [get_pblocks pb_tdl2] [get_cells u_tdl2]
set_property IS_SOFT FALSE [get_pblocks pb_tdl2]

create_pblock pb_sum2
resize_pblock [get_pblocks pb_sum2] -add {SLICE_X16Y120:SLICE_X20Y179}
add_cells_to_pblock [get_pblocks pb_sum2] [get_cells sum2]
set_property IS_SOFT FALSE [get_pblocks pb_sum2]

# Bank 3: delay chain on the left of its decoder.
create_pblock pb_tdl3
resize_pblock [get_pblocks pb_tdl3] -add {SLICE_X21Y120:SLICE_X21Y179}
add_cells_to_pblock [get_pblocks pb_tdl3] [get_cells u_tdl3]
set_property IS_SOFT FALSE [get_pblocks pb_tdl3]

create_pblock pb_sum3
resize_pblock [get_pblocks pb_sum3] -add {SLICE_X22Y120:SLICE_X26Y179}
add_cells_to_pblock [get_pblocks pb_sum3] [get_cells sum3]
set_property IS_SOFT FALSE [get_pblocks pb_sum3]

# Put merge2, which combines the four decoded results, in a small slice area
# at the top of X0Y1 (Y105..Y119), immediately below the X0Y2 bank regions.
create_pblock pb_merge
resize_pblock [get_pblocks pb_merge] -add {SLICE_X12Y105:SLICE_X16Y119}
add_cells_to_pblock [get_pblocks pb_merge] [get_cells mg2]
set_property IS_SOFT FALSE [get_pblocks pb_merge]
