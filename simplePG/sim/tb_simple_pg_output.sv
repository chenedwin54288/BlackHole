`timescale 1ns/1ps

// Stage 5 / 6B testbench: one PWM -> two identical channels (ODDRE1 -> ODELAYE3 -> OBUF).
// Reference channel: 0 taps. Delayed channel: 20 taps after configuration.
// Stage 5 checks: reset, tap readback, per-channel delay, relative rising and
// falling edge delay, pulse width and period of both outputs.
// Stage 6B checks: the GPIO bit layout and the software update sequence
// (write taps, set load_request, poll applied_taps, clear load_request).
module tb_simple_pg_output;
    logic clk = 0;
    logic pl_resetn = 1;
    wire  ref_out, delayed_out;
    bit   done = 0;

    // AXI GPIO model: channel 1 = 7 output bits, channel 2 = 5 input bits.
    // Same bit layout as the block design slices.
    logic [6:0] gpio_out = 7'd0;        // GPIO_DATA  (offset 0x00)
    wire  [4:0] gpio_in;                // GPIO2_DATA (offset 0x08)
    localparam int LOAD_BIT = 5, RESET_BIT = 6;

    simple_pg_output dut (
        .clk100         (clk),
        .pl_resetn      (pl_resetn),
        .ref_out        (ref_out),
        .delayed_out    (delayed_out),
        .requested_taps (gpio_out[4:0]),
        .load_request   (gpio_out[LOAD_BIT]),
        .reset          (gpio_out[RESET_BIT]),
        .applied_taps   (gpio_in)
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
        expected = model_delay_ns(dut.delayed_applied_taps) - model_delay_ns(dut.REF_TAPS);
        // Start in the low part of the period, then wait for each edge pair in
        // parallel: at equal tap values both edges happen at the same time.
        wait (ref_out === 1'b0 && delayed_out === 1'b0);
        fork
            begin @(posedge ref_out);     r_ref = $realtime; end
            begin @(posedge delayed_out); r_del = $realtime; end
        join
        fork
            begin @(negedge ref_out);     f_ref = $realtime; end
            begin @(negedge delayed_out); f_del = $realtime; end
        join
        fork
            begin @(posedge ref_out);     r2_ref = $realtime; end
            begin @(posedge delayed_out); r2_del = $realtime; end
        join
        $display("INFO: rising delay = %0.3f ns, falling delay = %0.3f ns (model %0.3f ns)",
                 r_del - r_ref, f_del - f_ref, expected);
        $display("INFO: width ref = %0.3f ns, delayed = %0.3f ns; period ref = %0.3f ns, delayed = %0.3f ns",
                 f_ref - r_ref, f_del - r_del, r2_ref - r_ref, r2_del - r_del);
        if (!near(r_del - r_ref, expected)) $fatal(1, "Unexpected relative rising-edge delay");
        if (!near(f_del - f_ref, expected)) $fatal(1, "Unexpected relative falling-edge delay");
        if (!near(f_ref - r_ref, 50.0) || !near(f_del - r_del, 50.0)) $fatal(1, "Unexpected high time");
        if (!near(r2_ref - r_ref, 1000.0) || !near(r2_del - r_del, 1000.0)) $fatal(1, "Unexpected period");
    endtask

    // The sequence software will use in Stage 6C. Each GPIO write is applied
    // on a clock edge, as AXI GPIO does.
    task automatic gpio_write(input [6:0] value);
        @(posedge clk);
        gpio_out <= value;
    endtask

    task automatic gpio_set_taps(input [4:0] taps);
        int polls = 0;
        gpio_write({2'b00, taps});                          // 1. value, load_request = 0
        gpio_write({1'b0, 1'b1, taps});                     // 2. load_request 0 -> 1
        while (gpio_in !== taps) begin                       // 3. poll GPIO2_DATA
            repeat (10) @(posedge clk);
            polls++;
            if (polls > 1000) $fatal(1, "applied_taps did not reach %0d", taps);
        end
        gpio_write({2'b00, taps});                          // 4. load_request back to 0
        $display("INFO: GPIO set %0d taps: applied_taps = %0d after %0d polls", taps, gpio_in, polls);
    endtask

    logic [4:0] seq [5] = '{5'd5, 5'd31, 5'd0, 5'd12, 5'd12};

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

        // ---- Stage 6B: control through the GPIO bit layout
        if (gpio_in !== 5'd20) $fatal(1, "GPIO2_DATA = %0d after configuration, expected 20", gpio_in);
        foreach (seq[i]) begin
            gpio_set_taps(seq[i]);
            check_relative();          // checks the relative delay for the applied value
        end
        $display("PASS: GPIO updates 20 -> 5 -> 31 -> 0 -> 12, relative delay follows applied_taps");

        // GPIO reset bit: stops an update in progress; pulses keep running.
        gpio_write({2'b00, 5'd31});
        gpio_write({1'b0, 1'b1, 5'd31});                    // 12 -> 31: three loads
        wait (dut.load_ctrl.load === 1'b1);                 // first load issued
        gpio_write({1'b1, 1'b1, 5'd31});                    // reset = 1
        repeat (5) @(posedge clk);
        gpio_write({1'b0, 1'b1, 5'd31});                    // reset = 0, load_request still 1
        repeat (300) @(posedge clk);
        if (gpio_in !== 5'd20) $fatal(1, "applied_taps = %0d after reset, expected 20 (12 + 8)", gpio_in);
        check_relative();
        gpio_write({2'b00, 5'd31});
        $display("PASS: GPIO reset bit stops an update at 20 taps; pulses unaffected");
        $display("PASS: all Stage 5 and 6B checks");
        done = 1;
        $finish;
    end

    initial begin
        #60000;
        // XSim in Vivado can continue past $finish (e.g. a second "run all"),
        // so only report a timeout if the checks never completed.
        if (!done) $fatal(1, "Timeout");
        else       $finish;
    end
endmodule
