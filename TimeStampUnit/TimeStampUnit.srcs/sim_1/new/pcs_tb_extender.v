`timescale 1ns / 1ps

module pcs_tb_extender;
    parameter STRETCH = 3;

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

    // Clock Generation (Period = 8 ns, Frequency = 125 MHz)
    initial begin
        clk = 0;
        forever begin
            #4 clk = ~clk;
        end
    end

    // Test sequence execution
    initial begin
        // ---------------------------------------------------------------------
        // 1. Initial Reset Phase
        // ---------------------------------------------------------------------
        rst = 1;
        pcs = 0;
        #16;
        rst = 0;
        #32;

        // ---------------------------------------------------------------------
        // 2. Standard Pulse Stretch Test
        // ---------------------------------------------------------------------
        $display("[%0t ns] Test 1: Single Pulse Test", $time);
        @(posedge clk);
        pcs <= 1;
        @(posedge clk);
        pcs <= 0;
        
        // Wait until module returns to IDLE
        wait(pcs_extended == 0);
        #24;

        // ---------------------------------------------------------------------
        // 3. Re-triggering Test Case (Pulse arrives while ENF 0f STRETCHING)
        // ---------------------------------------------------------------------
        $display("[%0t ns] Test 2: Re-triggering Test (Pulse during STRETCHING)", $time);
        
        // Initial trigger pulse
        @(posedge clk);
        pcs <= 1;
        @(posedge clk);
        pcs <= 0;
        
        // Wait 2 clock cycles (module is in STRETCHING state mid-way)
        repeat (2) @(posedge clk);
        
        // Re-trigger with a second pulse during active stretch
        $display("[%0t ns] Injecting second pulse while STRETCHING...", $time);
        pcs <= 1;
        @(posedge clk);
        pcs <= 0;

        // Observe re-triggered extended pulse duration
        wait(pcs_extended == 0);
        $display("[%0t ns] Pulse extender returned to IDLE.", $time);
        #40;
        
        // ---------------------------------------------------------------------
        // 4. Re-triggering Test Case (Pulse arrives while IN STRETCHING)
        // ---------------------------------------------------------------------
        $display("[%0t ns] Test 2: Re-triggering Test (Pulse during STRETCHING)", $time);
        
        // Initial trigger pulse
        @(posedge clk);
        pcs <= 1;
        @(posedge clk);
        pcs <= 0;
        
        // Wait 1 clock cycle (module is in STRETCHING state mid-way)
        repeat (1) @(posedge clk);
        
        // Re-trigger with a second pulse during active stretch
        $display("[%0t ns] Injecting second pulse while STRETCHING...", $time);
        pcs <= 1;
        @(posedge clk);
        pcs <= 0;

        // Observe re-triggered extended pulse duration
        wait(pcs_extended == 0);
        $display("[%0t ns] Pulse extender returned to IDLE.", $time);
        #40;

        // ---------------------------------------------------------------------
        // 4. Glitch / Short Pulse Test
        // ---------------------------------------------------------------------
        $display("[%0t ns] Test 3: Sub-cycle glitch pulse test", $time);
        #2;
        pcs = 1;
        #1;
        pcs = 0;
        #1;
        pcs = 1;
        #1;
        pcs = 0;
        #30;

        // End simulation
        $display("[%0t ns] All tests completed.", $time);
        $finish;
    end

    // Optional real-time output monitor
    always @(posedge clk) begin
        if (!rst) begin
            $display("[%0t ns] clk_edge | pulse_in = %b | pulse_out = %b | state = %b | cnt = %d", 
                     $time, pcs, pcs_extended, dut.state, dut.cnt);
        end
    end

endmodule