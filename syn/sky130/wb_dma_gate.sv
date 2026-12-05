// fw-wb-dma W6b: a row's synthesized netlist (wb_dma_syn_<row>, no
// parameters) behind the reference bench's DUT slot. The bench passes
// wb_dma_top's 11 parameters; both rows were synthesized at those values
// (wb_dma_syn_ref.sv), so they are taken and ignored here.
//   +define+WB_DMA_DUT=wb_dma_gate +define+WB_DMA_GATE_TOP=wb_dma_syn_<row>
module wb_dma_gate #(
    parameter [3:0] rf_addr = 0,
    parameter [1:0] pri_sel = 0,
    parameter       ch_count = 4,
    parameter [3:0] ch0_conf = 0, ch1_conf = 0, ch2_conf = 0, ch3_conf = 0,
                    ch4_conf = 0, ch5_conf = 0, ch6_conf = 0, ch7_conf = 0
) (
`include "wb_dma_syn_ports.svh"
);
    `WB_DMA_GATE_TOP u0 (.*);
endmodule
