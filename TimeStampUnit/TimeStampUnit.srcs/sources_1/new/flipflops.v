`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2026/09/26 00:57:31
// Design Name: 
// Module Name: flipflops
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


module RisingEdge_DFlipFlop_Sync #(
    parameter MAX_BITS = 31
) (
    input wire clk,
    input wire [MAX_BITS:0] D,
    input wire enable, 
    input wire rst,          
    output reg [MAX_BITS:0] Q
);
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            Q <= {(MAX_BITS+1){1'b0}}; 
        end else if (enable) begin
            Q <= D;
        end
    end
endmodule


module NegativeEdge_DFlipFlop_Sync #(
    parameter MAX_BITS = 31
) (
    input wire clk,
    input wire [MAX_BITS:0] D,
    input wire enable, 
    input wire rst,          
    output reg [MAX_BITS:0] Q
);
    always @(negedge clk or posedge rst) begin
        if (rst) begin
            Q <= {(MAX_BITS+1){1'b0}}; 
        end else if (enable) begin
            Q <= D;
        end
    end
endmodule