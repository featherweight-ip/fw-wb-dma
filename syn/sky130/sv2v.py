"""Sv2v: one Verilog-2005 file from a row's SystemVerilog sources, for
orfs.Synth (sky130 flow, syn/sky130/flow.yaml). yosys's own reader rejects
package imports in module headers, so every row goes through sv2v the same
way. (yosys's built-in read_slang also accepts them: set SYNTH_HDL_FRONTEND=slang
and feed the SV directly; sv2v is kept so all rows share one front-end.) Input: verilogSource and
systemVerilogSource FileSets, in order; their incdirs and defines are passed
on (fw-wb-dma: the reference `include`s wb_dma_defines.v). sv2v parses
everything as SystemVerilog; the reference is Verilog-2001 and has a port
named `int`, so each verilogSource file is read through a shim in the rundir
that wraps its `include in `begin_keywords "1364-2001". Output: verilogSource
`<top>.v`.
"""
import os

from dv_flow.mgr import FileSet, SeverityE, TaskDataResult, TaskMarker


async def Sv2v(ctxt, input):
    files, incs, defs = [], [], []
    for fs in input.inputs:
        if fs.type == "std.FileSet" and fs.filetype in ("verilogSource",
                                                         "systemVerilogSource"):
            for f in fs.files:
                f = os.path.join(fs.basedir, f)
                if fs.filetype == "verilogSource":
                    shim = os.path.join(input.rundir, "kw%d_%s" % (
                        len(files), os.path.basename(f)))
                    with open(shim, "w") as fp:
                        fp.write('`begin_keywords "1364-2001"\n'
                                 '`include "%s"\n`end_keywords\n' % f)
                    f = shim
                files.append(f)
            for d in fs.incdirs:
                d = os.path.join(fs.basedir, d)
                if d not in incs:
                    incs.append(d)
            defs += [d for d in fs.defines if d not in defs]
    out = "%s.v" % input.params.top
    cmd = ["sv2v", "--top=%s" % input.params.top,
           "-w", os.path.join(input.rundir, out)] + \
        ["-I%s" % d for d in incs] + ["-D%s" % d for d in defs] + files
    status = await ctxt.exec(cmd, logfile="sv2v.log")
    if status:
        return TaskDataResult(status=status, changed=False, output=[], markers=[
            TaskMarker(msg="sv2v failed: see sv2v.log", severity=SeverityE.Error)])
    return TaskDataResult(status=0, changed=True, output=[
        FileSet(src=input.name, filetype="verilogSource",
                basedir=input.rundir, files=[out])])
