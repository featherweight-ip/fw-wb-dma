#!/bin/bash
# Mutant check (A2e.2): builds the ref-full2 bench with one reference RTL file
# swapped for tests/mutants/<name>/<file>.v and runs a few short tests on it.
# Every test is expected to FAIL (the bench catches the mutant).
#
#   tests/mutants/run_mutant.sh <name> [test:quick ...]   (default tests: tests/mutants/<name>/tests)
#
# Needs rundir/org.fwip.wb_dma.ref-bench-img/build.f (any dfm run of ref-full2).
# Build and logs go to logs/mutants/<name>/. Prints CAUGHT/MISSED per test
# with the first ERROR/FAIL line; exit status is the number missed.
R=$(cd "$(dirname "$0")/../.." && pwd)
name=$1; shift
MD=$R/tests/mutants/$name
OUT=$R/logs/mutants/$name
TESTS=${*:-$(cat $MD/tests)}
rm -rf $OUT; mkdir -p $OUT
cp $R/rundir/org.fwip.wb_dma.ref-bench-img/build.f $OUT/build.f
for f in $MD/*.v; do
	b=$(basename $f)
	grep -q "/rtl/verilog/$b\$" $OUT/build.f || { echo "no $b in build.f"; exit 99; }
	sed -i "s#^.*/rtl/verilog/$b\$#$f#" $OUT/build.f
done
# Verilate and make phases are split at the "# make phase:" line.
sed '/^# make phase:/,$d' $OUT/build.f > $OUT/vlt.f
cd $OUT
if ! { verilator -f vlt.f && make -C obj_dir -f Vwb_dma_ref_tb.mk -j 2; } > build.log 2>&1; then
	echo "BUILD FAILED $name (see $OUT/build.log)"; exit 98
fi
nmiss=0
for tq in $TESTS; do
	t=${tq%%:*}; q=${tq##*:}
	timeout 300 obj_dir/simv +test=$t +quick=$q > $t.log 2>&1
	rc=$?
	if [ $rc != 124 ] && grep -q "^PASS: " $t.log && ! grep -q "FAIL: \|ERROR: \|%Error" $t.log; then
		nmiss=$((nmiss+1)); echo "MISSED $name $t"
	else
		[ $rc = 124 ] && why="timeout" || why=$(grep -m1 "FAIL: \|ERROR: \|%Error" $t.log)
		echo "CAUGHT $name $t: $why"
	fi
done
exit $nmiss
