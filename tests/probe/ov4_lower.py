"""Lower a wb_dma_fw_pkg top: python tests/probe/ov4_lower.py <top class> <outdir>"""
import sys
from pathlib import Path
from fw.hdl.fe.sv import elaborate
from fw.hdl.fe.sv.emit import emit_sv
R = Path(__file__).resolve().parents[2]
top, out = sys.argv[1], Path(sys.argv[2]).resolve()
r = elaborate([str(R / "src/fw/wb_dma_fw_pkg.sv")], top=f"wb_dma_fw_pkg::{top}",
              incdirs=[str(R / "packages/fw-proto-wb/src")], lower=True)
if not r.ok:
    sys.exit("elaborate error: " + " | ".join(map(str, r.diags))[:3000])
ctxt, ir = r.to_ir(lower_run=True)
emit_sv(ctxt, ir, out, top_module="wb_dma_fw_core")
print("lowered:", sorted(p.name for p in out.glob("*.sv")))
