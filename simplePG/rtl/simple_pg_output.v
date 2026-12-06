`timescale 1ns/1ps

// Stage 5: one PWM source driving two identical output datapaths.
//   ref_out     : reference channel, REF_TAPS     (default 0)
//   delayed_out : delayed channel,   DELAYED_TAPS (default 20)
module simple_pg_output #(
    parameter [8:0] REF_TAPS     = 9'd0,
    parameter [8:0] DELAYED_TAPS = 9'd20
) (
    input  wire clk100,
    input  wire pl_resetn,
    output wire ref_out,
    output wire delayed_out
);

    // Ensure that reset is released synchronously to the pulse gen clock domain
    // Assert reset immediately and release it after 2 rising clock edges.
    (* ASYNC_REG = "TRUE" *) 
    reg [1:0] reset_release = 2'b00;
    always @(posedge clk100 or negedge pl_resetn) begin
        if (!pl_resetn)
            reset_release <= 2'b00;
        else
            reset_release <= {reset_release[0], 1'b1};
    end

    wire pulse;
    simple_pg_pwm pwm (
        .clk   (clk100),
        .rstn  (reset_release[1]), //active low reset
        .pulse (pulse)
    );

    wire [8:0] ref_applied_taps;      // observed by the testbench
    wire [8:0] delayed_applied_taps;

    simple_pg_channel #(.TAPS(REF_TAPS)) ref_channel (
        .clk          (clk100),
        .rst          (~reset_release[1]),
        .pulse        (pulse),
        .load         (1'b0),           // fixed tap value
        .cntvaluein   (REF_TAPS),
        .pin          (ref_out),
        .applied_taps (ref_applied_taps)
    );

    simple_pg_channel #(.TAPS(DELAYED_TAPS)) delayed_channel (
        .clk          (clk100),
        .rst          (~reset_release[1]),
        .pulse        (pulse),
        .load         (1'b0),           // Stage 6B: driven by simple_pg_load_ctrl
        .cntvaluein   (DELAYED_TAPS),
        .pin          (delayed_out),
        .applied_taps (delayed_applied_taps)
    );

endmodule
