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
    
    output wire [11:0] cal_input
);

    localparam integer padding = 511 - NUM_CARRY*8;
    wire [NUM_CARRY*8-1:0] taps0;
    wire [NUM_CARRY*8-1:0] taps1;
    wire [NUM_CARRY*8-1:0] taps2;
    wire [NUM_CARRY*8-1:0] taps3;
    
    // TDL0
    wire [511:0] extended_tdl0;
    wire [9:0] n0;
    assign extended_tdl0 = { {padding{1'b0}}, taps0 };
    tdl_physical #(.NUM_CARRY(NUM_CARRY)) u_tdl0 (
        .event_in(event_in),
        .sample_clk(sample_clk),
        .taps_sampled(taps0)
    ); 
    
    sum1s sum0 (
        .sample_clk(sample_clk),
        .taps_in(extended_tdl0),
        .sum_bits(n0)
    );
   
    
    // TDL1
    wire [511:0] extended_tdl1;
    wire [9:0] n1;
    assign extended_tdl1 = { {padding{1'b0}}, taps1 };
    tdl_physical #(.NUM_CARRY(NUM_CARRY)) u_tdl1 (
        .event_in(event_in),
        .sample_clk(sample_clk),
        .taps_sampled(taps1)
    );
    
    sum1s sum1 (
        .sample_clk(sample_clk),
        .taps_in(extended_tdl1),
        .sum_bits(n1)
    );


    // TDL2
    wire [511:0] extended_tdl2;
    wire [9:0] n2;
    assign extended_tdl2 = { {padding{1'b0}}, taps2 };
    tdl_physical #(.NUM_CARRY(NUM_CARRY)) u_tdl2 (
        .event_in(event_in),
        .sample_clk(sample_clk),
        .taps_sampled(taps2)
    );
    
    sum1s sum2 (
        .sample_clk(sample_clk),
        .taps_in(extended_tdl2),
        .sum_bits(n2)
    );


    // TDL3
    wire [511:0] extended_tdl3;
    wire [9:0] n3;
    assign extended_tdl3 = { {padding{1'b0}}, taps3 };
    tdl_physical #(.NUM_CARRY(NUM_CARRY)) u_tdl3 (
        .event_in(event_in),
        .sample_clk(sample_clk),
        .taps_sampled(taps3)
    );
    
    sum1s sum3 (
        .sample_clk(sample_clk),
        .taps_in(extended_tdl3),
        .sum_bits(n3)
    );
    
    
    // 2 stage merging
    merge2 mg2(
        .sample_clk(sample_clk),
        .n0(n0),
        .n1(n1),
        .n2(n2),
        .n3(n3),
    
        .merge_result(cal_input)
    );
    
endmodule
