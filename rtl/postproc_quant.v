//==============================================================================
// File: postproc_quant.v
// Description: ReLU Activation + Arithmetic Right-Shift Requantization +
//              Signed INT8 Saturation Clamping ([-128, 127])
//==============================================================================
`timescale 1ns/1ps

module postproc_quant (
    input  wire signed [31:0] acc_in,
    input  wire               relu_en,
    input  wire [4:0]         shift_amt,
    output reg  signed [7:0]  q_out
);
    wire signed [31:0] after_relu  = (relu_en && acc_in[31]) ? 32'sd0 : acc_in;
    wire signed [31:0] after_shift = after_relu >>> shift_amt;

    always @(*) begin
        if (after_shift > 32'sd127)
            q_out = 8'sd127;
        else if (after_shift < -32'sd128)
            q_out = -8'sd128;
        else
            q_out = after_shift[7:0];
    end

endmodule
