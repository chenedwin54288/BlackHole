`timescale 1ns/1ps

module pulse_scheduler #(
    parameter [18:0] TAP_CALIBRATION_PS = 19'd500
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        arm,
    input  wire [10:0] cmd_phi_ps,
    input  wire [15:0] cmd_cycles,
    input  wire [15:0] path_delay_ps,
    input  wire [8:0]  taps_at_500ps,
    input  wire        delay_ready,
    output wire        load_request,
    output reg  [8:0]  requested_taps,
    output reg  [3:0]  word4,
    output wire        busy,
    output reg         command_error,
    output reg  [47:0] last_trigger_cycle,
    output reg  [15:0] shot_count
);
    typedef enum logic [3:0] {
        IDLE, REDUCE_OFFSET, SELECT_SLOT, SCALE_DELAY, DIVIDE_DELAY,
        LOAD_DELAY, WAIT_DELAY, SEND, DRAIN
    } state_t;

    state_t state;
    reg [10:0] phase_ps;
    reg [15:0] offset_remainder;
    reg [5:0] cycle_offset;
    reg [9:0] fine_ps;
    reg [18:0] numerator;
    reg [16:0] slots_remaining;
    reg        leading_half;
    reg        first_word;
    reg [2:0]  drain_cycles;
    reg [47:0] reference_cycle;
    reg [16:0] launch_low;
    reg [31:0] launch_high;

    wire [11:0] diff_ps = {1'b0, phase_ps} + 12'd2000 - {1'b0, offset_remainder[10:0]};
    wire        wrap = diff_ps < 12'd2000;
    wire [11:0] slot_phase_ps = wrap ? diff_ps : diff_ps - 12'd2000;
    wire        start_half = first_word && leading_half;
    wire [2:0]  word_capacity = start_half ? 3'd3 : 3'd4;

    assign busy = state != IDLE;
    assign load_request = state == LOAD_DELAY;

    // D0 is serialized first. A pulse may cross any number of word boundaries.
    always @* begin
        word4 = 0;
        if (state == SEND) begin
            if (start_half) begin
                word4[1] = slots_remaining >= 17'd1;
                word4[2] = slots_remaining >= 17'd2;
                word4[3] = slots_remaining >= 17'd3;
            end else begin
                word4[0] = slots_remaining >= 17'd1;
                word4[1] = slots_remaining >= 17'd2;
                word4[2] = slots_remaining >= 17'd3;
                word4[3] = slots_remaining >= 17'd4;
            end
        end
    end

    // Two 500 MHz cycles per word. The first word after reset defines cycle 0.
    // Split the increment to keep a long carry chain out of the 250 MHz path.
    always @(posedge clk) begin
        if (reset) begin
            reference_cycle <= 0;
        end else begin
            reference_cycle[15:0] <= reference_cycle[15:0] + 16'd2;
            if (&reference_cycle[15:1])
                reference_cycle[31:16] <= reference_cycle[31:16] + 1'b1;
            if (&reference_cycle[31:1])
                reference_cycle[47:32] <= reference_cycle[47:32] + 1'b1;
        end
    end

    always @(posedge clk) begin
        if (reset) begin
            state <= IDLE;
            phase_ps <= 0;
            offset_remainder <= 0;
            cycle_offset <= 0;
            fine_ps <= 0;
            numerator <= 0;
            slots_remaining <= 0;
            leading_half <= 0;
            first_word <= 0;
            drain_cycles <= 0;
            requested_taps <= 0;
            command_error <= 0;
            last_trigger_cycle <= 0;
            launch_low <= 0;
            launch_high <= 0;
            shot_count <= 0;
        end else begin
            case (state)
                IDLE: if (arm) begin
                    command_error <= cmd_phi_ps >= 11'd2000 || cmd_cycles == 0 || !delay_ready;
                    if (cmd_phi_ps < 11'd2000 && cmd_cycles != 0 && delay_ready) begin
                        phase_ps <= cmd_phi_ps;
                        slots_remaining <= {cmd_cycles, 1'b0};
                        offset_remainder <= path_delay_ps;
                        cycle_offset <= 0;
                        state <= REDUCE_OFFSET;
                    end
                end

                REDUCE_OFFSET: if (offset_remainder >= 16'd2000) begin
                    offset_remainder <= offset_remainder - 16'd2000;
                    cycle_offset <= cycle_offset + 1'b1;
                end else begin
                    state <= SELECT_SLOT;
                end

                SELECT_SLOT: begin
                    // Compensate a measured word-to-pin delay before choosing
                    // the DDR edge. Wrapping the phase advances the cycle tag.
                    leading_half <= slot_phase_ps >= 12'd1000;
                    fine_ps <= (slot_phase_ps >= 12'd1000)
                        ? 10'(slot_phase_ps - 12'd1000) : slot_phase_ps[9:0];
                    cycle_offset <= cycle_offset + {5'b0, wrap};
                    state <= SCALE_DELAY;
                end

                SCALE_DELAY: begin
                    numerator <= fine_ps * taps_at_500ps + (TAP_CALIBRATION_PS >> 1);
                    requested_taps <= 0;
                    state <= DIVIDE_DELAY;
                end

                DIVIDE_DELAY: if (numerator < TAP_CALIBRATION_PS) begin
                    state <= LOAD_DELAY;
                end else if (&requested_taps) begin
                    command_error <= 1'b1;
                    state <= IDLE;
                end else begin
                    // Convert picoseconds to rounded taps. The one-shot
                    // can afford sequential division with a short timing path.
                    numerator <= numerator - TAP_CALIBRATION_PS;
                    requested_taps <= requested_taps + 1'b1;
                end

                LOAD_DELAY: state <= WAIT_DELAY;

                WAIT_DELAY: if (delay_ready) begin
                    first_word <= 1'b1;
                    state <= SEND;
                end

                SEND: begin
                    if (first_word) begin
                        launch_low <= {1'b0, reference_cycle[15:0]} + {11'b0, cycle_offset};
                        launch_high <= reference_cycle[47:16];
                    end
                    first_word <= 1'b0;
                    if (slots_remaining > {14'b0, word_capacity}) begin
                        slots_remaining <= slots_remaining - {14'b0, word_capacity};
                    end else begin
                        // Allow the falling edge to clear the serializer and
                        // output delay before a subsequent delay update.
                        drain_cycles <= 3'd4;
                        state <= DRAIN;
                    end
                end

                DRAIN: if (drain_cycles == 0) begin
                    last_trigger_cycle <= {launch_high + {31'b0, launch_low[16]}, launch_low[15:0]};
                    shot_count <= shot_count + 1'b1;
                    state <= IDLE;
                end else begin
                    drain_cycles <= drain_cycles - 1'b1;
                end

                default: state <= IDLE;
            endcase
        end
    end
endmodule
