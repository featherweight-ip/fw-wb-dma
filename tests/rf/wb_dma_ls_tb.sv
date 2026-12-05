// W3d: wb_dma_top (u_ref) and fw_wb_dma_top (u_fw) in lock-step. Both see
// the same inputs; every output pin of the two is compared at every falling
// edge once reset is released. Traffic: the register sweep of
// wb_dma_rf_tb.sv on slave port 0 (no STOP, no ch_en = 1: those start the
// engine, W4), an rf access on slave port 1, and pass-through accesses
// slave 0 -> master 1 and slave 1 -> master 0, answered by a responder that
// follows the reference's master pins. Read data is also checked against
// the expected values, so the two cannot agree on a wrong answer unseen.
// Idle, both master ports' write data show the engine's mux of the last read
// data each master latched; channel 0's src_sel is flipped to cover it.
module wb_dma_ls_tb;
    import wb_dma_pkg::*;
    localparam int CH = 4;

    logic clk_i = 0, rst_i = 1;   // active high at the top

    // Inputs, shared.
    logic [31:0] wb0s_data_i = '0, wb0_addr_i = '0, wb0m_data_i = '0;
    logic [3:0]  wb0_sel_i = '0;
    logic        wb0_we_i = 0, wb0_cyc_i = 0, wb0_stb_i = 0;
    logic        wb0_ack_i = 0, wb0_err_i = 0, wb0_rty_i = 0;
    logic [31:0] wb1s_data_i = '0, wb1_addr_i = '0, wb1m_data_i = '0;
    logic [3:0]  wb1_sel_i = '0;
    logic        wb1_we_i = 0, wb1_cyc_i = 0, wb1_stb_i = 0;
    logic        wb1_ack_i = 0, wb1_err_i = 0, wb1_rty_i = 0;
    logic [CH-1:0] dma_req_i = '0, dma_nd_i = '0, dma_rest_i = '0;

    // Outputs, one set per top, packed in a fixed order for the compare.
    typedef struct packed {
        logic [31:0] wb0s_data_o; logic wb0_ack_o, wb0_err_o, wb0_rty_o;
        logic [31:0] wb0m_data_o, wb0_addr_o; logic [3:0] wb0_sel_o;
        logic wb0_we_o, wb0_cyc_o, wb0_stb_o;
        logic [31:0] wb1s_data_o; logic wb1_ack_o, wb1_err_o, wb1_rty_o;
        logic [31:0] wb1m_data_o, wb1_addr_o; logic [3:0] wb1_sel_o;
        logic wb1_we_o, wb1_cyc_o, wb1_stb_o;
        logic [CH-1:0] dma_ack_o; logic inta_o, intb_o;
    } outs_t;
    outs_t r, f;

`define LS_DUT(MOD, INST, O) \
    MOD #( \
        .rf_addr(4'hb), .pri_sel(2'h1), .ch_count(CH), \
        .ch0_conf(4'hf), .ch1_conf(4'hf), .ch2_conf(4'hf), .ch3_conf(4'hf) \
    ) INST ( \
        .clk_i, .rst_i, \
        .wb0s_data_i, .wb0s_data_o(O.wb0s_data_o), .wb0_addr_i, .wb0_sel_i, \
        .wb0_we_i, .wb0_cyc_i, .wb0_stb_i, \
        .wb0_ack_o(O.wb0_ack_o), .wb0_err_o(O.wb0_err_o), .wb0_rty_o(O.wb0_rty_o), \
        .wb0m_data_i, .wb0m_data_o(O.wb0m_data_o), .wb0_addr_o(O.wb0_addr_o), \
        .wb0_sel_o(O.wb0_sel_o), .wb0_we_o(O.wb0_we_o), .wb0_cyc_o(O.wb0_cyc_o), \
        .wb0_stb_o(O.wb0_stb_o), .wb0_ack_i, .wb0_err_i, .wb0_rty_i, \
        .wb1s_data_i, .wb1s_data_o(O.wb1s_data_o), .wb1_addr_i, .wb1_sel_i, \
        .wb1_we_i, .wb1_cyc_i, .wb1_stb_i, \
        .wb1_ack_o(O.wb1_ack_o), .wb1_err_o(O.wb1_err_o), .wb1_rty_o(O.wb1_rty_o), \
        .wb1m_data_i, .wb1m_data_o(O.wb1m_data_o), .wb1_addr_o(O.wb1_addr_o), \
        .wb1_sel_o(O.wb1_sel_o), .wb1_we_o(O.wb1_we_o), .wb1_cyc_o(O.wb1_cyc_o), \
        .wb1_stb_o(O.wb1_stb_o), .wb1_ack_i, .wb1_err_i, .wb1_rty_i, \
        .dma_req_i, .dma_ack_o(O.dma_ack_o), .dma_nd_i, .dma_rest_i, \
        .inta_o(O.inta_o), .intb_o(O.intb_o) \
    );

    `LS_DUT(wb_dma_top, u_ref, r)
    `LS_DUT(fw_wb_dma_top, u_fw, f)

    always #5 clk_i = ~clk_i;

    int n_err = 0, n_cmp = 0;
    bit cmp_on = 0;

    // Every output, every cycle. One line per differing pin, at most 20.
    always @(negedge clk_i) if (cmp_on) begin
        n_cmp++;
        if (r !== f) begin
`define LS_PIN(P) if (r.P !== f.P && n_err < 20) \
            $display("[tb] FAIL t=%0t %s: ref 'h%0h fw 'h%0h", $time, `"P`", r.P, f.P);
            `LS_PIN(wb0s_data_o) `LS_PIN(wb0_ack_o) `LS_PIN(wb0_err_o) `LS_PIN(wb0_rty_o)
            `LS_PIN(wb0m_data_o) `LS_PIN(wb0_addr_o) `LS_PIN(wb0_sel_o)
            `LS_PIN(wb0_we_o) `LS_PIN(wb0_cyc_o) `LS_PIN(wb0_stb_o)
            `LS_PIN(wb1s_data_o) `LS_PIN(wb1_ack_o) `LS_PIN(wb1_err_o) `LS_PIN(wb1_rty_o)
            `LS_PIN(wb1m_data_o) `LS_PIN(wb1_addr_o) `LS_PIN(wb1_sel_o)
            `LS_PIN(wb1_we_o) `LS_PIN(wb1_cyc_o) `LS_PIN(wb1_stb_o)
            `LS_PIN(dma_ack_o) `LS_PIN(inta_o) `LS_PIN(intb_o)
            n_err++;
        end
    end

    // A slave on each master port, driven from the reference's pins: ack one
    // edge after a strobe, read data derived from the address.
    always @(posedge clk_i) begin
        wb0_ack_i   <= r.wb0_cyc_o && r.wb0_stb_o && !wb0_ack_i;
        wb0s_data_i <= r.wb0_addr_o ^ 32'h5a5a_0000;
        wb1_ack_i   <= r.wb1_cyc_o && r.wb1_stb_o && !wb1_ack_i;
        wb1s_data_i <= r.wb1_addr_o ^ 32'ha5a5_0000;
    end

    function automatic void check(string what, bit [31:0] got, bit [31:0] exp);
        if (got !== exp) begin
            $display("[tb] FAIL %s: got 'h%08h exp 'h%08h", what, got, exp);
            n_err++;
        end
    endfunction

    // One single access on slave port ``p`` at byte address ``a``; read data
    // from the reference (the compare covers the fw top).
    task automatic acc(int p, bit we, bit [31:0] a, bit [31:0] wdat, output bit [31:0] rdat);
        int n = 0;
        @(posedge clk_i); #1;
        if (p == 0) begin
            wb0_addr_i = a; wb0m_data_i = wdat; wb0_sel_i = 4'hf; wb0_we_i = we;
            wb0_cyc_i = 1; wb0_stb_i = 1;
        end else begin
            wb1_addr_i = a; wb1m_data_i = wdat; wb1_sel_i = 4'hf; wb1_we_i = we;
            wb1_cyc_i = 1; wb1_stb_i = 1;
        end
        do begin
            @(posedge clk_i);
            if (++n > 20) $fatal(1, "[tb] FAIL: no ack on slave %0d at 'h%08h", p, a);
        end while (!(p == 0 ? r.wb0_ack_o : r.wb1_ack_o));
        rdat = (p == 0) ? r.wb0m_data_o : r.wb1m_data_o;
        #1;
        if (p == 0) begin wb0_cyc_i = 0; wb0_stb_i = 0; wb0_we_i = 0; end
        else        begin wb1_cyc_i = 0; wb1_stb_i = 0; wb1_we_i = 0; end
    endtask

    function automatic bit [31:0] rf_a(bit [7:0] word);
        return {4'hb, 18'h0, word, 2'b00};
    endfunction

    task automatic wr(bit [7:0] word, bit [31:0] d);
        bit [31:0] x;
        acc(0, 1, rf_a(word), d, x);
    endtask

    task automatic rd(bit [7:0] word, output bit [31:0] d);
        acc(0, 0, rf_a(word), '0, d);
    endtask

    task automatic wr_rd(string what, bit [7:0] word, bit [31:0] d, bit [31:0] exp);
        bit [31:0] x;
        wr(word, d);
        rd(word, x);
        check(what, x, exp);
    endtask

    initial begin
        bit [31:0] d;
        wb_dma_csr_t c;
        wb_dma_sz_t s;
        wb_dma_descptr_t p;

        repeat (5) @(posedge clk_i);
        rst_i = 0;
        // inta/intb have no reset on the reference: X until the first edge.
        @(posedge clk_i);
        cmp_on = 1;
        repeat (2) @(posedge clk_i);

        rd(REG_CSR, d);                  check("CSR reset", d, 0);
        for (int ch = 0; ch < CH; ch++)
            for (int off = 0; off < 8; off++) begin
                rd(ch_reg(ch, 3'(off)), d);
                check($sformatf("CH%0d[%0d] reset", ch, off), d,
                      (3'(off) == CH_AM0 || 3'(off) == CH_AM1) ? AM_RESET : 32'h0);
            end

        for (int ch = 0; ch < CH; ch++) begin
            automatic bit [31:0] k = 32'h1111_1111 * (ch + 1);
            c = '0;
            c.prio = 3'(ch + 2); c.rest_en = ch[0]; c.ine_err = 1; c.ine_done = ch[1];
            c.ine_chk_done = 1; c.sz_wb = 1; c.use_ed = ch[0]; c.ars = 1; c.mode = ch[1];
            c.inc_src = 1; c.inc_dst = ch[0]; c.src_sel = ch[1]; c.dst_sel = 1;
            d = c;
            c.done = 1;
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

        wr_rd("INT_MSK_A", REG_INT_MSK_A, 32'hffff_ffff, 32'h7fff_ffff);
        wr_rd("INT_MSK_B", REG_INT_MSK_B, 32'hdead_beef, 32'h5ead_beef);
        rd(REG_INT_SRC_A, d);            check("INT_SRC_A idle", d, 0);
        rd(REG_INT_SRC_B, d);            check("INT_SRC_B idle", d, 0);
        wr_rd("CSR pause", REG_CSR, 32'hff, 32'h1);
        wr_rd("CSR resume", REG_CSR, 32'h0, 32'h0);

        // Slave port 1: rf write and read, acked, reads 0.
        acc(1, 1, rf_a(REG_INT_MSK_A), 32'h0, d);
        acc(1, 0, rf_a(REG_INT_MSK_A), 32'h0, d);
        check("slave 1 rf read", d, 0);
        rd(REG_INT_MSK_A, d);            check("INT_MSK_A after slave 1", d, 32'h7fff_ffff);

        // Pass-through: slave 0 -> master 1, slave 1 -> master 0, both ways.
        for (int i = 0; i < 4; i++) begin
            automatic bit [31:0] a = 32'h1000_0000 + 32'h40 * i;
            acc(0, 1, a, 32'hc0de_0000 + i, d);
            acc(0, 0, a, '0, d);         check($sformatf("pt01 rd %0d", i), d, a ^ 32'ha5a5_0000);
            acc(1, 1, a + 4, 32'hbeef_0000 + i, d);
            acc(1, 0, a + 4, '0, d);     check($sformatf("pt10 rd %0d", i), d, (a + 4) ^ 32'h5a5a_0000);
        end

        // Idle, the masters' write data show the engine's mux of their last
        // read data, picked by the selected channel's (0's) src_sel.
        c = '0; c.src_sel = 1;
        wr(ch_reg(0, CH_CSR), c);
        repeat (2) @(posedge clk_i);
        d = r.wb0s_data_o;
        check("idle m1 dat src_sel", r.wb1s_data_o, d);
        wr(ch_reg(0, CH_CSR), 32'h0);
        repeat (2) @(posedge clk_i);
        if (r.wb0s_data_o === d) begin
            $display("[tb] FAIL idle dat: src_sel does not change it ('h%08h)", d);
            n_err++;
        end

        repeat (4) @(posedge clk_i);
        if (n_cmp < 400) begin
            $display("[tb] FAIL: only %0d cycles compared", n_cmp);
            n_err++;
        end
        if (n_err == 0) $display("[tb] PASS (%0d cycles in lock-step)", n_cmp);
        else            $fatal(1, "[tb] FAIL: %0d mismatches", n_err);
        $finish;
    end

    initial begin
        #200000;
        $fatal(1, "[tb] FAIL: timeout");
    end
endmodule
