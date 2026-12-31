//==============================================================================
// File: tb_systolic_accel.v
// Description: AXI4-Stream Co-Verification Testbench for 4x4 INT8 Systolic Array
//==============================================================================
`timescale 1ns/1ps

module tb_systolic_accel;
    reg         clk;
    reg         rst_n;
    reg         cfg_relu_en;
    reg  [4:0]  cfg_shift_amt;
    reg  [63:0] s_axis_tdata;
    reg         s_axis_tvalid;
    wire        s_axis_tready;
    reg         s_axis_tlast;
    wire [31:0] m_axis_tdata;
    wire [7:0]  m_axis_qdata;
    wire        m_axis_tvalid;
    reg         m_axis_tready;
    wire        m_axis_tlast;
    wire        pe_clk_active;
    wire [31:0] perf_total_cycles;
    wire [31:0] perf_active_cycles;
    wire [31:0] perf_gated_cycles;
    wire [31:0] perf_tiles_done;

    systolic_accel_top u_dut (
        .clk                (clk),
        .rst_n              (rst_n),
        .cfg_relu_en        (cfg_relu_en),
        .cfg_shift_amt      (cfg_shift_amt),
        .s_axis_tdata       (s_axis_tdata),
        .s_axis_tvalid      (s_axis_tvalid),
        .s_axis_tready      (s_axis_tready),
        .s_axis_tlast       (s_axis_tlast),
        .m_axis_tdata       (m_axis_tdata),
        .m_axis_qdata       (m_axis_qdata),
        .m_axis_tvalid      (m_axis_tvalid),
        .m_axis_tready      (m_axis_tready),
        .m_axis_tlast       (m_axis_tlast),
        .pe_clk_active      (pe_clk_active),
        .perf_total_cycles  (perf_total_cycles),
        .perf_active_cycles (perf_active_cycles),
        .perf_gated_cycles  (perf_gated_cycles),
        .perf_tiles_done    (perf_tiles_done)
    );

    initial clk = 1'b0;
    always #2.5 clk = ~clk; // 200 MHz target clock

    reg [63:0] stim_mem [0:1023];
    integer    k_len, relu_i, shift_i, stall_seed;
    reg [1023:0] stim_file;
    integer    beat, out_cnt, stall_cnt;

    initial begin
        if (!$value$plusargs("STIM=%s", stim_file)) stim_file = "stim.hex";
        if (!$value$plusargs("K=%d", k_len))        k_len = 4;
        if (!$value$plusargs("RELU=%d", relu_i))    relu_i = 0;
        if (!$value$plusargs("SHIFT=%d", shift_i))  shift_i = 0;
        if (!$value$plusargs("SEED=%d", stall_seed)) stall_seed = 42;

        $readmemh(stim_file, stim_mem);

        cfg_relu_en   = relu_i[0];
        cfg_shift_amt = shift_i[4:0];
        s_axis_tdata  = 64'd0;
        s_axis_tvalid = 1'b0;
        s_axis_tlast  = 1'b0;
        m_axis_tready = 1'b0;

        rst_n = 1'b0;
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk);

        // Stream K input beats with randomized TVALID bubbles
        beat = 0;
        while (beat < k_len) begin
            stall_cnt = ($random(stall_seed) & 2'd1);
            if (stall_cnt == 1) begin
                s_axis_tvalid <= 1'b0;
                @(posedge clk);
            end
            s_axis_tdata  <= stim_mem[beat];
            s_axis_tvalid <= 1'b1;
            s_axis_tlast  <= (beat == k_len - 1);
            @(posedge clk);
            while (!s_axis_tready) @(posedge clk);
            beat = beat + 1;
        end
        s_axis_tvalid <= 1'b0;
        s_axis_tlast  <= 1'b0;

        // Receive 16 output beats with randomized TREADY backpressure
        out_cnt = 0;
        while (out_cnt < 16) begin
            m_axis_tready <= (($random(stall_seed) & 2'd3) != 2'd0);
            @(posedge clk);
            if (m_axis_tvalid && m_axis_tready) begin
                $display("OUT %0d %08h %02h %0d", out_cnt, m_axis_tdata, m_axis_qdata, m_axis_tlast);
                out_cnt = out_cnt + 1;
            end
        end
        m_axis_tready <= 1'b0;
        repeat (2) @(posedge clk);

        $display("PERF total=%0d active=%0d gated=%0d tiles=%0d",
                 perf_total_cycles, perf_active_cycles, perf_gated_cycles, perf_tiles_done);
        $finish;
    end
endmodule
