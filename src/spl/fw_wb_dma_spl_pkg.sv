// The fw-hdl model of the DMA (dma-plan.md §3), on fw-proto-wb's fw-hdl
// layer: the pass-through block (fw_wb_dma_bridge.svh), the register file
// (fw_wb_dma_rf.svh) and the data engine (fw_wb_dma_de.svh) it owns.
`include "fw_hdl_macros.svh"

package fw_wb_dma_spl_pkg;
    import fw_hdl_pkg::*;
    import fw_hdl_std_pkg::*;
    import fw_proto_wb_spl_pkg::*;
    import wb_dma_pkg::*;

    // The next word address under address mask ``am``: only the bits the
    // mask lets through advance (upstream's adr0_inc/adr1_inc with AMn).
    function automatic bit [29:0] wb_dma_next_adr(bit [29:0] a, bit [29:0] am);
        bit [29:0] n = a + 1;
        return (n & am) | (a & ~am);
    endfunction

    `include "fw_wb_dma_rf.svh"
    `include "fw_wb_dma_de.svh"
    `include "fw_wb_dma_bridge.svh"
endpackage
