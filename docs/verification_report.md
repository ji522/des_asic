# 验证计划与回归总结报告

## 1. 验证架构与分层策略

本项目采用 **模块级定向 + 等价类边界性质 + SVA 协议断言 + UVM 1.2 双 Agent / RAL 闭环 + 多时钟系统集成 + SpyGlass CDC 静态验证** 的分层策略，基于 Synopsys VCS `O-2018.09-SP2` 与 SpyGlass `L-2016.06` 执行。

- **UVM 双 Agent + RAL 闭环环境（`verify/uvm/`）**：
  - `data_agent`（AXI4-Stream 激励驱动、随机反压 responder 与输出监测）与 `axil_agent`（AXI4-Lite 读写驱动与总线监测）并行工作；
  - 关闭 `auto_predict`，例化独立 `uvm_reg_predictor#(axil_seq_item)` 订阅 `axil_monitor` 分析端口更新寄存器镜像，完整覆盖 `write/read`、`set/update/mirror(UVM_CHECK)`、RO 只读硬件保护及 `uvm_factory` 类型重载；
  - `des_virtual_sequencer` 与 `des_cfg_then_data_vseq` 统一编排控制面换钥/模式切换、58 笔数据面四阶段随机反压激励及在途换钥硬件拦截负向检查。
- **SVA 在线协议检查（`verify/sv/`）**：
  - 流水线与 AXIS 接口断言（反压期间 `valid/data/tlast` 稳定性、无 `X/Z` 传播）；
  - 2 通道仲裁器绑定断言 `A1–A11`（满不给 `tready`、空不读、零溢出/下溢、反压输出保持、`enable=0` 禁止接收新包且排空后静默、包内严禁切通道、FIFO 计数边界）；
  - 专门配置 `t10_sva_neg` 负向注入测试，确保断言具备真实的错误捕获能力。
- **SpyGlass CDC 静态检查（`verify/spyglass/`）**：
  - 针对三时钟域顶层 `des_arb_cdc_top`（`wclk0 100MHz / wclk1 142.8MHz / clk 250MHz`）运行 `cdc_setup_check`、`cdc_verify_struct`、`cdc_verify`：识别全部 4 组格雷码 2FF 同步器、2 组使能门控数据跨域及 3 组 `reset_sync` 同步释放树，**0 未同步跨域路径（0 Unsynchronized Crossings）**，快到慢格雷码数据保持与 8 项隐式 CDC 属性 **0 失败**。

---

## 2. 17 组全量门禁回归矩阵

运行脚本：`verify/vcs/run_all_vcs.sh`（严格门禁：退出码为 0、命中测试通过判据、正向用例 SVA 失败数为 0、`UVM_ERROR == 0` 且 `UVM_FATAL == 0`）。

| # | 用例标识 | 验证目标 | 关键规模与检查项 | 结果 |
|---|---|---|---|---|
| 1 | `t01_dir` | 16 级反压流水线基础定向 | 42 笔加解密 + 三类反压场景对拍 | PASS |
| 2 | `t02_boundary` | 算法边界与代数性质 | 18 组弱/半弱/全0全1向量 + 4 项对合/互补性质 | PASS |
| 3 | `t03_rekey` | 裸核在途换钥风险复现 | 复现无硬件保护时在途换钥导致 4/4 数据污染 | PASS |
| 4 | `t04_sv` | SV 类化约束随机环境 | 58 笔激励 + 随机间隔/反压 + 100% 功能覆盖 | PASS |
| 5 | `t05_uvm` | 单核 UVM 1.2 环境 | 58 笔四阶段激励、gap 三档全命中、100% 覆盖 | PASS |
| 6 | `t06_cdc` | 双时钟异步 FIFO 基础通路 | 100MHz→250MHz 跨域 190 笔满节流对拍 | PASS |
| 7 | `t07_axis` | AXI4-Stream 封装与边带对齐 | 42 笔随机反压下 `TLAST` 零错位 | PASS |
| 8 | `t08_axil` | AXI4-Lite 从机完备性 | `AW/W` 乱序、`WSTRB`、`BREADY=0` 反压不丢响应、忙态护钥 | PASS |
| 9 | `t09_soc` | 单通道 SoC 控制+数据集成 | 算钥窗 `ready_key=0` 反压零丢数、在途换钥拒绝、`REKEY_GUARD=1` 在途逐拍切加解密 | PASS |
| 10 | `t10_sva_neg` | SVA 协议违例负向自检 | 主动注入违例波形，确认断言准确触发报警 | PASS |
| 11 | `t11_soc_uvm` | SoC 双 Agent + RAL Predictor | 显式镜像闭环、Factory 重载、58/58 对拍、100% 覆盖 | PASS |
| 12 | `t12_axis_cdc` | 65-bit 同字过域合并顶层 | 90 笔跨域数据包传输，`TLAST` 零错位 | PASS |
| 13 | `t13_arb` | 2 通道包级仲裁 standalone | 24 beats / 6 packets 轮询、阈值中断与 W1C 清零 | PASS |
| 14 | `t14_arb_corner` | 2 通道仲裁边界与优雅停机 | 67 beats / 13 packets（固定优先/压满/单拍包/多包排队+包中途关使能排空），覆盖率 100% | PASS |
| 15 | `t15_arb_sat` | 性能计数器饱和保护 | 参数化小位宽压测至满量程保持不回绕 | PASS |
| 16 | `t16_arb_soc` | 单时钟仲裁 + DES + 译码集成 | 双流加密对拍 + `>=0x200` 越界读写返回 `DECERR` | PASS |
| 17 | `t17_arb_cdc` | 三时钟域安全加密前端系统 | 100/142.8/250MHz 三域并发输入、反压与计数器核对 | PASS |

---

## 3. 代码覆盖率摘要（URG 14 组正向用例跨模块合并）

运行脚本：`verify/vcs/run_cov_vcs.sh`（从 17 组中剔除 `t03_rekey` 裸核污染对照、`t04_sv` 早期重叠用例及 `t10_sva_neg` 负向违例注入共 3 组，将其余全部 **14 组正向用例**——含 `t15_arb_sat`、`t16_arb_soc`、`t17_arb_cdc`——执行 `urg -flex_merge modules` 合并，详见 `verify/vcs/logs/vcs_cov_summary.md`）。

- **RTL 模块定义总体覆盖率**：**`LINE 87.51%`** / **`COND 79.02%`** / **`TOGGLE 65.66%`**
- **关键 RTL 模块明细**：
  - `des_pipe_round_fb`：LINE `100.00%`，TOGGLE `99.87%`
  - `des_pipeline_fb`：COND `100.00%`，TOGGLE `99.18%`
  - `async_fifo`：LINE `100.00%`，TOGGLE `99.62%`
  - `key_ram_gen`：LINE `96.30%`，COND `100.00%`，TOGGLE `99.96%`（未覆盖行系三态编码 `default` 防御分支）
  - `des_axis_wrap`：LINE `100.00%`，COND `85.71%`，TOGGLE `95.76%`
  - `sync_fifo`：LINE `100.00%`，COND `83.33%`，TOGGLE `88.82%`
  - `async_axis_fifo`：LINE `100.00%`，TOGGLE `89.00%`
  - `des_soc_top`：LINE `100.00%`，COND `88.89%`
  - `axil_2to1_demux`：LINE `100.00%`，COND `87.72%`
  - `des_axil_regs`：LINE `98.59%`，COND `97.14%`
  - `axis_arb_regs` / `axis_arb2`：LINE `88.10%` / `85.54%`，COND `80.77%` / `91.09%`（32 位性能计数器高位比特在常规仿真长度内未翻转拉低了整体 TOGGLE，饱和边界已由 `t15_arb_sat` 缩位专项验证）。
