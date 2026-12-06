`timescale 1ns/1ps

// Stage 6A: ODELAYE3 load controller (COUNT mode, VAR_LOAD, EN_VTC = 0).
//
// A 0 -> 1 change on load_request moves the delay line from its current tap
// value (CNTVALUEOUT) to requested_taps, following the UG571 (v1.16)
// "VAR_LOAD Mode" procedure for DELAY_FORMAT = COUNT:
//   - read CNTVALUEOUT and skip the update if it already equals the target,
//   - step by at most 8 taps per LOAD ("glitchless transition"),
//   - put the value on CNTVALUEIN, wait one clock cycle, pulse LOAD for one cycle,
//   - wait at least 4 clock cycles before the next step.
//
// In addition, a step is only started in a window of WINDOW_CYCLES clock
// cycles after a falling edge of the PWM pulse, so that no pulse edge is in
// the delay line while the tap value changes. This requires the PWM low time
// to be longer than WINDOW_CYCLES + 2 cycles (95 cycles with period 100,
// width 5). If a step does not fit in the window, it waits for the next period.
//
// All inputs must be synchronous to clk (no clock-domain crossing inside).
module simple_pg_load_ctrl #(
    parameter integer WINDOW_CYCLES = 64
) (
    input  wire       clk,
    input  wire       reset,           // active-high, synchronous
    input  wire       pulse,           // PWM output, used to find the quiet window

    // Control interface (5-bit, as ADI up_dwdata / up_dld / up_drdata)
    input  wire [4:0] requested_taps,
    input  wire       load_request,    // 0 -> 1 starts one update
    output wire [4:0] applied_taps,    // CNTVALUEOUT[4:0]

    // ODELAYE3 interface
    input  wire [8:0] cntvalueout,
    output reg        load = 1'b0,
    output reg  [8:0] cntvaluein = 9'd0
);

    localparam integer STEP_TAPS   = 8;  // UG571: max taps per LOAD
    localparam integer SETTLE      = 4;  // UG571: >= 4 cycles between LOADs
    localparam integer STEP_CYCLES = 3 + SETTLE;  // CHECK, SETUP, PULSE, SETTLE

    localparam [1:0] S_IDLE   = 2'd0,   // wait for load_request 0 -> 1
                     S_CHECK  = 2'd1,   // compare, wait for window, set CNTVALUEIN
                     S_LOAD   = 2'd2,   // CNTVALUEIN stable for 1 cycle: LOAD high
                     S_SETTLE = 2'd3;   // LOAD low, wait SETTLE cycles

    assign applied_taps = cntvalueout[4:0];

    // load_request edge detector. Reset sets load_request_d to 1, so a request
    // that is already high when reset is released does not start an update.
    reg  load_request_d = 1'b1;
    wire load_rise = load_request & ~load_request_d;

    // Quiet window: counts cycles since the last falling edge of pulse.
    //
    // window_open is an upper limit only: the window opens right after the
    // falling edge and closes WINDOW_CYCLES - STEP_CYCLES cycles later, so the
    // last step finishes well before the next rising edge (95 cycles after the
    // falling edge with period 100, width 5).
    //
    // No lower limit is needed. Timeline of the earliest possible LOAD
    // (E0 = clock edge where the PWM register drops pulse):
    //   E0  pulse falls in the fabric
    //   E1  ODDRE1 drives the falling edge into ODELAYE3; window_cnt <= 0
    //       (the edge leaves the delay line ~0.1-2 ns later)
    //   E2  CHECK sees window_cnt = 0 -> window_open; sets cntvaluein
    //   E3  load <= 1
    //   E4  ODELAYE3 samples LOAD: new tap value, 30 ns after the edge entered
    // The 3-cycle pipeline already keeps every LOAD far from the falling edge.
    reg       pulse_d = 1'b0;
    reg [7:0] window_cnt = 8'hFF;
    wire      window_open = (window_cnt <= WINDOW_CYCLES - STEP_CYCLES);

    reg [1:0] state = S_IDLE;
    reg [8:0] target = 9'd0;
    reg [2:0] settle_cnt = 3'd0;

    // Next tap value: current value moved towards target by at most STEP_TAPS.
    wire [8:0] current = cntvalueout;
    wire [8:0] next_up   = (target - current > STEP_TAPS) ? current + STEP_TAPS : target;
    wire [8:0] next_down = (current - target > STEP_TAPS) ? current - STEP_TAPS : target;
    wire [8:0] next_taps = (target > current) ? next_up : next_down;

    always @(posedge clk) begin
        // Count cycles since the last falling edge of pulse
        pulse_d <= pulse;
        if (pulse_d & ~pulse)
            window_cnt <= 8'd0;
        else if (window_cnt != 8'hFF)
            window_cnt <= window_cnt + 8'd1;

        if (reset) begin
            load_request_d <= 1'b1;
            state          <= S_IDLE;
            load           <= 1'b0;
        end else begin
            load_request_d <= load_request;
            case (state)
                S_IDLE: begin
                    load <= 1'b0;
                    if (load_rise) begin
                        target <= {4'd0, requested_taps};
                        state  <= S_CHECK;
                    end
                end
                S_CHECK: begin
                    if (current == target)
                        state <= S_IDLE;            // done (or nothing to do)
                    else if (window_open) begin
                        cntvaluein <= next_taps;
                        state      <= S_LOAD;
                    end
                end
                S_LOAD: begin
                    load  <= 1'b1;                  // sampled by ODELAYE3 at the next edge
                    state <= S_SETTLE;
                    settle_cnt <= 3'd0;
                end
                S_SETTLE: begin
                    load <= 1'b0;
                    settle_cnt <= settle_cnt + 3'd1;
                    if (settle_cnt == SETTLE - 1)
                        state <= S_CHECK;           // re-read CNTVALUEOUT
                end
            endcase
        end
    end

endmodule
