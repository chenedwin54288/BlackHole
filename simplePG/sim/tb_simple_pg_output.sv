`timescale 1ns/1ps

// Stage 3 testbench: PWM -> ODDRE1 -> OBUF.
// Checks reset, the one-cycle ODDRE1 latency, pulse width and period.
module tb_simple_pg_output;
    logic clk = 0;
    logic pl_resetn = 1;
    wire  pulse_out;
    bit   done = 0;

    simple_pg_output dut (
        .clk100    (clk),
        .pl_resetn (pl_resetn),
        .pulse_out (pulse_out)
    );

    always #5 clk = ~clk;   // 100 MHz

    // The ODDRE1 and OBUF models add a small clock-to-out delay (<1 ns).
    // The register latency itself must be exactly one 10 ns clock cycle.
    task automatic check_latency;
        realtime pwm_rise, pin_rise;
        @(posedge dut.pulse);
        pwm_rise = $realtime;
        @(posedge pulse_out);
        pin_rise = $realtime;
        $display("INFO: PWM register -> pin latency = %0.3f ns", pin_rise - pwm_rise);
        if (pin_rise - pwm_rise < 10.0 || pin_rise - pwm_rise >= 11.0)
            $fatal(1, "ODDRE1 latency is not one clock cycle");
    endtask

    function automatic bit near(realtime a, realtime b);
        return (a - b < 0.001) && (b - a < 0.001);
    endfunction

    task automatic check_pulse;
        realtime rise, fall, next_rise;
        @(posedge pulse_out);
        rise = $realtime;
        @(negedge pulse_out);
        fall = $realtime;
        @(posedge pulse_out);
        next_rise = $realtime;
        $display("INFO: high = %0.3f ns, period = %0.3f ns", fall - rise, next_rise - rise);
        // Compare with 1 ps tolerance: the 0.1 ns model delay makes exact
        // floating-point equality unreliable.
        if (!near(fall - rise, 50.0))        $fatal(1, "Unexpected high time");
        if (!near(next_rise - rise, 1000.0)) $fatal(1, "Unexpected period");
    endtask

    initial begin
        // Power-up: output must be low while the PWM waits for its first period.
        repeat (5) @(negedge clk);
        if (pulse_out !== 1'b0) $fatal(1, "Output not low after power-up");

        check_latency();
        repeat (3) check_pulse();
        $display("PASS: 50 ns high, 1000 ns period through ODDRE1");

        // Assert reset in the middle of a high pulse.
        // ODDRE1.SR must force the pin low without waiting for a clock edge.
        @(posedge pulse_out);
        #22;
        pl_resetn = 0;
        #1;
        if (pulse_out !== 1'b0) $fatal(1, "SR did not force the output low asynchronously");
        $display("PASS: reset forces the pin low immediately");

        repeat (5) @(negedge clk);
        pl_resetn = 1;
        check_latency();
        check_pulse();
        $display("PASS: correct pulses after reset release");
        $display("PASS: all Stage 3 checks");
        done = 1;
        $finish;
    end

    initial begin
        #20000;
        // XSim in Vivado can continue past $finish (e.g. a second "run all"),
        // so only report a timeout if the checks never completed.
        if (!done) $fatal(1, "Timeout");
        else       $finish;
    end
endmodule
