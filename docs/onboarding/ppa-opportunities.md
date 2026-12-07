# wb_dma PPA opportunities

Status: assessment, 2026-12-06. Input to §11 and to the shape/knob list in
[hw-architecture.md](hw-architecture.md) "PPA knobs". Nothing here is implemented; numbers
marked **guess** are estimates from the reference's structure, the rest are measured.

Scope: places in the *design* where latency can be traded for Fmax, or structure for area,
without leaving the signed-off contract ([equivalence-contract.md](equivalence-contract.md)).
Parameters/configuration are out of scope here. Special attention to logic the design captures
with explicit cycle timing (`step()`/`comb()`, one-cycle event signals, fixed-latency handshakes)
where the contract does not require it.

## What the reference tells us

From the sky130 runs (src/ref/UPSTREAM.md "PPA baseline"; `rundir/*sky130-ref*-report/1_report.log`):

| Path (routed, 5.5 ns) | Arrival | What it is |
|---|---|---|
| `slv0_adr[3]` → `wb_rf_dout[19]` | 5.80 ns, slack +0.32 | WB0 slave address → register-file read mux → read data register. **Worst reg-to-reg path.** |
| `de.state[8]` → `wb0s_data_o[24]` | 4.09 ns, slack +0.31 (with 20% output delay) | engine state → pass-through/slave data mux → output pin |
| `rst_i` → everything | tier A WNS -6.27 ns | unbuffered reset fanout to ~2 000 FFs; buffered away in tier B |

Area: 1 987 FF at 4 channels; ~1 000 of them are per-channel registers (**guess**, hw-architecture
"Area and timing attribution"). Clock power is half the total (14.5 of 30.2 mW), so FF count is
also the main power lever.

So the two levers that matter are: **the register read path** (Fmax) and **per-channel register
storage** (area, clock power). The engine datapath itself is not on the critical path in the
reference.

## Contract freedom (what may move)

- E1 interfaces (WB0 slave, pass-through, req/ack, interrupts): **latency free**, order and data fixed.
- E4 engine traffic: final memory image only, under O1-O8.
- O7: a register read mid-transfer may return any value the reference showed during the transfer
  (progress monotonic). Counters need not be visible per word.
- `dma_nd_i`/`dma_rest_i` are only driven in the chunk-boundary window (contract exclusions), so
  their effect needs no particular cycle.

Almost nothing in the contract pins a cycle. The cycle pinning that exists in the design comes
from how the design is written, not from what is required.

## Explicit timing in the design that the contract does not require

| # | Where | How it is pinned today (design) | What the contract needs | Relaxed form | Impact |
|---|---|---|---|---|---|
| T1 | `wbs*` → `regs` read | hand-written WB target in `comb()`/`step()`; decode, field mux and ack in a fixed cycle (reference: 3 edges) | E1: same data and side effects, in order; latency free | slave as a latency-insensitive request/response to a register-access API; the register read is a lookup whose stage count the lowering picks | **Fmax**: this is the reference's worst path. One stage between decode and the field mux, or a two-level mux, removes it as the limiter (**guess** -1.5 to -2 ns). Costs ~32-40 FF and 1 cycle per register access. |
| T2 | `regs` storage | every register a flop, readable in parallel by `regs`, `arb`, `engine`, `irq`; `ch_cfg_t[N]` structs exported as wires | Parallel access needed only for the few bits the arbiter and interrupt logic read every cycle (EN, pri, pending, int masks/sources). Wide fields (A0, A1, AM0, AM1, SZ, DESC, ARS shadows) are read by software (latency free) and by the engine once per grant | split per channel: **control bits** stay flops; **wide fields** go into an indexed array with one read and one write port (latch array or small SRAM), read by the engine at grant time and by the slave | **Area and clock power**: the largest lever. ~6-9 x 32 bits per channel move out of flops (**guess** 70-80% of the ~1 000 channel FFs at 4 ch, more at 31 ch). Removes the N-way snapshot mux into the engine. Costs: grant → engine start gains the array read latency (1-2 cycles); register access may arbitrate with engine reads/writes on the array port. See fw-hdl-sync docs/design/memory-crossover-sky130.md for where latches/SRAM beat flops on sky130. |
| T3 | engine → `regs` counter write-back | `update(ch, a0, a1, tot_left)` per chunk (already relaxed vs the reference, which updates per word) | O7 progress monotonic | keep per chunk (or per N words as a choice); never per word | **Area/power**: makes T2 possible (one write per chunk, not per word); fewer toggles in the register flops. Already in the design; keep it a stated intent, not an incidental detail. |
| T4 | `arb` | package function `grant(valid, pri, last)` evaluated in one `step()` | O8: priority order at chunk boundaries; equal-priority order free | arbitration as a request/grant API that may take several cycles, and may run *ahead* during the current chunk (the next grant is computed while words move) | **Fmax**: N x levels priority + round-robin is a wide one-cycle path at 31 ch / 8 levels (**guess**: becomes the limiter at `max`). Pipelined, it is off the critical path. **Throughput**: running ahead hides chunk turnaround (reference: 4 cycles per chunk), which dominates hardware-handshake transfers with small chunks. Must re-check validity at the boundary (a channel can be disabled or stopped meanwhile). |
| T5 | `ctl` → `chans` events | one-cycle `ch_evt_t` signals (`chunk_done`, `done`, `err`, descriptor load) | O1/O2/O6: events after the acks; delay free | events as queued notifications (the "Notify lowering" gap) | **Fmax**: decouples the engine's last-ack logic from the channel-state update and interrupt source logic (one cross-block path fewer). Small area. Today they are explicit wires only because `fw_sync_notify` does not lower. |
| T6 | `hs` | `dma_req_i` sampled into pending; `dma_ack_o` a one-cycle pulse on chunk done | O2: one pulse per chunk, in order; timing free | ack issued from a queue of chunk-done events | Small. Lets `hs` sit behind T5's queue rather than sampling the engine's state directly. The pulse width stays one cycle (that is pin shape, E1). |
| T7 | `irq` | registered OR of (mask & source) over all channels | O1: rises after acks; latency free | output stage count free; OR tree pipelined | Small at 4 ch; matters at 31 ch. One more register stage is allowed (reference already 3 cycles last-ack → `inta_o`). |
| T8 | pass-through | combinational IF0 ↔ IF1 through the slave mux (reference); `PT_REG` knob | E1, latency free; only while the engine is idle | registered pass-through; and make the "engine idle" select a registered flag, not decoded engine state | **Fmax**: the reference's second path (`de.state` → `wb0s_data_o`) is this mux select. A registered idle flag takes engine state off the pin path even without `PT_REG`. Costs one cycle per pass-through access if registered. |
| T9 | per-IF access mux (`overlap`) | in `step()`, writer first | none beyond O3/O4 per port | arbitration owned by the lowering with the processes | Small; mostly a correctness simplification. Lets the lowering merge it with the kit initiator's own registers. |
| T10 | `wbm*` kit initiator | one access outstanding, at least one wait state per access (external-dependencies.md) | E4: bus-cycle shape free | back-to-back issue (no idle cycle between accesses; still classic Wishbone B3 pins) | **Throughput**: up to ~2x for copies on one IF (**guess**). Kit change, not a design change. Pins are fixed, so B4 pipelined mode is out. |

## Inside the engine (already untimed, but watch the recurrences)

The engine is a `run()`, so its cycles are not written down. Two recurrences will still bound
it after lowering and are worth shaping by hand in the source:

- **Address update with AM wrap**: `next_addr(a, am, inc)` is a 32-bit add plus mask/merge per
  word, feeding the next access address. It is on the loop-carried path; it can be computed one
  word ahead (the next address is known when the current access is issued).
- **Chunk/total count and last-word detection**: decrement then compare-to-zero per word. A
  precomputed "last" flag (compare against 1, registered) removes the compare from the loop.

Neither is on the reference's critical path; both become relevant once T1 and T8 are fixed and
the engine's per-word loop is what is left at a target period below ~5 ns (**guess**).

Area inside the engine: in `single` mode the engine holds one set of counters (A0, A1, TOT, CHK:
~4 x 32 FF). The reference keeps live counters per channel in the register file; the design's
local-counter form is already the cheaper one.

## Other area levers (not timing related)

- **Reset**: datapath and configuration flops need no reset where the contract compares them only
  after a write (decision 13, D11). Non-reset flops are smaller (`dfxtp` vs `dfrtp`) and shrink
  the `rst_i` fanout that limits tier A. Applies to T2's control flops; moot for array storage.
- **Descriptor fetch** writes four words into the channel's wide fields; with T2 these are four
  writes into the array, not four 32-bit flop banks per channel.
- **ARS shadows** duplicate A0/A1/SZ per channel; in the array form they are extra rows, not
  extra flops.

## What relaxing the explicit cyclization would cost

- **Cycle comparison against the reference is lost** for any relaxed form. That is expected: only
  the `ref` shape is the timing oracle (decision 12); the others are compared by E1/E4 and O1-O8,
  which the bench already does.
- **More obligations become structural**: once events are queued (T5) and arbitration runs ahead
  (T4), O1, O2 and O8 are no longer true by the cycle they happen in; they must be enforced by
  ordering (events after drain; grant re-validated at the boundary). The SVA list in the
  contract (O1, O2 on new RTL) covers them; T4 needs an added check that a stale grant is never used.
- **Abort (O5) gets wider**: the more is in flight (array reads, run-ahead grants, queued
  events), the more there is to cancel on STOP or `err_i`. This is the area of the D27 bug in
  the reference (stop mid-chunk); a relaxed design should define abort as "drain or drop
  everything for that channel, then raise ERR", and test it under random delays.
- **Construct gaps**: T1 needs the WB target to lower (today `wb_target` alone fails with
  FW-E-RUN-UNBOUND-API) or a latency-insensitive hand-written slave; T2 needs an indexed-store or
  memory construct that lowers to a latch array/SRAM (fe-sv: fixed arrays only; class arrays do
  not lower, per fw-hdl-sync's benchmark); T5 needs notify lowering. T4, T6-T9 are expressible today.

## Ranking

| Rank | Item | Why first |
|---|---|---|
| 1 | T1 register read path | the measured Fmax limiter; small, local change |
| 2 | T2 + T3 register storage as an array | the largest area and clock-power lever; grows with `CH_COUNT` |
| 3 | T8 registered idle select / pass-through | the measured second path |
| 4 | T4 run-ahead arbitration | Fmax at large configurations; chunk turnaround |
| 5 | T10 back-to-back kit accesses | throughput; kit work |
| 6 | T5-T7, T9, engine recurrences | small each; mostly enablers |
