`timescale 1ns / 1ps
// ============================================================================
// axil_2to1_demux.v —— 1 个 AXI4-Lite 从端口 -> 2 个 AXI4-Lite 主端口 + 越界错误吸收
//
// 地址映射（完整校验高位 addr[31:9]，消除地址镜像混叠）：
//   0x0000_0000 – 0x0000_00FF  -> m0（DES 控制面）
//   0x0000_0100 – 0x0000_01FF  -> m1（仲裁器控制面）
//   >= 0x0000_0200             -> 内置 Default Error Slave，返回 DECERR (2'b11)
//
// 约束/取舍：
//  - 单 outstanding：aw_seen / ar_seen 在响应握手后清除；
//  - W 等 AW 握手后按锁存目标分发，保证 AW/W 路由原子性且不引入跨从机组合环；
//  - 读地址在 AR 握手时锁存，R 数据与响应按锁存目标回送。
// ============================================================================
module axil_2to1_demux (
    input  wire        clk,
    input  wire        rst_n,

    // ---- slave ----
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

    // ---- master 0 (DES: 0x000-0x0FF) ----
    output wire        m0_awvalid,
    input  wire        m0_awready,
    output wire [31:0] m0_awaddr,
    output wire        m0_wvalid,
    input  wire        m0_wready,
    output wire [31:0] m0_wdata,
    output wire [3:0]  m0_wstrb,
    input  wire        m0_bvalid,
    output wire        m0_bready,
    input  wire [1:0]  m0_bresp,
    output wire        m0_arvalid,
    input  wire        m0_arready,
    output wire [31:0] m0_araddr,
    input  wire        m0_rvalid,
    output wire        m0_rready,
    input  wire [31:0] m0_rdata,
    input  wire [1:0]  m0_rresp,

    // ---- master 1 (arbiter: 0x100-0x1FF) ----
    output wire        m1_awvalid,
    input  wire        m1_awready,
    output wire [31:0] m1_awaddr,
    output wire        m1_wvalid,
    input  wire        m1_wready,
    output wire [31:0] m1_wdata,
    output wire [3:0]  m1_wstrb,
    input  wire        m1_bvalid,
    output wire        m1_bready,
    input  wire [1:0]  m1_bresp,
    output wire        m1_arvalid,
    input  wire        m1_arready,
    output wire [31:0] m1_araddr,
    input  wire        m1_rvalid,
    output wire        m1_rready,
    input  wire [31:0] m1_rdata,
    input  wire [1:0]  m1_rresp
);

    localparam [1:0] SEL_M0  = 2'd0;
    localparam [1:0] SEL_M1  = 2'd1;
    localparam [1:0] SEL_ERR = 2'd2;
    localparam [1:0] AXI_DECERR = 2'b11;

    wire [1:0] aw_dec = (|s_axil_awaddr[31:9]) ? SEL_ERR :
                        (s_axil_awaddr[8]      ? SEL_M1  : SEL_M0);
    wire [1:0] ar_dec = (|s_axil_araddr[31:9]) ? SEL_ERR :
                        (s_axil_araddr[8]      ? SEL_M1  : SEL_M0);

    reg        aw_seen;
    reg  [1:0] aw_sel_r;
    reg        err_w_done;

    reg        ar_seen;
    reg  [1:0] ar_sel_r;

    // ------------------------------------------------------------------
    // write: AW 先握手锁存目标，W 与 B 按锁存目标路由
    // ------------------------------------------------------------------
    wire tgt_awready = (aw_dec == SEL_M0) ? m0_awready :
                       (aw_dec == SEL_M1) ? m1_awready : 1'b1;

    assign s_axil_awready = !aw_seen && tgt_awready;
    assign m0_awvalid     = s_axil_awvalid && !aw_seen && (aw_dec == SEL_M0);
    assign m1_awvalid     = s_axil_awvalid && !aw_seen && (aw_dec == SEL_M1);
    assign m0_awaddr      = s_axil_awaddr;
    assign m1_awaddr      = s_axil_awaddr;

    wire tgt_wready = (aw_sel_r == SEL_M0) ? m0_wready :
                      (aw_sel_r == SEL_M1) ? m1_wready : !err_w_done;

    assign s_axil_wready = aw_seen && tgt_wready;
    assign m0_wvalid     = s_axil_wvalid && aw_seen && (aw_sel_r == SEL_M0);
    assign m1_wvalid     = s_axil_wvalid && aw_seen && (aw_sel_r == SEL_M1);
    assign m0_wdata      = s_axil_wdata;
    assign m1_wdata      = s_axil_wdata;
    assign m0_wstrb      = s_axil_wstrb;
    assign m1_wstrb      = s_axil_wstrb;

    wire tgt_bvalid = (aw_sel_r == SEL_M0) ? m0_bvalid :
                      (aw_sel_r == SEL_M1) ? m1_bvalid : err_w_done;

    assign s_axil_bvalid = aw_seen && tgt_bvalid;
    assign s_axil_bresp  = (aw_sel_r == SEL_M0) ? m0_bresp :
                           (aw_sel_r == SEL_M1) ? m1_bresp : AXI_DECERR;
    assign m0_bready     = s_axil_bready && aw_seen && (aw_sel_r == SEL_M0);
    assign m1_bready     = s_axil_bready && aw_seen && (aw_sel_r == SEL_M1);

    wire aw_fire = s_axil_awvalid && s_axil_awready;
    wire w_fire  = s_axil_wvalid  && s_axil_wready;
    wire b_fire  = s_axil_bvalid  && s_axil_bready;

    // ------------------------------------------------------------------
    // read: AR 握手锁存目标，R 按锁存目标回送
    // ------------------------------------------------------------------
    wire tgt_arready = (ar_dec == SEL_M0) ? m0_arready :
                       (ar_dec == SEL_M1) ? m1_arready : 1'b1;

    assign s_axil_arready = !ar_seen && tgt_arready;
    assign m0_arvalid     = s_axil_arvalid && !ar_seen && (ar_dec == SEL_M0);
    assign m1_arvalid     = s_axil_arvalid && !ar_seen && (ar_dec == SEL_M1);
    assign m0_araddr      = s_axil_araddr;
    assign m1_araddr      = s_axil_araddr;

    wire tgt_rvalid = (ar_sel_r == SEL_M0) ? m0_rvalid :
                      (ar_sel_r == SEL_M1) ? m1_rvalid : 1'b1;

    assign s_axil_rvalid = ar_seen && tgt_rvalid;
    assign s_axil_rdata  = (ar_sel_r == SEL_M0) ? m0_rdata :
                           (ar_sel_r == SEL_M1) ? m1_rdata : 32'hDEAD_BEEF;
    assign s_axil_rresp  = (ar_sel_r == SEL_M0) ? m0_rresp :
                           (ar_sel_r == SEL_M1) ? m1_rresp : AXI_DECERR;
    assign m0_rready     = s_axil_rready && ar_seen && (ar_sel_r == SEL_M0);
    assign m1_rready     = s_axil_rready && ar_seen && (ar_sel_r == SEL_M1);

    wire ar_fire = s_axil_arvalid && s_axil_arready;
    wire r_fire  = s_axil_rvalid  && s_axil_rready;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            aw_seen    <= 1'b0;
            aw_sel_r   <= SEL_M0;
            err_w_done <= 1'b0;
            ar_seen    <= 1'b0;
            ar_sel_r   <= SEL_M0;
        end else begin
            if (aw_fire) begin
                aw_seen    <= 1'b1;
                aw_sel_r   <= aw_dec;
                err_w_done <= 1'b0;
            end else if (b_fire) begin
                aw_seen    <= 1'b0;
                err_w_done <= 1'b0;
            end else if (aw_seen && (aw_sel_r == SEL_ERR) && w_fire) begin
                err_w_done <= 1'b1;
            end

            if (ar_fire) begin
                ar_seen  <= 1'b1;
                ar_sel_r <= ar_dec;
            end else if (r_fire) begin
                ar_seen  <= 1'b0;
            end
        end
    end

endmodule
