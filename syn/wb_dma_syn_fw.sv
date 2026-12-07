// fw-wb-dma: rows `fw`, `fw-ov4`, `fw-fast` on sky130 (syn/flow.yaml). The fw-hdl shell
// wb_dma_fw at the same parameters and pins as row `ref` (wb_dma_syn_ref.sv); the
// shape is picked by which view (fw, fw-ov4, fw-fast) the row's sources need, as all
// three emit the same module names.
module wb_dma_syn_fw (
`include "wb_dma_syn_ports.svh"
);
    wb_dma_fw #(4'hb, 2'd1, 4, 4'hf, 4'hf, 4'hf, 4'hf) u0 (.*);
endmodule
