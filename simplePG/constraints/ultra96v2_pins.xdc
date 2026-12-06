# Avnet Ultra96-V2 Hardware User Guide v1.3, Table 8 (HP bank 65, 1.2 V) and
# Table 25 (High Speed Expansion Connector J4).
#
# ref_out     : J4 pin 8  = CSI0_D0_P = N5 (IO_L8P_T1L_N2_AD5P_65)
# delayed_out : J4 pin 14 = CSI0_D1_P = M2 (IO_L9P_T1L_N4_AD12P_65)
# Ground      : J4 pin 6 and J4 pin 12 (pin 12 lies between the two outputs).
#
# Both outputs are the P side of two different differential pairs, so they are
# not routed as a coupled pair. The N sides (N4 = J4 pin 10, M1 = J4 pin 16) are unused.
set_property -dict {PACKAGE_PIN N5 IOSTANDARD LVCMOS12 DRIVE 4 SLEW SLOW} [get_ports ref_out]
set_property -dict {PACKAGE_PIN M2 IOSTANDARD LVCMOS12 DRIVE 4 SLEW SLOW} [get_ports delayed_out]
