# fw-wb-dma

The OpenCores WISHBONE DMA/Bridge
([freecores/wb_dma](https://github.com/freecores/wb_dma)) written with
fw-hdl, following fw-des: a process-level data engine, a sync-level
register file and a pin-level bridge in one class model on the canonical
fw-hdl API (fw-hdl-spec, fw-hdl-rt-sv, fw-hdl-fe-sv), pin-compatible with
`wb_dma_top`, verified side by side against the reference core, lowered
through `run()` lowering and measured on sky130 next to the original.

Plan, decisions and status: [dma-plan.md](dma-plan.md). A fresh session
starts from its §0.

**State (2026-12-04): W0 done.** The repository has the fw-des layout and
the reference is pinned; the only test so far checks that the reference
builds and resets (`ref-reset`). The legacy model on the frozen
pre-2026-11 fw-hdl front end was removed (it stays in git history); only
its register map was kept, as `docs/regs/`.

## Layout (as planned; created by steps W0-W7)

- `docs/regs/`: the register map as SystemRDL, kept as the specification
  of the reference's registers (transcribed from the datasheet rev 1.5).
- `src/ref/`: the reference as compiled (the core comes from ivpm,
  `packages/wb_dma`, pinned in `ivpm.yaml`), the Verilator flags it
  needs, the shared payload and descriptor types.
- `tests/ref/`: the reference's own bench, ported to Verilator and made
  self-checking, run on the reference and on ours.
- `src/spl/`: the fw-hdl model: `fw_wb_dma_de` (the `run()` engine),
  `fw_wb_dma_rf`, `fw_wb_dma_irq`, `fw_wb_dma_bridge`, the arbiter
  function.
- `src/spl-rtl/`: `fw_wb_dma_top`, the model on the reference's pins.
- `src/rtl/`: the lowering top and the pin-rename shim.
- `tests/rf/`, `tests/eq/`: register lock-step bench; the side-by-side
  bench (ours against the reference, and lowered against rt-sv).
- `syn/`, `syn/sky130/`: ECP5 (secondary) and sky130hd (primary)
  measurement; results and `comparison-sky130.md`.

## Running (after W0)

    ivpm update                       # fetch packages/, including the reference
    direnv allow
    direnv exec . dfm run ref-reset   # the reference builds and comes out of reset idle
    direnv exec . dfm run ref-smoke   # the reference under its ported bench (W1)
    direnv exec . dfm run spl-smoke   # the fw-hdl model under the same bench
    direnv exec . dfm run eq          # side by side with the reference
    direnv exec . dfm run rtl-eq      # the lowered design, lockstep and side by side
    direnv exec . dfm run smoke
    direnv exec . dfm run -j 8 syn-sky130
