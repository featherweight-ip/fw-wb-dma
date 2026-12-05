# One SDC for every fw-wb-dma row on sky130 (copied from fw-des): the period is
# the design's clock_period_ps (orfs.DesignConfig -> ABC_CLOCK_PERIOD_IN_PS),
# I/O delays are 20% of it on a virtual clock. The clock port is `clk_i`
# (wb_dma_top's pins).
set clk_period [expr {$::env(ABC_CLOCK_PERIOD_IN_PS) / 1000.0}]
set clk_io_pct 0.2

set clk_port [get_ports clk_i]
create_clock -name core_clock -period $clk_period $clk_port
create_clock -name vclk_core_clock -period $clk_period

set_input_delay [expr {$clk_period * $clk_io_pct}] -clock vclk_core_clock \
    [all_inputs -no_clocks]
set_output_delay [expr {$clk_period * $clk_io_pct}] -clock vclk_core_clock \
    [all_outputs]
