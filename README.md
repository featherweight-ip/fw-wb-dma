# fw-wb-dma

The OpenCores WISHBONE DMA/Bridge ([freecores/wb_dma](https://github.com/freecores/wb_dma)),
being re-written with [fw-hdl](https://github.com/featherweight-hdl/fw-hdl) and verified side by
side against the original core. The onboarding follows the `fw-ip-onboard` agent skill; where it
stands is in [wb_dma-plan.md](wb_dma-plan.md).

## Setup

```sh
ivpm update -d dev      # fetches the reference (pinned), the flow and the tools into packages/
direnv allow
```

## Running

```sh
direnv exec . dfm run smoke       # the smoke cases
direnv exec . dfm run tests       # every suite
direnv exec . dfm run ref-reset   # the reference builds under Verilator and resets idle
```

## Layout

| Path | What |
|---|---|
| `flow.yaml` | dfm project (`org.fwip.wb_dma`) |
| `src/ref/` | the `ref` view: `packages/wb_dma/rtl/verilog`, compiled in place |
| `tests/ref/` | suites run on the reference alone |
| `docs/onboarding/` | intake analysis and onboarding records |

## License

Apache-2.0 for this project. The reference keeps its own OpenCores BSD-style notice
((C) 2000-2002 Rudolf Usselmann); files derived from it keep that notice.
