# ============================================================================
# des_arb.sdc —— 单时钟 2 通道 AXIS 仲裁 + DES SoC 约束
#   默认 100MHz (10.0ns)；可通过环境变量或 Tcl 变量 CLK_PERIOD 覆写为 4.0ns (250MHz)
# ============================================================================
if {![info exists clk_period]} {
    if {[info exists ::env(CLK_PERIOD)]} {
        set clk_period $::env(CLK_PERIOD)
    } else {
        set clk_period 10.0
    }
}

create_clock -name clk -period $clk_period [get_ports clk]

set_clock_uncertainty -setup 0.10 [get_clocks clk]
set_clock_uncertainty -hold  0.05 [get_clocks clk]
set_clock_transition 0.05 [get_clocks clk]

set clk_coll [get_ports clk]
set rst_coll [get_ports rst_n]
set data_in  [remove_from_collection [remove_from_collection [all_inputs] $clk_coll] $rst_coll]

# 默认数据面 IO 预算 2.0ns
set_input_delay  2.0 -clock clk $data_in
set_output_delay 2.0 -clock clk [all_outputs]
set_load 0.02 [all_outputs]

# 控制面 AXI4-Lite 与状态观测 IO 预算 1.0ns
set axil_in    [get_ports {s_axil_awvalid s_axil_awaddr s_axil_wvalid s_axil_wdata s_axil_wstrb s_axil_bready s_axil_arvalid s_axil_araddr s_axil_rready}]
set axil_out   [get_ports {s_axil_awready s_axil_wready s_axil_bvalid s_axil_bresp s_axil_arready s_axil_rvalid s_axil_rdata s_axil_rresp}]
set status_out [get_ports {irq_o arb_busy_o ready_key_o}]
set_input_delay  1.0 -clock clk $axil_in
set_output_delay 1.0 -clock clk $axil_out
set_output_delay 1.0 -clock clk $status_out

set_driving_cell -lib_cell BUF_X2 -pin Z $data_in
set_max_transition 0.198535 [current_design]

# 外部异步复位仅进入单源复位同步器异步端
set_false_path -from $rst_coll
