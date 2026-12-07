# Reference: freecores/wb_dma

<!-- Written from .claude/skills/fw-ip-onboard/templates/reference-record.md.
§0 and §1 filled. -->

## Source

| Item | Value |
|---|---|
| Repository | https://github.com/freecores/wb_dma.git (fetched by ivpm to `packages/wb_dma`) |
| Commit | `56126339e2cef66c8769c3f8516ba7222063e851` (2002-02-01, the last upstream change; no tags), pinned in ivpm.yaml |
| License | Usselmann notice, below: must stay on any copy, and any derivative work must carry it |
| Files used | `rtl/verilog/wb_dma_*.v` except `wb_dma_defines.v` (included), compiled in place: export `ref` in `src/ref/flow.yaml`; nothing copied or edited |
| Configuration | `rf_addr=4'hb`, `pri_sel=2'd1` (4 priorities), `ch_count=4`, `ch0_conf..ch3_conf=4'hf` (wb_dma-plan.md Decision 2) |

Author: Rudolf Usselmann (www.asics.ws). Every source file carries this
notice (`wb_dma_top.v` lines 14-35):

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

The ported bench in `tests/ref/` (`wb_dma_ref_tb.sv`, `wb_dma_ref_tests.v`)
is derived from upstream's `bench/verilog` and keeps the same notice.

Reset: `rst_i` is active **high** at `wb_dma_top`; the top inverts it
(`.rst(~rst_i)`) for the active-low sub-blocks.

## Tool flags

Verilator 5.055 (devel, v5.054-182-g4ab62c3ab).

| Tool | Flags | Why |
|---|---|---|
| Verilator | `+1364-2001ext+v` | `.v` files are Verilog-2001: the core uses `int` as a port name |
| Verilator | `--no-assert` | the core's `parallel_case`/`full_case` pragmas fire at time 0 |
| Verilator | `timing: true` (`--timing`) | bench images only: the models use `#1`/`#3` delays |

Verilator warns (CASEINCOMPLETE and width warnings; ~315 lines for the
bench image); libhdlsim's default `-Wno-fatal` keeps them warnings.

## Porting changes to the bench

Upstream `bench/verilog` at the pinned commit. `wb_mast_model.v`,
`wb_slv_model.v` and `wb_model_defines.v` are compiled in place, unchanged
(`ref-bench-models` in `tests/ref/flow.yaml`).

| File | Change | Why |
|---|---|---|
| `test_bench_top.v` -> `tests/ref/wb_dma_ref_tb.sv` | Module renamed `wb_dma_ref_tb`; the start-up block that ran every task in sequence replaced by a `+test=<name>` dispatch (`+quick=<n>` is the task's size; `all` runs upstream's list) | One run per task, so each is its own pass/fail in the flow |
| same | `finish_run`: `$finish` with `PASS: <test>` when `error_cnt == 0`, else `$fatal(1, "FAIL: ...")`; an unknown test counts as an error | Upstream only printed an error count and always `$finish`ed: never failed |
| same | Watchdog (5000 idle cycles) counts as an error and calls `finish_run` | Upstream's watchdog called `$finish`, which would pass |
| same | Hooks, off by default: `+define+WB_DMA_DUT=<module>` (pin-compatible DUT instead of `wb_dma_top`), `+define+WB_DMA_TB_VCD="<file>"` (dump the DUT), `+test=power` workload | Later phases run the same bench on the fw-hdl views and for power (§1.4) |
| `tests.v` -> `tests/ref/wb_dma_ref_tests.v` | In `hw_dma2`, `hw_dma3`, `hw_dma4`: local integers `m0..m3` renamed `mc0..mc3` | They shadow the master instances `m0`/`m1`; Verilator then rejects `m0.wb_wr1(...)` |
| new: `tests/ref/wb_dma_ref_measure.vh` | `measure` task: cycle counts per operation, each transfer checked | Timing baseline (§1.3; not upstream code) |

Not exercised, by decision (wb_dma-plan.md): SWPTR (Decision 4; upstream's
tests do not use it) and pass-through during an active DMA (Decision 5).
The `pt*` tests are pass-through with the engine idle, which stays in the
contract.

## Tests

`dfm run -j 8 ref-smoke` (in `smoke` and `tests`): upstream's "Quick
Regression Run" sizes. `dfm run -j 8 ref-full`: `quick=0`, upstream's "Long
Regression Run" (not run yet; hours).

| Test | Result | Notes |
|---|---|---|
| pt10_rd, pt01_wr, pt01_rd, pt10_wr | pass | pass-through, engine idle |
| sw_dma1 (quick=2), sw_dma2 (quick=2) | pass | |
| hw_dma1 (quick=1), hw_dma2 (quick=2) | pass | |
| arb_test1 | pass | |
| sw_ext_desc1 (quick=1) | pass | |
| hw_dma3 (quick=2), hw_dma4 (quick=2) | pass | slowest: ~130 s and ~180 s |
| measure | pass | figures in `tests/ref/README.md` |
| ref-reset | pass | §0 gate |
| unknown test (`+test=bogus`) | fails, rc=1 | negative check of the verdict |

## Coverage baseline

All 13 `ref-smoke` runs (Quick Regression sizes plus `measure`), Verilator
`--coverage` at level `full` (line, expr, toggle, fsm), merged:

```
direnv exec . dfm run -j 8 -D hdlsim.cov=full ref-cov
verilator_coverage --report summary,hier --levels 4 rundir/org.fwip.wb_dma.ref-cov/coverage.dat
```

Branch points are counted under `line` by this Verilator; `branch` reports
0/0.

| Scope | Line | Expr | Toggle | FSM state |
|---|---|---|---|---|
| Whole bench | 48.2% (3345/6943) | 66.0% (5952/9013) | 26.4% (31294/118480) | 0.4% (1/253) |
| DUT `wb_dma_top` (u0) | 44.8% (2803/6262) | 66.2% (5849/8833) | 25.5% (29431/115600) | 0.4% (1/253) |
| Register file (u0.u0) | 54.5% (2545/4670) | 65.0% (4774/7347) | 25.3% (18009/71306) | |
| Channel regs ch0-ch1 (u0.u0.u0-u1) | 84.5% (120/142 each) | 67.7% | ~50% | |
| Channel regs ch2-ch3 | 82.4% (117/142 each) | | | |
| Channel regs ch4-ch30 (disabled) | 45.1-58.5% | | | |
| Channel select / priority (u0.u1) | 11.2% (168/1496) | | | |
| DMA engine (u0.u2) | 92.9% (78/84) | | | |

Notes:
- The configuration has 4 channels, but `wb_dma_top` still elaborates
  register and priority logic for all 31; the disabled 27 pull the DUT
  totals down. The like-for-like figure for the new IP is the enabled
  channels (82-85% line) and the engine (93% line).
- Functional coverage: none. The upstream bench has no covergroups or
  cover properties; the functional baseline is the list of bench tasks
  above.
- Not in `smoke`: coverage slows the runs; `ref-cov` is run by hand.

### With the new suite (I0 gate)

`ref-smoke` plus `ref-full2` (62 runs, each new test plain and with waits),
same coverage level, merged:

```
direnv exec . dfm run -j 2 -D hdlsim.cov=full ref-cov2     (~8.5 min)
verilator_coverage --report summary,hier --levels 4 rundir/org.fwip.wb_dma.ref-cov2/coverage.dat
```

| Scope | Line | Expr | Toggle |
|---|---|---|---|
| Whole bench | 50.0% (3726/7458) | 68.0% (6415/9433) | 32.8% (40402/123148) |
| DUT `wb_dma_top` (u0) | 43.9% (2746/6262) | 68.0% (6009/8833) | 30.1% (34768/115600) |
| Register file (u0.u0) | 53.1% (2482/4670) | 67.0% | 29.6% |
| Channel regs ch0-ch1 | 87.3% (124/142 each) | 70.5-70.9% | 81.3% |
| Channel regs ch2-ch3 | 83.8% (119/142 each) | 68.2-68.6% | 80.4-80.5% |
| Channel regs ch4-ch30 (absent) | 45.1% (64/142 each) | | |
| Channel select / priority (u0.u1) | 11.2% (168/1496) | 67.5% | 18.3% |
| DMA engine (u0.u2) | 100.0% (84/84) | 99.6% (237/238) | 75.4% |

Whole-bench line, expr and toggle are all above the baseline. The DUT line
total is 0.9 points lower only because the bench now builds ch4-7 absent
(the measured 4-channel configuration, test `reg_absent_ch`); upstream's
bench, and the baseline above, had them present (83/142 lines each, now 64).
Every enabled block went up.

## Timing measurements

`+test=measure`; conditions in `tests/ref/README.md` "Reference
measurements" (zero-wait memories, channel 0, IF0 to IF0).

| Metric | Value | Conditions |
|---|---|---|
| Cycles per word, software DMA | 2 | 257 words; (518 - 6) / 256 |
| Start latency | 2 cycles | end of the CSR write that enables ch0 to the first master `cyc` |
| Completion latency | 3 cycles | last master ack to `inta_o` |
| Chunk turnaround | 4 cycles per extra chunk | 256 words |
| Descriptor fetch | 6 cycles, 4 bus cycles | one descriptor, EOL |
| Register access latency | 3 edges | wb0 slave, read and write |

Not measured: hardware-handshake (`dma_req_i` to first cycle) latency; the
plan's comparisons use software DMA.

## PPA baseline

| Row | Flow | Clock target | Area | Fmax / slack | Power | Notes |
|---|---|---|---|---|---|---|
| ref | sky130hd tier A: ORFS synth + OpenSTA, unplaced | 10 ns | 91 106 um2, 8 884 cells, 1 987 FF | 16.27 ns with full SDC (WNS -6.27 ns); reg-to-reg 5.49 ns | — | `dfm run sky130-ref-report` (~25 s) |
| ref | sky130hd tier B: ORFS to Finish, 40% util, STA with SPEF | 5.5 ns | 101 043 um2, 9 409 cells, 1 987 FF; die 229 676 um2 | met, WNS +0.31 ns; achieved 5.19 ns (193 MHz) | 30.2 mW (seq 14.4 / comb 1.3 / clock 14.5) | `dfm run -j 2 sky130-ref-pnr` (~20 min on 2 cores; detailed route ~17 min) |

Conditions: the wrapper `syn/wb_dma_syn_ref.sv` (bench parameters: rf_addr
4'hb, pri_sel 1, 4 channels, conf 4'hf); corner tt_025C_1v80; one SDC
(`syn/constraint.sdc`: period = clock target, 20% I/O delays on a virtual
clock). The reference is read through yosys `read_slang` with
`--ignore-timing` (drops its `#1` register delays) and a
`begin_keywords "1364-2001"` shim (port named `int`), flattened, then fed to
ORFS (`syn/slang_flat.py`). Tier A's full-SDC period is the unbuffered
`rst_i` fanout; tier B's repair buffers it, which is why the routed design
meets 5.5 ns.

Power is OpenSTA's default input activity (no workload VCD; 33 580 pins
unannotated), so it is a rough figure, not a workload power. The earlier
attempt's workload power (gate-level `+test=power` VCD) at 5.5 ns was
29.2 mW. A workload-annotated row needs a gate-level simulation of the
routed netlist; left for §9 (PPA).

Results: `rundir/org.fwip.wb_dma.sky130-ref-report/qor.json`,
`rundir/org.fwip.wb_dma.sky130-ref-p5500-report/qor.json`,
`rundir/org.fwip.wb_dma.sky130-ref-p5500-power/power.json`.
