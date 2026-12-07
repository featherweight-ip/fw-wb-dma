# wb_dma theory of operations

§2 of the `fw-ip-onboard` process. What the DMA does, independent of how
the reference implements it, at the measured configuration: 4 channels
(ch0-3 conf = 4'hf: EN, ARS, ED, CBUF), `pri_sel` = 1 (4 priority levels),
`rf_addr` = 4'hb, `ch_count` = 4. The register map, ports and hierarchy are
in [intake-analysis.md](intake-analysis.md) §2-4 and are not repeated here.
Where the datasheet and the RTL disagree, the RTL decides unless the
disagreement is a recorded defect ([behavior-inventory.md](behavior-inventory.md),
disposition log). RTL paths are relative to `packages/wb_dma/rtl/verilog`.

Owner decisions that shape the contract (wb_dma-plan.md "Decisions"): SWPTR
is dropped (4) and pass-through during an active DMA is not in the contract (5).

## Overview

A word-wide (32-bit) DMA controller with two Wishbone interfaces (IF0, IF1),
each a master/slave pair, and up to 31 channels sharing **one** transfer
engine. A channel describes a copy of TOT_SZ words from a source address
(A0) on a source interface (SRC_SEL) to a destination address (A1) on a
destination interface (DST_SEL), optionally incrementing each address,
masked by an address mask (AM0/AM1) for circular buffers. A transfer is
cut into chunks of CHK_SZ words; the engine re-arbitrates between channels
after every chunk. A channel starts either at once (software mode) or on a
hardware request per chunk (handshake mode). Channels may chain
transfers from a linked list of descriptors in memory (always read over
IF0), or reload their own registers to repeat (auto-restart). Each
channel raises chunk-done, done and error events, routed through two
masks onto two interrupt outputs (INTA, INTB). A slave access outside the
register range passes straight through to the other interface's master.

## Operations and scenarios

| Operation | Triggered by | Effect | Completes when |
|---|---|---|---|
| Register write / read | WB0 slave access with `adr[31:28]` = `rf_addr` | Writes or reads one 32-bit register; reading CHn_CSR clears ERR and the three interrupt sources | ack, 3 edges after cyc&stb (two-cycle access) |
| Software transfer (MODE=0) | CHn_CSR write with EN=1 (USE_ED=0) | TOT_SZ words copied, one read then one write per word, in chunks of CHK_SZ | the last word's write ack; then DONE=1, EN=0, done interrupt source |
| Hardware-handshake transfer (MODE=1) | EN=1 and `dma_req_i[n]` high | One chunk per request; `dma_ack_o[n]` pulses for one cycle at the end of each chunk | as software, after the last chunk |
| Linked-list transfer (USE_ED=1) | EN=1 with DESC pointing at a 16-byte-aligned descriptor | 4-word fetch over IF0 (DESC_CSR, ADR0, ADR1, NEXT), loads TOT_SZ, A0, A1 and CSR[4:1] (INC_SRC, INC_DST, SRC_SEL, DST_SEL), then copies; the next start fetches NEXT | a descriptor with EOL set completes; then DONE, EN=0 |
| Auto-restart (ARS=1, USE_ED=0) | completion of a transfer | TOT_SZ/CHK_SZ, A0, A1 reloaded from the values software last wrote; channel stays enabled | never on its own; no DONE and no done interrupt (only chunk interrupts) |
| Restart (`dma_rest_i[n]`, REST_EN=1) | `dma_rest_i` pulse | Reloads the shadow copy (last descriptor's or software's values) and marks the descriptor pointer valid, so the current descriptor is redone without a refetch | next transfer start |
| Next descriptor (`dma_nd_i[n]`) | `dma_nd_i` with `dma_req_i` | Ends the current descriptor at the next chunk boundary; with SZ_WB=1 writes `{20'h0, remaining}` to word 0 of that descriptor over IF0 | the write-back ack, or UPDATE without SZ_WB |
| Next descriptor, no request | `dma_nd_i` without `dma_req_i` | Invalidates the pointer; if the current descriptor had EOL, sets DONE | registered next cycle |
| Stop (CHn_CSR bit 9) | CSR write with STOP=1 | Aborts **the transfer the engine is running, whichever channel it is for** (`dma_abort = |ch_stop`, `wb_dma_rf.v:328`); sets ERR and the error source on the served channel | engine back to IDLE through UPDATE |
| Bus error | `wb0_err_i` / `wb1_err_i` during a transfer | Same as stop for the served channel | as stop |
| Pause | global CSR bit 0 = 1 | Engine stops taking new chunks; current chunk finishes first (PAUSE is entered only from IDLE) | CSR reads `paused` = 1; clears when bit 0 is written 0 |
| Pass-through | WB0 (WB1) slave access outside the register range | Combinationally drives the WB1 (WB0) master; ack/err/rty/data return the same way | the far slave's ack |

## Rules and invariants

### Resources

- **One engine**, exclusive: at most one channel is in a transfer (state ≠
  IDLE) at a time; `ch_busy` is true for at most one channel.
- **Two masters** (IF0, IF1), each shared between the engine and the other
  interface's pass-through. Pass-through takes the master with no
  arbitration; the contract requires that it is not used while the engine
  owns that master (decision 5).
- **Descriptor fetch and SZ_WB write-back always use IF0**, whatever
  SRC_SEL/DST_SEL say.
- **4 channels** at the measured point, each with its own registers,
  shadows, interrupt sources and handshake lines. Channels 4-30 do not
  exist: their registers read 0, writes are ignored.
- **Arbitration**: among *valid* channels (EN=1, ERR clear at start, and in
  MODE=1 a registered request not yet acknowledged), the highest priority
  level (CSR[15:13], 4 levels used at `pri_sel`=1) wins; within a level, a
  round-robin arbiter that parks on the last grant. A grant lasts one chunk.

### Dataflow

- Software transfer: consumes a programmed channel (CSR, SZ, A0, A1,
  AM0/1); produces TOT_SZ words at the destination, the channel's final
  counters (TOT_SZ = remaining, A0/A1 = next addresses, written back at
  each chunk end), DONE, and interrupt sources.
- Each chunk consumes one grant (and in MODE=1 one request) and produces
  one chunk-done event (int_src[2]) and in MODE=1 one `dma_ack_o` pulse.
- A descriptor consumes 4 words at DESC (16-byte aligned; DESC[3:0] is
  ignored on write, bit 0 reads back as `ptr_valid`) and produces one
  transfer; NEXT becomes the new DESC.
- `dma_nd_i` with SZ_WB consumes the remaining count and produces one
  write to the previous descriptor's DESC_CSR word (clobbering its EOL and
  config bits).

### Memory

- Per word: one read of the source, then one write of the destination; no
  buffering, so the write always follows its read and words are in address
  order. CYC is held for the whole chunk.
- Addresses advance by one word when INC_SRC/INC_DST is set; bits [31:4]
  of the increment are kept only where AM has a 1, so AM = 0xFFFFFFF0
  (reset) is a linear buffer and a mask with zeros wraps within a
  2^k-word-aligned window. The low 2 word-address bits (16 bytes) always
  increment.
- Descriptor words are read in order 0, 1, 2, 3 from DESC[31:4]; the
  write-back goes to the previous descriptor's word 0.
- TOT_SZ is in words (12 bits, up to 4095); TOT_SZ = 0 is not a defined
  size (guess: one word moves; not checked). CHK_SZ (9 bits used, 11
  stored) = 0 means the whole transfer is one chunk. SZ bit 15
  ("infinite") stops the total counter from ever ending the transfer.

## Hardware

### How data moves

`wb_dma_de` reads one word on the source master (A0 counter) and holds it
on the destination master's output, then writes it at the A1 counter. With
zero-wait slaves this is 2 cycles per word; each chunk adds 4 cycles of
turnaround, a descriptor 6 cycles (src/ref/UPSTREAM.md "Timing
measurements"). Engine states: IDLE, READ, WRITE, UPDATE (write counters
back to the channel), WB (SZ_WB write-back), LD_DESC1-5, PAUSE.

### How control works

- `wb_dma_ch_sel` computes `valid` per channel, a registered highest-level
  encoder and per-level round-robin arbiters, and muxes the selected
  channel's registers into the engine. `de_start` pulses when the selected
  channel becomes valid, or after a chunk (`next_ch`) when it still is.
- The engine counts words (TOT_SZ) and chunk words (CHK_SZ); at a chunk or
  transfer end it goes through UPDATE, which signals `dma_done` (chunk) or
  `dma_done_all` (transfer, or `nd` at a chunk boundary).
- `wb_dma_ch_rf` turns those into channel state: DONE/EN, ERR, interrupt
  sources, ARS reload from shadow, descriptor pointer valid/invalid, EOL.

### Interaction with the system

- Software programs the DMA through the WB0 slave only; WB1 slave
  register-range accesses are acked but ignored (reads 0).
- The two master ports carry the data and (IF0) descriptors. `err_i`
  aborts; `rty_i` is ignored by the engine (`doc/STATUS.txt`); `sel_o` is
  always 4'hf.
- Peripherals pace MODE=1 channels on `dma_req_i`/`dma_ack_o`, and steer
  descriptor lists with `dma_nd_i`/`dma_rest_i`.
- `inta_o`/`intb_o` are level outputs, registered (valid one clock after
  reset releases); they stay high until software reads the CSR of every
  contributing channel or masks it.
- One clock, `rst_i` active high, asynchronous inside. Addresses, sizes,
  shadows and engine counters have no reset.

### Configuration space

| Parameter | Range | What it changes |
|---|---|---|
| `rf_addr` | 4 bits (measured 4'hb) | Value of `adr[31:28]` that selects the register file on either slave; everything else passes through |
| `pri_sel` | 0, 1, 2 (measured 1); 3 undefined | Priority levels 2, 4, 8 (CSR[15:13] bits used: 1, 2, 3) |
| `ch_count` | 1-31 (measured 4) | Width of the `dma_*` handshake ports only |
| `chN_conf[0]` EN | 0/1 (measured ch0-3 = 1) | Channel exists: registers, valid, interrupts |
| `chN_conf[1]` ARS | 0/1 | Shadow registers, ARS and REST reload |
| `chN_conf[2]` ED | 0/1 | Descriptor pointer, USE_ED, EOL, `nd` |
| `chN_conf[3]` CBUF | 0/1 | AM0/AM1 registers (else fixed FFFFFFF0) and SWPTR (dropped) |

## Software

### Observable and unobservable behavior

Observable through registers: CHn_CSR EN, BUSY, DONE, ERR, the three
interrupt sources, and CSR[4:1] after a descriptor load (they change to the
descriptor's values); progress, because TOT_SZ, A0 and A1 are written back
at every chunk end (TOT_SZ reads the remaining count, A0/A1 the next
addresses); DESC (NEXT after each fetch) and `ptr_valid`; `paused`;
INT_SRC_A/B = mask & channel interrupt.

Not observable: the shadow (reload) registers, CHK_SZ progress within a
chunk, the arbiter's round-robin position, the previous-descriptor pointer,
SZ bit 15 readback aside, which channel won a tie, and the order of chunk
grants except through memory side effects or bus traces.

### Software's view of external events

`dma_req_i` shows only as transfer progress and chunk interrupts; `dma_ack_o`
is invisible to software. `dma_nd_i` shows as an early end of a descriptor
(and its DESC_CSR word rewritten, with SZ_WB). `dma_rest_i` shows as
counters reloaded. A bus error shows as ERR and the error interrupt on the
served channel; there is no record of the failing address.

### HW/SW interaction rules

- Program SZ, A0, A1, AM, DESC before the CSR write that sets EN; the
  datapath registers have no reset value.
- A CSR write sets DONE to !EN: enabling clears DONE, disabling sets it.
- Reading CHn_CSR clears ERR and all three interrupt sources (read-to-clear,
  one read handles all). A channel with ERR set does not start; read the
  CSR to clear it.
- The interrupt enables (CSR[19:17]) gate the sources into the channel
  interrupt; INT_MSK_A/B select which channels reach INTA/INTB. Both are
  levels.
- STOP is a write-only pulse, and it aborts the engine's current transfer
  regardless of which channel's CSR carried it; only write STOP to the
  channel that is BUSY.
- PAUSE takes effect at the next chunk boundary; poll CSR `paused`.
- MODE=1 requests are level-sensitive: a requester that keeps `dma_req_i`
  high after `dma_ack_o` gets another chunk.
- Do not issue a pass-through access on a slave while the engine uses the
  opposite master (decision 5).
- Writing DESC while a channel is enabled races with the engine's own
  NEXT update (guess; not checked).

## External actors

| Actor | Interface | Default behavior | Behaviors a test must control |
|---|---|---|---|
| Host CPU | WB0 slave | Programs registers, reads status | Access timing relative to chunk ends (STOP, PAUSE, CSR read-to-clear races) |
| Second bus master | WB1 slave | Pass-through accesses to IF0 targets | When it accesses (idle only, decision 5); register-range accesses (ignored) |
| Memory / peripheral on IF0 | WB0 master | Zero-wait acks, holds data and descriptors | Wait states (0-15 in the bench), `err_i` on a given access, `rty_i` (ignored), content |
| Memory / peripheral on IF1 | WB1 master | as IF0 | as IF0 |
| DMA requesters (×4) | `dma_req_i`/`dma_ack_o` | Hold req until ack | Request timing, holding req past ack, simultaneous requests across priorities |
| Descriptor control | `dma_nd_i`, `dma_rest_i` | Idle low | Pulse timing relative to chunk boundaries, nd with and without req |
| Interrupt controller | `inta_o`, `intb_o` | Level sampled | None beyond observing; response latency (3 cycles from last ack) |
| Clock/reset | `clk_i`, `rst_i` | Single clock | Reset mid-transfer (registers without reset) |
