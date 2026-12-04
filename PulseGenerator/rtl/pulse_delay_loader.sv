`timescale 1ns/1ps

module pulse_delay_loader (
    input  wire       clk,
    input  wire       reset,
    input  wire       load_request,
    input  wire [8:0] requested_taps,
    input  wire [8:0] tap_readback,
    output reg  [8:0] taps_at_500ps,
    output reg  [8:0] applied_taps,
    output reg  [8:0] tap_value,
    output wire       en_vtc,
    output wire       load,
    output wire       ready
);
    typedef enum logic [2:0] {
        CALIBRATE, SAMPLE_CAL, IDLE, PAUSE_VTC, FIND_STEP, ISSUE_LOAD, CHECK_LOAD, RESUME_VTC
    } state_t;

    state_t state;
    reg [3:0] wait_cycles;
    reg [8:0] target_taps;

    assign ready = (state == IDLE);
    assign load = (state == ISSUE_LOAD);
    assign en_vtc = reset || state == CALIBRATE || state == IDLE;

    // ODELAYE3 starts at DELAY_VALUE=500 ps. Capture its calibrated tap count
    // before accepting a command. The outer reset already waits for BISC.
    always @(posedge clk) begin
        if (reset) begin
            state         <= CALIBRATE;
            wait_cycles   <= 0;
            taps_at_500ps <= 0;
            applied_taps  <= 0;
            target_taps   <= 0;
            tap_value     <= 0;
        end else begin
            case (state)
                CALIBRATE: begin
                    wait_cycles <= 4'd9;
                    state <= SAMPLE_CAL;
                end

                SAMPLE_CAL: if (wait_cycles == 0) begin
                    if (tap_readback != 0) begin
                        taps_at_500ps <= tap_readback;
                        applied_taps <= tap_readback;
                        wait_cycles <= 4'd9;
                        state <= RESUME_VTC;
                    end
                end else begin
                    wait_cycles <= wait_cycles - 1'b1;
                end

                IDLE: if (load_request) begin
                    target_taps <= requested_taps;
                    wait_cycles <= 4'd9;
                    state <= PAUSE_VTC;
                end

                PAUSE_VTC: if (wait_cycles == 0) begin
                    state <= FIND_STEP;
                end else begin
                    wait_cycles <= wait_cycles - 1'b1;
                end

                FIND_STEP: begin
                    if (tap_readback == target_taps) begin
                        applied_taps <= tap_readback;
                        wait_cycles <= 4'd9;
                        state <= RESUME_VTC;
                    end else begin
                        // UG571 specifies at most eight taps per TIME-mode load.
                        if ({1'b0, tap_readback} + 10'd8 < {1'b0, target_taps})
                            tap_value <= tap_readback + 9'd8;
                        else if ({1'b0, target_taps} + 10'd8 < {1'b0, tap_readback})
                            tap_value <= tap_readback - 9'd8;
                        else
                            tap_value <= target_taps;
                        state <= ISSUE_LOAD;
                    end
                end

                ISSUE_LOAD: begin
                    wait_cycles <= 4'd4;
                    state <= CHECK_LOAD;
                end

                CHECK_LOAD: if (wait_cycles == 0) begin
                    state <= FIND_STEP;
                end else begin
                    wait_cycles <= wait_cycles - 1'b1;
                end

                RESUME_VTC: if (wait_cycles == 0) begin
                    state <= IDLE;
                end else begin
                    wait_cycles <= wait_cycles - 1'b1;
                end

                default: state <= CALIBRATE;
            endcase
        end
    end
endmodule
