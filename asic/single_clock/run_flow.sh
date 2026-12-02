#!/bin/bash
# ============================================================================
# run_flow.sh —— 单时钟 100MHz / 250MHz 双频点前端实现（DC -> PT -> Formality）
# ============================================================================
set -euo pipefail

FLOW_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export PROJ_ROOT="$(cd "$FLOW_DIR/../.." && pwd)"
export PDK_DIR="${PDK_DIR:-$HOME/work/des_frontend_run_20261108/pdk/nangate45}"
WORK_BASE="${ASIC_WORK_BASE:-$HOME/work/asic_run/single_clock}"

cd "$FLOW_DIR"

for tag_per in "100mhz:10.0" "250mhz:4.0"; do
    tag="${tag_per%%:*}"
    per="${tag_per##*:}"
    export CLK_PERIOD="$per"
    export OUT_DIR="$WORK_BASE/outputs_${tag}"
    export RPT_DIR="$FLOW_DIR/reports_${tag}"
    mkdir -p "$OUT_DIR" "$RPT_DIR" "$WORK_BASE/logs_${tag}"

    echo "=== [Single-Clock $tag (${per}ns)] DC ==="
    dc_shell -f scripts/dc_arb.tcl -output_log_file "$WORK_BASE/logs_${tag}/dc.log"

    echo "=== [Single-Clock $tag (${per}ns)] PT ==="
    pt_shell -f scripts/pt_arb.tcl -output_log_file "$WORK_BASE/logs_${tag}/pt.log"

    echo "=== [Single-Clock $tag (${per}ns)] Formality ==="
    fm_shell -f scripts/fm_arb.tcl > "$WORK_BASE/logs_${tag}/fm.log" 2>&1
done
