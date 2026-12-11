//Copyright 1986-2020 Xilinx, Inc. All Rights Reserved.
//--------------------------------------------------------------------------------
//Tool Version: Vivado v.2020.2 (win64) Build 3064766 Wed Nov 18 09:12:45 MST 2020
//Date        : Fri Dec 11 08:39:26 2026
//Host        : edwin running 64-bit major release  (build 9200)
//Command     : generate_target system_wrapper.bd
//Design      : system_wrapper
//Purpose     : IP block netlist
//--------------------------------------------------------------------------------
`timescale 1 ps / 1 ps

module system_wrapper
   (delayed_out,
    ref_out);
  output delayed_out;
  output ref_out;

  wire delayed_out;
  wire ref_out;

  system system_i
       (.delayed_out(delayed_out),
        .ref_out(ref_out));
endmodule
