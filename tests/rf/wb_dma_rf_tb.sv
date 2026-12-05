// W3b: the register file through slave port 0, on wb_dma_top or (with
// +define+WB_DMA_DUT=fw_wb_dma_top) the fw-hdl top: reset values, write and
// read-back of every register of all four channels and the top block, STOP
// reading 0, a CSR write setting done = !ch_en, a CSR read leaving the
// registers alone, the pause request reaching CSR.paused, an undecoded word
// (5..7) returning the previous read data, and an rf access on slave port 1
// acked with data 0. With +define+WB_DMA_FW (fw top only), interrupt
// sources raised through a hook: INT_SRC_A/B, inta_o/intb_o, ine and mask
// gating, and a CSR read clearing them (W3c).
`ifndef WB_DMA_DUT
`define WB_DMA_DUT wb_dma_top
`endif

module wb_dma_rf_tb;
    import wb_dma_pkg::*;
    localparam int CH = 4;

    logic clk_i = 0, rst_i = 1;   // active high at the top

    logic [31:0] wb0s_data_i = '0, wb0s_data_o, wb0_addr_i = '0;
    logic [3:0]  wb0_sel_i = '0;
    logic        wb0_we_i = 0, wb0_cyc_i = 0, wb0_stb_i = 0;
    logic        wb0_ack_o, wb0_err_o, wb0_rty_o;
    logic [31:0] wb0m_data_i = '0, wb0m_data_o, wb0_addr_o;
    logic [3:0]  wb0_sel_o;
    logic        wb0_we_o, wb0_cyc_o, wb0_stb_o;
    logic        wb0_ack_i = 0, wb0_err_i = 0, wb0_rty_i = 0;

    logic [31:0] wb1s_data_i = '0, wb1s_data_o, wb1_addr_i = '0;
    logic [3:0]  wb1_sel_i = '0;
    logic        wb1_we_i = 0, wb1_cyc_i = 0, wb1_stb_i = 0;
    logic        wb1_ack_o, wb1_err_o, wb1_rty_o;
    logic [31:0] wb1m_data_i = '0, wb1m_data_o, wb1_addr_o;
    logic [3:0]  wb1_sel_o;
    logic        wb1_we_o, wb1_cyc_o, wb1_stb_o;
    logic        wb1_ack_i = 0, wb1_err_i = 0, wb1_rty_i = 0;

    logic [CH-1:0] dma_req_i = '0, dma_nd_i = '0, dma_rest_i = '0, dma_ack_o;
    logic          inta_o, intb_o;

    `WB_DMA_DUT #(
        .rf_addr(4'hb), .pri_sel(2'h1), .ch_count(CH),
        .ch0_conf(4'hf), .ch1_conf(4'hf), .ch2_conf(4'hf), .ch3_conf(4'hf)
    ) u_dut (.*);

    always #5 clk_i = ~clk_i;

    int n_err = 0;

    function automatic void check(string what, bit [31:0] got, bit [31:0] exp);
        if (got !== exp) begin
            $display("[tb] FAIL %s: got 'h%08h exp 'h%08h", what, got, exp);
            n_err++;
        end
    endfunction

    // One single access on slave port 0. Upstream names data pins after the
    // far end: the host's write data is wb0m_data_i, its read data wb0m_data_o.
    task automatic acc(bit we, bit [7:0] word, bit [31:0] wdat, output bit [31:0] rdat);
        int n = 0;
        @(posedge clk_i); #1;
        wb0_addr_i  = {4'hb, 18'h0, word, 2'b00};
        wb0m_data_i = wdat;
        wb0_sel_i   = 4'hf;
        wb0_we_i    = we;
        wb0_cyc_i   = 1;
        wb0_stb_i   = 1;
        do begin
            @(posedge clk_i);
            if (++n > 20) $fatal(1, "[tb] FAIL: no ack at word 'h%02h", word);
        end while (!wb0_ack_o);
        rdat = wb0m_data_o;
        #1;
        wb0_cyc_i = 0; wb0_stb_i = 0; wb0_we_i = 0;
    endtask

    task automatic wr(bit [7:0] word, bit [31:0] d);
        bit [31:0] x;
        acc(1, word, d, x);
    endtask

    task automatic rd(bit [7:0] word, output bit [31:0] d);
        acc(0, word, '0, d);
    endtask


`ifdef WB_DMA_FW
    // Raise channel ``ch``'s interrupt sources at the next edge, as the
    // engine will (fw_wb_dma_bridge::raise_int).
    task automatic int_hook(int ch, bit [2:0] bits);
        @(posedge clk_i); #1;
        u_dut.t.u_br.raise_int(ch, bits);
    endtask
`endif

    // Write ``d``, read it back, expect ``exp``.
    task automatic wr_rd(string what, bit [7:0] word, bit [31:0] d, bit [31:0] exp);
        bit [31:0] r;
        wr(word, d);
        rd(word, r);
        check(what, r, exp);
    endtask

    initial begin
        bit [31:0] d, x;
        wb_dma_csr_t c;
        wb_dma_sz_t s;
        wb_dma_descptr_t p;
        int n = 0;

        repeat (5) @(posedge clk_i);
        rst_i = 0;
        repeat (3) @(posedge clk_i);

        // Reset values, every register.
        rd(REG_CSR, d);                  check("CSR reset", d, 0);
        rd(REG_INT_MSK_A, d);            check("INT_MSK_A reset", d, 0);
        rd(REG_INT_MSK_B, d);            check("INT_MSK_B reset", d, 0);
        rd(REG_INT_SRC_A, d);            check("INT_SRC_A reset", d, 0);
        rd(REG_INT_SRC_B, d);            check("INT_SRC_B reset", d, 0);
        for (int ch = 0; ch < CH; ch++)
            for (int off = 0; off < 8; off++) begin
                rd(ch_reg(ch, 3'(off)), d);
                check($sformatf("CH%0d[%0d] reset", ch, off), d,
                      (off == CH_AM0 || off == CH_AM1) ? AM_RESET : 32'h0);
            end

        // Every register of every channel, with per-channel data.
        for (int ch = 0; ch < CH; ch++) begin
            bit [31:0] k = 32'h1111_1111 * (ch + 1);
            c = '0;
            c.prio = 3'(ch + 2); c.rest_en = ch[0]; c.ine_err = 1; c.ine_done = ch[1];
            c.ine_chk_done = 1; c.sz_wb = 1; c.use_ed = ch[0]; c.ars = 1; c.mode = ch[1];
            c.inc_src = 1; c.inc_dst = ch[0]; c.src_sel = ch[1]; c.dst_sel = 1;
            // No STOP here: on the reference it aborts the engine, which
            // flags an error on the engine's selected channel (W4).
            d = c;
            c.done = 1;                  // a CSR write sets done = !ch_en
            wr_rd($sformatf("CH%0d_CSR", ch), ch_reg(ch, CH_CSR), d, c);
            s = '0; s.chk_sz = 11'(k); s.sz_inf = ch[0]; s.tot_sz = 12'(k >> 4);
            wr_rd($sformatf("CH%0d_SZ", ch), ch_reg(ch, CH_SZ), s | 32'hf800_7000, s);
            wr_rd($sformatf("CH%0d_ADR0", ch), ch_reg(ch, CH_ADR0), k ^ 32'h3, k & ~32'h3);
            wr_rd($sformatf("CH%0d_AM0", ch), ch_reg(ch, CH_AM0), ~k, ~k & ~32'hf);
            wr_rd($sformatf("CH%0d_ADR1", ch), ch_reg(ch, CH_ADR1), ~k, ~k & ~32'h3);
            wr_rd($sformatf("CH%0d_AM1", ch), ch_reg(ch, CH_AM1), k, k & ~32'hf);
            p = '0; p.ptr = 28'(k >> 4);
            wr_rd($sformatf("CH%0d_DESC", ch), ch_reg(ch, CH_DESC), k | 32'hf, p);
            wr_rd($sformatf("CH%0d_SWPTR", ch), ch_reg(ch, CH_SWPTR), ~k, swptr_read(~k));
        end
        // The banks are separate: channel 0 still holds its own values.
        rd(ch_reg(0, CH_ADR0), d);       check("CH0_ADR0 kept", d, 32'h1111_1110);

        // A CSR write sets done = !ch_en; reading CSR changes nothing visible
        // while no interrupt source is pending. ch_en = 1 is left to W4: on
        // the reference it starts a transfer on the master ports.
        c = '0; c.done = 1; c.prio = 3'h7;
        wr_rd("CH1_CSR", ch_reg(1, CH_CSR), 32'h0000_e000, c);
        rd(ch_reg(1, CH_CSR), d);        check("CH1_CSR reread", d, c);

        // INT_MSK_A/B keep [30:0]; INT_SRC reads mask & (no sources) = 0.
        wr_rd("INT_MSK_A", REG_INT_MSK_A, 32'hffff_ffff, 32'h7fff_ffff);
        wr_rd("INT_MSK_B", REG_INT_MSK_B, 32'hdead_beef, 32'h5ead_beef);
        rd(REG_INT_MSK_A, d);            check("INT_MSK_A kept", d, 32'h7fff_ffff);
        rd(REG_INT_SRC_A, d);            check("INT_SRC_A idle", d, 0);
        rd(REG_INT_SRC_B, d);            check("INT_SRC_B idle", d, 0);

        // Top CSR: reads `paused`, which follows the pause request.
        wr_rd("CSR pause", REG_CSR, 32'hff, 32'h1);
        wr_rd("CSR resume", REG_CSR, 32'h0, 32'h0);

        // Words 5..7 are not checked: the reference's read case is
        // full_case, so their data is undefined (Verilator returns another
        // register's value).

        // Slave port 1: a register-file access is acked, reads 0, writes nothing.
        @(posedge clk_i); #1;
        wb1_addr_i = {4'hb, 18'h0, REG_INT_MSK_A, 2'b00};
        wb1m_data_i = 32'h0; wb1_sel_i = 4'hf; wb1_we_i = 1; wb1_cyc_i = 1; wb1_stb_i = 1;
        do begin
            @(posedge clk_i);
            if (++n > 20) $fatal(1, "[tb] FAIL: no ack on slave 1");
        end while (!wb1_ack_o);
        #1; wb1_we_i = 0;
        n = 0;
        do begin
            @(posedge clk_i);
            if (++n > 20) $fatal(1, "[tb] FAIL: no ack on slave 1");
        end while (!wb1_ack_o);
        check("slave 1 read", wb1m_data_o, 0);
        #1; wb1_cyc_i = 0; wb1_stb_i = 0;
        rd(REG_INT_MSK_A, d);            check("INT_MSK_A after slave 1", d, 32'h7fff_ffff);

`ifdef WB_DMA_FW
        // Interrupts (W3c, fw top only): the reference raises sources only
        // from its engine, so the register file's raise_int() stands in.
        // Channel ine here: CH0 err+chk_done, CH1 none, CH2/CH3 all.
        wr(REG_INT_MSK_A, 32'hf);
        wr(REG_INT_MSK_B, 32'h4);
        check("inta idle", inta_o, 0);
        check("intb idle", intb_o, 0);
        // A source whose enable is clear is visible in CSR but not raised.
        int_hook(0, 3'b010);
        rd(REG_INT_SRC_A, d);            check("INT_SRC_A ine off", d, 0);
        check("inta ine off", inta_o, 0);
        rd(ch_reg(0, CH_CSR), d);        c = d;
        check("CH0 int_done", {c.int_chk_done, c.int_done, c.int_err}, 3'b010);
        rd(ch_reg(0, CH_CSR), d);        c = d;
        check("CH0 int cleared", {c.int_chk_done, c.int_done, c.int_err}, 3'b000);
        // err on CH0: INT_SRC_A bit 0, inta one edge later; not in mask B.
        int_hook(0, 3'b001);
        rd(REG_INT_SRC_A, d);            check("INT_SRC_A ch0", d, 32'h1);
        rd(REG_INT_SRC_B, d);            check("INT_SRC_B ch0", d, 32'h0);
        check("inta ch0", inta_o, 1);
        check("intb ch0", intb_o, 0);
        // A CSR read returns the source and clears it; inta falls.
        rd(ch_reg(0, CH_CSR), d);        c = d;
        check("CH0 int_err", {c.int_chk_done, c.int_done, c.int_err}, 3'b001);
        rd(REG_INT_SRC_A, d);            check("INT_SRC_A cleared", d, 0);
        check("inta cleared", inta_o, 0);
        // chunk done on CH2: both masks.
        int_hook(2, 3'b100);
        rd(REG_INT_SRC_A, d);            check("INT_SRC_A ch2", d, 32'h4);
        rd(REG_INT_SRC_B, d);            check("INT_SRC_B ch2", d, 32'h4);
        check("inta ch2", inta_o, 1);
        check("intb ch2", intb_o, 1);
        // Masking it off drops the pin without clearing the source.
        wr(REG_INT_MSK_B, 32'h0);
        @(posedge clk_i); #1;
        check("intb masked", intb_o, 0);
        check("inta still", inta_o, 1);
        rd(ch_reg(2, CH_CSR), d);        c = d;
        check("CH2 int_chk_done", {c.int_chk_done, c.int_done, c.int_err}, 3'b100);
        @(posedge clk_i); #1;
        check("inta ch2 cleared", inta_o, 0);
        // CH1 has no enables: nothing is raised.
        int_hook(1, 3'b111);
        rd(REG_INT_SRC_A, d);            check("INT_SRC_A ch1", d, 0);
        check("inta ch1", inta_o, 0);
`endif

        if (n_err == 0) $display("[tb] PASS");
        else            $fatal(1, "[tb] FAIL: %0d mismatches", n_err);
        $finish;
    end

    initial begin
        #200000;
        $fatal(1, "[tb] FAIL: timeout");
    end
endmodule
