// wb_dma in fw-hdl (docs/onboarding/hw-architecture.md). Increment I1: the
// reference's pins, pass-through only, engine stubbed idle. Each WB slave
// port decodes adr[31:28] == RF_ADDR; any other cycle goes through to the
// other interface's master pins (pass-through, as wb_dma_wb_slv.v /
// wb_dma_wb_mast.v), and the master pins are idle otherwise.
`include "fw_hdl_macros.svh"

package wb_dma_fw_pkg;
    import fw_hdl_pkg::*;
    import fw_hdl_std_pkg::*;

    `include "wb_proto_if.svh"
    `include "wb_fw_hdl.svh"

    typedef wb_proto_if  #(32, 32) wb_api_t;
    typedef wb_initiator #(32, 32) wb_initiator_t;

    // Register file select (wb_dma_top parameter rf_addr). Fixed here until
    // component params are used; the Verilog shell checks its own value.
    localparam bit [3:0] RF_ADDR = 4'hb;

    // One WB slave port (wbs0/wbs1) and the pass-through to the other
    // interface's master pins. s_* are this port's slave pins, m_* the
    // other interface's master pins. comb(): the reference's pass-through
    // is combinational (PT_REG=0).
    // Register access (as wb_dma_wb_slv.v): the cycle is registered into
    // rf_adr/rf_wdat with rf_re/rf_we one clock later, and acked
    // (rf_ack) the clock after that, with rf_rdat as read data.
    class wbs_c extends fw_component implements fw_comb_if, fw_step_if,
                                               fw_reset_state_if;
        `fw_component_utils(wbs_c)
        fw_input  #(bit [31:0]) s_adr;
        fw_input  #(bit [31:0]) s_dat_w;
        fw_input  #(bit [3:0])  s_sel;
        fw_input  #(bit)        s_we;
        fw_input  #(bit)        s_cyc;
        fw_input  #(bit)        s_stb;
        fw_output #(bit [31:0]) s_dat_r;
        fw_output #(bit)        s_ack;
        fw_output #(bit)        s_err;
        fw_output #(bit)        s_rty;
        fw_output #(bit [31:0]) m_adr;
        fw_output #(bit [31:0]) m_dat_w;
        fw_output #(bit [3:0])  m_sel;
        fw_output #(bit)        m_we;
        fw_output #(bit)        m_cyc;
        fw_output #(bit)        m_stb;
        fw_input  #(bit [31:0]) m_dat_r;
        fw_input  #(bit)        m_ack;
        fw_input  #(bit)        m_err;
        fw_input  #(bit)        m_rty;
        // The engine's initiator (wbm<n>.pins) on the same master pins
        fw_input  #(bit [31:0]) e_adr;
        fw_input  #(bit [31:0]) e_dat_w;
        fw_input  #(bit [3:0])  e_sel;
        fw_input  #(bit)        e_we;
        fw_input  #(bit)        e_cyc;
        fw_input  #(bit)        e_stb;
        fw_output #(bit [31:0]) e_dat_r;
        fw_output #(bit)        e_ack;
        fw_output #(bit)        e_err;
        // STOP pending for the engine's channel: its next termination is an err
        fw_input  #(bit)        e_ab;
        // register-access request/response (to regs)
        fw_output #(bit [7:0])  rf_adr;
        fw_output #(bit [31:0]) rf_wdat;
        fw_output #(bit)        rf_re;
        fw_output #(bit)        rf_we;
        fw_input  #(bit [31:0]) rf_rdat;
        bit rf_ack;

        virtual function void build();
            s_adr   = fw_input  #(bit [31:0])::create("s_adr", this);
            s_dat_w = fw_input  #(bit [31:0])::create("s_dat_w", this);
            s_sel   = fw_input  #(bit [3:0]) ::create("s_sel", this);
            s_we    = fw_input  #(bit)       ::create("s_we", this);
            s_cyc   = fw_input  #(bit)       ::create("s_cyc", this);
            s_stb   = fw_input  #(bit)       ::create("s_stb", this);
            s_dat_r = fw_output #(bit [31:0])::create("s_dat_r", this);
            s_ack   = fw_output #(bit)       ::create("s_ack", this);
            s_err   = fw_output #(bit)       ::create("s_err", this);
            s_rty   = fw_output #(bit)       ::create("s_rty", this);
            m_adr   = fw_output #(bit [31:0])::create("m_adr", this);
            m_dat_w = fw_output #(bit [31:0])::create("m_dat_w", this);
            m_sel   = fw_output #(bit [3:0]) ::create("m_sel", this);
            m_we    = fw_output #(bit)       ::create("m_we", this);
            m_cyc   = fw_output #(bit)       ::create("m_cyc", this);
            m_stb   = fw_output #(bit)       ::create("m_stb", this);
            m_dat_r = fw_input  #(bit [31:0])::create("m_dat_r", this);
            m_ack   = fw_input  #(bit)       ::create("m_ack", this);
            m_err   = fw_input  #(bit)       ::create("m_err", this);
            m_rty   = fw_input  #(bit)       ::create("m_rty", this);
            e_adr   = fw_input  #(bit [31:0])::create("e_adr", this);
            e_dat_w = fw_input  #(bit [31:0])::create("e_dat_w", this);
            e_sel   = fw_input  #(bit [3:0]) ::create("e_sel", this);
            e_we    = fw_input  #(bit)       ::create("e_we", this);
            e_cyc   = fw_input  #(bit)       ::create("e_cyc", this);
            e_stb   = fw_input  #(bit)       ::create("e_stb", this);
            e_dat_r = fw_output #(bit [31:0])::create("e_dat_r", this);
            e_ack   = fw_output #(bit)       ::create("e_ack", this);
            e_err   = fw_output #(bit)       ::create("e_err", this);
            e_ab    = fw_input  #(bit)       ::create("e_ab", this);
            rf_adr  = fw_output #(bit [7:0]) ::create("rf_adr", this);
            rf_wdat = fw_output #(bit [31:0])::create("rf_wdat", this);
            rf_re   = fw_output #(bit)       ::create("rf_re", this);
            rf_we   = fw_output #(bit)       ::create("rf_we", this);
            rf_rdat = fw_input  #(bit [31:0])::create("rf_rdat", this);
        endfunction

        virtual function void comb();
            // The engine's cycle wins; pass-through only while it has none
            // (D19: overlap is outside the contract, the engine is not cut).
            bit eng = e_cyc.read();
            bit pt = !eng && s_cyc.read() && (s_adr.read() >> 28) != RF_ADDR;
            // Master side: the engine's cycle, else the slave's while
            // pass-through, else idle.
            m_adr.write(eng ? e_adr.read() : (pt ? s_adr.read() : 32'h0));
            m_dat_w.write(eng ? e_dat_w.read() : (pt ? s_dat_w.read() : 32'h0));
            m_sel.write(eng ? e_sel.read() : (pt ? s_sel.read() : 4'h0));
            m_we.write(eng ? e_we.read() : (pt && s_we.read()));
            m_cyc.write(eng || pt);
            m_stb.write(eng ? e_stb.read() : (pt && s_stb.read()));
            e_dat_r.write(m_dat_r.read());
            // STOP (wb_dma_de.v dma_abort_r = dma_abort | mast*_err): the
            // engine's access ending while a stop is pending ends in err
            e_ack.write(eng && m_ack.read() && !e_ab.read());
            e_err.write(eng && (m_err.read() || (e_ab.read() && m_ack.read())));
            // Slave side: the other master's termination while
            // pass-through, else the register file's.
            s_dat_r.write(pt ? m_dat_r.read() : rf_rdat.read());
            s_ack.write(pt ? m_ack.read() : rf_ack);
            s_err.write(pt && m_err.read());
            s_rty.write(pt && m_rty.read());
        endfunction

        virtual function void reset_state();
            rf_ack = 1'b0;
        endfunction

        virtual function void step();
            bit sel = s_cyc.read() && s_stb.read() && (s_adr.read() >> 28) == RF_ADDR;
            bit [31:0] a = s_adr.read();
            rf_adr.write(a[9:2]);
            rf_wdat.write(s_dat_w.read());
            rf_re.write(sel && !s_we.read() && !rf_ack && !rf_re.read());
            rf_we.write(sel && s_we.read() && !rf_ack);
            rf_ack = (rf_re.read() || rf_we.read()) && s_cyc.read() && s_stb.read()
                     && !rf_ack;
        endfunction
    endclass

    // wbs_c with PT_REG=1 (hw-architecture.md "Shapes": fast): the
    // pass-through is registered both ways. A slave access is put on the
    // master pins the clock after it is seen (pv), and its termination is
    // returned on the slave pins the clock after it arrives (rv), so each
    // pass-through access takes two clocks more than with PT_REG=0.
    class wbs_r_c extends wbs_c;
        `fw_component_utils(wbs_r_c)
        bit        pv, rv;
        bit [31:0] pa, pd;
        bit [3:0]  ps;
        bit        pw;
        bit [31:0] qd;
        bit        qa, qe, qr;

        virtual function void comb();
            bit eng = e_cyc.read();
            m_adr.write(eng ? e_adr.read() : (pv ? pa : 32'h0));
            m_dat_w.write(eng ? e_dat_w.read() : (pv ? pd : 32'h0));
            m_sel.write(eng ? e_sel.read() : (pv ? ps : 4'h0));
            m_we.write(eng ? e_we.read() : (pv && pw));
            m_cyc.write(eng || pv);
            m_stb.write(eng ? e_stb.read() : pv);
            e_dat_r.write(m_dat_r.read());
            e_ack.write(eng && m_ack.read() && !e_ab.read());
            e_err.write(eng && (m_err.read() || (e_ab.read() && m_ack.read())));
            s_dat_r.write(rv ? qd : rf_rdat.read());
            s_ack.write(rv ? qa : rf_ack);
            s_err.write(rv && qe);
            s_rty.write(rv && qr);
        endfunction

        virtual function void reset_state();
            rf_ack = 1'b0;
            pv = 1'b0;
            rv = 1'b0;
            pa = 32'h0;
            pd = 32'h0;
            ps = 4'h0;
            pw = 1'b0;
            qd = 32'h0;
            qa = 1'b0;
            qe = 1'b0;
            qr = 1'b0;
        endfunction

        virtual function void step();
            bit sel = s_cyc.read() && s_stb.read() && (s_adr.read() >> 28) == RF_ADDR;
            bit pt = s_cyc.read() && s_stb.read() && (s_adr.read() >> 28) != RF_ADDR;
            bit [31:0] a = s_adr.read();
            rf_adr.write(a[9:2]);
            rf_wdat.write(s_dat_w.read());
            rf_re.write(sel && !s_we.read() && !rf_ack && !rf_re.read());
            rf_we.write(sel && s_we.read() && !rf_ack);
            rf_ack = (rf_re.read() || rf_we.read()) && s_cyc.read() && s_stb.read()
                     && !rf_ack;
            // pass-through: issue, wait for the termination (the engine's
            // cycle has the pins meanwhile), return it for one clock
            if (rv) rv = 1'b0;
            else if (pv) begin
                if (!s_cyc.read()) pv = 1'b0;
                else if (!e_cyc.read()
                         && (m_ack.read() || m_err.read() || m_rty.read())) begin
                    pv = 1'b0;
                    rv = 1'b1;
                    qd = m_dat_r.read();
                    qa = m_ack.read();
                    qe = m_err.read();
                    qr = m_rty.read();
                end
            end else if (pt && !e_cyc.read()) begin
                pv = 1'b1;
                pa = a;
                pd = s_dat_w.read();
                ps = s_sel.read();
                pw = s_we.read();
            end
        endfunction
    endclass

    // Register file (wb_dma_rf.v, wb_dma_ch_rf.v), written from WB0 only.
    // A channel start (regs_c -> engine sync side -> run()): the started
    // channel's settings, read by run() in place while it runs.
    typedef struct packed {
        bit [29:0] adr0, adr1;
        bit [27:0] am0, am1;
        bit [11:0] sz;
        bit [8:0]  chk;     // chunk size in words, 0: the whole block
        bit        src_sel, dst_sel, inc_src, inc_dst;
        bit        ld;      // fetch the descriptor at {ptr, 4'h0} first
        bit        wrb;     // USE_ED and WRB: size write-back to {ptr, 4'h0}
        bit [27:0] ptr;
    } eng_start_t;

    // Globals: CSR (reads PAUSED, 0 until the engine), INT_MSK_A/B and
    // INT_SRC_A/B (sources 0 until B2.3). Channels 0..3 at adr[7:3] = n+1
    // (all features); absent channels read 0 (B30). rdat is
    // registered from adr every clock, as wb_rf_dout. WB1 register accesses
    // are acked and read 0 (rdat1), writes dropped (D18). Engine events
    // (busy, done, err, int sources, pointer valid) come in B3/B6; SWPTR
    // reads 0 (decision 11).
    class regs_c extends fw_component implements fw_comb_if, fw_step_if,
                                                fw_reset_state_if;
        `fw_component_utils(regs_c)
        fw_input  #(bit [7:0])  adr;
        fw_input  #(bit [31:0]) wdat;
        fw_input  #(bit)        we;
        fw_input  #(bit)        re;
        fw_output #(bit [31:0]) rdat;
        fw_output #(bit [31:0]) rdat1;
        fw_output #(bit)        inta, intb;
        // engine (eng_c): the picked channel's start and config; the
        // engine's channel (e_ch, latched at its start) and its word events
        fw_output #(bit)        go;
        fw_output #(bit [1:0])  c_ch;
        fw_output #(bit [29:0]) c_adr0, c_adr1;
        fw_output #(bit [27:0]) c_am0, c_am1;
        fw_output #(bit [11:0]) c_sz;
        fw_output #(bit [8:0])  c_chk;
        fw_output #(bit [8:0])  c_csr;
        fw_output #(bit)        c_ld;    // USE_ED and no valid descriptor: fetch first
        fw_output #(bit [27:0]) c_ptr;   // descriptor to fetch, else the one in use
        // eng_c's start: the engine's channel's settings (e_ch; eng_c gives
        // them a clock after it takes the pick; a held crossing: run()
        // reads them in place while it is busy)
        fw_output #(eng_start_t) c_st;
        fw_output #(bit)        e_nd;    // nd with req of the engine's channel (ndr)
        fw_output #(bit)        e_ab;    // STOP pending for the engine's channel
        fw_input  #(bit)        busy;
        fw_input  #(bit [1:0])  e_ch;
        fw_input  #(bit)        ev_v, ev_last, ev_done, ev_err;
        fw_input  #(bit [29:0]) ev_adr0, ev_adr1;
        fw_input  #(bit [11:0]) ev_sz;
        // descriptor loaded (ev_ld): word0[20:16] and the next pointer;
        // ev_adr0/ev_adr1/ev_sz carry words 1, 2 and word0[11:0]
        fw_input  #(bit)        ev_ld;
        fw_input  #(bit [4:0])  ev_dw;
        fw_input  #(bit [27:0]) ev_nxt;
        // a chunk end reported after its size write-back (ev_wb) carries
        // the nd (ndr_r) seen when the chunk ended (ev_wnd)
        fw_input  #(bit)        ev_wb, ev_wnd;
        // hardware handshake pins, one bit per channel (dma_req_i ...)
        fw_input  #(bit [3:0])  req, nd, rest;
        fw_output #(bit [3:0])  ack;
        bit [7:0]  csr_r;
        bit [3:0]  req_r, ack_r, ndr_r;  // wb_dma_ch_sel.v req_r, ack_o, ndr_r
        // ARS shadows (wb_dma_ch_rf.v ch_txsz_s, ch_adr*_s)
        bit [10:0] ch_chk_s [4];
        bit [11:0] ch_tot_s [4];
        bit [29:0] ch_adr0_s [4], ch_adr1_s [4];
        bit [1:0]  rr_g [8];         // grant of each priority level's round-robin
        bit [30:0] maska, maskb;
        // per channel (wb_dma_ch_rf.v names)
        bit [8:0]  ch_csr [4];      // csr_r[8:0], [0] is EN
        bit [2:0]  ch_r2 [4];       // CSR[15:13]
        bit        ch_rest_en [4];  // CSR[16]
        bit [2:0]  ch_ie [4];       // CSR[19:17]
        bit [2:0]  ch_int_src [4];  // CSR[22:20], read-to-clear
        bit        ch_done [4], ch_err [4];
        bit [10:0] ch_chk_sz [4];
        bit        ch_sz_inf [4];
        bit [11:0] ch_tot_sz [4];
        bit [29:0] ch_adr0 [4], ch_adr1 [4];
        bit [27:0] ch_am0 [4], ch_am1 [4];
        bit [27:0] ch_desc [4];     // pointer_r
        bit [27:0] ch_desc_s [4];   // pointer_sr: the descriptor in use
        bit        ch_pv [4];       // ptr_valid
        bit        ch_eol [4];
        // STOP written and not yet taken by the engine (ch_stop, held until
        // the abort); after an error or abort the channel keeps EN but is not
        // picked again until EN is written 0 (the reference locks up, D25)
        bit        ch_stp [4], ch_hold [4];

        virtual function void build();
            adr   = fw_input  #(bit [7:0]) ::create("adr", this);
            wdat  = fw_input  #(bit [31:0])::create("wdat", this);
            we    = fw_input  #(bit)       ::create("we", this);
            re    = fw_input  #(bit)       ::create("re", this);
            rdat  = fw_output #(bit [31:0])::create("rdat", this);
            rdat1 = fw_output #(bit [31:0])::create("rdat1", this);
            inta  = fw_output #(bit)       ::create("inta", this);
            intb  = fw_output #(bit)       ::create("intb", this);
            go      = fw_output #(bit)       ::create("go", this);
            c_ch    = fw_output #(bit [1:0]) ::create("c_ch", this);
            c_adr0  = fw_output #(bit [29:0])::create("c_adr0", this);
            c_adr1  = fw_output #(bit [29:0])::create("c_adr1", this);
            c_am0   = fw_output #(bit [27:0])::create("c_am0", this);
            c_am1   = fw_output #(bit [27:0])::create("c_am1", this);
            c_sz    = fw_output #(bit [11:0])::create("c_sz", this);
            c_chk   = fw_output #(bit [8:0]) ::create("c_chk", this);
            c_csr   = fw_output #(bit [8:0]) ::create("c_csr", this);
            e_ab    = fw_output #(bit)       ::create("e_ab", this);
            busy    = fw_input  #(bit)       ::create("busy", this);
            e_ch    = fw_input  #(bit [1:0]) ::create("e_ch", this);
            ev_v    = fw_input  #(bit)       ::create("ev_v", this);
            ev_last = fw_input  #(bit)       ::create("ev_last", this);
            ev_done = fw_input  #(bit)       ::create("ev_done", this);
            ev_err  = fw_input  #(bit)       ::create("ev_err", this);
            ev_adr0 = fw_input  #(bit [29:0])::create("ev_adr0", this);
            ev_adr1 = fw_input  #(bit [29:0])::create("ev_adr1", this);
            ev_sz   = fw_input  #(bit [11:0])::create("ev_sz", this);
            ev_ld   = fw_input  #(bit)       ::create("ev_ld", this);
            ev_wb   = fw_input  #(bit)       ::create("ev_wb", this);
            ev_wnd  = fw_input  #(bit)       ::create("ev_wnd", this);
            ev_dw   = fw_input  #(bit [4:0]) ::create("ev_dw", this);
            ev_nxt  = fw_input  #(bit [27:0])::create("ev_nxt", this);
            c_ld    = fw_output #(bit)       ::create("c_ld", this);
            c_ptr   = fw_output #(bit [27:0])::create("c_ptr", this);
            c_st    = fw_output #(eng_start_t)::create("c_st", this);
            e_nd    = fw_output #(bit)       ::create("e_nd", this);
            req     = fw_input  #(bit [3:0]) ::create("req", this);
            nd      = fw_input  #(bit [3:0]) ::create("nd", this);
            rest    = fw_input  #(bit [3:0]) ::create("rest", this);
            ack     = fw_output #(bit [3:0]) ::create("ack", this);
        endfunction

        virtual function void comb();
            // arbiter (wb_dma_ch_sel.v): a channel is valid
            // while EN and not PAUSE, in hardware handshake mode (MODE)
            // only while its registered request is up and not acked: one
            // request moves one chunk. The highest
            // CSR[15:13] priority wins, and equal ones take turns: the
            // level's grant if it is valid, else the next valid one after it
            // (wb_dma_ch_arb.v, one round-robin per level; step moves it)
            bit [3:0] vld;
            bit [2:0] pmax = 3'h0;
            bit [1:0] k, g;
            bit [1:0] pick = 2'd0;
            bit [1:0] sc = e_ch.read();
            bit       found = 1'b0;
            eng_start_t s;
            rdat1.write(32'h0);
            for (int i = 0; i < 4; i++) begin
                vld[i] = ch_csr[i][0] && !csr_r[0] && !ch_hold[i]
                         && (!ch_csr[i][5] || (req_r[i] && !ack_r[i]));
                if (vld[i] && ch_r2[i] > pmax) pmax = ch_r2[i];
            end
            g = rr_g[pmax];
            for (int j = 0; j < 4; j++) begin
                k = g + j[1:0];
                if (!found && vld[k] && ch_r2[k] == pmax) begin
                    pick = k;
                    found = 1'b1;
                end
            end
            go.write(found);
            c_ch.write(pick);
            c_adr0.write(ch_adr0[pick]);
            c_adr1.write(ch_adr1[pick]);
            c_am0.write(ch_am0[pick]);
            c_am1.write(ch_am1[pick]);
            c_sz.write(ch_tot_sz[pick]);
            // the reference counts chunks in 9 bits (wb_dma_de.v chunk_cnt)
            c_chk.write(ch_chk_sz[pick][8:0]);
            c_csr.write(ch_csr[pick]);
            c_ld.write(ch_csr[pick][7] && !ch_pv[pick]);
            c_ptr.write(ch_csr[pick][7] && !ch_pv[pick] ? ch_desc[pick]
                                                        : ch_desc_s[pick]);
            s.adr0 = ch_adr0[sc];
            s.adr1 = ch_adr1[sc];
            s.am0 = ch_am0[sc];
            s.am1 = ch_am1[sc];
            s.sz = ch_tot_sz[sc];
            s.chk = ch_chk_sz[sc][8:0];
            s.dst_sel = ch_csr[sc][1];
            s.src_sel = ch_csr[sc][2];
            s.inc_dst = ch_csr[sc][3];
            s.inc_src = ch_csr[sc][4];
            s.ld = ch_csr[sc][7] && !ch_pv[sc];
            s.ptr = ch_csr[sc][7] && !ch_pv[sc] ? ch_desc[sc] : ch_desc_s[sc];
            s.wrb = ch_csr[sc][7] && ch_csr[sc][8];
            c_st.write(s);
            e_nd.write(ndr_r[e_ch.read()]);
            e_ab.write(busy.read() && ch_stp[e_ch.read()]);
        endfunction

        virtual function void reset_state();
            csr_r = 8'h0;
            for (int l = 0; l < 8; l++) rr_g[l] = 2'd0;
            maska = 31'h0;
            maskb = 31'h0;
            req_r = 4'h0;
            ack_r = 4'h0;
            ndr_r = 4'h0;
            for (int i = 0; i < 4; i++) begin
                ch_chk_s[i] = 11'h0;
                ch_tot_s[i] = 12'h0;
                ch_adr0_s[i] = 30'h0;
                ch_adr1_s[i] = 30'h0;
                ch_csr[i] = 9'h0;
                ch_r2[i] = 3'h0;
                ch_rest_en[i] = 1'b0;
                ch_ie[i] = 3'h0;
                ch_int_src[i] = 3'h0;
                ch_done[i] = 1'b0;
                ch_err[i] = 1'b0;
                ch_chk_sz[i] = 11'h0;
                ch_sz_inf[i] = 1'b0;
                ch_tot_sz[i] = 12'h0;
                ch_adr0[i] = 30'h0;
                ch_adr1[i] = 30'h0;
                ch_am0[i] = 28'hfffffff;
                ch_am1[i] = 28'hfffffff;
                ch_desc[i] = 28'h0;
                ch_desc_s[i] = 28'h0;
                ch_pv[i] = 1'b0;
                ch_eol[i] = 1'b0;
                ch_stp[i] = 1'b0;
                ch_hold[i] = 1'b0;
            end
        endfunction

        virtual function void step();
            bit [7:0] a = adr.read();
            bit [31:0] d = wdat.read();
            bit [4:0] cs = a[7:3];
            bit [2:0] r = a[2:0];
            bit [1:0] c = cs[1:0] - 2'd1;
            bit hit = (cs != 5'd0) && (cs <= 5'd4);
            bit [1:0] ec;
            bit       blk;
            bit [4:0] dw;
            bit [3:0] ack_n = 4'h0;
            bit [3:0] rqv = req.read();
            bit [3:0] ndv = nd.read();
            bit [3:0] rsv = rest.read();
            // channel interrupt (wb_dma_ch_rf.v): a source that is enabled.
            // The sources are set by engine events (done, err, chunk done),
            // which come with the engine in B3; until then they stay 0.
            bit [3:0] ch_int;
            bit [3:0] av;
            bit [1:0] g, k;
            bit       mv, fnd;
            for (int i = 0; i < 4; i++)
                ch_int[i] = (ch_int_src[i] & ch_ie[i]) != 3'h0;
            // round-robin per priority level (wb_dma_ch_arb.v): a level's
            // grant moves to the next valid channel of that level after it
            // when its channel is not valid, or at any chunk end (next_ch
            // advances every level, not only the engine's)
            for (int i = 0; i < 4; i++)
                av[i] = ch_csr[i][0] && !csr_r[0] && !ch_hold[i]
                        && (!ch_csr[i][5] || (req_r[i] && !ack_r[i]));
            for (int l = 0; l < 8; l++) begin
                g = rr_g[l];
                mv = (ev_v.read() && ev_last.read())
                     || !(av[g] && ch_r2[g] == l[2:0]);
                fnd = 1'b0;
                for (int j = 1; j < 4; j++) begin
                    k = g + j[1:0];
                    if (mv && !fnd && av[k] && ch_r2[k] == l[2:0]) begin
                        rr_g[l] = k;
                        fnd = 1'b1;
                    end
                end
            end
            // inta_o/intb_o are registered from the masked sources (wb_dma_rf.v)
            // (`!= 0`, not `|x`: FW-E-PROC "Unsupported unary operator: BitwiseOr")
            inta.write((maska[3:0] & ch_int) != 4'h0);
            intb.write((maskb[3:0] & ch_int) != 4'h0);
            // (no `case`: FW-E-PROC "Unsupported statement kind: Case")
            // CSR reads PAUSED: PAUSE is set and the engine has stopped,
            // which it does only at a chunk end (wb_dma_de.v state PAUSE)
            if (a == 8'h0)      rdat.write({31'h0, csr_r[0] && !busy.read()});
            else if (a == 8'h1) rdat.write({1'b0, maska});
            else if (a == 8'h2) rdat.write({1'b0, maskb});
            else if (a == 8'h3) rdat.write({28'h0, maska[3:0] & ch_int});
            else if (a == 8'h4) rdat.write({28'h0, maskb[3:0] & ch_int});
            else if (hit) begin
                if (r == 3'd0)
                    rdat.write({9'h0, ch_int_src[c], ch_ie[c], ch_rest_en[c],
                                ch_r2[c], ch_err[c], ch_done[c],
                                busy.read() && c == e_ch.read(), 1'b0,
                                ch_csr[c]});
                else if (r == 3'd1)
                    rdat.write({5'h0, ch_chk_sz[c], ch_sz_inf[c], 3'h0,
                                ch_tot_sz[c]});
                else if (r == 3'd2) rdat.write({ch_adr0[c], 2'b0});
                else if (r == 3'd3) rdat.write({ch_am0[c], 4'h0});
                else if (r == 3'd4) rdat.write({ch_adr1[c], 2'b0});
                else if (r == 3'd5) rdat.write({ch_am1[c], 4'h0});
                else if (r == 3'd6) rdat.write({ch_desc[c], 3'h0, ch_pv[c]});
                else                rdat.write(32'h0);
            end
            else                rdat.write(32'h0);
            // engine chunk events (wb_dma_ch_rf.v *_dewe, chunk_done_we,
            // ch_done_we, ch_err_we): write back the counters at each
            // chunk end (ev_last) and pass the turn on; a chunk sets the
            // chunk-done source; the block end (ev_done) clears EN and sets
            // DONE and its source; an error (bus err or STOP) sets ERR and
            // its source and holds the channel with EN set. Register writes below win, as
            // in the reference.
            // Handshake (wb_dma_ch_sel.v): a handshake channel's chunk end
            // acks its request (ack pulses the clock after); nd raised
            // with req (ndr_r) ends the block at that chunk end. With ARS
            // (no USE_ED) the block end reloads the channel from the
            // shadows and leaves it enabled (wb_dma_ch_rf.v ch_rl).
            // A descriptor load (wb_dma_de.v LD_DESC1..5, ch_rf *_dewe and
            // ptr_set) writes TXSZ, ADR0/1, CSR[4:1] and EOL, moves the
            // pointer on and marks it valid; with REST_EN it also fills
            // the shadows.
            ec = e_ch.read();
            if (ev_v.read() && ev_ld.read()) begin
                dw = ev_dw.read();
                ch_adr0[ec] = ev_adr0.read();
                ch_adr1[ec] = ev_adr1.read();
                ch_tot_sz[ec] = ev_sz.read();
                ch_csr[ec][4:1] = dw[3:0];
                ch_eol[ec] = dw[4];
                ch_desc_s[ec] = ch_desc[ec];
                ch_desc[ec] = ev_nxt.read();
                ch_pv[ec] = 1'b1;
                if (ch_rest_en[ec]) begin
                    ch_adr0_s[ec] = ev_adr0.read();
                    ch_adr1_s[ec] = ev_adr1.read();
                    ch_tot_s[ec] = ev_sz.read();
                end
            end
            // With USE_ED the block end (or nd) drops the pointer's valid
            // bit (ptr_inv) and ends the channel only in an EOL descriptor.
            if (ev_v.read() && ev_last.read()) begin
                ch_adr0[ec] = ev_adr0.read();
                ch_adr1[ec] = ev_adr1.read();
                ch_tot_sz[ec] = ev_sz.read();
                if (ev_last.read() && ch_csr[ec][5]) ack_n[ec] = 1'b1;
                blk = ev_done.read() || (ev_last.read()
                      && (ev_wb.read() ? ev_wnd.read() : ndr_r[ec]));
                if (ev_err.read()) begin
                    ch_hold[ec] = 1'b1;
                    ch_stp[ec] = 1'b0;
                    ch_err[ec] = 1'b1;
                    ch_int_src[ec][0] = 1'b1;
                end
                else begin
                    ch_int_src[ec][2] = 1'b1;
                    if (blk && ch_csr[ec][6] && !ch_csr[ec][7]) begin
                        ch_adr0[ec] = ch_adr0_s[ec];
                        ch_adr1[ec] = ch_adr1_s[ec];
                        ch_chk_sz[ec] = ch_chk_s[ec];
                        ch_tot_sz[ec] = ch_tot_s[ec];
                    end
                    else if (blk && (!ch_csr[ec][7] || ch_eol[ec])) begin
                        ch_csr[ec][0] = 1'b0;
                        ch_done[ec] = 1'b1;
                        ch_int_src[ec][1] = 1'b1;
                        ch_eol[ec] = 1'b0;
                        ch_stp[ec] = 1'b0;
                    end
                    if (blk) ch_pv[ec] = 1'b0;
                end
            end
            // nd without req ends a channel at once (ndnr -> ch_done_we:
            // without USE_ED if not ARS, with it in an EOL descriptor) and
            // drops its pointer's valid bit (ptr_inv); rest with REST_EN reloads it from the
            // shadows (ch_rl). Both a clock before the reference, which
            // registers them first.
            for (int i = 0; i < 4; i++) begin
                if (ndv[i] && !rqv[i] && ch_csr[i][0]
                    && (ch_csr[i][7] ? ch_eol[i] : !ch_csr[i][6])) begin
                    ch_csr[i][0] = 1'b0;
                    ch_done[i] = 1'b1;
                    ch_int_src[i][1] = 1'b1;
                    ch_eol[i] = 1'b0;
                end
                if (ndv[i] && !rqv[i]) ch_pv[i] = 1'b0;
                if (rsv[i] && ch_rest_en[i]) begin
                    ch_pv[i] = 1'b1;
                    ch_adr0[i] = ch_adr0_s[i];
                    ch_adr1[i] = ch_adr1_s[i];
                    ch_chk_sz[i] = ch_chk_s[i];
                    ch_tot_sz[i] = ch_tot_s[i];
                end
            end
            if (we.read()) begin
                if (a == 8'h0) csr_r = d[7:0];
                if (a == 8'h1) maska = d[30:0];
                if (a == 8'h2) maskb = d[30:0];
                if (hit) begin
                    if (r == 3'd0) begin
                        ch_csr[c] = d[8:0];
                        ch_done[c] = !d[0];
                        ch_r2[c] = d[15:13];
                        ch_rest_en[c] = d[16];
                        ch_ie[c] = d[19:17];
                        // STOP aborts only the channel the engine is running
                        ch_stp[c] = d[9] && d[0] && busy.read() && e_ch.read() == c;
                        if (!d[0]) ch_hold[c] = 1'b0;
                    end
                    if (r == 3'd1) begin
                        ch_chk_sz[c] = d[26:16];
                        ch_sz_inf[c] = d[15];
                        ch_tot_sz[c] = d[11:0];
                        ch_chk_s[c] = d[26:16];
                        ch_tot_s[c] = d[11:0];
                    end
                    if (r == 3'd2) begin
                        ch_adr0[c] = d[31:2];
                        ch_adr0_s[c] = d[31:2];
                    end
                    if (r == 3'd3) ch_am0[c] = d[31:4];
                    if (r == 3'd4) begin
                        ch_adr1[c] = d[31:2];
                        ch_adr1_s[c] = d[31:2];
                    end
                    if (r == 3'd5) ch_am1[c] = d[31:4];
                    if (r == 3'd6) ch_desc[c] = d[31:4];
                end
            end
            // reading a channel CSR clears its ERR and interrupt sources
            if (re.read() && hit && r == 3'd0) begin
                ch_err[c] = 1'b0;
                ch_int_src[c] = 3'h0;
            end
            // registered handshake inputs (req_r without the acked clock)
            for (int i = 0; i < 4; i++) begin
                req_r[i] = rqv[i] && !ack_r[i];
                ndr_r[i] = ndv[i] && rqv[i];
            end
            ack_r = ack_n;
            ack.write(ack_n);
        endfunction
    endclass

    // One word's progress
    // (run() -> sync side -> regs_c): the counters to write back at a
    // chunk end; done when the block (or an error) ends it.
    typedef struct packed {
        bit [29:0] adr0, adr1;
        bit [11:0] sz;
        bit        last, done, err;   // chunk end; block end; bus error
        bit        ld;                // descriptor loaded (adr0/adr1/sz from it)
        bit [4:0]  dw;                // its word0[20:16]
        bit [27:0] nxt;               // its next pointer [31:4]
        bit        wq;                // chunk end that waits for nd (wrb)
        bit        fin;               // the write-back is over
        bit        ab;                // overlap: a write err, rd to abort
    } eng_ev_t;

    // The DMA engine (hw-architecture.md "Engine inside", ENG_MODE=single):
    // run() reads a word through m0 (WB0, wbm0) or m1 (WB1, wbm1) as
    // SRC_SEL says, writes it as DST_SEL says, steps the addresses
    // (INC_SRC/INC_DST, wrapping inside the address masks as wb_dma_de.v
    // adr*_cnt_next) and reports each chunk end. The sync side (step)
    // starts the channel regs_c picks (c_ch) when it raises go, and passes
    // each chunk's progress on as a one-clock ev_* pulse; after it waits a
    // clock so that regs_c's EN clear and turn are seen before the next
    // start (the arbiter picks again per chunk). A start with ld first
    // reads the descriptor (4 words on m0) and reports it as an ld event.
    // With WRB a chunk end asks the sync side for nd (nds); if it is up
    // run() writes the size left to the descriptor's word0 before it
    // reports fin; the chunk end is reported at fin, so the channel is held
    // until that write is acked (the proposed fix for D23).
    class eng_c extends fw_component implements fw_run_if, fw_step_if,
                                               fw_reset_state_if;
        `fw_component_utils(eng_c)
        fw_port #(wb_api_t) m0, m1;
        fw_input  #(bit)        go;
        fw_input  #(eng_start_t) c_st;
        fw_input  #(bit [1:0])  c_ch;
        fw_input  #(bit)        e_nd;
        fw_output #(bit)        busy;
        fw_output #(bit [1:0])  ch;     // the running channel
        fw_output #(bit)        ev_v, ev_last, ev_done, ev_err;
        fw_output #(bit [29:0]) ev_adr0, ev_adr1;
        fw_output #(bit [11:0]) ev_sz;
        fw_output #(bit)        ev_ld;
        fw_output #(bit [4:0])  ev_dw;
        fw_output #(bit [27:0]) ev_nxt;
        fw_output #(bit)        ev_wb, ev_wnd;
        fw_from_sync_held #(eng_start_t) starts;  // run() reads it in place
        fw_to_sync   #(eng_ev_t)    evs;
        fw_from_sync #(bit)         nds;
        // 0 idle, 1 running, 2 done (one clock), 3 size write-back: the
        // chunk end is reported (DONE, interrupt, ack) only once the write
        // is acked, so a done channel has no bus access left (the reference
        // reports it before the write; under waits a test that counts acks
        // at the interrupt then misses the write's ack)
        bit [1:0] st;
        bit       wnd;  // nd at the chunk end, held over the write-back
        bit       ndp;  // wnd not given yet (nds has no room)
        bit [1:0] cur;  // channel taken at the start
        bit       sg;   // its settings not given yet (c_st follows ch)

        virtual function void build();
            m0 = fw_port #(wb_api_t)::create("m0", this);
            m1 = fw_port #(wb_api_t)::create("m1", this);
            go      = fw_input  #(bit)       ::create("go", this);
            c_st    = fw_input  #(eng_start_t)::create("c_st", this);
            c_ch    = fw_input  #(bit [1:0]) ::create("c_ch", this);
            e_nd    = fw_input  #(bit)       ::create("e_nd", this);
            busy    = fw_output #(bit)       ::create("busy", this);
            ch      = fw_output #(bit [1:0]) ::create("ch", this);
            ev_v    = fw_output #(bit)       ::create("ev_v", this);
            ev_last = fw_output #(bit)       ::create("ev_last", this);
            ev_done = fw_output #(bit)       ::create("ev_done", this);
            ev_err  = fw_output #(bit)       ::create("ev_err", this);
            ev_adr0 = fw_output #(bit [29:0])::create("ev_adr0", this);
            ev_adr1 = fw_output #(bit [29:0])::create("ev_adr1", this);
            ev_sz   = fw_output #(bit [11:0])::create("ev_sz", this);
            ev_ld   = fw_output #(bit)       ::create("ev_ld", this);
            ev_wb   = fw_output #(bit)       ::create("ev_wb", this);
            ev_wnd  = fw_output #(bit)       ::create("ev_wnd", this);
            ev_dw   = fw_output #(bit [4:0]) ::create("ev_dw", this);
            ev_nxt  = fw_output #(bit [27:0])::create("ev_nxt", this);
            starts  = fw_from_sync_held #(eng_start_t)::create("starts", this);
            evs     = fw_to_sync   #(eng_ev_t)   ::create("evs", this);
            nds     = fw_from_sync #(bit)        ::create("nds", this);
        endfunction

        virtual function void reset_state();
            st = 2'd0;
            cur = 2'd0;
            sg = 1'b0;
            wnd = 1'b0;
            ndp = 1'b0;
        endfunction

        virtual function void step();
            eng_ev_t e;
            bit v = 1'b0;
            // (no `'0`: FW-E-PROC "UnbasedUnsizedIntegerLiteral")
            e.adr0 = 30'h0;
            e.adr1 = 30'h0;
            e.sz = 12'h0;
            e.last = 1'b0;
            e.done = 1'b0;
            e.err = 1'b0;
            e.ld = 1'b0;
            e.dw = 5'h0;
            e.nxt = 28'h0;
            e.wq = 1'b0;
            e.fin = 1'b0;
            e.ab = 1'b0;
            if (st == 2'd2) st = 2'd0;
            else if (st == 2'd1 || st == 2'd3) begin
                // a give fails while the crossing has no room: kept and
                // given again (the lowering may make room only while a get
                // waits, S2 rule 1)
                if (sg) begin
                    // held: regs_c keeps the channel's settings on c_st
                    // while busy (muxed by ch, so not by the arbiter's pick)
                    if (starts.give(c_st.read())) sg = 1'b0;
                end
                else if (ndp) begin
                    if (nds.give(wnd)) ndp = 1'b0;
                end
                else if (evs.valid()) begin
                    void'(evs.take(e));
                    v = !e.wq;
                    if (e.wq) begin
                        wnd = e_nd.read();
                        ndp = 1'b1;
                        if (nds.give(wnd)) ndp = 1'b0;
                        st = 2'd3;
                    end
                    else if (e.last) st = 2'd2;
                end
            end
            else if (go.read()) begin
                cur = c_ch.read();
                sg = 1'b1;
                st = 2'd1;
            end
            busy.write(st == 2'd1 || st == 2'd3);
            ch.write(cur);
            ev_v.write(v);
            ev_last.write(e.last);
            ev_done.write(e.done);
            ev_err.write(e.err);
            ev_adr0.write(e.adr0);
            ev_adr1.write(e.adr1);
            ev_sz.write(e.sz);
            ev_ld.write(e.ld);
            ev_dw.write(e.dw);
            ev_nxt.write(e.nxt);
            ev_wb.write(e.fin);
            ev_wnd.write(wnd);
        endfunction

        virtual task run();
            wb_api_t i0 = m0.get_if();
            wb_api_t i1 = m1.get_if();
            eng_start_t s;
            eng_ev_t e;
            bit [31:0] d;
            bit [31:0] x;
            bit        er;
            bit        rer;   // the read ended in err
            bit        n;
            bit [8:0]  cnt;   // words left in the chunk (wb_dma_de.v chunk_cnt)
            // the descriptor overrides these four; s is a view of regs_c's
            // settings (held crossing), only read, until done()
            bit        inc_src, inc_dst, src_sel, dst_sel;
            // one word per pass; a new start is taken after a chunk end
            // (a nested `while` fails to lower: "a loop that never waits")
            e.last = 1'b1;
            e.wq = 1'b0;
            e.fin = 1'b0;
            e.ab = 1'b0;
            forever begin
                if (e.last) begin
                    starts.get(s);
                    e.adr0 = s.adr0;
                    e.adr1 = s.adr1;
                    e.sz = s.sz;
                    cnt = s.chk;
                    inc_src = s.inc_src;
                    inc_dst = s.inc_dst;
                    src_sel = s.src_sel;
                    dst_sel = s.dst_sel;
                    e.ld = 1'b0;
                    if (s.ld) begin
                        // descriptor: word0 {EOL, CSR[4:1], TXSZ}, ADR0,
                        // ADR1, next (wb_dma_de.v LD_DESC1..4, all on m0)
                        i0.access({s.ptr, 4'h0}, 32'h0, 4'hf, 1'b0, d, er);
                        i0.access({s.ptr, 4'h4}, 32'h0, 4'hf, 1'b0, x, er);
                        e.adr0 = x[31:2];
                        i0.access({s.ptr, 4'h8}, 32'h0, 4'hf, 1'b0, x, er);
                        e.adr1 = x[31:2];
                        i0.access({s.ptr, 4'hc}, 32'h0, 4'hf, 1'b0, x, er);
                        e.nxt = x[31:4];
                        e.sz = d[11:0];
                        e.dw = d[20:16];
                        inc_src = d[19];
                        inc_dst = d[18];
                        src_sel = d[17];
                        dst_sel = d[16];
                        e.ld = 1'b1;
                        e.last = 1'b0;
                        e.done = 1'b0;
                        e.err = 1'b0;
                        e.wq = 1'b0;
                        e.fin = 1'b0;
                        evs.put(e);
                        e.ld = 1'b0;
                    end
                end
                if (src_sel) i1.access({e.adr0, 2'b0}, 32'h0, 4'hf, 1'b0, d, er);
                else           i0.access({e.adr0, 2'b0}, 32'h0, 4'hf, 1'b0, d, er);
                rer = er;
                if (!er) begin
                    if (dst_sel) i1.access({e.adr1, 2'b0}, d, 4'hf, 1'b1, x, er);
                    else           i0.access({e.adr1, 2'b0}, d, 4'hf, 1'b1, x, er);
                end
                // after an err ADR0 counts the reads acked, ADR1 the writes
                // acked, TXSZ the words started (D26)
                if (inc_src && !rer)
                    e.adr0 = ((e.adr0 + 30'd1) & {s.am0, 2'b11})
                             | (e.adr0 & ~{s.am0, 2'b11});
                if (inc_dst && !er)
                    e.adr1 = ((e.adr1 + 30'd1) & {s.am1, 2'b11})
                             | (e.adr1 & ~{s.am1, 2'b11});
                e.sz = e.sz - 12'd1;
                cnt = cnt - 9'd1;
                e.err = er;
                e.done = er || (e.sz == 12'h0);
                e.last = e.done || (s.chk != 9'h0 && cnt == 9'h0);
                e.wq = e.last && s.wrb;
                if (e.last) evs.put(e);
                if (e.wq) begin
                    nds.get(n);
                    if (n) i0.access({s.ptr, 4'h0}, {20'h0, e.sz}, 4'hf, 1'b1, x, er);
                    e.wq = 1'b0;
                    e.fin = 1'b1;
                    evs.put(e);
                    e.fin = 1'b0;
                end
                if (e.last) starts.done();  // the channel's settings may change
            end
        endtask
    endclass

    // ENG_MODE=overlap (hw-architecture.md "three processes"): rd_c reads
    // ahead into a buffer of DEPTH (BUF_DEPTH, 1-16) words while wr_c writes. One entry of
    // the buffer: a word read, or one word of a loaded descriptor (ld; li
    // 0..3 = word0, ADR0, ADR1, next). wr_c keeps its own counters and
    // the command's settings come through its held start (wst).
    typedef struct packed {
        bit [31:0] d;
        bit        err, last, ld;
        bit [1:0]  li;
    } ov_ent_t;

    // Reader: per start (given by wr_c's control through strt/sdat), the
    // descriptor fetch (m0), then one read per word of the chunk (O3: no
    // read past it) on m0/m1, each pushed to wr_c's buffer. step() passes
    // the start on and moves entries to wr_c by credits (one per free
    // buffer word; pop gives one back).
    class rd_c #(int DEPTH = 4) extends fw_component implements fw_run_if,
                                              fw_step_if, fw_reset_state_if;
        typedef rd_c #(DEPTH) this_t;
        `fw_component_param_utils(rd_c)
        fw_port #(wb_api_t) m0, m1;
        fw_input  #(bit)         strt;
        fw_input  #(eng_start_t) sdat;
        fw_input  #(bit)         pop;
        fw_output #(bit)         push;
        fw_output #(ov_ent_t)    pdat;
        fw_from_sync_held #(eng_start_t) starts;  // wr_c's sr, read in place
        fw_to_sync   #(ov_ent_t)    ents;
        bit         spv;  // sdat not given to run() yet
        bit [4:0]   cr;
        ov_ent_t    px;   // the entry pushed

        virtual function void build();
            m0 = fw_port #(wb_api_t)::create("m0", this);
            m1 = fw_port #(wb_api_t)::create("m1", this);
            strt = fw_input  #(bit)        ::create("strt", this);
            sdat = fw_input  #(eng_start_t)::create("sdat", this);
            pop  = fw_input  #(bit)        ::create("pop", this);
            push = fw_output #(bit)        ::create("push", this);
            pdat = fw_output #(ov_ent_t)   ::create("pdat", this);
            starts = fw_from_sync_held #(eng_start_t)::create("starts", this);
            ents   = fw_to_sync   #(ov_ent_t)   ::create("ents", this);
        endfunction

        virtual function void reset_state();
            spv = 1'b0;
            cr = 5'(DEPTH);
        endfunction

        virtual function void step();
            ov_ent_t x;
            bit pv = 1'b0;
            // held: wr_c keeps sr on sdat until its next go, which comes
            // after this chunk's last entry (and so after run()'s done())
            if (strt.read()) spv = 1'b1;
            if (spv) begin
                if (starts.give(sdat.read())) spv = 1'b0;
            end
            if (pop.read()) cr = cr + 5'd1;
            if (cr != 5'd0 && ents.valid()) begin
                void'(ents.take(x));
                px = x;
                cr = cr - 5'd1;
                pv = 1'b1;
            end
            push.write(pv);
            pdat.write(px);
        endfunction

        virtual task run();
            wb_api_t i0 = m0.get_if();
            wb_api_t i1 = m1.get_if();
            eng_start_t s;
            ov_ent_t t;
            bit [31:0] d;
            bit [31:0] x;
            bit        er;
            bit [29:0] a0;
            bit [11:0] sz;
            bit [8:0]  cnt;
            bit        inc_src, src_sel;  // the descriptor overrides these
            t.last = 1'b1;
            forever begin
                if (t.last) begin
                    starts.get(s);
                    a0 = s.adr0;
                    sz = s.sz;
                    cnt = s.chk;
                    inc_src = s.inc_src;
                    src_sel = s.src_sel;
                    if (s.ld) begin
                        // as eng_c.run: word0, ADR0, ADR1, next on m0,
                        // each passed on raw to wr_c
                        t.err = 1'b0;
                        t.last = 1'b0;
                        t.ld = 1'b1;
                        i0.access({s.ptr, 4'h0}, 32'h0, 4'hf, 1'b0, d, er);
                        t.d = d;
                        t.li = 2'd0;
                        ents.put(t);
                        i0.access({s.ptr, 4'h4}, 32'h0, 4'hf, 1'b0, x, er);
                        a0 = x[31:2];
                        t.d = x;
                        t.li = 2'd1;
                        ents.put(t);
                        i0.access({s.ptr, 4'h8}, 32'h0, 4'hf, 1'b0, x, er);
                        t.d = x;
                        t.li = 2'd2;
                        ents.put(t);
                        i0.access({s.ptr, 4'hc}, 32'h0, 4'hf, 1'b0, x, er);
                        t.d = x;
                        t.li = 2'd3;
                        ents.put(t);
                        sz = d[11:0];
                        inc_src = d[19];
                        src_sel = d[17];
                    end
                end
                if (src_sel) i1.access({a0, 2'b0}, 32'h0, 4'hf, 1'b0, d, er);
                else           i0.access({a0, 2'b0}, 32'h0, 4'hf, 1'b0, d, er);
                // D26: ADR0 steps on a good read
                if (inc_src && !er)
                    a0 = ((a0 + 30'd1) & {s.am0, 2'b11}) | (a0 & ~{s.am0, 2'b11});
                sz = sz - 12'd1;
                cnt = cnt - 9'd1;
                t.d = d;
                t.err = er;
                t.last = er || (sz == 12'h0) || (s.chk != 9'h0 && cnt == 9'h0);
                t.ld = 1'b0;
                t.li = 2'd0;
                ents.put(t);
                if (t.last) starts.done();  // sr may change (wr_c's next go)
            end
        endtask
    endclass

    // Writer and control. step(): eng_c.step's control (start, events,
    // nd for the write-back), the start handed to rd_c (strt/sdat) instead
    // of a crossing, and the buffer: entries pushed by rd_c, given to run()
    // in order (pop returns rd_c's credit). run(): writes each entry and
    // reports the chunk end as eng_c.run. A write err before the chunk's
    // last entry raises ab (ab event; arb_c ORs it into the STOP abort) so
    // rd_c's next access ends in err and it ends the chunk; the entries up
    // to that last one are dropped, then the err is reported.
    class wr_c #(int DEPTH = 4) extends fw_component implements fw_run_if,
                                              fw_step_if, fw_reset_state_if;
        typedef wr_c #(DEPTH) this_t;
        `fw_component_param_utils(wr_c)
        fw_port #(wb_api_t) m0, m1;
        fw_input  #(bit)        go;
        fw_input  #(bit [29:0]) c_adr0, c_adr1;
        fw_input  #(bit [27:0]) c_am0, c_am1;
        fw_input  #(bit [11:0]) c_sz;
        fw_input  #(bit [8:0])  c_chk;
        fw_input  #(bit [8:0])  c_csr;
        fw_input  #(bit [1:0])  c_ch;
        fw_input  #(bit)        c_ld;
        fw_input  #(bit [27:0]) c_ptr;
        fw_input  #(bit)        e_nd;
        fw_input  #(bit)        push;
        fw_input  #(ov_ent_t)   pdat;
        fw_output #(bit)        pop;
        fw_output #(bit)        strt;
        fw_output #(eng_start_t) sdat;
        fw_output #(bit)        ab;
        fw_output #(bit)        busy;
        fw_output #(bit [1:0])  ch;
        fw_output #(bit)        ev_v, ev_last, ev_done, ev_err;
        fw_output #(bit [29:0]) ev_adr0, ev_adr1;
        fw_output #(bit [11:0]) ev_sz;
        fw_output #(bit)        ev_ld;
        fw_output #(bit [4:0])  ev_dw;
        fw_output #(bit [27:0]) ev_nxt;
        fw_output #(bit)        ev_wb, ev_wnd;
        fw_from_sync #(ov_ent_t) ents;
        fw_to_sync   #(eng_ev_t) evs;
        fw_from_sync #(bit)      nds;
        fw_from_sync_held #(eng_start_t) wst;  // sr to run(), read in place
        bit [1:0] st;   // as eng_c.st
        bit       wnd;
        bit       ndp;  // wnd not given yet (as eng_c.ndp)
        bit [1:0] cur;
        eng_start_t sr; // the start handed to rd_c (and run(), held)
        bit       sg;   // sr not given to run() yet
        bit       wab;  // ab raised until the chunk's err event
        ov_ent_t  q[DEPTH];
        bit [3:0] rp, wp;
        bit [4:0] n;

        virtual function void build();
            m0 = fw_port #(wb_api_t)::create("m0", this);
            m1 = fw_port #(wb_api_t)::create("m1", this);
            go      = fw_input  #(bit)       ::create("go", this);
            c_adr0  = fw_input  #(bit [29:0])::create("c_adr0", this);
            c_adr1  = fw_input  #(bit [29:0])::create("c_adr1", this);
            c_am0   = fw_input  #(bit [27:0])::create("c_am0", this);
            c_am1   = fw_input  #(bit [27:0])::create("c_am1", this);
            c_sz    = fw_input  #(bit [11:0])::create("c_sz", this);
            c_chk   = fw_input  #(bit [8:0]) ::create("c_chk", this);
            c_csr   = fw_input  #(bit [8:0]) ::create("c_csr", this);
            c_ch    = fw_input  #(bit [1:0]) ::create("c_ch", this);
            c_ld    = fw_input  #(bit)       ::create("c_ld", this);
            c_ptr   = fw_input  #(bit [27:0])::create("c_ptr", this);
            e_nd    = fw_input  #(bit)       ::create("e_nd", this);
            push    = fw_input  #(bit)       ::create("push", this);
            pdat    = fw_input  #(ov_ent_t)  ::create("pdat", this);
            pop     = fw_output #(bit)       ::create("pop", this);
            strt    = fw_output #(bit)       ::create("strt", this);
            sdat    = fw_output #(eng_start_t)::create("sdat", this);
            ab      = fw_output #(bit)       ::create("ab", this);
            busy    = fw_output #(bit)       ::create("busy", this);
            ch      = fw_output #(bit [1:0]) ::create("ch", this);
            ev_v    = fw_output #(bit)       ::create("ev_v", this);
            ev_last = fw_output #(bit)       ::create("ev_last", this);
            ev_done = fw_output #(bit)       ::create("ev_done", this);
            ev_err  = fw_output #(bit)       ::create("ev_err", this);
            ev_adr0 = fw_output #(bit [29:0])::create("ev_adr0", this);
            ev_adr1 = fw_output #(bit [29:0])::create("ev_adr1", this);
            ev_sz   = fw_output #(bit [11:0])::create("ev_sz", this);
            ev_ld   = fw_output #(bit)       ::create("ev_ld", this);
            ev_wb   = fw_output #(bit)       ::create("ev_wb", this);
            ev_wnd  = fw_output #(bit)       ::create("ev_wnd", this);
            ev_dw   = fw_output #(bit [4:0]) ::create("ev_dw", this);
            ev_nxt  = fw_output #(bit [27:0])::create("ev_nxt", this);
            ents    = fw_from_sync #(ov_ent_t)::create("ents", this);
            evs     = fw_to_sync   #(eng_ev_t)::create("evs", this);
            nds     = fw_from_sync #(bit)     ::create("nds", this);
            wst     = fw_from_sync_held #(eng_start_t)::create("wst", this);
        endfunction

        virtual function void reset_state();
            st = 2'd0;
            cur = 2'd0;
            wnd = 1'b0;
            ndp = 1'b0;
            sg = 1'b0;
            wab = 1'b0;
            rp = 4'd0;
            wp = 4'd0;
            n = 5'd0;
        endfunction

        virtual function void step();
            eng_ev_t e;
            eng_start_t s;
            bit [8:0] c = c_csr.read();
            bit v = 1'b0;
            bit sv = 1'b0;
            bit pp = 1'b0;
            e.adr0 = 30'h0;
            e.adr1 = 30'h0;
            e.sz = 12'h0;
            e.last = 1'b0;
            e.done = 1'b0;
            e.err = 1'b0;
            e.ld = 1'b0;
            e.dw = 5'h0;
            e.nxt = 28'h0;
            e.wq = 1'b0;
            e.fin = 1'b0;
            e.ab = 1'b0;
            // the buffer: oldest entry to run(), then rd_c's push
            if (n != 5'd0 && ents.ready()) begin
                void'(ents.give(q[rp]));
                rp = (rp == 4'(DEPTH - 1)) ? 4'd0 : rp + 4'd1;
                n = n - 5'd1;
                pp = 1'b1;
            end
            if (push.read()) begin
                q[wp] = pdat.read();
                wp = (wp == 4'(DEPTH - 1)) ? 4'd0 : wp + 4'd1;
                n = n + 5'd1;
            end
            if (st == 2'd2) st = 2'd0;
            else if (st == 2'd1 || st == 2'd3) begin
                // held: sr stays until the next go (after this chunk's end)
                if (sg) begin
                    if (wst.give(sr)) sg = 1'b0;
                end
                else if (ndp) begin
                    if (nds.give(wnd)) ndp = 1'b0;
                end
                else if (evs.valid()) begin
                    void'(evs.take(e));
                    v = !e.wq && !e.ab;
                    if (e.ab) wab = 1'b1;
                    else if (e.wq) begin
                        wnd = e_nd.read();
                        ndp = 1'b1;
                        if (nds.give(wnd)) ndp = 1'b0;
                        st = 2'd3;
                    end
                    else if (e.last) begin
                        st = 2'd2;
                        wab = 1'b0;
                    end
                end
            end
            else if (go.read()) begin
                s.adr0 = c_adr0.read();
                s.adr1 = c_adr1.read();
                s.am0 = c_am0.read();
                s.am1 = c_am1.read();
                s.sz = c_sz.read();
                s.chk = c_chk.read();
                s.dst_sel = c[1];
                s.src_sel = c[2];
                s.inc_dst = c[3];
                s.inc_src = c[4];
                s.ld = c_ld.read();
                s.ptr = c_ptr.read();
                s.wrb = c[7] && c[8];
                sr = s;  // whole: a step may not write a field of a struct field
                sv = 1'b1;
                sg = 1'b1;
                cur = c_ch.read();
                st = 2'd1;
            end
            pop.write(pp);
            strt.write(sv);
            sdat.write(sr);
            ab.write(wab);
            busy.write(st == 2'd1 || st == 2'd3);
            ch.write(cur);
            ev_v.write(v);
            ev_last.write(e.last);
            ev_done.write(e.done);
            ev_err.write(e.err);
            ev_adr0.write(e.adr0);
            ev_adr1.write(e.adr1);
            ev_sz.write(e.sz);
            ev_ld.write(e.ld);
            ev_dw.write(e.dw);
            ev_nxt.write(e.nxt);
            ev_wb.write(e.fin);
            ev_wnd.write(wnd);
        endfunction

        virtual task run();
            wb_api_t i0 = m0.get_if();
            wb_api_t i1 = m1.get_if();
            ov_ent_t t;
            eng_ev_t e;
            eng_start_t s;
            bit [31:0] x;
            bit        er;
            bit        n;
            bit        drop;  // after a write err: entries to the chunk's last
            bit        nc;    // next entry starts a chunk
            // own counters, stepped as rd_c steps them (D26: on the read)
            bit [29:0] a0, a1;
            bit [11:0] sz;
            bit        inc_src, inc_dst, dst;  // the descriptor overrides these
            e.last = 1'b0;
            e.wq = 1'b0;
            e.fin = 1'b0;
            e.ab = 1'b0;
            drop = 1'b0;
            nc = 1'b1;
            forever begin
                if (nc) begin
                    wst.get(s);
                    a0 = s.adr0;
                    a1 = s.adr1;
                    sz = s.sz;
                    inc_src = s.inc_src;
                    inc_dst = s.inc_dst;
                    dst = s.dst_sel;
                    nc = 1'b0;
                end
                ents.get(t);
                if (t.ld) begin
                    // the descriptor, one word per entry (li)
                    if (t.li == 2'd0) begin
                        sz = t.d[11:0];
                        e.dw = t.d[20:16];
                        inc_src = t.d[19];
                        inc_dst = t.d[18];
                        dst = t.d[16];
                    end
                    if (t.li == 2'd1) a0 = t.d[31:2];
                    if (t.li == 2'd2) a1 = t.d[31:2];
                    if (t.li == 2'd3) begin
                        e.nxt = t.d[31:4];
                        e.adr0 = a0;
                        e.adr1 = a1;
                        e.sz = sz;
                        e.ld = 1'b1;
                        e.last = 1'b0;
                        e.done = 1'b0;
                        e.err = 1'b0;
                        evs.put(e);
                        e.ld = 1'b0;
                    end
                    else fw_clock_domain::tick(this);  // a loop must wait
                end
                else begin
                    if (!drop) begin
                        er = 1'b0;
                        if (!t.err) begin
                            if (dst) i1.access({a1, 2'b0}, t.d, 4'hf, 1'b1, x, er);
                            else     i0.access({a1, 2'b0}, t.d, 4'hf, 1'b1, x, er);
                        end
                        else fw_clock_domain::tick(this);  // no write: still a cycle (a loop must wait)
                        if (inc_src && !t.err)
                            a0 = ((a0 + 30'd1) & {s.am0, 2'b11}) | (a0 & ~{s.am0, 2'b11});
                        // ADR1 steps on a good write (not after a write
                        // err: the chunk ends there)
                        if (inc_dst && !t.err && !er)
                            a1 = ((a1 + 30'd1) & {s.am1, 2'b11}) | (a1 & ~{s.am1, 2'b11});
                        sz = sz - 12'd1;
                        e.adr0 = a0;
                        e.adr1 = a1;
                        e.sz = sz;
                        e.err = t.err || er;
                        e.done = t.err || er || (sz == 12'h0);
                        e.last = t.last || er;
                        if (er && !t.last) begin
                            e.ab = 1'b1;
                            evs.put(e);
                            e.ab = 1'b0;
                            drop = 1'b1;
                        end
                    end
                    else begin
                        if (t.last) drop = 1'b0;
                        fw_clock_domain::tick(this);
                    end
                    if (e.last && !drop) begin
                        e.wq = s.wrb;
                        evs.put(e);
                        if (e.wq) begin
                            nds.get(n);
                            if (n) i0.access({s.ptr, 4'h0}, {20'h0, e.sz}, 4'hf, 1'b1, x, er);
                            e.wq = 1'b0;
                            e.fin = 1'b1;
                            evs.put(e);
                            e.fin = 1'b0;
                        end
                        wst.done();  // sr may change (next go)
                        nc = 1'b1;
                    end
                end
            end
        endtask
    endclass

    // Two masters (r: rd_c's initiator, w: wr_c's) on one interface's
    // engine pins (wbs_c e_*): the one granted keeps the bus until its
    // access ends; else the writer first (it frees the buffer). ab: the
    // STOP abort (regs) or wr_c's write-err abort.
    class arb_c extends fw_component implements fw_comb_if, fw_step_if,
                                               fw_reset_state_if;
        `fw_component_utils(arb_c)
        fw_input  #(bit [31:0]) r_adr, r_dat_w, w_adr, w_dat_w;
        fw_input  #(bit [3:0])  r_sel, w_sel;
        fw_input  #(bit)        r_we, r_cyc, r_stb, w_we, w_cyc, w_stb;
        fw_output #(bit [31:0]) r_dat_r, w_dat_r;
        fw_output #(bit)        r_ack, r_err, w_ack, w_err;
        fw_output #(bit [31:0]) e_adr, e_dat_w;
        fw_output #(bit [3:0])  e_sel;
        fw_output #(bit)        e_we, e_cyc, e_stb;
        fw_input  #(bit [31:0]) e_dat_r;
        fw_input  #(bit)        e_ack, e_err;
        fw_input  #(bit)        ab_s, ab_w;
        fw_output #(bit)        ab;
        bit lk;     // the granted master's access is under way
        bit o;      // granted: 1 w, 0 r

        virtual function void build();
            r_adr   = fw_input  #(bit [31:0])::create("r_adr", this);
            r_dat_w = fw_input  #(bit [31:0])::create("r_dat_w", this);
            w_adr   = fw_input  #(bit [31:0])::create("w_adr", this);
            w_dat_w = fw_input  #(bit [31:0])::create("w_dat_w", this);
            r_sel   = fw_input  #(bit [3:0]) ::create("r_sel", this);
            w_sel   = fw_input  #(bit [3:0]) ::create("w_sel", this);
            r_we    = fw_input  #(bit)       ::create("r_we", this);
            r_cyc   = fw_input  #(bit)       ::create("r_cyc", this);
            r_stb   = fw_input  #(bit)       ::create("r_stb", this);
            w_we    = fw_input  #(bit)       ::create("w_we", this);
            w_cyc   = fw_input  #(bit)       ::create("w_cyc", this);
            w_stb   = fw_input  #(bit)       ::create("w_stb", this);
            r_dat_r = fw_output #(bit [31:0])::create("r_dat_r", this);
            w_dat_r = fw_output #(bit [31:0])::create("w_dat_r", this);
            r_ack   = fw_output #(bit)       ::create("r_ack", this);
            r_err   = fw_output #(bit)       ::create("r_err", this);
            w_ack   = fw_output #(bit)       ::create("w_ack", this);
            w_err   = fw_output #(bit)       ::create("w_err", this);
            e_adr   = fw_output #(bit [31:0])::create("e_adr", this);
            e_dat_w = fw_output #(bit [31:0])::create("e_dat_w", this);
            e_sel   = fw_output #(bit [3:0]) ::create("e_sel", this);
            e_we    = fw_output #(bit)       ::create("e_we", this);
            e_cyc   = fw_output #(bit)       ::create("e_cyc", this);
            e_stb   = fw_output #(bit)       ::create("e_stb", this);
            e_dat_r = fw_input  #(bit [31:0])::create("e_dat_r", this);
            e_ack   = fw_input  #(bit)       ::create("e_ack", this);
            e_err   = fw_input  #(bit)       ::create("e_err", this);
            ab_s    = fw_input  #(bit)       ::create("ab_s", this);
            ab_w    = fw_input  #(bit)       ::create("ab_w", this);
            ab      = fw_output #(bit)       ::create("ab", this);
        endfunction

        virtual function void reset_state();
            lk = 1'b0;
            o = 1'b0;
        endfunction

        virtual function void comb();
            bit g = lk ? o : w_cyc.read();
            e_adr.write(g ? w_adr.read() : r_adr.read());
            e_dat_w.write(g ? w_dat_w.read() : r_dat_w.read());
            e_sel.write(g ? w_sel.read() : r_sel.read());
            e_we.write(g ? w_we.read() : r_we.read());
            e_cyc.write(g ? w_cyc.read() : r_cyc.read());
            e_stb.write(g ? w_stb.read() : r_stb.read());
            r_dat_r.write(e_dat_r.read());
            w_dat_r.write(e_dat_r.read());
            r_ack.write(!g && e_ack.read());
            r_err.write(!g && e_err.read());
            w_ack.write(g && e_ack.read());
            w_err.write(g && e_err.read());
            ab.write(ab_s.read() || ab_w.read());
        endfunction

        virtual function void step();
            bit g = lk ? o : w_cyc.read();
            lk = (g ? w_cyc.read() : r_cyc.read()) && !e_ack.read() && !e_err.read();
            o = g;
        endfunction
    endclass

    // The top: wb_dma_top's pins. As in the reference, wb<n>s_data_* are the
    // master's data pins and wb<n>m_data_* the slave's (wb_dma_wb_if.v); the
    // groups below follow the names, not that use. The parameters are in
    // src/fw/wb_dma_fw.v, the pin- and parameter-compatible shell.
    class wb_dma_top_c extends fw_component;
        `fw_component_utils(wb_dma_top_c)
        fw_clock_domain clk;
        fw_reset_domain rst;
        fw_input  #(bit) rst_i;

        // WB0 / WB1 slave pins
        fw_input  #(bit [31:0]) wb0s_data_i, wb0_addr_i, wb1s_data_i, wb1_addr_i;
        fw_input  #(bit [3:0])  wb0_sel_i, wb1_sel_i;
        fw_input  #(bit)        wb0_we_i, wb0_cyc_i, wb0_stb_i, wb1_we_i, wb1_cyc_i, wb1_stb_i;
        fw_output #(bit [31:0]) wb0s_data_o, wb1s_data_o;
        fw_output #(bit)        wb0_ack_o, wb0_err_o, wb0_rty_o, wb1_ack_o, wb1_err_o, wb1_rty_o;
        // WB0 / WB1 master pins
        fw_output #(bit [31:0]) wb0m_data_o, wb0_addr_o, wb1m_data_o, wb1_addr_o;
        fw_output #(bit)        inta_o, intb_o;
        fw_input  #(bit [3:0])  dma_req_i, dma_nd_i, dma_rest_i;
        fw_output #(bit [3:0])  dma_ack_o;
        fw_output #(bit [3:0])  wb0_sel_o, wb1_sel_o;
        fw_output #(bit)        wb0_we_o, wb0_cyc_o, wb0_stb_o, wb1_we_o, wb1_cyc_o, wb1_stb_o;
        fw_input  #(bit [31:0]) wb0m_data_i, wb1m_data_i;
        fw_input  #(bit)        wb0_ack_i, wb0_err_i, wb0_rty_i, wb1_ack_i, wb1_err_i, wb1_rty_i;

        wbs_c wbs0, wbs1;
        regs_c regs;
        wb_initiator_t wbm0, wbm1;
        eng_c eng;

        virtual function void build();
            super.build();
            clk = fw_clock_domain::create("clk", this, fw_clock_kind::root(10ns));
            rst = fw_reset_domain::create("rst", this,
                                          fw_reset_kind::root(fw_reset_kind::SYNC, clk));
            fw_clock_domain::set(this, clk);
            fw_reset_domain::set(this, rst);
            rst_i = fw_input #(bit)::create("rst_i", this);

            wb0s_data_i = fw_input  #(bit [31:0])::create("wb0s_data_i", this);
            wb0_addr_i  = fw_input  #(bit [31:0])::create("wb0_addr_i", this);
            wb0_sel_i   = fw_input  #(bit [3:0]) ::create("wb0_sel_i", this);
            wb0_we_i    = fw_input  #(bit)       ::create("wb0_we_i", this);
            wb0_cyc_i   = fw_input  #(bit)       ::create("wb0_cyc_i", this);
            wb0_stb_i   = fw_input  #(bit)       ::create("wb0_stb_i", this);
            wb0s_data_o = fw_output #(bit [31:0])::create("wb0s_data_o", this);
            wb0_ack_o   = fw_output #(bit)       ::create("wb0_ack_o", this);
            wb0_err_o   = fw_output #(bit)       ::create("wb0_err_o", this);
            wb0_rty_o   = fw_output #(bit)       ::create("wb0_rty_o", this);
            wb0m_data_o = fw_output #(bit [31:0])::create("wb0m_data_o", this);
            wb0_addr_o  = fw_output #(bit [31:0])::create("wb0_addr_o", this);
            wb0_sel_o   = fw_output #(bit [3:0]) ::create("wb0_sel_o", this);
            wb0_we_o    = fw_output #(bit)       ::create("wb0_we_o", this);
            wb0_cyc_o   = fw_output #(bit)       ::create("wb0_cyc_o", this);
            wb0_stb_o   = fw_output #(bit)       ::create("wb0_stb_o", this);
            wb0m_data_i = fw_input  #(bit [31:0])::create("wb0m_data_i", this);
            wb0_ack_i   = fw_input  #(bit)       ::create("wb0_ack_i", this);
            wb0_err_i   = fw_input  #(bit)       ::create("wb0_err_i", this);
            wb0_rty_i   = fw_input  #(bit)       ::create("wb0_rty_i", this);

            wb1s_data_i = fw_input  #(bit [31:0])::create("wb1s_data_i", this);
            wb1_addr_i  = fw_input  #(bit [31:0])::create("wb1_addr_i", this);
            wb1_sel_i   = fw_input  #(bit [3:0]) ::create("wb1_sel_i", this);
            wb1_we_i    = fw_input  #(bit)       ::create("wb1_we_i", this);
            wb1_cyc_i   = fw_input  #(bit)       ::create("wb1_cyc_i", this);
            wb1_stb_i   = fw_input  #(bit)       ::create("wb1_stb_i", this);
            wb1s_data_o = fw_output #(bit [31:0])::create("wb1s_data_o", this);
            wb1_ack_o   = fw_output #(bit)       ::create("wb1_ack_o", this);
            wb1_err_o   = fw_output #(bit)       ::create("wb1_err_o", this);
            wb1_rty_o   = fw_output #(bit)       ::create("wb1_rty_o", this);
            wb1m_data_o = fw_output #(bit [31:0])::create("wb1m_data_o", this);
            wb1_addr_o  = fw_output #(bit [31:0])::create("wb1_addr_o", this);
            wb1_sel_o   = fw_output #(bit [3:0]) ::create("wb1_sel_o", this);
            wb1_we_o    = fw_output #(bit)       ::create("wb1_we_o", this);
            wb1_cyc_o   = fw_output #(bit)       ::create("wb1_cyc_o", this);
            wb1_stb_o   = fw_output #(bit)       ::create("wb1_stb_o", this);
            wb1m_data_i = fw_input  #(bit [31:0])::create("wb1m_data_i", this);
            wb1_ack_i   = fw_input  #(bit)       ::create("wb1_ack_i", this);
            wb1_err_i   = fw_input  #(bit)       ::create("wb1_err_i", this);
            wb1_rty_i   = fw_input  #(bit)       ::create("wb1_rty_i", this);

            inta_o = fw_output #(bit)::create("inta_o", this);
            intb_o = fw_output #(bit)::create("intb_o", this);
            dma_req_i  = fw_input  #(bit [3:0])::create("dma_req_i", this);
            dma_nd_i   = fw_input  #(bit [3:0])::create("dma_nd_i", this);
            dma_rest_i = fw_input  #(bit [3:0])::create("dma_rest_i", this);
            dma_ack_o  = fw_output #(bit [3:0])::create("dma_ack_o", this);

            mk_wbs();
            regs = regs_c::create("regs", this);
            mk_eng();
        endfunction

        // The slave ports (PT_REG=0); wb_dma_top_fast_c: PT_REG=1
        virtual function void mk_wbs();
            wbs0 = wbs_c::create("wbs0", this);
            wbs1 = wbs_c::create("wbs1", this);
        endfunction

        // The engine (ENG_MODE=single); wb_dma_top_ov4_c: overlap
        virtual function void mk_eng();
            wbm0 = wb_initiator_t::create("wbm0", this);
            wbm1 = wb_initiator_t::create("wbm1", this);
            eng  = eng_c::create("eng", this);
        endfunction

        virtual function void connect();
            super.connect();
            rst.drive(rst_i);
            // wbs0: WB0 slave, passes through to the WB1 master
            wbs0.s_adr.connect(wb0_addr_i);
            wbs0.s_dat_w.connect(wb0m_data_i);
            wbs0.s_sel.connect(wb0_sel_i);
            wbs0.s_we.connect(wb0_we_i);
            wbs0.s_cyc.connect(wb0_cyc_i);
            wbs0.s_stb.connect(wb0_stb_i);
            wb0m_data_o.connect(wbs0.s_dat_r);
            wb0_ack_o.connect(wbs0.s_ack);
            wb0_err_o.connect(wbs0.s_err);
            wb0_rty_o.connect(wbs0.s_rty);
            wb1_addr_o.connect(wbs0.m_adr);
            wb1s_data_o.connect(wbs0.m_dat_w);
            wb1_sel_o.connect(wbs0.m_sel);
            wb1_we_o.connect(wbs0.m_we);
            wb1_cyc_o.connect(wbs0.m_cyc);
            wb1_stb_o.connect(wbs0.m_stb);
            wbs0.m_dat_r.connect(wb1s_data_i);
            wbs0.m_ack.connect(wb1_ack_i);
            wbs0.m_err.connect(wb1_err_i);
            wbs0.m_rty.connect(wb1_rty_i);
            // wbs1: WB1 slave, passes through to the WB0 master
            wbs1.s_adr.connect(wb1_addr_i);
            wbs1.s_dat_w.connect(wb1m_data_i);
            wbs1.s_sel.connect(wb1_sel_i);
            wbs1.s_we.connect(wb1_we_i);
            wbs1.s_cyc.connect(wb1_cyc_i);
            wbs1.s_stb.connect(wb1_stb_i);
            wb1m_data_o.connect(wbs1.s_dat_r);
            wb1_ack_o.connect(wbs1.s_ack);
            wb1_err_o.connect(wbs1.s_err);
            wb1_rty_o.connect(wbs1.s_rty);
            wb0_addr_o.connect(wbs1.m_adr);
            wb0s_data_o.connect(wbs1.m_dat_w);
            wb0_sel_o.connect(wbs1.m_sel);
            wb0_we_o.connect(wbs1.m_we);
            wb0_cyc_o.connect(wbs1.m_cyc);
            wb0_stb_o.connect(wbs1.m_stb);
            wbs1.m_dat_r.connect(wb0s_data_i);
            wbs1.m_ack.connect(wb0_ack_i);
            wbs1.m_err.connect(wb0_err_i);
            wbs1.m_rty.connect(wb0_rty_i);
            // registers: written and read from WB0; WB1 reads 0 (D18)
            regs.adr.connect(wbs0.rf_adr);
            regs.wdat.connect(wbs0.rf_wdat);
            regs.we.connect(wbs0.rf_we);
            regs.re.connect(wbs0.rf_re);
            wbs0.rf_rdat.connect(regs.rdat);
            wbs1.rf_rdat.connect(regs.rdat1);
            inta_o.connect(regs.inta);
            intb_o.connect(regs.intb);
            regs.req.connect(dma_req_i);
            regs.nd.connect(dma_nd_i);
            regs.rest.connect(dma_rest_i);
            dma_ack_o.connect(regs.ack);
            connect_eng();
        endfunction

        virtual function void connect_eng();
            // engine: wbm0 shares the WB0 master pins with wbs1's
            // pass-through, wbm1 the WB1 ones with wbs0's
            eng.m0.connect(wbm0.t);
            eng.go.connect(regs.go);
            eng.c_st.connect(regs.c_st);
            eng.c_ch.connect(regs.c_ch);
            eng.e_nd.connect(regs.e_nd);
            regs.e_ch.connect(eng.ch);
            regs.busy.connect(eng.busy);
            wbs0.e_ab.connect(regs.e_ab);
            wbs1.e_ab.connect(regs.e_ab);
            regs.ev_v.connect(eng.ev_v);
            regs.ev_last.connect(eng.ev_last);
            regs.ev_done.connect(eng.ev_done);
            regs.ev_err.connect(eng.ev_err);
            regs.ev_adr0.connect(eng.ev_adr0);
            regs.ev_adr1.connect(eng.ev_adr1);
            regs.ev_sz.connect(eng.ev_sz);
            regs.ev_ld.connect(eng.ev_ld);
            regs.ev_dw.connect(eng.ev_dw);
            regs.ev_nxt.connect(eng.ev_nxt);
            regs.ev_wb.connect(eng.ev_wb);
            regs.ev_wnd.connect(eng.ev_wnd);
            eng.m1.connect(wbm1.t);
            wbs1.e_adr.connect(wbm0.pins.adr);
            wbs1.e_dat_w.connect(wbm0.pins.dat_w);
            wbs1.e_sel.connect(wbm0.pins.sel);
            wbs1.e_we.connect(wbm0.pins.we);
            wbs1.e_cyc.connect(wbm0.pins.cyc);
            wbs1.e_stb.connect(wbm0.pins.stb);
            wbm0.pins.dat_r.connect(wbs1.e_dat_r);
            wbm0.pins.ack.connect(wbs1.e_ack);
            wbm0.pins.err.connect(wbs1.e_err);
            wbs0.e_adr.connect(wbm1.pins.adr);
            wbs0.e_dat_w.connect(wbm1.pins.dat_w);
            wbs0.e_sel.connect(wbm1.pins.sel);
            wbs0.e_we.connect(wbm1.pins.we);
            wbs0.e_cyc.connect(wbm1.pins.cyc);
            wbs0.e_stb.connect(wbm1.pins.stb);
            wbm1.pins.dat_r.connect(wbs0.e_dat_r);
            wbm1.pins.ack.connect(wbs0.e_ack);
            wbm1.pins.err.connect(wbs0.e_err);
        endfunction
    endclass

    // ENG_MODE=overlap with a buffer of DEPTH words (BUF_DEPTH). rd/wr each
    // have an initiator per interface; arb0 (WB0) and arb1 (WB1) share the
    // pins.
    class wb_dma_top_ov_c #(int DEPTH = 4) extends wb_dma_top_c;
        typedef wb_dma_top_ov_c #(DEPTH) this_t;
        `fw_component_param_utils(wb_dma_top_ov_c)
        wb_initiator_t wbm0r, wbm0w, wbm1r, wbm1w;
        rd_c #(DEPTH) rd;
        wr_c #(DEPTH) wr;
        arb_c arb0, arb1;

        virtual function void mk_eng();
            wbm0r = wb_initiator_t::create("wbm0r", this);
            wbm0w = wb_initiator_t::create("wbm0w", this);
            wbm1r = wb_initiator_t::create("wbm1r", this);
            wbm1w = wb_initiator_t::create("wbm1w", this);
            rd   = rd_c #(DEPTH)::create("rd", this);
            wr   = wr_c #(DEPTH)::create("wr", this);
            arb0 = arb_c::create("arb0", this);
            arb1 = arb_c::create("arb1", this);
        endfunction

        virtual function void connect_eng();
            rd.m0.connect(wbm0r.t);
            rd.m1.connect(wbm1r.t);
            wr.m0.connect(wbm0w.t);
            wr.m1.connect(wbm1w.t);
            rd.strt.connect(wr.strt);
            rd.sdat.connect(wr.sdat);
            rd.pop.connect(wr.pop);
            wr.push.connect(rd.push);
            wr.pdat.connect(rd.pdat);
            wr.go.connect(regs.go);
            wr.c_adr0.connect(regs.c_adr0);
            wr.c_adr1.connect(regs.c_adr1);
            wr.c_am0.connect(regs.c_am0);
            wr.c_am1.connect(regs.c_am1);
            wr.c_sz.connect(regs.c_sz);
            wr.c_chk.connect(regs.c_chk);
            wr.c_csr.connect(regs.c_csr);
            wr.c_ch.connect(regs.c_ch);
            wr.c_ld.connect(regs.c_ld);
            wr.c_ptr.connect(regs.c_ptr);
            wr.e_nd.connect(regs.e_nd);
            regs.e_ch.connect(wr.ch);
            regs.busy.connect(wr.busy);
            regs.ev_v.connect(wr.ev_v);
            regs.ev_last.connect(wr.ev_last);
            regs.ev_done.connect(wr.ev_done);
            regs.ev_err.connect(wr.ev_err);
            regs.ev_adr0.connect(wr.ev_adr0);
            regs.ev_adr1.connect(wr.ev_adr1);
            regs.ev_sz.connect(wr.ev_sz);
            regs.ev_ld.connect(wr.ev_ld);
            regs.ev_dw.connect(wr.ev_dw);
            regs.ev_nxt.connect(wr.ev_nxt);
            regs.ev_wb.connect(wr.ev_wb);
            regs.ev_wnd.connect(wr.ev_wnd);
            arb0.r_adr.connect(wbm0r.pins.adr);
            arb0.r_dat_w.connect(wbm0r.pins.dat_w);
            arb0.r_sel.connect(wbm0r.pins.sel);
            arb0.r_we.connect(wbm0r.pins.we);
            arb0.r_cyc.connect(wbm0r.pins.cyc);
            arb0.r_stb.connect(wbm0r.pins.stb);
            wbm0r.pins.dat_r.connect(arb0.r_dat_r);
            wbm0r.pins.ack.connect(arb0.r_ack);
            wbm0r.pins.err.connect(arb0.r_err);
            arb0.w_adr.connect(wbm0w.pins.adr);
            arb0.w_dat_w.connect(wbm0w.pins.dat_w);
            arb0.w_sel.connect(wbm0w.pins.sel);
            arb0.w_we.connect(wbm0w.pins.we);
            arb0.w_cyc.connect(wbm0w.pins.cyc);
            arb0.w_stb.connect(wbm0w.pins.stb);
            wbm0w.pins.dat_r.connect(arb0.w_dat_r);
            wbm0w.pins.ack.connect(arb0.w_ack);
            wbm0w.pins.err.connect(arb0.w_err);
            arb1.r_adr.connect(wbm1r.pins.adr);
            arb1.r_dat_w.connect(wbm1r.pins.dat_w);
            arb1.r_sel.connect(wbm1r.pins.sel);
            arb1.r_we.connect(wbm1r.pins.we);
            arb1.r_cyc.connect(wbm1r.pins.cyc);
            arb1.r_stb.connect(wbm1r.pins.stb);
            wbm1r.pins.dat_r.connect(arb1.r_dat_r);
            wbm1r.pins.ack.connect(arb1.r_ack);
            wbm1r.pins.err.connect(arb1.r_err);
            arb1.w_adr.connect(wbm1w.pins.adr);
            arb1.w_dat_w.connect(wbm1w.pins.dat_w);
            arb1.w_sel.connect(wbm1w.pins.sel);
            arb1.w_we.connect(wbm1w.pins.we);
            arb1.w_cyc.connect(wbm1w.pins.cyc);
            arb1.w_stb.connect(wbm1w.pins.stb);
            wbm1w.pins.dat_r.connect(arb1.w_dat_r);
            wbm1w.pins.ack.connect(arb1.w_ack);
            wbm1w.pins.err.connect(arb1.w_err);
            // WB0 master pins are wbs1's m_*, WB1's wbs0's
            wbs1.e_adr.connect(arb0.e_adr);
            wbs1.e_dat_w.connect(arb0.e_dat_w);
            wbs1.e_sel.connect(arb0.e_sel);
            wbs1.e_we.connect(arb0.e_we);
            wbs1.e_cyc.connect(arb0.e_cyc);
            wbs1.e_stb.connect(arb0.e_stb);
            arb0.e_dat_r.connect(wbs1.e_dat_r);
            arb0.e_ack.connect(wbs1.e_ack);
            arb0.e_err.connect(wbs1.e_err);
            arb0.ab_s.connect(regs.e_ab);
            arb0.ab_w.connect(wr.ab);
            wbs1.e_ab.connect(arb0.ab);
            wbs0.e_adr.connect(arb1.e_adr);
            wbs0.e_dat_w.connect(arb1.e_dat_w);
            wbs0.e_sel.connect(arb1.e_sel);
            wbs0.e_we.connect(arb1.e_we);
            wbs0.e_cyc.connect(arb1.e_cyc);
            wbs0.e_stb.connect(arb1.e_stb);
            arb1.e_dat_r.connect(wbs0.e_dat_r);
            arb1.e_ack.connect(wbs0.e_ack);
            arb1.e_err.connect(wbs0.e_err);
            arb1.ab_s.connect(regs.e_ab);
            arb1.ab_w.connect(wr.ab);
            wbs0.e_ab.connect(arb1.ab);
        endfunction
    endclass

    // Shape overlap4 (hw-architecture.md "Shapes"): the ref configuration
    // with ENG_MODE=overlap, BUF_DEPTH=4.
    class wb_dma_top_ov4_c extends wb_dma_top_ov_c #(4);
        `fw_component_utils(wb_dma_top_ov4_c)
    endclass

    // Shape fast (hw-architecture.md "Shapes"): the ref configuration with
    // ENG_MODE=overlap, BUF_DEPTH=8, PT_REG=1.
    class wb_dma_top_fast_c extends wb_dma_top_ov_c #(8);
        `fw_component_utils(wb_dma_top_fast_c)

        virtual function void mk_wbs();
            wbs_r_c w0 = wbs_r_c::create("wbs0", this);
            wbs_r_c w1 = wbs_r_c::create("wbs1", this);
            wbs0 = w0;
            wbs1 = w1;
        endfunction
    endclass
endpackage
