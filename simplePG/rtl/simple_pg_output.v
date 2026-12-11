`timescale 1ns/1ps

// Stage 5: one PWM source driving two identical output datapaths.
//   ref_out     : reference channel, REF_TAPS     (default 0, fixed)
//   delayed_out : delayed channel,   DELAYED_TAPS (default 20 after configuration)
// Stage 6B: the delayed channel's tap value is changed at runtime by
// simple_pg_load_ctrl, controlled from AXI GPIO (all signals on clk100).
module simple_pg_output #(
    parameter [8:0] REF_TAPS     = 9'd0,
    parameter [8:0] DELAYED_TAPS = 9'd20
) (
    input  wire clk100,
    input  wire pl_resetn,
    output wire ref_out,
    output wire delayed_out,

    // Control interface (AXI GPIO in the block design, synchronous to clk100)
    input  wire [4:0] requested_taps,  // GPIO channel 1 bits [4:0]
    input  wire       load_request,    // GPIO channel 1 bit 5: 0 -> 1 starts one update
    (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 reset RST" *)
    (* X_INTERFACE_PARAMETER = "POLARITY ACTIVE_HIGH" *)
    input  wire       reset,           // GPIO channel 1 bit 6: resets the load controller only
    output wire [4:0] applied_taps     // GPIO channel 2 bits [4:0]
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
    wire [8:0] delayed_applied_taps;  // delayed ODELAYE3 CNTVALUEOUT

    // Load controller (Stage 6A). Held in reset by the GPIO reset bit or
    // while the PL reset is active.
    wire       delayed_load;
    wire [8:0] delayed_cntvaluein;

    simple_pg_load_ctrl load_ctrl (
        .clk            (clk100),
        .reset          (reset | ~reset_release[1]),
        .pulse          (pulse),
        .requested_taps (requested_taps),
        .load_request   (load_request),
        .applied_taps   (applied_taps),
        .cntvalueout    (delayed_applied_taps),
        .load           (delayed_load),
        .cntvaluein     (delayed_cntvaluein)
    );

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
        .load         (delayed_load),
        .cntvaluein   (delayed_cntvaluein),
        .pin          (delayed_out),
        .applied_taps (delayed_applied_taps)
    );

endmodule
