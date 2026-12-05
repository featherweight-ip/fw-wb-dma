// Shared types for the DMA (dma-plan.md W2/W3): the register map and the field
// layouts of the reference core (freecores/wb_dma, packages/wb_dma/rtl/verilog)
// as packed structs, and its in-memory descriptor. Plain SystemVerilog, so a
// bench on the reference and the fw-hdl model (fw_wb_dma_spl_pkg) both use it.
//
// docs/regs/*.rdl is the specification; where it and the reference RTL differ,
// the RTL decides and the difference is noted at the field.
// tests/ref/wb_dma_pkg_tb.sv checks these layouts against wb_dma_defines.v and
// by register read-back on wb_dma_top.
package wb_dma_pkg;

    // ---- Register map: word addresses (wb_addr[9:2]) --------------------------
    // Top registers at words 0..4; channel n's bank at words 8+8n .. 15+8n.
    localparam bit [7:0] REG_CSR       = 8'h00;
    localparam bit [7:0] REG_INT_MSK_A = 8'h01;
    localparam bit [7:0] REG_INT_MSK_B = 8'h02;
    localparam bit [7:0] REG_INT_SRC_A = 8'h03;
    localparam bit [7:0] REG_INT_SRC_B = 8'h04;
    localparam bit [7:0] CH_BASE       = 8'h08;

    // Offsets within a channel bank (wb_addr[4:2]).
    localparam bit [2:0] CH_CSR   = 3'h0;
    localparam bit [2:0] CH_SZ    = 3'h1;
    localparam bit [2:0] CH_ADR0  = 3'h2;
    localparam bit [2:0] CH_AM0   = 3'h3;
    localparam bit [2:0] CH_ADR1  = 3'h4;
    localparam bit [2:0] CH_AM1   = 3'h5;
    localparam bit [2:0] CH_DESC  = 3'h6;
    localparam bit [2:0] CH_SWPTR = 3'h7;

    function automatic bit [7:0] ch_reg(int unsigned ch, bit [2:0] off);
        return CH_BASE + 8'(ch * 8) + 8'(off);
    endfunction

    // Reset value of AMn. The RDL says 32'hffff_fffc; the RTL keeps bits
    // [31:4] (ch_am0_r) and reads [3:0] as 0.
    localparam bit [31:0] AM_RESET = 32'hffff_fff0;

    // ---- Top CSR (word 0) -----------------------------------------------------
    // Writes keep 8 bits (csr_r[7:0]; bit 0 = pause request); a read returns
    // only `paused` in bit 0, not the written value.
    typedef struct packed {
        bit [30:0] rsvd;
        bit        pause;
    } wb_dma_gcsr_t;

    // INT_MSK_A/B: one bit per channel, bit 31 reads 0. INT_SRC_A/B read
    // mask & channel-interrupt (the masked sources), bit 31 reads 0.

    // ---- CHn_CSR ----------------------------------------------------------------
    // STOP (bit 9) is write-only and reads 0; busy/done/err are read-only.
    // int_* and err are cleared by a read of this register. A write sets
    // done = !ch_en (ch_done <= !wb_rf_din[0]).
    typedef struct packed {
        bit [8:0] rsvd;          // 31:23
        bit       int_chk_done;  // 22
        bit       int_done;      // 21
        bit       int_err;       // 20
        bit       ine_chk_done;  // 19
        bit       ine_done;      // 18
        bit       ine_err;       // 17
        bit       rest_en;       // 16
        bit [2:0] prio;          // 15:13
        bit       err;           // 12
        bit       done;          // 11
        bit       busy;          // 10
        bit       stop;          // 9
        bit       sz_wb;         // 8  (WDMA_WRB: write size back to the descriptor)
        bit       use_ed;        // 7
        bit       ars;           // 6
        bit       mode;          // 5
        bit       inc_src;       // 4
        bit       inc_dst;       // 3
        bit       src_sel;       // 2
        bit       dst_sel;       // 1
        bit       ch_en;         // 0
    } wb_dma_csr_t;

    // ---- CHn_SZ -----------------------------------------------------------------
    // The RDL has chk_sz[24:16] and no sz_inf; the RTL keeps chk_sz in 11
    // bits [26:16] (ch_chk_sz_r) and an "infinite" bit 15 (ch_sz_inf).
    typedef struct packed {
        bit [4:0]  rsvd1;        // 31:27
        bit [10:0] chk_sz;       // 26:16
        bit        sz_inf;       // 15
        bit [2:0]  rsvd0;        // 14:12
        bit [11:0] tot_sz;       // 11:0
    } wb_dma_sz_t;

    // ---- CHn_DESC -----------------------------------------------------------------
    // The pointer keeps [31:4]; bit 0 reads ptr_valid (set by a descriptor
    // load, cleared at the end of the list or on dma_nd without dma_rest).
    typedef struct packed {
        bit [27:0] ptr;          // 31:4
        bit [2:0]  rsvd;         // 3:1
        bit        valid;        // 0
    } wb_dma_descptr_t;

    // ---- CHn_SWPTR --------------------------------------------------------------
    // The layout written (datasheet, RDL). The RTL quirk: it stores
    // wb_rf_din[31:4] in a 30-bit sw_pointer_r and reads {sw_pointer_r, 2'b0},
    // so the read value is the written [31:4] shifted down to [29:2]
    // (swptr_read()) and the match logic, which uses sw_pointer[31], never sees
    // `en`: the cyclic-buffer stop never fires.
    typedef struct packed {
        bit        en;           // 31
        bit [26:0] ptr;          // 30:4
        bit [3:0]  rsvd;         // 3:0
    } wb_dma_swptr_t;

    function automatic bit [31:0] swptr_read(bit [31:0] written);
        return {2'b00, written[31:4], 2'b00};
    endfunction

    // ---- External descriptor (four words in memory, read over master port 0) --
    // Word 0 is loaded into CSR/SZ: tot_sz -> SZ.tot_sz, [19:16] ->
    // CSR[4:1] (inc_src, inc_dst, src_sel, dst_sel), eol (bit 20) ends the list.
    typedef struct packed {
        bit [10:0] rsvd1;        // 31:21
        bit        eol;          // 20
        bit        inc_src;      // 19
        bit        inc_dst;      // 18
        bit        src_sel;      // 17
        bit        dst_sel;      // 16
        bit [3:0]  rsvd0;        // 15:12
        bit [11:0] tot_sz;       // 11:0
    } wb_dma_desc_csr_t;

    // Word order in memory: csr at ptr+0, adr0 (source) at +4, adr1
    // (destination) at +8, next descriptor pointer at +12 (bits 3:0 ignored).
    typedef struct packed {
        bit [31:0]        next;
        bit [31:0]        adr1;
        bit [31:0]        adr0;
        wb_dma_desc_csr_t csr;
    } wb_dma_desc_t;

endpackage
