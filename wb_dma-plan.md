# fw-wb_dma onboarding plan

The single place that says where the onboarding of freecores/wb_dma stands.
The first read of the reference is in
[docs/onboarding/intake-analysis.md](docs/onboarding/intake-analysis.md).
The earlier attempt (W0-W7) is kept on branch `origin/backup` (0982f1d) for
reference. `main` restarted from an empty tree on 2026-12-05.

## Scope

| Item | Value |
|---|---|
| Reference | https://github.com/freecores/wb_dma, commit `56126339e2cef66c8769c3f8516ba7222063e851` (2002-02-01, last upstream change; no tags). License: OpenCores BSD-style per-file notice, (C) 2000-2002 Rudolf Usselmann. Derived files keep the copyright line and the AS-IS disclaimer. |
| Configuration(s) to match | Measured point `rf_addr`=4'hb, `pri_sel`=1 (4 levels), `ch_count`=4, ch0-3 conf=4'hf. Stretch points: 31 ch / `pri_sel`=2, 8 ch / `pri_sel`=2, minimal (defaults). See intake-analysis §7. SWPTR and pass-through during an active DMA are out of scope (decisions 4, 5). |
| Lift level | L2 for the engine (`wb_dma_de`); L1 for the register file and Wishbone interfaces. |
| PPA goals | sky130hd (ORFS) only. Points to reach: *to decide by §11*. |
| Software-model goal | Functional: memory-to-memory copy (SW mode), event signaling (channel interrupts via INTA/INTB, done/err status), and triggering hardware-handshake transfers (`dma_req`/`ack`, `nd`, `rest`). |
| Owner | Matthew Ballance |

## Status

| § | Phase | Status | Gate / checkpoint evidence |
|---|---|---|---|
| 0 | Intake and scoping | **gate passed** (2026-12-06) | `direnv exec . dfm run smoke`: 1/1 passed (`ref-reset`, `[tb] PASS`); log `dfm-smoke.log` |
| 1 | Reference bring-up and baseline | done (2026-12-06; no gate) | `dfm run -j 8 smoke`: 14/14 passed (`ref-reset` + 13 `ref-smoke` runs, each `PASS: <test>`); log `dfm-smoke.log` |
| 2 | Characterize the IP | done (2026-12-06; no gate) | no gate; ends at the checkpoint after §3 |
| 3 | Equivalence contract | signed off (2026-12-06) | [docs/onboarding/equivalence-contract.md](docs/onboarding/equivalence-contract.md) |
| — | Checkpoint: characterization and contract | **signed off** (2026-12-06) | decisions 9-13 |
| 4 | Construct assessment | signed off (2026-12-06) | [docs/onboarding/construct-assessment.md](docs/onboarding/construct-assessment.md) |
| — | Checkpoint: construct assessment | **signed off** (2026-12-06) | decision 14 |
| 5 | Design | signed off (2026-12-06) | [docs/onboarding/hw-architecture.md](docs/onboarding/hw-architecture.md) (5.1), [sw-model-architecture.md](docs/onboarding/sw-model-architecture.md) (5.2), [testplan.md](docs/onboarding/testplan.md) (5.3) |
| — | Checkpoint: design review | **signed off** (2026-12-06) | decision 15 |
| 6 | Shared collateral | not started | |
| 7 | PSS model on the reference | not started | |
| 8 | Implementation and verification | not started | |
| 9 | Lowering and RTL equivalence | not started | |
| 10 | Software model and assembly | not started | |
| 11 | Design characterization (PPA) | not started | |
| 12 | Release and hand-off | not started | |
| 13 | Retrospective | not started | |

### §0 progress (2026-12-06)

- `ivpm.yaml` (seed: use = fw-hdl; dev adds agent-skills-fw-ip from PyPI,
  the reference pinned, dv-flow mgr/libproject/libhdlsim/libhdltest/
  libhdllint, verilator), `.envrc`, and `.gitignore` (adds anchored
  `/packages`).
- `ivpm update -d dev`: ok (`ivpm-update.log`). `direnv allow` done.
- Checks: `.claude/skills/fw-ip-onboard/SKILL.md` is linked (agent-skills-fw-ip
  0.1.0, identical to the local checkout `agent-skills-fw-ip/`);
  `verilator --version` gives 5.055 devel; `dfm --help` runs;
  `packages/wb_dma` is at `56126339`.
- Intake analysis written.

- Intake decisions made (2026-12-06, table below).
- `ivpm.yaml` grown to the full set: use adds fw-proto-wb (dep-set use); dev
  adds dv-flow-libsynth, dv-flow-liborfs, openroad-pdk-sky130 and yosys
  (sky130 only, no nextpnr). `ivpm update -d dev`: ok (`ivpm-update.log`).
- `flow.yaml` (`org.fwip.wb_dma` on `project.dv.uvm`; imports hdlsim,
  hdllint), `src/ref/flow.yaml` (export `ref`: `packages/wb_dma/rtl/verilog`
  in place, `wb_dma_defines.v` as include) and `tests/ref/flow.yaml` with
  `ref-reset` (`wb_dma_ref_reset_tb.sv`: wb_dma_top, 4 channels, all
  `ch*_conf=4'hf`, idle for 100 cycles after reset; Verilator compargs
  `+1364-2001ext+v --no-assert`). `smoke` and `tests` need `ref-reset`.
- **Gate:** `direnv exec . dfm run smoke` passes (1/1; sim prints
  `[tb] PASS`). Negative check: forcing an error in the bench makes the run
  fail (rc=1), so the case can fail.
- Imports for fw-hdl, fw.proto.wb, synth and orfs are added when §1/§8/§11
  first use them.

### §1 progress (2026-12-06)

- Upstream bench ported to Verilator (`tests/ref/wb_dma_ref_tb.sv`,
  `wb_dma_ref_tests.v`, `wb_dma_ref_measure.vh`; models compiled in place):
  one run per task via `+test=`, `$fatal` on any error or watchdog.
  `ref-smoke` (quick sizes + `measure`) is in `smoke` and `tests`;
  `ref-full` (upstream long sizes) is separate and not run yet.
- `dfm run -j 8 smoke`: 14/14 passed (~3.5 min). Negative check:
  `+test=bogus` fails (rc=1).
- `src/ref/UPSTREAM.md`: source, license, flags, porting changes, tests.
  Per-operation timing and coverage recorded (src/ref/UPSTREAM.md): start
  latency 2, completion 3; DUT line 44.8% / expr 66.2% / toggle 25.5% under
  ref-smoke (`dfm run -D hdlsim.cov=full ref-cov`); enabled channels 82-85%
  line, the 27 disabled channels pull totals down. No functional coverage
  upstream.
- PPA baseline on sky130hd (`syn/flow.yaml`, src/ref/UPSTREAM.md "PPA
  baseline"): tier A (synth, 10 ns) 91 106 um2, 1 987 FF, reg-to-reg
  5.49 ns; tier B (routed, 5.5 ns, 40% util) 101 043 um2, met with
  +0.31 ns (5.19 ns), 30.2 mW at default activity. Not in `smoke`
  (routing ~17 min on 2 cores). Workload-VCD power left for §9.
- Environment: dv-flow-liborfs's sub-packages are not installed by
  `ivpm update` (nested under packages/); installed by hand with
  `uv pip install --offline --python packages/python/bin/python --no-deps -e
  packages/dv-flow-liborfs/packages/dv-flow-liborfs -e .../dv-flow-liborfs-sky130hd`.
  sv2v is not available; `syn/slang_flat.py` replaces the earlier Sv2v.

### §2 progress (2026-12-06)

- [docs/onboarding/theory-of-operations.md](docs/onboarding/theory-of-operations.md):
  operations, resources/dataflow/memory rules, hardware and software views,
  external actors, for the measured point.
- [docs/onboarding/behavior-inventory.md](docs/onboarding/behavior-inventory.md):
  41 behaviors (7 excluded, the rest tested or needing new stimulus) and
  22 disposition entries;
  decisions 4-5 recorded as D07/D19, the rest pending owner sign-off at the
  §3 checkpoint.
- Found in §2: STOP written to any channel aborts the engine's current
  transfer (D12); ARS in software mode never sets DONE (D13); SZ_WB fires
  only on `dma_nd_i` and is exercised by hw_dma3 (the intake listed it as
  untested); descriptor load rewrites CSR[4:1] (D15); a possible lock-up
  when an enabled channel has ERR set (D16, a guess to trace in §3).
- [docs/onboarding/external-dependencies.md](docs/onboarding/external-dependencies.md):
  Wishbone covered by `fw-proto-wb` (initiator, target, monitor, checker);
  to write: DMA req/ack/nd/rest driver and monitor, a memory target with
  per-access wait and error injection, an interrupt monitor. The kit target
  adds at least one wait state per access (upstream memory is zero-wait),
  so cycle comparison needs equal targets or a zero-wait target (§3).
  No SystemRDL compiler or pssc installed; sv2v and sby are.
- [docs/regs/](docs/regs/README.md): RDL brought from `origin/backup` and
  reconciled with the RTL (10 register/field fixes, table in the README):
  ERR is cleared by a CSR read, CHK_SZ is 11 bits, SZ_INF bit 15 exists,
  A/AM/DESC widths and AM reset follow the RTL, SWPTR documented as broken.
  Not parsed by a tool yet.

### §3 progress (2026-12-06)

- [docs/onboarding/equivalence-contract.md](docs/onboarding/equivalence-contract.md)
  (proposed): register slaves, pass-through, req/ack and interrupts E1;
  engine master traffic E4 (final memory image) with ordering obligations
  O1-O8 (completion after write acks, non-memory ranges in reference order
  and count, priority order at chunk boundaries); completion points C1-C7;
  13 programs outside the contract (D07, D10-D12, D16, D17, D19-D22, partial
  selects, overlapping ranges, nd/rest outside the chunk-boundary window).
  Timing compared against the reference re-measured under the same kit
  targets, not the §1 zero-wait figures.
- Checkpoint asked of the owner: relations, pending dispositions, SWPTR
  readback, collateral to write. Signed off 2026-12-06 as proposed
  (decisions 9-13).

### §4 progress (2026-12-06)

- [docs/onboarding/construct-assessment.md](docs/onboarding/construct-assessment.md):
  optimal-model sketch (4.1) for structure, behavior, communication, state,
  shared resources, HW/SW interface and verification hooks. Engine as one
  `run()` process calling `fw-proto-wb` read/write through ports (L2, free
  under E4); registers as a block generated from docs/regs/*.rdl (L1);
  channel shadows/descriptor pointer as an indexed store; channel selection
  as a priority + round-robin arbiter element.
- Per-tool status (4.2, survey checked by running the cited fe-sv/rt-sv
  tests and a probe, tests/probe/wb_lower_probe.py): missing everywhere — SystemRDL register blocks, arbiter
  element, C/Python SW-model back end, fw-hdl-dv ledger. Missing in fe-sv
  only — `run()` calling an API through a bound port (P6, "not started"),
  which the engine needs for its WB reads/writes. Partial — `run()`
  lowering (subset), notify, indexed stores, `fw-proto-wb` lowering (probe:
  `wb_initiator` lowers, `wb_target` does not — it needs P6 too). The shared
  construct-gap register does not exist in fw-hdl.
- Workarounds and ranking (4.3, proposed, for the §4 checkpoint): P6 — build
  now (request), meanwhile `run()` feeds each IF's `wb_initiator` through
  std put/get (probe lowers it); WB slaves hand-written in `step()`.
  RDL block — hand-written register file from docs/regs/*.rdl, debt.
  Arbiter — package function from `step()`, debt. Ledger — table in docs,
  debt. SW model — defer.

### sky130hd size/speed of the fw shapes (C2)

Shapes: fw = single engine; fw-ov4 = reader/writer with a 4-word buffer; fw-fast = 8-word buffer and
registered pass-through. Unplaced synthesis (tier A, 10 ns) gives area; its timing is set by the
unbuffered rst_i net, so speed comes from a placed, buffered, timing-repaired run with rst_i false-pathed.

| row     | area um2 (tier A) | cells  | FFs  | placed+buffered area | reg-to-reg period   |
|---------|-------------------|--------|------|----------------------|---------------------|
| ref     | 91 106            | 8 884  | 1987 | 96 181               | 3.86 ns (259 MHz)   |
| fw      | 118 402           | 15 127 | 2138 | 123 780              | 6.94 ns (144 MHz)   |
| fw-ov4  | 203 550           | 21 089 | 4223 | 214 987              | 5.59 ns (179 MHz)   |
| fw-fast | 251 962           | 25 139 | 5240 | 263 343              | 5.72 ns (175 MHz)   |

| block (ref / fw)                     | ref um2 (FF) | fw          | fw-ov4        | fw-fast       |
|--------------------------------------|--------------|-------------|---------------|---------------|
| registers + arbiter (rf+ch_sel / regs_c) | 71.1k (1455) | 71.4k (1345) | 70.8k       | 71.3k         |
| engine (de / eng_c; rd_c+wr_c)       | 10.1k (198)  | 42.2k (809) | 118.8k (2859) | 149.6k (3664) |
| bus IFs                              | 7.2k (204)   | 6.7k (86)   | 10.1k (90)    | 18.1k (302)   |

- Registers and bus interfaces are at parity with the reference; the whole area gap is the engine.
- fw eng_c holds 809 flops vs 198 in ref de: queue/stage registers between its processes and initiators
  (`run_starts_qd` 171, `run_evs_qd` 78, `run_m0/m1__reqs_qd` 64 each) and whole-record copies of the
  channel start/end state (`run_s` 98, `run_e` 109). Ref de works directly off the muxed channel regs.
- ov4/fast buffer entries are 201 bits wide (per-word address/control), not 32: data-only entries
  would save ~600/~1300 flops (~15k/~30k um2) and the 804/1608-pin enable fanout.
- Critical path in every fw shape is regs.csr_r -> engine request (fw 31 logic stages): the request
  is built from the muxed channel view in the same cycle. Ref's is its register read mux.
- Generated code wraps all updates in `if (!rst)`, so data flops take reset in their enable (fw-hdl
  lowering follow-up). Routed figures are expected ~1.4x these (ref routed earlier at 5.5 ns).

Reproduce (detail in .wpk state/notes/c2.md): `direnv exec . dfm run sky130-<r>-report` (r = ref, fw,
fw-ov4, fw-fast; one per call); `dfm run sky130-<r>-nr-report` then `syn/buffered_report.sh <r>`;
`syn/area_by_block.sh <fw|fw-ov4|fw-fast>`, ref: `syn/area_by_block.sh ref 'wb_dma_de$* wb_dma_wb_if$*'`.

## Decisions

| # | Date | Decision | Why | By |
|---|---|---|---|---|
| 1 | 2026-12-06 | Pin the reference to `56126339` | No tags; last upstream commit | template |
| 2 | 2026-12-06 | Measured point: `rf_addr`=4'hb, `pri_sel`=1, `ch_count`=4, ch0-3 conf=4'hf; stretch 31ch/8 levels, 8ch/8 levels, minimal | The bench's configuration made consistent; covered by existing tests | owner |
| 3 | 2026-12-06 | Lift: L2 engine, L1 register file and WB interfaces | The engine (one word per read/write, no FIFO) is where a new microarchitecture pays off | owner |
| 4 | 2026-12-06 | Drop SWPTR (no stall; reads as 0, decision 11) | Broken in the reference: enable bit can never be set | owner |
| 5 | 2026-12-06 | Drop pass-through during an active DMA from the contract | Unarbitrated takeover in the reference; undefined behavior | owner |
| 6 | 2026-12-06 | Wishbone ports on `fw-proto-wb` | As in the earlier attempt | owner |
| 7 | 2026-12-06 | PPA on sky130hd only | Focus | owner |
| 8 | 2026-12-06 | SW model: memory copy, event signaling, HW-triggered transfers | What software actually uses the DMA for | owner |
| 9 | 2026-12-06 | Engine master traffic compared by final memory image (E4) under ordering rules O1-O8; slaves, pass-through, req/ack and interrupts by exact operation order (E1) | Leaves the new engine free to batch, reorder and pipeline | owner |
| 10 | 2026-12-06 | Exclude all 13 programs in the contract's "Programs outside the contract" (D02, D07, D10-D12, D16, D17, D19-D22, overlapping ranges, nd/rest outside the chunk-boundary window) | Reference result broken, undefined or timing-dependent | owner |
| 11 | 2026-12-06 | SWPTR reads as 0 in the new design (settles decision 4) | Reference readback is a broken shifted value; nothing can use it | owner |
| 12 | 2026-12-06 | Phase 6 collateral: req/ack/nd/rest driver+monitor, memory target with wait/error injection, interrupt monitor, scoreboard. Timing compared against the reference re-measured on the same kit targets; no zero-wait memory model | Equal targets make cycle counts comparable | owner |
| 13 | 2026-12-06 | Keep the RDL (RTL) behavior for D01, D03-D06, D08-D11, D13-D15, D18; exclude D17, D22 | RTL decides; D17 unobservable, D22 out of range | owner |
| 14 | 2026-12-06 | Construct gaps: P6 built now, in-line in the fw-hdl package checkouts (`packages/fw-hdl-fe-sv`; register `packages/fw-hdl/docs/construct-gaps.md`), not as a request to another project; meanwhile the engine extends `wb_initiator` with std put/get. Register file hand-written from docs/regs/*.rdl (debt). Arbiter as a package function (debt). SW-model back end deferred (gap recorded) | Owner answers to the §4 checkpoint | owner |
| 15 | 2026-12-06 | Design review: hw-architecture, sw-model-architecture, testplan approved (build order I0-I11); mutants hand-made (a define per bug in the RTL) since pssunit is not installed; new-RTL coverage 95% line / 85% expr | Owner answers to the §5 checkpoint | owner |

## Package edits not yet upstream

| Package | Change | Why | Tests | Upstream |
|---|---|---|---|---|
| fw-hdl | new docs/construct-gaps.md (construct-gap register, 5 wb_dma rows) | §4.4, decision 14 | none (doc) | not committed |
| fw-hdl-fe-sv | new tests/e2e/test_run_lower_p6.py + tests/e2e/sv/run_lower/p6_pkg.sv (run() calling an API task through a bound port, P6) | §4.6, decision 14 | 2 tests pass (4.6b2) | not committed |
| fw-hdl-fe-sv | tests/e2e/test_run_lower.py: `test_api_port_bound_is_not_lowered` -> `test_api_port_bound_is_inlined` (std `fw_rv_get_ep` export now inlines) | §4.6 P6 | passes; 4.6b2: also asserts the parent `btop` has no `u_req__rsp_*`/`u_req_rsp_*` top port | not committed |
| zuspec-fe-sv | proc_mapper.py `_run_subset`: a call through any API port is in the front subset (P6; synth sees bindings); `LOWERED_PORT_CALLS` removed; unit test renamed `test_other_port_calls_are_left_to_synth` | §4.6 P6 | tests/unit/test_proc_run_lower.py passes | not committed |
| zuspec-synth | passes/sync_xing_lower.py: pre-pass `_inline_api_calls` (before `visit` in `lower_sync_xings`) inlines a bound export's TASK block into the caller's lowered run(); callee crossings -> std put/get ports `<port>__<xing>` (P5 pins), new error FW-E-RUN-INLINE. 4.6b2: it returns per parent `{(f, port): (g, [xings])}`; the parent loop in `lower_sync_xings` joins f's `<port>__<x>_*` pins and g's `<x>_*` crossing ports on nets `<f>_<port>__<x>_<role>` (not lifted; g's `<x>_wait` gets a net with no reader) and drops g's record for x | §4.6 P6 | fw-hdl-fe-sv e2e run_lower; synth test_proc_from_core | not committed |
| zuspec-synth | proc/from_core.py `api_port`: a std port item spelled `bit/logic [N:0]` sized (`_vector`) instead of FW-E-EMIT-RUN | P5 gap found by p6 test | as above | not committed |
| zuspec-synth | proc/from_core.py `xing`: a call through a non-std API port that was not inlined is FW-E-RUN-UNBOUND-API (was FW-E-EMIT-RUN); tests/test_proc_from_core.py `test_other_api_ports_are_named` expects it | §4.6c P6 (tgt_top) | test_proc_from_core.py passes | not committed |
| zuspec-synth | passes/sync_xing_lower.py `_inline_api_calls`: an inlined callee from_sync port gets `api_params["slot"]=1`; proc/from_core.py `Xing.slot`: such a get port keeps the depth-1 queue (qv/qd) and drives `ready = !qv` (was `ready = a get waits`, which deadlocked wb_initiator: its comb starts `cyc` only on `rsps.ready()`) | B3.2 engine made no bus access | test_proc_from_core.py 26 pass; fe-sv p6 + run_lower quick set pass (except old test_tick_every_n_passes); fw-b1/b2/b3 pass | not committed |
| fw-hdl | docs/design/run-lowering-plan.md row P6 done + §9 open item struck; docs/construct-gaps.md P6 row done | §4.6c | none (doc) | not committed |
| fw-hdl-spec | semantics/diagnostics.md: rows FW-E-RUN-INLINE, FW-E-RUN-UNBOUND-API | §4.6c | none (doc) | not committed |

## Construct gaps raised

Entries in the shared construct-gap register, `packages/fw-hdl/docs/construct-gaps.md` (created in-line, uncommitted):

| Gap | IP | Workaround here | Asked |
|---|---|---|---|
| P6: `run()` calling an API through a bound port (blocks kit `wb_target` lowering) | wb_dma | engine → `wb_initiator` via std put/get | build now |
| SystemRDL register block generation | wb_dma | hand-written `step()` register file | request (L) |
| Std arbiter element (priority + round-robin) | wb_dma | package function | request (S) |
| fw-hdl-dv evidence ledger | wb_dma | table in docs | record only |
| C/Python SW-model back end | wb_dma | deferred | record only |

## Open questions

- PPA points to reach on sky130hd (frequency/area targets): by §11.
- Does the SW model need the CBUF (AM) circular-buffer mode, or only the
  three uses in decision 8?

## Deferred: intent re-design (after §11)

Owner direction 2026-12-06: let the current design run to §11 for baseline numbers, then
re-design for adjustable timing (cycles only at pins; boundaries, ordering relations, store
access patterns, pure functions, cancellation), checked with the existing bench.
Proposal: [docs/onboarding/intent-redesign.md](docs/onboarding/intent-redesign.md); opportunity
list: [docs/onboarding/ppa-opportunities.md](docs/onboarding/ppa-opportunities.md); general style
notes (skill candidate): [docs/design-style/intent-capture.md](docs/design-style/intent-capture.md).
