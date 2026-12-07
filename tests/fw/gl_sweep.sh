#!/bin/bash
# Gate-level check of one fw shape (I9): synthesize its generated core
# (wb_dma_fw_core, from the shape's fw-*-emit rundir) to yosys generic gates,
# build the shape's bench image with that netlist in place of the generated
# RTL (the wb_dma_fw.v shell stays RTL), and run ov4_sweep.sh on it.
# -nofsm keeps state encodings, so gl_equiv.sh can match the netlist's
# registers to the RTL's (FSM recoding of eng.st/wr.st left it unprovable).
#   tests/fw/gl_sweep.sh [single|ov4|fast] [outdir]
# Needs `dfm run fw-<shape>-bench-img` (single: fw-bench-img) done first, for
# its emit output and build.f. Run under direnv (yosys, verilator on PATH).
# Outputs in outdir (default logs/gl-<shape>): wb_dma_fw_core_gl.v, yosys.log,
# obj_dir/simv, sweep/ (one log per run), sweep.txt; exit 1 if any run failed.
R=$(cd "$(dirname "$0")/../.." && pwd)
SHAPE=${1:-single}
case $SHAPE in
    single) EMIT=fw-emit; IMG=fw-bench-img ;;
    ov4)    EMIT=fw-ov4-emit; IMG=fw-ov4-bench-img ;;
    fast)   EMIT=fw-fast-emit; IMG=fw-fast-bench-img ;;
    *) echo "unknown shape $SHAPE"; exit 2 ;;
esac
OUT=$(realpath -m "${2:-$R/logs/gl-$SHAPE}")
E=$R/rundir/org.fwip.wb_dma.$EMIT
B=$R/rundir/org.fwip.wb_dma.$IMG/build.f
mkdir -p "$OUT"
cd "$OUT" || exit 2

yosys -q -l yosys.log -p "read_slang $(tr '\n' ' ' < "$E/files.f") \
    --top wb_dma_fw_core; hierarchy -top wb_dma_fw_core; \
    synth -flatten -nofsm -top wb_dma_fw_core; opt_clean; stat; \
    write_verilog -noattr $OUT/wb_dma_fw_core_gl.v" > yosys.out 2>&1 \
    || { echo "yosys failed: $OUT/yosys.out"; exit 2; }

# the image's compile args, emit files replaced by the netlist
sed -n '/^# make/q;p' "$B" | grep -v "/org.fwip.wb_dma.$EMIT/" \
    | sed "s#^\(.*/src/fw/wb_dma_fw.v\)\$#$OUT/wb_dma_fw_core_gl.v\n\1#" > build.f
rm -rf obj_dir
verilator -f build.f --Mdir obj_dir > verilator.log 2>&1 \
    && make -C obj_dir -f Vwb_dma_ref_tb.mk -j 2 > make.log 2>&1 \
    || { echo "build failed: $OUT/verilator.log, make.log"; exit 2; }

"$R/tests/fw/ov4_sweep.sh" "$OUT/obj_dir/simv" "$OUT/sweep" > sweep.txt
rc=$?
echo "$SHAPE gate-level: $(grep -c ^PASS sweep.txt) pass, $(grep -c ^FAIL sweep.txt) fail"
grep ^FAIL sweep.txt
exit $rc
