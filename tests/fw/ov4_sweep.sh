#!/bin/bash
# Run every fw-b1..b7 test (the plusargs of each fw-*-run task in
# tests/fw/flow.yaml) plus arb_test1 on one bench image, by default the
# overlap4 one (dfm run fw-ov4-bench-img first).
#   tests/fw/ov4_sweep.sh [simv] [outdir] [grep-filter]
# A test passes when simv exits 0 and prints "PASS: <test>". One log per run
# in outdir; a summary line per run on stdout; exit 1 if any failed.
R=$(cd "$(dirname "$0")/../.." && pwd)
SIMV=${1:-$R/rundir/org.fwip.wb_dma.fw-ov4-bench-img/obj_dir/simv}
OUT=${2:-$R/logs/ov4-sweep}
FILT=${3:-.}
SIMV=$(realpath "$SIMV")
mkdir -p "$OUT"
cd "$OUT" || exit 2
{
    grep -o 'plusargs: \[test=[^]]*\]' "$R/tests/fw/flow.yaml" | sed 's/plusargs: \[//; s/\]//'
    echo "test=arb_test1"
    echo "test=arb_test1, waits=15"
} | grep -e "$FILT" | sort -u > runs.txt
fail=0
while read -r line; do
    args=$(echo "$line" | sed 's/, */ /g; s/\([^ ]*\)/+\1/g')
    name=$(echo "$line" | sed 's/test=//; s/, */-/g; s/=//g')
    t=$(echo "$line" | sed 's/test=\([^,]*\).*/\1/')
    timeout 300 "$SIMV" $args > "$name.log" 2>&1
    rc=$?
    if [ $rc -eq 0 ] && grep -q "^PASS: $t" "$name.log"; then
        echo "PASS $name"
    else
        echo "FAIL $name (exit $rc)"
        fail=1
    fi
done < runs.txt
exit $fail
