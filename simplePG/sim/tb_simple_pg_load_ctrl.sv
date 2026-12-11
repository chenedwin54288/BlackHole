`timescale 1ns/1ps

// Stage 6A testbench: simple_pg_load_ctrl driving the delayed channel.
// Uses the real PWM (simple_pg_pwm) and the real output datapath
// (simple_pg_channel) with the Vivado ODELAYE3 model. No AXI.
//
// The testbench plays the role of the future control interface: it drives
// requested_taps, load_request and reset, and reads applied_taps.
module tb_simple_pg_load_ctrl;
    logic       clk = 0;
    logic       rstn = 0;          // PWM / ODDRE1 reset (active low)
    logic       reset = 1;         // load controller reset (active high)
    logic [4:0] requested_taps = 5'd0;
    logic       load_request = 1'b0;
    wire  [4:0] applied_taps;

    wire        pulse, ref_out, delayed_out;
    wire        load;
    wire  [8:0] cntvaluein, delayed_cntvalueout, ref_cntvalueout;

    always #5 clk = ~clk;          // 100 MHz

    simple_pg_pwm pwm (.clk(clk), .rstn(rstn), .pulse(pulse));

    simple_pg_channel #(.TAPS(9'd0)) ref_channel (
        .clk(clk), .rst(~rstn), .pulse(pulse), .load(1'b0), .cntvaluein(9'd0),
        .pin(ref_out), .applied_taps(ref_cntvalueout));

    simple_pg_channel #(.TAPS(9'd20)) delayed_channel (
        .clk(clk), .rst(~rstn), .pulse(pulse), .load(load), .cntvaluein(cntvaluein),
        .pin(delayed_out), .applied_taps(delayed_cntvalueout));

    simple_pg_load_ctrl dut (
        .clk(clk), .reset(reset), .pulse(pulse),
        .requested_taps(requested_taps), .load_request(load_request),
        .applied_taps(applied_taps),
        .cntvalueout(delayed_cntvalueout), .load(load), .cntvaluein(cntvaluein));

    // ---------------------------------------------------------------- helpers
    function automatic bit near(realtime a, realtime b);
        return (a - b < 0.001) && (b - a < 0.001);
    endfunction

    // Vivado 2020.2 ULTRASCALE_PLUS ODELAYE3 model delay in ns (not hardware).
    function automatic real model_delay_ns(input [8:0] taps);
        return (taps[2:0]*4 + taps[8:3]*32 + 60 + 32 + 32 + 20) / 1000.0;
    endfunction

    // ---------------------------------------------------------------- monitors
    int       load_count = 0;
    realtime  last_load = -1000, last_edge = -1000;

    // Each LOAD sampled by ODELAYE3: one cycle long, CNTVALUEIN stable for one
    // cycle before, at most 8 taps from the current value, at least 4 cycles
    // after the previous LOAD, and no pulse edge nearby.
    logic [8:0] cntvaluein_d;
    logic       load_d;
    always @(posedge clk) begin
        cntvaluein_d <= cntvaluein;
        load_d       <= load;
        if (load) begin
            int diff;
            load_count++;
            diff = int'(cntvaluein) - int'(delayed_cntvalueout);
            if (diff < 0) diff = -diff;
            if (load_d)                      $fatal(1, "LOAD high for more than one cycle");
            if (cntvaluein !== cntvaluein_d) $fatal(1, "CNTVALUEIN not stable one cycle before LOAD");
            if (diff > 8)                    $fatal(1, "LOAD step of %0d taps (more than 8)", diff);
            if ($realtime - last_load < 50.0) $fatal(1, "Less than 4 cycles between LOADs");
            if ($realtime - last_edge < 20.0) $fatal(1, "LOAD within 20 ns after a pulse edge");
            if (pulse || ref_out || delayed_out) $fatal(1, "LOAD while a pulse is high");
            $display("INFO: %t LOAD %0d -> %0d taps", $realtime, delayed_cntvalueout, cntvaluein);
            last_load = $realtime;
        end
    end

    // Pulse edges on the delayed path (ODDRE1 output and pin).
    always @(delayed_channel.pulse_ddr or delayed_out) begin
        last_edge = $realtime;
        if ($realtime - last_load < 20.0) $fatal(1, "Pulse edge within 20 ns after a LOAD");
    end

    // Every pulse on both outputs: 50 ns wide. Delayed rising edge follows the
    // reference by exactly the model delay of the current tap value.
    realtime ref_rise, del_rise;
    int      checked_pulses = 0;
    always @(posedge ref_out) ref_rise = $realtime;
    always @(negedge ref_out)
        if (rstn && !near($realtime - ref_rise, 50.0)) $fatal(1, "ref_out width %0.3f ns", $realtime - ref_rise);
    // The relative delay is checked at the falling edge, because at 0 taps both
    // rising edges happen at the same simulation time (order of events undefined).
    logic [8:0] taps_at_rise;
    always @(posedge delayed_out) begin
        del_rise     = $realtime;
        taps_at_rise = delayed_cntvalueout;
    end
    always @(negedge delayed_out)
        if (rstn) begin
            if (!near(del_rise - ref_rise, model_delay_ns(taps_at_rise) - model_delay_ns(0)))
                $fatal(1, "Relative delay %0.3f ns does not match %0d taps", del_rise - ref_rise, taps_at_rise);
            if (!near($realtime - del_rise, 50.0)) $fatal(1, "delayed_out width %0.3f ns", $realtime - del_rise);
            checked_pulses++;
        end

    // ---------------------------------------------------------------- stimulus
    task automatic request(input [4:0] taps, input int expected_loads);
        int loads_before = load_count;
        requested_taps = taps;
        @(negedge clk);
        load_request = 1'b1;                       // 0 -> 1: one update
        wait (dut.state != 0);                     // controller accepted it
        wait (dut.state == 0);                     // and finished
        repeat (3) @(negedge clk);
        if (applied_taps !== taps) $fatal(1, "applied_taps = %0d, expected %0d", applied_taps, taps);
        if (load_count - loads_before != expected_loads)
            $fatal(1, "%0d LOADs for request %0d, expected %0d", load_count - loads_before, taps, expected_loads);
        // Hold load_request high for 3 PWM periods: must not reload.
        loads_before = load_count;
        requested_taps = taps ^ 5'd1;               // change the value while held high
        repeat (300) @(negedge clk);
        if (load_count != loads_before) $fatal(1, "LOAD repeated while load_request stayed high");
        requested_taps = taps;
        load_request = 1'b0;
        repeat (2) @(negedge clk);
        $display("PASS: request %0d taps -> applied %0d with %0d LOAD(s)", taps, applied_taps, expected_loads);
    endtask

    task automatic request_no_edge(input [4:0] taps);    // same value: no LOAD
        int loads_before = load_count;
        requested_taps = taps;
        @(negedge clk); load_request = 1'b1;
        repeat (300) @(negedge clk);
        load_request = 1'b0; @(negedge clk);
        if (load_count != loads_before) $fatal(1, "LOAD issued although the value did not change");
        $display("PASS: request equal to the current value issues no LOAD");
    endtask

    initial begin
        repeat (4) @(negedge clk);
        rstn  = 1;
        reset = 0;
        repeat (2) @(negedge clk);
        if (applied_taps !== 5'd20) $fatal(1, "Initial applied_taps = %0d, expected 20", applied_taps);
        $display("PASS: initial applied_taps = 20 (DELAY_VALUE)");

        request(5'd23, 1);              // +3 taps: one LOAD
        request(5'd31, 1);              // +8 taps: one LOAD
        request(5'd0,  4);              // -31 taps: 31 -> 23 -> 15 -> 7 -> 0
        request(5'd17, 3);              // +17 taps: 0 -> 8 -> 16 -> 17
        request_no_edge(5'd17);

        // Reset in the middle of a multi-step update, with load_request still
        // high when reset is released: the controller stops and does not restart.
        requested_taps = 5'd0;
        @(negedge clk); load_request = 1'b1;
        wait (load_count > 0 && dut.state == 3);    // after the first LOAD of this request
        @(negedge clk); reset = 1'b1;
        repeat (3) @(negedge clk); reset = 1'b0;
        repeat (300) @(negedge clk);
        if (dut.state != 0 || load !== 1'b0) $fatal(1, "Controller not idle after reset");
        if (applied_taps !== 5'd9) $fatal(1, "applied_taps = %0d after interrupted update, expected 9", applied_taps);
        load_request = 1'b0;
        $display("PASS: reset stops an update; held load_request does not restart it");

        request(5'd0, 2);               // 9 -> 1 -> 0
        if (checked_pulses < 20) $fatal(1, "Only %0d pulses checked", checked_pulses);
        $display("PASS: %0d delayed pulses checked, all 50 ns wide with the expected relative delay", checked_pulses);
        $display("PASS: all Stage 6A checks");
        done = 1;
        $finish;
    end

    // XSim in Vivado can continue past $finish (e.g. a second "run all"),
    // so only report a timeout if the checks never completed.
    bit done = 0;
    initial begin
        #50000;
        if (!done) $fatal(1, "Timeout");
        else       $finish;
    end
endmodule
