`timescale 1ns / 1ps
// ============================================================================
// des_soc_top.v —— 单通道 DES SoC 集成顶层
//
// 数据面：AXI4-Stream（64bit TDATA + TVALID/TREADY/TLAST）
// 控制面：AXI4-Lite（密钥、模式、使能、状态、换钥保护）
//
// 关键设计：
//  - 参数化复位同步（SYNC_RESET=1 时自带异步置位/同步释放，作为子模块被上层集成时
//    可设 SYNC_RESET=0 直接共享上层 CRG 唯一同步复位，避免多同步器偏斜或二次同步）；
//  - 数据通路输入门控同时检查 enable_w 与 ready_key_w，子密钥未就绪期间硬件自动反压。
// ============================================================================
module des_soc_top #(
    parameter integer SYNC_RESET = 1
)(
    input  wire        clk,
    input  wire        rst_n,

    // ---- AXI4-Stream slave（数据入）----
    input  wire        s_axis_tvalid,
    output wire        s_axis_tready,
    input  wire [63:0] s_axis_tdata,
    input  wire        s_axis_tlast,

    // ---- AXI4-Stream master（数据出）----
    output wire        m_axis_tvalid,
    input  wire        m_axis_tready,
    output wire [63:0] m_axis_tdata,
    output wire        m_axis_tlast,

    // ---- AXI4-Lite slave（控制面）----
    input  wire        s_axil_awvalid,
    output wire        s_axil_awready,
    input  wire [31:0] s_axil_awaddr,
    input  wire        s_axil_wvalid,
    output wire        s_axil_wready,
    input  wire [31:0] s_axil_wdata,
    input  wire [3:0]  s_axil_wstrb,
    output wire        s_axil_bvalid,
    input  wire        s_axil_bready,
    output wire [1:0]  s_axil_bresp,
    input  wire        s_axil_arvalid,
    output wire        s_axil_arready,
    input  wire [31:0] s_axil_araddr,
    output wire        s_axil_rvalid,
    input  wire        s_axil_rready,
    output wire [31:0] s_axil_rdata,
    output wire [1:0]  s_axil_rresp,

    // ---- 状态输出（供上层与验证观测）----
    output wire        ready_key_o
);

    wire [63:0] key_w;
    wire        load_key_w;
    wire        encrypt_w;
    wire        enable_w;
    wire        ready_key_w;
    wire [5:0]  in_flight_w;    // LAST_FIFO_AW=5 → 计数位宽 6

    assign ready_key_o = ready_key_w;

    // ------------------------------------------------------------------
    // 复位树选择：独立顶层时启用 2FF 同步释放；上层已集中同步时直通
    // ------------------------------------------------------------------
    wire rst_n_sync;
    generate
        if (SYNC_RESET != 0) begin : g_rst_sync
            (* ASYNC_REG = "TRUE" *) reg [1:0] rst_sync_ff;
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) rst_sync_ff <= 2'b00;
                else        rst_sync_ff <= {rst_sync_ff[0], 1'b1};
            end
            assign rst_n_sync = rst_sync_ff[1];
        end else begin : g_rst_pass
            assign rst_n_sync = rst_n;
        end
    endgenerate

    des_axil_regs u_regs (
        .clk            (clk),
        .rst_n          (rst_n_sync),
        .s_axil_awvalid (s_axil_awvalid), .s_axil_awready(s_axil_awready), .s_axil_awaddr(s_axil_awaddr),
        .s_axil_wvalid  (s_axil_wvalid),  .s_axil_wready (s_axil_wready),  .s_axil_wdata (s_axil_wdata),
        .s_axil_wstrb   (s_axil_wstrb),
        .s_axil_bvalid  (s_axil_bvalid),  .s_axil_bready (s_axil_bready),  .s_axil_bresp (s_axil_bresp),
        .s_axil_arvalid (s_axil_arvalid), .s_axil_arready(s_axil_arready), .s_axil_araddr(s_axil_araddr),
        .s_axil_rvalid  (s_axil_rvalid),  .s_axil_rready (s_axil_rready),  .s_axil_rdata (s_axil_rdata),
        .s_axil_rresp   (s_axil_rresp),
        .key_o          (key_w),
        .load_key_o     (load_key_w),
        .encrypt_o      (encrypt_w),
        .des_enable_o   (enable_w),
        .ready_key_i    (ready_key_w),
        .busy_i         (|in_flight_w)
    );

    // 仅当软件使能且子密钥预计算完成时才握手接收明密文，防止未就绪密钥污染数据流
    wire datapath_ready = enable_w && ready_key_w;
    wire axis_in_valid  = s_axis_tvalid && datapath_ready;
    wire axis_in_ready;
    assign s_axis_tready = axis_in_ready && datapath_ready;

    des_axis_wrap #(.LAST_FIFO_AW(5)) u_axis (
        .clk           (clk),
        .rst_n         (rst_n_sync),
        .s_axis_tvalid (axis_in_valid),
        .s_axis_tready (axis_in_ready),
        .s_axis_tdata  (s_axis_tdata),
        .s_axis_tlast  (s_axis_tlast),
        .m_axis_tvalid (m_axis_tvalid),
        .m_axis_tready (m_axis_tready),
        .m_axis_tdata  (m_axis_tdata),
        .m_axis_tlast  (m_axis_tlast),
        .load_key_i    (load_key_w),
        .key_i         (key_w),
        .ready_key_o   (ready_key_w),
        .encrypt_i     (encrypt_w),
        .in_flight_o   (in_flight_w)
    );

endmodule
