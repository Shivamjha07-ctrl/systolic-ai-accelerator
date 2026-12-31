//==============================================================================
// File: systolic_array_4x4.v
// Description: 4x4 Output-Stationary Systolic Array (16 INT8 MACs/cycle)
//              Includes integrated diagonal input skew shift-registers so
//              controllers feed unskewed A columns & B rows cleanly.
//==============================================================================
`timescale 1ns/1ps

module systolic_array_4x4 (
    input  wire               clk,
    input  wire               rst_n,
    input  wire               en,
    input  wire               acc_clear,
    // Unskewed 4-element column of A and 4-element row of B (packed INT8)
    input  wire [31:0]        a_col_in,
    input  wire [31:0]        b_row_in,
    // 16 INT32 accumulated outputs (row-major: c_out[r*4+c])
    output wire [511:0]       c_mat_out
);
    wire signed [7:0] a_raw [0:3];
    wire signed [7:0] b_raw [0:3];

    assign a_raw[0] = $signed(a_col_in[7:0]);
    assign a_raw[1] = $signed(a_col_in[15:8]);
    assign a_raw[2] = $signed(a_col_in[23:16]);
    assign a_raw[3] = $signed(a_col_in[31:24]);

    assign b_raw[0] = $signed(b_row_in[7:0]);
    assign b_raw[1] = $signed(b_row_in[15:8]);
    assign b_raw[2] = $signed(b_row_in[23:16]);
    assign b_raw[3] = $signed(b_row_in[31:24]);

    // Diagonal Skew Registers: Row r delayed by r cycles, Col c delayed by c cycles
    reg signed [7:0] a_d1_r1;
    reg signed [7:0] a_d1_r2, a_d2_r2;
    reg signed [7:0] a_d1_r3, a_d2_r3, a_d3_r3;

    reg signed [7:0] b_d1_c1;
    reg signed [7:0] b_d1_c2, b_d2_c2;
    reg signed [7:0] b_d1_c3, b_d2_c3, b_d3_c3;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            a_d1_r1 <= 8'sd0;
            a_d1_r2 <= 8'sd0; a_d2_r2 <= 8'sd0;
            a_d1_r3 <= 8'sd0; a_d2_r3 <= 8'sd0; a_d3_r3 <= 8'sd0;
            b_d1_c1 <= 8'sd0;
            b_d1_c2 <= 8'sd0; b_d2_c2 <= 8'sd0;
            b_d1_c3 <= 8'sd0; b_d2_c3 <= 8'sd0; b_d3_c3 <= 8'sd0;
        end else if (acc_clear) begin
            a_d1_r1 <= 8'sd0;
            a_d1_r2 <= 8'sd0; a_d2_r2 <= 8'sd0;
            a_d1_r3 <= 8'sd0; a_d2_r3 <= 8'sd0; a_d3_r3 <= 8'sd0;
            b_d1_c1 <= 8'sd0;
            b_d1_c2 <= 8'sd0; b_d2_c2 <= 8'sd0;
            b_d1_c3 <= 8'sd0; b_d2_c3 <= 8'sd0; b_d3_c3 <= 8'sd0;
        end else if (en) begin
            a_d1_r1 <= a_raw[1];
            a_d1_r2 <= a_raw[2]; a_d2_r2 <= a_d1_r2;
            a_d1_r3 <= a_raw[3]; a_d2_r3 <= a_d1_r3; a_d3_r3 <= a_d2_r3;

            b_d1_c1 <= b_raw[1];
            b_d1_c2 <= b_raw[2]; b_d2_c2 <= b_d1_c2;
            b_d1_c3 <= b_raw[3]; b_d2_c3 <= b_d1_c3; b_d3_c3 <= b_d2_c3;
        end
    end

    // Mesh interconnects: a_bus[r][c] (c=0..4), b_bus[r][c] (r=0..4)
    wire signed [7:0]  a_bus [0:3][0:4];
    wire signed [7:0]  b_bus [0:4][0:3];
    wire signed [31:0] acc   [0:3][0:3];

    assign a_bus[0][0] = a_raw[0];
    assign a_bus[1][0] = a_d1_r1;
    assign a_bus[2][0] = a_d2_r2;
    assign a_bus[3][0] = a_d3_r3;

    assign b_bus[0][0] = b_raw[0];
    assign b_bus[0][1] = b_d1_c1;
    assign b_bus[0][2] = b_d2_c2;
    assign b_bus[0][3] = b_d3_c3;

    genvar r, c;
    generate
        for (r = 0; r < 4; r = r + 1) begin : gen_row
            for (c = 0; c < 4; c = c + 1) begin : gen_col
                systolic_pe u_pe (
                    .clk       (clk),
                    .rst_n     (rst_n),
                    .en        (en),
                    .acc_clear (acc_clear),
                    .a_in      (a_bus[r][c]),
                    .b_in      (b_bus[r][c]),
                    .a_out     (a_bus[r][c+1]),
                    .b_out     (b_bus[r+1][c]),
                    .acc_out   (acc[r][c])
                );
                assign c_mat_out[((r*4 + c)*32) +: 32] = acc[r][c];
            end
        end
    endgenerate

    // Tie off unused boundary outputs for clean -Wall lint
    wire _unused_edges = &{1'b0,
        a_bus[0][4], a_bus[1][4], a_bus[2][4], a_bus[3][4],
        b_bus[4][0], b_bus[4][1], b_bus[4][2], b_bus[4][3]};

endmodule
