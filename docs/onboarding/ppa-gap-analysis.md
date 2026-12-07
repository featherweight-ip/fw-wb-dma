# wb_dma fw vs reference: PPA gap analysis and path to within 5%

Status: analysis, 2026-12-07. Inputs: C2 results (`.wpk/runs/c588e6c2-*/state/notes/c2.md`),
`logs/c2-*-area.txt`, `logs/c2-fw-buf.log`, emitted RTL `rundir/org.fwip.wb_dma.fw-emit/eng_c.sv`.
Builds on [ppa-opportunities.md](ppa-opportunities.md). Estimates are marked **guess**.

## Target

| | ref | fw single now | within 5% means |
|---|---|---|---|
| area (tier A) | 91.1k um2 | 118.4k (+30%) | <= 95.7k |
| reg-to-reg period (placed, buffered) | 3.86 ns | 6.94 ns (+80%) | <= 4.05 ns |

Registers + arbiter (71.4k vs 71.1k) and bus IFs (6.7k vs 7.2k) are already at parity, so
**the whole budget is the engine**: eng_c must go from 42.2k to about 15k (ref `de` is 10.1k).
To beat the reference it needs to be under ~10k. The ov4/fast shapes are throughput shapes; judge
them on area per word/cycle, not against the reference's area.

## Where the engine's area goes (fw single)

eng_c: 809 flops (~17.4k um2) + ~25k um2 combinational. Reference `de`: 198 flops, 10.1k total.

| state in emitted eng_c.sv | bits | what it is |
|---|---|---|
| `run_starts_qd` | 171 | holding register of the `starts` crossing (whole `eng_start_t`) |
| `run_s` | 98 | run()'s local copy of the same start record after `get` |
| `run_e` | 109 | run()'s working record (counters + event fields) |
| `run_evs_qd` | 78 | holding register of the `evs` crossing (copy of `e` at `put`) |
| `run_m0/m1__reqs_qd` | 2 x 64 | request holding registers in front of the initiators |
| `run_m0/m1__rsps_qd` | 2 x 33 | response holding registers |

So the channel start state is held **three times** (`starts_qd`, `run_s`, and `run_e`), the
event once more, and every bus call has a request/response register in front of an initiator.
About 450 flops are crossing/plumbing, not design state. The reference has none of this: `de`
reads the selected channel's registers in place and keeps only adr0/adr1/size/chunk counters.

The combinational excess comes from the same source. Every crossing has a same-cycle **bypass**
(`starts_data`) as well as its holding register, and the lowering muxes "register or bypass" for
every field at every FSM state that may read it (see `run_t134`, `run_t140`: 10-deep `?:` trees
per bit, ~460 temporaries in total).

## Where the timing goes

Critical path (6.82 ns arrival, 31 stages): `regs.csr_r` -> regs comb (priority arbiter + channel
mux) -> eng step comb (`starts.give`) -> **bypass into run()** -> state/bypass mux trees ->
address select -> `run_m0__reqs_qd`. Choosing a channel, building the start record and issuing the
first bus request all happen in one clock. The reference registers the arbiter result
(`ch_sel`/`pri_out`) and starts `de` a clock later; its own limit is the register read mux (3.86 ns),
which fw shares at parity.

Side note (**guess**, not verified): the single-shape `arb_test1 waits=0` failure is noted as "ref:
grant moves a clock late". Cutting this path with a register would give the reference's timing
and may fix that test too.

## What will not close it

**Different synthesis settings.** ABC scripts, retiming or ORFS area/speed modes would apply to
the reference too, and would recover only a few percent. They cannot remove the redundant copies.
`starts_qd`, `run_s` and `run_e` are not cycle-equivalent, so `opt_merge` and `opt_dff` cannot
merge them. They differ only in *liveness*: `starts_qd` is dead after `get`, and `run_s` is dead
before it. Reusing a register by liveness is a job for the compiler (the lowering), not for
synthesis.

## Path forward, in order

### 1. Design change at the regs/eng boundary (fw source; recovers most of the area and confirms the diagnosis)
- Narrow `starts` to `{ch, ld}`. Make regs_c mux by the *engine's* channel while it is busy, as
  the reference holds `ch_sel`. Then the engine reads the static config (am0/am1, ptr, sel/inc
  bits, chk) live from `c_*`. It is stable while the channel runs, so it needs no copy.
- Keep only adr0/adr1/sz/cnt (+ read word, nxt/dw for descriptors) as engine state, as `de` does.
- This removes ~171 + ~60 flops and most of the bypass mux width. **Guess**: eng_c drops to
  ~20-25k, and the total to ~100k (+10%).

### 2. Lowering fixes in fw-hdl/zuspec (generic; they help every IP)
1. **Crossing storage aliasing.** A `get(s)` into a local should *be* the crossing's holding
   register (or the local should be), not a second copy. The same applies to `put(e)` when `e` is
   not written again before the put is accepted.
2. **No per-call req/rsp registers in front of an initiator** that already registers its pins.
   Drive the initiator's request from FSM state, and consume the response in the state that
   waits for it.
3. **Registered vs bypass per crossing, chosen by the lowering**, not fixed. Default to
   registered (it cuts the arb -> engine path to the reference's structure). Allow a bypass only
   where a latency constraint asks for it. This is the latency-insensitive goal: the design states
   the ordering, and the lowering places the cycles.
4. Small but real: no `!rst` in the enable of data-only flops; default-assign always_comb
   locals (the c1.md loops).
- **Guess** after 1+2: engine ~250-300 flops, ~12-15k um2, total within 5%. After 2.3 the period
  is bound by the register read mux, at ~3.9 ns, at parity.

### 3. Overlapped shapes
- Data-only buffer entries (32 + err + last). Reader and writer each keep their own address
  counters, so the writer steps adr1 itself instead of carrying 201 bits per word. This saves
  ~15k (ov4) and ~30k (fast) and removes the 804/1608 enable fanout.

### 4. Confirm with routed numbers
- Tier B (routed) for ref and fw single after steps 1-2. Tier A/placed only so far.

## Do we need to uplevel constructs?

Yes, but narrowly, and not toward HLS:
- **Shared state read by reference with a hold obligation.** The engine reads "the channel I own"
  while regs promises it is stable, instead of copying it into a message. Passing it by value is
  what triples the state today. This is the missing construct.
- **Elastic crossings.** `from_sync`/`to_sync` should state ordering only, and the lowering
  should pick depth (0/1) and bypass vs registered from timing. Today it emits both (register +
  bypass + per-state mux).
- Everything else (step/comb register file, initiators) is already at parity and needs no change.

Suggested first experiment: step 1 alone, re-run `sky130-fw-nr-report`, `syn/buffered_report.sh fw`
and `syn/area_by_block.sh fw`. If eng_c lands near 20-25k with the expected flop list, the
diagnosis holds and the lowering work (step 2) is justified.
