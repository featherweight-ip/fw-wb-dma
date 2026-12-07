# wb_dma behavior inventory and disposition log

§2, updated in every later phase. Measured configuration: 4 channels (conf
4'hf), `pri_sel` = 1, `rf_addr` = 4'hb. Behaviors are described in
[theory-of-operations.md](theory-of-operations.md). Reference tests are the
upstream tasks in `packages/wb_dma/bench/verilog/tests.v`, run by
`ref-smoke` (src/ref/UPSTREAM.md "Tests"). RTL paths are relative to
`packages/wb_dma/rtl/verilog`.

CSR values the tests program (decoded from `tests.v`): every transfer
uses INC_SRC=INC_DST=1; `hw_dma1` sets ARS+MODE; `hw_dma2` USE_ED;
`hw_dma3` USE_ED+SZ_WB with `dma_nd_i`; `hw_dma4` USE_ED+REST_EN with
`dma_rest_i`; `sw_ext_desc1` USE_ED in software mode; only the done
interrupt enable (CSR[18]) is ever set; `sw_dma2` uses INT_MSK_B.

## Behavior inventory

Classes: **tested** (in the contract, exercised by the reference's tests),
**new** (in the contract, not exercised; new stimulus, checked against the
reference), **excluded** (reference defect, undocumented or unimplemented;
see the disposition entry).

| ID | Feature | Class | Reference tests | New stimulus | Notes |
|---|---|---|---|---|---|
| B01 | Register write/read on WB0 slave, two-cycle access | tested | all | | |
| B02 | Software transfer, all four IF directions, total/chunk sweeps | tested | sw_dma1, sw_dma2 | | |
| B03 | Slave wait states 0-15 on both masters | tested | sw_dma2, pt*, hw_dma* | | |
| B04 | Hardware handshake, one chunk per req, `dma_ack_o` pulse | tested | hw_dma1, hw_dma2 | | |
| B05 | Auto-restart (ARS) with handshake | tested | hw_dma1 | | |
| B06 | Auto-restart in software mode: repeats, no DONE, chunk events only | new | | ARS=1 MODE=0, check reload and absence of DONE | D13 |
| B07 | Linked-list descriptors, software mode, EOL ends | tested | sw_ext_desc1 | | |
| B08 | Linked-list descriptors, handshake mode, 4 channels | tested | hw_dma2 | | |
| B09 | `dma_nd_i` with req: early end of descriptor + SZ_WB write-back | tested | hw_dma3 | | D14 |
| B10 | `dma_nd_i` without req: pointer invalidated, DONE if EOL | new | | nd pulse with req low, before and after EOL | |
| B11 | `dma_rest_i` with REST_EN: redo current descriptor | tested | hw_dma4 | | |
| B12 | Priority arbitration, 4 levels, round-robin within a level | tested | arb_test1 | | |
| B13 | Re-arbitration at every chunk boundary | tested | arb_test1, hw_dma2 | | |
| B14 | Done interrupt source and enable, INTA | tested | most | | |
| B15 | INTB and INT_MSK_B | tested | sw_dma2 | | |
| B16 | Chunk-done interrupt source and enable (CSR[17]) | new | | chunked transfer with CSR[17]=1 | |
| B17 | Error interrupt source and enable (CSR[19]) | new | | with B20/B21 | |
| B18 | INT_SRC_A/B readback = mask & channel interrupt | new | | read INT_SRC with partial masks | |
| B19 | CSR read clears ERR and all three interrupt sources | tested (sources), new (ERR) | all (done source) | read after an error | D08 |
| B20 | STOP aborts the busy channel: ERR, counters written back | new | | STOP mid-transfer on the busy channel | D12 |
| B21 | Bus `err_i` aborts the transfer, ERR on served channel | new | | err on a read and on a write, each IF | |
| B22 | A channel with ERR does not start until CSR is read | new | | enable with ERR set, then clear | D16 |
| B23 | PAUSE at next chunk boundary, `paused` readback, resume | new | | pause during a chunked transfer | |
| B24 | Non-incrementing source and/or destination (INC_SRC/INC_DST=0) | new | | fixed-address FIFO peripheral | |
| B25 | Address mask (AM0/AM1) circular buffers | new | | AM with zeros, wrap check | |
| B26 | Descriptor load updates CSR[4:1] visibly | new (checked indirectly) | sw_ext_desc1 checks final CSR | read CSR after descriptor load | D15 |
| B27 | Progress write-back: TOT_SZ remaining, A0/A1 next address after each chunk | new | | read SZ/A0/A1 between chunks and at the end | |
| B28 | CSR write sets DONE = !EN | tested (indirect) | all | write EN=0 and read | |
| B29 | DESC readback: [31:4] pointer, bit 0 `ptr_valid` | new | | read DESC before/after fetch | D05 |
| B30 | Non-existent channels (4-30) read 0, ignore writes | new | | access ch4 registers | |
| B31 | WB1 slave register-range access: acked, write dropped, read 0 | new | | | D18 |
| B32 | Pass-through WB0↔WB1, engine idle, single and burst | tested | pt10_rd, pt01_rd, pt10_wr, pt01_wr | | |
| B33 | `rty_i` ignored by the engine; forwarded in pass-through | new | | rty on an engine access | D10 |
| B34 | Global CSR, INT_MSK reset values; AM reset FFFFFFF0 | new | ref-reset (idle only) | read after reset | D06 |
| B35 | Pass-through during an active DMA | excluded | | | D19 |
| B36 | SWPTR register and stall | excluded | | | D07 |
| B37 | SZ bit 15 "infinite size" | excluded | | | D20 |
| B38 | TOT_SZ = 0 | excluded | | | D21 |
| B39 | STOP written to a channel that is not busy | excluded | | | D12 |
| B40 | Byte selects other than 4'hf on the slave | excluded | | | D02 |
| B41 | `pri_sel` = 3 | excluded | | | D22 |

## Disposition log

Owner sign-off: "decision N" refers to wb_dma-plan.md "Decisions"; all
entries were signed off at the §3 checkpoint (2026-12-06).

| ID | Found in § | Behavior | Evidence | Disposition | Rationale | Owner sign-off |
|---|---|---|---|---|---|---|
| D01 | 0 | `pri_sel`=0 gives 2 levels; datasheet says 1 | `wb_dma_ch_sel.v` priority encoder; intake §4 item 1 | document | RTL decides | decision 13 |
| D02 | 0 | Slave ignores `sel_i`, never asserts err/rty for register accesses; datasheet says ERR for sel≠1111 | `wb_dma_wb_slv.v:154` | preserve; partial-select writes excluded (B40) | RTL decides; software uses word accesses | decision 10 |
| D03 | 0 | No pass-through write buffer (datasheet: two entries) | `wb_dma_wb_mast.v` combinational mux | preserve | RTL decides | decision 13 |
| D04 | 0 | CHK_SZ stored as 11 bits [26:16], engine uses 9 [24:16] | `wb_dma_ch_rf.v:425`, `wb_dma_de.v:347` | preserve (readback of all 11) | Software-visible readback | decision 13 |
| D05 | 0 | DESC stores [31:4] (16-byte aligned), bit 0 reads `ptr_valid`; datasheet [31:2] | `wb_dma_ch_rf.v` `pointer` assign | preserve | RTL decides | decision 13 |
| D06 | 0 | AM reset FFFFFFF0; datasheet FFFFFFFC | `wb_dma_ch_rf.v` `ch_am0_r` reset | preserve | RTL decides | decision 13 |
| D07 | 0 | SWPTR cannot be enabled (28-bit write into 30-bit reg, readback shifted); compares A0/A1 | `wb_dma_ch_rf.v:216,497` | exclude | Broken; new design reads SWPTR as 0 | decisions 4, 11 |
| D08 | 0 | INT_SRC RW in Table 5, RO in Table 2; RTL RO, cleared by CSR read | `wb_dma_rf.v` read mux | preserve | RTL decides | decision 13 |
| D09 | 0 | Datasheet text errors ("31-bit priority", "4 registers per channel", A.2 example) | `doc/dma_doc.pdf` | document | Spec errata | decision 13 |
| D10 | 0 | `rty_i` ignored by the engine | `doc/STATUS.txt` | preserve, document | Known upstream limitation | decision 13 |
| D11 | 0 | Datapath registers (addresses, sizes, shadows, counters, `inta_o`/`intb_o`) have no reset | `wb_dma_ch_rf.v`, `wb_dma_rf.v:666` | document: undefined until written; new IP may reset them | Not observable once programmed as required | decision 13 |
| D12 | 2 | STOP in any channel's CSR aborts the engine's current transfer, whatever channel it serves; ERR lands on the served channel | `wb_dma_rf.v:328` (`dma_abort = |ch_stop`), `wb_dma_ch_rf.v` `ch_err_we` | exclude STOP on a non-busy channel (B39); preserve STOP on the busy one | Defect-like cross-channel effect; software stops the channel it owns | decision 10 |
| D13 | 2 | ARS without USE_ED never sets DONE or the done interrupt source | `wb_dma_ch_rf.v` `ch_done_we` (`!ARS`) | preserve, document | Endless by design; chunk interrupt is the event | decision 13 |
| D14 | 0/2 | SZ_WB writes `{20'h0, remaining}` to the previous descriptor's word 0, only on `dma_nd_i`; clobbers EOL and config bits | `wb_dma_de.v` UPDATE state (`use_ed & WRB & nd`), `mast0_dout` | preserve, document | Tested by hw_dma3 | decision 13 |
| D15 | 2 | Descriptor load overwrites CHn_CSR[4:1] (INC_SRC, INC_DST, SRC_SEL, DST_SEL), visible on read | `wb_dma_ch_rf.v` `ch_csr_dewe` | preserve | Software-visible | decision 13 |
| D16 | 2 | An enabled channel with ERR set may stay selected without starting and hold off other channels (guess, not checked) | `wb_dma_de.v:494` `de_start & !csr[ERR]`; `wb_dma_ch_sel.v` `de_start_r` | exclude (re-enable with ERR set outside the contract); trace in §4 | Possible lock-up | decision 10 |
| D17 | 2 | AM0 register written even when CBUF=0 (masked on read and use) | `wb_dma_ch_rf.v` `ch_am0_r` (no CH_EN/HAVE_CBUF gate, unlike AM1) | exclude (unobservable) | No visible effect | decision 13 |
| D18 | 0 | WB1 slave register-range access acked, write dropped, read 0 | `wb_dma_top.v:1110-1113` | preserve | RTL decides | decision 13 |
| D19 | 0 | Pass-through takes a master with no arbitration against the engine | `wb_dma_wb_slv.v:150` `pt_sel` | exclude | Undefined in reference | decision 5 |
| D20 | 0 | SZ bit 15 keeps the transfer from ever ending on TOT_SZ (undocumented) | `wb_dma_de.v:362` | exclude | Undocumented | decision 10 |
| D21 | 2 | TOT_SZ = 0 behavior undefined in the datasheet (guess: one word moves) | `wb_dma_de.v` `tsz_cnt` decrement guard | exclude | Not a meaningful size | decision 10 |
| D22 | 0 | `pri_sel` = 3 not handled | `wb_dma_ch_sel.v` | exclude | Out of parameter range | decision 13 |
| D23 | A1b | Descriptor size write-back (WRB + ND) can go to another channel's descriptor: UPDATE raises `dma_done`/`next_ch` before the WB write is acked, the channel selector re-arbitrates, and `mast0_adr` (= `pointer_s` of the selected channel) changes mid-access. Seen only with slave waits and another channel pending | `wb_dma_de.v` UPDATE/WB states and `mast0_adr` assign; hw_dma3 +waits=15 (wb0m "request changed before its response", adr 0x40 -> 0x80) | open: proposed fix in new IP (hold channel until WB ack; the new IP also reports DONE/interrupt/ack only after that ack, so hw_dma3's ack count, read at the interrupt, holds under waits); hw_dma3 left out of ref-smoke-w | Reference bug under waits; zero-wait timing never shows it | pending |
| D24 | A2c | Clearing PAUSE (COR[0]) does not restart a pending channel: `de_start` is a one-cycle pulse (`valid_sel` edge or `next_start`), the engine in PAUSE ignores it, and after resume `valid_sel` stays high so no new pulse comes; the channel stays EN=1 and idle until EN 0->1 (which continues from the written-back TXSZ/ADR). Happens both when pausing mid-transfer and when enabling a channel while paused | `wb_dma_ch_sel.v` `de_start`; `wb_dma_de.v` IDLE/PAUSE states; pause_resume (t4_resume) | open: proposed fix in new IP (start the selected valid channel on leaving PAUSE); bench expects the stall only on the reference | Reference bug | pending |
| D25 | A2d | A channel aborted by STOP and left with EN set (ERR already cleared by a CSR read) holds off other channels: a newly enabled channel never starts until the aborted channel's EN is cleared. Same family as D16 The fw design instead holds only the aborted channel (EN set, not picked) until EN is written 0; other channels run | tests/ref/wb_dma_bench_t5.vh `stop_busy` | exclude: software clears EN after an abort (bench does) | Lock-up outside the software contract | A2d |
| D26 | A2d | After an abort (bus error or STOP) TXSZ/ADR0/ADR1 are written back mid-chunk and need not agree: ADR1 counts writes acked, ADR0 reads acked (ADR1..ADR1+1), TXSZ words started (includes a read that ended in err). Seen: rd err at word 21 -> 22/21/21; wr err -> 22/22/21 | tests/ref/wb_dma_bench_t5.vh `t5_progress` | preserve loosely: bench checks ADR1 <= ADR0 <= TXSZ <= ADR1+1 and that words below ADR1 are copied | Exact values are an implementation detail | A2d |
| D27 | A2e | Clearing EN (CSR write 0) mid-chunk: the reference finishes the chunk but with ADR0/ADR1 frozen (source one word ahead of destination), so the rest of the chunk re-reads one source word and writes it over and over to one destination word, overwriting a word that was already copied. Seen in sw_ars at waits=3 (seeds 5, 8, 9): EN=0 while word 17 is in flight -> six writes of source word 18 to dst word 17 | tests/ref/wb_dma_bench_t3.vh `sw_ars`: on the reference (WB_DMA_DUT undefined) it sets `sb.d27_hold` around the stop and the SB counts those ch0 mismatches as `d27=` instead of errors; on any other DUT they fail. Trace in logs/dbg_ars/run.log | proposed fix: on EN=0 stop at the next word boundary without further writes (owner sign-off pending) | Bug: corrupts memory the channel had already written | A2e |
