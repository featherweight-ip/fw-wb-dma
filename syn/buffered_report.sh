#!/bin/bash
# C2b: buffered timing of a no-reset row. Usage (from the project root, under
# direnv, after `dfm run sky130-<row>-nr-report`):
#   syn/buffered_report.sh <ref|fw|fw-ov4|fw-fast>  -> logs/c2-<row>-buf.log
R=$(cd "$(dirname "$0")/.." && pwd)
export PLAT=$R/packages/openroad-pdk-sky130/sky130hd
export RES=$R/rundir/org.fwip.wb_dma.sky130-$1-nr-report/results
export SDC=$R/syn/constraint_noreset.sdc
openroad -no_splash -exit "$R/syn/buffered_report.tcl" > "$R/logs/c2-$1-buf.log" 2>&1
grep -E "^Design area|worst slack|core_clock period_min|^QOR cell" "$R/logs/c2-$1-buf.log"
