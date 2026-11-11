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

    // 500 MHz clock: period = 2 ns
    always #1 sample_clk = ~sample_clk;

    initial begin
        // Initial delay
        // Wait until Vivado's 100 ns GSR has finished
        #120.5;

        // First event at a random offset
        #0.75;
        event_in = 1'b1;
        $display("Event 1 at %0t", $time);

        #0.4;
        event_in = 1'b0;

        // Wait before the next event
        #30;

        // Second event at a random offset
        #0.75;
        event_in = 1'b1;
        $display("Event 2 at %0t", $time);

        #0.4;
        event_in = 1'b0;

        // Wait for the decoder and adder pipelines
        #150;

        $finish;
    end

endmodule

