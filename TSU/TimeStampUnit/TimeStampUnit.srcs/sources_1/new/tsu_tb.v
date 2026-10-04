`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2026/09/26 01:14:05
// Design Name: 
// Module Name: tsu_tb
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


module tsu_tb;

    parameter MAX_BITS = 31;

    reg clk;
    reg pcs;
    reg rst;

    wire [MAX_BITS:0] rising_edge;
    wire [MAX_BITS:0] falling_edge;

    // Instantiate the design under test
    tsu #(
        .MAX_BITS(MAX_BITS)
    ) dut (
        .clk(clk),
        .pcs(pcs),
        .rst(rst),
        .rising_edge(rising_edge),
        .falling_edge(falling_edge)
    );

    // Generate clock
    // Period = 8 ns
    // Frequency = 125 MHz
    initial begin
        clk = 0;

        forever begin
            #4 clk = ~clk;
        end
    end

    // Generate test inputs
    initial begin

        // Initial values
        rst = 1;
        pcs = 0;

        // Wait 16 ns
        #16;

        // Release reset
        rst = 0;

        // Wait
        #30;
              
        
        // ---------------------------------------------------------------------------------------
        // Rising edge of pcs, assume it is 10ns
        pcs = 1;
        #5;
        pcs = 0;
        #5
        
        #2
        
        // dont do anything for a while
        #30;

        // Rising edge of pcs, assume it is 10ns
        pcs = 1;
        #5;
        pcs = 0;
        #5
        
        #2
        
        // dont do anything for a while
        #30;
        
        // End simulation
        $finish;
    end

endmodule
