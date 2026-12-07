# wb_dma intake analysis

Input to §0 (intake and scoping) of the `fw-ip-onboard` process. A first
read of the reference, freecores/wb_dma at commit
`56126339e2cef66c8769c3f8516ba7222063e851` (2002-02-01, the last upstream
change). It is not the §2 characterization. That phase writes the theory of
operations and the behavior inventory from this starting point.

Paths are relative to `packages/wb_dma`. The datasheet is `doc/dma_doc.pdf`
(Rev 1.5, Jan 2002).

## 1. License

There is no LICENSE file. All 18 `.v` files carry the same OpenCores
BSD-style header (`rtl/verilog/wb_dma_top.v:14-35`): "Copyright (C)
2000-2002 Rudolf Usselmann, www.asics.ws, rudi@asics.ws". The terms:

> may be used and distributed without restriction provided that this
> copyright statement is not removed from the file and that any derivative
> work contains the original copyright notice and the associated disclaimer.

**What derived files must keep:** the copyright line and the full AS-IS
disclaimer. This applies to the fw-hdl implementation, the software model
and any ported bench. There is no copyleft or patent clause.

## 2. Top level: `wb_dma_top`

### Parameters (`wb_dma_top.v:115-150`)

| Param | Default | Meaning |
|---|---|---|
| `rf_addr` | 0 | Compared with `wb_addr_i[31:28]`. A match selects the register file; any other address goes to pass-through. |
| `pri_sel[1:0]` | 0 | Priority levels: 0 = 2 levels, 1 = 4, 2 = 8. The value 3 is not handled. |
| `ch_count` | 1 | Width of the `dma_*` handshake ports only. It does not decide which channels exist. |
| `ch0_conf`..`ch30_conf[3:0]` | ch0 = 4'h1, all others 4'h0 | `{CBUF, ED, ARS, EN}`. EN: the channel exists. ARS: auto-restart and REST. ED: linked-list descriptors. CBUF: circular buffer (AM registers) and the SW pointer. |

### Ports

Every bus has 32-bit data, a 32-bit address and a 4-bit `sel`.

| Interface | Signals | Notes |
|---|---|---|
| WB0 slave | `wb0s_data_i/o`, `wb0_addr_i`, `wb0_sel_i`, `wb0_we_i`, `wb0_cyc_i`, `wb0_stb_i`, `wb0_ack_o`, `wb0_err_o`, `wb0_rty_o` | The only path to the register file. |
| WB0 master | `wb0m_data_i/o`, `wb0_addr_o`, `wb0_sel_o`, `wb0_we_o`, `wb0_cyc_o`, `wb0_stb_o`, `wb0_ack_i`, `wb0_err_i`, `wb0_rty_i` | Descriptors are always fetched on WB0. |
| WB1 slave | same signals with the `wb1` prefix | A register-file-range access is acked, but writes are dropped and reads return 0 (`wb_dma_top.v:1110-1113`). |
| WB1 master | same signals with the `wb1` prefix | |
| HW handshake | `dma_req_i`, `dma_ack_o`, `dma_nd_i`, `dma_rest_i`, each `[ch_count-1:0]` | |
| Clock, reset, interrupts | `clk_i`, `rst_i`, `inta_o`, `intb_o` | |

## 3. Hierarchy (9,042 lines of RTL)

| File | Lines | Role |
|---|---|---|
| `wb_dma_top.v` | 1122 | Glue. Cross-wires pass-through between the two interfaces and inverts the reset. |
| `wb_dma_rf.v` | 1856 | Global registers, read mux, INTA/INTB, and 31 × `wb_dma_ch_rf`. |
| `wb_dma_ch_rf.v` | 583 | Per-channel registers, the ARS/REST shadow registers, status and interrupt sources, the SW-pointer compare. |
| `wb_dma_ch_sel.v` | 1388 | Channel valid and request, per-priority arbiters, the selected channel's registers muxed to the engine, `dma_ack_o`. |
| `wb_dma_ch_arb.v` | 2153 | 31-way round-robin arbiter that parks on the last grant (an unrolled FSM). |
| `wb_dma_ch_pri_enc.v` | 380 | Registered "highest pending priority" encoder. |
| `wb_dma_pri_enc_sub.v` | 142 | Per-channel priority to one-hot. |
| `wb_dma_de.v` | 628 | The DMA engine FSM (IDLE, READ, WRITE, UPDATE, LD_DESC1-5, WB, PAUSE) and its address, chunk and total counters. |
| `wb_dma_wb_if.v` | 219 | Wraps one master and one slave. |
| `wb_dma_wb_mast.v` | 166 | WB master, with a combinational pass-through mux on its outputs. |
| `wb_dma_wb_slv.v` | 176 | WB slave: decodes register file versus pass-through. |
| `wb_dma_inc30r.v` | 92 | 30-bit incrementer with the low 16 bits registered. |
| `wb_dma_defines.v` | 116 | `` `timescale ``, `WDMA_REG_SEL` and the CSR bit defines. |

The design has no generate blocks. Everything is hand-unrolled to 31
channels, and constant propagation prunes the channels that do not exist.

## 4. Functional summary

### Register map

Byte offsets are from `rf_addr<<28`. The register index is `adr[9:2]`
(`wb_dma_rf.v:337-627`).

- **Global registers:**
  - 0x00 CSR: write bit 0 requests PAUSE; a read returns `{31'b0, paused}`.
  - 0x04 INT_MSK_A, 0x08 INT_MSK_B: bits [30:0].
  - 0x0C INT_SRC_A, 0x10 INT_SRC_B: read-only, `mask & ch_int`.
- **Channel n** at 0x20 + 0x20·n: +0 CSR, +4 SZ, +8 A0, +C AM0, +10 A1,
  +14 AM1, +18 DESC, +1C SWPTR. A channel whose conf bit 0 is clear reads
  as 0.
- **CHn_CSR fields:**

  | Bits | Field | Notes |
  |---|---|---|
  | 0 | EN | |
  | 1 | DST_SEL | |
  | 2 | SRC_SEL | |
  | 3 | INC_DST | |
  | 4 | INC_SRC | |
  | 5 | MODE | 1 = HW handshake |
  | 6 | ARS | |
  | 7 | USE_ED | |
  | 8 | SZ_WB | |
  | 9 | STOP | write-only |
  | 10 | BUSY | |
  | 11 | DONE | |
  | 12 | ERR | cleared on a read |
  | 15:13 | priority | |
  | 16 | REST_EN | |
  | 19:17 | interrupt enables | chunk, done, err |
  | 22:20 | interrupt sources | cleared when CSR is read |

- **CHn_SZ:** [11:0] TOT_SZ in words, [24:16] CHK_SZ in words. Bit [15] is
  an undocumented "infinite size" flag (`wb_dma_de.v:362`).
- **Descriptor in memory:** four words: `DESC_CSR {EOL[20], INC_SRC[19],
  INC_DST[18], SRC_SEL[17], DST_SEL[16], TOT_SZ[11:0]}`, ADR0, ADR1, NEXT.

### Engine and modes

- One engine is shared by all channels. Each transfer reads one word and
  then writes it; there is no FIFO. CYC stays asserted for a whole chunk,
  after which the channel re-arbitrates. With CHK_SZ = 0 the whole TOT_SZ
  goes in one grant.
- **MODE=1 (HW handshake):** waits for `dma_req_i`, transfers one chunk,
  then pulses `dma_ack_o`.
- **ARS (conf[1]):** reloads the channel from its shadow registers.
  `dma_rest_i` does the same when REST_EN is set.
- **USE_ED (conf[2]):** fetches descriptors over WB0, and EOL ends the
  list. `dma_nd_i` forces the next descriptor. SZ_WB writes
  `{20'h0, remaining}` back into the previous descriptor's DESC_CSR. That
  clobbers its config bits, and the count is in words.
- **AM (conf[3]):** masks address increments to make circular buffers.
- **Aborts:** WB `err_i` or STOP aborts the transfer and sets ERR. While
  ERR is set the channel cannot start (`wb_dma_de.v:494`).
- **Arbitration:** the highest pending priority wins (a registered
  encoder). Within a level, a round-robin arbiter is advanced by `next_ch`.
- **Interrupts:** each channel's interrupt is `|(int_src & int_en)`.
  `inta_o`/`intb_o` are `|(mask & ch_int)`, registered and not reset
  (`wb_dma_rf.v:666`).
- **Pass-through:** combinational. The WB0 slave drives the WB1 master, and
  the WB1 slave drives the WB0 master. `pt_sel = !rf_sel & cyc_i` takes over
  the master outputs with no arbitration against a DMA in progress. This
  probably corrupts a DMA in flight (to be confirmed in §2).

### Clock and reset

There is a single clock. `rst_i` is active-high at the top and inverted for
every sub-block, which use an asynchronous active-low reset. Many datapath
and control registers have no reset: the addresses, sizes, shadows,
`req_r`, `ack_o`, `inta_o`/`intb_o`, `ch_busy`, `ch_stop` and the engine
counters.

### Documentation versus RTL (candidates for the disposition log)

1. `pri_sel` = 0: the datasheet says 1 level; the RTL gives 2.
2. The datasheet says `sel` ≠ 1111 gives ERR_O. The RTL ignores `sel_i`
   and ties `err_o`/`rty_o` to 0 in register-file mode
   (`wb_dma_wb_slv.v:154`). The master always drives `sel` = 4'hf.
3. The datasheet describes a two-entry write buffer in pass-through. The RTL
   has none.
4. CHK_SZ: the register file stores bits [26:16], but the engine uses only
   [24:16] (`wb_dma_ch_rf.v:425`, `wb_dma_de.v:347`).
5. DESC pointer: the datasheet gives [31:2]. The RTL stores [31:4] and
   returns `ptr_valid` in bit 0.
6. AM reset value: the datasheet says FFFFFFFC; the RTL gives FFFFFFF0.
7. **SWPTR is broken in the RTL.** A 28-bit `din[31:4]` is written into the
   30-bit `sw_pointer_r`, and the readback is `{sw_pointer_r, 2'b0}`
   (`wb_dma_ch_rf.v:216,497`). As a result SWPTR_EN can never be set, the
   stall never fires and the readback is shifted. The compare is also
   against A0/A1, chosen by SRC_SEL, where the datasheet says the IF0
   address.
8. INT_SRC is RW in Table 5 and RO in Table 2. The RTL makes it RO; reading
   CHn_CSR clears the sources.
9. The datasheet text has errors: "31-bit priority", "4 registers per
   channel", and an A.2 example with 7 confs and `ch_count` = 6.
10. RTY_I is ignored, which is documented in `doc/STATUS.txt`. It is
    forwarded only in pass-through.

## 5. The reference bench (`bench/verilog`)

**Configuration** (`test_bench_top.v:79,323-334`): `CH_COUNT` = 4,
`rf_addr` = 4'hb, `pri_sel` = 1 (4 levels), ch0..ch7 conf = 4'hf. Channels
4-7 exist, but their request lines are undriven. Two `wb_slv` memory models
sit on the master ports and two `wb_mast` BFMs on the slave ports; only `m0`
programs registers.

**Tests** (`tests.v`; the long run calls all 12):

| Task | Purpose |
|---|---|
| `pt10_rd`, `pt01_rd` | Pass-through reads, single and 4-beat, slave delay 0-15 |
| `pt10_wr`, `pt01_wr` | Pass-through writes with `$random` data, read back |
| `sw_dma1` | SW mode, all 4 directions, sweeps of total and chunk size |
| `sw_dma2` | SW mode, slave-delay sweep, INTB |
| `hw_dma1` | HW handshake on ch0 with ARS, chunk and delay sweeps |
| `hw_dma2` | HW handshake, 4 channels, external descriptors |
| `arb_test1` | 4 channels, 17 priority patterns, checks service order |
| `sw_ext_desc1` | SW mode, 2-descriptor linked lists on ch0 and ch1 |
| `hw_dma3` | HW handshake, external descriptors, `dma_nd_i` |
| `hw_dma4` | HW handshake, external descriptors, `dma_rest_i` with REST_EN |

**Not exercised:** AM circular buffers, SWPTR, PAUSE, STOP, `err_i`/`rty_i`
(the slave model never asserts them) and SZ_WB. The §1 coverage baseline
will be low in these areas, and the §2 behavior inventory has to cover them.

**Pass/fail:** the bench compares data (`!==` against `sN.mem`) and counts
errors into `error_cnt`, printed by `show_errors`. It never exits non-zero.
A 5000-cycle idle watchdog ends the run with a plain `$finish`. The
upstream Makefile runs Cadence `ncverilog`. The full sweeps are probably
slow and belong in a `ref-full` root.

**Porting to Verilator (§1):**
- The bench needs `--timing`: it uses `#1`/`#3` delays, `assign #3 ack`,
  `fork`/`join` and `@(posedge)` loops.
- It uses 4-state values (`'hzzzz`, `!==`).
- It reaches into the DUT and models hierarchically (`u0.dma_done_all`,
  `s0.mem`).
- `$shm_*` calls under `WAVES` are Cadence-only.
- It needs a failing exit for errors and for the watchdog, plus a final
  PASS/FAIL line.

## 6. Verilator and the RTL

- **Hard error:** `wb_dma_ch_rf` has a port named `int`, which is a
  SystemVerilog keyword. The fix is to compile `.v` as Verilog-2001
  (`+1364-2001ext+v`).
- `parallel_case`/`full_case` pragmas fire at time 0. The fix is
  `--no-assert`.
- `#1` appears on every non-blocking assignment.
- Expect CASEINCOMPLETE, LATCH and WIDTH warnings (`sw_pointer_r`, the
  `dma_ack_o` truncation at `wb_dma_top.v:344`), and undriven
  `dma_*[30:ch_count]`.
- The combinational pass-through may trigger UNOPTFLAT when the external
  slaves loop back.

The previous attempt (branch `origin/backup`, 0982f1d) confirmed the first
two flags on Verilator 5.055 and kept the other warnings non-fatal.

## 7. Candidate configurations

| Point | Parameters | Why |
|---|---|---|
| **Measured (proposed)** | `rf_addr`=4'hb, `pri_sel`=1, `ch_count`=4, ch0-3 conf=4'hf, ch4-30=0 | The bench configuration made consistent: conf matches `ch_count`. The existing tests cover it. |
| Minimal | defaults: `ch_count`=1, ch0=4'h1, `pri_sel`=0 | Smallest area point; no ARS, ED or CBUF. |
| Stretch: max | `ch_count`=31, all conf=4'hf, `pri_sel`=2 | Full feature set, 8 levels. |
| Stretch: mid | 8 channels, `pri_sel`=2 | Intermediate scaling point. |
| Feature subset | all conf=4'h7 | No CBUF, to measure what AM/SWPTR cost. |

Area should scale mostly with channel count: each channel has about 8×32
register bits plus 3 shadow registers. This is an estimate; nothing has
been measured yet.

## 8. Intake decisions this raises

1. **Measured point and stretch points**: see §7.
2. **Lift level**: L1 or L2, per block. The engine moves one word per read
   and write and has no FIFO, so it is an obvious L2 candidate. The
   register file and the bus interfaces could stay L1.
3. **SWPTR**: the reference cannot enable it. Options are to match the
   reference (feature inert), to implement the datasheet behavior as a
   documented deviation, or to drop it.
4. **Pass-through during DMA**: match the reference's unarbitrated takeover,
   or treat it as undefined and exclude it from the contract.
5. **The Wishbone protocol kit**: the previous attempt used `fw-proto-wb`
   (its owner decision 3) for both ports.
6. **The PPA target and flow**: the previous attempt used sky130hd (ORFS)
   as primary and ECP5 as secondary.
