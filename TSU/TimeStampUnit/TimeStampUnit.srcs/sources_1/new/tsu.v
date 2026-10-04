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

// In this module, we assume that Pulse Extender is connected externally
module tsu #(
    parameter MAX_BITS = 31
)(
    input clk, 
    input pcs, 
    input rst,
    output wire [MAX_BITS:0] rising_edge, 
    output wire [MAX_BITS:0] falling_edge
);
    
    wire [MAX_BITS:0] cntr_r_to_f;
    wire [MAX_BITS:0] cntr_f_to_ff;
    wire rising_e_enable;
    wire falling_e_enable;
    wire [MAX_BITS:0] dreg_f1_to_f2;
    wire pcs_extended;
    
    pcs_extender #(3) pcsext(
        .clk(clk),
        .rst(rst),
        .pulse_in(pcs),        
        .pulse_out(pcs_extended)
    );
    
    synchronize sync ( 
        .clk(clk), 
        .pcs_ext(pcs_extended), 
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
    
    RisingEdge_DFlipFlop_Sync #(MAX_BITS) dregR (
        .clk(clk), 
        .D(cntr_r_to_f),  
        .enable(rising_e_enable), 
        .rst(rst), 
        .Q(rising_edge)
    );
    
    NegativeEdge_DFlipFlop_Sync #(MAX_BITS) dregF1 (
        .clk(clk), 
        .D(cntr_f_to_ff),  
        .enable(falling_e_enable), 
        .rst(rst), 
        .Q(dreg_f1_to_f2)
    );
    
    RisingEdge_DFlipFlop_Sync #(MAX_BITS) dregF2 (
        .clk(clk), 
        .D(dreg_f1_to_f2),  
        .enable(1'b1), 
        .rst(rst), 
        .Q(falling_edge)
    );
    
endmodule
