# Reference mutants (A2e.2)

Each folder holds one reference RTL file (packages/wb_dma/rtl/verilog/<file>.v)
with a one-line change, and a `tests` file of short tests (`test:quick`) that
must FAIL on it. Run one:

    direnv exec . tests/mutants/run_mutant.sh <name> [test:quick ...]

It copies the ref-full2 bench's build.f (rundir/org.fwip.wb_dma.ref-bench-img,
so build ref-full2 first), swaps the file in, builds into logs/mutants/<name>/
(~40 s), runs the tests and prints `CAUGHT`/`MISSED` with the first error line.
Exit status is the number missed. All six are caught.

| Mutant | File: change | Test | Catching checker | Message |
|---|---|---|---|---|
| data_flip | wb_dma_wb_mast.v: read data `^ 32'h4` | sw_dma1 +quick=2, sw_copy_rand | scoreboard wb_dma_sb | `ERROR: SB ch0: write wb0 00004000 data 5fa24454, source wb0 00000000 read 5fa24450` |
| cyc_drop_wr | wb_dma_wb_mast.v: `wb_cyc_o` low on writes | sw_dma1 +quick=2 | bus monitor wb_bus_mon | `ERROR: MON wb0m: stb without cyc` |
| int_mask_ignored | wb_dma_rf.v: `int_srca` ignores INT_MASKA | int_masks | t2 register check (INT_SRCA read back) | `ERROR: t2 reg 00c: expected 00000001 (mask ffffffff), got 00000003` |
| hs_ack_early | wb_dma_ch_sel.v: ch0 `ack_o` without `de_ack` | hw_nd_noreq, hw_dma1 +quick=1 | fx_check; reference test watchdog | `ERROR: fx hw_nd_noreq DESC in desc 0 (next, valid): expected 00000111, got 00000100`; `ERROR: Watch Dog Counter Expired` |
| hs_ack_sticky | wb_dma_ch_sel.v: ch0 `ack_o` never falls | hw_nd_noreq, int_chunk | handshake window (fx.vh); fx_check | `ERROR: MON hs ch0: req/nd/rest rose while ack_o high`; `ERROR: fx int_chunk inta after the chunk: expected 00000001, got 00000000` |
| reg_rb_swap | wb_dma_rf.v: INT_MASKA reads INT_MASKB | reg_rw_all | t2 register check | `ERROR: t2 reg 004: expected 3aa5a4a5 (mask ffffffff), got 3aa5a7a5` |

wb_irq_mon's only error check is X on inta/intb, which cannot occur in
Verilator's 2-state simulation, so no mutant reaches it; interrupt behavior
is judged by the tests (int_masks, int_chunk) through register and fx checks.
