"""Probe: does fw-hdl-fe-sv lower the kit's Wishbone transactors, and an
engine whose run() calls one through a port? Prints one line per top:
``<top>: lowered (<files>)`` or ``<top>: <stage> error: <message>``.

    direnv exec . packages/python/bin/python tests/probe/wb_lower_probe.py <outdir>
"""
import sys
import traceback
from pathlib import Path

from fw.hdl.fe.sv import elaborate
from fw.hdl.fe.sv.emit import emit_sv

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
WB = ROOT / "packages" / "fw-proto-wb" / "src"


def probe(top, out):
    try:
        r = elaborate([str(HERE / "wb_lower_probe_pkg.sv")], top=f"wb_lower_probe_pkg::{top}",
                      incdirs=[str(WB)], lower=True)
    except Exception as e:
        return f"elaborate error: {type(e).__name__}: {e}"
    if not r.ok:
        return "elaborate error: " + " | ".join(map(str, r.diags))[:1500]
    try:
        ctxt, ir_top = r.to_ir(lower_run=True)
    except Exception as e:
        return f"to_ir error: {type(e).__name__}: {e}"
    try:
        emit_sv(ctxt, ir_top, out / top, top_module=f"{top}_dut")
    except Exception as e:
        traceback.print_exc(file=sys.stderr)
        return f"emit error: {type(e).__name__}: {e}"
    return "lowered (" + ", ".join(sorted(p.name for p in (out / top).glob("*.sv"))) + ")"


def main():
    out = Path(sys.argv[1] if len(sys.argv) > 1 else "probe-out").resolve()
    out.mkdir(parents=True, exist_ok=True)
    for top in ("init_top", "tgt_top", "eng_top", "wa_top"):
        print(f"{top}: {probe(top, out)}", flush=True)


if __name__ == "__main__":
    main()
