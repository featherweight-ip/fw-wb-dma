# Batch 4 plan: close the fw vs reference PPA gap

Status: planned 2026-12-07, handed to the runner. Why: [ppa-gap-analysis.md](ppa-gap-analysis.md).
Goal: fw single within 5% of the reference on sky130hd, ideally better:
**area <= 95.7k um2 (tier A qor.json), reg-to-reg period <= 4.05 ns (`syn/buffered_report.sh`)**.
ov4/fast: shrink with data-only buffers; report area and period, no 5% target.

Rules for this batch
- Measure with the C2 recipe unchanged (state/notes/c2.md): `dfm run sky130-<row>-nr-report`,
  `syn/buffered_report.sh <row>`, `syn/area_by_block.sh <row>`. Ref rows are the baseline; do not
  change ref, its SDCs or the recipe. Logs go to files (`logs/b4/...`).
- Functional gate after every design/lowering change: `tests/fw/ov4_sweep.sh` on all three shapes
  (74 runs each; single's known arb_test1 waits=0 fail is the only allowed fail and should go away
  in S1), then `tests/fw/gl_sweep.sh` and `tests/fw/gl_equiv.sh` at the end of each step.
- Lowering edits are made in the package checkouts under `packages/` (as before) and added to
  wb_dma-plan.md "Package edits not yet upstream" with their tests. Package unit/e2e tests that
  passed before must still pass (zuspec-synth `tests/test_proc_from_core.py`, fw-hdl-fe-sv
  `tests/e2e/test_run_lower*.py`).
- Zuspec IR stays engine-neutral: no XLS-specific code.
- No commits or pushes.
- After each step, record its area/period row in the results table below.

## S0 Baseline and probes (small)
- Re-run fw single's `-nr-report`, buffered and area-by-block to confirm the C2 numbers reproduce
  from the current checkouts (`logs/b4/s0-*`).
- Record eng_c's flop list by name (grep the row's `1_2_yosys.v`) as the "before" list.

## S1 Design: narrow the regs -> engine start (src/fw/wb_dma_fw_pkg.sv)
1. regs_c: while the engine is busy, the `c_*` channel view muxes by the engine's channel
   (`eng.ch`), not by the arbiter's current pick. Register the arbiter's pick (`go`/`c_ch`) one
   clock before the engine sees it, like the reference's `ch_sel`/`pri_out`.
2. eng_c: `eng_start_t` shrinks to what is not stable while the channel runs. Static config
   (am0/am1, ptr, src/dst sel, inc bits, chk, wrb) is read live from `c_*` in run(), or by step
   into narrow locals. Initial adr0/adr1/sz may come from `c_*` too. Expected start record: about
   `{ld}` plus the channel. The engine's own state is adr0/adr1/sz/cnt and descriptor nxt/dw.
3. Apply the same to rd_c/wr_c (ov4/fast) where they share eng_start_t.
4. If run() can't read an `fw_input` (a lowering rule forbids it), stop and record the rule.
   Fall back to a step-side snapshot of only the fields that change, and add a construct-gap row
   to fw-hdl docs/construct-gaps.md: "shared state read by reference with a hold obligation".
- Gate: sweeps pass; arb_test1 waits=0 now passes on single (if not, record why).
- Measure. Expect eng_c ~20-25k, total ~100k. **Stop and report if eng_c is still > 30k.**

## S2 Lowering: remove crossing copies (packages/zuspec-synth, proc/from_core.py `Xing`, ~l.1186; passes/sync_xing_lower.py)
1. **Alias get-local and queue.** When a `from_sync` `get(x)` target local is not written before
   the next `get` is accepted, the local *is* the queue register (`run_s` == `run_starts_qd`).
   Same for `to_sync` `put(e)`: if the value is not changed while the put is pending, drive the
   crossing from the local, with no `_qd` copy.
2. **Initiator request/response registers.** Do not keep `<port>__reqs_qd`/`__rsps_qd` in front
   of an initiator that registers its pins. Drive `reqs` from FSM state and take `rsps` in the
   waiting state. Watch the B3.2 deadlock fix: an inlined from_sync port keeps
   `ready = !qv` (`api_params["slot"]`). The replacement must still let wb_initiator's comb start
   `cyc` on `rsps.ready()`.
3. **Registered vs bypass per crossing.** Default a crossing to registered: no same-cycle path
   from the producer into run(), which removes the per-state "qd or bypass" mux trees. Keep
   bypass as an opt-in (a parameter on the crossing). If nothing needs it, document it as the
   hook for latency-driven lowering. Note the cycle cost per start in the results.
4. Data-only flops: no `!rst` in their enable. Default-assign always_comb locals (c1.md loops).
- Add a unit test per change in zuspec-synth (`tests/test_proc_from_core.py`) and re-run the
  fw-hdl-fe-sv run_lower e2e set.
- Gate: sweeps + gl_equiv on all shapes. Measure: target met for single. If it is not, put the
  new critical path and the remaining eng_c flops by name in the report.

## S3 Overlapped shapes: data-only buffer
- Buffer entry = {data[31:0], err, last} (+ ld marker if needed). rd_c and wr_c each keep their
  own address/size counters. wr_c steps adr1 itself and computes the chunk-end event values.
  Descriptor loads travel as a separate event, not in every entry.
- Gate: sweeps + gl_equiv on ov4/fast; O3/O4 from testplan I8 still hold. Measure ov4/fast.
  Expect -15k / -30k from this change alone.

## S4 Confirm and write up
- Tier B (routed) runs for ref and fw single (detached, ~20 min each; pattern in state/env.md).
- Write "Batch 4 PPA closure" in wb_dma-plan.md: before/after table, what each step bought, open
  items. Update the package-edits table.

## Results

| step | row | area um2 (tier A) | eng/rd+wr um2 | eng FFs | period ns (buffered) | notes |
|---|---|---|---|---|---|---|
| C2 | ref | 91 106 | 10.1k | 198 | 3.86 | baseline |
| C2 | fw | 118 402 | 42.2k | 809 | 6.94 | |
| C2 | fw-ov4 | 203 550 | 118.8k | 2859 | 5.59 | |
| C2 | fw-fast | 251 962 | 149.6k | 3664 | 5.72 | |
