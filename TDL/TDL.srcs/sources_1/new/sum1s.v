`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2026/11/10 18:47:57
// Design Name: 
// Module Name: sum1s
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


module sum1s_stage #(
    parameter integer NUM_STAGES = 9,
    parameter integer STAGE = 1
)(
    input wire sample_clk,

    // Number of inputs * bits per input
    // 2^(9 - 1 + 1) * 1 = 2^9      --> 1 bit * 512
    // 2^(9 - 2 + 1) * 2 = 2^8 * 2  --> 2 bits * 256
    // 2^(9 - 3 + 1) * 3 = 2^7 * 3  --> 3 bits * 128
    // so on ... 
    input wire [
        ((1 << (NUM_STAGES - STAGE + 1)) * STAGE) - 1 : 0
    ] din,

    // Number of outputs * bits per output
    // 2^(9 - 1) * (2) = 2^8 * 2  --> 2 bits * 256
    // 2^(9 - 2) * (3) = 2^7 * 3  --> 3 bits * 128
    // 2^(9 - 3) * (4) = 2^6 * 4  --> 4 bits * 64
    output reg [
        ((1 << (NUM_STAGES - STAGE)) * (STAGE + 1)) - 1 : 0
    ] dout
);

    localparam integer NUM_ADDERS = 1 << (NUM_STAGES - STAGE);
    localparam integer IN_WIDTH   = STAGE;
    localparam integer OUT_WIDTH  = STAGE + 1;

    wire [NUM_ADDERS * OUT_WIDTH - 1:0] sum_raw;

    genvar i;
    generate
        for (i = 0; i < NUM_ADDERS; i = i + 1) begin : g_stage

            wire [IN_WIDTH-1:0] a;
            wire [IN_WIDTH-1:0] b;

            // Select two consecutive input values.
            // AT STAGE = 1, IN_WITDH == 1
            // i = 0, a = din[0;0], b = din[1:1]
            // i = 1, a = din[2;2], b = din[3:3]
            // ....
            // AT STAGE = 2, IN_WIDTH == 2
            // i = 0, a = din[1;0], b = din[3:2]
            // i = 1, a = din[5;4], b = din[7:6]
            // ....
            assign a = din[(2*i)   * IN_WIDTH +: IN_WIDTH];
            assign b = din[(2*i+1) * IN_WIDTH +: IN_WIDTH];

            // Addition needs one additional bit.
            // AT STAGE = 1, OUT_WITDH == 2
            // i = 0, sum_raw[1:0]
            // AT STAGE = 2, OUT_WITDH == 3
            // i = 0, sum_raw[2:0] such that
            //        a = [0]xx
            //        b = [0]xx
            //     +------------
            //      sum = [?]xx
            // AT STAGE = 9, OUT_WITDH == 10
            // i = 0, sum_raw[9:0]
            assign sum_raw[i*OUT_WIDTH +: OUT_WIDTH] =
                {1'b0, a} + {1'b0, b};

        end
    endgenerate

    // Pipeline register for this stage.
    always @(posedge sample_clk) begin
        dout <= sum_raw;
    end

endmodule



module sum1s #(
    parameter integer NUM_STAGES = 9
)(
    input wire sample_clk,
    input wire [(2 ** NUM_STAGES) - 1:0] taps_in,//2^9 == 512
    output wire [NUM_STAGES:0] sum_bits
);

    wire [511:0] taps_padded = {32'b0, taps_in};

    // Intermediate registered outputs.
    wire [511:0] s1;  // 256 x 2-bit
    wire [383:0] s2;  // 128 x 3-bit
    wire [255:0] s3;  //  64 x 4-bit
    wire [159:0] s4;  //  32 x 5-bit
    wire [95:0]  s5;  //  16 x 6-bit
    wire [55:0]  s6;  //   8 x 7-bit
    wire [31:0]  s7;  //   4 x 8-bit
    wire [17:0]  s8;  //   2 x 9-bit
    wire [9:0]   s9;  //   1 x 10-bit

    sum1s_stage #(.STAGE(1), .NUM_STAGES(NUM_STAGES)) u_stage1 (
        .sample_clk(sample_clk),
        .din(taps_padded),
        .dout(s1)
    );

    sum1s_stage #(.STAGE(2), .NUM_STAGES(NUM_STAGES)) u_stage2 (
        .sample_clk(sample_clk),
        .din(s1),
        .dout(s2)
    );

    sum1s_stage #(.STAGE(3), .NUM_STAGES(NUM_STAGES)) u_stage3 (
        .sample_clk(sample_clk),
        .din(s2),
        .dout(s3)
    );

    sum1s_stage #(.STAGE(4), .NUM_STAGES(NUM_STAGES)) u_stage4 (
        .sample_clk(sample_clk),
        .din(s3),
        .dout(s4)
    );

    sum1s_stage #(.STAGE(5), .NUM_STAGES(NUM_STAGES)) u_stage5 (
        .sample_clk(sample_clk),
        .din(s4),
        .dout(s5)
    );

    sum1s_stage #(.STAGE(6), .NUM_STAGES(NUM_STAGES)) u_stage6 (
        .sample_clk(sample_clk),
        .din(s5),
        .dout(s6)
    );

    sum1s_stage #(.STAGE(7), .NUM_STAGES(NUM_STAGES)) u_stage7 (
        .sample_clk(sample_clk),
        .din(s6),
        .dout(s7)
    );

    sum1s_stage #(.STAGE(8), .NUM_STAGES(NUM_STAGES)) u_stage8 (
        .sample_clk(sample_clk),
        .din(s7),
        .dout(s8)
    );

    sum1s_stage #(.STAGE(9), .NUM_STAGES(NUM_STAGES)) u_stage9 (
        .sample_clk(sample_clk),
        .din(s8),
        .dout(s9)
    );

    assign sum_bits = s9;

endmodule
