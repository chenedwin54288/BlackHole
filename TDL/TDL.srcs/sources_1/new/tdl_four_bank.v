`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2026/11/10 18:17:53
// Design Name: 
// Module Name: tdl_four_bank
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////


module tdl_four_bank #(
    parameter integer NUM_CARRY = 60
)(
    input wire event_in,
    input wire sample_clk,

    output wire [NUM_CARRY*8-1:0] taps0,
    output wire [NUM_CARRY*8-1:0] taps1,
    output wire [NUM_CARRY*8-1:0] taps2,
    output wire [NUM_CARRY*8-1:0] taps3
);

    // TDL1
    tdl_physical #(.NUM_CARRY(NUM_CARRY)) u_tdl0 (
        .event_in(event_in),
        .sample_clk(sample_clk),
        .taps_sampled(taps0)
    );

    // TDL2
    tdl_physical #(.NUM_CARRY(NUM_CARRY)) u_tdl1 (
        .event_in(event_in),
        .sample_clk(sample_clk),
        .taps_sampled(taps1)
    );

    // TDL3
    tdl_physical #(.NUM_CARRY(NUM_CARRY)) u_tdl2 (
        .event_in(event_in),
        .sample_clk(sample_clk),
        .taps_sampled(taps2)
    );

    // TDL4
    tdl_physical #(.NUM_CARRY(NUM_CARRY)) u_tdl3 (
        .event_in(event_in),
        .sample_clk(sample_clk),
        .taps_sampled(taps3)
    );

endmodule
