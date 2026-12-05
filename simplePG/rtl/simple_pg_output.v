`timescale 1ns/1ps

module simple_pg_output (
    input  wire clk100,
    input  wire pl_resetn,
    output wire pulse_out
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

    wire pulse_ddr;

    // DDR output register
    // ODDRE1 can be used n 2 ways
    // - DDR Data: transmit 2 bits of data per clock cycle
    // - Forward clock: make the relative timing between the forwared clk and the transmitted data more predictable
    ODDRE1 #(
        .IS_C_INVERTED  (1'b0),
        .IS_D1_INVERTED (1'b0),
        .IS_D2_INVERTED (1'b0),
        .SIM_DEVICE     ("ULTRASCALE_PLUS"),
        .SRVAL          (1'b0)
    ) output_register (
        .C  (clk100),
        .D1 (pulse),
        .D2 (pulse),
        .SR (~reset_release[1]), // active high reset
        .Q  (pulse_ddr)
    );

    // drive an electrical signal from the internal FPGA logic onto a physical FPGA pin
    OBUF output_buffer (
        .I (pulse_ddr),
        .O (pulse_out)
    );

endmodule
