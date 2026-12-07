# wb_dma equivalence contract

§3. Fixed before design starts; signed off by the owner 2026-12-06 (bottom).
Applies to the measured configuration (wb_dma-plan.md decision 2: 4 channels,
`pri_sel` = 1, `rf_addr` = 4'hb) and the lift in decision 3 (engine L2;
register file and Wishbone interfaces L1). Behaviors (Bnn) and dispositions
(Dnn) are in [behavior-inventory.md](behavior-inventory.md); operations in
[theory-of-operations.md](theory-of-operations.md).

Rule: each interface gets the weakest relation its consumer can tolerate.
The engine is L2 so that it can, for example, read several words before
writing them; any relation stricter than E4 on the master ports would forbid
that.

## Interfaces and relations

| Interface | Kind | Relation | Why this strict |
|---|---|---|---|
| WB0 slave, register range | bus target (host CPU) | **E1** | Software sees each access's data and its side effects (CSR read clears ERR and INT_SRC). Ack latency is free (reference: 3 edges). Read data of progress-dependent fields (EN, DONE, BUSY, sizes, addresses, INT_SRC) while a transfer runs is judged by O7, not compared |
| WB1 slave, register range | bus target | **E1** | Acked, writes dropped, reads 0 (D18) |
| WB0/WB1 slave → WB1/WB0 master, pass-through | bus target → initiator | **E1** | Same access, data and err/rty response; latency free (reference: combinational). Only while the engine is idle (D19, decision 5) |
| WB0/WB1 master, engine traffic | bus initiator | **E4** + O1-O6 | Memory only needs the right final image; word order, read/write interleaving, read count to memory and bus-cycle shape are free. Accesses that are not plain memory are pinned by O3 |
| `dma_req_i` / `dma_ack_o` | handshake | **E1** | The requester counts acks: one `ack` pulse per completed chunk, in the same sequence per channel; when it comes is free (O2) |
| `dma_nd_i`, `dma_rest_i` | handshake inputs | **E1** (on effect) | Same effect when driven at the points in "Programs outside the contract"; driven between chunk boundaries the effect is timing-dependent |
| `inta_o`, `intb_o` | interrupt | **E1** | Same sequence of rises and falls relative to completion points; latency free (O1) |
| `clk_i`, `rst_i` | clock/reset | n/a | Reset values of registers that have a reset must match; registers without reset (D11) are compared only after software writes them |

Software model (decision 8): refinement, every behavior of the model is one
the reference could show, compared at the completion points below.

## Completion points

| Point | Defined as | Observed by |
|---|---|---|
| C1 register access | WB0 slave ack | slave monitor |
| C2 chunk done | last write ack of a chunk; then `dma_ack_o[n]` pulse (MODE=1) | master monitor, handshake monitor |
| C3 descriptor done | descriptor's last write ack (and SZ_WB write-back ack, D14) | master monitor |
| C4 transfer done | DONE=1, EN=0 readable; done interrupt source set | register read after `inta_o`/`intb_o` rise |
| C5 error / stop | ERR=1 readable; error source set; engine idle | register read after interrupt |
| C6 paused | global CSR `paused` = 1 | register read |
| C7 quiescent | all channels idle or disabled, no master CYC | master monitor + register reads |

## State compared at completion points

| State | Where | Compared at |
|---|---|---|
| Destination memory image | every address written by the transfer (IF0/IF1 targets) | C3, C4, C5 (C5: only words whose write was acked before the error; see O5) |
| Descriptor memory | descriptor word 0 after SZ_WB write-back (D14) | C3 |
| Channel registers | CHn_CSR (incl. D15 rewrite of [4:1]), SZ (CHK_SZ 11 bits, D04), A0/A1, AM0/AM1, DESC (D05) | C4, C5, C7 |
| Global registers | CSR, INT_MSK_A/B, INT_SRC_A/B | C4, C5, C6, C7 |
| Interrupt pins | `inta_o`, `intb_o` level | C4, C5, after INT_SRC-clearing CSR reads |
| Handshake count | number of `dma_ack_o[n]` pulses per channel | C2, C4 |

## Ordering obligations

| ID | Obligation | Checked by |
|---|---|---|
| O1 | DONE, ERR, interrupt sources and `inta_o`/`intb_o` rise only after every write of that transfer (or chunk, for chunk interrupts) is acked | scoreboard; SVA on new RTL |
| O2 | `dma_ack_o[n]` pulses only after every write of the chunk is acked, once per chunk | handshake monitor; SVA |
| O3 | Accesses to an address range marked non-memory (peripheral FIFO, INC_SRC/INC_DST = 0) happen in the reference's order and count, and reads of such a source happen no earlier than the reference allows (one chunk per request in MODE=1) | transaction comparison on that range |
| O4 | Within a channel, a write never lands before the read of the same word returns | scoreboard |
| O5 | After STOP or a bus error: no new access starts on behalf of that transfer once ERR is visible; the destination image is a prefix of the reference's (words written in address order are a guess; check in §4) | scoreboard |
| O6 | Descriptor fields are used only after all 4 descriptor words are read; SZ_WB write-back is acked before C3 | scoreboard |
| O7 | A register read during a transfer returns a value the reference could show at some cycle between that transfer's start and its completion (progress monotonic) | model check in scoreboard |
| O8 | At a chunk boundary with several channels requesting, a higher-priority channel is served before a lower one; equal-priority order free | arbitration monitor |

## Programs outside the contract

| Program | Why excluded | How tests avoid it |
|---|---|---|
| SWPTR enabled (D07) | Broken in reference (decision 4) | never enable SWPTR; the new design reads SWPTR as 0 (decision 11), so SWPTR readback is not compared with the reference |
| Pass-through during an active DMA (D19) | Unarbitrated takeover (decision 5) | WB1/WB0 pass-through only at C7 |
| STOP written to a channel the engine is not serving (D12, B39) | Aborts another channel's transfer | STOP only to the busy channel |
| Partial byte selects on the slave (D02, B40) | Slave ignores `sel_i` | word accesses only |
| SZ bit 15 set (D20) | Undocumented endless transfer | constrain TOT_SZ[15]=0 |
| TOT_SZ = 0 (D21) | Undefined size | TOT_SZ ≥ 1 |
| `pri_sel` = 3 (D22) | Out of parameter range | not configured |
| AM0 value with CBUF = 0 (D17) | Unobservable | not compared |
| Overlapping source and destination ranges (new) | Result depends on read/write interleaving, which E4 leaves free | generators keep ranges disjoint |
| `dma_nd_i` / `dma_rest_i` changing other than between chunks (after `dma_ack_o`, before the next `req`) | Effect depends on engine timing | handshake driver pulses only in that window |
| Enabling a channel with ERR still set (D16, unconfirmed lock-up) | Possible lock-up; to trace in §4 | read CSR (clears ERR) before re-enabling |
| `rst_i` mid-transfer, then reading unreset registers (D11) | Undefined in reference | write before read after reset |
| `rty_i` asserted to the engine (D10) | Ignored by reference | targets never assert rty to the engine |

## Techniques

| Technique | Applies to | Status |
|---|---|---|
| Shared stimulus, transaction comparison | Reference and new design side by side in one bench, same fixtures (kit WB targets, same wait/err policy), E1 interfaces compared per transaction, E4 masters compared by memory image + O1-O8 | planned §5; needs the collateral below |
| Model/RTL lockstep at completion points | SW model (decision 8) against new RTL at C1-C7 | planned §4/§5 |
| Formal | Register-file semantics (L1) against RDL; O1, O2, O4 as SVA; `wb_proto_checker` on all four ports; L1 sequential equivalence of the register file/slave (eqy) where shapes match | planned; eqy and sby installed |

## Timing metrics (measured, not compared)

Reference values from src/ref/UPSTREAM.md "Timing measurements" (zero-wait
upstream memories). The kit target adds at least one wait state per access
(external-dependencies.md "Timing differences"), so the new design is
measured against the reference **re-measured under the same kit targets**,
not against these numbers cycle for cycle.

| Metric | Reference value (§1) | Measured on |
|---|---|---|
| Cycles per word, software DMA | 2 | 257-word transfer, ch0, IF0→IF0 |
| Start latency | 2 cycles | CSR write end → first master CYC |
| Completion latency | 3 cycles | last master ack → `inta_o` |
| Chunk turnaround | 4 cycles per extra chunk | 256 words |
| Descriptor fetch | 6 cycles (4 bus cycles) | one descriptor, EOL |
| Register access latency | 3 edges | WB0 slave read and write |
| HW handshake latency | not measured in §1 | `dma_req_i` → first CYC; to add |

## Collateral needed for this contract

To write (no fixture exists): DMA handshake driver/monitor (req/ack/nd/rest,
pulses in the allowed window), memory target with per-access wait and err
injection and a non-memory (FIFO) range mode for O3, interrupt monitor,
scoreboard implementing the memory-image comparison and O1-O8. Available:
`fw-proto-wb` initiator/target/monitor/checker for all four WB ports.

## Sign-off

| Date | Owner | Notes |
|---|---|---|
| 2026-12-06 | matt.ballance@gmail.com | Signed off as proposed: engine masters E4 + O1-O8, the rest E1 (decision 9); all 13 programs above excluded (decision 10); SWPTR reads 0 (decision 11); timing against the reference re-measured on the same kit targets, collateral as listed (decision 12) |
