// W4c (E3): wb_dma_top (side 0, g[0].u) and fw_wb_dma_top (side 1, g[1].u)
// run the same DMA programs side by side, each with its own memories and
// host. Pin timing differs (the reference spends 4 cycles a word); what is
// compared after each program is:
//   - per master port, the ordered stream of (adr, we, dat) accesses;
//   - both memories of both ports;
//   - register readbacks (CSR, SZ, ADR0, ADR1, INT_SRC_A per channel used);
//   - with several channels, the order the channels finish in;
//   - inta/intb levels once done, and again after the CSR read.
// The destination is also checked against the source, so the two cannot
// agree on a wrong copy unseen.
module wb_dma_eq_tb;
    import wb_dma_pkg::*;
    localparam int CH = 4;
    localparam int MW = 8192;     // words per memory: byte addresses 0 .. 'h7fff
    localparam int LN = 4096;     // log entries per port

    logic clk_i = 0, rst_i = 1;   // active high at the top

    // Index [s]: side 0 = reference, 1 = fw-hdl.
    logic [31:0] wb0s_data_i[2], wb0_addr_i[2], wb0m_data_i[2];
    logic [3:0]  wb0_sel_i[2];
    logic        wb0_we_i[2], wb0_cyc_i[2], wb0_stb_i[2];
    logic        wb0_ack_i[2], wb0_err_i[2], wb0_rty_i[2];
    logic [31:0] wb1s_data_i[2], wb1_addr_i[2], wb1m_data_i[2];
    logic [3:0]  wb1_sel_i[2];
    logic        wb1_we_i[2], wb1_cyc_i[2], wb1_stb_i[2];
    logic        wb1_ack_i[2], wb1_err_i[2], wb1_rty_i[2];
    logic [CH-1:0] dma_req_i[2], dma_nd_i[2], dma_rest_i[2];

    logic [31:0] wb0s_data_o[2], wb0m_data_o[2], wb0_addr_o[2];
    logic        wb0_ack_o[2], wb0_err_o[2], wb0_rty_o[2];
    logic [3:0]  wb0_sel_o[2];
    logic        wb0_we_o[2], wb0_cyc_o[2], wb0_stb_o[2];
    logic [31:0] wb1s_data_o[2], wb1m_data_o[2], wb1_addr_o[2];
    logic        wb1_ack_o[2], wb1_err_o[2], wb1_rty_o[2];
    logic [3:0]  wb1_sel_o[2];
    logic        wb1_we_o[2], wb1_cyc_o[2], wb1_stb_o[2];
    logic [CH-1:0] dma_ack_o[2];
    logic        inta_o[2], intb_o[2];

    // Memories [side][port] and access logs [side][port]: {adr, we, dat}.
    bit [31:0] mem[2][2][MW];
    bit [64:0] tlog[2][2][LN];
    int        tn[2][2];

`define EQ_DUT(MOD, S) \
    MOD #( \
        .rf_addr(4'hb), .pri_sel(2'h1), .ch_count(CH), \
        .ch0_conf(4'hf), .ch1_conf(4'hf), .ch2_conf(4'hf), .ch3_conf(4'hf) \
    ) u ( \
        .clk_i, .rst_i, \
        .wb0s_data_i(wb0s_data_i[S]), .wb0s_data_o(wb0s_data_o[S]), .wb0_addr_i(wb0_addr_i[S]), \
        .wb0_sel_i(wb0_sel_i[S]), .wb0_we_i(wb0_we_i[S]), .wb0_cyc_i(wb0_cyc_i[S]), \
        .wb0_stb_i(wb0_stb_i[S]), .wb0_ack_o(wb0_ack_o[S]), .wb0_err_o(wb0_err_o[S]), \
        .wb0_rty_o(wb0_rty_o[S]), .wb0m_data_i(wb0m_data_i[S]), .wb0m_data_o(wb0m_data_o[S]), \
        .wb0_addr_o(wb0_addr_o[S]), .wb0_sel_o(wb0_sel_o[S]), .wb0_we_o(wb0_we_o[S]), \
        .wb0_cyc_o(wb0_cyc_o[S]), .wb0_stb_o(wb0_stb_o[S]), .wb0_ack_i(wb0_ack_i[S]), \
        .wb0_err_i(wb0_err_i[S]), .wb0_rty_i(wb0_rty_i[S]), \
        .wb1s_data_i(wb1s_data_i[S]), .wb1s_data_o(wb1s_data_o[S]), .wb1_addr_i(wb1_addr_i[S]), \
        .wb1_sel_i(wb1_sel_i[S]), .wb1_we_i(wb1_we_i[S]), .wb1_cyc_i(wb1_cyc_i[S]), \
        .wb1_stb_i(wb1_stb_i[S]), .wb1_ack_o(wb1_ack_o[S]), .wb1_err_o(wb1_err_o[S]), \
        .wb1_rty_o(wb1_rty_o[S]), .wb1m_data_i(wb1m_data_i[S]), .wb1m_data_o(wb1m_data_o[S]), \
        .wb1_addr_o(wb1_addr_o[S]), .wb1_sel_o(wb1_sel_o[S]), .wb1_we_o(wb1_we_o[S]), \
        .wb1_cyc_o(wb1_cyc_o[S]), .wb1_stb_o(wb1_stb_o[S]), .wb1_ack_i(wb1_ack_i[S]), \
        .wb1_err_i(wb1_err_i[S]), .wb1_rty_i(wb1_rty_i[S]), \
        .dma_req_i(dma_req_i[S]), .dma_ack_o(dma_ack_o[S]), .dma_nd_i(dma_nd_i[S]), \
        .dma_rest_i(dma_rest_i[S]), .inta_o(inta_o[S]), .intb_o(intb_o[S]) \
    );

    // An access to err_a[S][P] with we == err_we[S][P] gets err instead of ack.
    bit [31:0] err_a[2][2] = '{default: 32'hffff_ffff};
    bit        err_we[2][2];

    // Wait states per port (random mode), the same on both sides.
    int md[2] = '{0, 0};
    bit trace = $test$plusargs("eq_trace");
    for (genvar s = 0; s < 2; s++) begin : gt
        always @(inta_o[s] or intb_o[s] or dma_ack_o[s]) if (trace)
            $display("[tr] %0t s%0d int %0d%0d ack %h", $time, s, inta_o[s], intb_o[s], dma_ack_o[s]);
    end
    int mc[2][2];

    // A memory on each master port: ack (or err) md[P] + 1 edges after a
    // strobe, every access logged in order; an errored write leaves memory alone.
`define EQ_MEM(S, P) \
    always @(posedge clk_i) begin \
        automatic bit st = wb``P``_cyc_o[S] && wb``P``_stb_o[S] && !wb``P``_ack_i[S] && !wb``P``_err_i[S]; \
        automatic bit go = st && mc[S][P] >= md[P]; \
        automatic bit e = go && wb``P``_addr_o[S] == err_a[S][P] && wb``P``_we_o[S] == err_we[S][P]; \
        wb``P``_ack_i[S] <= go && !e; \
        wb``P``_err_i[S] <= e; \
        if (go) begin \
            automatic bit [31:0] a = wb``P``_addr_o[S]; \
            automatic bit [31:0] d = wb``P``_we_o[S] ? wb``P``s_data_o[S] : mem[S][P][a[14:2]]; \
            if (wb``P``_we_o[S] && !e) mem[S][P][a[14:2]] = d; \
            wb``P``s_data_i[S] <= d; \
            if (tn[S][P] < LN) tlog[S][P][tn[S][P]] = {a, wb``P``_we_o[S], d}; \
            if (trace) $display("[tr] %0t s%0d p%0d %s 'h%0h", $time, S, P, e ? "err" : "ack", a); \
            tn[S][P]++; \
        end \
        mc[S][P] = st && !go ? mc[S][P] + 1 : 0; \
    end

    for (genvar s = 0; s < 2; s++) begin : g
        if (s == 0) begin : r
            `EQ_DUT(wb_dma_top, 0)
        end else begin : f
`ifdef EQ_RTL
            `EQ_DUT(fw_wb_dma_rtl_top, 1)
`else
            `EQ_DUT(fw_wb_dma_top, 1)
`endif
        end
        `EQ_MEM(s, 0)
        `EQ_MEM(s, 1)
        initial begin
            wb0_addr_i[s] = '0; wb0m_data_i[s] = '0; wb0_sel_i[s] = '0;
            wb0_we_i[s] = 0; wb0_cyc_i[s] = 0; wb0_stb_i[s] = 0;
            wb1_addr_i[s] = '0; wb1m_data_i[s] = '0; wb1_sel_i[s] = '0;
            wb1_we_i[s] = 0; wb1_cyc_i[s] = 0; wb1_stb_i[s] = 0;
            wb0_ack_i[s] = 0; wb0_err_i[s] = 0; wb0_rty_i[s] = 0; wb0s_data_i[s] = '0;
            wb1_ack_i[s] = 0; wb1_err_i[s] = 0; wb1_rty_i[s] = 0; wb1s_data_i[s] = '0;
            dma_req_i[s] = '0; dma_nd_i[s] = '0; dma_rest_i[s] = '0;
        end
    end

    always #5 clk_i = ~clk_i;
    // Time of each top's first master strobe (run_case_x: sw start timing).
    longint fs[2] = '{-1, -1};
    always @(posedge clk_i) for (int q = 0; q < 2; q++)
        if (fs[q] < 0 && (wb0_stb_o[q] && wb0_cyc_o[q] && !wb0_cyc_i[q] || wb1_stb_o[q] && wb1_cyc_o[q] && !wb1_cyc_i[q])) fs[q] = $time;

    int n_err = 0, n_case = 0;

    function automatic void check(string what, bit [31:0] got, bit [31:0] exp);
        if (got !== exp) begin
            if (n_err < 30) $display("[tb] FAIL %s: got 'h%08h exp 'h%08h", what, got, exp);
            n_err++;
        end
    endfunction

    // One single access on slave port 0 of side ``s``.
    task automatic acc(int s, bit we, bit [31:0] a, bit [31:0] wdat, output bit [31:0] rdat);
        int n = 0;
        @(posedge clk_i); #1;
        wb0_addr_i[s] = a; wb0m_data_i[s] = wdat; wb0_sel_i[s] = 4'hf; wb0_we_i[s] = we;
        wb0_cyc_i[s] = 1; wb0_stb_i[s] = 1;
        do begin
            @(posedge clk_i);
            if (++n > 200) $fatal(1, "[tb] FAIL: side %0d no ack at 'h%08h", s, a);
        end while (!wb0_ack_o[s]);
        rdat = wb0m_data_o[s];
        #1;
        wb0_cyc_i[s] = 0; wb0_stb_i[s] = 0; wb0_we_i[s] = 0;
    endtask

    function automatic bit [31:0] rf_a(bit [7:0] word);
        return {4'hb, 18'h0, word, 2'b00};
    endfunction

    task automatic wr(int s, bit [7:0] word, bit [31:0] d);
        bit [31:0] x;
        acc(s, 1, rf_a(word), d, x);
    endtask

    task automatic rd(int s, bit [7:0] word, output bit [31:0] d);
        acc(s, 0, rf_a(word), '0, d);
    endtask

    function automatic bit [31:0] fill(int p, int i);
        return 32'(i) * 32'h9e37_79b9 ^ {p[0], 31'h0} ^ 32'h0bad_0000;
    endfunction

    // The readbacks after done, per side.
    typedef struct { bit [31:0] csr, sz, a0, a1, src, ptr; bit ia0, ib0, ia1, ib1; } rb_t;

    // Side ``s``: program channel 0, wait for done (inta), read back.
    task automatic run_side(int s, bit [31:0] csr, bit [31:0] sz, bit [31:0] a0, bit [31:0] a1,
                            bit [31:0] ptr, output rb_t rb);
        int n = 0;
        wr(s, REG_INT_MSK_A, 32'hffff_ffff);
        wr(s, ch_reg(0, CH_DESC), ptr);
        wr(s, ch_reg(0, CH_SZ), sz);
        wr(s, ch_reg(0, CH_ADR0), a0);
        wr(s, ch_reg(0, CH_ADR1), a1);
        wr(s, ch_reg(0, CH_CSR), csr);
        repeat (5) @(posedge clk_i);
        while (!inta_o[s]) begin
            @(posedge clk_i);
            if (++n > 20000) $fatal(1, "[tb] FAIL: side %0d no inta (case %0d)", s, n_case);
        end
        repeat (4) @(posedge clk_i);
        rb.ia0 = inta_o[s]; rb.ib0 = intb_o[s];
        rd(s, REG_INT_SRC_A, rb.src);
        rd(s, ch_reg(0, CH_CSR), rb.csr);
        rd(s, ch_reg(0, CH_SZ), rb.sz);
        rd(s, ch_reg(0, CH_ADR0), rb.a0);
        rd(s, ch_reg(0, CH_ADR1), rb.a1);
        rd(s, ch_reg(0, CH_DESC), rb.ptr);
        repeat (4) @(posedge clk_i);
        rb.ia1 = inta_o[s]; rb.ib1 = intb_o[s];
    endtask

    // One software DMA on channel 0: ``tot`` words, chunks of ``chk``,
    // source port ``sp``, destination port ``dp``. With ``nd`` > 0 the channel
    // follows a list of ``nd`` descriptors at 'h1000 on port 0, ``tot`` words each.
    task automatic run_case(int sp, int dp, int tot, int chk, int nd = 0);
        wb_dma_csr_t c;
        wb_dma_sz_t z;
        rb_t rb[2];
        bit [31:0] a0 = 32'h0000_0100, a1 = 32'h0000_4000;
        bit [31:0] ptr = nd ? 32'h0000_1000 : 32'h0;
        int tw = nd ? nd * tot : tot;
        string what = $sformatf("case %0d (%0d->%0d tot %0d chk %0d nd %0d)", n_case, sp, dp, tot, chk, nd);
        int e0 = n_err;

        for (int s = 0; s < 2; s++) begin
            for (int p = 0; p < 2; p++) begin
                tn[s][p] = 0;
                for (int i = 0; i < MW; i++) mem[s][p][i] = fill(p, i);
            end
            for (int i = 0; i < nd; i++) begin
                int w = int'(ptr[14:2]) + 4 * i;
                mem[s][0][w]     = {11'h0, i == nd - 1, 2'b11, sp[0], dp[0], 4'h0, 12'(tot)};
                mem[s][0][w + 1] = a0 + 32'(i * tot * 4);
                mem[s][0][w + 2] = a1 + 32'(i * tot * 4);
                mem[s][0][w + 3] = ptr + 32'((i + 1) * 16);
            end
        end
        c = '0;
        c.ine_done = 1; c.inc_src = 1; c.inc_dst = 1;
        c.src_sel = sp[0]; c.dst_sel = dp[0]; c.ch_en = 1;
        if (nd) begin
            c.inc_src = 0; c.inc_dst = 0; c.src_sel = 0; c.dst_sel = 0; c.use_ed = 1;
        end
        z = '0; z.chk_sz = 11'(chk); z.tot_sz = 12'(tot);

        fork
            run_side(0, c, z, a0, a1, ptr, rb[0]);
            run_side(1, c, z, a0, a1, ptr, rb[1]);
        join

        for (int p = 0; p < 2; p++) begin
            check($sformatf("%s port %0d accesses", what, p), tn[1][p], tn[0][p]);
            for (int i = 0; i < tn[0][p] && i < tn[1][p] && i < LN; i++)
                if (tlog[1][p][i] !== tlog[0][p][i]) begin
                    if (n_err < 30)
                        $display("[tb] FAIL %s port %0d access %0d: ref adr 'h%08h we %0d dat 'h%08h, fw adr 'h%08h we %0d dat 'h%08h",
                                 what, p, i, tlog[0][p][i][64:33], tlog[0][p][i][32], tlog[0][p][i][31:0],
                                 tlog[1][p][i][64:33], tlog[1][p][i][32], tlog[1][p][i][31:0]);
                    n_err++;
                end
            for (int i = 0; i < MW; i++)
                if (mem[1][p][i] !== mem[0][p][i]) begin
                    check($sformatf("%s mem%0d['h%0h]", what, p, i * 4), mem[1][p][i], mem[0][p][i]);
                end
        end
        check({what, " ref accesses"}, tn[0][0] + tn[0][1], 2 * tw + 4 * nd);
        for (int i = 0; i < tw; i++)
            check($sformatf("%s copy word %0d", what, i), mem[0][dp][int'(a1[14:2]) + i], fill(sp, int'(a0[14:2]) + i));
        check({what, " DESC"},      rb[1].ptr, rb[0].ptr);
        check({what, " INT_SRC_A"}, rb[1].src, rb[0].src);
        check({what, " CSR"},       rb[1].csr, rb[0].csr);
        check({what, " SZ"},        rb[1].sz,  rb[0].sz);
        check({what, " ADR0"},      rb[1].a0,  rb[0].a0);
        check({what, " ADR1"},      rb[1].a1,  rb[0].a1);
        check({what, " inta/intb done"},  32'({rb[1].ia0, rb[1].ib0}), 32'({rb[0].ia0, rb[0].ib0}));
        check({what, " inta/intb after"}, 32'({rb[1].ia1, rb[1].ib1}), 32'({rb[0].ia1, rb[0].ib1}));
        if (n_err != e0) $display("[tb] %s: %0d mismatches", what, n_err - e0);
        n_case++;
    endtask

    // Side ``s``: program channels 0 .. nch-1, enable them in order, take each
    // done interrupt (INT_SRC_A, then the channel's CSR read clears it), then
    // read every channel back. ``ord`` lists the channels in done order, 4 bits each.
    task automatic run_side_n(int s, int nch, bit [31:0] csr[CH], bit [31:0] sz[CH],
                              bit [31:0] a0[CH], bit [31:0] a1[CH],
                              output rb_t rb[CH], output bit [31:0] ord);
        int        n = 0, k = 0;
        bit [31:0] src;
        wr(s, REG_INT_MSK_A, 32'hffff_ffff);
        for (int c = 0; c < nch; c++) begin
            wr(s, ch_reg(c, CH_SZ), sz[c]);
            wr(s, ch_reg(c, CH_ADR0), a0[c]);
            wr(s, ch_reg(c, CH_ADR1), a1[c]);
        end
        for (int c = 0; c < nch; c++) wr(s, ch_reg(c, CH_CSR), csr[c]);
        ord = '1;
        while (k < nch) begin
            if (!inta_o[s]) begin
                @(posedge clk_i);
                if (++n > 50000) $fatal(1, "[tb] FAIL: side %0d no inta (case %0d)", s, n_case);
                continue;
            end
            rd(s, REG_INT_SRC_A, src);
            for (int c = 0; c < nch; c++)
                if (src[c]) begin
                    rd(s, ch_reg(c, CH_CSR), rb[c].csr);
                    if (wb_dma_csr_t'(rb[c].csr).done) begin
                        ord[4 * k +: 4] = 4'(c);
                        k++;
                    end
                end
        end
        repeat (4) @(posedge clk_i);
        for (int c = 0; c < nch; c++) begin
            rb[c].ia0 = inta_o[s]; rb[c].ib0 = intb_o[s];
            rd(s, REG_INT_SRC_A, rb[c].src);
            rd(s, ch_reg(c, CH_CSR), rb[c].csr);
            rd(s, ch_reg(c, CH_SZ), rb[c].sz);
            rd(s, ch_reg(c, CH_ADR0), rb[c].a0);
            rd(s, ch_reg(c, CH_ADR1), rb[c].a1);
            rb[c].ia1 = inta_o[s]; rb[c].ib1 = intb_o[s];
        end
    endtask

    // Software DMA on channels 0 .. nch-1 at once, priority ``pri[c]`` (CSR
    // prio), ``tot`` words each in chunks of ``chk``: the channels share the
    // engine per chunk, so the port streams show the arbitration order.
    task automatic run_case_n(int sp, int dp, int nch, int pri[CH], int tot, int chk);
        wb_dma_csr_t c;
        wb_dma_sz_t  z;
        bit [31:0]   csr[CH], sz[CH], a0[CH], a1[CH], ord[2];
        rb_t         rb[2][CH];
        string what = $sformatf("case %0d (%0d->%0d, %0d ch, prio %0d%0d%0d%0d, tot %0d chk %0d)",
                                n_case, sp, dp, nch, pri[0], pri[1], pri[2], pri[3], tot, chk);
        int e0 = n_err;

        for (int s = 0; s < 2; s++)
            for (int p = 0; p < 2; p++) begin
                tn[s][p] = 0;
                for (int i = 0; i < MW; i++) mem[s][p][i] = fill(p, i);
            end
        for (int n = 0; n < CH; n++) begin
            c = '0;
            c.ine_done = 1; c.inc_src = 1; c.inc_dst = 1;
            c.src_sel = sp[0]; c.dst_sel = dp[0]; c.ch_en = 1;
            c.prio = 3'(pri[n]);
            z = '0; z.chk_sz = 11'(chk); z.tot_sz = 12'(tot);
            csr[n] = c; sz[n] = z;
            a0[n] = 32'h0000_0100 + 32'(n) * 32'h400;
            a1[n] = 32'h0000_4000 + 32'(n) * 32'h400;
        end

        fork
            run_side_n(0, nch, csr, sz, a0, a1, rb[0], ord[0]);
            run_side_n(1, nch, csr, sz, a0, a1, rb[1], ord[1]);
        join

        check({what, " done order"}, ord[1], ord[0]);
        for (int p = 0; p < 2; p++) begin
            check($sformatf("%s port %0d accesses", what, p), tn[1][p], tn[0][p]);
            for (int i = 0; i < tn[0][p] && i < tn[1][p] && i < LN; i++)
                if (tlog[1][p][i] !== tlog[0][p][i]) begin
                    if (n_err < 30)
                        $display("[tb] FAIL %s port %0d access %0d: ref adr 'h%08h we %0d dat 'h%08h, fw adr 'h%08h we %0d dat 'h%08h",
                                 what, p, i, tlog[0][p][i][64:33], tlog[0][p][i][32], tlog[0][p][i][31:0],
                                 tlog[1][p][i][64:33], tlog[1][p][i][32], tlog[1][p][i][31:0]);
                    n_err++;
                end
            for (int i = 0; i < MW; i++)
                if (mem[1][p][i] !== mem[0][p][i]) begin
                    check($sformatf("%s mem%0d['h%0h]", what, p, i * 4), mem[1][p][i], mem[0][p][i]);
                end
        end
        check({what, " ref accesses"}, tn[0][0] + tn[0][1], 2 * tot * nch);
        for (int n = 0; n < nch; n++) begin
            for (int i = 0; i < tot; i++)
                check($sformatf("%s ch%0d copy word %0d", what, n, i),
                      mem[0][dp][int'(a1[n][14:2]) + i], fill(sp, int'(a0[n][14:2]) + i));
            check($sformatf("%s ch%0d INT_SRC_A", what, n), rb[1][n].src, rb[0][n].src);
            check($sformatf("%s ch%0d CSR", what, n),       rb[1][n].csr, rb[0][n].csr);
            check($sformatf("%s ch%0d SZ", what, n),        rb[1][n].sz,  rb[0][n].sz);
            check($sformatf("%s ch%0d ADR0", what, n),      rb[1][n].a0,  rb[0][n].a0);
            check($sformatf("%s ch%0d ADR1", what, n),      rb[1][n].a1,  rb[0][n].a1);
            check($sformatf("%s ch%0d inta/intb done", what, n),
                  32'({rb[1][n].ia0, rb[1][n].ib0}), 32'({rb[0][n].ia0, rb[0][n].ib0}));
            check($sformatf("%s ch%0d inta/intb after", what, n),
                  32'({rb[1][n].ia1, rb[1][n].ib1}), 32'({rb[0][n].ia1, rb[0][n].ib1}));
        end
        if (n_err != e0) $display("[tb] %s: %0d mismatches", what, n_err - e0);
        n_case++;
    endtask

    // Side ``s``, hardware mode on channel 0: ``k`` times, wait ``del`` edges,
    // raise dma_req[0] until dma_ack[0] (as hw_dma1's requester); ``ta[i]``
    // is the edge count from the CSR write to the i-th ack. Then read back.
    task automatic run_side_hw(int s, bit [31:0] csr, bit [31:0] sz, bit [31:0] a0,
                               bit [31:0] a1, int k, int del, output rb_t rb, output int ta[8]);
        int t = 0;
        wr(s, REG_INT_MSK_A, 32'hffff_ffff);
        wr(s, ch_reg(0, CH_SZ), sz);
        wr(s, ch_reg(0, CH_ADR0), a0);
        wr(s, ch_reg(0, CH_ADR1), a1);
        wr(s, ch_reg(0, CH_CSR), csr);
        ta = '{default: -1};
        for (int m = 0; m < k; m++) begin
            repeat (del) begin @(posedge clk_i); t++; end
            #1;
            dma_req_i[s][0] = 1;
            do begin
                @(posedge clk_i); t++;
                if (t > 20000) $fatal(1, "[tb] FAIL: side %0d no dma_ack (case %0d)", s, n_case);
            end while (!dma_ack_o[s][0]);
            if (m < 8) ta[m] = t;
            #1;
            dma_req_i[s][0] = 0;
        end
        repeat (8) @(posedge clk_i);
        rb.ia0 = inta_o[s]; rb.ib0 = intb_o[s];
        rd(s, REG_INT_SRC_A, rb.src);
        rd(s, ch_reg(0, CH_CSR), rb.csr);
        rd(s, ch_reg(0, CH_SZ), rb.sz);
        rd(s, ch_reg(0, CH_ADR0), rb.a0);
        rd(s, ch_reg(0, CH_ADR1), rb.a1);
        repeat (4) @(posedge clk_i);
        rb.ia1 = inta_o[s]; rb.ib1 = intb_o[s];
    endtask

    // Hardware handshake on channel 0 (W4e): ``tot`` words in chunks of
    // ``chk``, one chunk per request after ``del`` edges; ``ars`` = auto-restart
    // (registers reload from the host's values, no done).
    task automatic run_case_hw(int sp, int dp, int tot, int chk, bit ars, int del);
        wb_dma_csr_t c;
        wb_dma_sz_t  z;
        rb_t         rb[2];
        int          ta[2][8];
        int          k = chk == 0 ? 1 : (tot + chk - 1) / chk;
        bit [31:0]   a0 = 32'h0000_0100, a1 = 32'h0000_4000;
        string what = $sformatf("case %0d (hw %0d->%0d tot %0d chk %0d ars %0d del %0d)",
                                n_case, sp, dp, tot, chk, ars, del);
        int e0 = n_err;

        for (int s = 0; s < 2; s++)
            for (int p = 0; p < 2; p++) begin
                tn[s][p] = 0;
                for (int i = 0; i < MW; i++) mem[s][p][i] = fill(p, i);
            end
        c = '0;
        c.ine_done = !ars; c.ine_chk_done = 1; c.mode = 1; c.ars = ars;
        c.inc_src = 1; c.inc_dst = 1;
        c.src_sel = sp[0]; c.dst_sel = dp[0]; c.ch_en = 1;
        z = '0; z.chk_sz = 11'(chk); z.tot_sz = 12'(tot);

        fork
            run_side_hw(0, c, z, a0, a1, k, del, rb[0], ta[0]);
            run_side_hw(1, c, z, a0, a1, k, del, rb[1], ta[1]);
        join

        for (int i = 0; i < 8; i++)
            check($sformatf("%s dma_ack %0d edge", what, i), ta[1][i], ta[0][i]);
        for (int p = 0; p < 2; p++) begin
            check($sformatf("%s port %0d accesses", what, p), tn[1][p], tn[0][p]);
            for (int i = 0; i < tn[0][p] && i < tn[1][p] && i < LN; i++)
                if (tlog[1][p][i] !== tlog[0][p][i]) begin
                    if (n_err < 30)
                        $display("[tb] FAIL %s port %0d access %0d: ref adr 'h%08h we %0d dat 'h%08h, fw adr 'h%08h we %0d dat 'h%08h",
                                 what, p, i, tlog[0][p][i][64:33], tlog[0][p][i][32], tlog[0][p][i][31:0],
                                 tlog[1][p][i][64:33], tlog[1][p][i][32], tlog[1][p][i][31:0]);
                    n_err++;
                end
            for (int i = 0; i < MW; i++)
                if (mem[1][p][i] !== mem[0][p][i]) begin
                    check($sformatf("%s mem%0d['h%0h]", what, p, i * 4), mem[1][p][i], mem[0][p][i]);
                end
        end
        check({what, " ref accesses"}, tn[0][0] + tn[0][1], 2 * tot);
        for (int i = 0; i < tot; i++)
            check($sformatf("%s copy word %0d", what, i), mem[0][dp][int'(a1[14:2]) + i], fill(sp, int'(a0[14:2]) + i));
        check({what, " INT_SRC_A"}, rb[1].src, rb[0].src);
        check({what, " CSR"},       rb[1].csr, rb[0].csr);
        check({what, " SZ"},        rb[1].sz,  rb[0].sz);
        check({what, " ADR0"},      rb[1].a0,  rb[0].a0);
        check({what, " ADR1"},      rb[1].a1,  rb[0].a1);
        check({what, " inta/intb done"},  32'({rb[1].ia0, rb[1].ib0}), 32'({rb[0].ia0, rb[0].ib0}));
        check({what, " inta/intb after"}, 32'({rb[1].ia1, rb[1].ib1}), 32'({rb[0].ia1, rb[0].ib1}));
        if (n_err != e0) $display("[tb] %s: %0d mismatches", what, n_err - e0);
        n_case++;
    endtask

    // Side ``s``: hardware mode on a descriptor list (channel 0), ``k``
    // requests; at request ``ndq`` dma_nd[0] is raised too (ndr: the
    // descriptor ends with this chunk), or with ``nr`` pulsed alone for one
    // edge before it (ndnr: the descriptor ends at once).
    task automatic run_side_nd(int s, bit [31:0] csr, bit [31:0] sz, bit [31:0] ptr,
                               int k, int ndq, bit nr, output rb_t rb, output int ta[8]);
        int t = 0;
        wr(s, REG_INT_MSK_A, 32'hffff_ffff);
        wr(s, ch_reg(0, CH_DESC), ptr);
        wr(s, ch_reg(0, CH_SZ), sz);
        wr(s, ch_reg(0, CH_CSR), csr);
        ta = '{default: -1};
        for (int m = 0; m < k; m++) begin
            repeat (2) begin @(posedge clk_i); t++; end
            #1;
            if (m == ndq && nr) begin
                dma_nd_i[s][0] = 1;
                @(posedge clk_i); t++;
                #1;
                dma_nd_i[s][0] = 0;
                repeat (2) begin @(posedge clk_i); t++; end
                #1;
            end
            dma_req_i[s][0] = 1;
            if (m == ndq && !nr) dma_nd_i[s][0] = 1;
            do begin
                @(posedge clk_i); t++;
                if (t > 20000) $fatal(1, "[tb] FAIL: side %0d no dma_ack (case %0d)", s, n_case);
            end while (!dma_ack_o[s][0]);
            if (m < 8) ta[m] = t;
            #1;
            dma_req_i[s][0] = 0;
            dma_nd_i[s][0]  = 0;
        end
        repeat (8) @(posedge clk_i);
        rb.ia0 = inta_o[s]; rb.ib0 = intb_o[s];
        rd(s, REG_INT_SRC_A, rb.src);
        rd(s, ch_reg(0, CH_CSR), rb.csr);
        rd(s, ch_reg(0, CH_SZ), rb.sz);
        rd(s, ch_reg(0, CH_ADR0), rb.a0);
        rd(s, ch_reg(0, CH_ADR1), rb.a1);
        rd(s, ch_reg(0, CH_DESC), rb.ptr);
        repeat (4) @(posedge clk_i);
        rb.ia1 = inta_o[s]; rb.ib1 = intb_o[s];
    endtask

    // Force next descriptor (W4g): two descriptors of ``tot`` words at 'h1000
    // in chunks of ``chk``; the first is ended after chunk ``ndq`` (ndr) or
    // before it (``nr``, ndnr); ``wrb`` writes the remaining size back to its
    // word 0. Compares acks, streams, memories (the write-back) and readbacks.
    task automatic run_case_nd(int sp, int dp, int tot, int chk, int ndq, bit nr, bit wrb);
        wb_dma_csr_t c;
        wb_dma_sz_t  z;
        rb_t         rb[2];
        int          ta[2][8];
        int          c0 = nr ? ndq : ndq + 1;            // chunks of descriptor 0
        int          k = c0 + (tot + chk - 1) / chk;
        bit [31:0]   a0 = 32'h0000_0100, a1 = 32'h0000_4000, ptr = 32'h0000_1000;
        string what = $sformatf("case %0d (nd %0d->%0d tot %0d chk %0d ndq %0d nr %0d wrb %0d)",
                                n_case, sp, dp, tot, chk, ndq, nr, wrb);
        int e0 = n_err;

        for (int s = 0; s < 2; s++) begin
            for (int p = 0; p < 2; p++) begin
                tn[s][p] = 0;
                for (int i = 0; i < MW; i++) mem[s][p][i] = fill(p, i);
            end
            for (int i = 0; i < 2; i++) begin
                int w = int'(ptr[14:2]) + 4 * i;
                mem[s][0][w]     = {11'h0, i == 1, 2'b11, sp[0], dp[0], 4'h0, 12'(tot)};
                mem[s][0][w + 1] = a0 + 32'(i * tot * 4);
                mem[s][0][w + 2] = a1 + 32'(i * tot * 4);
                mem[s][0][w + 3] = ptr + 32'((i + 1) * 16);
            end
        end
        c = '0;
        c.ine_done = 1; c.ine_chk_done = 1; c.mode = 1; c.use_ed = 1; c.sz_wb = wrb; c.ch_en = 1;
        z = '0; z.chk_sz = 11'(chk);

        fork
            run_side_nd(0, c, z, ptr, k, ndq, nr, rb[0], ta[0]);
            run_side_nd(1, c, z, ptr, k, ndq, nr, rb[1], ta[1]);
        join

        for (int i = 0; i < 8; i++)
            check($sformatf("%s dma_ack %0d edge", what, i), ta[1][i], ta[0][i]);
        for (int p = 0; p < 2; p++) begin
            check($sformatf("%s port %0d accesses", what, p), tn[1][p], tn[0][p]);
            for (int i = 0; i < tn[0][p] && i < tn[1][p] && i < LN; i++)
                if (tlog[1][p][i] !== tlog[0][p][i]) begin
                    if (n_err < 30)
                        $display("[tb] FAIL %s port %0d access %0d: ref adr 'h%08h we %0d dat 'h%08h, fw adr 'h%08h we %0d dat 'h%08h",
                                 what, p, i, tlog[0][p][i][64:33], tlog[0][p][i][32], tlog[0][p][i][31:0],
                                 tlog[1][p][i][64:33], tlog[1][p][i][32], tlog[1][p][i][31:0]);
                    n_err++;
                end
            for (int i = 0; i < MW; i++)
                if (mem[1][p][i] !== mem[0][p][i]) begin
                    check($sformatf("%s mem%0d['h%0h]", what, p, i * 4), mem[1][p][i], mem[0][p][i]);
                end
        end
        if (wrb && !nr)   // the reference wrote the remaining size back
            check({what, " ref write-back"}, mem[0][0][int'(ptr[14:2])], 32'(tot - c0 * chk));
        check({what, " INT_SRC_A"}, rb[1].src, rb[0].src);
        check({what, " CSR"},       rb[1].csr, rb[0].csr);
        check({what, " SZ"},        rb[1].sz,  rb[0].sz);
        check({what, " ADR0"},      rb[1].a0,  rb[0].a0);
        check({what, " ADR1"},      rb[1].a1,  rb[0].a1);
        check({what, " DESC"},      rb[1].ptr, rb[0].ptr);
        check({what, " inta/intb done"},  32'({rb[1].ia0, rb[1].ib0}), 32'({rb[0].ia0, rb[0].ib0}));
        check({what, " inta/intb after"}, 32'({rb[1].ia1, rb[1].ib1}), 32'({rb[0].ia1, rb[0].ib1}));
        if (n_err != e0) $display("[tb] %s: %0d mismatches", what, n_err - e0);
        n_case++;
    endtask

    // Side ``s`` for run_case_x: program channel 0 (``kind`` 3: pause the
    // engine first), run a fixed number of cycles (an abort raises no done
    // interrupt), read back, then leave the channel disabled with ERR clear.
    // ``px``: kind 3's readbacks while paused (top CSR, CH0 CSR, CH0 SZ) and
    // the CH0 CSR after the pause is cleared.
    task automatic run_side_x(int s, int kind, int arg, bit [31:0] csr, bit [31:0] sz,
                              bit [31:0] a0, bit [31:0] a1, output rb_t rb, output bit [31:0] px[4]);
        bit [31:0] x;
        px = '{default: '0};
        wr(s, REG_INT_MSK_A, 32'hffff_ffff);
        wr(s, ch_reg(0, CH_SZ), sz);
        wr(s, ch_reg(0, CH_ADR0), a0);
        wr(s, ch_reg(0, CH_ADR1), a1);
        if (kind == 3) wr(s, REG_CSR, 32'h1);
        wr(s, ch_reg(0, CH_CSR), csr);
        if (kind == 2) begin
            repeat (arg) @(posedge clk_i);
            wr(s, ch_reg(0, CH_CSR), csr | 32'h200);
        end
        if (kind == 3) begin
            repeat (20) @(posedge clk_i);
            rd(s, REG_CSR, px[0]);
            rd(s, ch_reg(0, CH_CSR), px[1]);
            rd(s, ch_reg(0, CH_SZ), px[2]);
            wr(s, REG_CSR, 32'h0);
            repeat (20) @(posedge clk_i);
            rd(s, ch_reg(0, CH_CSR), px[3]);
            // The reference lost the start pulse: toggle the enable.
            wr(s, ch_reg(0, CH_CSR), csr & ~32'h1);
            wr(s, ch_reg(0, CH_CSR), csr);
        end
        repeat (400) @(posedge clk_i);
        rb.ia0 = inta_o[s]; rb.ib0 = intb_o[s];
        rd(s, REG_INT_SRC_A, rb.src);
        rd(s, ch_reg(0, CH_CSR), rb.csr);
        rd(s, ch_reg(0, CH_SZ), rb.sz);
        rd(s, ch_reg(0, CH_ADR0), rb.a0);
        rd(s, ch_reg(0, CH_ADR1), rb.a1);
        rd(s, REG_CSR, rb.ptr);
        repeat (4) @(posedge clk_i);
        rb.ia1 = inta_o[s]; rb.ib1 = intb_o[s];
        wr(s, ch_reg(0, CH_CSR), 32'h0);
        rd(s, ch_reg(0, CH_CSR), x);
        repeat (4) @(posedge clk_i);
    endtask

    // Software DMA on channel 0 (``tot`` words, chunks of ``chk``) cut short:
    // ``kind`` 0/1 = bus error on source read / destination write of word
    // ``arg``; 2 = STOP written ``arg`` cycles after the enable; 3 = PAUSE set
    // before the enable, then cleared and the channel re-enabled.
    task automatic run_case_x(int sp, int dp, int tot, int chk, int kind, int arg);
        wb_dma_csr_t c;
        wb_dma_sz_t  z;
        rb_t         rb[2];
        bit [31:0]   px[2][4];
        bit [31:0]   a0 = 32'h0000_0100, a1 = 32'h0000_4000;
        string what = $sformatf("case %0d (x %0d->%0d tot %0d chk %0d kind %0d arg %0d)",
                                n_case, sp, dp, tot, chk, kind, arg);
        int e0 = n_err;

        for (int s = 0; s < 2; s++) begin
            for (int p = 0; p < 2; p++) begin
                tn[s][p] = 0;
                for (int i = 0; i < MW; i++) mem[s][p][i] = fill(p, i);
            end
            if (kind == 0) begin err_a[s][sp] = a0 + 32'(arg * 4); err_we[s][sp] = 0; end
            if (kind == 1) begin err_a[s][dp] = a1 + 32'(arg * 4); err_we[s][dp] = 1; end
        end
        c = '0;
        c.ine_done = 1; c.ine_err = 1; c.ine_chk_done = 1; c.inc_src = 1; c.inc_dst = 1;
        c.src_sel = sp[0]; c.dst_sel = dp[0]; c.ch_en = 1;
        z = '0; z.chk_sz = 11'(chk); z.tot_sz = 12'(tot);

        fs = '{-1, -1};
        fork
            run_side_x(0, kind, arg, c, z, a0, a1, rb[0], px[0]);
            run_side_x(1, kind, arg, c, z, a0, a1, rb[1], px[1]);
        join
        err_a = '{default: 32'hffff_ffff};

        for (int p = 0; p < 2; p++) begin
            check($sformatf("%s port %0d accesses", what, p), tn[1][p], tn[0][p]);
            for (int i = 0; i < tn[0][p] && i < tn[1][p] && i < LN; i++)
                if (tlog[1][p][i] !== tlog[0][p][i]) begin
                    if (n_err < 30)
                        $display("[tb] FAIL %s port %0d access %0d: ref adr 'h%08h we %0d dat 'h%08h, fw adr 'h%08h we %0d dat 'h%08h",
                                 what, p, i, tlog[0][p][i][64:33], tlog[0][p][i][32], tlog[0][p][i][31:0],
                                 tlog[1][p][i][64:33], tlog[1][p][i][32], tlog[1][p][i][31:0]);
                    n_err++;
                end
            for (int i = 0; i < MW; i++)
                if (mem[1][p][i] !== mem[0][p][i]) begin
                    check($sformatf("%s mem%0d['h%0h]", what, p, i * 4), mem[1][p][i], mem[0][p][i]);
                end
        end
        for (int i = 0; i < 4; i++)
            check($sformatf("%s paused readback %0d", what, i), px[1][i], px[0][i]);
        check({what, " INT_SRC_A"}, rb[1].src, rb[0].src);
        check({what, " CSR"},       rb[1].csr, rb[0].csr);
        check({what, " SZ"},        rb[1].sz,  rb[0].sz);
        check({what, " ADR0"},      rb[1].a0,  rb[0].a0);
        check({what, " ADR1"},      rb[1].a1,  rb[0].a1);
        check({what, " top CSR"},   rb[1].ptr, rb[0].ptr);
        check({what, " inta/intb done"},  32'({rb[1].ia0, rb[1].ib0}), 32'({rb[0].ia0, rb[0].ib0}));
        check({what, " inta/intb after"}, 32'({rb[1].ia1, rb[1].ib1}), 32'({rb[0].ia1, rb[0].ib1}));
        check({what, " first stb time"}, 32'(fs[1]), 32'(fs[0]));
        if (n_err != e0) $display("[tb] %s: %0d mismatches", what, n_err - e0);
        else $display("[tb] %s: ref accesses %0d/%0d CSR 'h%08h SZ 'h%08h", what,
                      tn[0][0], tn[0][1], rb[0].csr, rb[0].sz);
        n_case++;
    endtask

    // Side ``s`` for run_case_m: program channel 0 with masks, run ``cyc``
    // cycles, read back (rb.ptr = INT_SRC_B), then STOP and disable the channel.
    task automatic run_side_m(int s, int cyc, bit [31:0] mska, bit [31:0] mskb,
                              bit [31:0] am0, bit [31:0] am1, bit [31:0] csr,
                              bit [31:0] sz, bit [31:0] a0, bit [31:0] a1, output rb_t rb);
        bit [31:0] x;
        wr(s, REG_INT_MSK_A, mska);
        wr(s, REG_INT_MSK_B, mskb);
        wr(s, ch_reg(0, CH_AM0), am0);
        wr(s, ch_reg(0, CH_AM1), am1);
        wr(s, ch_reg(0, CH_SZ), sz);
        wr(s, ch_reg(0, CH_ADR0), a0);
        wr(s, ch_reg(0, CH_ADR1), a1);
        wr(s, ch_reg(0, CH_CSR), csr);
        repeat (cyc) @(posedge clk_i);
        rb.ia0 = inta_o[s]; rb.ib0 = intb_o[s];
        rd(s, REG_INT_SRC_A, rb.src);
        rd(s, REG_INT_SRC_B, rb.ptr);
        rd(s, ch_reg(0, CH_CSR), rb.csr);
        rd(s, ch_reg(0, CH_SZ), rb.sz);
        rd(s, ch_reg(0, CH_ADR0), rb.a0);
        rd(s, ch_reg(0, CH_ADR1), rb.a1);
        repeat (4) @(posedge clk_i);
        rb.ia1 = inta_o[s]; rb.ib1 = intb_o[s];
        wr(s, ch_reg(0, CH_CSR), csr | 32'h200);
        repeat (100) @(posedge clk_i);
        wr(s, ch_reg(0, CH_CSR), 32'h0);
        rd(s, ch_reg(0, CH_CSR), x);
        wr(s, ch_reg(0, CH_AM0), 32'hffff_ffff);
        wr(s, ch_reg(0, CH_AM1), 32'hffff_ffff);
        repeat (4) @(posedge clk_i);
    endtask

    // Software DMA on channel 0 with the remaining channel options (W4i):
    // ``inc`` = {inc_src, inc_dst}, address masks ``am0``/``am1``, auto-restart
    // ``ars``, interrupts routed by ``mska``/``mskb``. Read back after ``cyc``
    // cycles (an ARS channel never finishes), so both tops must agree in time.
    task automatic run_case_m(int sp, int dp, int tot, int chk, bit [1:0] inc,
                              bit [31:0] am0, bit [31:0] am1, bit ars,
                              bit [31:0] mska, bit [31:0] mskb, int cyc);
        wb_dma_csr_t c;
        wb_dma_sz_t  z;
        rb_t         rb[2];
        bit [31:0]   a0 = 32'h0000_0100, a1 = 32'h0000_4000;
        string what = $sformatf("case %0d (m %0d->%0d tot %0d chk %0d inc %0d am 'h%h/'h%h ars %0d msk %0h/%0h)",
                                n_case, sp, dp, tot, chk, inc, am0, am1, ars, mska, mskb);
        int e0 = n_err;

        for (int s = 0; s < 2; s++)
            for (int p = 0; p < 2; p++) begin
                tn[s][p] = 0;
                for (int i = 0; i < MW; i++) mem[s][p][i] = fill(p, i);
            end
        c = '0;
        c.ine_done = 1; c.ine_chk_done = 1; c.ars = ars;
        c.inc_src = inc[1]; c.inc_dst = inc[0];
        c.src_sel = sp[0]; c.dst_sel = dp[0]; c.ch_en = 1;
        z = '0; z.chk_sz = 11'(chk); z.tot_sz = 12'(tot);

        fork
            run_side_m(0, cyc, mska, mskb, am0, am1, c, z, a0, a1, rb[0]);
            run_side_m(1, cyc, mska, mskb, am0, am1, c, z, a0, a1, rb[1]);
        join

        for (int p = 0; p < 2; p++) begin
            check($sformatf("%s port %0d accesses", what, p), tn[1][p], tn[0][p]);
            for (int i = 0; i < tn[0][p] && i < tn[1][p] && i < LN; i++)
                if (tlog[1][p][i] !== tlog[0][p][i]) begin
                    if (n_err < 30)
                        $display("[tb] FAIL %s port %0d access %0d: ref adr 'h%08h we %0d dat 'h%08h, fw adr 'h%08h we %0d dat 'h%08h",
                                 what, p, i, tlog[0][p][i][64:33], tlog[0][p][i][32], tlog[0][p][i][31:0],
                                 tlog[1][p][i][64:33], tlog[1][p][i][32], tlog[1][p][i][31:0]);
                    n_err++;
                end
            for (int i = 0; i < MW; i++)
                if (mem[1][p][i] !== mem[0][p][i]) begin
                    check($sformatf("%s mem%0d['h%0h]", what, p, i * 4), mem[1][p][i], mem[0][p][i]);
                end
        end
        check({what, " INT_SRC_A"}, rb[1].src, rb[0].src);
        check({what, " INT_SRC_B"}, rb[1].ptr, rb[0].ptr);
        check({what, " CSR"},       rb[1].csr, rb[0].csr);
        check({what, " SZ"},        rb[1].sz,  rb[0].sz);
        check({what, " ADR0"},      rb[1].a0,  rb[0].a0);
        check({what, " ADR1"},      rb[1].a1,  rb[0].a1);
        check({what, " inta/intb done"},  32'({rb[1].ia0, rb[1].ib0}), 32'({rb[0].ia0, rb[0].ib0}));
        check({what, " inta/intb after"}, 32'({rb[1].ia1, rb[1].ib1}), 32'({rb[0].ia1, rb[0].ib1}));
        if (n_err != e0) $display("[tb] %s: %0d mismatches", what, n_err - e0);
        else $display("[tb] %s: ref accesses %0d/%0d CSR 'h%08h SZ 'h%08h ADR 'h%0h/'h%0h int %0d%0d", what,
                      tn[0][0], tn[0][1], rb[0].csr, rb[0].sz, rb[0].a0, rb[0].a1, rb[0].ia0, rb[0].ib0);
        n_case++;
    endtask

    // Random mode (W4j): ``nrand`` cases (+nrand=K, default 24) drawn from
    // +seed=N (default 1) after the directed ones; +rand_only skips those,
    // +rand_skip=N starts at case N, +wait0/1=N force the wait states.
    // Each case picks a kind, ports, sizes and the wait states of each memory
    // port (shared by both sides, so fixed-cycle readbacks still line up).
    task automatic run_rand(int nrand, int skip);
        bit [31:0] am[4] = '{'1, 32'hffff_ffc0, 32'hffff_fff0, 32'hffff_ff00};
        for (int r = 0; r < nrand; r++) begin
            // Every value is drawn for every case, so +rand_skip=N replays
            // case N alone.
            int sp = $urandom_range(1), dp = $urandom_range(1);
            int kind = $urandom_range(3);
            int tot = $urandom_range(1, 40), chk = $urandom_range(0, 1) ? 0 : $urandom_range(1, tot);
            int nd = $urandom_range(0, 3), nch = $urandom_range(1, CH), pri[CH];
            bit ars = $urandom_range(1);
            int del = $urandom_range(0, 5), cyc = $urandom_range(100, 800);
            bit [1:0] inc = 2'($urandom_range(3));
            bit [31:0] m0 = am[$urandom_range(3)], m1 = am[$urandom_range(3)];
            bit ma = $urandom_range(1), mb = $urandom_range(1);
            foreach (pri[i]) pri[i] = $urandom_range(0, 3);
            md[0] = $urandom_range(0, 1) ? 0 : $urandom_range(1, 3);
            md[1] = $urandom_range(0, 1) ? 0 : $urandom_range(1, 3);
            void'($value$plusargs("wait0=%d", md[0]));   // debug: force the wait states
            void'($value$plusargs("wait1=%d", md[1]));
            if (r < skip) continue;
            $display("[tb] rand %0d: kind %0d %0d->%0d tot %0d chk %0d wait %0d/%0d",
                     r, kind, sp, dp, tot, chk, md[0], md[1]);
            case (kind)
            0: run_case(sp, dp, tot, chk, nd);
            1: run_case_n(sp, dp, nch, pri, tot, chk);
            2: begin
                // run_side_hw records at most 8 dma_ack edges.
                if (chk == 0 || (tot + chk - 1) / chk > 8) chk = (tot + 7) / 8;
                run_case_hw(sp, dp, tot, chk, ars, del);
            end
            3: run_case_m(sp, dp, tot, chk, inc, m0, m1, ars, ma, mb, cyc);
            endcase
        end
        md = '{0, 0};
    endtask

    initial begin
        int seed = 1, nrand = 24, skip = 0;
        void'($value$plusargs("seed=%d", seed));
        void'($value$plusargs("nrand=%d", nrand));
        void'($value$plusargs("rand_skip=%d", skip));
        void'($urandom(seed));
        repeat (5) @(posedge clk_i);
        rst_i = 0;
        repeat (3) @(posedge clk_i);

        if (!$test$plusargs("rand_only")) begin
        for (int m = 0; m < 4; m++) begin
            run_case(m / 2, m % 2, 1, 0);
            run_case(m / 2, m % 2, 5, 0);
            run_case(m / 2, m % 2, 7, 2);
            run_case(m / 2, m % 2, 16, 4);
            run_case(m / 2, m % 2, 13, 3);
            run_case(m / 2, m % 2, 33, 1);
        end

        // Descriptor lists in memory (W4f), followed to EOL.
        for (int m = 0; m < 4; m++) begin
            run_case(m / 2, m % 2, 5, 0, 1);
            run_case(m / 2, m % 2, 6, 4, 2);
            run_case(m / 2, m % 2, 3, 2, 3);
        end

        // Several channels (W4d): round-robin, one high, all distinct, mixed.
        for (int m = 0; m < 4; m++) begin
            run_case_n(m / 2, m % 2, 4, '{0, 0, 0, 0}, 12, 4);
            run_case_n(m / 2, m % 2, 4, '{0, 0, 2, 0}, 8, 2);
            run_case_n(m / 2, m % 2, 4, '{3, 1, 0, 2}, 6, 3);
            run_case_n(m / 2, m % 2, 3, '{1, 1, 0, 0}, 9, 1);
            run_case_n(m / 2, m % 2, 2, '{0, 0, 0, 0}, 7, 0);
        end

        // Hardware handshake (W4e), with and without auto-restart.
        for (int m = 0; m < 4; m++) begin
            run_case_hw(m / 2, m % 2, 12, 4, 0, 0);
            run_case_hw(m / 2, m % 2, 12, 4, 1, 2);
            run_case_hw(m / 2, m % 2, 7, 3, 1, 5);
            run_case_hw(m / 2, m % 2, 5, 0, 0, 1);
        end

        // Force next descriptor (W4g): with the request (ndr), with and
        // without size write-back, and alone (ndnr).
        for (int m = 0; m < 4; m++) begin
            run_case_nd(m / 2, m % 2, 12, 4, 0, 0, 1);
            run_case_nd(m / 2, m % 2, 9, 2, 1, 0, 1);
            run_case_nd(m / 2, m % 2, 12, 4, 1, 0, 0);
            run_case_nd(m / 2, m % 2, 8, 2, 2, 1, 1);
        end

        // No-increment, address masks, interrupt routing, auto-restart (W4i).
        for (int m = 0; m < 4; m++) begin
            run_case_m(m / 2, m % 2, 6, 2, 2'b00, '1, '1, 0, 1, 0, 400);
            run_case_m(m / 2, m % 2, 6, 0, 2'b10, '1, '1, 0, 1, 0, 400);
            run_case_m(m / 2, m % 2, 6, 4, 2'b01, '1, '1, 0, 1, 0, 400);
            run_case_m(m / 2, m % 2, 24, 8, 2'b11, 32'hffff_ffc0, 32'hffff_fff0, 0, 1, 0, 600);
            run_case_m(m / 2, m % 2, 20, 0, 2'b11, 32'hffff_ff00, 32'hffff_ffe0, 0, 1, 0, 600);
            run_case_m(m / 2, m % 2, 5, 0, 2'b11, '1, '1, 0, 0, 1, 400);
            run_case_m(m / 2, m % 2, 7, 3, 2'b11, '1, '1, 0, 1, 1, 400);
            run_case_m(m / 2, m % 2, 5, 2, 2'b11, '1, '1, 0, 0, 0, 400);
            run_case_m(m / 2, m % 2, 6, 2, 2'b11, '1, '1, 1, 1, 0, 150);
            run_case_m(m / 2, m % 2, 6, 0, 2'b11, '1, '1, 1, 0, 1, 333);
        end

        // PAUSE, STOP and bus errors (W4h): kept last, as they leave the
        // reference's channel in odd states (cleaned up after each case).
        for (int m = 0; m < 4; m++) begin
            run_case_x(m / 2, m % 2, 12, 4, 0, 0);   // err on the first source read
            run_case_x(m / 2, m % 2, 12, 4, 0, 5);   // err on a source read mid-chunk
            run_case_x(m / 2, m % 2, 12, 4, 1, 6);   // err on a destination write
            run_case_x(m / 2, m % 2, 12, 0, 1, 11);  // err on the last write
            run_case_x(m / 2, m % 2, 16, 4, 2, 10);  // STOP early
            run_case_x(m / 2, m % 2, 16, 4, 2, 37);  // STOP mid-transfer
            run_case_x(m / 2, m % 2, 8, 2, 3, 0);    // PAUSE before enable
        end
        end

        $display("[tb] random: seed %0d, %0d cases", seed, nrand);
        run_rand(nrand, skip);

        if (n_err == 0) $display("[tb] PASS (%0d cases)", n_case);
        else            $fatal(1, "[tb] FAIL: %0d mismatches", n_err);
        $finish;
    end

    initial begin
        #50_000_000;
        $fatal(1, "[tb] FAIL: timeout");
    end
endmodule
