#!/bin/bash
# Equivalence of one fw shape's gate netlist (from gl_sweep.sh) with its
# generated RTL (I9): yosys equiv_make on matching net names, equiv_simple
# then equiv_induct; fails unless every matched point is proven.
#   tests/fw/gl_equiv.sh [single|ov4|fast] [outdir]
# Needs gl_sweep.sh <shape> run first (logs/gl-<shape>/wb_dma_fw_core_gl.v,
# synthesized with -nofsm so state registers keep their encoding).
# Run under direnv. Outputs in outdir (default logs/eq-<shape>): eq.ys, eq.log.
# yosys time limit EQ_TIMEOUT (default 570 s): single ~2 min, fast ~20 min,
# ov4 ~24 min, so run those two detached with EQ_TIMEOUT=2400.
R=$(cd "$(dirname "$0")/../.." && pwd)
SHAPE=${1:-single}
case $SHAPE in
    single) EMIT=fw-emit ;;
    ov4)    EMIT=fw-ov4-emit ;;
    fast)   EMIT=fw-fast-emit ;;
    *) echo "unknown shape $SHAPE"; exit 2 ;;
esac
OUT=$(realpath -m "${2:-$R/logs/eq-$SHAPE}")
E=$R/rundir/org.fwip.wb_dma.$EMIT
GL=$R/logs/gl-$SHAPE/wb_dma_fw_core_gl.v
[ -f "$GL" ] || { echo "no netlist $GL: run gl_sweep.sh $SHAPE"; exit 2; }
mkdir -p "$OUT"
cd "$OUT" || exit 2

# Bits synth tied to x (dead state, e.g. unread csr_r[7:1], unused write-
# response data) are not matched: they feed nothing, and every output is still
# compared. Wires holding such bits are split to single bits in both designs so
# that only the dead bits are left out (splitting every net is too slow).
timeout 300 yosys -q -p "read_verilog $GL; proc; write_json gate.json" \
    > split.out 2>&1 || { echo "yosys json failed: $OUT/split.out"; exit 2; }
python3 - <<'PY'
import json
m = json.load(open("gate.json"))["modules"]["wb_dma_fw_core"]
bl, xw = [], []
for n, w in m["netnames"].items():
    if n.startswith("$"):
        continue
    xs = [i for i, b in enumerate(w["bits"]) if b == "x"]
    if xs:
        xw.append(n)
        off = w.get("offset", 0)
        bl += ["%s[%d]" % (n, i + off) for i in xs]
# Get-side copies of a crossing's item (fix 4c: the queue loads at the edge)
# are read only while their valid is high; gold zeroes them otherwise, synth
# leaves them free. They are not matched; their readers still are.
for n in ("eng.starts_data", "eng.nds_data"):
    w = m["netnames"].get(n)
    if w:
        if len(w["bits"]) > 1:
            xw.append(n)
        off = w.get("offset", 0)
        nb = len(w["bits"])
        bl += [n] if nb == 1 else ["%s[%d]" % (n, i + off) for i in range(nb)]
open("blacklist.txt", "w").write("".join(x + "\n" for x in sorted(bl)))
open("xwires.txt", "w").write(" ".join("w:" + x for x in sorted(xw)))
PY
SPLIT="splitnets $(cat xwires.txt)"

# Gold-only state that synth removed because it never changes: the 4-bit
# buffer read pointer wr.rp only counts 0..DEPTH-1 (DEPTH 4), so its upper
# bits stay 0 and the gate keeps none of them. Left free, they let gold read
# past the buffer (x) in induction; an equiv point with 0 makes induction
# prove they stay 0 instead.
ZERO=""
case $SHAPE in
    ov4) ZERO="cd eq; equiv_add wr.rp_gold[3:2] 2'b00; cd .." ;;
esac
[ -s xwires.txt ] || SPLIT=""

cat > eq.ys <<EOF
read_slang $(tr '\n' ' ' < "$E/files.f") --top wb_dma_fw_core
hierarchy -top wb_dma_fw_core
proc; flatten; memory; opt_clean
$SPLIT
rename wb_dma_fw_core gold
design -stash gold
read_verilog $GL
proc; rename wb_dma_fw_core gate
$SPLIT
design -copy-from gold -as gold gold
equiv_make -blacklist blacklist.txt gold gate eq
hierarchy -top eq
$ZERO
async2sync
equiv_simple -seq 2
equiv_induct -seq 2
equiv_status -assert
EOF
timeout ${EQ_TIMEOUT:-570} yosys -l eq.log eq.ys > eq.out 2>&1
rc=$?
echo "$SHAPE equivalence: $(grep 'Of those cells' eq.log | tail -1 | sed 's/^ *//')"
[ $rc -eq 0 ] && echo "$SHAPE: PROVEN" || echo "$SHAPE: NOT PROVEN (rc=$rc, $OUT/eq.log)"
exit $rc
