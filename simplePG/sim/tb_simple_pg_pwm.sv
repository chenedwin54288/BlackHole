`timescale 1ns/1ps

module tb_simple_pg_pwm;
    localparam int EXPECTED_WIDTH_NS = 40;
    localparam int EXPECTED_PERIOD_NS = 100;
    localparam int CLOCK_PERIOD_NS = 10;

    logic clk = 1'b0;
    logic rstn = 1'b0;
    wire pulse;

    realtime rising_edge_ns;
    realtime width_ns;
    realtime period_ns;

    simple_pg_pwm #(
        .PULSE_WIDTH (EXPECTED_WIDTH_NS / CLOCK_PERIOD_NS),
        .PULSE_PERIOD (EXPECTED_PERIOD_NS / CLOCK_PERIOD_NS)
    ) dut (
        .clk   (clk),
        .rstn  (rstn),
        .pulse (pulse)
    );

    // clock is 100 MHz -> 10ns period
    always #5 clk = ~clk;

    initial begin
        #10000;
        $fatal(1, "PWM verification timed out");
    end

    initial begin
        repeat (3) @(posedge clk);
        // Check the registered output and release reset away from a sampling edge.
        @(negedge clk);
        if (pulse !== 1'b0)
            $fatal(1, "PWM output must be low during reset");
        rstn = 1'b1;

        @(posedge pulse);
        rising_edge_ns = $realtime;
        for (int pulse_number = 1; pulse_number <= 3; pulse_number++) begin
            @(negedge pulse);
            width_ns = $realtime - rising_edge_ns;
            if (width_ns != EXPECTED_WIDTH_NS)
                $fatal(1, "Pulse %0d high time was %0.3f ns, expected %0d ns",
                       pulse_number, width_ns, EXPECTED_WIDTH_NS);

            @(posedge pulse);
            period_ns = $realtime - rising_edge_ns;
            if (period_ns != EXPECTED_PERIOD_NS)
                $fatal(1, "Pulse %0d period was %0.3f ns, expected %0d ns",
                       pulse_number, period_ns, EXPECTED_PERIOD_NS);

            $display("Pulse %0d: high time %0.3f ns, period %0.3f ns",
                     pulse_number, width_ns, period_ns);
            rising_edge_ns = $realtime;
        end

        $display("PASS: reset and three consecutive PWM pulses verified");
        $finish;
    end
endmodule
