"""SlangFlat: one flat Verilog file from a row's sources, for orfs.Synth
(sky130 flow, syn/flow.yaml). ORFS's default reader (read_verilog -sv) rejects
the reference: wb_dma_ch_rf.v and wb_dma_rf.v have a port named `int`, a
SystemVerilog keyword. So each row is read once with yosys's read_slang, each
verilogSource file through a shim in the rundir that wraps it in
`begin_keywords "1364-2001"`, then `proc; bwmuxmap; flatten` (bwmuxmap: the fw
core's bit-wise muxes, which write_verilog leaves as $bwmux cells) and written out with
write_verilog, which ORFS reads as usual. --ignore-timing drops the
reference's `#1` delays on its registers. Input: verilogSource and
systemVerilogSource FileSets, in order; their incdirs and defines are passed
on. Output: verilogSource `<top>.v`.
"""
import os

from dv_flow.mgr import FileSet, SeverityE, TaskDataResult, TaskMarker


async def SlangFlat(ctxt, input):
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
    top = input.params.top
    out = "%s.v" % top
    slang = ["read_slang", "-D", "SYNTHESIS", "--ignore-timing",
             "--top", top] + ["-I%s" % d for d in incs] + \
        ["-D%s" % d for d in defs] + files
    script = "%s; hierarchy -top %s; proc; bwmuxmap; flatten; opt_clean; " \
        "write_verilog -noattr %s" % (
            " ".join(slang), top, os.path.join(input.rundir, out))
    status = await ctxt.exec(["yosys", "-q", "-p", script],
                             logfile="slang_flat.log")
    if status:
        return TaskDataResult(status=status, changed=False, output=[], markers=[
            TaskMarker(msg="yosys read_slang failed: see slang_flat.log",
                       severity=SeverityE.Error)])
    return TaskDataResult(status=0, changed=True, output=[
        FileSet(src=input.name, filetype="verilogSource",
                basedir=input.rundir, files=[out])])
