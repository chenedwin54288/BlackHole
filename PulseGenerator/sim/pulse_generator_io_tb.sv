`timescale 1ns/1ps

module pulse_generator_io_tb;
    reg clk100 = 0;
    always #5 clk100 = !clk100;

    reg pl_resetn = 0;
    reg [10:0] cmd_phi_ps = 0;
    reg [15:0] cmd_cycles = 1, path_delay_ps = 0;
    reg arm_toggle = 0;
    wire ready, busy, command_error, trigger_out, reference_out;
    wire [47:0] last_trigger_cycle;
    wire [15:0] shot_count;
    wire [8:0] applied_taps, calibration_taps;

    // Vivado 2020.2's ODELAY model initializes TIME at 5 ps per tap but
    // propagates at 4 ps per tap on UltraScale+. Its 100 startup taps are
    // thus 400 ps in simulation. The board uses the calibrated 500 ps value.
    pulse_generator_top dut (.*);
    defparam dut.scheduler.TAP_CALIBRATION_PS = 19'd400;

    realtime accepted_at, rose_at, fell_at, ref_start, error_ps;
    reg [47:0] accepted_cycle;
    integer rise_count = 0;
    integer model_path_ps;
    reg watch_pulse = 0;
    reg launch_seen;

    always @(posedge dut.clk250) if (watch_pulse && !launch_seen && dut.word4 != 0) begin
        accepted_at = $realtime;
        accepted_cycle = dut.scheduler.reference_cycle;
        launch_seen = 1;
    end

    always @(posedge trigger_out) if (watch_pulse) begin
        rise_count = rise_count + 1;
        rose_at = $realtime;
    end
    always @(negedge trigger_out) if (watch_pulse)
        fell_at = $realtime;

    task automatic fire(input [10:0] phase, input [15:0] cycles, input [15:0] offset);
        reg [15:0] prior_shots;
        @(negedge clk100);
        prior_shots = shot_count;
        cmd_phi_ps = phase;
        cmd_cycles = cycles;
        path_delay_ps = offset;
        launch_seen = 0;
        rise_count = 0;
        rose_at = 0;
        fell_at = 0;
        watch_pulse = 1;
        @(negedge clk100);
        arm_toggle = !arm_toggle;
        wait (shot_count == prior_shots + 16'd1);
        @(negedge clk100);
        watch_pulse = 0;
        if (command_error || rise_count != 1 || !launch_seen || trigger_out !== 1'b0)
            $fatal(1, "Expected one complete output pulse");
        if (fell_at - rose_at < 2.0 * cycles - 0.02 || fell_at - rose_at > 2.0 * cycles + 0.02)
            $fatal(1, "Wrong output width: %0.3f ns", fell_at - rose_at);
    endtask

    initial begin
        #150 pl_resetn = 1;
        wait (ready);

        @(posedge reference_out);
        ref_start = $realtime;
        @(posedge reference_out);
        if ($realtime - ref_start < 1.99 || $realtime - ref_start > 2.01)
            $fatal(1, "Wrong reference period: %0.3f ns", $realtime - ref_start);

        fire(0, 1, 0);
        model_path_ps = $rtoi(1000.0 * (rose_at - accepted_at) + 0.5);
        if (model_path_ps <= 0 || model_path_ps > 16000)
            $fatal(1, "Unexpected model path latency: %0d ps", model_path_ps);
        $display("Word-to-pin latency at zero programmed delay: %0d ps in UNISIM", model_path_ps);

        fire(22, 3, 16'(model_path_ps));
        error_ps = 1000.0 * (rose_at - accepted_at)
            - 2000.0 * (last_trigger_cycle - accepted_cycle) - 22.0;
        if (error_ps < -15.0 || error_ps > 15.0)
            $fatal(1, "Commanded phase differs by %0.3f ps", error_ps);

        fire(1750, 2, 16'(model_path_ps));
        error_ps = 1000.0 * (rose_at - accepted_at)
            - 2000.0 * (last_trigger_cycle - accepted_cycle) - 1750.0;
        if (error_ps < -15.0 || error_ps > 15.0)
            $fatal(1, "Commanded phase differs by %0.3f ps", error_ps);

        $display("PASS pulse_generator_io_tb");
        $finish;
    end

    initial #100000 $fatal(1, "Simulation timed out, ready=%b busy=%b taps=%0d", ready, busy, calibration_taps);
endmodule
