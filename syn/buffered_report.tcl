# Tier A+ (C2b): a row's synth netlist globally placed at 40% utilization
# (no detailed placement, CTS or routing), high-fanout nets buffered by
# repair_design and paths sized by repair_timing on placement wire estimates, then timed with the row's SDC
# (ideal clock). The same recipe for every row. Not part of dfm; run by
# syn/buffered_report.sh. (repair_design without placement only resizes.)
#   env: PLAT (sky130hd platform dir), RES (row's -nr-report results dir),
#   SDC (syn/constraint_noreset.sdc; period from PERIOD_PS)
# The SDC takes its period from ABC_CLOCK_PERIOD_IN_PS: a tight target
# (default 2.5 ns) so repair_timing pushes every row as far as it can.
if {![info exists ::env(PERIOD_PS)]} { set ::env(PERIOD_PS) 2500 }
set ::env(ABC_CLOCK_PERIOD_IN_PS) $::env(PERIOD_PS)
read_lef $::env(PLAT)/lef/sky130_fd_sc_hd.tlef
read_lef $::env(PLAT)/lef/sky130_fd_sc_hd_merged.lef
read_liberty $::env(PLAT)/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
read_db $::env(RES)/1_synth.odb
read_sdc $::env(SDC)
source $::env(PLAT)/setRC.tcl
set_dont_use {sky130_fd_sc_hd__probe_p_* sky130_fd_sc_hd__probec_p_* sky130_fd_sc_hd__lpflow_* *clkdlybuf* *dlygate* *dlymetal*}
set_max_fanout 16 [current_design]
initialize_floorplan -utilization 40 -aspect_ratio 1 -core_space 2 -site unithd
source $::env(PLAT)/make_tracks.tcl
place_pins -hor_layers met3 -ver_layers met2 -random
global_placement -skip_io -density 0.6
estimate_parasitics -placement
repair_design
estimate_parasitics -placement
repair_timing -setup -skip_pin_swap
estimate_parasitics -placement
puts "QOR_BEGIN"
report_design_area
puts "QOR cell_count [llength [get_cells *]]"
report_worst_slack -max -digits 4
report_clock_min_period
puts "QOR_END"
report_checks -path_delay max -fields {fanout cap slew} -digits 3
