`timescale 1ns/1ps
// ============================================================================
// tb_des_soc_uvm.sv —— 双 agent UVM 平台顶层（控制面 AXI4-Lite RAL + 数据面 AXI4-Stream）
// ============================================================================
`include "uvm_macros.svh"

module tb_des_soc_uvm;
    import uvm_pkg::*;
    import des_uvm_pkg::*;
    import des_axil_pkg::*;
    import des_ral_pkg::*;
    import des_ral_adapter_pkg::*;
    import des_soc_env_pkg::*;
    import des_soc_test_pkg::*;

    logic clk = 1'b0;
    always #5 clk = ~clk;   // 100 MHz

    des_if  dif (.clk(clk));
    axil_if aif (.clk(clk));

    assign aif.rst_n   = dif.rst_n;
    assign dif.tlast_i = 1'b0;

    des_soc_top dut (
        .clk            (clk),
        .rst_n          (dif.rst_n),
        // 数据面
        .s_axis_tvalid  (dif.valid_i),
        .s_axis_tready  (dif.ready_o),
        .s_axis_tdata   (dif.data_i),
        .s_axis_tlast   (dif.tlast_i),
        .m_axis_tvalid  (dif.valid_o),
        .m_axis_tready  (dif.ready_i),
        .m_axis_tdata   (dif.data_o),
        .m_axis_tlast   (dif.tlast_o),
        // 控制面
        .s_axil_awvalid (aif.awvalid), .s_axil_awready(aif.awready), .s_axil_awaddr(aif.awaddr),
        .s_axil_wvalid  (aif.wvalid),  .s_axil_wready (aif.wready),  .s_axil_wdata (aif.wdata),
        .s_axil_wstrb   (aif.wstrb),
        .s_axil_bvalid  (aif.bvalid),  .s_axil_bready (aif.bready),  .s_axil_bresp (aif.bresp),
        .s_axil_arvalid (aif.arvalid), .s_axil_arready(aif.arready), .s_axil_araddr(aif.araddr),
        .s_axil_rvalid  (aif.rvalid),  .s_axil_rready (aif.rready),  .s_axil_rdata (aif.rdata),
        .s_axil_rresp   (aif.rresp),
        // 状态观测
        .ready_key_o    (dif.ready_key_o)
    );

    // SoC 模式下控制信号来自 AXI-Lite 寄存器，引出至接口供功能覆盖率采样（无多驱动）
    assign dif.load_key_i = dut.load_key_w;
    assign dif.encrypt_i  = dut.encrypt_w;
    assign dif.key_i      = dut.key_w;

    initial begin
        uvm_config_db#(virtual des_if)::set(null, "uvm_test_top*", "vif", dif);
        uvm_config_db#(virtual axil_if)::set(null, "uvm_test_top*", "axil_vif", aif);
        run_test("des_soc_override_test");
    end

    initial begin
        #1;
        uvm_top.set_report_verbosity_level(UVM_LOW);
    end

    initial begin
        #20000000;
        `uvm_fatal("TIMEOUT", "SoC UVM 仿真超时")
        $finish;
    end
endmodule
