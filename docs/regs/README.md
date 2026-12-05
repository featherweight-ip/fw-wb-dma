# Register specification

`wb_dma.rdl` (the top map: CSR, INT_MSK_A/B, INT_SRC_A/B and the channel
banks) and `wb_dma_ch_regs.rdl` (one channel's bank) are a SystemRDL
transcription of the reference core's register map (freecores/wb_dma,
datasheet rev 1.5). Compile `wb_dma_ch_regs.rdl` first; `wb_dma.rdl`
instantiates it. `NUM_CH` defaults to 4, the measured configuration
(`dma-plan.md` §2).

They are the **specification**, not a generator input. Nothing in the build
reads them. The hand-written sync-level register file (`dma-plan.md` W3) and,
later, the fw-hdl register capability are both checked against them.

The files were written for the legacy model this repository used to hold
(removed in plan step W0). Their header comments still name that model's
files (`src/spl/*.svh`, `src/pss/*`, `src/rdl/flow.yaml`) and its two
generators (peakrdl-fw-hdl, peakrdl-pss); those references are historical.
Where a comment says the legacy model differs from the datasheet, the
reference RTL (`packages/wb_dma/rtl/verilog`) decides, not the legacy model.
