`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2026/09/26 01:12:34
// Design Name: 
// Module Name: synchronizer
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

// Synchronization Chain
module synchronize(
    input clk, 
    input pcs_ext, 
    input rst,             
    output rising_e_enable, 
    output falling_e_enable
); 
    wire sc_1, sc_2, sc_3, sc_4, sc_5, sc_6;
   
    RisingEdge_DFlipFlop_Sync #(0) ff1 (.clk(clk), .D(pcs),  .enable(1'b1), .rst(rst), .Q(sc_1));
    RisingEdge_DFlipFlop_Sync #(0) ff3 (.clk(clk), .D(sc_1), .enable(1'b1), .rst(rst), .Q(sc_3));
    RisingEdge_DFlipFlop_Sync #(0) ff5 (.clk(clk), .D(sc_3), .enable(1'b1), .rst(rst), .Q(sc_5));
    NegativeEdge_DFlipFlop_Sync #(0) ff2 (.clk(clk), .D(pcs),  .enable(1'b1), .rst(rst), .Q(sc_2));
    NegativeEdge_DFlipFlop_Sync #(0) ff4 (.clk(clk), .D(sc_2), .enable(1'b1), .rst(rst), .Q(sc_4));
    NegativeEdge_DFlipFlop_Sync #(0) ff6 (.clk(clk), .D(sc_4), .enable(1'b1), .rst(rst), .Q(sc_6));
    
    assign rising_e_enable  = ~sc_5 & sc_3; 
    assign falling_e_enable = ~sc_6 & sc_4; 
endmodule
