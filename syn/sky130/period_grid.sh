#!/bin/sh
# Tier-A clock grid (W6c): OpenSTA on each row's synthesized netlist
# (rundir/org.fwip.wb_dma.sky130-<row>-synth/results/1_synth.odb) with our
# constraint.sdc at each period of the grid. ORFS synthesis does not depend on
# the clock (fw-des sky130-plan.md D1; checked here for ref, notes/w6.md), so
# one netlist per row serves every grid point; only the SDC changes.
# Per point: WNS, achieved (period - WNS), and the worst slack per path class:
# reg->reg, in->reg, in->reg without rst_i, reg->out, in->out ("-": none).
#   direnv exec . sh syn/sky130/period_grid.sh [row ...]   (after syn-sky130)
# Grid: GRID="ps ps ..." (default around the ref's achieved period).
# Output: rundir/sky130-grid/<row>.csv (+ .tcl, .log).
set -e
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
SYN=$ROOT/syn/sky130
LIB=$ROOT/packages/openroad-pdk-sky130/sky130hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
OUT=$ROOT/rundir/sky130-grid
ROWS=${*:-ref rtl}
GRID=${GRID:-"5000 6000 8000 10000 12000 14000 16000 18000 20000 22000"}
mkdir -p "$OUT"
for row in $ROWS; do
  odb=$ROOT/rundir/org.fwip.wb_dma.sky130-$row-synth/results/1_synth.odb
  [ -f "$odb" ] || { echo "$row: no $odb (run syn-sky130)"; exit 1; }
  tcl=$OUT/$row.tcl
  cat > "$tcl" <<'TCL'
# Worst slack (ps) of the paths -from $f -to $t, "-" if none.
proc ws {f t} {
  set p [lindex [find_timing_paths -path_delay max -from $f -to $t -group_path_count 1] 0]
  if {$p eq ""} { return "-" }
  return [format %.1f [expr {[get_property $p slack]*1000.0}]]
}
TCL
  {
    echo "read_db $odb"
    echo "read_liberty $LIB"
    echo 'set regs [all_registers -clock_pins]'
    echo 'set regd [all_registers -data_pins]'
    echo 'set ins [all_inputs -no_clocks]'
    echo 'set nrst [list]'
    echo 'foreach i $ins { if {[get_full_name $i] ne "rst_i"} { lappend nrst $i } }'
    for p in $GRID; do
      echo "set ::env(ABC_CLOCK_PERIOD_IN_PS) $p"
      echo "read_sdc $SYN/constraint.sdc"
      echo "puts \"GRID $p [format %.1f [expr {[sta::worst_slack -max]*1000.0}]] [ws \$regs \$regd] [ws \$ins \$regd] [ws \$nrst \$regd] [ws \$regs [all_outputs]] [ws \$ins [all_outputs]]\""
    done
  } >> "$tcl"
  openroad -no_splash -exit "$tcl" > "$OUT/$row.log" 2>&1
  echo "period_ps,wns_ps,achieved_ps,ws_r2r,ws_i2r,ws_i2r_norst,ws_r2o,ws_i2o" > "$OUT/$row.csv"
  grep '^GRID' "$OUT/$row.log" | awk -v OFS=, '{print $2,$3,$2-$3,$4,$5,$6,$7,$8}' >> "$OUT/$row.csv"
  echo "== $row"; cat "$OUT/$row.csv"
done
