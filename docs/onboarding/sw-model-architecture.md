# wb_dma software-model architecture

Item 5.2 of the onboarding (skill guidance `reference/05-design.md`, "Software-model
architecture"). Inputs: decisions 8, 12 and 14 (wb_dma-plan.md), the construct assessment ("HW/SW
interface", "SW model" row), the equivalence contract (completion points C1-C7) and
[hw-architecture.md](hw-architecture.md) ("Engine inside").

Marks: **checked** = seen in a run during onboarding; **guess** = not run yet, to be checked in
the increment named.

## Summary

The software model is the **same fw-hdl source as the hardware**, run at transaction level: the
engine's `run()` processes and the register file, with the engine's bus ports bound to a host
memory instead of `wb_initiator`, and the pin-level blocks (slaves, `hs`, `irq`) replaced by
method calls and events. It is register- and interrupt-accurate and loosely timed. Because
fw-hdl has no C/Python back end yet (decision 14: back end deferred, gap recorded), the first
host is **rt-sv** (the fw-hdl SV runtime in a stock simulator); a C host follows when a back end
exists, from the same source. Nothing is hand-written twice: no separate C model of the engine.

Uses it must serve (decision 8): **memory copy** (software programs a channel and waits for
done), **event signalling** (chunk/done/error interrupts drive software), **HW-triggered
transfers** (a peripheral's `dma_req` starts each chunk, MODE=1).

## What the model is

| Aspect | Choice | Why |
|---|---|---|
| Level | Register- and interrupt-accurate; memory effects word-exact; loosely timed | What software can observe (theory of operations "Software") and no more |
| Relation to RTL | **Refinement**: every behavior of the model is one the reference could show (contract, "Software model") | The engine's freedom (E4, O1-O8) is the model's freedom too; the model picks one legal schedule |
| Source | The fw-hdl design itself, built with `ENG_MODE = single` | `single` is the reference's dataflow (read, write, next word) and the simplest legal schedule; it is also the easiest to debug |
| Not modelled | Bus-cycle shape, wait states, pass-through (decision 5: only while idle, a pin-level path), arbiter cycle timing, SWPTR (reads 0, decision 11) | Not observable by software, or outside the contract |
| Generated vs hand-written | Engine, register semantics, channel state, arbiter: **from the design source**. Host memory, event bridge, fixtures: hand-written, small (below) | Back end deferred; rt-sv runs the source as is |

### Virtual time

One virtual time unit = one model step of the engine. Function that depends on time in the
reference is reduced to *order*:

- PAUSE takes effect at the next chunk boundary: the model checks `paused` at the top of the
  engine loop, as the RTL does (C6).
- `dma_nd_i` / `dma_rest_i`: accepted only at chunk boundaries (the contract's window); driven
  elsewhere they are outside the contract (decision 10), and the model applies them at the next
  boundary.
- STOP aborts at the next word access (O5).
- Interrupt latency is zero in the model (O1 leaves it free); the interrupt rises at the same
  completion point as in RTL.
- A fixture's "delay N" (below) counts engine word accesses, so the same rule gives the same
  order in model and RTL even though cycle counts differ.

## Host

| Stage | Host | Status | What runs |
|---|---|---|---|
| 1 (now) | **rt-sv** in Verilator (same simulator as the benches) | ports, `run()`, arrays available in rt-sv (construct assessment, "Constructs", rt-sv column, **checked** by its tests); this DMA in rt-sv **guess**, checked in the first engine increment | `wb_dma_model` top: `regs`, `chans`, `arb`, `engine` from the design; host memory and event bridge as fw-hdl components |
| 2 (when a back end lands) | generated C (zuspec-be-sw) or Python (zuspec-be-py), linked into an ISS/Renode/QEMU device | **missing**: fe-sv imports neither (assessment, Evidence row "SW model"); gap in packages/fw-hdl/docs/construct-gaps.md | the same `wb_dma_model` top |
| fallback | hand-written C model of the same API | only if stage 2 does not come and an OS/firmware user needs one | — |

Stage 1 is enough for the decision-8 uses as *tests*: a behavioral payload (an SV task sequence
or a PSS-generated test) plays software. Running real firmware on an ISS waits for stage 2.

## Assembly: the model's boundary

The model exposes the hardware's boundary at transaction level, so a system description can
connect it the same way as the RTL:

| Hardware boundary | Model port | Bound to (stage 1) |
|---|---|---|
| WB0 slave, register range | target export `reg_if : wb_proto_if` (`access(adr, we, sel, dat) -> (dat, err)`) on `regs` | the executor (test payload / ISS bus) at the system address map's DMA base (`RF_ADDR` nibble, decision 2: 4'hb) |
| WB1 slave, register range | same export, writes dropped, reads 0 (D18) | rarely used; bound for completeness |
| WB0 / WB1 master (engine) | engine ports `m0`, `m1 : wb_proto_if` (P6) | `host_mem` instances: one shared memory with both ports aliasing it (default), or two memories for split-bus systems |
| `inta_o`, `intb_o` | level outputs driven by `irq` logic, plus events `inta_rise/fall`, `intb_rise/fall` | interrupt controller of the system, or the payload's wait |
| `dma_req_i[n]`, `dma_ack_o[n]`, `dma_nd_i[n]`, `dma_rest_i[n]` | per channel: method `req(n, level)`, event `ack(n)`, methods `nd(n)`, `rest(n)` | the peripheral fixture (below) |
| Observation points | events `chunk_done(ch)`, `desc_done(ch)`, `done(ch)`, `error(ch)`, `paused`, `quiescent` = C2-C7 | scoreboard and fixtures |

The engine is unchanged between RTL and model: only the binding of `m0`/`m1` changes (to
`wb_initiator` in RTL, to `host_mem` in the model). This is the reason the design uses P6 ports
rather than put/get records (hw-architecture.md, "Engine inside").

From the same system description the assembly should generate: the address map, a C header of
register offsets and fields (from docs/regs/*.rdl), and a device-tree node (`reg`,
`interrupts`). Until a SystemRDL compiler is installed (env: not installed) the header is
hand-written from the RDL, as the register file is (decision 14 debt).

## Control API (software's view)

A thin driver over the register map, the same in model and RTL tests (it only does register
accesses through the executor):

| Call | Registers | Completion |
|---|---|---|
| `ch_copy(ch, src, dst, words, chunk, flags)` | SZ, A0, A1, AM0/1, then CSR with EN (program order per ToO "HW/SW interaction rules") | C4 |
| `ch_copy_list(ch, desc_ptr, flags)` | DESC, CSR with USE_ED | C3 per descriptor, C4 at EOL |
| `ch_hw_trigger(ch, ...)` | as `ch_copy` with MODE=1 | C2 per `dma_req` |
| `ch_wait(ch)` | interrupt (or poll CSR); reads CSR once (read-to-clear ERR and sources) | returns DONE / ERR |
| `ch_stop(ch)`, `pause(on)` | CSR STOP pulse on the BUSY channel; global CSR PAUSE, poll `paused` | C5, C6 |
| `irq_route(ch, a, b)` | INT_MSK_A/B, CSR[19:17] | — |

## Fixtures

Programmable stand-ins for the external actors (decision 12 list). Each is a fw-hdl component
with a small method API; the same API drives the RTL-side fixture (on kit pins) and the model-side
one (on ports), so a test is written once.

| Fixture | Default behavior | Reactions (trigger → action) | Records | Runs in |
|---|---|---|---|---|
| `host_mem` / WB memory target (kit `fw-proto-wb` target with injection) | sparse word memory, every access acks; RTL side: configured wait states (decision 12: no zero-wait-only model) | address range → `err` on the next access; access count N → `err`; address range → set wait states (RTL only; model ignores latency) | every access (port, adr, we, data, resp) to the ledger; final image for E4 | model, RTL; lowerable (kit target) **guess** |
| peripheral (`dma_req`/`ack`/`nd`/`rest` driver+monitor) | per channel: idle; when armed, raises `req` and lowers it after each `ack` (one chunk per request) | `ack` count N → raise `nd` / `rest` at the next chunk boundary; virtual time T → raise `req`; `ack` → keep `req` high for K more chunks (level semantics, ToO) | `ack` sequence per channel (E1) | model, RTL |
| interrupt monitor | none (passive) | `inta`/`intb` rise → call the payload's handler (event signalling use) | rise/fall sequence relative to completion points (E1, O1) | model, RTL |
| scoreboard | none (passive) | at C4/C5/C7 → compare memory image and register reads | contract row proved per check (evidence ledger) | model, RTL |

**Rule semantics** (same in every host): a reaction triggered by access *k* takes effect on
access *k+1* of the same port, never on the triggering access, except `err` on an address
range, which applies to the matching access itself. `nd`/`rest` reactions take effect at the next
chunk boundary. A delay counts engine word accesses, not cycles. These are exactly the points the
contract treats as timing-independent, so a test gives the same result in model and RTL.

**Control paths**: stage 1 has SV method calls only (tests and PSS actions call the same
methods). A memory-mapped fixture control window with a C API waits for stage 2 (an ISS needs
it). PSS actions planned: `copy`, `copy_list`, `hw_chunk_request`, `inject_bus_error`, `stop`,
`pause`; the peripheral and the memory target are PSS resources shared with the DMA's channels.

**Shared primitives**: no library exists yet (skill guidance). The triggers used here (address
range, access count, ack count, virtual time) and actions (err, wait states, drive line) go in
the construct-gap register entry for fixture primitives when the fixtures are built (§6).

## How the model is compared

The model is checked against the RTL of the new design (and so, through the RTL's own
comparison, against the reference), in **lockstep at completion points**:

1. The same test (payload + fixture programming) runs on the model and on the RTL bench.
2. At each completion point C1-C7 both sides emit the event; the scoreboard compares:
   register reads (C1, every software-visible register at C4/C5/C6), the `ack` sequence per
   channel (C2), the interrupt rise/fall sequence (C4/C5), and the memory image at C3/C4/C5/C7
   (E4).
3. Not compared: word order and interleaving on the masters, bus-cycle shape, latencies (O1-O6
   leave them free). The model's access trace is recorded but only checked against O3/O4/O6
   (accesses that are not plain memory; read before its write; all 4 descriptor words before
   use, SZ_WB write-back before C3).
4. Refinement check: the model's sequence of completion points must be one the RTL can show for
   the same stimulus. With `ENG_MODE = single` and one active channel, it is the same sequence;
   with several channels, O8 fixes only priority order and leaves equal-priority order free.
   The model uses the design's own `arb` (round-robin), so it matches the new RTL exactly; against
   the reference, equal-priority chunk order is compared as a set per boundary, not a sequence.
   Mid-transfer register reads are checked against O7 (progress monotonic), not for equality.

## Gaps and debts used here

| Item | Effect on the model | Record |
|---|---|---|
| No C/Python back end (decision 14) | stage 1 only; no firmware on an ISS | construct-gaps.md "SW-model back end" |
| No SystemRDL compiler | C header hand-written from the RDL | decision 14 debt (register file) |
| No fixture-primitive library | fixtures written for this IP, API kept small | construct-gap register, at §6 |
| DMA in rt-sv not yet run | stage-1 host is a **guess** until the first engine increment runs `wb_dma_model` | testplan increment list (5.3) |
