// fw-wb-dma W6: row `rtl` on sky130. The lowered fw-hdl top on wb_dma_top's
// pins (src/rtl/fw_wb_dma_rtl_top.sv) at the same parameters as row `ref`
// (wb_dma_syn_ref.sv); the emitted logic already bakes them in.
module wb_dma_syn_rtl (
`include "wb_dma_syn_ports.svh"
);
    fw_wb_dma_rtl_top #(4'hb, 2'd1, 4, 4'hf, 4'hf, 4'hf, 4'hf) u0 (.*);
endmodule
