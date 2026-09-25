`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2026/09/26 01:13:11
// Design Name: 
// Module Name: counter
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


// CNTR_R (Counter on Rising Edge)
module cntr_r #(
    parameter MAX_BITS = 31
)(
    input clk,
    input rst,                
    output reg [MAX_BITS:0] Q
);
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            Q <= {(MAX_BITS+1){1'b0}}; 
        end else begin
            Q <= Q + 1;    
        end
    end 
endmodule


// CNTR_F (Counter/Register on Falling Edge) 
module cntr_f #(
    parameter MAX_BITS = 31
)(
    input clk,
    input rst,               
    input wire [MAX_BITS:0] D,
    output reg [MAX_BITS:0] Q
);
    always @(negedge clk or posedge rst) begin
        if (rst) begin
            Q <= {(MAX_BITS+1){1'b0}}; 
        end else begin
            Q <= D;
        end
    end 
endmodule
