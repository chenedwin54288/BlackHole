`timescale 1ns/1ps

// Stage 4 testbench: PWM -> ODDRE1 -> ODELAYE3 -> OBUF.
// Checks reset, the one-cycle ODDRE1 latency, the ODELAYE3 tap setting and
// delay, pulse width and period.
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

    // Delay added by ODELAYE3 in the Vivado 2020.2 ULTRASCALE_PLUS simulation
    // model (unisims/ODELAYE3.v), in ps:
    //   taps[2:0]*4 + taps[8:3]*32 + 60 + 32 (intrinsic) + 32 (ODATAIN) + 20 (DATAOUT)
    // These are model constants, NOT the hardware tap delay (measured in Stage 7).
    function automatic real model_delay_ns(input [8:0] taps);
        return (taps[2:0]*4 + taps[8:3]*32 + 60 + 32 + 32 + 20) / 1000.0;
    endfunction

    task automatic check_delay;
        realtime in_rise, out_rise;
        if (dut.applied_taps !== dut.TAPS) $fatal(1, "CNTVALUEOUT does not match TAPS");
        @(posedge dut.pulse_ddr);
        in_rise = $realtime;
        @(posedge pulse_out);
        out_rise = $realtime;
        $display("INFO: CNTVALUEOUT = %0d taps, ODDRE1 -> pin delay = %0.3f ns (model expects %0.3f ns)",
                 dut.applied_taps, out_rise - in_rise, model_delay_ns(dut.TAPS));
        if (!near(out_rise - in_rise, model_delay_ns(dut.TAPS)))
            $fatal(1, "ODELAYE3 delay does not match the simulation model");
    endtask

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
        check_delay();
        repeat (3) check_pulse();
        $display("PASS: 50 ns high, 1000 ns period through ODDRE1 and ODELAYE3");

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
        $display("PASS: all Stage 4 checks");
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
