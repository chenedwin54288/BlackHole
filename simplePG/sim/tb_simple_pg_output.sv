`timescale 1ns/1ps

// Stage 5 testbench: one PWM -> two identical channels (ODDRE1 -> ODELAYE3 -> OBUF).
// Reference channel: 0 taps. Delayed channel: 20 taps.
// Checks reset, tap readback, per-channel delay, relative rising and falling
// edge delay, pulse width and period of both outputs.
module tb_simple_pg_output;
    logic clk = 0;
    logic pl_resetn = 1;
    wire  ref_out, delayed_out;
    bit   done = 0;

    simple_pg_output dut (
        .clk100      (clk),
        .pl_resetn   (pl_resetn),
        .ref_out     (ref_out),
        .delayed_out (delayed_out)
    );

    always #5 clk = ~clk;   // 100 MHz

    function automatic bit near(realtime a, realtime b);
        return (a - b < 0.001) && (b - a < 0.001);
    endfunction

    // Delay added by ODELAYE3 in the Vivado 2020.2 ULTRASCALE_PLUS simulation
    // model (unisims/ODELAYE3.v), in ns:
    //   taps[2:0]*4 + taps[8:3]*32 + 60 + 32 (intrinsic) + 32 (ODATAIN) + 20 (DATAOUT)  [ps]
    // These are model constants, NOT the hardware tap delay (measured in Stage 7).
    function automatic real model_delay_ns(input [8:0] taps);
        return (taps[2:0]*4 + taps[8:3]*32 + 60 + 32 + 32 + 20) / 1000.0;
    endfunction

    // PWM register -> pin: one clock cycle plus small model delays (< 1 ns).
    task automatic check_latency;
        realtime pwm_rise, ref_rise;
        @(posedge dut.pulse);
        pwm_rise = $realtime;
        @(posedge ref_out);
        ref_rise = $realtime;
        $display("INFO: PWM register -> ref_out latency = %0.3f ns", ref_rise - pwm_rise);
        if (ref_rise - pwm_rise < 10.0 || ref_rise - pwm_rise >= 11.0)
            $fatal(1, "ODDRE1 latency is not one clock cycle");
    endtask

    // ODDRE1 output -> pin delay of one channel, compared with the model.
    // ch = 0: reference channel, ch = 1: delayed channel.
    task automatic check_channel_delay(input int ch);
        realtime t_in, t_out;
        string   name     = ch ? "delayed" : "ref";
        bit [8:0] taps     = ch ? dut.DELAYED_TAPS : dut.REF_TAPS;
        bit [8:0] readback = ch ? dut.delayed_applied_taps : dut.ref_applied_taps;
        if (readback !== taps) $fatal(1, "%s: CNTVALUEOUT = %0d, expected %0d", name, readback, taps);
        if (ch) begin
            @(posedge dut.delayed_channel.pulse_ddr); t_in  = $realtime;
            @(posedge delayed_out);                   t_out = $realtime;
        end else begin
            @(posedge dut.ref_channel.pulse_ddr);     t_in  = $realtime;
            @(posedge ref_out);                       t_out = $realtime;
        end
        $display("INFO: %s: CNTVALUEOUT = %0d taps, ODDRE1 -> pin = %0.3f ns (model %0.3f ns)",
                 name, readback, t_out - t_in, model_delay_ns(taps));
        if (!near(t_out - t_in, model_delay_ns(taps))) $fatal(1, "%s: delay does not match model", name);
    endtask

    // Relative delay between the channels, as the scope would measure it.
    task automatic check_relative;
        realtime r_ref, r_del, f_ref, f_del, r2_ref, r2_del;
        real expected;
        expected = model_delay_ns(dut.DELAYED_TAPS) - model_delay_ns(dut.REF_TAPS);
        @(posedge ref_out);     r_ref = $realtime;
        @(posedge delayed_out); r_del = $realtime;
        @(negedge ref_out);     f_ref = $realtime;
        @(negedge delayed_out); f_del = $realtime;
        @(posedge ref_out);     r2_ref = $realtime;
        @(posedge delayed_out); r2_del = $realtime;
        $display("INFO: rising delay = %0.3f ns, falling delay = %0.3f ns (model %0.3f ns)",
                 r_del - r_ref, f_del - f_ref, expected);
        $display("INFO: width ref = %0.3f ns, delayed = %0.3f ns; period ref = %0.3f ns, delayed = %0.3f ns",
                 f_ref - r_ref, f_del - r_del, r2_ref - r_ref, r2_del - r_del);
        if (!near(r_del - r_ref, expected)) $fatal(1, "Unexpected relative rising-edge delay");
        if (!near(f_del - f_ref, expected)) $fatal(1, "Unexpected relative falling-edge delay");
        if (!near(f_ref - r_ref, 50.0) || !near(f_del - r_del, 50.0)) $fatal(1, "Unexpected high time");
        if (!near(r2_ref - r_ref, 1000.0) || !near(r2_del - r_del, 1000.0)) $fatal(1, "Unexpected period");
    endtask

    initial begin
        // Power-up: both outputs low while the PWM waits for its first period.
        repeat (5) @(negedge clk);
        if (ref_out !== 1'b0 || delayed_out !== 1'b0) $fatal(1, "Outputs not low after power-up");

        check_latency();
        check_channel_delay(0);
        check_channel_delay(1);
        repeat (3) check_relative();
        $display("PASS: both channels 50 ns high, 1000 ns period, constant relative delay");

        // Assert reset in the middle of a high pulse: both pins go low without
        // waiting for a clock edge (after the ODELAYE3 model delay, < 1 ns).
        @(posedge delayed_out);
        #22;
        pl_resetn = 0;
        #1;
        if (ref_out !== 1'b0 || delayed_out !== 1'b0)
            $fatal(1, "SR did not force the outputs low asynchronously");
        $display("PASS: reset forces both pins low immediately");

        repeat (5) @(negedge clk);
        pl_resetn = 1;
        check_latency();
        check_relative();
        $display("PASS: correct pulses after reset release");
        $display("PASS: all Stage 5 checks");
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
