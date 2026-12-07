# tests/ref: the reference on its own

`wb_dma_top` (freecores/wb_dma, `src/ref/UPSTREAM.md`) at the measured
configuration of wb_dma-plan.md (Decision 2): 4 channels, `pri_sel = 1`, every
`chN_conf = 4'hf`, `rf_addr = 4'hb`.

```
dfm run ref-reset        builds, and is idle for 100 cycles after reset
dfm run -j 8 ref-smoke   upstream's bench, every task, + measure  (~3.5 min)
dfm run -j 8 ref-full    the sized tasks at upstream's long sizes (hours)
dfm run -j 8 -D hdlsim.cov=full ref-cov   ref-smoke with coverage, merged (src/ref/UPSTREAM.md)
```

## The ported bench

| File | What |
|---|---|
| `wb_dma_ref_tb.sv` | `bench/verilog/test_bench_top.v`, module `wb_dma_ref_tb`; the start-up block replaced by a `+test=<name>` dispatch |
| `wb_dma_ref_tests.v` | `bench/verilog/tests.v`; task-local integers `m0..m3` renamed `mc0..mc3` (they shadow the master instances, and Verilator then rejects `m0.wb_wr1`) |
| `wb_dma_ref_measure.vh` | new: the `measure` task below |
| upstream `wb_mast_model.v`, `wb_slv_model.v`, `wb_model_defines.v` | compiled in place from `packages/wb_dma/bench/verilog` (`ref-bench-models`) |

Plusargs: `+test=<task>` (`pt10_rd pt01_wr pt01_rd pt10_wr sw_dma1 sw_dma2
hw_dma1 hw_dma2 arb_test1 sw_ext_desc1 hw_dma3 hw_dma4 measure`, or `all`
for upstream's whole list) and `+quick=<n>`, the task's size argument.
`ref-smoke` uses upstream's "Quick Regression Run" sizes (`sw_dma1(2)`,
`sw_dma2(2)`, `hw_dma1(1)`, `hw_dma2(2)`, `hw_dma3(2)`, `hw_dma4(2)`,
`sw_ext_desc1(1)`); `ref-full` uses `quick=0`, the "Long Regression Run"
(hw_dma2 alone is about 38 000 transfers).

Verdict: the run prints `PASS: <test>` and `$finish`es when `error_cnt` is
0, and `$fatal`s (`FAIL: <test>: <n> errors`, exit 1) otherwise. An
unknown test and upstream's watchdog (5000 idle cycles) count as errors;
upstream's watchdog just called `$finish`, which would have passed.
Memories `s0`/`s1` keep upstream's programmable `delay` (sw_ext_desc1 and
hw_dma2..4 sweep it).

## Reference measurements

`+test=measure`, zero-wait memories (`delay = 0`), channel 0, IF0 to IF0,
INC_SRC and INC_DST. "Cycles" are rising clock edges from the end of the
CSR write that starts the channel to `inta_o`. Each transfer is checked
(data and, for software DMA, two acks per word).

| Measure | Value | From |
|---|---|---|
| Cycles per word, software DMA | **2** | (518 − 6) / 256: 6 cycles for 1 word, 134 for 65, 518 for 257 |
| Fixed cost of a software transfer | ~4 | 6 cycles for 1 word, minus 2 |
| Start latency | **2** cycles | end of the enabling CSR write to the first master `cyc` (257-word transfer) |
| Completion latency | **3** cycles | last master ack to `inta_o` (same transfer) |
| Chunk turnaround | **4** cycles per extra chunk | 256 words: 516 cycles in one chunk, 1536 at chunk size 1 |
| Descriptor fetch (one descriptor, EOL) | **6** cycles, 4 bus cycles | 524 vs 518 cycles for 257 words; 6 master acks for a 1-word transfer (2 data + 4) |
| Register access latency (wb0 slave) | **3** edges, cyc&stb to ack inclusive | read of CH0_TXSZ, write of CH1_ADR0 alike |

Notes:
- 2 cycles per word, not the 4 the plan expected: upstream's slave model
  acks in the same cycle at `delay = 0` (`assign #3 ack = cyc &
  (mem_re | mem_we)`), so each read and each write takes one clock. A
  registered-ack memory would add one cycle per access. Later benches
  use the same models, so the comparison is like for like.
- Register latency of 3 edges is a "two-cycle register access":
  the access is seen on one edge and acked two edges later.
- Which 4 bus cycles the descriptor costs (reads of the 4 words, or 3
  reads and a write-back) is not split out here; a guess until a later bench traces it.
