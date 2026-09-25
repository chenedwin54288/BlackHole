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


// Synchronization Chain
module synchronize(
    input clk, 
    input pcs, 
    input rst,             
    output rising_e_enable, 
    output falling_e_enable
); 
    wire sc_1, sc_2, sc_3, sc_4, sc_5, sc_6;
   
    RisingEdge_DFlipFlop #(0) ff1 (.clk(clk), .D(pcs),  .enable(1'b1), .rst(rst), .Q(sc_1));
    RisingEdge_DFlipFlop #(0) ff2 (.clk(clk), .D(pcs),  .enable(1'b1), .rst(rst), .Q(sc_2));
    RisingEdge_DFlipFlop #(0) ff3 (.clk(clk), .D(sc_1), .enable(1'b1), .rst(rst), .Q(sc_3));
    RisingEdge_DFlipFlop #(0) ff4 (.clk(clk), .D(sc_2), .enable(1'b1), .rst(rst), .Q(sc_4));
    RisingEdge_DFlipFlop #(0) ff5 (.clk(clk), .D(sc_3), .enable(1'b1), .rst(rst), .Q(sc_5));
    RisingEdge_DFlipFlop #(0) ff6 (.clk(clk), .D(sc_4), .enable(1'b1), .rst(rst), .Q(sc_6));
    
    assign rising_e_enable  = ~sc_5 & sc_3; 
    assign falling_e_enable = ~sc_6 & sc_4; 
endmodule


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



// In this module, we assume that Pulse Extender is connected externally
module tsu #(
    parameter MAX_BITS = 31
)(
    input clk, 
    input pcs, 
    input rst,
    output reg [MAX_BITS:0] rising_edge, 
    output reg [MAX_BITS:0] falling_edge
);
    
    wire [MAX_BITS:0] cntr_r_to_f;
    wire [MAX_BITS:0] cntr_f_to_ff;
    wire rising_e_enable;
    wire falling_e_enable;
    wire [MAX_BITS:0] dreg_f1_to_f2;
    
    synchronize sync ( 
        .clk(clk), 
        .pcs(pcs), 
        .rst(rst),             
        .rising_e_enable(rising_e_enable), 
        .falling_e_enable(falling_e_enable)
    );
    
    cntr_r cntrr (
        .clk(clk), 
        .rst(rst),
        .Q(cntr_r_to_f)
    );
    
    cntr_f cntrf (
        .clk(clk),
        .rst(rst),
        .D(cntr_r_to_f),
        .Q(cntr_f_to_ff)
    );
    
    RisingEdge_DFlipFlop #(MAX_BITS) dregR (
        .clk(clk), 
        .D(cntr_r_to_f),  
        .enable(rising_e_enable), 
        .rst(rst), 
        .Q(rising_edge)
    );
    
    RisingEdge_DFlipFlop #(MAX_BITS) dregF1 (
        .clk(clk), 
        .D(cntr_f_to_ff),  
        .enable(falling_e_enable), 
        .rst(rst), 
        .Q(dreg_f1_to_f2)
    );
    
    RisingEdge_DFlipFlop #(MAX_BITS) dregF2 (
        .clk(clk), 
        .D(dreg_f1_to_f2),  
        .enable(1'b1), 
        .rst(rst), 
        .Q(falling_edge)
    );
    
     
endmodule
