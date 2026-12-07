# wb_dma re-design: intent capture for adjustable timing

Status: proposal, 2026-12-06. **Deferred**: the current design ([hw-architecture.md](hw-architecture.md),
signed off as decision 15) runs to completion first, so its PPA numbers (§11) become the baseline
this re-design is measured against. Start this after I11 / §11.

Related: [ppa-opportunities.md](ppa-opportunities.md) (the opportunity list, T1-T10),
[../design-style/intent-capture.md](../design-style/intent-capture.md) (the design style in
general terms), fw-hdl-sync `docs/design/process-synthesis.md` (the lowering this relies on).

## Goal

Capture wb_dma so that how computation is spread across cycles is decided at lowering, not
written by hand. Timing closure becomes a matter of choosing a different schedule, not of
re-implementing and re-verifying blocks. The aim is not HLS: the source still states the
structure (blocks, state, boundaries); it stops stating cycles where the contract does not
require them.

## Why the current design is cycle-pinned

Decision 3 placed the register file and the WB interfaces at lift L1 (cycle-level
`step()`/`comb()`, relation E1). Only the engine was lifted (L2, `run()`). The contract
([equivalence-contract.md](equivalence-contract.md)) never required L1 inside the chip:

- every non-pin interface is E1 with **free latency** (slave access, pass-through, req/ack,
  interrupts);
- engine traffic is E4 (final memory image) under ordering rules O1-O8;
- O7 lets a register read during a transfer show any value from the transfer's span.

So `wbs`, `regs`, `arb`, `hs`, `irq` and the one-cycle event wires between them are hand-cyclized
for no contractual reason, and they carry the reference's two worst paths (register read:
5.80 ns of 5.5 ns routed; engine state → pass-through select → `wb0s_data_o`).

## The re-design in one sentence

Cycles exist only at the pins (inside protocol kits); every internal block is described by
its **boundary relation**, its **ordering relations**, its **state with declared access**, its
**pure functions**, and its **cancellation rule**, and the lowering chooses the schedule, with
the reference's cycle behavior as one selectable schedule (`ref`).

## Pins: where cycles are real

| Pin group | Cycle shape that is real | Owner |
|---|---|---|
| WB0/WB1 slave pins | Wishbone B3 classic handshake | `fw-proto-wb` target (kit) |
| WB0/WB1 master pins | Wishbone B3 classic handshake | `fw-proto-wb` initiator (kit) |
| `dma_ack_o[n]` | one-cycle pulse per chunk (pulse *width*; not its timing) | handshake kit / pin adapter |
| `dma_req_i`, `dma_nd_i`, `dma_rest_i` | level sampled / pulse (driven only in the chunk-boundary window, contract exclusions) | pin adapter → events |
| `inta_o`, `intb_o` | level | pin adapter |

Everything left of these adapters is latency free.

## Blocks recast

Each block is stated in the five parts. "Today" is the current design for comparison.

### Register access (`wbs*` + register side of `regs`)

- **Boundary**: WB target → register-access transaction `(addr, we, data, sel) → (data, err)`,
  E1, latency free. WB1's register range is ack-and-drop (D18).
- **Ordering**: accesses complete in issue order (aligned); side effects (rclr of ERR and sources,
  STOP pulse, DONE = !EN) take effect in access order relative to engine events (see "Ordering").
- **State**: the register store (below).
- **Functions**: `decode(addr)`; `read_field(store, idx)`; `write_effects(...)`.
- **Cancellation**: none.
- **Today**: hand-written WB target with decode, read mux and ack in fixed cycles. **T1**: the
  reference's worst path.

### Register and channel store (`regs` + `chans`)

One store, fields declared with their access pattern instead of as flops wired to consumers.

| Field group | Writers | Readers | Access pattern | Lowering may choose |
|---|---|---|---|---|
| EN, priority, MODE, pending req, ARS/ED/CBUF bits, ptr_valid, EOL | software, engine events, `hs` events | arbiter (all channels, continuously), software | **continuous, all channels** | flops |
| INT_MSK_A/B, INT_SRC_A/B, per-channel interrupt enables | software, engine events | interrupt logic (continuously), software | **continuous** | flops; OR tree stages |
| A0, A1, AM0, AM1, SZ (TOT, CHK), DESC, ARS shadows | software, engine (descriptor load, chunk write-back, ARS reload) | engine at grant (granted channel only), software | **indexed, sampled at grant** | flops, latch array or SRAM; 1R1W with arbitration between software and engine |
| SWPTR | — | software | reads 0 (decision 11) | constant |

- **Ordering**: a software write is visible to the next grant that samples it (sampled with the
  token, process-synthesis §5.4); engine write-back is per chunk (O7 permits; never per word).
- **Today**: every field a flop, exported as `ch_cfg_t[N]` wires; the engine snapshot is an
  N-way mux. **T2/T3**: the main area and clock-power lever.

### Arbiter (`arb`)

- **Boundary**: `grant() → (ch, cfg)`, blocking until a valid channel exists; E1, latency free.
- **Ordering**: O8 (priority at the chunk boundary; equal priority free). A grant computed ahead
  must be **re-validated** against the channel's state at the boundary (EN, pending, ERR).
- **State**: round-robin position per level.
- **Functions**: `select(valid[N], pri[N], last[L]) → ch` (pure).
- **Today**: package function in one `step()`. **T4**: run-ahead grant hides chunk turnaround and
  takes the arbiter off the critical path at large N.

### Transfer engine (`engine`: `ctl`, `rd`, `wr`)

Already at the right level (`run()`, L2). Changes:

- **Boundary**: `grant()` (arbiter), `access()` on two WB initiator ports, event emission to the
  store and to `hs`.
- **Ordering**: O3 (order and count per INC=0 range: per-port FIFO order), O4 (write after its
  read: data dependence, free by construction), O1/O2/O6 (events after the drain: causal token
  from `wr` drain to event emit), O5 (cancellation, below).
- **State**: `run()` locals only (counters, addresses).
- **Functions**: `next_addr(a, am, inc)`, `last_word(cnt)`: stated as functions so the lowering
  may compute them a word ahead.
- **Cancellation**: see below.
- **Today**: the same, except that `single`/`overlap` are two hand-chosen structures; in the
  re-design `overlap` is what the lowering may produce from `single` by decoupling `rd` and `wr`
  with an elastic edge (both remain expressible by hand while that lowering does not exist).

### Events (`ctl` → store, `hs`, interrupts)

- **Boundary**: notifications `chunk_done(ch)`, `done(ch)`, `err(ch)`, `desc_loaded(ch, fields)`,
  `wb_update(ch, a0, a1, tot)`; queued, latency free.
- **Ordering**: causal after the acks (O1, O2, O6); in issue order per channel.
- **Today**: one-cycle `ch_evt_t` signals (**T5**), because `fw_sync_notify` does not lower.

### Handshake (`hs`) and interrupts (`irq`)

- `hs`: `dma_req_i` level → pending (sampled); `chunk_done` event → one `dma_ack_o` pulse (pin
  shape only); `nd`/`rest` pulses → events into the store. **T6**.
- `irq`: `inta_o = |(mask_a & src)`; a pure function of continuous fields; output stage count
  free (O1: rises after the cause). **T7**.

### Pass-through

- **Boundary**: WB target (non-register range) → the other IF's WB initiator; E1, latency free;
  only while the engine does not hold that initiator (C7, D19).
- **Ordering**: aligned (one response per request).
- **State**: an *ownership* flag per initiator (engine holds / free), not decoded engine state.
- **Today**: combinational mux selected from engine state (the reference's second path). **T8**:
  the realization (combinational / registered) is a lowering choice; the select is the ownership
  flag.

## Ordering relations

The contract's rules, stated as relations the lowering enforces (process-synthesis §6.2), instead
of as properties of which cycle things happen in.

| Rule | Relation | Enforcement element (lowering picks) | Throughput cost |
|---|---|---|---|
| O1 | causal: DONE/ERR/source/interrupt after every write of the transfer/chunk is acked | token from `wr` drain to event emit | latency on events only |
| O2 | causal: `dma_ack_o` after the chunk's acks; aligned: one per chunk | same token; FIFO of chunk-done per channel | none |
| O3 | aligned: per INC=0 range, same order and count; no read beyond the granted chunk | per-port FIFO order; job issue bounded by the chunk | none (bounded run-ahead) |
| O4 | data dependence | by construction | none |
| O5 | cancellation (below) | flush of jobs, `buf`, queued events for the channel | — |
| O6 | causal: descriptor fields used after 4 reads; SZ_WB acked before C3 | token | latency only |
| O7 | bounded staleness: progress monotonic | per-chunk write-back | none |
| O8 | priority at the boundary | re-validated run-ahead grant | none |

Rules that close a cycle (and therefore bound throughput): chunk done → next grant for the same
channel (MODE=1: next chunk needs a new `dma_req_i`). Everything else adds latency only.

## Cancellation

STOP (register write) or a bus error on an engine access:

1. no new access is issued on behalf of the transfer once the cause is accepted (O5);
2. jobs not yet issued, `buf` entries and queued run-ahead grants for that channel are dropped;
3. accesses already on the bus complete (Wishbone classic cannot abort a cycle);
4. then ERR becomes visible and the error event is emitted (causal after 3);
5. the destination image is a prefix of the reference's.

This is the one place where relaxing timing makes the design harder: the more is in flight, the
more step 2 covers. The reference gets a version of this wrong (D27: stop mid-chunk corrupts a
word), so the re-design states it as a rule and tests it under random delays and stall injection.

## What lowers today

| Needed | State (2026-12-06) | If missing |
|---|---|---|
| `run()` with port calls (P6) | built here; I3 checks the three open guesses | put/get fallback |
| Latency-insensitive register-access target | `wb_target` does not lower alone (FW-E-RUN-UNBOUND-API) | hand-written slave that presents the transaction boundary; its cycles stay a hand choice |
| Store with declared access patterns → flops / latch array / SRAM | missing (fixed flop arrays only; no RDL block) | flops; access patterns recorded as annotations for later |
| Queued events (notify) | partial | one-cycle signals behind the event interface |
| Region engine: stage placement in pure functions (D1-D3) | not started | hand-placed stages behind the function boundary |
| Ordering relations as IR + enforcement elements (D4) | not started | enforcement written by hand, one place per relation |
| Engine-chosen connection realizations (S1, S3) | not started | elastic edges with hand-chosen realization |

The re-design is still worth writing before all of this exists: the source states the intent
once; the first lowering is a fixed, hand-chosen schedule, and improves as the process-synthesis
steps land without touching the source.

## Checking with the existing bench

The bench ([testplan.md](testplan.md)) is pin-level and compares by contract (E1 per access,
E4 memory image, O1-O8 on the master trace), so it carries over unchanged:

- **Same pins, same fixtures, same scoreboard**: the re-design keeps the reference's top-level
  ports and register map.
- **Schedules**: run the full suite on the `ref` schedule (cycle counts against the reference
  re-measured on the same kit targets, decision 12) and on at least one relaxed schedule
  (registered register access, run-ahead arbitration, queued events, array store).
- **Stall injection on every elastic edge** (testplan I8) applies to all internal edges now, not
  only the engine's.
- **Mutants**: the hand-made mutant set must still be caught. Mutants defined against internal
  signals of the current RTL (eg "DONE set one cycle before the last ack") are re-expressed at the
  pins/scoreboard or rebound.
- **Internal SVA** bound to current-RTL signals needs rebinding; SVA stated on the contract
  (O1, O2 at the pins) carries over.
- **New checks**: no stale grant used (O8 with run-ahead); cancellation under random delays (O5,
  D27 territory); store arbitration never loses a software write.
- **Comparison**: area, FF count, worst path per block against the current design's §11 numbers
  (same attribution lines: hw-architecture "Area and timing attribution").

## Open questions

1. Does the register store need two read ports (software and engine) to keep register access off
   the engine's grant latency, or is 1R1W with arbitration enough? Measure.
2. Ownership flag for pass-through: set by the engine at grant, or at first access? (Contract
   excludes overlap either way, D19.)
3. Is per-chunk write-back visible enough for software polling progress (O7 allows it; is any
   driver relying on per-word progress)?
4. Which of `single`/`overlap` should be written by hand in the re-design, given the lowering
   cannot yet produce `overlap` from `single`?
