# constraint.sdc plus a false path from rst_i: tier A does no buffering, so
# the unbuffered reset net (fanout 200-1600) sets the worst path in every
# row. These rows (sky130-<r>-nr-*) give the register-to-register speed.
# A full copy, not `source`: ORFS copies the SDC away from syn/.
set clk_period [expr {$::env(ABC_CLOCK_PERIOD_IN_PS) / 1000.0}]
set clk_io_pct 0.2

set clk_port [get_ports clk_i]
create_clock -name core_clock -period $clk_period $clk_port
create_clock -name vclk_core_clock -period $clk_period

set_input_delay [expr {$clk_period * $clk_io_pct}] -clock vclk_core_clock \
    [all_inputs -no_clocks]
set_output_delay [expr {$clk_period * $clk_io_pct}] -clock vclk_core_clock \
    [all_outputs]
set_false_path -from [get_ports rst_i]
