`timescale 1ns / 1ps
// ============================================================================
// tb_axis_arb_sat.v —— OPT-3 计数器饱和边界用例
//
// 用 CNT_W=4 的小计数器把 32 位回绕压缩到 16 拍内可测：
//   - ch0 连续 20 beats -> beats_in/out 饱和在 15，不回绕；
//   - ch0 20 个单拍包    -> packets_in/out 饱和在 15；
//   - ch1 同样各来一遍。
// 通过标志：AXIS ARB SAT PASS
// ============================================================================
module tb_axis_arb_sat;

    reg         clk;
    reg         rst_n;

    reg         s0_tvalid;
    wire        s0_tready;
    reg  [63:0] s0_tdata;
    reg         s0_tlast;

    reg         s1_tvalid;
    wire        s1_tready;
    reg  [63:0] s1_tdata;
    reg         s1_tlast;

    wire        m_tvalid;
    reg         m_tready;
    wire [63:0] m_tdata;
    wire        m_tlast;
    wire        m_tuser;

    wire [4:0]  fifo0_count, fifo1_count;
    wire        fifo0_full, fifo1_full;
    wire        fifo0_af, fifo1_af;
    wire        ch0_done, ch1_done;
    wire        cur_ch, arb_lock, arb_busy;

    wire [3:0]  ch0_beats_in, ch0_packets_in, ch0_beats_out, ch0_packets_out;
    wire [3:0]  ch0_stall, ch0_blocked;
    wire [3:0]  ch1_beats_in, ch1_packets_in, ch1_beats_out, ch1_packets_out;
    wire [3:0]  ch1_stall, ch1_blocked;

    axis_arb2 #(
        .DATA_W (64),
        .FIFO_AW(4),
        .CNT_W  (4)          // 16 拍即可饱和
    ) dut (
        .clk                  (clk),
        .rst_n                (rst_n),
        .s0_axis_tvalid       (s0_tvalid),
        .s0_axis_tready       (s0_tready),
        .s0_axis_tdata        (s0_tdata),
        .s0_axis_tlast        (s0_tlast),
        .s1_axis_tvalid       (s1_tvalid),
        .s1_axis_tready       (s1_tready),
        .s1_axis_tdata        (s1_tdata),
        .s1_axis_tlast        (s1_tlast),
        .m_axis_tvalid        (m_tvalid),
        .m_axis_tready        (m_tready),
        .m_axis_tdata         (m_tdata),
        .m_axis_tlast         (m_tlast),
        .m_axis_tuser         (m_tuser),
        .enable               (1'b1),
        .arb_mode             (1'b0),
        .almost_full_thresh0  (8'd8),
        .almost_full_thresh1  (8'd8),
        .clear_counters       (1'b0),
        .fifo0_count_o        (fifo0_count),
        .fifo1_count_o        (fifo1_count),
        .fifo0_full_o         (fifo0_full),
        .fifo1_full_o         (fifo1_full),
        .fifo0_almost_full_o  (fifo0_af),
        .fifo1_almost_full_o  (fifo1_af),
        .ch0_done_o           (ch0_done),
        .ch1_done_o           (ch1_done),
        .cur_ch_o             (cur_ch),
        .lock_o               (arb_lock),
        .busy_o               (arb_busy),
        .ch0_beats_in_o       (ch0_beats_in),
        .ch0_packets_in_o     (ch0_packets_in),
        .ch0_beats_out_o      (ch0_beats_out),
        .ch0_packets_out_o    (ch0_packets_out),
        .ch0_stall_o          (ch0_stall),
        .ch0_blocked_o        (ch0_blocked),
        .ch1_beats_in_o       (ch1_beats_in),
        .ch1_packets_in_o     (ch1_packets_in),
        .ch1_beats_out_o      (ch1_beats_out),
        .ch1_packets_out_o    (ch1_packets_out),
        .ch1_stall_o          (ch1_stall),
        .ch1_blocked_o        (ch1_blocked)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    assign m_tready = 1'b1;

    integer err;

    task send0_beats;
        input integer n;
        input integer id;
        integer k;
        begin
            for (k = 0; k < n; k = k + 1) begin
                @(posedge clk);
                s0_tvalid <= 1'b1;
                s0_tdata  <= {32'hA000_0000 | (id << 8) | k, 32'h0};
                s0_tlast  <= (k == n-1);
                @(posedge clk);
                while (!s0_tready) @(posedge clk);
                s0_tvalid <= 1'b0;
                s0_tlast  <= 1'b0;
            end
            s0_tvalid <= 1'b0;
            s0_tlast  <= 1'b0;
        end
    endtask

    task send0_single;
        input integer n;
        integer k;
        begin
            for (k = 0; k < n; k = k + 1) begin
                @(posedge clk);
                s0_tvalid <= 1'b1;
                s0_tdata  <= {32'hA000_1000 | k, 32'h0};
                s0_tlast  <= 1'b1;
                @(posedge clk);
                while (!s0_tready) @(posedge clk);
                s0_tvalid <= 1'b0;
                s0_tlast  <= 1'b0;
            end
        end
    endtask

    task send1_beats;
        input integer n;
        input integer id;
        integer k;
        begin
            for (k = 0; k < n; k = k + 1) begin
                @(posedge clk);
                s1_tvalid <= 1'b1;
                s1_tdata  <= {32'hB000_0000 | (id << 8) | k, 32'h0};
                s1_tlast  <= (k == n-1);
                @(posedge clk);
                while (!s1_tready) @(posedge clk);
                s1_tvalid <= 1'b0;
                s1_tlast  <= 1'b0;
            end
            s1_tvalid <= 1'b0;
            s1_tlast  <= 1'b0;
        end
    endtask

    task send1_single;
        input integer n;
        integer k;
        begin
            for (k = 0; k < n; k = k + 1) begin
                @(posedge clk);
                s1_tvalid <= 1'b1;
                s1_tdata  <= {32'hB000_1000 | k, 32'h0};
                s1_tlast  <= 1'b1;
                @(posedge clk);
                while (!s1_tready) @(posedge clk);
                s1_tvalid <= 1'b0;
                s1_tlast  <= 1'b0;
            end
        end
    endtask

    initial begin
        rst_n = 1'b0;
        s0_tvalid = 1'b0; s0_tdata = 64'h0; s0_tlast = 1'b0;
        s1_tvalid = 1'b0; s1_tdata = 64'h0; s1_tlast = 1'b0;
        err = 0;
        #50 rst_n = 1'b1;
        #20;

        // ch0: 20 beats -> beats 饱和 15
        send0_beats(20, 0);
        #1000;
        if (ch0_beats_in  !== 4'hF) begin err=err+1; $display("ERR ch0 beats_in=%0d", ch0_beats_in); end
        if (ch0_beats_out !== 4'hF) begin err=err+1; $display("ERR ch0 beats_out=%0d", ch0_beats_out); end

        // ch0: 20 个单拍包 -> packets 饱和 15
        send0_single(20);
        #1000;
        if (ch0_packets_in  !== 4'hF) begin err=err+1; $display("ERR ch0 packets_in=%0d", ch0_packets_in); end
        if (ch0_packets_out !== 4'hF) begin err=err+1; $display("ERR ch0 packets_out=%0d", ch0_packets_out); end

        // ch1: 20 beats
        send1_beats(20, 0);
        #1000;
        if (ch1_beats_in  !== 4'hF) begin err=err+1; $display("ERR ch1 beats_in=%0d", ch1_beats_in); end
        if (ch1_beats_out !== 4'hF) begin err=err+1; $display("ERR ch1 beats_out=%0d", ch1_beats_out); end

        // ch1: 20 个单拍包
        send1_single(20);
        #1000;
        if (ch1_packets_in  !== 4'hF) begin err=err+1; $display("ERR ch1 packets_in=%0d", ch1_packets_in); end
        if (ch1_packets_out !== 4'hF) begin err=err+1; $display("ERR ch1 packets_out=%0d", ch1_packets_out); end

        #100;
        if (err == 0) $display("AXIS ARB SAT PASS : counts saturate at 15");
        else          $display("AXIS ARB SAT FAIL : err=%0d", err);
        $finish;
    end

    initial begin
        #200000;
        $display("AXIS ARB SAT FAIL : TIMEOUT");
        $finish;
    end

endmodule
