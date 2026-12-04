`timescale 1ns/1ps

module simple_pg_pwm #(
    parameter PULSE_WIDTH = 5,
    parameter PULSE_PERIOD = 100
)(
    input  wire clk,
    input  wire rstn,
    output wire pulse
);

    // The ADI channel samples these constants during reset.
    axi_pwm_gen_1 pwm_channel (
        .clk               (clk),
        .rstn              (rstn),
        .pulse_width       (PULSE_WIDTH),
        .pulse_period      (PULSE_PERIOD),
        .load_config       (1'b0),

        
        // Free-running mode uses the period boundary to start each pulse.
        .start_at_sync_en  (1'b0),
        .force_align_en    (1'b0),
        .ext_sync_align_en (1'b0),
        .ext_sync          (1'b0),
        .sync              (1'b0),
        .pulse             (pulse),
        .active_channel    (),
        .ready_to_align    (),
        .pulse_armed       ()
    );

endmodule
