# W6 results: generated wb_dma vs the reference (sky130hd)

Rows (plan `dma-plan.md` §4): `ref` is the reference `wb_dma_top` (freecores/wb_dma 56126339);
`rtl` is the fw-hdl DMA lowered to SystemVerilog (`src/rtl`, the plan's `rtl-single`: one access in
flight, read then write, as the reference). Both rows have 4 channels.

- **Tier A (post-synthesis)**: ORFS yosys + OpenSTA, unplaced, 10 ns target, 20% I/O delays, tt corner.
  A clock grid (5..22 ns, STA only on the same netlists) gives each row's best period.
- **Tier B (placed and routed)**: full ORFS to Finish at 40% utilization, STA on the routed design.
  `ref` at its own best period (5.5 ns) and at 12.5 ns; `rtl` at 12.5 ns, its own best.
- **Power**: OpenSTA on each routed design, activity from a zero-delay gate-level simulation of that
  row's own routed netlist (all pins but 2 annotated). Workload: the reference bench `+test=power`
  = `sw_dma1` sweep then `hw_dma2` (`+quick=2`), averaged over the whole run, VCD at the row's period.
- **Equivalence gate**: every netlist (both tier-A netlists and all three routed netlists) passes the
  12 reference bench tests at gate level; the lowered RTL also passes `rtl-eq` (180 side-by-side
  cases against the reference) and `rtl-smoke` (13/13).

"um2·ns/word" = area x achieved period x cycles per word (area-time, lower is better).

## 1. Placed and routed (tier B)

| row | clock ns | achieved ns | area um2 | cells | FF | cyc/word | um2·ns/word | power mW | workload cycles | energy uJ |
|---|---|---|---|---|---|---|---|---|---|---|
| ref (own best) | 5.5 | 4.89 | 99 592 | 9 136 | 1 987 | 2 | 974 167 | 29.20 | 257 023 | 41.3 |
| ref | 12.5 | 8.00 | 98 777 | 9 064 | 1 987 | 2 | 1 581 364 | 12.75 | 257 023 | 41.0 |
| **rtl** | 12.5 | **12.78** | **255 072** | **35 109** | **2 817** | **2** | **6 522 092** | **26.00** | **256 687** | **83.4** |

rtl misses its 12.5 ns clock by 0.28 ns after routing (tier A predicted 12.1 ns).
Energy = power x workload cycles x clock period.

Power split (sequential / combinational / clock, mW): ref@12.5 6.29 / 0.45 / 6.01;
rtl@12.5 9.27 / 5.06 / 11.67. The rtl's combinational power is 11x the reference's.

## 2. Post-synthesis (tier A)

| row | area um2 | cells | FF | period at 10 ns SDC (ns) | reg-to-reg period (ns) |
|---|---|---|---|---|---|
| ref | 90 689 | 8 673 | 1 987 | 16.27 | 5.32 |
| rtl | 239 886 | 35 912 | 2 817 | 12.11 | 12.11 |

The reference's full-SDC period is its unbuffered `rst_i` fanout (recovery path); tier B's repair
buffers it, which is why routed ref meets 5.5 ns. The reg-to-reg column is the fair tier-A period.

## 3. Cycles per word

Software DMA with zero-wait memories: **2 cycles per word on both rows** (reference measured in W1,
`tests/ref/README.md`: (518 − 6) / 256; Compare's cyc/word column uses 2 for both rows).
On the power workload the rtl takes 256 687 cycles, the reference 257 023 (rtl 0.13% fewer): cycle parity.

## Verdict against the §4 parity row (`rtl-single`, vs `ref` at its own best period)

| axis | target | result | judged |
|---|---|---|---|
| Area (routed) | within +10% | +156% (255 072 vs 99 592 um2); +158% at the same 12.5 ns | **miss** |
| Period (routed) | within +5% | +161% (12.78 vs 4.89 ns); tier A reg-to-reg +128% (12.1 vs 5.3 ns) | **miss** |
| Throughput | identical cycles per word | 2 vs 2; workload −0.13% cycles | **met** |
| Flip-flops | reported | +42% (2 817 vs 1 987) | — |
| Area-time | reported | 6.7x vs ref@5.5; 4.1x at the same 12.5 ns | — |
| Power / energy | reported | 2.04x power and 2.03x energy at the same 12.5 ns | — |
| Equivalence | every row passes | all netlists 12/12 at gate level; rtl-eq 180 cases | **met** |

**Parity is not reached.** The generated DMA is functionally equivalent and cycle-exact in
throughput, but 2.6x the area, 2.6x the period and about 2x the energy of the hand-written reference.

## Where we lose (to work on in W7a)

- Area: 3.9x the cells for 1.4x the flip-flops, so the excess is combinational logic. Not yet
  attributed; the first suspect is the lowered crossing logic (`step_xing`, a 4x333-bit
  per-channel shadow `ch__xs`) and the channel-select muxes it feeds (a guess, to check in W7a).
- Period: rtl's worst path is reg-to-reg 12.1 ns (reference 5.3 ns).
- Power follows area: combinational 11x, clock tree 1.9x (more flops and a bigger die).
- Limits of the evidence: one configuration (4 channels), tt corner only, one utilization (40%),
  one workload, open tools only. The 8-channel stretch rows were not run.

## W7a: after the area work (tier A only; tier B and power not rerun)

The tables above are the W6 measurement. W7a cut the generated row's tier-A area to 1.49x and its
reg-to-reg period to 1.23x the reference's; every step kept rtl-smoke 13/13, fw-hdl smoke 31/31
and the synthesized netlist 12/12 at gate level.

| change | rtl area um2 | x ref | cells | FF | reg-to-reg (ns) |
|---|---|---|---|---|---|
| W6 (start) | 239 886 | 2.65 | 35 912 | 2 817 | 12.11 |
| zuspec-synth: registers kept as bit runs, not one ite tree per bit; arm merge on shared subtrees | 172 324 | 1.90 | 22 417 | 2 785 | 12.15 |
| bridge: register-file updates done per channel (fixed index), not read-mux / write-back | 152 609 | 1.68 | 19 269 | 2 777 | 12.12 |
| bridge: the engine's data-source bit read per channel, not `ch[de_ch]` (a shifter over all of `ch`) | 141 457 | 1.56 | 18 441 | 2 777 | 11.88 |
| bridge: engine state `de_fetch/idle/wb/ch/bc` narrowed from 32-bit int to 2-6 bits | **135 073** | **1.49** | 16 948 | 2 662 | **6.56** |
| ref | 90 689 | 1 | 8 673 | 1 987 | 5.32 |

The zuspec-synth fixes are local, uncommitted edits in `packages/zuspec-synth` (term.py
`hold_bits`, opt/passes.py, opt/arms.py `merge_tree`, proc/seqcorr.py, passes/run_lower.py).
What is left (generic yosys count of the bridge, 15.0k comb cells vs ~6.8k for the whole reference):
the register-file next-state logic (~3.5k cells exclusive), its read mux (~4.1k, it reads `ch`
after this edge's updates, as the model's timing requires), the engine request/command queues.

## Versions and settings

- PDK sky130hd (`sky130_fd_sc_hd`), tt corner; platform from dv-flow-liborfs `dv-flow-liborfs-sky130hd`
  (same packages as fw-des `syn/comparison-sky130.md`).
- SV converted with sv2v (`syn/sky130/sv2v.py`); SDC `syn/sky130/constraint.sdc` (I/O delays 20%).
- Gate-level models: SkyWater `sky130_fd_sc_hd.v` (functional) + `syn/sky130/udp_models.v`; Verilator.
- Lowering uses local, uncommitted fixes in zuspec-synth and fw-hdl-fe-sv (see `state/notes/w6.md`).

## Regenerate (repository root)

```
# tier A (both rows, ~15 min; cap memory) -> rundir/org.fwip.wb_dma.syn-sky130/compare.md
(ulimit -v 25000000; direnv exec . dfm run -j 8 -c use-fw-hdl syn-sky130)
direnv exec . sh syn/sky130/gate_sim.sh             # ref: 12/12, rtl: 12/12
direnv exec . sh syn/sky130/period_grid.sh          # rundir/sky130-grid/{ref,rtl}.csv
# tier B (writes syn/sky130/pnr.yaml, pnr-rtl.yaml), ~35 min for all rows
direnv exec . python3 syn/sky130/gen_pnr.py
direnv exec . dfm run -j 8 -c use-fw-hdl pnr-sky130
PNR=p12500-u40 direnv exec . sh syn/sky130/gate_sim.sh rtl   # and p5500-u40 / p12500-u40 for ref
# power: VCDs from the routed netlists, then rerun (only the -power tasks run, ~30 s)
direnv exec . sh syn/sky130/make_vcd.sh
direnv exec . dfm run -j 8 -c use-fw-hdl pnr-sky130
```

Table: `rundir/org.fwip.wb_dma.pnr-sky130/compare.md`.
