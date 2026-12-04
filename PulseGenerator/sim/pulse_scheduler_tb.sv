`timescale 1ns/1ps

module pulse_scheduler_tb;
    reg clk = 0;
    always #2 clk = !clk;

    reg reset = 1;
    reg arm = 0;
    reg [10:0] cmd_phi_ps = 0;
    reg [15:0] cmd_cycles = 0, path_delay_ps = 0;
    reg [8:0] tap_readback = 125;

    wire [8:0] taps_at_500ps, requested_taps, tap_value, applied_taps;
    wire [47:0] last_trigger_cycle;
    wire [15:0] shot_count;
    wire [3:0] word4;
    wire delay_ready, load_request, load, en_vtc, busy, command_error;

    pulse_scheduler scheduler (.*);
    pulse_delay_loader loader (
        .clk(clk), .reset(reset), .load_request(load_request),
        .requested_taps(requested_taps), .tap_readback(en_vtc ? 9'bx : tap_readback),
        .taps_at_500ps(taps_at_500ps), .applied_taps(applied_taps), .tap_value(tap_value),
        .en_vtc(en_vtc), .load(load), .ready(delay_ready)
    );

    always @(posedge clk) if (load) begin
        if (en_vtc || word4 != 0 || tap_value > int'(tap_readback) + 8
            || tap_readback > int'(tap_value) + 8)
            $fatal(1, "Unsafe delay load");
        tap_readback <= tap_value;
    end

    reg [47:0] word_cycle = 0;
    reg [47:0] observed_cycle;
    reg [3:0] captured_words [0:2];
    integer words_seen = 0;
    always @(posedge clk) begin
        if (reset) begin
            word_cycle <= 0;
        end else begin
            word_cycle <= word_cycle + 2;
            if (word4 != 0) begin
                if (words_seen == 0)
                    observed_cycle = word_cycle;
                if (words_seen >= 3)
                    $fatal(1, "Extra output word");
                captured_words[words_seen] = word4;
                words_seen = words_seen + 1;
            end
        end
    end

    task automatic send_command(input [10:0] phase, input [15:0] cycles, input [15:0] offset);
        @(negedge clk);
        words_seen = 0;
        cmd_phi_ps = phase;
        cmd_cycles = cycles;
        path_delay_ps = offset;
        arm = 1;
        @(negedge clk);
        arm = 0;
        wait (!busy);
        @(negedge clk);
    endtask

    task automatic expect_pulse(
        input integer count, input [3:0] first, input [3:0] second,
        input [8:0] taps, input [47:0] advance
    );
        if (command_error || words_seen != count || captured_words[0] != first
            || (count > 1 && captured_words[1] != second)
            || applied_taps != taps || last_trigger_cycle != observed_cycle + advance)
            $fatal(1, "Wrong pulse. words=%0d first=%b second=%b taps=%0d cycle=%0d base=%0d",
                   words_seen, captured_words[0], captured_words[1], tap_readback,
                   last_trigger_cycle, observed_cycle);
    endtask

    initial begin
        repeat (3) @(negedge clk);
        reset = 0;
        wait (delay_ready);

        send_command(22, 3, 0);
        expect_pulse(2, 4'b1111, 4'b0011, 6, 0);

        send_command(1750, 2, 0);
        expect_pulse(2, 4'b1110, 4'b0001, 188, 0);

        send_command(22, 1, 1200);
        expect_pulse(1, 4'b0011, 4'b0000, 206, 1);

        send_command(22, 1, 6200);
        expect_pulse(1, 4'b0110, 4'b0000, 206, 4);

        send_command(1000, 1, 0);
        expect_pulse(1, 4'b0110, 4'b0000, 0, 0);

        send_command(2000, 1, 0);
        if (!command_error || words_seen != 0 || shot_count != 5)
            $fatal(1, "Invalid phase was accepted");
        send_command(100, 0, 0);
        if (!command_error || words_seen != 0 || shot_count != 5)
            $fatal(1, "Zero width was accepted");

        $display("PASS pulse_scheduler_tb");
        $finish;
    end

    initial #100000 $fatal(1, "Simulation timed out");
endmodule
