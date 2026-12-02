# VCS 全量回归汇总

| # | 用例名称 | 目录标识 | 判定 | 日志 |
|---|---|---|---|---|
| 1 | Verilog定向与反压(42笔) | `t01_dir` | PASS | `logs/t01_dir.log` |
| 2 | 边界与弱密钥/对合性质(18笔+4性质) | `t02_boundary` | PASS | `logs/t02_boundary.log` |
| 3 | 裸核在途换钥Hazard复现专项 | `t03_rekey` | PASS | `logs/t03_rekey.log` |
| 4 | SV类化环境约束随机(58笔) | `t04_sv` | PASS | `logs/t04_sv.log` |
| 5 | UVM单核环境回归(58笔) | `t05_uvm` | PASS | `logs/t05_uvm.log` |
| 6 | CDC双时钟基础通路(190笔) | `t06_cdc` | PASS | `logs/t06_cdc.log` |
| 7 | AXI4-Stream封装与TLAST对齐(42笔) | `t07_axis` | PASS | `logs/t07_axis.log` |
| 8 | AXI4-Lite寄存器从机自检(含BREADY反压) | `t08_axil` | PASS | `logs/t08_axil.log` |
| 9 | 单通道SoC控制+数据集成 | `t09_soc` | PASS | `logs/t09_soc.log` |
| 10 | SVA协议违例负向注入自检 | `t10_sva_neg` | PASS | `logs/t10_sva_neg.log` |
| 11 | SoC双Agent UVM+RAL Predictor(58笔) | `t11_soc_uvm` | PASS | `logs/t11_soc_uvm.log` |
| 12 | 65bit AXIS+CDC同字过域合并顶层(90笔) | `t12_axis_cdc` | PASS | `logs/t12_axis_cdc.log` |
| 13 | 2通道AXIS包级仲裁standalone(24笔) | `t13_arb` | PASS | `logs/t13_arb.log` |
| 14 | 2通道AXIS仲裁corner覆盖率100%(58笔) | `t14_arb_corner` | PASS | `logs/t14_arb_corner.log` |
| 15 | 2通道仲裁计数器饱和边界 | `t15_arb_sat` | PASS | `logs/t15_arb_sat.log` |
| 16 | 单时钟2通道仲裁+DES+DECERR译码集成 | `t16_arb_soc` | PASS | `logs/t16_arb_soc.log` |
| 17 | 多时钟2通道安全加密前端(3时钟域集成) | `t17_arb_cdc` | PASS | `logs/t17_arb_cdc.log` |

**总计：PASS=17 / 17，FAIL=0**
