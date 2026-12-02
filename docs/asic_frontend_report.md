# 数字前端实现与低功耗分析报告

- **工艺库**：Nangate 45nm Open Cell Library（`typical` 单角，`1.1V`，理想时钟网络，Wire-Load Model `5K_hvratio_1_1`，Pre-CTS）
- **工具链**：Synopsys Design Compiler / PrimeTime / Formality `O-2018.06-SP1`、SpyGlass `L-2016.06`

---

## 1. 时序约束与 CDC 签核策略

1. **全端口分域精确约束（`0` Unconstrained Endpoints）**：
   - 写域 `wclk0`（`10.0ns / 100MHz`）：绑定 `s0_axis_*`（含 `s0_axis_tready`）与 `fifo0_full`，IO 预算 `2.0ns`；
   - 写域 `wclk1`（`7.0ns / 142.8MHz`）：绑定 `s1_axis_*`（含 `s1_axis_tready`）与 `fifo1_full`，IO 预算 `2.0ns`；
   - 核心域 `clk`（`4.0ns / 250MHz`）：数据面 `m_axis_*`（含输入反压 `m_axis_tready`）IO 预算 `2.0ns`，AXI4-Lite 控制面与状态信号 IO 预算 `1.0ns`；
   - DC 与 PrimeTime `check_timing` 均通过，无未约束输入或未约束终点。
2. **SpyGlass CDC 静态检查与格雷码路径延迟核查**：
   - 针对 `des_arb_cdc_top` 运行 SpyGlass `cdc_setup_check / cdc_verify_struct / cdc_verify`（报告见 `verify/spyglass/reports/`）：确认 **0 未同步跨域路径**，三域 `reset_sync` 同步释放结构正确，快到慢格雷码数据保持与 8 项隐式 CDC 属性 **0 失败**；
   - 主 STA 签核采用 `set_clock_groups -asynchronous` 隔离三个异步时钟域；并在 PrimeTime 中解除异步屏蔽后，针对两路异步 FIFO 格雷码指针同步路径（`wgray -> wgray_sync1`、`rgray -> rgray_sync1`）追加 `4.0ns` 最大数据通路延迟核查（`pt_cdc_gray_datapath.rpt`），结果 **0 违例**。
   - **异步复位 removal 说明**：PT `**async_default**` 组报告的 `min_delay/removal` 项（单时钟 `669` 条、多时钟 `750` 条、门控网表 `788` 条）源自单源复位同步器 `CK->Q` 与下游触发器异步清零端在理想零延迟时钟下的同沿静态检查保守性，属已知前端 pre-CTS 现象，不做盲目 `false_path` 掩盖。

---

## 2. 单时钟与多时钟 QoR 汇总

| 指标 | 单时钟 100MHz (`des_arb_soc_top`) | 单时钟 250MHz (`des_arb_soc_top`) | 多时钟 100/142.8/250MHz (`des_arb_cdc_top`) |
|---|---|---|---|
| 总单元数 / 触发器数 | 26,969 / 4,681 | 26,867 / 4,681 | 35,350 / 6,977 |
| 组合 / 非组合面积 (µm²) | 23,735.71 / 22,605.74 | 23,692.09 / 22,605.74 | 29,986.45 / 33,056.35 |
| **总单元面积 (µm²)** | **46,341.46** | **46,297.83** | **63,042.80** |
| PT 各时钟域 Setup 违例 | 0 (`WNS +6.33 ns`) | 0 (`WNS +0.32 ns`) | 三域均 0 (`clk +0.29 / wclk0 +6.91 / wclk1 +3.84 ns`) |
| 250MHz 纯内部 `reg2reg` WNS | — | `+1.64 ns` | **`+1.6618 ns`**（32位饱和计数器自环） |
| PT 各时钟域 `reg2reg` Hold 违例 | 0 (`WNS +0.05 ns`) | 0 (`WNS +0.05 ns`) | 三域均 0 (`WNS +0.04 ns`) |
| Formality 等价比较点 | **4,793 / 4,793 PASS** | **4,793 / 4,793 PASS** | **7,093 / 7,093 PASS** |

- **面积分布分析**：由于 Nangate45 标准单元库不含双口小容量 SRAM 宏，4 个 `16×65-bit` FIFO 均由触发器阵列实现（两个异步 FIFO 各约 `8,339 µm²`，两个同步 FIFO 各约 `7,778 µm²`），合计 `32,234.4 µm²`（占 **51.1%**）；16 级 DES 流水线核心（含随路 `enc` 打拍）占 `24,318.3 µm²`（**38.6%**）。

---

## 3. 自动时钟门控（ICG）与 SAIF 低功耗对比

采用 `tb_des_arb_cdc_soc` 运行 **256 beats / 64 packets** 稳态双通道并发流量提取 VCD 并转换为 SAIF；在 DC 综合前启用 `saif_map -start` 跟踪名称映射，综合后执行 `reset_switching_activity` + `read_saif` 消除重复反标冲突并归档 `dc_saif_status.rpt`（顶层 `360/360` 端口 **100.00%** 反标，RTL 映射节点 `4,107` 条网络 / `18,828` 个引脚直标后经高努力度零延迟传播覆盖全网表）。对比无门控基线与 `compile_ultra -gate_clock`（插入 **144 个 `CLKGATETST_X1`** 门控单元）：

| 指标 | 多时钟基线（无 ICG） | 多时钟门控（144 ICG） | 变化幅度 |
|---|---|---|---|
| 总单元数 / 时序单元数 | 35,350 / 6,977 | 24,347 / 7,121 | −31.1% / +2.1% |
| **总单元面积 (µm²)** | **63,042.80** | **52,456.26** | **−16.79%**（消除写使能反馈 MUX） |
| 寄存器组总功耗 (mW) | 9.3533 (动态 8.7887) | 2.1723 (动态 1.6067) | 寄存器动态 **−81.72%** |
| 时钟网络动态功耗 (mW) | 0.0000 (理想时钟未建模缓冲) | 0.5008 (含 ICG 门控单元功耗) | +0.50 mW |
| **总动态功耗 (mW)** | **12.4458** | **4.8673** | **−60.89%** |
| 单元静态漏电功耗 (mW) | 1.2615 | 1.0289 | −18.44% |
| **芯片总功耗 (mW)** | **13.7073** | **5.8961** | **−56.99%** |
| PT 时序 (三域 + 门控组) | Setup/Hold 0 违例 | Setup/Hold **0 违例** (`clk +0.44ns, ICG +0.72ns`) | 全部收敛 |
| Formality 形式等价性 | 7,093 / 7,093 PASS | **7,093 / 7,093 PASS** | 100% 等价 |

> **工程边界说明**：以上面积、时序与功耗数据均基于 Nangate45 `typical` 单角、理想时钟树与线负载模型（Pre-CTS）得出，旨在验证前端 RTL 微架构、约束完整性与时钟门控相对收益，不等同于多工艺角（MMMC）物理布局布线后的最终流片签核数据。
