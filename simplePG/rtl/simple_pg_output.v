`timescale 1ns/1ps

module simple_pg_output (
    input  wire clk100,
    input  wire pl_resetn,
    output wire pulse_out
);

    // Assert reset immediately and release it after two rising clock edges.
    (* ASYNC_REG = "TRUE" *) reg [1:0] reset_release = 2'b00;
    always @(posedge clk100 or negedge pl_resetn) begin
        if (!pl_resetn)
            reset_release <= 2'b00;
        else
            reset_release <= {reset_release[0], 1'b1};
    end

    wire pulse;
    simple_pg_pwm pwm (
        .clk   (clk100),
        .rstn  (reset_release[1]),
        .pulse (pulse)
    );

    OBUF output_buffer (
        .I (pulse),
        .O (pulse_out)
    );

endmodule
