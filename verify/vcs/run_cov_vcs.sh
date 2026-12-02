#!/bin/bash
# ============================================================================
# run_cov_vcs.sh —— 全模块 VCS 五项代码覆盖率回归与 URG 合并
# 涵盖：核心流水线 + AXI-Stream/Lite + 2通道仲裁/译码 + 异步FIFO + 多时钟顶层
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

OUT="${VCS_COV_OUT:-$HOME/work/vcs_cov}"
VDBROOT="$OUT/cov_db"
REPORT="$OUT/urgReport"
STATUS="$OUT/run_status.txt"

INC="-full64 -sverilog -timescale=1ns/1ps -ntb_opts uvm-1.2"
INCDIR="+incdir+$RTL_CORE +incdir+$VER +incdir+$SV +incdir+$UVM +incdir+$ACDC"
STD="+define+DES_NO_FRONTDOOR"
METRICS="line+cond+fsm+tgl+branch"

rm -rf "$OUT"
mkdir -p "$OUT/logs" "$VDBROOT"
: > "$STATUS"

PASS=0
FAIL=0
MERGE_LIST=""

run_case() {
    local dir="$1"; local check="$2"; shift 2
    local work="$OUT/$dir"
    local log="$OUT/logs/${dir}.log"
    local cmdir="$VDBROOT/$dir"

    mkdir -p "$work/vectors_bnd"
    cp "$VER"/vectors/*.mem "$work"/ 2>/dev/null || true
    cp "$VER"/vectors_bnd/*.mem "$work"/ 2>/dev/null || true
    cp "$VER"/vectors_bnd/*.mem "$work"/vectors_bnd/ 2>/dev/null || true

    (
        cd "$work" || exit 1
        vcs $INC $INCDIR $STD -cm $METRICS -cm_dir "$cmdir" -cm_name "$dir" "$@" -Mdir=csrc -o simv 2>&1
        [ -x ./simv ] || exit 1
        ./simv -cm $METRICS -cm_dir "$cmdir" -cm_name "$dir" -l sim.log 2>&1
    ) > "$log" 2>&1

    if [ -f "$work/sim.log" ] && grep -qaE "$check" "$work/sim.log"; then
        PASS=$((PASS+1))
        printf "%-20s PASS\n" "$dir"
    else
        FAIL=$((FAIL+1))
        printf "%-20s FAIL\n" "$dir"
    fi

    for cand in "$cmdir.vdb" "$cmdir"; do
        if [ -d "$cand/snps/coverage/db/testdata" ]; then
            MERGE_LIST="$MERGE_LIST $cand"
            break
        fi
    done
}

run_case t01_dir        "PASS[[:space:]]*:[[:space:]]*42/42" \
    "$RTL_CORE/des_pipe_round_fb.v" "$RTL_CORE/des_pipeline_fb.v" "$RTL_CORE/key_ram_gen.v" "$TB/tb_des_pipeline_fb_v2.v"

run_case t02_boundary   "BOUNDARY TB PASS[[:space:]]*:[[:space:]]*18/18" \
    "$RTL_CORE/des_pipe_round_fb.v" "$RTL_CORE/des_pipeline_fb.v" "$RTL_CORE/key_ram_gen.v" "$TB/tb_des_boundary.v"

run_case t05_uvm        "UVM ENV PASS" \
    "$RTL_CORE/des_pipe_round_fb.v" "$RTL_CORE/des_pipeline_fb.v" "$RTL_CORE/key_ram_gen.v" "$SV/des_if.sv" "$UVM/des_uvm_pkg.sv" "$UVM/tb_des_uvm.sv"

run_case t06_cdc        "CDC TB PASS" \
    "$RTL_CORE/des_pipeline_fb.v" "$RTL_CORE/key_ram_gen.v" "$RTL_CORE/des_pipe_round_fb.v" \
    "$RTL_CDC/async_fifo.v" "$RTL_CDC/cdc_sync.v" "$RTL_CDC/des_cdc_top.v" "$TB/tb_des_cdc.v"

run_case t07_axis       "AXIS TB PASS" \
    "$RTL_CORE/des_pipe_round_fb.v" "$RTL_CORE/des_pipeline_fb.v" "$RTL_CORE/key_ram_gen.v" \
    "$RTL_AXI/des_axis_wrap.v" "$SV/axis_protocol_check.sv" "$TB/tb_des_axis_wrap.v"

run_case t08_axil       "AXIL TB PASS" \
    "$RTL_AXI/des_axil_regs.v" "$TB/tb_des_axil.v"

run_case t09_soc        "SOC TB PASS" \
    "$RTL_CORE/des_pipe_round_fb.v" "$RTL_CORE/des_pipeline_fb.v" "$RTL_CORE/key_ram_gen.v" \
    "$RTL_AXI/des_axis_wrap.v" "$RTL_AXI/des_axil_regs.v" "$RTL_TOP/des_soc_top.v" \
    "$SV/axis_protocol_check.sv" "$TB/tb_des_soc.v"

run_case t11_soc_uvm    "SOC RAL TEST PASS" \
    "$RTL_CORE/des_pipe_round_fb.v" "$RTL_CORE/des_pipeline_fb.v" "$RTL_CORE/key_ram_gen.v" \
    "$RTL_AXI/des_axis_wrap.v" "$RTL_AXI/des_axil_regs.v" "$RTL_TOP/des_soc_top.v" \
    "$SV/des_if.sv" "$SV/axil_if.sv" "$UVM/des_uvm_pkg.sv" "$UVM/des_axil_agent_pkg.sv" \
    "$UVM/des_ral_frontdoor.sv" "$UVM/des_ral_pkg.sv" "$UVM/des_ral_adapter.sv" \
    "$UVM/des_soc_env_pkg.sv" "$UVM/des_soc_test_pkg.sv" "$UVM/tb_des_soc_uvm.sv"

run_case t12_axis_cdc   "AXIS-CDC TB PASS" \
    "$RTL_CORE/des_pipe_round_fb.v" "$RTL_CORE/des_pipeline_fb.v" "$RTL_CORE/key_ram_gen.v" \
    "$RTL_AXI/des_axis_wrap.v" "$RTL_AXI/des_axil_regs.v" \
    "$RTL_CDC/async_fifo.v" "$RTL_CDC/cdc_sync.v" "$RTL_CDC/des_axis_cdc_top.v" "$TB/tb_des_axis_cdc.v"

run_case t13_arb        "AXIS ARB PASS" \
    "$RTL_AXI/sync_fifo.v" "$RTL_AXI/axis_arb2.v" "$RTL_AXI/axis_arb_regs.v" "$SV/axis_arb_check.sv" "$TB/tb_axis_arb2.v"

run_case t14_arb_corner "AXIS ARB CORNER PASS" \
    "$RTL_AXI/sync_fifo.v" "$RTL_AXI/axis_arb2.v" "$RTL_AXI/axis_arb_regs.v" "$SV/axis_arb_check.sv" "$TB/tb_axis_arb_corner.v"

run_case t15_arb_sat    "AXIS ARB SAT PASS" \
    "$RTL_AXI/sync_fifo.v" "$RTL_AXI/axis_arb2.v" "$TB/tb_axis_arb_sat.v"

run_case t16_arb_soc    "DES ARB SOC PASS" \
    "$RTL_CORE/des_pipe_round_fb.v" "$RTL_CORE/des_pipeline_fb.v" "$RTL_CORE/key_ram_gen.v" \
    "$RTL_AXI/des_axis_wrap.v" "$RTL_AXI/des_axil_regs.v" "$RTL_TOP/des_soc_top.v" \
    "$RTL_AXI/sync_fifo.v" "$RTL_AXI/axis_arb2.v" "$RTL_AXI/axis_arb_regs.v" "$RTL_AXI/axil_2to1_demux.v" \
    "$RTL_CDC/cdc_sync.v" "$RTL_TOP/des_arb_soc_top.v" "$SV/axis_arb_check.sv" "$TB/tb_des_arb_soc.v"

run_case t17_arb_cdc    "DES ARB CDC PASS" \
    "$RTL_CORE/des_pipe_round_fb.v" "$RTL_CORE/des_pipeline_fb.v" "$RTL_CORE/key_ram_gen.v" \
    "$RTL_AXI/des_axis_wrap.v" "$RTL_AXI/des_axil_regs.v" "$RTL_TOP/des_soc_top.v" \
    "$RTL_AXI/sync_fifo.v" "$RTL_AXI/axis_arb2.v" "$RTL_AXI/axis_arb_regs.v" "$RTL_AXI/axil_2to1_demux.v" \
    "$RTL_TOP/des_arb_soc_top.v" "$RTL_CDC/async_fifo.v" "$RTL_CDC/cdc_sync.v" "$RTL_CDC/async_axis_fifo.v" \
    "$RTL_TOP/des_arb_cdc_top.v" "$SV/axis_arb_check.sv" "$TB/tb_des_arb_cdc_soc.v"

# shellcheck disable=SC2086
urg -full64 -flex_merge modules -dir $MERGE_LIST -dbname "$OUT/cov_merged.vdb" \
    -report "$REPORT" -format text > "$OUT/urg_merge.log" 2>&1

# 单独为顶层 des_arb_cdc_top 生成完整五项（含 FSM/BRANCH）报告
urg -full64 -dir "$VDBROOT/t17_arb_cdc.vdb" -report "$OUT/urgReport_top5" -format text > "$OUT/urg_top5.log" 2>&1

echo "COV PASS=$PASS FAIL=$FAIL"
exit "$FAIL"
