#!/bin/sh
# W6b equivalence gate: the reference bench tests (tests/ref/wb_dma_ref_tb.sv,
# the rtl-smoke set) on each row's synthesized netlist
# (rundir/org.fwip.wb_dma.sky130-<row>-synth/results/1_2_yosys.v), zero-delay
# gate level. A failing test fails the gate (dma-plan.md W6: stops W6).
#
# Cell models: SkyWater sky130_fd_sc_hd.v with -DFUNCTIONAL (CELLS= to point
# elsewhere) and syn/sky130/udp_models.v (from fw-des) for its UDPs (UDPS=).
#
#   direnv exec . sh syn/sky130/gate_sim.sh [row ...]      (repo root; rows: ref rtl)
# Logs: rundir/sky130-gate/<row>-<test>.log; last line per row "<row>: n/m passed".
# Both rows, 12 tests each: ~2.5 min. TESTS="sw_dma1,2 ..." (name[,quick]) runs fewer;
# TEST_TIMEOUT (s, default 120; the slowest passing test takes ~30 s).
# PNR=p5500-u40 runs the routed netlist of a tier-B row instead (W6d, gen_pnr.py):
# rundir/org.fwip.wb_dma.sky130-<row>-<PNR>-finish/results/6_final.v.
set -e
root=$(pwd)
out=$root/rundir/sky130-gate
CELLS=${CELLS:-/home/mballance/projects/psstools/pssc/packages/eqy/examples/spm/sky130_fd_sc_hd.v}
UDPS=${UDPS:-$root/syn/sky130/udp_models.v}
bench=$IVPM_PACKAGES/wb_dma/bench/verilog
mkdir -p $out
# verilator rejects text after `endif
sed -E 's/^(`endif)[ ]+[A-Za-z_0-9]+.*$/\1/' $CELLS > $out/cells.v.$$
mv $out/cells.v.$$ $out/cells.v
rows=${*:-ref rtl}
tests=${TESTS:-"pt10_rd pt01_wr pt01_rd pt10_wr sw_dma1,2 sw_dma2,2 arb_test1 hw_dma1,1 sw_ext_desc1,2 hw_dma2,2 hw_dma3,2 hw_dma4,2"}
st=0
for row in $rows; do
    if [ -n "$PNR" ]; then
        net=$root/rundir/org.fwip.wb_dma.sky130-$row-$PNR-finish/results/6_final.v; tag=$row-$PNR
    else
        net=$root/rundir/org.fwip.wb_dma.sky130-$row-synth/results/1_2_yosys.v; tag=$row
    fi
    obj=$out/obj-$tag
    rm -rf $obj
    verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style +1364-2001ext+v --no-assert \
        -DFUNCTIONAL +define+UNIT_DELAY= -Mdir $obj --top-module wb_dma_ref_tb \
        +define+WB_DMA_DUT=wb_dma_gate +define+WB_DMA_GATE_TOP=wb_dma_syn_$row \
        -I$IVPM_PACKAGES/wb_dma/rtl/verilog -I$root/tests/ref -I$root/syn/sky130 -I$bench \
        $UDPS $out/cells.v $net \
        $root/syn/sky130/wb_dma_gate.sv $bench/wb_mast_model.v $bench/wb_slv_model.v \
        $root/tests/ref/wb_dma_ref_tb.sv > $out/$tag.build.log 2>&1 || { echo "$tag: build failed"; st=1; continue; }
    n=0; p=0
    for t in $tests; do
        name=${t%,*}; args=+test=$name
        [ "$name" != "$t" ] && args="$args +quick=${t#*,}"
        n=$((n+1))
        # a broken netlist can hang the bench (no ack): a timeout is a FAIL
        if timeout ${TEST_TIMEOUT:-120} $obj/Vwb_dma_ref_tb $args > $out/$tag-$name.log 2>&1 &&
           grep -q "^PASS: $name" $out/$tag-$name.log; then
            p=$((p+1)); echo "$tag $name: pass"
        else
            echo "$tag $name: FAIL ($out/$tag-$name.log)"; st=1
        fi
    done
    echo "$tag: $p/$n passed"
done
exit $st
