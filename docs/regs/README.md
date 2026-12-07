# Register specification

`wb_dma.rdl` (the top map: CSR, INT_MSK_A/B, INT_SRC_A/B and the channel
banks) and `wb_dma_ch_regs.rdl` (one channel's bank) are a SystemRDL
transcription of the reference core's register map (freecores/wb_dma,
datasheet rev 1.5). Compile `wb_dma_ch_regs.rdl` first; `wb_dma.rdl`
instantiates it. `NUM_CH` defaults to 4, the measured configuration
(wb_dma-plan.md, Decisions).

They are the **specification**, not a generator input. Nothing in the build
reads them. The hand-written sync-level register file (`dma-plan.md` W3) and,
later, the fw-hdl register capability are both checked against them.

The files were written for the legacy model this repository used to hold
(removed in plan step W0). Their header comments still name that model's
files (`src/spl/*.svh`, `src/pss/*`, `src/rdl/flow.yaml`) and its two
generators (peakrdl-fw-hdl, peakrdl-pss); those references are historical.
Where a comment says the legacy model differs from the datasheet, the
reference RTL (`packages/wb_dma/rtl/verilog`) decides, not the legacy model.

## Reconciliation with the reference RTL (onboarding item 2.4)

Brought over from `origin/backup` and checked field by field against
`wb_dma_rf.v` (read mux, `csr`) and `wb_dma_ch_rf.v` (`ch_csr`, `ch_txsz`,
`pointer`, `sw_pointer`). Changes made:

| Register | Was | Now (RTL) | Inventory |
|---|---|---|---|
| CSR (global) | PAUSE rw | bits 7:1 stored but unreadable; read returns engine `paused` | — |
| CHn_CSR.CH_EN | written bit | reads effective enable | D07 |
| CHn_CSR.STOP | sets ERR, hw-cleared | reads 0; aborts the engine's current transfer on any channel | D12 |
| CHn_CSR.DONE | "not set while ARS" | any CSR write loads NOT CH_EN; ARS in software mode never sets it | D13 |
| CHn_CSR.ERR | kept until re-arm | cleared by CSR read (`rclr`) | B19, D08 |
| CHn_SZ | CHK_SZ [24:16], no bit 15 | CHK_SZ [26:16] (engine uses 9 bits); SZ_INF bit 15 stored | D04 |
| CHn_A0/A1 | [31:0] | [31:2], low bits read 0 | — |
| CHn_AM0/AM1 | [31:0], reset FFFFFFFC | [31:4], reset FFFFFFF0 | D06 |
| CHn_DESC | [31:0] | PTR [31:4] + read-only VALID bit 0 | D05 |
| CHn_SWPTR | working stall | documented as broken (shifted readback, EN unsettable) | D07 |

The files are not parsed by any tool yet: no SystemRDL compiler is installed
(`import systemrdl` fails in `packages/python`). Add `peakrdl` to the `dev`
dependencies to check them.
