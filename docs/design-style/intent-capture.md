# Design style: capture intent, let lowering choose the cycles

Status: superseded by the `fw-hdl-design` skill (agent-skills-fw-hdl); working notes, 2026-12-06, drawn from wb_dma
([../onboarding/intent-redesign.md](../onboarding/intent-redesign.md)). The skill is the maintained copy.
IP-independent.

## Why

Timing closure is a long pole. When a block's cycles are written by hand, every timing change
is a re-implementation, and verification re-verifies the designer's pipelining as well as the
function. If the source states only what the design must do, and which orderings are
observable, the lowering can spread computation across cycles, and a timing change is a
different schedule of the same checked source.

This is not HLS. The source keeps the architecture: blocks, state, ports, which work is
sequential. It stops stating cycles where nothing requires them.

## The rule

**Cycles are real only at pins.** A pin protocol (Wishbone classic, a one-cycle pulse, a level)
has cycle shape; it lives in a protocol kit or a thin pin adapter. Everything inside the chip
is described without cycles unless a requirement names one.

The requirement comes from the equivalence contract (or, for a new design, the spec): if a
relation is "latency free" or "final image", the source must not pin a cycle there.

## The five statements per block

For every block inside the pins, write down:

1. **Boundary relation.** What crosses, as transactions or tokens, and under which relation
   (E1 same operations in order, latency free; E4 final image; ...). Not pins.
2. **Ordering relations.** Each observable ordering rule as one of (process-synthesis §6.2):
   - *aligned*: the i-th on A pairs with the i-th on B (FIFO order);
   - *causal*: B not seen before A (a token from A's commit to B's issue);
   - *hazard*: ordered only on matching keys (scoreboard);
   - *reorder-then-restore*: tags and a reorder buffer.
   Plus *bounded staleness* for status readback (monotonic progress). Enforce at the latest
   observable point.
3. **State with declared access.** For each piece of state: writers, readers, and the access
   pattern: *continuous* (read every cycle by logic), *sampled* (read at an event, eg at grant),
   *indexed* (one entry at a time), *software only*. The pattern decides whether it can be flops,
   a latch array or SRAM, and where read stages can go.
4. **Pure functions.** Decode, select, next-address, reduction trees: stated as functions with
   no stage boundaries. The lowering places registers and checks against the collapsed function.
5. **Cancellation.** What abort means (stop, error, reset of a channel): what is dropped, what
   drains, what becomes visible, and in which order. The more is in flight, the more this
   covers, so state it as a rule rather than letting it fall out of the timing.

Sequential algorithms (a transfer loop) are processes (`run()`, or an untimed `always` at
module tier 3) calling APIs on ports, with their arithmetic recurrences stated as functions.

## Smells: explicit timing that probably should not be there

Look for these in a source or a design document; each is a candidate to lift.

| Smell | Usually means | Lift to |
|---|---|---|
| A `step()`/`always_ff` block that drives `valid`/`ready`/`ack` by hand inside the chip | hand-written control pins the latency | a boundary relation; let the realization be chosen |
| One-cycle pulse signals between blocks (`done`, `evt`, `start`) | an event whose timing is free | queued notification with a causal ordering |
| A struct of every register field exported as wires to consumers | state with undeclared access patterns | a store with per-field access patterns |
| An N-way mux that copies a selected entry into a consumer ("snapshot") | indexed access written as parallel access | indexed, sampled read |
| Combinational path from one block's state to another block's pin | a select derived from internal state | an ownership/status flag with a declared relation |
| "Registered next cycle" in the theory of operations, copied as a requirement | reference behavior, not contract | check the contract; usually latency free |
| A selection/arbitration function evaluated in one cycle, used once per long operation | free latency, hidden in a cycle | an API that may take cycles or run ahead (re-validate at use) |
| Counters written back to software-visible registers every cycle | progress visibility over-specified | write-back at a coarser point the contract allows |
| Two hand-written structures for "serial" and "overlapped" | an elastic edge chosen by hand | one source with an elastic edge |
| Ordering that holds only because of which cycle things happen in | implicit ordering | an explicit ordering relation |

## Procedure (breakdown of an existing design)

1. List the pins and their real cycle shape. Everything else is a candidate.
2. From the contract, list each relation and ordering rule; mark which are latency free.
3. For each block in the current design, mark every place a cycle is fixed (`step()` control,
   pulses, registered-next-cycle behavior, snapshots) and find the contract item that requires
   it. No item: it is a smell.
4. Recast each block in the five statements.
5. Map each ordering rule to a relation and an enforcement element; mark which close a cycle
   (those bound throughput; the rest only add latency).
6. Write the cancellation rule.
7. For each construct the recast needs, record whether it lowers today; where not, put a
   hand-chosen realization *behind the same interface* so the source does not change later.
8. Define the `ref` schedule (reproduces the reference's cycles) and at least one relaxed
   schedule; plan to run the existing contract-level bench on both, with stall injection on every
   internal edge.

## Verification consequences

- A bench that checks by contract (pin-level E1, memory image E4, ordering rules on traces) is
  schedule-independent and carries over unchanged. A bench that checks internal cycles does not;
  avoid writing one.
- Checks move from "this cycle" to "this relation": add stale-use checks for run-ahead decisions,
  cancellation tests under random delays, and arbitration checks for shared stores.
- Per-schedule correctness comes from the lowering's own checks (collapsed-function equivalence,
  controller templates), not from re-verifying a hand pipeline.

## What fw-hdl needs for this to lower (as of 2026-12-06)

See fw-hdl-sync `docs/design/process-synthesis.md` §0: `run()` lowering (P0-P8, in progress);
regions and engine-chosen controllers (D1-D3), ordering relations (D4), connection realizations
(S1, S3) not started. Also missing: a store construct with access patterns (flops/latch
array/SRAM), a register block from SystemRDL, notify lowering (partial). The style is still
worth writing ahead of these: the source states intent once and the lowering improves under it.

## Becoming a skill

Done 2026-12-06: these notes are now the `fw-hdl-design` skill in `agent-skills-fw-hdl/`
(`skills/fw-hdl-design/`: SKILL.md, reference/ with the five statements, smells, procedure,
verification, lowering status and a wb_dma worked example, templates/design-intent.md). The
skill is the maintained copy; this file stays as the record of where it came from. Still to do:
validate the procedure on the wb_dma re-design and fold back what it misses.
