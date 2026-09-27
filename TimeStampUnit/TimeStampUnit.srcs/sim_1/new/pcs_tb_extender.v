`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2026/09/27 18:43:16
// Design Name: 
// Module Name: pcs_tb_extender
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


module pcs_tb_extender;
    parameter STRETCH = 1;

    reg clk;
    reg pcs;
    reg rst;
    
    wire pcs_extended;
    
    // Instantiate the design under test
    pcs_extender #(
        .STRETCH(STRETCH)
    ) dut (
        .clk(clk),
        .rst(rst),
        .pulse_in(pcs),
        .pulse_out(pcs_extended)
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
        // Rising edge of pcs, assume it is 1ns, on the clk rising edge
        pcs = 1;
        #1;
        pcs = 0;
        #9
        
        #2
        
        // dont do anything for a while
        #30;

        // Rising edge of pcs, assume it is 1ns, clk rising edge < falling_edge
        #2;
        pcs = 1;
        #1;
        pcs = 0;
        #1;
        pcs = 1;
        #1;
        pcs = 0;
         
        #5
        
        #2
        
        // dont do anything for a while
        #30;
        
        // End simulation
        $finish;
    end

endmodule
