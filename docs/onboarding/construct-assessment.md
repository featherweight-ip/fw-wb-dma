# wb_dma construct assessment

<!-- §4. Describe the optimal model first, then map it onto what fw-hdl has today. Establish each
tool status by evidence (a test or a probe), not from the spec alone. -->

Inputs: [theory-of-operations.md](theory-of-operations.md) (ToO),
[equivalence-contract.md](equivalence-contract.md) (signed off), wb_dma-plan.md decisions 3
(lift: engine L2; register file and WB ports L1), 6 (WB ports on `fw-proto-wb`), 8 (SW model
uses), 9 (engine masters E4: final memory image under O1-O8; everything else E1).

## Optimal-model sketch

Written without regard to what fw-hdl supports today (Goal 1). Names in `code` are the
constructs as the guidance names them; where fw-hdl has no name yet the construct is described.

### Structure

| ToO element | Ideal construct |
|---|---|
| Top `wb_dma`: two WB interfaces (IF0, IF1), each a master+slave pair; handshake lines; two interrupt outputs | One top component with two **interface bundles** (`fw-proto-wb` initiator port + target export per IF), a `dma_*` handshake port array sized by `ch_count`, and two interrupt event/level outputs |
| Sub-blocks: register file (L1), channel state, channel selector/arbiter, transfer engine (L2), slave address decode + pass-through | Component hierarchy: `regs` (generated register block), `chans[N]` (indexed channel state, below), `arb` (arbiter element), `engine` (algorithmic component), `xbar` (per-IF slave decode + pass-through) |
| Configuration space: `rf_addr`, `pri_sel` (2/4/8 levels), `ch_count` 1-31, per-channel `conf` (EN, ARS, ED, CBUF) | Elaboration-time **parameters**; per-channel `conf` as a **parameter array** that removes features (shadow, descriptor, AM registers) by generate-style conditional fields, not by tying logic to 0 |
| Measured point 4 ch / 4 levels; stretch 31 ch / 8 levels, 8 ch / 8 levels, minimal (decision 2) | **Shape knobs** on the same source: channel count, priority levels, feature flags; the engine microarchitecture (words in flight, buffer depth) as a further knob free under E4 |

### Behavior

| ToO element | Ideal construct |
|---|---|
| Engine: per chunk, read TOT/CHK words from source and write them to destination; descriptor fetch; SZ_WB write-back; UPDATE of counters (L2) | Algorithmic process `run()`: `loop { ch = arb.grant(); if needs_desc: fetch(4 words via IF0); for word in chunk: d = src.read(a0); dst.write(a1, d); update(ch) }` — sequential code with blocking port calls; timing left to the scheduler/lowering (free under E4) |
| Engine pipelining (reads ahead of writes, burst per chunk) | The same `run()` split into two processes joined by an elastic channel (reader → FIFO → writer); depth as a shape knob |
| Register file read/write, read-to-clear, DONE = !EN on CSR write, STOP pulse (L1) | Generated register block with field semantics; side effects as field hooks (`on_read`, `on_write`) in sync logic `step()` |
| Slave decode and pass-through: `adr[31:28] == rf_addr` selects registers, else drive the other IF's master combinationally | `comb()` decode; pass-through as a **port forward** (target export bound to the other IF's initiator) with ownership excluded while the engine holds that master (decision 5) |
| Interrupt outputs: registered OR of (mask & channel source) | `step()` logic over the register fields (L1, cycle-level E1) |
| Channel state transitions: DONE/EN, ERR, ARS reload, ptr valid, EOL on `dma_done`/`dma_done_all`/`nd`/`rest` | Methods on the channel-state store called by the engine (`complete(ch)`, `chunk_done(ch)`, `abort(ch)`) — behaviour, not wires |
| Pause between chunks | A condition the engine `run()` waits on before asking for a grant |

### Communication

| ToO element | Ideal construct |
|---|---|
| Engine to memory on IF0/IF1 (data, descriptors, write-back) | **Method-level API through a port**: `run()` calls `wb.read(addr)` / `wb.write(addr, data)` on a `fw-proto-wb` initiator port; burst/pipelined variants (`read_n`) to let the lowering overlap |
| Software to registers via WB0 slave (WB1 slave register range acked, ignored) | `fw-proto-wb` target export bound to the register block's access API |
| `dma_req_i`/`dma_ack_o` per channel | **Request/acknowledge handshake** as a typed channel: a level request sampled into "pending", ack as a one-cycle **event** at chunk end (E1) |
| `dma_nd_i`, `dma_rest_i` | Input **events** per channel delivered to the channel-state store |
| Chunk-done/done/error sources to interrupts | **Events/notifications** from engine to channel state; channel state to interrupt logic as levels |
| Engine ↔ arbiter | Request/grant **API** (`arb.grant()` blocking until a valid channel exists; returns channel index and its snapshot) |

### State

| ToO element | Ideal construct |
|---|---|
| Global CSR, INT_MSK_A/B, INT_SRC_A/B; per channel CSR, SZ, A0, A1, AM0, AM1, DESC, SWPTR (reads 0) | **Register block generated from SystemRDL** (docs/regs/*.rdl): fields with `rclr`, `woclr`/pulse (STOP), `hwclr`/`hwset`, read-only status (BUSY, `paused`, `ptr_valid`), per-channel register array |
| Shadow (reload) registers, previous-descriptor pointer, descriptor-valid, EOL latch | **Indexed store** `chans[ch_count]` of a record type (not RDL: not software visible) |
| Engine counters: TOT remaining, CHK remaining, A0/A1 with AM wrap | Local variables of `run()` (L2): no registers named in the model; AM wrap as a pure function `next_addr(a, am, inc)` |
| Round-robin position per priority level | State inside the arbiter element |

### Shared resources

| ToO element | Ideal construct |
|---|---|
| One engine, at most one channel in a transfer | The single `engine` instance itself; exclusivity follows from one `run()` loop — no lock needed |
| Channel selection: highest priority level among valid channels, round-robin parking on last grant within a level, one grant per chunk | **Arbiter element** from a standard library: priority + round-robin, `N` requesters, `L` levels as parameters |
| Each IF master shared by the engine and the other IF's pass-through (unarbitrated; contract excludes overlap, decision 5) | **Exclusive-use** (ownership) of a port: the engine holds the master for a chunk; pass-through only when free. An assertion rather than an arbiter, since the contract excludes the overlap |

### HW/SW interface

| ToO element | Ideal construct |
|---|---|
| Register semantics: CSR read clears ERR + 3 sources; STOP write-only pulse; DONE = !EN on write; DESC[3:0] ignored on write, bit 0 reads `ptr_valid` | RDL field properties (`rclr`, `singlepulse`, write hooks) carried into the generated block; side-effect hooks for the non-standard ones (DONE = !EN, DESC bit 0 readback) |
| Interrupts: per-channel enables, two masks, level outputs | RDL interrupt fields (`intr`, `enable`/`mask`) and a generated interrupt tree |
| Descriptors in memory: 4 words (DESC_CSR, ADR0, ADR1, NEXT), 16-byte aligned, SZ_WB write-back | A **packed struct type** for the descriptor, read as a 4-word transaction through the IF0 port |
| SW model uses (decision 8): memory copy, event signalling, HW-triggered transfers | The same `run()` engine compiled into the SW model with ports bound to host memory and events; register block as a generated C/Python accessor |

### Verification hooks

| ToO element | Ideal construct |
|---|---|
| Completion points C1-C7 (contract): chunk done, transfer done, error, ack pulse, interrupt edge | **Observation points**: named events emitted by the model (engine `chunk_done(ch)`, `done(ch)`, `error(ch)`) that a monitor subscribes to without wires |
| Final memory image (E4) under ordering rules O1-O8 | Scoreboard comparing memory images at completion events; ordering checks as temporal assertions on port calls |
| Fixtures: WB memory target with wait/err injection, req/ack/nd/rest driver+monitor, interrupt monitor (decision 12) | Reusable `fw-proto-wb` target model with an injection control API; handshake driver as a component with a method API |
| Evidence ledger (which contract item each test proves) | Test metadata linking tests to contract rows (E1/E4/O*/C*) |

## Constructs

<!-- Status per tool: available / partial / missing-workaround / missing-blocking.
Workaround cost: PPA / abstraction / model / verification / rework.
Decision: build now / workaround + record debt / defer feature or shape. -->

Status from a survey of the fw-hdl packages, then checked (2026-12-06) by running the cited
fe-sv and rt-sv tests and a probe of the Wishbone kit (see Evidence). Columns Workaround to
Decision are item 4.3; the owner validates them at the §4 checkpoint (item 4.5).

| Need (theory-of-ops element) | Ideal construct | Spec | rt-sv | fe-sv | Model | Workaround | Workaround cost (PPA / abstraction / model / verif / rework) | Priority | Decision |
|---|---|---|---|---|---|---|---|---|---|
| Hierarchy, `ch_count`/`pri_sel`/conf knobs, channel arrays | Parameters, arrays of children, generate-if | available | available | available | missing | — | — | — | use as is |
| Engine transfer loop (L2) | `run()` with waits | available | available | partial (subset lowers; no `fw_time`) | missing | keep `run()` inside the lowered subset (the engine needs no `fw_time`) | none / none / — / none / none | — | use as is |
| Register-file side effects, interrupt logic, decode (L1) | `step()`/`comb()` | available | available | available | missing | — | — | — | use as is |
| Engine reads/writes memory on IF0/IF1 | `run()` calling a `fw-proto-wb` API through a port (P6) | partial | available | **built 2026-12-06** (item 4.6: probe `eng_top` lowers, lint clean; was: bound port is an error) | missing | `run()` sends request records through std put/get (which lower) into each IF's `wb_initiator`, whose `comb()`/`step()` drive the bus (probe `wa_top` lowers) | small: one crossing per IF, latency free under E4 / medium: request/response records instead of `read()`/`write()` calls / — / none / small: swap put/get pairs for calls when P6 lands | 1 | build now (request P6), workaround until it lands. **Built 2026-12-06**: the design uses ports (hw-architecture.md "Engine inside"); put/get stays the fallback |
| Engine pipelining; req/ack handshake | Elastic channels, ready/valid, FIFOs | available | available | available | missing | — | — | — | use as is |
| Chunk/done/error events; `nd`/`rest` inputs; ack pulse | Events/notify (`fw_sync_notify`) | available | available | partial (port/xtor emit tested; conformance sim-only) | missing | inputs and ack as one-cycle signals in `step()` (the cycle-level E1 side anyway) | none / small / — / none / none | 5 | use `step()` signals; notify where it lowers |
| Global and per-channel registers, rclr, STOP pulse, interrupts | Register block generated from SystemRDL | **missing** | missing | missing | missing (zuspec `mmr` `@regfile` exists, no RDL import) | hand-written register file in `step()`/`comb()` following docs/regs/*.rdl field by field | none / large: field semantics by hand, RDL and code can drift / no generated SW accessors / register tests by hand / medium: replace with generated block | 2 | workaround + debt; request (large) |
| Shadows, descriptor pointer, per-channel state | Indexed store (array of records) | partial | available | partial (fixed arrays only) | missing | fixed arrays of packed structs sized by `ch_count` (elaboration-time, which is all the DMA needs) | none / small / — / none / none | — | use as is |
| Channel selection: priority + round-robin per chunk | Arbiter element (std library) | **missing** | missing | missing | missing | pure package function `grant(valid, pri, last)` called from `step()`, round-robin state in a register | none / small / — / own unit test / small | 3 | workaround + debt; request std arbiter |
| `step()` register file ↔ `run()` engine boundary | `fw_to_sync` / `fw_from_sync` | available | available | available | missing | — | — | — | use as is |
| WB0/WB1 masters and slaves | `fw-proto-wb` initiator/target | available | available | partial: `wb_initiator` lowers; `wb_target` does not (its `run()` calls through a port: P6) | missing | masters: as P6 row. Slaves: hand-written WB target in `comb()`/`step()` beside the register file (cycle-level E1) | none / small / — / kit monitor still checks the protocol / small | 1 (with P6) | masters as P6; slaves hand-written |
| Completion observation, scoreboard, evidence ledger | Observation points, monitors, ledger (fw-hdl-dv) | partial (`fw_monitor`, `fw_xtor_monitor`) | available | partial | missing | kit/`fw_monitor` monitors at the pins; scoreboard in the bench; ledger as a table in docs mapping tests to contract rows | — / small / — / medium: ledger kept by hand / small | 4 | workaround + debt |
| SW model (decision 8) | Same source compiled to C/Python | — | — | — | **missing** (no C/Python back end from fw-hdl) | hand-written model later, or wait for a back end | — | 6 | defer to the SW-model phase |

## Evidence

Paths are under `packages/`. `conf/X` = `fw-hdl-spec/conformance/X/`, run by rt-sv in
`fw-hdl-rt-sv/tests/test_conformance.py::test_conformance` and by fe-sv in
`fw-hdl-fe-sv/tests/conformance/test_conformance.py` (minus its `PENDING` list).

Runs (2026-12-06, logs in `logs/`): fe-sv `test_run_lower.py` named tests 5 pass, 1 fail
(`test_tick_every_n_passes`: the loop counter is emitted wider than its 3 live bits, a QoR check
for an uncommitted zuspec-synth fix, not a missing construct); the other fe-sv tests named below
13/13 pass; rt-sv `test_protocols.py`, `test_procs.py`, `test_values.py` 11/11 pass. Not run: the
rt-sv conformance sweep (`test_conformance::test_conformance`, all conf/ cases in one test),
which ran past the step's time limit twice; the conf/ entries below are from the survey.

| Construct | Tool | Evidence (test, probe, issue) |
|---|---|---|
| Parameters, child arrays | spec/rt-sv | conf/shape_param, conf/arrays |
| Parameters, child arrays | fe-sv | `fw-hdl-fe-sv/tests/e2e/test_param_gaps.py::test_port_arrays`, `test_child_port_arrays`, `test_generate_if`; `test_param_emit.py::test_one_parameterized_module` |
| `run()` | spec/rt-sv | conf/proc_run_put, conf/proc_run_reset (sim-only) |
| `run()` | fe-sv | `test_run_lower.py::test_one_module`, `test_tick_every_n_passes`; `fw_time` wait rejected in `test_subset_time` |
| `step()`/`comb()` | all | conf/proc_counter, conf/proc_mux, conf/proc_reset_state; fe `test_proc_emit.py::test_counter_blocks` (fe skips proc_comb_loop, proc_write_multi, proc_step_domains) |
| API call through a port (P6) | fe-sv | `fw-hdl/docs/design/run-lowering-plan.md` row P6 "not started"; `test_run_lower.py::test_api_port_bound_is_not_lowered` (error), `test_api_ports_are_pins` |
| Ready/valid, FIFO, timed channel | rt-sv | `test_protocols.py::test_rv_b2b`, `test_rv_ep`, `test_timed_channel` |
| Ready/valid, FIFO, timed channel | fe-sv | `test_param_gaps.py` (emits `fw_rv_fifo`), `test_proc_emit.py::test_rv_formal`, `test_timed_chan.py` |
| Notify | spec/rt-sv | conf/notify_ok (sim-only) |
| Notify | fe-sv | `test_sync_xing_emit.py::test_notify_ports`, `test_notify_xtor_fw_sim`, `test_notify_xtor_cocotb` |
| SystemRDL register block | all | nothing in fw-hdl*; design text only in `fw-hdl/docs/design/hw-sw-interface.md`; `zuspec-dataclasses/src/zuspec/dataclasses/mmr/` has `@regfile`/`@reg` with RDL-like access kinds, no RDL import |
| Indexed store | fe-sv | `test_proc_emit.py::test_unpacked_arrays_and_params` (fixed arrays); `std/fw_mem_if.svh` only in `tests/unit/gen/test_std.py` |
| Arbiter | all | no std element, no test; design discussion (`rr_merge_pipe`) in `fw-hdl/docs/design/process-synthesis.md` (~line 477) |
| `fw_to_sync`/`fw_from_sync` | all | conf/sync_xing_ok, conf/xing_zero_time; rt `test_protocols.py::test_xing_runtime`; fe `test_sync_xing_emit.py::test_ports_and_slice`, `test_xtor_shell`, `test_sync_xing_mixed.py` |
| Wishbone | rt-sv | `fw-proto-wb/tests/fw-hdl.yaml` task `wb-hdl-plain` (`wb_hdl_tb.sv`, back to back); `fw-proto-wb/tests/formal` |
| Wishbone | fe-sv | probe `tests/probe/wb_lower_probe.py` (+ `wb_lower_probe_pkg.sv`), log `logs/probe-wb.log`: `wb_initiator` alone lowers; `wb_target` and an engine whose `run()` calls `p.access()` fail with FW-E-EMIT-RUN "the call 'p.access()' through an API port (only std's fw_get_if get and fw_put_if put are lowered) is not lowered to RTL"; the workaround (engine extends `wb_initiator`, `run()` uses its put/get crossings) lowers |
| Monitors | all | conf/monitor_tap; fe `test_proc_emit.py::test_rv_mon_core`, `test_rv_mon_mixed`; `fw-hdl-dv/` is only LICENSE + README ("# fw-dv") |
| SW model | model | fe-sv imports no `zuspec-be-sw`/`zuspec-be-py`; no C/Python back end in fw-hdl* |

Caveats: `run()` lowering accepts a subset (no `fw_time`, no cross-domain waits, no unbounded
containers); the run-lowering QoR fixes (fw_des 1423→845 LUT4) are noted as uncommitted in
zuspec-synth (`run-lowering-plan.md` ~line 40).

Construct-gap register: not found. The skill (`agent-skills-fw-ip/skills/fw-ip-onboard/SKILL.md`
line 76) says it is "kept in fw-hdl", but no such file exists in packages/fw-hdl*; it must be
created there (item 4.4).

## Gap ranking

Accepted by the owner (plan decision 14).

| Gap | Severity | Reach (this IP / other IP in the register) | Size (S/M/L) | Dependencies | Decision |
|---|---|---|---|---|---|
| P6: `run()` calling an API through a bound port (also blocks lowering `wb_target`) | high: the engine's natural form, and the kit target | every bus-master IP; any IP using kit targets | M | run-lowering (fe-sv / zuspec-synth) | build now, in-line in the fw-hdl package checkouts; workaround meanwhile. Built 2026-12-06 (item 4.6); `wb_target` alone still does not lower (FW-E-RUN-UNBOUND-API) |
| SystemRDL register block | high: most of the L1 code and its tests | every IP with registers | L | RDL compiler (not installed), hw-sw-interface design | workaround + debt; request |
| Arbiter element (priority + round-robin) | medium | IPs with shared engines/buses | S | none | workaround + debt; request (small) |
| Evidence ledger / fw-hdl-dv | medium: verification bookkeeping by hand | all IPs | M | fw-hdl-dv | workaround + debt |
| Notify lowering through conformance | low | IPs with events | S | — | use `step()` signals |
| SW-model back end | low now (decision 8 uses) | all IPs with a SW model | L | zuspec back ends | defer |

## Feature requests filed

| Gap | Repository | Request |
|---|---|---|
| Construct-gap register, seeded with the five gaps above | fw-hdl | done in-line (owner, 2026-12-06): `packages/fw-hdl/docs/construct-gaps.md`, uncommitted in the package checkout |
| P6: `run()` calling an API through a bound port | fw-hdl (fw-hdl-fe-sv) | in-line in `packages/fw-hdl-fe-sv` instead of a request (owner, 2026-12-06); done when the probe's `eng_top` lowers. Brief kept as state/requests/fw-hdl-gaps.md in the packet, not sent |
| Std arbiter element | fw-hdl | not filed: recorded in the register; package function meanwhile |
| SystemRDL register block generation | fw-hdl | not filed: recorded in the register; hand-written register file meanwhile |

## Deferred shapes and features

## Sign-off

| Date | Owner | Notes |
|---|---|---|
| 2026-12-06 | owner | gap decisions per plan decision 14 |
