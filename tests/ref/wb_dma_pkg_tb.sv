// W3a: the layouts in src/ref/wb_dma_pkg.sv against the reference. Field
// positions against wb_dma_defines.v; then, on wb_dma_top (bench
// configuration), reset values and a write/read-back of every register of
// channel 0 and the top block, built and decoded through the structs.
`include "wb_dma_defines.v"

module wb_dma_pkg_tb;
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

    wb_dma_top #(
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

    // Field positions against the reference's defines.
    task automatic check_layout();
        wb_dma_csr_t c;
        wb_dma_desc_csr_t dc;
        c = '0; c.ch_en   = 1; check("csr.ch_en",   c, 1 << `WDMA_CH_EN);
        c = '0; c.dst_sel = 1; check("csr.dst_sel", c, 1 << `WDMA_DST_SEL);
        c = '0; c.src_sel = 1; check("csr.src_sel", c, 1 << `WDMA_SRC_SEL);
        c = '0; c.inc_dst = 1; check("csr.inc_dst", c, 1 << `WDMA_INC_DST);
        c = '0; c.inc_src = 1; check("csr.inc_src", c, 1 << `WDMA_INC_SRC);
        c = '0; c.mode    = 1; check("csr.mode",    c, 1 << `WDMA_MODE);
        c = '0; c.ars     = 1; check("csr.ars",     c, 1 << `WDMA_ARS);
        c = '0; c.use_ed  = 1; check("csr.use_ed",  c, 1 << `WDMA_USE_ED);
        c = '0; c.sz_wb   = 1; check("csr.sz_wb",   c, 1 << `WDMA_WRB);
        c = '0; c.stop    = 1; check("csr.stop",    c, 1 << `WDMA_STOP);
        c = '0; c.busy    = 1; check("csr.busy",    c, 1 << `WDMA_BUSY);
        c = '0; c.done    = 1; check("csr.done",    c, 1 << `WDMA_DONE);
        c = '0; c.err     = 1; check("csr.err",     c, 1 << `WDMA_ERR);
        dc = '0; dc.eol   = 1; check("desc.eol",    dc, 1 << `WDMA_ED_EOL);
        // Descriptor word 0 [19:16] loads CSR[4:1] (ch_csr_r[4:1] <= de_csr[19:16]).
        dc = '0; dc.inc_src = 1; dc.dst_sel = 1;
        c = '0;  c.inc_src = 1;  c.dst_sel = 1;
        check("desc[19:16]", dc[19:16], c[4:1]);
        if ($bits(wb_dma_desc_t) != 128) begin
            $display("[tb] FAIL desc is %0d bits", $bits(wb_dma_desc_t)); n_err++;
        end
        for (int ch = 0; ch < CH; ch++)
            check($sformatf("ch_reg(%0d,CSR)", ch), ch_reg(ch, CH_CSR), 8 + 8 * ch);
    endtask

    initial begin
        bit [31:0] d;
        wb_dma_csr_t c, cr;
        wb_dma_sz_t s;
        wb_dma_descptr_t p;

        check_layout();

        repeat (5) @(posedge clk_i);
        rst_i = 0;
        repeat (3) @(posedge clk_i);

        // Reset values.
        rd(REG_CSR, d);                  check("CSR reset", d, 0);
        rd(REG_INT_MSK_A, d);            check("INT_MSK_A reset", d, 0);
        rd(ch_reg(0, CH_CSR), d);        check("CH0_CSR reset", d, 0);
        rd(ch_reg(0, CH_SZ), d);         check("CH0_SZ reset", d, 0);
        rd(ch_reg(0, CH_AM0), d);        check("CH0_AM0 reset", d, AM_RESET);
        rd(ch_reg(0, CH_AM1), d);        check("CH0_AM1 reset", d, AM_RESET);
        rd(ch_reg(0, CH_DESC), d);       check("CH0_DESC reset", d, 0);
        rd(ch_reg(0, CH_SWPTR), d);      check("CH0_SWPTR reset", d, 0);

        // CSR: every writable field set, channel not enabled.
        c = '0;
        c.prio = 3'h5; c.rest_en = 1; c.ine_err = 1; c.ine_done = 1; c.ine_chk_done = 1;
        c.sz_wb = 1; c.ars = 1; c.mode = 1; c.inc_src = 1; c.dst_sel = 1;
        wr(ch_reg(0, CH_CSR), c);
        rd(ch_reg(0, CH_CSR), d);
        cr = wb_dma_csr_t'(d);
        c.done = 1;                      // a CSR write sets done = !ch_en
        check("CH0_CSR", cr, c);
        check("CH0_CSR.prio", cr.prio, 3'h5);

        // SZ: chk_sz uses 11 bits [26:16] in the RTL; sz_inf is bit 15.
        s = '0; s.chk_sz = 11'h5a5; s.sz_inf = 1; s.tot_sz = 12'habc;
        wr(ch_reg(0, CH_SZ), s);
        rd(ch_reg(0, CH_SZ), d);         check("CH0_SZ", d, s);

        wr(ch_reg(0, CH_ADR0), 32'h1234_567b);
        rd(ch_reg(0, CH_ADR0), d);       check("CH0_ADR0", d, 32'h1234_5678);
        wr(ch_reg(0, CH_AM0), 32'hfedc_ba98);
        rd(ch_reg(0, CH_AM0), d);        check("CH0_AM0", d, 32'hfedc_ba90);

        p = '0; p.ptr = 28'habcd_ef5;
        wr(ch_reg(0, CH_DESC), 32'habcd_ef5f);
        rd(ch_reg(0, CH_DESC), d);       check("CH0_DESC", d, p);

        wr(ch_reg(0, CH_SWPTR), 32'h8765_4321);
        rd(ch_reg(0, CH_SWPTR), d);      check("CH0_SWPTR", d, swptr_read(32'h8765_4321));

        wr(REG_INT_MSK_A, 32'hffff_ffff);
        rd(REG_INT_MSK_A, d);            check("INT_MSK_A", d, 32'h7fff_ffff);
        rd(REG_INT_SRC_A, d);            check("INT_SRC_A idle", d, 0);

        if (n_err == 0) $display("[tb] PASS");
        else            $fatal(1, "[tb] FAIL: %0d mismatches", n_err);
        $finish;
    end

    initial begin
        #100000;
        $fatal(1, "[tb] FAIL: timeout");
    end
endmodule
