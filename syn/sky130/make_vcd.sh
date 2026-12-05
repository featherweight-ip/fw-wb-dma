#!/bin/sh
# W6e power workload (dma-plan.md "Workload for power"): the reference bench
# (tests/ref/wb_dma_ref_tb.sv, +test=power: sw_dma1 sweep then hw_dma2, both at
# +quick=$QUICK, default 2 as in gate_sim.sh) on each tier-B row's routed
# netlist (6_final.v of the -finish task; zero-delay gate level, so every net is
# in the VCD). The same stimulus for every row.
# The bench clock is fixed at 10 ns (its bus models have #2/#3 delays), so the
# VCD's timestamps are rescaled to the row's SDC period afterwards: the switching
# activity Power reads is then at the row's clock (zero-delay: only order matters).
# Writes rundir/sky130-vcd/<row>-p<ps>-u<util>.vcd, DUT scope wb_dma_ref_tb/u0/u0
# (wb_dma_gate's instance of the netlist top).
#
#   direnv exec . sh syn/sky130/make_vcd.sh [row-p<ps>-uNN ...]   (repo root, after the -finish tasks)
# Rows as in gen_pnr.py (ROWS, UTILS); each runs in a few minutes, so several can go in parallel.
set -e
root=$(pwd)
out=$root/rundir/sky130-vcd
CELLS=${CELLS:-/home/mballance/projects/psstools/pssc/packages/eqy/examples/spm/sky130_fd_sc_hd.v}
UDPS=${UDPS:-$root/syn/sky130/udp_models.v}
QUICK=${QUICK:-2}
bench=$IVPM_PACKAGES/wb_dma/bench/verilog
mkdir -p $out
# verilator rejects text after `endif (atomic, so runs can go in parallel)
sed -E 's/^(`endif)[ ]+[A-Za-z_0-9]+.*$/\1/' $CELLS > $out/cells.v.$$
mv $out/cells.v.$$ $out/cells.v
st=0
# row  clock-ps  utils
while read row clk utils; do
    [ -z "$row" ] && continue
    for u in $(echo $utils | tr , ' '); do
        n=$row-p$clk-u$u
        [ $# -gt 0 ] && ! echo " $* " | grep -q " $n " && continue
        net=$root/rundir/org.fwip.wb_dma.sky130-$n-finish/results/6_final.v
        [ -f $net ] || { echo "$n: no routed netlist ($net)"; st=1; continue; }
        obj=$out/obj-$n
        rm -rf $obj
        verilator --binary --timing --trace --trace-underscore -Wno-fatal -Wno-lint -Wno-style \
            +1364-2001ext+v --no-assert -DFUNCTIONAL +define+UNIT_DELAY= -Mdir $obj --top-module wb_dma_ref_tb \
            +define+WB_DMA_DUT=wb_dma_gate +define+WB_DMA_GATE_TOP=wb_dma_syn_$row \
            "+define+WB_DMA_TB_VCD=\"$out/$n.raw.vcd\"" \
            -I$IVPM_PACKAGES/wb_dma/rtl/verilog -I$root/tests/ref -I$root/syn/sky130 -I$bench \
            $UDPS $out/cells.v $net \
            $root/syn/sky130/wb_dma_gate.sv $bench/wb_mast_model.v $bench/wb_slv_model.v \
            $root/tests/ref/wb_dma_ref_tb.sv > $out/$n.build.log 2>&1 || { echo "$n: build failed"; st=1; continue; }
        if ! timeout ${TEST_TIMEOUT:-1200} $obj/Vwb_dma_ref_tb +test=power +quick=$QUICK > $out/$n.sim.log 2>&1 ||
           ! grep -q "^PASS: power" $out/$n.sim.log; then
            echo "$n: FAIL ($out/$n.sim.log)"; st=1; rm -rf $obj; continue
        fi
        # rescale: bench period 10 ns -> $clk ps; timestamps to 1 ps
        awk -v clk=$clk '
            /^[ \t]*\$timescale/ { ts = 1 }
            ts { unit = unit $0
                 if ($0 !~ /\$end/) next
                 ts = 0; gsub(/\$timescale|\$end|[ \t]/, "", unit)
                 print "$timescale 1ps $end"; next }
            /^#[0-9]+$/ { if (!mul) mul = (unit ~ /ns$/ ? 1000 : unit ~ /fs$/ ? 0.001 : 1) * (unit + 0)
                          printf "#%.0f\n", substr($0, 2) * mul * clk / 10000; next }
            { print }' $out/$n.raw.vcd > $out/$n.vcd
        rm -f $out/$n.raw.vcd
        echo "$n: PASS power quick=$QUICK, $(grep -c '^#' $out/$n.vcd) timestamps, $(du -h $out/$n.vcd | cut -f1)"
        rm -rf $obj
    done
done <<EOF
ref 5500 40
ref 12500 40
rtl 12500 40
EOF
exit $st
