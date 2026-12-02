# 多时钟 2 通道安全加密前端（DES SoC IP）

本项目实现了一个面向 SoC 子系统集成的**多时钟 2 通道安全加密前端 IP**，涵盖从微架构 RTL 设计、跨时钟域（CDC）同步与 SpyGlass 结构检查、AXI4-Stream / AXI4-Lite 总线封装、UVM 双 Agent 验证闭环到 Nangate 45nm 数字前端实现（DC 综合、PrimeTime 静态时序分析、Formality 等价性验证与 SAIF/ICG 低功耗优化）的完整链路。

## 1. 系统架构

```text
s0_axis (wclk0 100MHz) ──► async_axis_fifo (16×65b) ──┐
                                                      ├──► axis_arb2 (250MHz, 包级RR + 双16×65b同步FIFO)
s1_axis (wclk1 142.8MHz) ─► async_axis_fifo (16×65b) ─┘              │
                                                                     ▼
s_axil  (clk 250MHz) ────► axil_2to1_demux ───────────┬──► des_soc_top (16级反压全流水DES + TLAST对齐)
                           ├─ 0x000-0x0FF: DES Regs   │              │
                           ├─ 0x100-0x1FF: Arb Regs   └──────────────┴──► m_axis (clk 250MHz, 峰值16Gbps)
                           └─ >=0x200    : DECERR
```

### 核心设计特性
- **16 级全流水反压加密核与随路模式打拍**：将迭代式 DES 展开为 16 级全流水结构，每级采用 `valid/ready` 握手支持零气泡背靠背传输与逐级反压保持；FSM 预计算 `16×48-bit` 子密钥存入寄存器阵列，移除关键路径上的密钥生成延迟；`encrypt_i` 加解密方向控制随 16 级流水握手逐级打拍传递，硬件原生支持在途逐拍无损切换加/解密。
- **多时钟同字过域与预取适配**：两路输入各自工作在独立写时钟域（`100MHz` / `142.8MHz`），将 `{tlast, tdata}` 拼接为 `65-bit` 同字写入格雷码异步 FIFO，防止帧边界错位；核心读域采用 `show-ahead` 同拍预取逻辑，实现下游就绪时每周期无气泡吞吐。
- **单源 CRG 复位树**：顶层为三个时钟域各配置唯一一个异步置位、同步释放模块（`reset_sync`）；核心域内异步 FIFO 读端、仲裁器、总线译码与加密核通过参数化开关共享同一同步复位源，消除多同步器并联引起的复位释放偏斜风险。
- **2 通道包级仲裁与无死锁帧边界优雅停机**：每通道配备 `16×65-bit` 同步弹性 FIFO；采用包级轮询（Packet-level Round-Robin）与固定优先级可配机制，包内锁存通道直至 `TLAST`；动态拉低 `enable` 时，入口通过 `in_pkt` 帧内状态允许已接收包头的当前包补齐至 `TLAST` 后立即关闭新包接收，出口将双 FIFO 内所有已完整接纳的数据包全部排空至静默，杜绝半包截断与等待 `TLAST` 死锁；内置 12 路 32 位饱和性能计数器与 `W1C` 中断。
- **单端口 AXI4-Lite 控制面与硬件安全互锁**：内部 `axil_2to1_demux` 完成完整高位地址校验（`>=0x200` 越界访问自动返回 `DECERR`），从机支持 `AW/W` 独立到达、`WSTRB` 字节掩码与 `BREADY` 反压安全；内置数据在途与子密钥计算期双重换钥拦截保护（`REKEY_ERR`），子密钥未就绪期间硬件自动拉低 `s_axis_tready` 反压数据流。

---

## 2. 目录结构

```text
├── rtl/
│   ├── core/               # 16级反压全流水DES核心（含随路enc打拍）、轮函数、S盒与子密钥FSM
│   ├── axi/                # AXI4-Stream封装、AXI4-Lite寄存器、地址译码与2通道包级仲裁器
│   ├── cdc/                # 2FF/脉冲/复位同步原语与65-bit show-ahead异步FIFO
│   └── top/                # 单通道SoC顶层、单时钟2通道顶层、多时钟2通道顶层
├── verify/
│   ├── sv/                 # SystemVerilog接口与协议断言（SVA）及覆盖率绑定模块
│   ├── uvm/                # UVM 1.2验证组件（双Agent、RAL模型/Adapter/Predictor、Virtual Sequence）
│   ├── tb/                 # 模块级、边界性质、跨时钟域与系统集成Testbench
│   ├── vectors/            # 标准加解密测试向量与弱密钥/对合性质边界向量
│   ├── spyglass/           # 多时钟顶层 des_arb_cdc_top 的 SpyGlass CDC 工程、SGDC 约束与检查报告
│   └── vcs/                # VCS 17组全量门禁回归脚本、URG覆盖率脚本及归档日志
├── asic/
│   ├── single_clock/       # Nangate45 单时钟 100MHz / 250MHz DC + PT + Formality 脚本与报告
│   ├── multi_clock_cdc/    # Nangate45 多时钟 100/142.8/250MHz DC + PT + Formality 脚本与报告
│   └── low_power/          # DC 自动时钟门控（ICG）+ saif_map 反标功耗对比流程与 SAIF 状态报告
└── docs/                   # 架构与寄存器规范、验证报告、数字前端实现报告
```

---

## 3. 验证与前端实现指标汇总

### 功能验证与 SpyGlass CDC（VCS O-2018.09-SP2 / SpyGlass L-2016.06）
- **全量回归**：`verify/vcs/run_all_vcs.sh` 共 **17/17 PASS**（强制门禁：`0` SVA 断言违例、`0` `UVM_ERROR`、`0` `UVM_FATAL`）。
- **UVM 双 Agent + RAL 闭环**：通过 `uvm_reg_predictor` 订阅 `axil_monitor` 显式维护寄存器镜像（`auto_predict=0`），由 Virtual Sequence 协调控制面配置、58 笔加解密随机反压传输与在途换钥拦截测试，功能覆盖率 **100.00%**。
- **代码覆盖率（14 组正向用例 URG 合并）**：模块定义维度行覆盖率 **87.51%**、条件覆盖率 **79.02%**（核心数据通路与 FIFO/封装/译码模块行覆盖率 **96.3%–100%**）。
- **SpyGlass CDC 检查（顶层 `des_arb_cdc_top`）**：三时钟域与三路复位树完整传播识别，**0 未同步跨时钟域路径（0 Unsynchronized Crossings）**，快到慢格雷码数据保持与复位同步释放检查通过，8 项隐式 CDC 属性检查 **0 失败**。

### 数字前端实现（Nangate 45nm Open Cell Library, Typical, Pre-CTS）

| 实现配置 | 顶层模块 | 单元数 / 时序单元 | 总面积 (µm²) | PT 时钟域 Setup / reg2reg Hold | 核心域 WNS | Formality 等价性 |
|---|---|---|---|---|---|---|
| 单时钟 100MHz | `des_arb_soc_top` | 26,969 / 4,681 | 46,341.46 | 0 / 0 | +6.33 ns | 4,793 / 4,793 PASS |
| 单时钟 250MHz | `des_arb_soc_top` | 26,867 / 4,681 | 46,297.83 | 0 / 0 | +0.32 ns (IO) / +1.64 ns (reg2reg) | 4,793 / 4,793 PASS |
| 多时钟 100/142.8/250MHz | `des_arb_cdc_top` | 35,350 / 6,977 | 63,042.80 | 三域均 0 / 0 | +0.29 ns (IO) / +1.66 ns (reg2reg) | 7,093 / 7,093 PASS |
| 多时钟 + 时钟门控 (144 ICG) | `des_arb_cdc_top` | 24,347 / 7,121 | 52,456.26 (−16.8%) | 三域+门控组均 0 / 0 | +0.44 ns (clk) / +0.72 ns (ICG) | 7,093 / 7,093 PASS |

- **SAIF 低功耗对比（256-beat 稳态流量 + `saif_map` 名称映射，端口翻转率 100% 反标）**：插入 **144 个 ICG**（`CLKGATETST_X1`）后，稳态总动态功耗由 **12.45 mW 降至 4.87 mW（−60.9%）**，寄存器动态功耗降低 **81.7%**，总功耗由 **13.71 mW 降至 5.90 mW（−57.0%）**，总面积同步缩减 **16.8%**。
- **早期 FPGA 原型基线（Xilinx Artix-7 XC7A35T，独立于上述 ASIC 综合流程）**：单通道反压流水核 `250MHz` 时序收敛（`WNS > 0, TNS = 0`），资源占用 `1580 LUT / 1872 FF / 0 BRAM / 0 DSP`。

> 注：仓库内 `verify/` 与 `asic/` 下的 `.rpt` / `.log` 为实跑归档证据（已去除大体积门级网表、`.svf` 与 `.vdb` 数据库）；完整重新生成网表与等价性检查需在配备 Synopsys 工具链与 Nangate45 `.db` 库的环境中运行下方脚本。

---

## 4. 快速复现

```bash
# 1. 运行多时钟顶层 SpyGlass CDC 检查
bash verify/spyglass/run_spyglass.sh

# 2. 运行 17 组 VCS 全量严格门禁回归
bash verify/vcs/run_all_vcs.sh

# 3. 运行 14 组正向用例代码覆盖率回归与 URG 合并
bash verify/vcs/run_cov_vcs.sh

# 4. 运行单时钟 / 多时钟 / 低功耗前端综合、STA 与等价性验证
bash asic/single_clock/run_flow.sh
bash asic/multi_clock_cdc/run_flow.sh
bash asic/low_power/run_lp.sh
```

详细技术细节请参阅 [架构与寄存器规范](docs/architecture_and_spec.md)、[验证总结报告](docs/verification_report.md) 与 [ASIC 前端实现报告](docs/asic_frontend_report.md)。
