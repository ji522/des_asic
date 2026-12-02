# 微架构与控制面寄存器规范

## 1. 模块层次与职责

| 层级 | 模块文件 | 核心功能 |
|---|---|---|
| 多时钟系统顶层 | `rtl/top/des_arb_cdc_top.v` | 三时钟域单源 `reset_sync`、双路 `async_axis_fifo` 与核心子系统集成 |
| 单时钟子系统顶层 | `rtl/top/des_arb_soc_top.v` | 单端口 AXI4-Lite 译码、2 通道包级仲裁器与 DES SoC 集成 |
| 单通道加密顶层 | `rtl/top/des_soc_top.v` | AXI4-Lite 控制面、`enable && ready_key` 对称数据流反压门控与加密核封装 |
| 数据面仲裁与缓冲 | `rtl/axi/axis_arb2.v`, `sync_fifo.v` | 双通道 `16×65b` 弹性缓冲、包级轮询/固定优先级仲裁、无死锁帧边界优雅停机、12 路饱和计数 |
| 控制面互连与寄存器 | `rtl/axi/axil_2to1_demux.v`, `des_axil_regs.v`, `axis_arb_regs.v` | 高位地址完整校验（越界回 `DECERR`）、`AW/W` 独立握手、`BREADY` 反压安全、换钥保护 |
| 跨时钟域子层 | `rtl/cdc/async_axis_fifo.v`, `async_fifo.v`, `cdc_sync.v` | Cummings 格雷码指针 + 2FF 同步器、`65b` 同字过域、`show-ahead` 零气泡预取 |
| 加密核心层 | `rtl/core/des_pipeline_fb.v`, `des_pipe_round_fb.v`, `key_ram_gen.v` | 16 级 `valid/ready` 反压全流水、16 拍 FSM 子密钥预计算、`encrypt_i` 随级打拍双向复用 |

---

## 2. 关键微架构设计

### 2.1 `65-bit` 同字过域与 `show-ahead` 预取
- 写时钟域将 `{s_axis_tlast, s_axis_tdata}` 合并为 `65-bit` 数据字写入异步 FIFO，确保包尾标志与对应数据块经历完全相同的跨域同步延迟，杜绝独立边带同步带来的帧错位。
- 异步 FIFO 采用寄存读出以改善时序，外层 `async_axis_fifo` 通过 `fifo_fetch = (~rempty) & (~rdata_v | fifo_fire)` 实现同拍预取重填，在 `m_axis_tready=1` 时保持每周期 1 拍的满带宽输出。

### 2.2 包级锁定与无死锁帧边界优雅停机
- 仲裁器一旦选中某通道开始发送多拍包，即置位 `lock` 并锁定 `cur_ch` 直至 `m_axis_tlast` 握手完成，防止不同通道的数据拍在 64-bit 块边界交错。
- **入口帧尾补齐 + 出口全队列排空**：两路入口维护帧内状态 `in_pkt0 / in_pkt1`（`s_axis_tready = (enable || in_pkt) && !full`）。若软件在多拍包传输中途拉低 `CTRL.ENABLE`，未处于包内的通道立即关闭 `tready`，已接纳包头的通道允许补齐当前包尾至 `TLAST` 后立即关闭新包入口，从而保证 FIFO 内绝不滞留无 `TLAST` 的半截包；出口 `m_axis_tvalid = sel_avail` 将双 FIFO 内已完整接纳的所有队列包按包级锁定规则排空至静默（`busy_o=0`）。
- `sync_fifo` 采用 `do_write = wr_en && !full` 非直通满态语义，切断下游 `rd_en` 向写端 `full` 的组合回环。

### 2.3 单源复位树、随路模式打拍与硬件换钥互锁
- **单源复位树**：顶层每个时钟域仅例化唯一一个 `reset_sync`，下层子模块通过 `SYNC_RESET=0` 共享同一同步释放复位信号，消除并联同步器在亚稳态窗口下的退出偏斜。
- **随路加解密方向打拍**：`des_pipeline_fb` 将 `encrypt_i` 随每级 `valid/ready` 握手同步寄存传递（`enc[0:16]`），使流水线中每个在途 beat 独立携带自身加解密方向完成 16 轮子密钥索引；即使软件置 `REKEY_GUARD=1` 在数据在途时逐拍切换 `CTRL.MODE`，在途数据亦零污染。
- **换钥与算钥窗互锁**：当流水线存在在途数据（`busy_i=1`）或子密钥正处于 16 拍计算期（`key_busy=1`）且 `REKEY_GUARD=0`（默认）时，写密钥寄存器或改写 `CTRL.MODE` 均被硬件拒绝并置粘滞位 `REKEY_ERR`；子密钥未就绪（`ready_key_w=0`）期间，`des_soc_top` 对称拉低 `s_axis_tready` 与 `axis_in_valid` 硬件反压上游，不丢失任何输入拍。

---

## 3. AXI4-Lite 寄存器地址映射

### 3.1 地址空间划分（`axil_2to1_demux`）
- `0x0000_0000 – 0x0000_00FF`：路由至 DES 控制寄存器（`des_axil_regs`）
- `0x0000_0100 – 0x0000_01FF`：路由至 2 通道仲裁器寄存器（`axis_arb_regs`）
- `>= 0x0000_0200`：内置错误从机吸收，读写响应均返回 `DECERR (2'b11)`，读数据返回 `0xDEAD_BEEF`

### 3.2 DES 控制面（基址 `0x000`）

| 偏移 | 名称 | 访问 | 字段定义 |
|---|---|---|---|
| `0x00` | `KEY_LO` | RW | `[31:0]` 64 位密钥低字（支持 `WSTRB` 逐字节写，忙态锁定） |
| `0x04` | `KEY_HI` | RW | `[31:0]` 64 位密钥高字，有效写入触发单拍 `load_key_o` 加载子密钥 |
| `0x08` | `CTRL` | RW/WO | `[0]` `MODE`（1=加密, 0=解密，核心流水线逐级打拍）；`[1]` `ENABLE`；`[2]` `CLR_ERR`（写 1 清 `REKEY_ERR`） |
| `0x0C` | `STATUS` | RO | `[0]` `KEY_READY`；`[1]` `BUSY`（在途非空）；`[2]` `KEY_BUSY`；`[3]` `REKEY_ERR` |
| `0x10` | `REKEY_GUARD` | RW | `[0]` 0=启用忙态换钥/改向 CSR 拦截（默认），1=放行（配合随路 `enc` 打拍支持在途切模式） |

### 3.3 仲裁器控制面（基址 `0x100`）

| 偏移 | 名称 | 访问 | 字段定义 |
|---|---|---|---|
| `0x00` | `CTRL` | RW/WO | `[0]` `ENABLE`（清零触发帧尾补齐与全队列排空）；`[1]` `ARB_MODE`（0=包级轮询, 1=固定 ch0 优先）；`[2]` `CLR_COUNTERS` |
| `0x04` | `IRQ_STATUS` | W1C | `[0/1]` ch0/1 almost_full；`[2/3]` ch0/1 full；`[4/5]` ch0/1 packet_done |
| `0x08` | `IRQ_MASK` | RW | `[5:0]` 中断屏蔽位（1=使能对应事件驱动 `irq_o`） |
| `0x0C` | `THRESH` | RW | `[7:0]` ch0 almost_full 阈值；`[15:8]` ch1 almost_full 阈值（内部自动钳位至深度） |
| `0x10–0x24` | `CH0_CNT` | RO | 依次为 `BEATS_IN`、`PKTS_IN`、`BEATS_OUT`、`PKTS_OUT`、`STALL`、`BLOCKED`（32 位饱和） |
| `0x28–0x3C` | `CH1_CNT` | RO | 通道 1 对应 6 组 32 位饱和性能计数器 |
| `0x40` | `STATUS` | RO | `[4:0]` fifo0_cnt；`[9:5]` fifo1_cnt；`[10]` cur_ch；`[11]` lock；`[12]` busy |
| `0x44` | `VERSION` | RO | 固定硬件版本号 `0x0001_0000` |
