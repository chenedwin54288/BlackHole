`timescale 1ns / 1ps

module tb_tdl_four_bank;

    reg event_in  = 1'b0;
    reg sample_clk = 1'b0;

    wire [11:0] cal_input;

    // Device Under Test
    tdl_four_bank #(
        .NUM_CARRY(60)
    ) dut (
        .event_in(event_in),
        .sample_clk(sample_clk),
        .cal_input(cal_input)
    );

    // 125 MHz clock: period = 8 ns
    always #4 sample_clk = ~sample_clk;

    initial begin
        // Initial delay
        #20;

        // First event at a random offset
        #($urandom_range(1, 7));
        event_in = 1'b1;
        $display("Event 1 at %0t", $time);

        #12;
        event_in = 1'b0;

        // Wait before the next event
        #30;

        // Second event at a random offset
        #($urandom_range(1, 7));
        event_in = 1'b1;
        $display("Event 2 at %0t", $time);

        #12;
        event_in = 1'b0;

        // Wait for the decoder and adder pipelines
        #150;

        $finish;
    end

endmodule

//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2026/11/11 02:02:19
// Design Name: 
// Module Name: tb_tdl_four_bank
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

module tb_tdl_four_bank;

    reg event_in  = 1'b0;
    reg sample_clk = 1'b0;

    wire [11:0] cal_input;

    // Device Under Test
    tdl_four_bank #(
        .NUM_CARRY(60)
    ) dut (
        .event_in(event_in),
        .sample_clk(sample_clk),
        .cal_input(cal_input)
    );

    // 125 MHz clock: period = 8 ns
    always #4 sample_clk = ~sample_clk;

    initial begin
        // Initial delay
        #20;

        // First event at a random offset
        #($urandom_range(1, 7));
        event_in = 1'b1;
        $display("Event 1 at %0t", $time);

        #12;
        event_in = 1'b0;

        // Wait before the next event
        #30;

        // Second event at a random offset
        #($urandom_range(1, 7));
        event_in = 1'b1;
        $display("Event 2 at %0t", $time);

        #12;
        event_in = 1'b0;

        // Wait for the decoder and adder pipelines
        #150;

        $finish;
    end

endmodule

