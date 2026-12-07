#!/bin/bash
# Seed sweep (A2e): runs every ref-full2 test from the built bench image at
# random waits over several seeds. +seed varies the memory-target wait draws;
# +verilator+seed varies $urandom (random tests' sizes, channels, chains).
#
#   tests/ref/seed_sweep.sh [seeds] [waits...]     (defaults: "2 3 4 5 6", 15)
#
# Needs rundir/org.fwip.wb_dma.ref-bench-img (any dfm run of ref-full2 builds
# it). Logs go to logs/seed_sweep/<test>.w<waits>.s<seed>.log; prints one line
# per run (PASS, FAIL, or TIMEOUT after 900 s) and a count. Exit status is the number of failing runs.
R=$(cd "$(dirname "$0")/../.." && pwd)
SIMV=$R/rundir/org.fwip.wb_dma.ref-bench-img/obj_dir/simv
SEEDS=${1:-"2 3 4 5 6"}; shift
WAITS=${*:-15}
OUT=$R/logs/seed_sweep
mkdir -p $OUT
# test:quick pairs, as in ref-full2's -w runs. hw_dma3 left out (D23).
TESTS="pt10_rd:0 pt01_wr:0 pt01_rd:0 pt10_wr:0 sw_dma1:2 sw_dma2:2 hw_dma1:1
 hw_dma2:2 hw_dma4:2 arb_test1:0 sw_ext_desc1:1 fx_selftest:0
 reg_rw_all:0 reg_absent_ch:0 wb1_reg_range:0 sw_copy_rand:0 sw_ars:0
 progress_rb:0 desc_rb:0 desc_csr_read:0 desc_chain_rand:0 fifo_periph:0
 hw_nd_noreq:0 arb_chunk:0 int_masks:0 int_chunk:0 pause_resume:0
 err_bus_rd_if0:0 err_bus_rd_if1:0 err_bus_wr_if0:0 err_bus_wr_if1:0
 err_clear:0 err_reenable:0 stop_busy:0 pt_rty:0"
npass=0; nfail=0
cd $OUT
for w in $WAITS; do
 for s in $SEEDS; do
  for tq in $TESTS; do
   t=${tq%%:*}; q=${tq##*:}
   log=$t.w$w.s$s.log
   timeout 900 $SIMV +test=$t +quick=$q +waits=$w +seed=$s +verilator+seed+$s > $log 2>&1
   rc=$?
   if [ $rc = 124 ]; then
     nfail=$((nfail+1)); r=TIMEOUT
   elif grep -q "^PASS: " $log && ! grep -q "FAIL: \|ERROR: \|%Error" $log; then
     npass=$((npass+1)); r=PASS
   else
     nfail=$((nfail+1)); r=FAIL
   fi
   echo "$r $t waits=$w seed=$s"
  done
 done
done
echo "SWEEP: pass=$npass fail=$nfail"
exit $nfail
