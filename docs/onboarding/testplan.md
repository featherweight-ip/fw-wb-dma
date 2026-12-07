# wb_dma verification strategy, test plan and increment plan

Inputs: [behavior-inventory.md](behavior-inventory.md) (B01-B41, D01-D22),
[equivalence-contract.md](equivalence-contract.md) (relations E1/E4, completion points C1-C7,
ordering O1-O8, programs outside the contract), [hw-architecture.md](hw-architecture.md),
[sw-model-architecture.md](sw-model-architecture.md), wb_dma-plan.md decisions 2, 8-14,
src/ref/UPSTREAM.md "Coverage baseline" and "Timing measurements".

Nothing in this document has been run yet except the §1 reference tests named in the
"Existing" column. Commands for later phases are plans, not checked commands.

## Summary

- **Reference first.** Every fixture, checker, test and PSS scenario runs on the reference
  (`src/ref`, on the same kit targets) and passes there before it is used on the new design.
  A test that fails on the reference is either a bench bug or a new D entry for the owner.
- **One bench, three designs.** The same tests and fixtures drive the reference RTL, the new RTL
  (each shape), and the software model (rt-sv, stage 1). The scoreboard compares engine traffic
  by memory image (E4) under O1-O8, and slaves, pass-through, handshake and interrupts by exact
  operation order (E1).
- **Checkers are checked**: each checker is shown to fail on an injected bug before it counts.
- **Coverage**: the suite on the reference reaches at least the §1 baseline; the new RTL gets
  per-block targets; functional coverage is the B-row table below.
- **Increments**: registers and slaves first, then a single-channel engine, then the remaining
  engine features, then overlap, then the model, then shapes and PPA. Each has its own gate.

## Verification strategy

### Bench structure (SV, fw-hdl components, decision 12 collateral)

| Part | Role | Built in | Contract rows |
|---|---|---|---|
| WB0/WB1 slave initiators (kit `fw-proto-wb`) | host CPU: register access, pass-through traffic | kit | E1, C1 |
| WB0/WB1 memory targets (kit target + injection) | memory and peripheral FIFO ranges; per-access wait states, `err` by address range or access count, non-memory range mode | §6 | E4, O3, B03, B21, B24 |
| Handshake driver/monitor per channel | `dma_req`/`ack`/`nd`/`rest`, pulses only in the allowed window (between `ack` and the next `req`) | §6 | E1, C2, O2, B04-B11 |
| Interrupt monitor | records `inta_o`/`intb_o` rise/fall relative to completion points | §6 | E1, O1, C4, C5 |
| `wb_proto_checker` on all four ports | protocol rules | kit | all WB |
| Scoreboard | memory image at C3/C4/C5/C7; register reads at C1/C4/C5/C6; O1-O8 checks on the master trace; evidence ledger | §6 | E4, O1-O8 |
| Timing monitor | the metrics of contract "Timing metrics", measured on the reference and the new design under the same targets (decision 12); reported, not compared | §6 (extends tests/ref/wb_dma_ref_measure.vh) | — |

Fixture rule semantics are those of sw-model-architecture.md "Fixtures": a reaction triggered by
access *k* acts on access *k+1*, except address-range `err`; `nd`/`rest` act at the next chunk
boundary; delays count word accesses, not cycles. Tests written this way give the same result on
the reference, the new RTL and the model.

**Stall and backpressure.** Every test runs at least twice: zero extra waits and random waits
0-15 per access on both memory targets (B03 range). The new design additionally runs with random
stalls injected on its internal elastic edges (hw-architecture.md "Function and timing: the
edges") through the stall knob of each edge. A test's result must not change; only the timing
report does.

**Evidence ledger.** The scoreboard records, per test, which contract rows and which B rows were
exercised (eg "C2 seen with chunk interrupt enabled", "O5 checked after err on a write"). A test
passes only if its declared rows appear in the ledger, so a test that silently skips its
condition fails.

### Assertions (SVA, on the new RTL and, where the signals exist, on the reference)

| Property | Contract | Where |
|---|---|---|
| Done/err source and `inta_o`/`intb_o` rise only after the last write ack of the transfer (chunk, for chunk interrupt) | O1 | engine/regs boundary |
| `dma_ack_o[n]` pulses once per chunk, after the chunk's last write ack | O2 | engine |
| Within a channel, a write never precedes the read of the same word | O4 | engine `buf` |
| After ERR is visible, no new master access starts for that transfer | O5 | engine |
| WB protocol on all four ports | — | kit `wb_proto_checker` |

O3, O6, O7 and O8 are checked by the scoreboard (they need the trace or the reference's value
set), not by SVA.

### Formal (scope from the contract "Techniques")

- Register file against the RDL (docs/regs/*.rdl): reset values, access types, clear-on-read
  (B19, B28, B29, B34).
- O1, O2, O4 as above, proved with sby on the engine with an abstract memory, bounded depth.
- eqy sequential equivalence of the register file/slave (L1) against the reference at the `ref`
  shape, if the state mapping is close enough; otherwise dropped with a note.

### Checking the checkers

pssunit/pssc are not installed (env.md), so mutation testing uses hand-made mutants: a `define`
per mutant in a copy of the reference and in the new RTL (eg "DONE set one cycle before the last
ack", "chunk counter off by one", "INC_DST ignored", "ERR not cleared on read"). The gate for each
checker is: at least one mutant it alone catches. List kept in tests/mutants/README.md (§6).

### Gate-level simulation

The `ref-smoke` set plus one test per engine feature runs on the yosys netlist of each shape that
is characterized in §11 (no SDF timing; functional only).

## Test plan

### Where scenarios run from

| Source | Used for | Stage |
|---|---|---|
| SV tests (tasks in the bench) | all B rows; the existing upstream tasks reused as-is on the reference | §6 on, all designs |
| PSS scenarios (actions `copy`, `copy_list`, `hw_chunk_request`, `inject_bus_error`, `stop`, `pause`; peripheral and memory as shared resources) | random multi-channel mixes: arbitration, overlap, interrupt masks, descriptor chains | §7 on the reference; §8 on new RTL; §10 on the model. Needs pssc (not installed; see Open items) |
| C software (driver calls through the control API) | decision-8 uses: memory copy, event signalling, HW-triggered transfers | stage 2 of the model (ISS); deferred with the SW-model back end (decision 14) |

### Scenario table, traced to the behavior inventory

"Existing" = upstream task in tests/ref/wb_dma_ref_tests.v (passes on the reference in §1).
"New" tests are written in §6 and pass on the reference first. Fixture reactions name what the
fixture must do.

| B | Behavior (short) | Test(s) | Fixture reactions | Contract rows |
|---|---|---|---|---|
| B01 | Register write/read on WB0 slave | existing: all; new `reg_rw_all` (every register, reset value, write/readback) | — | E1, C1 |
| B02 | SW transfer, 4 IF directions, size/chunk sweeps | existing `sw_dma1`, `sw_dma2`; new `sw_copy_rand` | waits 0-15 | E4, C4, O4 |
| B03 | Slave wait states 0-15 | existing `sw_dma2`, `pt*`, `hw_dma*`; every new test runs at random waits | waits by access count | E4 |
| B04 | HW handshake, one chunk per req, ack pulse | existing `hw_dma1`, `hw_dma2` | peripheral: raise req, drop after ack | E1, C2, O2 |
| B05 | ARS with handshake | existing `hw_dma1` | peripheral re-arms | C2, C4 |
| B06 | ARS in software mode, no DONE | new `sw_ars` | — | C2, C4 (absence), D13 |
| B07 | Linked list, SW mode, EOL | existing `sw_ext_desc1`; new `desc_chain_rand` | — | C3, C4, O6 |
| B08 | Linked list, HW mode, 4 channels | existing `hw_dma2` | peripheral per channel | C2, C3, O6, O8 |
| B09 | `nd` with req: early end + SZ_WB write-back | existing `hw_dma3` | peripheral: `nd` at ack count N | C3, O6, D14 |
| B10 | `nd` without req: pointer invalidated | new `hw_nd_noreq` | peripheral: `nd` pulse with req low, before and after EOL | C4, B29 readback |
| B11 | `rest` with REST_EN: redo descriptor | existing `hw_dma4` | peripheral: `rest` at ack count N | C3 |
| B12 | Priority, 4 levels, RR within a level | existing `arb_test1`; PSS mix | 4 channels armed | O8 |
| B13 | Re-arbitration at each chunk boundary | existing `arb_test1`, `hw_dma2`; new `arb_chunk` | — | O8, C2 |
| B14 | Done interrupt, INTA | existing: most | interrupt monitor | C4, O1, E1 |
| B15 | INTB, INT_MSK_B | existing `sw_dma2`; new `int_masks` | — | C4, E1 |
| B16 | Chunk-done interrupt (CSR[17]) | new `int_chunk` | — | C2, O1 |
| B17 | Error interrupt (CSR[19]) | new `err_bus_*`, `stop_busy` (with B20/B21) | — | C5, O1 |
| B18 | INT_SRC = mask & sources | new `int_masks` (partial masks) | — | C1, E1 |
| B19 | CSR read clears ERR and sources | existing (done source); new `err_clear` | memory: err | C1, C5, D08 |
| B20 | STOP aborts busy channel, counters written back | new `stop_busy` | memory: delay so STOP lands mid-transfer (access count) | C5, O5, D12 |
| B21 | Bus `err_i` aborts, ERR on served channel | new `err_bus_rd_if0/if1`, `err_bus_wr_if0/if1` | memory: err on address range | C5, O5 |
| B22 | Channel with ERR does not start until CSR read | new `err_reenable` (reads CSR before re-enabling; D16 program excluded) | memory: err | C5, C4 |
| B23 | PAUSE at chunk boundary, readback, resume | new `pause_resume` | — | C6, O7 |
| B24 | Non-incrementing src/dst | new `fifo_periph` | memory: non-memory FIFO range | O3, E4 |
| B25 | Address mask circular buffers | new `am_wrap` | — | E4 |
| B26 | Descriptor load updates CSR[4:1] | new `desc_csr_read` | — | C1, C3, O7, D15 |
| B27 | Progress write-back (SZ, A0/A1) | new `progress_rb` (reads between chunks and at end) | — | C1, C2, O7 |
| B28 | CSR write sets DONE = !EN | existing (indirect); covered by `reg_rw_all` | — | C1 |
| B29 | DESC readback, `ptr_valid` | new `desc_rb` | — | C1, D05 |
| B30 | Channels 4-30 read 0, ignore writes | new `reg_absent_ch` | — | C1, E1 |
| B31 | WB1 slave register range: ack, drop, read 0 | new `wb1_reg_range` | — | E1, D18 |
| B32 | Pass-through WB0↔WB1, engine idle | existing `pt10_rd`, `pt01_rd`, `pt10_wr`, `pt01_wr` | — | E1, C7 |
| B33 | `rty_i` forwarded in pass-through | new `pt_rty` (rty only on pass-through; engine rty is excluded, D10) | memory: rty on pass-through range | E1 |
| B34 | Reset values (global CSR, INT_MSK, AM) | existing `ref-reset` (idle only); new `reg_rw_all` reset pass | — | C1, D06 |
| B35-B41 | Excluded (D19, D07, D20, D21, D12, D02, D22) | none; generators and PSS constraints keep out of them (contract "Programs outside the contract") | — | — |

Scenario coverage (functional, sampled by the scoreboard): IF direction × size class (1, chunk-1,
chunk, chunk+1, 256+) × chunk size; MODE × ARS × USE_ED; per-channel priority × number of
channels requesting at a boundary; each interrupt source × mask A/B; err on read/write × IF;
waits 0 / 1-3 / 4-15. Done when every bin is hit on the reference and on each new-RTL shape.

### Coverage targets

| Measure | Target | Baseline |
|---|---|---|
| Reference, whole bench, new suite (`ref-cov` style run) | ≥ §1: line 48.2 %, expr 66.0 %, toggle 26.4 % | src/ref/UPSTREAM.md "Coverage baseline" |
| Reference engine (u0.u2) line | ≥ 92.9 % | same |
| New RTL, per block (regs, slave, arb, engine) line/expr | ≥ 95 % line, ≥ 85 % expr at `ref`, each exclusion justified (proposed) | — |
| New parameter space | each shape in hw-architecture.md "Shapes" runs the smoke set + scenario coverage at its channel/level count | — |
| B rows | every non-excluded B row has a passing test on the reference, the new RTL (`ref` shape) and the model | table above |

The §1 reference numbers are low mostly because disabled channels 4-30 and the 31-way priority
logic are compiled in; the per-block new-RTL targets are what show the suite's strength.

### Completion evidence

A release candidate is complete when: all B rows pass on reference, new RTL (every shape) and
model; the evidence ledger shows each contract row checked at least once per shape; coverage
meets the table; each checker has a caught mutant; SVA/formal results are recorded; timing
metrics of the new design and the re-measured reference are reported side by side.

## Increment plan

Each increment ends at a gate; the next does not start until it passes. Shape is `ref` unless
named. Gate commands are added to the `smoke`/`full` dfm sets when the increment is built.

| # | Increment | Gate |
|---|---|---|
| I0 | Bench on the reference: §6 fixtures, scoreboard, SVA hooks; all new SV tests (table above) pass on the reference; mutants caught | `dfm run smoke` + new `ref-full2` set; reference coverage ≥ §1 |
| I1 | Pin-compatible shell: new top with the reference's ports, pass-through only (`wbs` → master pins), engine stubbed idle | B32, B33 on new RTL; E1 on pass-through |
| I2 | Register file + WB0/WB1 slaves (hand-written from RDL, decision 14 debt), interrupt outputs from register state | B01, B15 (masks), B18, B19 (sources), B28-B31, B34; formal register checks |
| I3 | Engine, `single` mode, one channel, software mode, IF0/IF1 both directions; **check the 3 P6 lowering guesses** (hw-architecture.md "Engine inside": two ports to two instances of one callee; two processes on one port through a per-IF mux; pass-through sharing the master pins) | B02, B03, B14, B24, B25, B27; O1, O4 SVA; P6 guesses answered in the doc |
| I4 | Arbiter (package function, decision 14 debt) + multi-channel, chunking, chunk interrupt, pause | B12, B13, B16, B23; O8 |
| I5 | Handshake: req/ack, ARS, `nd`, `rest` | B04-B06, B09-B11; O2 |
| I6 | Descriptors: fetch, EOL, SZ_WB write-back, CSR update | B07, B08, B26, B29; O6 |
| I7 | Errors and stop: bus err, STOP, ERR blocking | B17, B19 (ERR), B20-B22; O5 |
| I8 | `overlap` engine mode (`overlap4`, `fast`) | full suite on both shapes; stall injection on all edges; O3/O4 under reordering |
| I9 | Lowering and RTL equivalence (§9): every shape lowers; gate-level sim; eqy on L1 where it applies | lowered RTL passes the smoke set; netlist sim passes |
| I10 | Software model on rt-sv (§10, stage 1): same source, ports bound to `host_mem`; lockstep at C1-C7 | full B table on the model; lockstep compare clean against new RTL |
| I11 | Shapes and PPA (§11): `small`, `max`, `ch8l8` pass the smoke set; sky130hd tier A for all, tier B for `ref`/`fast` | qor per shape against the reference baseline |

I3 is the first point where P6 is used for a real design; if any of the three guesses fails, the
fallback in hw-architecture.md (put/get records at the mux only) is taken there and recorded.

## Open items

- PSS scenarios need pssc, which is not installed (env.md); until it is, the PSS rows run as SV
  random tests with the same actions as tasks. To raise at §7.
- C-software scenarios wait for the model's stage 2 (ISS + control window), deferred with the
  back end (decision 14).
- New-RTL per-block coverage targets (95 % line / 85 % expr) are a proposal for the design
  review.
- HW handshake latency (`dma_req_i` → first CYC) is not measured on the reference yet; added to
  the timing monitor in I0.
