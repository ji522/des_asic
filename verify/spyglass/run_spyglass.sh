#!/bin/bash
# ============================================================================
# run_spyglass.sh —— 针对多时钟顶层 des_arb_cdc_top 运行 SpyGlass CDC 检查
# 覆盖目标：cdc/cdc_setup_check, cdc/cdc_verify_struct, cdc/cdc_verify
# ============================================================================
set -euo pipefail

SG_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export SPYGLASS_HOME="${SPYGLASS_HOME:-/home/synopsys/SpyGlass-L2016.06/SPYGLASS_HOME}"
SG_SHELL="${SG_SHELL:-$SPYGLASS_HOME/bin/sg_shell}"

cd "$SG_DIR"
rm -rf wdir spyglass-1 reports

"$SG_SHELL" -project cdc.prj <<EOF
current_methodology "$SPYGLASS_HOME/GuideWare/latest/block/rtl_handoff"

foreach g {cdc/cdc_setup_check cdc/cdc_verify_struct cdc/cdc_verify} {
    current_goal \$g -top des_arb_cdc_top
    run_goal
}
exit -force
EOF

for g in cdc_setup_check cdc_verify_struct cdc_verify; do
    src=""
    for cand in "wdir/cdc/des_arb_cdc_top/cdc/${g}/spyglass_reports" "wdir/des_arb_cdc_top/cdc/${g}/spyglass_reports"; do
        if [ -d "$cand" ]; then src="$cand"; break; fi
    done
    [ -z "$src" ] && continue
    dst="reports/${g}"
    mkdir -p "$dst"
    for f in moresimple.rpt CDC-report.rpt CKSGDCInfo.rpt SpyGlass/elab_summary.rpt; do
        if [ -f "$src/$f" ]; then
            cp "$src/$f" "$dst/$(basename "$f")"
        fi
    done
    if [ -d "$src/clock-reset" ]; then
        mkdir -p "$dst/clock-reset"
        cp "$src/clock-reset/"*.csv "$dst/clock-reset/" 2>/dev/null || true
    fi
done

rm -rf wdir
find reports -type f -exec sed -i -E 's#/home/[^/]+/work#<WORK_DIR>#g; s#Report Created by:.*#Report Created by: <USER>#g' {} +
echo "=== SpyGlass CDC completed for des_arb_cdc_top ==="
