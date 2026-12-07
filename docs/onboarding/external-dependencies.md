# External dependencies: wb_dma

What the DMA talks to, which existing collateral covers each partner, what must
be written, and which tools the rest of the onboarding relies on. Configuration
as in the theory of operations: 4 channels, `pri_sel` 1, `rf_addr` 4'hb.

The actors themselves (who drives each port, default behavior, what a test must
control) are listed once, in
[theory-of-operations.md "External actors"](theory-of-operations.md#external-actors).
This file maps each of them to collateral.

Status words: **checked** = read in the installed source or run in this
environment; **guess** = inferred, not yet run.

## 1. Protocols

| Interface | Protocol | Kit | Status |
|---|---|---|---|
| WB0/WB1 slave ports (host, second master) | Wishbone B3 classic, 32-bit, single access; `rty_o` only passed through | `fw-proto-wb` (in `ivpm.yaml` `use`, installed at `packages/fw-proto-wb`) | checked: kit present, initiator/target/monitor roles |
| WB0/WB1 master ports (memory, peripherals) | Wishbone B3 classic, 32-bit, `sel` always 4'hf, CYC follows the engine's `mast_go` (guess: may stay high across words), `rty_i` ignored | `fw-proto-wb` | checked (RTL: `wb_dma_wb_mast.v`, `mast_be <= 4'hf`, `mast_cyc <= mast_go`) |
| DMA handshake `dma_req_i`/`dma_ack_o`, `dma_nd_i`, `dma_rest_i` (×4) | Ad-hoc level/pulse sideband, no standard | none; no fw-proto kit for it exists in the orgs listed by the skill (guess: not searched online, no network) | must be written |
| `inta_o`, `intb_o` | Level interrupt | none needed: a wire observed by the bench | — |
| `clk_i`, `rst_i` | Single synchronous clock, active-high reset | bench | — |

## 2. Fixtures per actor

| Actor | Fixture available | Gap / to write |
|---|---|---|
| Host CPU on WB0 slave | `fw-proto-wb` initiator (`wb_initiator_xtor`, class API `xfer(rsp, req)`; `wb_to_std` adapter gives `std_mem_if` read/write) | none. Register-level helpers come from the register model (item 2.4, later §5) |
| Second master on WB1 slave | `fw-proto-wb` initiator, second instance | none |
| Memory / peripheral on IF0 and IF1 | `fw-proto-wb` target (`wb_target_xtor`; `std_to_wb` / `wb_mem_target` back it with any `fw_mem_if` memory) | **Wait and error injection policy must be written.** The target forwards each access to a class-level `access(rsp, req)` and drives ERR when `rsp.err` is set, so a test can delay or fail any access, but the kit's memory adapter has no knobs for it. Write a memory target class with per-address/per-access wait count and `err` injection (the upstream `wb_slv_model.v` has `delay` 0-15 and a poked `err`) |
| Protocol checking on all four WB ports | `fw-proto-wb` monitor and `wb_proto_checker.sv` (B3 rules, also used for its formal proof) | none; bind one per port (guess: checker accepts CYC held across several STB phases; check when first bound) |
| DMA requesters, descriptor control | none | **DMA handshake driver to write**: per channel, raise `req` and hold until `ack` (or hold past `ack` on command), pulse `nd` and `rest` at a chosen cycle or chunk boundary; plus a monitor that records req/ack timing for the scoreboard |
| Interrupt controller | none needed | a small monitor recording rise/fall cycles of `inta_o`/`intb_o` for latency checks |
| Reference bench models | upstream `wb_mast_model.v`, `wb_slv_model.v` (ported in `tests/ref/`) | kept for the reference bench only; not reused by the new bench |

### Timing differences to plan for

- The kit target acknowledges no earlier than one cycle after STB (its FSM
  takes the request in `WATCH` and drives ACK only in `RESP`;
  `wb_target_xtor_core.sv`). The upstream memory model acks combinationally
  (zero wait). So with the kit target every access has at least one wait
  state, and the reference figure of 2 cycles/word (src/ref/UPSTREAM.md
  "Timing measurements") will not reproduce cycle for cycle. Checked by
  reading the core, not run. Options for §3/§4: compare the reference and
  the new design under the same target (both see the same wait state), or
  write a zero-wait memory target for timing runs.
- The kit target waits for STB to drop (`DRAIN`) before taking the next
  request. The DMA master drops STB between words (`mast_stb <= mast_go &
  !mast_wait`), so this should match. Guess: holds for every engine state;
  check when the first transfer runs on the kit.
- Kit transactors support ACK/ERR only (no RTY, no CYC-hold for RMW). The
  DMA ignores `rty_i` and does no RMW, so nothing is lost; pass-through RTY
  from IF targets to the slave port cannot be exercised with the kit
  (behavior inventory lists RTY as ignored).

## 3. Register, model and verification collateral

| Item | Status | Notes |
|---|---|---|
| SystemRDL description | on `origin/backup` only (`docs/regs/*.rdl`); brought over in item 2.4 | |
| SystemRDL compiler (`systemrdl-compiler`, `peakrdl`) | **not installed** (checked: `import systemrdl` fails in `packages/python`) | needs a `dev` dependency (PyPI `peakrdl`); install needs network |
| peakrdl-fw-hdl, peakrdl-pss | not installed | needed in §5 if registers are generated; not needed to write the spec |
| PSS (`pssc`, PSS libraries) | not installed | decision on whether PSS is used belongs to §4 |
| fw-hdl verification library `fw-hdl-dv` | installed but empty (README and LICENSE only) | planned upstream; nothing to reuse yet |
| fwvip-wb | not installed; its transactor core now lives in `fw-proto-wb` | nothing extra needed |
| fw-hdl, fw-hdl-rt-sv, fw-hdl-fe-sv, fw-hdl-spec, zuspec-* | installed | used from §4 on |
| svunit, cocotb | installed (svunit package; `cocotb-config` in python) | available, not planned |

## 4. Tooling

All checked as on `PATH` under `direnv exec .` unless marked.

| Tool | Version / location | Used for |
|---|---|---|
| Verilator | 5.055 devel | reference bench, coverage, later new-design sims, lint |
| Icarus Verilog | `packages/iverilog` | second simulator (not yet run on this IP) |
| xezim | `packages/xezim` | second simulator with UVM/DPI-C (not yet run) |
| Yosys with `read_slang` | `packages/yosys` | synthesis (tier A) via `syn/slang_flat.py` |
| sv2v | v0.0.13-13, `packages/yosys/bin/sv2v` | available; §1 used yosys `read_slang` instead |
| SymbiYosys (`sby`), eqy, mcy | `packages/yosys/bin` | formal equivalence/bounded checks (§3/§6, not yet run) |
| OpenROAD / ORFS, sky130hd PDK | `packages/openroad-bin`, `openroad-pdk-sky130`, `dv-flow-liborfs` | tier-B place and route (§1.4); liborfs sub-packages need a manual `uv pip install` after `ivpm update` |
| nextpnr | `packages/nextpnr` | FPGA rows, not in scope |
| dv-flow (`dfm`) + libhdlsim, libhdltest, libhdllint, libsynth, liborfs, libformal | `packages/dv-flow-*` | every build and run |

## 5. Work this creates

1. DMA handshake driver and monitor (req/ack/nd/rest, per channel). §5 bench.
2. Memory target with per-access wait count and error injection on top of the
   kit target. §5 bench.
3. Zero-wait memory target, or a rule that timing is compared under equal
   wait states. Decide in §3 (equivalence contract).
4. Interrupt-line monitor. §5 bench.
5. Add a SystemRDL compiler to the `dev` dependencies to parse
   `docs/regs/*.rdl` (needs network for `ivpm update`).
