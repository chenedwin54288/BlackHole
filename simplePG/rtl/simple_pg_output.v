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

    // Programmable output delay (Stage 4).
    // Parameter values and tie-offs follow the UltraScale+ ODELAYE3 branch of
    // ADI ad_data_out.v (commit 7e84c25), with these differences:
    //   - DELAY_VALUE = TAPS instead of 0, so the fixed tap value is applied
    //     at configuration without a LOAD pulse (LOAD control is Stage 6).
    //   - REFCLK_FREQUENCY = 300.0: ADI's comment requires the 300 MHz default
    //     in COUNT mode (ADI's parameter default of 200 is rejected by the
    //     Vivado 2020.2 ULTRASCALE_PLUS simulation model).
    //   - CLK = clk100 (ADI: up_clk); EN_VTC tied low (ADI: register that is
    //     always 0 in COUNT mode).
    // No IDELAYCTRL: ADI's notes state it must not be used in COUNT mode.
    localparam [8:0] TAPS = 9'd20;

    wire       pulse_delayed;
    wire [8:0] applied_taps;   // CNTVALUEOUT, observed by the testbench

    ODELAYE3 #(
        .CASCADE          ("NONE"),
        .DELAY_FORMAT     ("COUNT"),
        .DELAY_TYPE       ("VAR_LOAD"),
        .DELAY_VALUE      (TAPS),
        .IS_CLK_INVERTED  (1'b0),
        .IS_RST_INVERTED  (1'b0),
        .REFCLK_FREQUENCY (300.0),
        .SIM_DEVICE       ("ULTRASCALE_PLUS"),
        .UPDATE_MODE      ("ASYNC")
    ) output_delay (
        .CASC_RETURN (1'b0),
        .CASC_IN     (1'b0),
        .CASC_OUT    (),
        .CE          (1'b0),
        .CLK         (clk100),
        .INC         (1'b0),
        .LOAD        (1'b0),
        .CNTVALUEIN  (TAPS),
        .CNTVALUEOUT (applied_taps),
        .ODATAIN     (pulse_ddr),
        .DATAOUT     (pulse_delayed),
        .RST         (1'b0),
        .EN_VTC      (1'b0)
    );

    // drive an electrical signal from the internal FPGA logic onto a physical FPGA pin
    OBUF output_buffer (
        .I (pulse_delayed),
        .O (pulse_out)
    );

endmodule
