#!/bin/bash
# ============================================================================
# run_lp.sh —— 低功耗对比全自动闭环：
#   1) VCS 跑 256-beat 稳态长流量生成最新 VCD -> vcd2saif 转换 SAIF
#   2) DC 基线综合 + saif_map 反标功耗
#   3) DC 自动时钟门控（ICG）综合 + saif_map 反标功耗
#   4) PrimeTime 门控网表 STA + Formality 门控等价性签核
# ============================================================================
set -euo pipefail

FLOW_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export PROJ_ROOT="$(cd "$FLOW_DIR/../.." && pwd)"
export PDK_DIR="${PDK_DIR:-$HOME/work/des_frontend_run_20261108/pdk/nangate45}"
WORK_BASE="${ASIC_WORK_BASE:-$HOME/work/asic_run/low_power}"

export SAIF_FILE="$WORK_BASE/saif/des_arb_cdc.saif"
export OUT_DIR_BASE="$WORK_BASE/outputs_base"
export OUT_DIR_GATED="$WORK_BASE/outputs_gated"
export RPT_DIR_BASE="$FLOW_DIR/reports_base"
export RPT_DIR_GATED="$FLOW_DIR/reports_gated"
mkdir -p "$WORK_BASE"/{sim,saif,logs} "$OUT_DIR_BASE" "$OUT_DIR_GATED" "$RPT_DIR_BASE" "$RPT_DIR_GATED"

echo "=== [Low-Power Step 1] VCS 256-beat VCD -> SAIF ==="
(
    cd "$WORK_BASE/sim"
    cp "$PROJ_ROOT"/verify/vectors/*.mem .
    vcs -full64 -sverilog -timescale=1ns/1ps +incdir+"$PROJ_ROOT/rtl/core" \
        "$PROJ_ROOT/rtl/core/key_ram_gen.v" \
        "$PROJ_ROOT/rtl/core/des_pipe_round_fb.v" \
        "$PROJ_ROOT/rtl/core/des_pipeline_fb.v" \
        "$PROJ_ROOT/rtl/cdc/cdc_sync.v" \
        "$PROJ_ROOT/rtl/cdc/async_fifo.v" \
        "$PROJ_ROOT/rtl/cdc/async_axis_fifo.v" \
        "$PROJ_ROOT/rtl/axi/sync_fifo.v" \
        "$PROJ_ROOT/rtl/axi/des_axis_wrap.v" \
        "$PROJ_ROOT/rtl/axi/des_axil_regs.v" \
        "$PROJ_ROOT/rtl/axi/axis_arb2.v" \
        "$PROJ_ROOT/rtl/axi/axis_arb_regs.v" \
        "$PROJ_ROOT/rtl/axi/axil_2to1_demux.v" \
        "$PROJ_ROOT/rtl/top/des_soc_top.v" \
        "$PROJ_ROOT/rtl/top/des_arb_soc_top.v" \
        "$PROJ_ROOT/rtl/top/des_arb_cdc_top.v" \
        "$PROJ_ROOT/verify/tb/tb_des_arb_cdc_soc.v" \
        -Mdir=csrc -o simv > "$WORK_BASE/logs/vcs_saif.log" 2>&1
    ./simv +PWR_MODE +DUMP_VCD -l sim.log >> "$WORK_BASE/logs/vcs_saif.log" 2>&1
    vcd2saif -input tb_des_arb_cdc_soc.vcd -output "$SAIF_FILE" >> "$WORK_BASE/logs/vcs_saif.log" 2>&1
)

cd "$FLOW_DIR"

echo "=== [Low-Power Step 2] DC Baseline + SAIF ==="
dc_shell -f scripts/dc_base_saif.tcl -output_log_file "$WORK_BASE/logs/dc_base.log"

echo "=== [Low-Power Step 3] DC Clock-Gated + SAIF ==="
dc_shell -f scripts/dc_gated_saif.tcl -output_log_file "$WORK_BASE/logs/dc_gated.log"

echo "=== [Low-Power Step 4] PT Clock-Gated ==="
pt_shell -f scripts/pt_gated.tcl -output_log_file "$WORK_BASE/logs/pt_gated.log"

echo "=== [Low-Power Step 5] Formality Clock-Gated ==="
fm_shell -f scripts/fm_gated.tcl > "$WORK_BASE/logs/fm_gated.log" 2>&1
