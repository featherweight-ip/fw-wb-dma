# The reference: freecores/wb_dma

- Source: `packages/wb_dma` (fetched by ivpm, pinned in `ivpm.yaml`).
- Commit: `56126339e2cef66c8769c3f8516ba7222063e851` (2002-02-01, the
  last upstream change). Compiled in place from `rtl/verilog/wb_dma_*.v`
  (`src/ref/flow.yaml`, export `ref`); nothing is copied or edited.
- Author: Rudolf Usselmann (www.asics.ws).

## License

Every source file carries this notice (`wb_dma_top.v` lines 14-35). It
must stay on any copy, and any derivative work must carry it:

```
Copyright (C) 2000-2002 Rudolf Usselmann
                        www.asics.ws
                        rudi@asics.ws

This source file may be used and distributed without
restriction provided that this copyright statement is not
removed from the file and that any derivative work contains
the original copyright notice and the associated disclaimer.

    THIS SOFTWARE IS PROVIDED ``AS IS'' AND WITHOUT ANY
EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED
TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS
FOR A PARTICULAR PURPOSE. IN NO EVENT SHALL THE AUTHOR
OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT,
INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
(INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE
GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR
BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF
LIABILITY, WHETHER IN  CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT
OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
POSSIBILITY OF SUCH DAMAGE.
```

The ported bench in `tests/ref/` (`wb_dma_ref_tb.sv`,
`wb_dma_ref_tests.v`) is derived from upstream's `bench/verilog` and keeps
the same notice.

## Verilator

Checked with Verilator 5.055 (devel, v5.054-182). An image that compiles
`ref` passes:

| Flag | Why |
|---|---|
| `+1364-2001ext+v` | `.v` files are Verilog-2001: the core uses `int` as a port name |
| `--no-assert` | its `parallel_case`/`full_case` pragmas fire at time 0 |
| `timing: true` (`--timing`) | only for the bench: its models use `#1`/`#3` delays |

Verilator warns (CASEINCOMPLETE and width warnings, non-fatal); the
default `-Wno-fatal` from libhdlsim keeps them warnings.

Reset: `rst_i` is active **high** at `wb_dma_top`; the top inverts it
(`.rst(~rst_i)`) for the active-low sub-blocks.
