`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2026/09/27 17:26:27
// Design Name: 
// Module Name: pcs_extender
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


module pcs_extender#(
    parameter STRETCH = 4
)(
    input clk,  
    input rst,
    input pulse_in,        
    output reg pulse_out
);

    reg async_reset = 0;
    reg [31:0] cnt = 32'd0; 
    
    // async edge latch
    always @(posedge pulse_in) begin
        if (async_reset) begin
            pulse_out <= 0;   
        end else begin
            pulse_out <= 1;
        end 
    end
    
    always @(posedge clk) begin
        if(rst) begin
            cnt <= 0;
            async_reset <= 1;
        end else begin
            if(pulse_out) begin
                if(cnt < STRETCH) begin
                    cnt <= cnt + 1;
                end else begin
                    cnt <= 0;
                    async_reset <= 1;
                end
            end else begin
                async_reset <= 0;
            end
        end
    end
   
endmodule
