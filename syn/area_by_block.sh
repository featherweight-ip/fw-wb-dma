#!/bin/bash
# C2c: sky130hd cell area per module, hierarchy kept (the dfm rows flatten).
# Reuses the read_slang command recorded by the row's SlangFlat task, then
# synth (no -flatten) + dfflibmap/abc to sky130hd tt and `stat -liberty`.
# Not ORFS's script, so totals differ a little from qor.json; for ratios.
# Usage (project root, under direnv, after `dfm run sky130-<row>-report`):
#   syn/area_by_block.sh <ref|fw|fw-ov4|fw-fast> [keep]  -> logs/c2-<row>-area.txt
# keep: module-name globs to keep as blocks; all others are flattened into
# their parent (default: keep all). For ref use
#   syn/area_by_block.sh ref 'wb_dma_de$* wb_dma_wb_if$*'
# so rf + ch_sel see the 27 unused channels' constants (as the flat row does).
R=$(cd "$(dirname "$0")/.." && pwd)
V=$R/rundir/org.fwip.wb_dma.sky130-$1-v
LIB=$R/packages/openroad-pdk-sky130/sky130hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
READ=$(python3 -c "
import json,sys
d=json.load(open('$V/org.fwip.wb_dma.sky130-$1-v.exec_data.json'))
print(d['commands'][0]['cmd'][-1].split(';')[0].replace('read_slang', 'read_slang --keep-hierarchy', 1))")
TOP=$(echo "$READ" | sed 's/.*--top \([^ ]*\).*/\1/')
KEEP=""
[ -n "$2" ] && KEEP="synth -nofsm -run begin:fine -top $TOP; setattr -mod -set keep_hierarchy 1 $2; flatten;"
yosys -q -l "$R/logs/c2-$1-area.log" -p "$READ; hierarchy -top $TOP; proc; bwmuxmap; $KEEP \
  synth -nofsm -top $TOP; dfflibmap -liberty $LIB; abc -liberty $LIB; opt_clean; \
  tee -o $R/logs/c2-$1-area.txt stat -liberty $LIB" > /dev/null 2>&1 || { echo "yosys failed: logs/c2-$1-area.log"; exit 2; }
grep -E "^=== |Chip area" "$R/logs/c2-$1-area.txt"
