`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2026/11/11 00:53:00
// Design Name: 
// Module Name: merge2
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


module merge2(
    input wire sample_clk,
    input [9:0] n0,
    input [9:0] n1,
    input [9:0] n2,
    input [9:0] n3,
    
    output [11:0] merge_result
    );
    
    reg [10:0] sum01, sum23;
    reg [11:0] virtual_code;
    
    always @(posedge sample_clk) begin
        // Merge stage 1
        sum01 <= {1'b0, n0} + {1'b0, n1};
        sum23 <= {1'b0, n2} + {1'b0, n3};
    
        // Merge stage 2
        virtual_code <= {1'b0, sum01} + {1'b0, sum23};
    end
    
    assign merge_result = virtual_code;
endmodule
