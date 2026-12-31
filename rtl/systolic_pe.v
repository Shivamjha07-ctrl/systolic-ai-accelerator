//==============================================================================
// File: systolic_pe.v
// Description: Output-Stationary INT8xINT8 -> INT32 Processing Element (PE)
//              With Activity-Based Clock-Enable Gating for Low-Power Operation
//==============================================================================
`timescale 1ns/1ps

module systolic_pe (
    input  wire               clk,
    input  wire               rst_n,
    input  wire               en,
    input  wire               acc_clear,
    input  wire signed [7:0]  a_in,
    input  wire signed [7:0]  b_in,
    output reg  signed [7:0]  a_out,
    output reg  signed [7:0]  b_out,
    output reg  signed [31:0] acc_out
);
    wire signed [15:0] prod = a_in * b_in;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            a_out   <= 8'sd0;
            b_out   <= 8'sd0;
            acc_out <= 32'sd0;
        end else if (acc_clear) begin
            a_out   <= 8'sd0;
            b_out   <= 8'sd0;
            acc_out <= 32'sd0;
        end else if (en) begin
            a_out   <= a_in;
            b_out   <= b_in;
            acc_out <= acc_out + {{16{prod[15]}}, prod};
        end
    end

endmodule
