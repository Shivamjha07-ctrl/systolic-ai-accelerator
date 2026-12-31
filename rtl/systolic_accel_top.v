//==============================================================================
// File: systolic_accel_top.v
// Description: Top-Level 4x4 INT8 Systolic AI Accelerator with AXI4-Stream I/O,
//              ReLU + Requantization Post-Processor, and Activity Clock-Gating
//==============================================================================
`timescale 1ns/1ps

module systolic_accel_top (
    input  wire        clk,
    input  wire        rst_n,
    // Configuration CSR Inputs
    input  wire        cfg_relu_en,
    input  wire [4:0]  cfg_shift_amt,
    // AXI4-Stream Input (64-bit: [31:0]=A_col(4xINT8), [63:32]=B_row(4xINT8))
    input  wire [63:0] s_axis_tdata,
    input  wire        s_axis_tvalid,
    output wire        s_axis_tready,
    input  wire        s_axis_tlast,
    // AXI4-Stream Output (16 beats row-major: INT32 raw + INT8 quantized)
    output wire [31:0] m_axis_tdata,
    output wire [7:0]  m_axis_qdata,
    output wire        m_axis_tvalid,
    input  wire        m_axis_tready,
    output wire        m_axis_tlast,
    // Low-Power & Performance Telemetry
    output wire        pe_clk_active,
    output reg  [31:0] perf_total_cycles,
    output reg  [31:0] perf_active_cycles,
    output reg  [31:0] perf_gated_cycles,
    output reg  [31:0] perf_tiles_done
);
    localparam [1:0] ST_IDLE   = 2'd0;
    localparam [1:0] ST_FEED   = 2'd1;
    localparam [1:0] ST_DRAIN  = 2'd2;
    localparam [1:0] ST_OUTPUT = 2'd3;

    // 4x4 array requires 2*N - 2 = 6 drain cycles after final feed beat
    localparam [3:0] DRAIN_CYCLES = 4'd6;

    reg [1:0]  state;
    reg [3:0]  drain_cnt;
    reg [3:0]  out_idx;
    reg        acc_clear_r;

    wire [511:0] c_mat_out;
    wire         feed_fire  = (state == ST_IDLE || state == ST_FEED) && s_axis_tvalid && s_axis_tready;
    wire         drain_step = (state == ST_DRAIN);
    wire         array_en   = feed_fire || drain_step;

    assign pe_clk_active = array_en;
    assign s_axis_tready = (state == ST_IDLE || state == ST_FEED) && !acc_clear_r;

    wire [31:0] a_col_mux = feed_fire ? s_axis_tdata[31:0]  : 32'd0;
    wire [31:0] b_row_mux = feed_fire ? s_axis_tdata[63:32] : 32'd0;

    systolic_array_4x4 u_array (
        .clk       (clk),
        .rst_n     (rst_n),
        .en        (array_en),
        .acc_clear (acc_clear_r),
        .a_col_in  (a_col_mux),
        .b_row_in  (b_row_mux),
        .c_mat_out (c_mat_out)
    );

    // Output element mux + ReLU/Requantization post-processor
    wire signed [31:0] sel_acc = $signed(c_mat_out[({5'd0, out_idx} * 32) +: 32]);
    wire signed [7:0]  sel_q;

    postproc_quant u_postproc (
        .acc_in    (sel_acc),
        .relu_en   (cfg_relu_en),
        .shift_amt (cfg_shift_amt),
        .q_out     (sel_q)
    );

    assign m_axis_tvalid = (state == ST_OUTPUT);
    assign m_axis_tdata  = sel_acc;
    assign m_axis_qdata  = sel_q;
    assign m_axis_tlast  = (state == ST_OUTPUT) && (out_idx == 4'd15);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state              <= ST_IDLE;
            drain_cnt          <= 4'd0;
            out_idx            <= 4'd0;
            acc_clear_r        <= 1'b0;
            perf_total_cycles  <= 32'd0;
            perf_active_cycles <= 32'd0;
            perf_gated_cycles  <= 32'd0;
            perf_tiles_done    <= 32'd0;
        end else begin
            acc_clear_r       <= 1'b0;
            perf_total_cycles <= perf_total_cycles + 32'd1;
            if (array_en)
                perf_active_cycles <= perf_active_cycles + 32'd1;
            else
                perf_gated_cycles  <= perf_gated_cycles + 32'd1;

            case (state)
                ST_IDLE: begin
                    if (feed_fire) begin
                        if (s_axis_tlast) begin
                            drain_cnt <= 4'd0;
                            state     <= ST_DRAIN;
                        end else begin
                            state <= ST_FEED;
                        end
                    end
                end
                ST_FEED: begin
                    if (feed_fire && s_axis_tlast) begin
                        drain_cnt <= 4'd0;
                        state     <= ST_DRAIN;
                    end
                end
                ST_DRAIN: begin
                    if (drain_cnt == DRAIN_CYCLES - 4'd1) begin
                        out_idx <= 4'd0;
                        state   <= ST_OUTPUT;
                    end else begin
                        drain_cnt <= drain_cnt + 4'd1;
                    end
                end
                ST_OUTPUT: begin
                    if (m_axis_tvalid && m_axis_tready) begin
                        if (out_idx == 4'd15) begin
                            acc_clear_r     <= 1'b1;
                            perf_tiles_done <= perf_tiles_done + 32'd1;
                            state           <= ST_IDLE;
                        end else begin
                            out_idx <= out_idx + 4'd1;
                        end
                    end
                end
                default: state <= ST_IDLE;
            endcase
        end
    end

endmodule
