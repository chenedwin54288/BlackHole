`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2026/09/25 22:11:22
// Design Name: 
// Module Name: tsu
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

module RisingEdge_DFlipFlop #(
    parameter MAX_BITS = 31
) (
    input wire clk,
    input wire [MAX_BITS:0] D,
    input wire enable, 
    output reg [MAX_BITS:0] Q
);
    
    always @(posedge clk) begin
        if (enable) begin
            Q <= D;
        end 
    end

endmodule


// Synchronization Chain
module synchronize(
    input clk, 
    input pcs, 
    output rising_e_enable, 
    output falling_e_enable
); 
    wire sc_1, sc_2, sc_3, sc_4, sc_5, sc_6;
   
    RisingEdge_DFlipFlop #(0) ff1 (.clk(clk), .D(pcs), .enable(1'b1), .Q(sc_1));
    RisingEdge_DFlipFlop #(0) ff2 (.clk(clk), .D(pcs), .enable(1'b1), .Q(sc_2));
    RisingEdge_DFlipFlop #(0) ff3 (.clk(clk), .D(sc_1), .enable(1'b1), .Q(sc_3));
    RisingEdge_DFlipFlop #(0) ff4 (.clk(clk), .D(sc_2), .enable(1'b1), .Q(sc_4));
    RisingEdge_DFlipFlop #(0) ff5 (.clk(clk), .D(sc_3), .enable(1'b1), .Q(sc_5));
    RisingEdge_DFlipFlop #(0) ff6 (.clk(clk), .D(sc_4), .enable(1'b1), .Q(sc_6));
    assign rising_e_enable  = sc_5 & ~sc_3; 
    assign falling_e_enable = sc_6 & ~sc_4; 
endmodule


// In this module, we assume that Pulse Extender is connected externally
module tsu(
    input clk, 
    input pcs, 
    output reg [31:0] rising_edge, 
    output reg [31:0] falling_edge
);

    

    

endmodule
