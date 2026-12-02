# ============================================================================
# des_arb_cdc.sdc —— 多时钟 2 通道安全加密前端完整时序约束
#   wclk0 = 100.0 MHz (10.0ns)  通道 0 异步写域
#   wclk1 = 142.8 MHz ( 7.0ns)  通道 1 异步写域
#   clk   = 250.0 MHz ( 4.0ns)  包级仲裁 + 16 级 DES + 单 AXI4-Lite 核心域
# ============================================================================

create_clock -name wclk0 -period 10.0 [get_ports wclk0]
create_clock -name wclk1 -period  7.0 [get_ports wclk1]
create_clock -name clk   -period  4.0 [get_ports clk]

set_clock_groups -asynchronous -group {wclk0} -group {wclk1} -group {clk}

foreach c {wclk0 wclk1 clk} {
    set_clock_uncertainty -setup 0.10 [get_clocks $c]
    set_clock_uncertainty -hold  0.05 [get_clocks $c]
    set_clock_transition 0.05 [get_clocks $c]
}

# ---- 按真实所属时钟域精确绑定全部输入/输出端口（0 unconstrained）----
set s0_in          [get_ports {s0_axis_tvalid s0_axis_tdata s0_axis_tlast}]
set s0_out         [get_ports {s0_axis_tready fifo0_full}]

set s1_in          [get_ports {s1_axis_tvalid s1_axis_tdata s1_axis_tlast}]
set s1_out         [get_ports {s1_axis_tready fifo1_full}]

set m_in           [get_ports {m_axis_tready}]
set m_out          [get_ports {m_axis_tvalid m_axis_tdata m_axis_tlast}]

set axil_in        [get_ports {s_axil_awvalid s_axil_awaddr s_axil_wvalid s_axil_wdata s_axil_wstrb s_axil_bready s_axil_arvalid s_axil_araddr s_axil_rready}]
set axil_out       [get_ports {s_axil_awready s_axil_wready s_axil_bvalid s_axil_bresp s_axil_arready s_axil_rvalid s_axil_rdata s_axil_rresp}]
set status_clk_out [get_ports {irq_o arb_busy_o ready_key_o fifo0_empty fifo1_empty}]

# AXIS 数据面 IO 预算 2.0ns（各自归属时钟域）
set_input_delay  2.0 -clock wclk0 $s0_in
set_output_delay 2.0 -clock wclk0 $s0_out

set_input_delay  2.0 -clock wclk1 $s1_in
set_output_delay 2.0 -clock wclk1 $s1_out

set_input_delay  2.0 -clock clk   $m_in
set_output_delay 2.0 -clock clk   $m_out

# AXI4-Lite 控制面与状态信号 IO 预算 1.0ns
set_input_delay  1.0 -clock clk   $axil_in
set_output_delay 1.0 -clock clk   $axil_out
set_output_delay 1.0 -clock clk   $status_clk_out

set_load 0.02 [all_outputs]

set non_data_in [get_ports {wclk0 wclk1 clk wrst0_n wrst1_n rst_n}]
set data_in     [remove_from_collection [all_inputs] $non_data_in]
set_driving_cell -lib_cell BUF_X2 -pin Z $data_in

set_max_transition 0.198535 [current_design]

# 外部异步复位端口仅驱动顶层每域唯一 reset_sync 的异步清零端
set_false_path -from [get_ports {wrst0_n wrst1_n rst_n}]
