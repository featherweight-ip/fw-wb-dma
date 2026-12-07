// fw-wb-dma: row `ref` on sky130 (syn/flow.yaml). wb_dma_top at the reference bench's
// parameters (tests/ref/wb_dma_ref_tb.sv: rf_addr 4'hb, pri_sel 1, 4 channels,
// every channel conf 4'hf), so the row is the configuration that was tested.
module wb_dma_syn_ref (
`include "wb_dma_syn_ports.svh"
);
    wb_dma_top #(4'hb, 2'd1, 4, 4'hf, 4'hf, 4'hf, 4'hf) u0 (.*);
endmodule
