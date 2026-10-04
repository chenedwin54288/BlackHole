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
    output pulse_out
);

    // states: IDLE -> STRETCHING
    reg [0:0] state, next_state;
    localparam IDLE = 1'b0,
               STRETCHING = 1'b1;
               
    // assume maximum stretch is up to 2^32
    reg [31:0] cnt = 32'd1; 
    
    // state transition logic
    always @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
            cnt <= 32'd1;
        end else begin
            state <= next_state;
           
            if (state == STRETCHING) begin
                cnt <= cnt + 32'd1;
            end else 
                cnt <= 32'd1; 
        end 
    end 
    
    // combinational logic
    always @(*) begin
        next_state = state; 
        
        case (state)
            IDLE: next_state = pulse_in ? STRETCHING : IDLE;
            STRETCHING: next_state = (cnt == STRETCH) ? IDLE : STRETCHING;  
            default: next_state = IDLE;
        endcase
    end 
    
    assign pulse_out = (state == STRETCHING) ? 1 : 0;
   
endmodule
