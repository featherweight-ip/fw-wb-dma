# wb_dma hardware architecture (fw-hdl)

<!-- §5 item 5.1. Guidance: agent-skills-fw-ip/skills/fw-ip-onboard/reference/05-design.md
"Hardware architecture". Separate function from timing; mark elastic edges; workarounds behind
interfaces; PPA knobs as parameters; area attribution plan. -->

Inputs: [theory-of-operations.md](theory-of-operations.md) (ToO),
[equivalence-contract.md](equivalence-contract.md) (relations E1/E4, completion points C1-C7,
ordering O1-O8), [construct-assessment.md](construct-assessment.md) (constructs and gap
decisions), src/ref/UPSTREAM.md "PPA baseline", wb_dma-plan.md decisions 2-14.

Status: design for owner review (item 5.4). Nothing here is implemented yet; statements about
what lowers are marked **checked** (by a test or the probe `tests/probe/wb_lower_probe.py`) or
**guess**.

## Summary

The new DMA keeps the reference's top-level pins and register map and splits it into seven
blocks. The register file, slaves, pass-through, interrupts and handshake logic are cycle-level
(`step()`/`comb()`, lift L1, relation E1). The transfer engine is algorithmic (`run()`, lift L2,
relation E4): it says *what* moves, not *when*. Its timing (whether reads run ahead of writes, how
much is buffered) is a set of parameters, and every edge between the engine and the rest of the
design is elastic except where an ordering obligation (O1-O8) pins it.

```
              +------------------------- wb_dma_top ---------------------------+
 WB0 slave -->| wbs0 --+--> regs <----------------- chans[N] <------+          |
              |  |     |    |  ^ cfg/status structs     ^ events    |          |
              |  |     |    v  |                        |           |          |
              |  |     |   irq --> inta_o/intb_o       arb <-- valid/pri       |
              |  |     |                                |  grant               |
              |  v     |                                v                      |
 WB1 slave -->| wbs1 --+                  +------------ engine -------------+  |
              |  |  pass-through          | ctl --> rd ==buf==> wr           |  |
              |  |  (idle only, D19)      |   \     |            |         |  |
              |  +----------------------->|    +-- port m0 / m1 (P6) ------+  |
              |                           +----------|------------|---------+  |
              |                              wbm0 (wb_initiator)  wbm1          |
 dma_req/ack/nd/rest <--> hs (per channel)       |                  |          |
              +------------------------------- WB0 master ------ WB1 master ---+
```

## Blocks

| Block | Lift / relation | Construct | Function | Owns state |
|---|---|---|---|---|
| `wbs0`, `wbs1` | L1 / E1 | hand-written WB target in `comb()`/`step()` (workaround, see below) | decode `adr[31:28] == RF_ADDR` → register access (WB0) or ack-and-drop (WB1, D18); else pass-through to the other IF's master, only while the engine is idle (D19) | ack/err registers; pass-through enable |
| `regs` | L1 / E1 | hand-written register file from docs/regs/*.rdl (workaround) | global CSR, INT_MSK_A/B, INT_SRC_A/B; per channel CSR, SZ, A0, A1, AM0, AM1, DESC, SWPTR (reads 0, decision 11); rclr, STOP pulse, DONE = !EN on write (decision 13 RTL behaviors) | all software-visible registers |
| `chans[N]` | L1 / E1 | fixed array of packed records sized by `CH_COUNT` | shadow (ARS) registers, descriptor pointer valid, EOL latch; applies engine events to channel state (DONE/EN, ERR, ARS reload, ptr valid) | non-visible per-channel state |
| `arb` | L1 / O8 | package function `grant(valid, pri, last)` + round-robin state (workaround) | highest priority level among valid channels, round-robin within a level, one grant per chunk | last grant per level |
| `hs` | L1 / E1 | `step()` per channel | sample `dma_req_i` into pending; one-cycle `dma_ack_o` on chunk done (O2); `dma_nd_i`/`dma_rest_i` as one-cycle events to `chans` | pending flags |
| `irq` | L1 / E1 | `step()` | `inta_o`/`intb_o` = registered OR of mask & source (O1) | output registers |
| `engine` | L2 / E4 + O1-O6 | `run()` processes calling the bus through ports (P6) | per grant: descriptor fetch (IF0, 4 words, O6), chunk of word copies with AM wrap, SZ_WB write-back (D14), counter write-back (UPDATE), done/err/chunk events | nothing software-visible; counters are `run()` locals |
| `wbm0`, `wbm1` | L1 / E4 | `fw-proto-wb` `wb_initiator` (kit, lowers: **checked**) | drive WB master pins for the engine's `access()` calls, and for pass-through when idle | kit-internal |

### Engine inside

The engine's function is one loop (construct assessment "Behavior"):

```
loop {
  wait (!paused);
  (ch, cfg) = arb_grant();                 // blocking; snapshot of the channel's registers
  if (cfg.use_ed && !cfg.ptr_valid) desc = fetch_desc(ch);   // 4 reads on IF0 (O6)
  for each word in chunk:
      d = m[cfg.src_if].access(a0, read);  // O4: write uses d, so it follows its read
      m[cfg.dst_if].access(a1, write, d);
      a0 = next_addr(a0, am0, inc_src); a1 = next_addr(a1, am1, inc_dst);
      on err or stop: abort(ch); continue loop     // O5
  update(ch, a0, a1, tot_left);            // counters back to regs; chunk_done/done events (O1, O2)
  if (sz_wb) write_back(ch);               // acked before C3 (O6)
}
```

It is built as three processes so the same function can run serial or overlapped:

- `ctl`: grant, descriptor fetch, per-chunk bookkeeping, UPDATE, events. Issues word jobs
  `(src_if, a0, dst_if, a1)` to `rd`; waits for `wr`'s "chunk drained" before emitting events.
- `rd`: one `access(read)` per job on the source port, pushes `(dst_if, a1, data, err)` into `buf`.
- `wr`: pops `buf`, one `access(write)` per entry on the destination port; reports acks/err to `ctl`.

With `ENG_MODE = single` the three collapse into one `run()` (read, then write, then next word),
which is the reference's dataflow. `ENG_MODE = overlap` keeps them apart with `buf` of depth
`BUF_DEPTH`.

**Bus access: port (P6), not the decision-14 workaround.** Decision 14 said the engine should
extend `wb_initiator` and talk to it with std put/get records until P6 landed. P6 is built
(item 4.6, 2026-12-06): an engine whose `run()` calls `wb_initiator` through a bound port lowers
to one wired module, lint clean (**checked**, probe `eng_top`; fe-sv `test_run_lower_p6`). The
design therefore uses ports `m0`, `m1` of type `wb_proto_if #(32,32)` bound to `wbm0.t`,
`wbm1.t`. Why: it is the construct the assessment selected, the engine code reads as
`access()` calls instead of request/response records, and the same `run()` can be bound to host
memory in the SW model (decision 8). The put/get form stays the fallback for any case below that
fails to lower; because both forms sit behind the same `access()` call in `rd`/`wr`, switching is
local to those two processes.

Open lowering questions for P6, to check in the first engine increment (§8), each a **guess**:

1. Two ports of one caller bound to two instances of the same callee type (`m0`→`wbm0`,
   `m1`→`wbm1`). The P6 inliner keys bindings by (caller type, port), so this should work; not
   tested.
2. Two processes calling the same port (`rd` and `wr` both on IF0 for an IF0→IF0 copy in
   `overlap` mode). The kit API is one blocking `access()` with one access outstanding, so the
   calls need a 2:1 sharing point per IF. Plan: a per-IF access mux in `step()` with the writer
   first (it frees `buf`, so no deadlock); if a mux component cannot itself be a P6 callee, the
   mux takes put/get records (the decision-14 form) only at that point.
3. Pass-through and engine sharing one `wb_initiator`: pass-through is pin-level, so `wbs` drives
   the master pins through a mux in front of `wbm*` that selects pass-through only when the
   engine is idle (C7). An assertion checks they never overlap (D19 is outside the contract).

Answers from the first engine increment (I3, single mode; tests sw_dma1, sw_dma2, am_wrap,
reg_rw_all pass, plain and with random waits):

1. **Works.** `eng_c` ports `m0`/`m1` bound to `wbm0`/`wbm1` (two `wb_initiator` instances of one
   type) lower and both buses carry engine traffic.
2. **Not yet tested**: one `run()` makes all accesses in `single` mode, so the 2:1 sharing point is
   still open for `overlap` (I8). Found instead: an inlined callee's response port (`from_sync`)
   must keep a 1-deep slot (`ready` = slot empty). Without it `ready` was "a get is waiting", the
   kit initiator waited for that `ready` before starting `cyc`, and `run()` waited for the put to
   be taken: a deadlock. Fixed in zuspec-synth (`Xing.slot`, uncommitted package edit).
3. **Works as planned**, placed in `wbs_c` `comb()`: the engine's pins win when its `cyc` is high
   (busy = `wbm<n>` `cyc`), else pass-through. The no-overlap assertion is not written yet.

Timing (guess, not measured): an engine bus access takes about 2 clocks more than the
reference's; not tuned, by the latency-insensitive goal (timing is adjusted at lowering).

## Function and timing: the edges

An edge is **elastic** when extra stages or a FIFO on it cannot change any compared result.
Each edge, its ordering obligation, and what the knobs may do to it:

| Edge | Elastic? | Pinned by | What may change |
|---|---|---|---|
| `regs` → `arb`/`engine` (channel enable, config snapshot) | yes | — (start latency is a measured metric, not compared) | register stage on the snapshot (`ARB_REG`) |
| `arb` → `ctl` grant | yes, at chunk boundaries | O8 (which channel; equal-priority order free) | registered or combinational grant |
| `ctl` → `rd` jobs | yes | O3: no read of a source beyond the current granted chunk (no speculative reads); O5: none after ERR is visible | job queue depth |
| `rd` → `wr` data (`buf`) | yes | O4: write of a word after its read returns (by construction: `wr` only has data `rd` pushed) | `BUF_DEPTH`; `single` = no buffer |
| `rd`/`wr` → `wbm*` (`access()`) | yes | E4; O3 for INC=0 ranges keeps per-range order and count (one access per word, in order per port) | outstanding/back-to-back issue inside the kit |
| `wr` → `ctl` drained, `ctl` → `chans` events | **no reordering** | O1, O2: chunk_done/done/err only after every write of that chunk is acked; O6: SZ_WB acked before C3 | delay only (extra stages fine) |
| `chans` → `regs` status, `regs` → `irq` | yes (delay only) | O1, O7 (progress monotonic) | output register stage |
| `hs`: `chunk_done` → `dma_ack_o` | yes (delay only) | O2: one pulse per chunk, same sequence | delay |
| `wbs*` → `regs` (register access) | yes (latency) | E1: same data and side effects per access, in order | ack latency (`SLV_ACK_REG`) |
| `wbs*` → other IF master (pass-through) | yes (latency) | E1, only at C7 | combinational or registered (`PT_REG`) |
| abort (STOP, `err_i`) → `rd`/`wr` | **no** | O5: no new access for the transfer once ERR is visible | — : `rd`/`wr` check abort before each issue; `buf` is flushed |

Not elastic anywhere: the order of accesses to INC=0 (non-memory) ranges (O3), and "events after
acks" (O1/O2/O6). The engine keeps both by construction: one issuing process per direction, in
word order, and `ctl` waits for `wr`'s drain before any event.

## PPA knobs

All are elaboration-time parameters of `wb_dma_top`. "Contract" says which settings keep the
design inside the signed-off contract (all of them do, by the edge table; the reference's cycle
counts are only matched by the `ref` shape).

| Knob | Values | Trades | Expected direction | Contract |
|---|---|---|---|---|
| `CH_COUNT` | 1-31 | area (channel state, regs, arbiter width) | area ~linear in N | configuration (decision 2) |
| `PRI_SEL` | 0,1,2 (2/4/8 levels) | arbiter area and depth | more levels: more area, longer grant path | configuration; 3 excluded (D22) |
| `CH_CONF[n]` | EN, ARS, ED, CBUF bits | removes shadow, descriptor, AM logic per channel (generate-if, not tie-off) | each bit off saves area | configuration |
| `RF_ADDR` | 4 bits | none | — | configuration |
| `ENG_MODE` | `single`, `overlap` | cycles/word vs area (two processes, mux, buffer) | `overlap`: fewer cycles/word when src and dst are on different IFs; same-IF copies stay bus-bound | E4: free |
| `BUF_DEPTH` | 1-16 (overlap) | FFs vs read-ahead | deeper: more FFs, hides more wait states | E4 + O3 (never past the chunk) |
| `ARB_REG` | 0/1 | period vs start latency / chunk turnaround | 1: shorter grant path, +1 cycle per grant (reference registers it) | free |
| `SLV_ACK_REG` | 0/1 | period on decode → regs path vs register access latency | 1: +1 cycle per register access | E1, latency free |
| `PT_REG` | 0/1 | the reference's combinational IF0↔IF1 pass-through path vs a cycle of latency | 1: breaks a cross-IF path, adds a cycle each way | E1, latency free |
| `RESET_DATA` | 0/1 | reset on address/size/shadow/counter registers (reference has none, D11) | 0: smaller flops | free: unreset registers compared only after a write |

### Shapes

| Shape | Settings | Purpose |
|---|---|---|
| `ref` | 4 ch, 4 levels, conf 4'hf; `single`, `ARB_REG=1`, `SLV_ACK_REG=1`, `PT_REG=0`, `RESET_DATA=0` | the measured point (decision 2) with the reference's dataflow; timing oracle: its cycle counts are compared with the reference re-measured on the same kit targets (decision 12) |
| `overlap4` | `ref` config; `overlap`, `BUF_DEPTH=4` | throughput point for IF0→IF1 copies |
| `fast` | `ref` config; `overlap`, `BUF_DEPTH=8`, `PT_REG=1` | period and throughput; the routed comparison against the reference's 5.19 ns |
| `small` | 1 ch, 2 levels, conf 4'h1; `single` | minimal area (decision 2 "minimal") |
| `max` | 31 ch, 8 levels, conf 4'hf; `single` | stretch configuration (decision 2) |
| `ch8l8` | 8 ch, 8 levels, conf 4'hf; `single` | stretch configuration (decision 2) |

PPA targets are not set yet (plan: "Points to reach: to decide by §11"); the baseline to beat is
the reference at the `ref` configuration: tier A 91 106 um2 / 1 987 FF, reg-to-reg 5.49 ns; tier B
routed 101 043 um2, 5.19 ns, 30.2 mW (src/ref/UPSTREAM.md "PPA baseline").

## Workarounds behind interfaces

Each workaround (decision 14) sits behind an interface that the missing construct would also
present, so replacing it touches only that block.

| Workaround | Interface the rest of the design sees | Replaced by | What changes on replacement |
|---|---|---|---|
| Hand-written register file `regs` | slave side: one register-access request/response per WB access (address, we, data → data, side effects); hardware side: packed structs `ch_cfg_t[N]` (fields from docs/regs/wb_dma_ch_regs.rdl), `glb_cfg_t`, and event inputs `ch_evt_t[N]` (`chunk_done`, `done`, `err`, counter write-back, descriptor load) | register block generated from SystemRDL (gap "SystemRDL register block") | `regs` only; struct field names follow the RDL so the generated block can produce them |
| Arbiter as a package function | `arb`: `valid[N]`, `pri[N]` in; `gnt_vld`, `gnt_ch` out; `advance` (chunk done) in | std arbiter element (gap "Arbiter element") | `arb` only |
| Hand-written WB targets `wbs*` | `fw-proto-wb` pin bundle on the outside; register-access request/response on the inside | kit `wb_target` once an unbound/bound-to-step target lowers (today `wb_target` alone gives FW-E-RUN-UNBOUND-API: **checked**) | `wbs*` only; kit protocol monitor checks the pins either way |
| Engine bus access | `access()` calls in `rd`/`wr` on `wb_proto_if` ports | already the target construct (P6) | — ; put/get fallback is local to `rd`/`wr` (and the per-IF mux, question 2) |
| Events as signals | one-cycle `ch_evt_t` fields from `ctl` | `fw_sync_notify` where it lowers (gap "Notify lowering") | `ctl` and `chans` |

## Area and timing attribution

Synthesis keeps these blocks as separate hierarchy (no flatten across them) so each gets its own
area, FF count and worst path line in the PPA report:

| Line | Instances | Expected share (guess, from the reference's structure) |
|---|---|---|
| `regs` | register file incl. per-channel registers | largest: ~1 000 of the reference's 1 987 FFs are channel registers at 4 ch |
| `chans` | shadows, descriptor state | grows with `ARS`/`ED` |
| `arb` | arbiter | small; grows with `CH_COUNT` × `PRI_SEL` |
| `engine` (`ctl`, `rd`, `wr`, `buf`, per-IF mux) | transfer engine | the L2 part; `buf` grows with `BUF_DEPTH` |
| `wbm0`, `wbm1` | kit initiators | small |
| `wbs0`, `wbs1` (+ pass-through) | slaves, decode | small; holds the pass-through path |
| `hs`, `irq` | handshake, interrupts | small |

The reference is flattened today (`syn/slang_flat.py`). For a like-for-like table, §11 also
synthesizes the reference with its modules kept (`wb_dma_rf`, `wb_dma_ch_rf`, `wb_dma_ch_sel`,
`wb_dma_de`, `wb_dma_wb_if`) and maps them to these lines (rf/ch_rf → `regs`+`chans`, ch_sel →
`arb`, de → `engine`, wb_if → `wbm`/`wbs`). Timing lines: worst reg-to-reg path per block, plus
the cross-block paths `wbs`→`regs`, `arb`→`engine` and IF0↔IF1 pass-through.

## Risks

- P6 open questions 1-3 above (two bound ports, one port shared by two processes, pass-through
  mux): checked in the first engine increment; fallback per question is stated.
- fe-sv `run()` subset: the engine must stay within what lowers (no `fw_time`; fixed arrays).
- Kit `wb_initiator` adds at least one wait state per access (external-dependencies.md "Timing
  differences"), so `ref` will not match the reference's zero-wait cycle counts; it is compared
  with the reference re-measured on the same targets (decision 12).
