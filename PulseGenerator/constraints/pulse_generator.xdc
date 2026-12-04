# Ultra96-V2 J4 high-speed expansion connector, 1.2 V HP bank 65.
set_property -dict {PACKAGE_PIN N5 IOSTANDARD LVCMOS12 DRIVE 8 SLEW FAST} [get_ports trigger_out]
set_property -dict {PACKAGE_PIN M2 IOSTANDARD LVCMOS12 DRIVE 8 SLEW FAST} [get_ports reference_out]

# These two sites meet the OSERDESE3 CLK-to-CLKDIV skew limit on this part.
set_property LOC BUFGCE_DIV_X0Y1 [get_cells standalone_pulse_i/generator/inst/clock_500_buffer]
set_property LOC BUFGCE_DIV_X0Y0 [get_cells standalone_pulse_i/generator/inst/clock_250_buffer]
set_property CLOCK_DELAY_GROUP pulse_serdes_clocks [get_nets -of_objects [get_pins {
    standalone_pulse_i/generator/inst/clock_500_buffer/O
    standalone_pulse_i/generator/inst/clock_250_buffer/O
}]]
