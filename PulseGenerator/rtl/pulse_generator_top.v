`timescale 1ns/1ps

module pulse_generator_top (
    input  wire        clk100,
    input  wire        pl_resetn,
    input  wire [10:0] cmd_phi_ps,
    input  wire [15:0] cmd_cycles,
    input  wire [15:0] path_delay_ps,
    input  wire        arm_toggle,
    output wire        ready,
    output wire        busy,
    output wire        command_error,
    output wire [47:0] last_trigger_cycle,
    output wire [15:0] shot_count,
    output wire [8:0]  applied_taps,
    output wire [8:0]  calibration_taps,
    output wire        trigger_out,
    output wire        reference_out
);
    wire clk_raw, clk500, clk250;
    wire clkfb, clkfb_buf, locked;

    MMCME4_BASE #(
        .CLKIN1_PERIOD(10.0), .DIVCLK_DIVIDE(1), .CLKFBOUT_MULT_F(10.0),
        .CLKOUT0_DIVIDE_F(2.0)
    ) mmcm (
        .CLKIN1(clk100), .CLKFBIN(clkfb_buf), .CLKFBOUT(clkfb),
        .CLKOUT0(clk_raw), .LOCKED(locked), .RST(!pl_resetn), .PWRDWN(1'b0)
    );

    BUFG feedback_buffer (.I(clkfb), .O(clkfb_buf));
    BUFGCE_DIV #(.BUFGCE_DIVIDE(1)) clock_500_buffer (
        .I(clk_raw), .O(clk500), .CE(1'b1), .CLR(!locked)
    );
    BUFGCE_DIV #(.BUFGCE_DIVIDE(2)) clock_250_buffer (
        .I(clk_raw), .O(clk250), .CE(1'b1), .CLR(!locked)
    );

    // Keep IDELAYCTRL in reset until REFCLK is stable for at least 52 ns
    // and the serializer and ODELAY have come out of reset.
    (* ASYNC_REG = "TRUE" *) reg [1:0] locked250 = 0;
    reg [4:0] io_start = 0;
    always @(posedge clk250 or negedge locked) begin
        if (!locked)
            locked250 <= 0;
        else
            locked250 <= {locked250[0], 1'b1};
    end

    always @(posedge clk250 or negedge locked250[1]) begin
        if (!locked250[1])
            io_start <= 0;
        else if (!io_start[4])
            io_start <= io_start + 1'b1;
    end
    wire io_reset = !io_start[4];

    (* ASYNC_REG = "TRUE" *) reg [2:0] ctrl_reset_release = 0;
    always @(posedge clk500 or posedge io_reset) begin
        if (io_reset)
            ctrl_reset_release <= 0;
        else
            ctrl_reset_release <= {ctrl_reset_release[1:0], 1'b1};
    end

    wire delayctrl_ready;
    (* IODELAY_GROUP = "pulse_output_delay" *)
    IDELAYCTRL #(.SIM_DEVICE("ULTRASCALE")) delay_calibration (
        .REFCLK(clk500), .RST(!ctrl_reset_release[2]), .RDY(delayctrl_ready)
    );

    (* ASYNC_REG = "TRUE" *) reg [1:0] rdy250 = 0;
    reg [6:0] startup_wait = 0;
    always @(posedge clk250) begin
        if (io_reset) begin
            rdy250 <= 0;
            startup_wait <= 0;
        end else begin
            rdy250 <= {rdy250[0], delayctrl_ready};
            if (!rdy250[1])
                startup_wait <= 0;
            else if (!startup_wait[6])
                startup_wait <= startup_wait + 1'b1;
        end
    end
    wire core_reset = io_reset || !rdy250[1] || !startup_wait[6];

    wire [10:0] phi_250;
    wire [15:0] cycles_250, path_delay_250;
    wire arm_250;
    reg arm_seen = 1'b0;
    wire arm = !core_reset && arm_250 != arm_seen;

    // The VIO holds command data through completion. The extra synchronizer
    // stages on its toggle let the bundle settle before it is sampled.
    xpm_cdc_array_single #(.WIDTH(43), .DEST_SYNC_FF(2), .SRC_INPUT_REG(0)) command_cdc (
        .src_clk(clk100), .dest_clk(clk250),
        .src_in({cmd_phi_ps, cmd_cycles, path_delay_ps}),
        .dest_out({phi_250, cycles_250, path_delay_250})
    );
    xpm_cdc_single #(.DEST_SYNC_FF(4), .SRC_INPUT_REG(0)) arm_cdc (
        .src_clk(clk100), .dest_clk(clk250), .src_in(arm_toggle), .dest_out(arm_250)
    );
    always @(posedge clk250)
        arm_seen <= arm_250;

    wire [3:0] word4;
    wire load_request, delay_ready, en_vtc, tap_load;
    wire [8:0] requested_taps, tap_value, tap_readback, taps_at_500ps, applied_taps_250;
    wire busy_250, error_250;
    wire [47:0] cycle_250;
    wire [15:0] shots_250;

    pulse_scheduler scheduler (
        .clk(clk250), .reset(core_reset), .arm(arm),
        .cmd_phi_ps(phi_250), .cmd_cycles(cycles_250), .path_delay_ps(path_delay_250),
        .taps_at_500ps(taps_at_500ps), .delay_ready(delay_ready),
        .load_request(load_request), .requested_taps(requested_taps), .word4(word4),
        .busy(busy_250), .command_error(error_250),
        .last_trigger_cycle(cycle_250), .shot_count(shots_250)
    );

    pulse_delay_loader delay_loader (
        .clk(clk250), .reset(core_reset), .load_request(load_request),
        .requested_taps(requested_taps), .tap_readback(tap_readback),
        .taps_at_500ps(taps_at_500ps), .applied_taps(applied_taps_250), .tap_value(tap_value),
        .en_vtc(en_vtc), .load(tap_load), .ready(delay_ready)
    );

    wire serial_pulse, delayed_pulse, serial_reference;
    OSERDESE3 #(.DATA_WIDTH(4), .SIM_DEVICE("ULTRASCALE_PLUS")) trigger_serializer (
        .CLK(clk500), .CLKDIV(clk250), .RST(io_reset),
        .D({4'b0, core_reset ? 4'b0 : word4}), .T(1'b0), .T_OUT(), .OQ(serial_pulse)
    );

    (* IODELAY_GROUP = "pulse_output_delay" *)
    ODELAYE3 #(
        .CASCADE("NONE"), .DELAY_FORMAT("TIME"), .DELAY_TYPE("VAR_LOAD"),
        .DELAY_VALUE(500), .REFCLK_FREQUENCY(500.0), .UPDATE_MODE("ASYNC"),
        .SIM_DEVICE("ULTRASCALE_PLUS")
    ) trigger_delay (
        .CLK(clk250), .RST(io_reset), .EN_VTC(en_vtc), .LOAD(tap_load),
        .CE(1'b0), .INC(1'b0), .CNTVALUEIN(tap_value), .CNTVALUEOUT(tap_readback),
        .ODATAIN(serial_pulse), .DATAOUT(delayed_pulse),
        .CASC_IN(1'b0), .CASC_RETURN(1'b0), .CASC_OUT()
    );

    OSERDESE3 #(.DATA_WIDTH(4), .SIM_DEVICE("ULTRASCALE_PLUS")) reference_serializer (
        .CLK(clk500), .CLKDIV(clk250), .RST(io_reset),
        .D(8'b00000101), .T(1'b0), .T_OUT(), .OQ(serial_reference)
    );
    OBUF trigger_buffer (.I(delayed_pulse), .O(trigger_out));
    OBUF reference_buffer (.I(serial_reference), .O(reference_out));

    // Read the timestamp, shot count and tap values after busy clears.
    xpm_cdc_array_single #(.WIDTH(85), .DEST_SYNC_FF(2), .SRC_INPUT_REG(1)) status_cdc (
        .src_clk(clk250), .dest_clk(clk100),
        .src_in({!core_reset && delay_ready && !busy_250, busy_250, error_250,
                 cycle_250, shots_250, applied_taps_250, taps_at_500ps}),
        .dest_out({ready, busy, command_error,
                   last_trigger_cycle, shot_count, applied_taps, calibration_taps})
    );
endmodule
