#!/bin/bash
# ============================================================================
# run_flow.sh —— 多时钟 100/142.8/250MHz 前端实现（DC -> PT -> Formality）
# ============================================================================
set -euo pipefail

FLOW_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export PROJ_ROOT="$(cd "$FLOW_DIR/../.." && pwd)"
export PDK_DIR="${PDK_DIR:-$HOME/work/des_frontend_run_20261108/pdk/nangate45}"
WORK_BASE="${ASIC_WORK_BASE:-$HOME/work/asic_run/multi_clock_cdc}"

export OUT_DIR="$WORK_BASE/outputs"
export RPT_DIR="$FLOW_DIR/reports"
mkdir -p "$OUT_DIR" "$RPT_DIR" "$WORK_BASE/logs"

cd "$FLOW_DIR"

echo "=== [Multi-Clock CDC] DC ==="
dc_shell -f scripts/dc_arb_cdc.tcl -output_log_file "$WORK_BASE/logs/dc.log"

echo "=== [Multi-Clock CDC] PT ==="
pt_shell -f scripts/pt_arb_cdc.tcl -output_log_file "$WORK_BASE/logs/pt.log"

echo "=== [Multi-Clock CDC] Formality ==="
fm_shell -f scripts/fm_arb_cdc.tcl > "$WORK_BASE/logs/fm.log" 2>&1
