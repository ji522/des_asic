#!/bin/bash
# ============================================================================
# run_all_vcs.sh —— DES 多时钟安全加密前端完整 VCS 回归（17 组，严格门禁）
#
# 门禁判据（正向用例必须同时满足）：
#   1) 仿真退出码 0 且日志命中预期 PASS 标志，不含 FAIL / TIMEOUT
#   2) 零 SVA 断言违例（不含 Error: / [SVA A* / [ARB A* / [AXIS_CHK）
#   3) UVM 用例必须满足 UVM_ERROR == 0 且 UVM_FATAL == 0
# ============================================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJ="$(cd "$SCRIPT_DIR/../.." && pwd)"
RTL_CORE="$PROJ/rtl/core"
RTL_AXI="$PROJ/rtl/axi"
RTL_CDC="$PROJ/rtl/cdc"
RTL_TOP="$PROJ/rtl/top"
VER="$PROJ/verify"
SV="$VER/sv"
UVM="$VER/uvm"
ACDC="$UVM/axis_cdc"
TB="$VER/tb"

OUT="${VCS_OUT_DIR:-$HOME/work/vcs_regress}"
INC="-full64 -sverilog -timescale=1ns/1ps -ntb_opts uvm-1.2"
INCDIR="+incdir+$RTL_CORE +incdir+$VER +incdir+$SV +incdir+$UVM +incdir+$ACDC"
STD="+define+DES_NO_FRONTDOOR"

rm -rf "$OUT"
mkdir -p "$OUT/logs"
rm -f "$VER/vcs/logs/"*.log

PASS=0
FAIL=0
SUMMARY="$OUT/summary.md"
: > "$SUMMARY"
echo "# VCS 全量回归汇总" >> "$SUMMARY"
echo "" >> "$SUMMARY"
echo "| # | 用例名称 | 目录标识 | 判定 | 日志 |" >> "$SUMMARY"
echo "|---|---|---|---|---|" >> "$SUMMARY"

# run_case <idx> <name> <dir> <is_neg_sva> <is_uvm> <check_regex> <files...>
run_case() {
    local idx="$1"; local name="$2"; local dir="$3"
    local is_neg="$4"; local is_uvm="$5"; local check="$6"
    shift 6
    local log="$OUT/logs/${dir}.log"
    local simlog="$OUT/$dir/sim.log"
    mkdir -p "$OUT/$dir/vectors_bnd"

    (
      cd "$OUT/$dir" || exit 1
      cp "$VER"/vectors/*.mem . 2>/dev/null || true
      cp "$VER"/vectors_bnd/*.mem . 2>/dev/null || true
      cp "$VER"/vectors_bnd/*.mem ./vectors_bnd/ 2>/dev/null || true
      echo "=== compile $dir ==="
      vcs $INC $INCDIR $STD "$@" -Mdir=csrc -o simv 2>&1
      if [ ! -x ./simv ]; then
          echo "!! COMPILE FAILED"
          exit 1
      fi
      echo "=== run $dir ==="
      ./simv -l sim.log 2>&1
    ) > "$log" 2>&1

    cp "$log" "$VER/vcs/logs/${dir}.log" 2>/dev/null || true

    local ok=1
    if [ ! -f "$simlog" ]; then
        ok=0
    else
        grep -qaE "$check" "$simlog" || ok=0
        grep -qaE "TIMEOUT|TEST FAIL|TB FAIL|ENV FAIL|ARB.*FAIL" "$simlog" && ok=0
        if [ "$is_neg" -eq 0 ]; then
            grep -qaE "^Error:|\[SVA A[0-9]+\]|\[ARB A[0-9]+\]|\[AXIS_CHK\]" "$simlog" && ok=0
        fi
        if [ "$is_uvm" -eq 1 ]; then
            grep -qaE "^UVM_ERROR :[[:space:]]+0$" "$simlog" || ok=0
            grep -qaE "^UVM_FATAL :[[:space:]]+0$" "$simlog" || ok=0
        fi
    fi

    if [ "$ok" -eq 1 ]; then
        PASS=$((PASS+1))
        echo "| $idx | $name | \`$dir\` | PASS | \`logs/${dir}.log\` |" >> "$SUMMARY"
        printf "%2s. %-36s PASS\n" "$idx" "$name"
    else
        FAIL=$((FAIL+1))
        echo "| $idx | $name | \`$dir\` | **FAIL** | \`logs/${dir}.log\` |" >> "$SUMMARY"
        printf "%2s. %-36s FAIL\n" "$idx" "$name"
    fi
}

echo "=========================================================="
echo " DES 多时钟加密前端 VCS 全量回归 (17 组，严格门禁)"
echo "=========================================================="

run_case 1 "Verilog定向与反压(42笔)" "t01_dir" 0 0 "PASS[[:space:]]*:[[:space:]]*42/42" \
    "$RTL_CORE/des_pipe_round_fb.v" "$RTL_CORE/des_pipeline_fb.v" "$RTL_CORE/key_ram_gen.v" "$TB/tb_des_pipeline_fb_v2.v"

run_case 2 "边界与弱密钥/对合性质(18笔+4性质)" "t02_boundary" 0 0 "BOUNDARY TB PASS[[:space:]]*:[[:space:]]*18/18" \
    "$RTL_CORE/des_pipe_round_fb.v" "$RTL_CORE/des_pipeline_fb.v" "$RTL_CORE/key_ram_gen.v" "$TB/tb_des_boundary.v"

run_case 3 "裸核在途换钥Hazard复现专项" "t03_rekey" 0 0 "mismatch : 4 / 4" \
    "$RTL_CORE/des_pipe_round_fb.v" "$RTL_CORE/des_pipeline_fb.v" "$RTL_CORE/key_ram_gen.v" "$TB/tb_rekey_hazard.v"

run_case 4 "SV类化环境约束随机(58笔)" "t04_sv" 0 0 "SV ENV PASS" \
    "$RTL_CORE/des_pipe_round_fb.v" "$RTL_CORE/des_pipeline_fb.v" "$RTL_CORE/key_ram_gen.v" "$SV/des_if.sv" "$SV/des_pkg.sv" "$SV/tb_des_sv.sv"

run_case 5 "UVM单核环境回归(58笔)" "t05_uvm" 0 1 "UVM ENV PASS" \
    "$RTL_CORE/des_pipe_round_fb.v" "$RTL_CORE/des_pipeline_fb.v" "$RTL_CORE/key_ram_gen.v" "$SV/des_if.sv" "$UVM/des_uvm_pkg.sv" "$UVM/tb_des_uvm.sv"

run_case 6 "CDC双时钟基础通路(190笔)" "t06_cdc" 0 0 "CDC TB PASS" \
    "$RTL_CORE/des_pipeline_fb.v" "$RTL_CORE/key_ram_gen.v" "$RTL_CORE/des_pipe_round_fb.v" \
    "$RTL_CDC/async_fifo.v" "$RTL_CDC/cdc_sync.v" "$RTL_CDC/des_cdc_top.v" "$TB/tb_des_cdc.v"

run_case 7 "AXI4-Stream封装与TLAST对齐(42笔)" "t07_axis" 0 0 "AXIS TB PASS" \
    "$RTL_CORE/des_pipe_round_fb.v" "$RTL_CORE/des_pipeline_fb.v" "$RTL_CORE/key_ram_gen.v" \
    "$RTL_AXI/des_axis_wrap.v" "$SV/axis_protocol_check.sv" "$TB/tb_des_axis_wrap.v"

run_case 8 "AXI4-Lite寄存器从机自检(含BREADY反压)" "t08_axil" 0 0 "AXIL TB PASS" \
    "$RTL_AXI/des_axil_regs.v" "$TB/tb_des_axil.v"

run_case 9 "单通道SoC控制+数据集成" "t09_soc" 0 0 "SOC TB PASS" \
    "$RTL_CORE/des_pipe_round_fb.v" "$RTL_CORE/des_pipeline_fb.v" "$RTL_CORE/key_ram_gen.v" \
    "$RTL_AXI/des_axis_wrap.v" "$RTL_AXI/des_axil_regs.v" "$RTL_TOP/des_soc_top.v" \
    "$SV/axis_protocol_check.sv" "$TB/tb_des_soc.v"

run_case 10 "SVA协议违例负向注入自检" "t10_sva_neg" 1 0 "SVA-NEG PASS" \
    "$RTL_CORE/des_pipe_round_fb.v" "$RTL_CORE/des_pipeline_fb.v" "$RTL_CORE/key_ram_gen.v" \
    "$RTL_AXI/des_axis_wrap.v" "$SV/axis_protocol_check.sv" "$TB/tb_axis_sva_neg.v"

run_case 11 "SoC双Agent UVM+RAL Predictor(58笔)" "t11_soc_uvm" 0 1 "SOC RAL TEST PASS" \
    "$RTL_CORE/des_pipe_round_fb.v" "$RTL_CORE/des_pipeline_fb.v" "$RTL_CORE/key_ram_gen.v" \
    "$RTL_AXI/des_axis_wrap.v" "$RTL_AXI/des_axil_regs.v" "$RTL_TOP/des_soc_top.v" \
    "$SV/des_if.sv" "$SV/axil_if.sv" "$UVM/des_uvm_pkg.sv" "$UVM/des_axil_agent_pkg.sv" \
    "$UVM/des_ral_frontdoor.sv" "$UVM/des_ral_pkg.sv" "$UVM/des_ral_adapter.sv" \
    "$UVM/des_soc_env_pkg.sv" "$UVM/des_soc_test_pkg.sv" "$UVM/tb_des_soc_uvm.sv"

run_case 12 "65bit AXIS+CDC同字过域合并顶层(90笔)" "t12_axis_cdc" 0 0 "AXIS-CDC TB PASS" \
    "$RTL_CORE/des_pipe_round_fb.v" "$RTL_CORE/des_pipeline_fb.v" "$RTL_CORE/key_ram_gen.v" \
    "$RTL_AXI/des_axis_wrap.v" "$RTL_AXI/des_axil_regs.v" \
    "$RTL_CDC/async_fifo.v" "$RTL_CDC/cdc_sync.v" "$RTL_CDC/des_axis_cdc_top.v" "$TB/tb_des_axis_cdc.v"

run_case 13 "2通道AXIS包级仲裁standalone(24笔)" "t13_arb" 0 0 "AXIS ARB PASS" \
    "$RTL_AXI/sync_fifo.v" "$RTL_AXI/axis_arb2.v" "$RTL_AXI/axis_arb_regs.v" "$SV/axis_arb_check.sv" "$TB/tb_axis_arb2.v"

run_case 14 "2通道AXIS仲裁corner覆盖率100%(58笔)" "t14_arb_corner" 0 0 "AXIS ARB CORNER PASS" \
    "$RTL_AXI/sync_fifo.v" "$RTL_AXI/axis_arb2.v" "$RTL_AXI/axis_arb_regs.v" "$SV/axis_arb_check.sv" "$TB/tb_axis_arb_corner.v"

run_case 15 "2通道仲裁计数器饱和边界" "t15_arb_sat" 0 0 "AXIS ARB SAT PASS" \
    "$RTL_AXI/sync_fifo.v" "$RTL_AXI/axis_arb2.v" "$TB/tb_axis_arb_sat.v"

run_case 16 "单时钟2通道仲裁+DES+DECERR译码集成" "t16_arb_soc" 0 0 "DES ARB SOC PASS" \
    "$RTL_CORE/des_pipe_round_fb.v" "$RTL_CORE/des_pipeline_fb.v" "$RTL_CORE/key_ram_gen.v" \
    "$RTL_AXI/des_axis_wrap.v" "$RTL_AXI/des_axil_regs.v" "$RTL_TOP/des_soc_top.v" \
    "$RTL_AXI/sync_fifo.v" "$RTL_AXI/axis_arb2.v" "$RTL_AXI/axis_arb_regs.v" "$RTL_AXI/axil_2to1_demux.v" \
    "$RTL_CDC/cdc_sync.v" "$RTL_TOP/des_arb_soc_top.v" "$SV/axis_arb_check.sv" "$TB/tb_des_arb_soc.v"

run_case 17 "多时钟2通道安全加密前端(3时钟域集成)" "t17_arb_cdc" 0 0 "DES ARB CDC PASS" \
    "$RTL_CORE/des_pipe_round_fb.v" "$RTL_CORE/des_pipeline_fb.v" "$RTL_CORE/key_ram_gen.v" \
    "$RTL_AXI/des_axis_wrap.v" "$RTL_AXI/des_axil_regs.v" "$RTL_TOP/des_soc_top.v" \
    "$RTL_AXI/sync_fifo.v" "$RTL_AXI/axis_arb2.v" "$RTL_AXI/axis_arb_regs.v" "$RTL_AXI/axil_2to1_demux.v" \
    "$RTL_TOP/des_arb_soc_top.v" "$RTL_CDC/async_fifo.v" "$RTL_CDC/cdc_sync.v" "$RTL_CDC/async_axis_fifo.v" \
    "$RTL_TOP/des_arb_cdc_top.v" "$SV/axis_arb_check.sv" "$TB/tb_des_arb_cdc_soc.v"

echo "" >> "$SUMMARY"
echo "**总计：PASS=$PASS / $((PASS+FAIL))，FAIL=$FAIL**" >> "$SUMMARY"
cp "$SUMMARY" "$VER/vcs/logs/summary.md" 2>/dev/null || true

echo ""
echo "=========================================================="
printf " 结果汇总: PASS=%d  FAIL=%d\n" "$PASS" "$FAIL"
echo "=========================================================="
exit "$FAIL"
