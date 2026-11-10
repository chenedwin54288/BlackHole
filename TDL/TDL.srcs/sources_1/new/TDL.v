`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2026/11/10 13:03:34
// Design Name: 
// Module Name: TDL
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////
`timescale 1ns / 1ps

module tdl_physical #(
    parameter integer NUM_CARRY = 60 //1 CR row 
)(
    input  wire                     event_in,
    input  wire                     sample_clk,
    output wire [NUM_CARRY*8-1:0]   taps_sampled
);

    localparam integer N_TAPS = NUM_CARRY * 8;

    // Carry signal between consecutive CARRY8 primitives.
    wire [NUM_CARRY:0] carry_link;

    // Outputs of all physical carry-delay taps.
    // KEEP preserves the taps_raw signal from being optimized in {synthesis}
    (* KEEP = "TRUE" *)
    wire [N_TAPS-1:0] taps_raw;

    // The asynchronous event enters the first CARRY8.
    assign carry_link[0] = event_in;

    genvar i;
    generate
        for (i = 0; i < NUM_CARRY; i = i + 1) begin : g_carry

            wire [7:0] co;

            // Preserve explicitly instantiated carry resources. More: https://docs.amd.com/r/en-US/ug974-vivado-ultrascale-libraries/CARRY8?utm_source=chatgpt.com
            // CARRY8 will not be optimized in {synthesis} and {implementation}
            (* DONT_TOUCH = "TRUE" *)
            CARRY8 #(
                .CARRY_TYPE("SINGLE_CY8")
            ) u_carry8 (
                .CI     (carry_link[i]),
                .CI_TOP (1'b0),
                .DI     (8'h00),
                .S      (8'hFF), //S[i] = 1 such that the MUX always chooses CO[0] instead of DI
                .CO     (co),    //CO[7:0]
                .O      ()
            );

            // Eight physical taps from each CARRY8.
            assign taps_raw[i*8 +: 8] = co;

            // Feed the final carry output to the next block.
            assign carry_link[i+1] = co[7];

        end
    endgenerate

    // Capture all tap states on the SAME clock edge.
    (* DONT_TOUCH = "TRUE"*)
    reg [N_TAPS-1:0] tap_regs; //8 DFFs * 60, it's a FLOP thus has to be DONT_TOUCH

    always @(posedge sample_clk) begin
        tap_regs <= taps_raw;
    end

    assign taps_sampled = tap_regs;

endmodule

