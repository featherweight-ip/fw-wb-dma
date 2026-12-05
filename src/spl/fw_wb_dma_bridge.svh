// The pass-through block (dma-plan.md §3, pin level): an access on one slave
// port that does not select the register file goes straight out of the other
// side's master port, as wb_dma_top's pt0/pt1 wiring does (wb0 slave -> wb1
// master, wb1 slave -> wb0 master; the reference's wb_dma_wb_slv and
// wb_dma_wb_mast muxes). An access selects the register file when its
// address bits [31:28] equal ``rf_addr``.
//
// No transactor is in the path: ``comb()`` copies the slave's request to the
// master and the master's termination (dat, ack, err, rty) back. While no
// access passes through, the master carries the data engine's (fw_wb_dma_de)
// waiting access, if any; a pass-through access wins, and the engine's waits
// (wb_dma_wb_mast's mux). Idle, the master's write data is the engine's
// ``mastN_dout`` mux of the read data each master latches on every ack
// (wb_dma_wb_mast ``mast_dout``; wb_dma_de: ``csr[2] ? m1 : m0``, csr of the
// engine's last selected channel).
//
// The engine's sync side: ``de_start()`` gives the idle engine the granted
// channel at upstream's de_start pulse (unless paused or the channel has
// ERR: the pulse is then lost, as upstream's) and keeps the PAUSE state;
// STOP and master bus errors abort the engine's access (``abort_r``); at the
// edge the engine hands its chunk back, the channel's size and addresses are
// written back, its chunk-done source is set, and when the size reached 0
// (and ARS is clear) ch_en drops and done and the done source are set.
//
// A register-file access is timed as wb_dma_wb_slv's (W3b): ``step()``
// registers the address, write data and a read/write strobe at the first
// edge; at the second the register file (rf_step(), slave 0 only) acts on
// them and registers its read data, and the ack rises. While no access
// passes through, slave 0's read data shows the register file's read data
// register, as the reference's does; slave 1 reads 0.
//
// inta/intb are registered at each edge from the register file's INT_SRC_A/B
// before it steps (wb_dma_rf's ``inta_o <= |int_srca``).
// WBD_NCH: channels with register state (ch[], int_set[]); the pins and masks
// stay 31 wide. Channels at or above it read as disabled ones do, so it must
// exceed every channel enabled in ch_conf. The lowering sets it to the
// configured count (src/rtl/flow.yaml): each dynamic ch[x] costs a shifter
// over the whole array in synthesis.
`ifndef WBD_NCH
`define WBD_NCH 31
`endif

class fw_wb_dma_bridge extends fw_component
        implements fw_comb_if, fw_step_if, fw_reset_state_if, fw_run_if;
    // ch_conf: the top's chN_conf parameters ([0] CH_EN, [1] ARS, [2] ED, [3] CBUF);
    // pri_sel: 0/1/2 = 2/4/8 priority levels.
    typedef struct { bit [3:0] rf_addr; bit [1:0] pri_sel; bit [30:0][3:0] ch_conf; } params_t;
    static function params_t mk_params(bit [3:0] rf_addr = 0, bit [1:0] pri_sel = 0,
                                       bit [30:0][3:0] ch_conf = 124'h1);
        params_t p;
        p.rf_addr = rf_addr;
        p.pri_sel = pri_sel;
        p.ch_conf = ch_conf;
        return p;
    endfunction
    `fw_component_params
    `fw_component_utils(fw_wb_dma_bridge)

    fw_mirror #(wb_bundle #(32, 32)) wb0s, wb1s;   // the slave ports
    fw_bundle #(wb_bundle #(32, 32)) wb0m, wb1m;   // the master ports
    // rty is not in the kit's bundle; the reference only passes it through.
    fw_output #(bit)                 wb0s_rty, wb1s_rty;
    fw_input  #(bit)                 wb0m_rty, wb1m_rty;
    // Registered: the register file's ack per slave port and its read data.
    fw_output #(bit)                 rf_ack0, rf_ack1;
    fw_output #(bit [31:0])          rf_dout;
    fw_output #(bit)                 inta, intb;
    // The hardware handshake (wb_dma_ch_sel): req_r <= dma_req & ~dma_ack, and
    // dma_ack pulses for one edge after a hardware-mode chunk is written back.
    fw_input  #(bit [30:0])          dma_req;
    fw_output #(bit [30:0])          dma_ack;
    bit [30:0]                       req_r, ack_q, ack_next;
    bit [30:0]                       de_rl;     // ARS: reload channel n next edge (ch_rl)
    // Force next descriptor (wb_dma_ch_sel): ndr_r <= dma_nd & dma_req ends the
    // engine's descriptor at its chunk's end; ndnr <= dma_nd & ~dma_req ends
    // channel n's descriptor at once. dma_rest reloads from the shadows (REST).
    fw_input  #(bit [30:0])          dma_nd, dma_rest;
    bit [30:0]                       ndr_r, ndnr;
    // WRB: 1 = a size write-back is owed to the engine (wb_ch, wb_adr_r, wb_dat_r), 2 = given.
    bit [1:0]                        de_wb;
    bit [4:0]                        wb_ch;
    bit [31:0]                       wb_adr_r;
    bit [31:0]                       wb_dat_r;
    // Descriptor fetch: reads still to come, then idle edges before the
    // chunk's first READ (upstream's LD_DESC4 without m0_go, and LD_DESC5).
    localparam int                   DE_IDLE = 2;
    bit [2:0]                        de_fetch;
    bit [1:0]                        de_idle;
    // wb_dma_ch_sel's start pulse: de_start_r, next_start; wb_dma_de's PAUSE
    // state (pb: ch_busy set by it) and dma_abort_r. ab_p: an abort taken
    // between two accesses of a chunk (READ/WRITE with no strobe up), given
    // to the engine's next access, which is then not driven; ab_hit: an
    // access was aborted at this edge.
    bit                              ds_r, nx_start, paused, pb, abort_r, ab_p, ab_hit;

    // The register file (was class fw_wb_dma_rf): the state of the reference's
    // wb_dma_rf and wb_dma_ch_rf, kept as the bridge's own fields so the
    // lowering sees its writes as paths. Quirks: state/notes/w3.md.
    // One channel's registers (wb_dma_ch_rf).
    typedef struct packed {
        bit [8:0]  csr;          // ch_csr_r: [8:0] of CHn_CSR
        bit [2:0]  prio;         // ch_csr_r2 [15:13]
        bit        rest_en;      // [16]
        bit [2:0]  ine;          // ch_csr_r3 [19:17]: ine_chk_done, ine_done, ine_err
        bit [2:0]  int_src;      // int_src_r [22:20]: chk_done, done, err
        bit        done, err, busy;
        bit [10:0] chk_sz;
        bit        sz_inf;
        bit [11:0] tot_sz;
        bit [29:0] adr0, adr1;   // [31:2]
        bit [27:0] am0, am1;     // [31:4]
        bit [27:0] ptr;          // [31:4]
        bit        ptr_valid;
        bit [27:0] ptr_s;        // pointer_sr: the last descriptor's address (WRB)
        bit        eol;          // ch_eol: the loaded descriptor is the list's last
        bit [29:0] swptr;        // sw_pointer_r: written [31:4], zero-extended
        // ARS shadows (ch_txsz_s, ch_adr0_s, ch_adr1_s): host writes only.
        bit [10:0] chk_sz_s;
        bit [11:0] tot_sz_s;
        bit [29:0] adr0_s, adr1_s;
    } ch_t;

    bit [7:0]  csr_r;            // top CSR; [0] = pause request
    bit        rf_paused;
    bit        stop;             // |ch_stop: a CSR write with STOP at the last edge
    bit [30:0] int_msk_a, int_msk_b;
    ch_t       ch[`WBD_NCH];
    bit [31:0] dout;             // wb_rf_dout (registered read data)
    bit [2:0]  int_set[`WBD_NCH];      // sources to set at the next edge (raise_int)
    bit [30:0] rl;               // ch_rl: reload from the shadows at this edge


    // Value helpers, as macros: fw-hdl lowers no member-function call from
    // step()/comb() (only package functions), so each expands in place.
`define WBD_CH_EN(n)    (params.ch_conf[n][0])
`define WBD_CBUF(n)     (params.ch_conf[n][0] && params.ch_conf[n][3])
    // A channel's interrupt: a pending source whose enable is set.
`define WBD_CH_INT(n)   (`WBD_CH_EN(n) && (ch[n].int_src & ch[n].ine) != 0)
    // A channel requests the engine (wb_dma_ch_sel's ``valid``).
`define WBD_CH_VALID(n) (`WBD_CH_EN(n) && ch[n].csr[0] && \
                         (!ch[n].csr[5] || (req_r[n] && !ack_q[n])))
    // ch[x] for a computed x, as a loop over constant indices: synthesis makes
    // a computed index into ch[] a shifter over the whole array.
`define WBD_CH_GET(c, x) for (int n_ = 0; n_ < `WBD_NCH; n_++) if (n_ == (x)) c = ch[n_];
`define WBD_CH_PUT(x, c) for (int n_ = 0; n_ < `WBD_NCH; n_++) if (n_ == (x)) ch[n_] = c;
// a read-modify-write of ch[x] as `WBD_CH_AT(x) begin c = ch[n_]; ...; ch[n_] = c; end`:
// inside, n_ is a constant, so the fields left alone are wires, not a mux over ch[]
`define WBD_CH_AT(x) for (int n_ = 0; n_ < `WBD_NCH; n_++) if (n_ == (x))

    // An engine event on channel ``n``: set int_src ``bits`` at the next edge.
    // (tests/rf only; step() sets int_set in place.)
    function void raise_int(int n, bit [2:0] bits);
        int_set[n] = int_set[n] | bits;
    endfunction

    // wb_dma_wb_slv's registers (slv_adr[9:2], slv_dout, slv_re, slv_we).
    bit [7:0]  slv_adr;
    bit [31:0] slv_dout;
    bit        slv_re[2], slv_we[2];
    // wb_dma_wb_mast's mast_dout per master port, loaded on its ack.
    bit [31:0] mast_din[2];

    // The engine's crossings (run() below is their task side).
    fw_from_sync #(fw_wb_dma_de::cmd_t) de_cmds;
    fw_to_sync   #(fw_wb_dma_de::upd_t) de_upds;
    fw_to_sync   #(fw_wb_dma_de::req_t) de_req0, de_req1;   // master port 0, 1
    fw_from_sync #(fw_wb_dma_de::rsp_t) de_rsp0, de_rsp1;
    bit                              de_busy;   // a chunk is with run()
    bit [4:0]                        de_ch;     // the engine's channel (ch_sel)
    bit                              de_done;   // a chunk came back this edge (next_ch)
    bit                              de_hold;   // the returned chunk waited an edge (UPDATE)
    bit                              de_next;   // written back; next_ch at the next edge
    bit [5:0]                        de_bc;     // its channel's busy bit clears then (6'h3f: none)
    // wb_dma_ch_sel's arbiters: a round-robin grant per priority level, and
    // the registered highest level with a valid channel (pri_out).
    bit [4:0]                        rr[8];
    bit [2:0]                        pri_q;

    virtual function void build();
        wb0s     = fw_mirror #(wb_bundle #(32, 32))::create("wb0s", this);
        wb1s     = fw_mirror #(wb_bundle #(32, 32))::create("wb1s", this);
        wb0m     = fw_bundle #(wb_bundle #(32, 32))::create("wb0m", this);
        wb1m     = fw_bundle #(wb_bundle #(32, 32))::create("wb1m", this);
        wb0s_rty = fw_output #(bit)::create("wb0s_rty", this);
        wb1s_rty = fw_output #(bit)::create("wb1s_rty", this);
        wb0m_rty = fw_input  #(bit)::create("wb0m_rty", this);
        wb1m_rty = fw_input  #(bit)::create("wb1m_rty", this);
        rf_ack0  = fw_output #(bit)::create("rf_ack0", this);
        rf_ack1  = fw_output #(bit)::create("rf_ack1", this);
        rf_dout  = fw_output #(bit [31:0])::create("rf_dout", this);
        inta     = fw_output #(bit)::create("inta", this);
        intb     = fw_output #(bit)::create("intb", this);
        dma_req  = fw_input  #(bit [30:0])::create("dma_req", this);
        dma_ack  = fw_output #(bit [30:0])::create("dma_ack", this);
        dma_nd   = fw_input  #(bit [30:0])::create("dma_nd", this);
        dma_rest = fw_input  #(bit [30:0])::create("dma_rest", this);
        de_cmds  = fw_from_sync #(fw_wb_dma_de::cmd_t)::create("de_cmds", this);
        de_upds  = fw_to_sync   #(fw_wb_dma_de::upd_t)::create("de_upds", this);
        de_req0  = fw_to_sync   #(fw_wb_dma_de::req_t)::create("de_req0", this);
        de_req1  = fw_to_sync   #(fw_wb_dma_de::req_t)::create("de_req1", this);
        de_rsp0  = fw_from_sync #(fw_wb_dma_de::rsp_t)::create("de_rsp0", this);
        de_rsp1  = fw_from_sync #(fw_wb_dma_de::rsp_t)::create("de_rsp1", this);
    endfunction

    virtual function void comb();
        bit        de_src = 0;   // ch[de_ch].csr[2]; a computed index shifts all of ch[]
        bit [31:0] de_dout;
        bit [31:0] adr0 = wb0s.adr.read();
        bit        pt0  = (adr0[31:28] != params.rf_addr) && wb0s.cyc.read();
        bit        de_v0 = !pt0 && de_req1.valid() && de_rsp1.ready() && de_idle == 0 && !ab_p;
        fw_wb_dma_de::req_t q0 = de_req1.peek();
        bit [31:0] adr1 = wb1s.adr.read();
        bit        pt1  = (adr1[31:28] != params.rf_addr) && wb1s.cyc.read();
        bit        de_v1 = !pt1 && de_req0.valid() && de_rsp0.ready() && de_idle == 0 && !ab_p;
        fw_wb_dma_de::req_t q1 = de_req0.peek();
        for (int n_ = 0; n_ < `WBD_NCH; n_++) if (n_ == de_ch) de_src = ch[n_].csr[2];
        de_dout = de_src ? mast_din[1] : mast_din[0];
        // slave wb0s through master wb1m (the register file's port)
        if (de_v0) begin
            wb1m.adr.write(q0.adr);
            wb1m.dat_w.write(q0.we ? q0.dat : de_dout);
            wb1m.sel.write(q0.sel);
            wb1m.we.write(q0.we);
            wb1m.cyc.write(1);
            wb1m.stb.write(1);
        end else begin
            wb1m.adr.write(pt0 ? adr0 : 32'h0);
            wb1m.dat_w.write(pt0 ? wb0s.dat_w.read() : de_dout);
            wb1m.sel.write(pt0 ? wb0s.sel.read() : 4'hf);   // wb_dma_wb_mast: mast_be <= 4'hf
            wb1m.we.write(pt0 && wb0s.we.read());
            wb1m.cyc.write(pt0);
            wb1m.stb.write(pt0 && wb0s.stb.read());
        end
        wb0s.dat_r.write(pt0 ? wb1m.dat_r.read() : rf_dout.read());
        wb0s.ack.write(pt0 ? wb1m.ack.read() : rf_ack0.read());
        wb0s.err.write(pt0 && wb1m.err.read());
        wb0s_rty.write(pt0 && wb1m_rty.read());
        // slave wb1s through master wb0m
        if (de_v1) begin
            wb0m.adr.write(q1.adr);
            wb0m.dat_w.write(q1.we ? q1.dat : de_dout);
            wb0m.sel.write(q1.sel);
            wb0m.we.write(q1.we);
            wb0m.cyc.write(1);
            wb0m.stb.write(1);
        end else begin
            wb0m.adr.write(pt1 ? adr1 : 32'h0);
            wb0m.dat_w.write(pt1 ? wb1s.dat_w.read() : de_dout);
            wb0m.sel.write(pt1 ? wb1s.sel.read() : 4'hf);   // wb_dma_wb_mast: mast_be <= 4'hf
            wb0m.we.write(pt1 && wb1s.we.read());
            wb0m.cyc.write(pt1);
            wb0m.stb.write(pt1 && wb1s.stb.read());
        end
        wb1s.dat_r.write(pt1 ? wb0m.dat_r.read() : 32'h0);
        wb1s.ack.write(pt1 ? wb0m.ack.read() : rf_ack1.read());
        wb1s.err.write(pt1 && wb0m.err.read());
        wb1s_rty.write(pt1 && wb0m_rty.read());
    endfunction

    virtual function void reset_state();
        begin   // the register file
            ch_t cw0 = 0;
            cw0.am0   = AM_RESET >> 4;
            cw0.am1   = AM_RESET >> 4;
            csr_r     = 0;
            rf_paused = 0;
            stop      = 0;
            int_msk_a = 0;
            int_msk_b = 0;
            dout      = 0;
            for (int i = 0; i < `WBD_NCH; i++) int_set[i] = 0;
            rl        = 0;
            for (int i = 0; i < `WBD_NCH; i++) ch[i] = cw0;
        end
        slv_adr  = 0;
        slv_dout = 0;
        for (int i = 0; i < 2; i++) begin
            slv_re[i]   = 0;
            slv_we[i]   = 0;
            mast_din[i] = 0;   // no reset upstream (X until the first ack)
        end
        de_busy  = 0;
        de_ch    = 0;
        de_done  = 0;
        de_hold  = 0;
        de_next  = 0;
        de_bc    = 6'h3f;
        for (int i = 0; i < 8; i++) rr[i] = 0;
        pri_q    = 0;
        req_r    = 0;
        ack_q    = 0;
        ack_next = 0;
        de_rl    = 0;
        ndr_r    = 0;
        ndnr     = 0;
        de_wb    = 0;
        wb_ch    = 0;
        wb_adr_r = 0;
        wb_dat_r = 0;
        de_fetch = 0;
        de_idle  = 0;
        ds_r     = 0;
        nx_start = 0;
        paused   = 0;
        pb       = 0;
        abort_r  = 0;
        ab_p     = 0;
        dma_ack.write(0);
        rf_ack0.write(0);
        rf_ack1.write(0);
        rf_dout.write(0);
        inta.write(0);
        intb.write(0);
    endfunction

    virtual function void step();
        bit        ack[2];
        bit [31:0] adr = wb0s.adr.read();
        bit [31:0] adr_1 = wb1s.adr.read();
        // slave port 0's (1's) access passes through (does not select the register file)
        bit        pt0 = (adr[31:28] != params.rf_addr) && wb0s.cyc.read();
        bit        pt1 = (adr_1[31:28] != params.rf_addr) && wb1s.cyc.read();
        bit        sreq;
        bit [30:0] iv;     // each channel's interrupt (WBD_CH_INT)
        bit [30:0] cv;     // each channel's WBD_CH_VALID at de_start
        int        sd;     // sel_d
        fw_wb_dma_de::req_t q;
        fw_wb_dma_de::rsp_t p;
        fw_wb_dma_de::cmd_t dc;
        fw_wb_dma_de::upd_t u;
        bit ab = abort_r && de_fetch == 0 && de_wb != 2;   // READ/WRITE -> UPDATE
        ack[0] = rf_ack0.read();
        ack[1] = rf_ack1.read();
        if (de_idle != 0) de_idle = de_idle - 1;
        ab_hit = 0;
        // the engine's response (wb_dma_wb_mast): slave 0 -> master 1, then 1 -> 0
        if (ab_p && !pt0 && de_req1.valid() && de_rsp1.ready()) begin
            void'(de_req1.take(q));
            p.dat = 0;
            p.err = 1;
            p.ack = 0;
            void'(de_rsp1.give(p));
            ab_p   = 0;
            ab_hit = 1;
        end else if (!pt0 && de_req1.valid() && de_rsp1.ready() && de_idle == 0 && !ab_p && (wb1m.ack.read() || ab)) begin
            void'(de_req1.take(q));
            if (de_fetch != 0) begin
                de_fetch = de_fetch - 1;
                if (de_fetch == 0) de_idle = DE_IDLE;
            end
            p.dat = wb1m.dat_r.read();
            p.err = ab;
            p.ack = wb1m.ack.read();
            void'(de_rsp1.give(p));
            ab_hit = ab_hit || ab;
        end
        ab = abort_r && de_fetch == 0 && de_wb != 2;
        if (ab_p && !pt1 && de_req0.valid() && de_rsp0.ready()) begin
            void'(de_req0.take(q));
            p.dat = 0;
            p.err = 1;
            p.ack = 0;
            void'(de_rsp0.give(p));
            ab_p   = 0;
            ab_hit = 1;
        end else if (!pt1 && de_req0.valid() && de_rsp0.ready() && de_idle == 0 && !ab_p && (wb0m.ack.read() || ab)) begin
            void'(de_req0.take(q));
            if (de_fetch != 0) begin
                de_fetch = de_fetch - 1;
                if (de_fetch == 0) de_idle = DE_IDLE;
            end
            p.dat = wb0m.dat_r.read();
            p.err = ab;
            p.ack = wb0m.ack.read();
            void'(de_rsp0.give(p));
            ab_hit = ab_hit || ab;
        end
        if (abort_r && !ab_hit && de_busy && !de_next && de_fetch == 0 && de_wb == 0 &&
            !de_upds.valid())
            ab_p = 1;
        if (de_bc != 6'h3f) begin   // ch_busy, registered from dma_busy (IDLE)
            ch_t c = 0;
            `WBD_CH_AT(de_bc) begin c = ch[n_]; c.busy = 0; ch[n_] = c; end
            de_bc = 6'h3f;
        end
        if (de_next) begin
            de_next = 0;
            de_busy = 0;
            de_done = 1;
        end
        // An idle engine takes the channel granted at the highest level
        // (ch_sel_d, ``sd``); no chunk starts at the edge one came back, as
        // upstream's next_start follows next_ch. It runs before the register
        // file's edge, so a CSR write starts a chunk one edge later, as
        // upstream's registered ch_sel.
        sd = rr[pri_q];
        if ((params.pri_sel == 0 && pri_q >= 2) || (params.pri_sel != 2 && pri_q >= 4)) sd = 0;
        // dma_err (the abort, registered): ERR on ch_sel
        if (abort_r) begin
            int ri = de_busy || de_wb != 0 || paused ? de_ch : sd;
            int_set[ri] = int_set[ri] | 3'b001;
        end
        abort_r = stop || wb0m.err.read() || wb1m.err.read();
        cv = 0;
        for (int n = 0; n < `WBD_NCH; n++) cv[n] = `WBD_CH_VALID(n);
        begin   // de_start
            bit  busy = de_busy || de_wb != 0;
            int  s    = busy || paused ? de_ch : sd;   // ch_sel
            bit  vs   = s < `WBD_NCH && cv[s];
            bit  go   = (vs && !ds_r) || nx_start;     // de_start
            bit  nx   = nx_start;
            ch_t scw  = 0;
            ds_r     = vs;
            nx_start = de_done && vs;
            // ch_busy follows dma_busy, PAUSE included
            if (paused) begin
                `WBD_CH_AT(de_ch) begin scw = ch[n_]; scw.busy = 1; ch[n_] = scw; end
                pb = 1;
            end else if (pb) begin
                pb = 0;
                if (!busy) begin
                    `WBD_CH_AT(de_ch) begin scw = ch[n_]; scw.busy = 0; ch[n_] = scw; end
                end
            end
            if (!busy) begin
                if (paused || csr_r[0]) begin             // PAUSE, or IDLE -> PAUSE
                    paused = csr_r[0];
                    if (go) de_ch = sd;
                end else if (go && !de_done && sd < `WBD_NCH && cv[sd]) begin
                    ch_t csd = 0;
                    `WBD_CH_GET(csd, sd)
                    if (!csd.err) begin
                        dc        = 0;
                        dc.ch     = sd;
                        dc.csr    = csd.csr;
                        dc.chk_sz = csd.chk_sz[8:0];
                        dc.sz_inf = csd.sz_inf;
                        dc.tot_sz = csd.tot_sz;
                        dc.adr0   = csd.adr0;
                        dc.adr1   = csd.adr1;
                        dc.am0    = `WBD_CBUF(sd) ? {csd.am0, 2'b11} : 30'h3fff_ffff;
                        dc.am1    = `WBD_CBUF(sd) ? {csd.am1, 2'b11} : 30'h3fff_ffff;
                        dc.fetch  = csd.csr[7] && !csd.ptr_valid;
                        dc.ptr    = csd.ptr;
                        if (de_cmds.give(dc)) begin
                            de_fetch = dc.fetch ? 4 : 0;
                            // sw mode, first start: the ref's first stb is one edge after
                            // de_start (hw mode and nx_start already wait that edge)
                            if (!dc.csr[5] && !nx) de_idle = 1;
                            de_busy  = 1;
                            de_ch    = sd;
                            `WBD_CH_AT(sd) begin scw = ch[n_]; scw.busy = 1; ch[n_] = scw; end
                        end
                    end
                end
            end
        end
        // The arbiters at the edge (wb_dma_ch_arb, wb_dma_ch_pri_enc). Level p's
        // arbiter sees the valid channels whose priority is exactly p; it moves on
        // to the next of them after its grant (cyclically) when its grant stops
        // requesting or a chunk came back (``advance`` = next_ch, all levels at
        // once), and parks otherwise. pri_out is the highest level, registered.
        // A channel's level (wb_dma_pri_enc_sub): prio (CSR[15:13]), saturated at the
        // top level of pri_sel. Channel 0's encoder uses ch1_conf, as upstream's.
        begin
            bit [30:0] req[8];
            int        lvl = 0;
            int        top = params.pri_sel == 0 ? 1 : params.pri_sel == 1 ? 3 : 7;
            int        lv, nr;
            bit        found;
            // Constant indices only (k, n): a computed index into req costs a
            // shifter over all of it in synthesis.
            for (int k = 0; k < 8; k++) req[k] = 0;
            for (int n = 0; n < `WBD_NCH; n++) begin
                for (int k = 0; k < 8; k++)
                    if (`WBD_CH_VALID(n) && ch[n].prio == k) req[k][n] = 1;
                lv = 0;
                if (params.ch_conf[n == 0 ? 1 : n][0] && `WBD_CH_VALID(n))
                    lv = ch[n].prio > top ? top : ch[n].prio;
                if (lv > lvl) lvl = lv;
            end
            for (int k = 0; k < 8; k++)
                if (!req[k][rr[k]] || de_done) begin
                    found = 0;
                    nr    = 0;
                    // the next requester after rr[k], wrapping (no channel at
                    // or above WBD_NCH requests)
                    for (int n = 0; n < `WBD_NCH; n++)
                        if (req[k][n] && n > rr[k] && !found) begin
                            nr    = n;
                            found = 1;
                        end
                    for (int n = 0; n < `WBD_NCH; n++)
                        if (req[k][n] && n < rr[k] && !found) begin
                            nr    = n;
                            found = 1;
                        end
                    if (found) rr[k] = nr;
                end
            pri_q   = lvl;
            de_done = 0;
        end
        rl = de_rl;      // ch_rl, registered from the last edge's write-back
        de_rl = 0;
        // ndnr (registered dma_nd & ~dma_req): channel n's descriptor ends now,
        // as at a dma_done_all of its own (ptr_inv, ch_done_we). Before the write-back.
        for (int n = 0; n < `WBD_NCH; n++)
            if (ndnr[n] && `WBD_CH_EN(n)) begin
                ch_t ncw = ch[n];
                ncw.ptr_valid = 0;
                if (ncw.csr[7] ? ncw.eol : !ncw.csr[6]) begin
                    ncw.eol    = 0;
                    ncw.csr[0] = 0;
                    ncw.done   = 1;
                    int_set[n] = int_set[n] | 3'b010;
                end
                ch[n] = ncw;
            end
        // The engine hands a chunk back: write the channel's registers back one
        // edge after its last write (upstream's UPDATE state); the engine is
        // freed at the next edge (de_next, the registered next_ch). After the
        // arbiters, which see registers as they were before the edge.
        if (de_upds.valid()) begin
            bit  all, ndc, done;
            ch_t ucw;
            if (de_wb == 2) begin                    // WB done: the engine is idle
                void'(de_upds.take(u));
                de_wb = 0;
            end else if (!de_hold) begin
                de_hold = 1;
            end else begin
                de_hold = 0;
                void'(de_upds.take(u));
                ab_p    = 0;
                ucw     = 0;
                ndc  = ndr_r[u.ch];
                done = u.all || (ndc && u.chk0);        // dma_done_all
                all  = 0;
                `WBD_CH_AT(u.ch) begin
                    ucw = ch[n_];
                    if (u.fetched) begin                     // de_*_dewe and ptr_set
                        ucw.csr[4:1] = u.d_csr;
                        if (params.ch_conf[u.ch][2]) begin
                            ucw.eol       = u.d_eol;
                            ucw.ptr_s     = ucw.ptr;
                            ucw.ptr       = u.d_ptr;
                            ucw.ptr_valid = 1;
                        end
                        if (ucw.rest_en && params.ch_conf[u.ch][1]) begin
                            ucw.tot_sz_s = u.d_tot_sz;
                            ucw.adr0_s   = u.d_adr0;
                            ucw.adr1_s   = u.d_adr1;
                        end
                    end
                    if (done) ucw.ptr_valid = 0;    // ptr_inv
                    // ch_done_we: at the list's end with USE_ED, else not with ARS
                    all = done && (ucw.csr[7] ? ucw.eol : !ucw.csr[6]);
                    if (all) ucw.eol = 0;
                    ucw.tot_sz = u.tot_sz;
                    ucw.adr0   = u.adr0;
                    ucw.adr1   = u.adr1;
                    de_bc      = u.ch;
                    // int_src set last edge: a read now sees it
                    if (`WBD_CH_EN(u.ch)) ucw.int_src = ucw.int_src | {u.done, all, 1'b0};
                    if (all) begin
                        ucw.csr[0] = 0;
                        ucw.done   = 1;
                    end
                    ch[n_] = ucw;
                end
                if (ucw.csr[5] && u.done) ack_next[u.ch] = 1;
                if (done && ucw.csr[6] && !ucw.csr[7] && params.ch_conf[u.ch][1])
                    rl[u.ch] = 1;                     // ch_rl, registered last edge
                if (ucw.csr[7] && ucw.csr[8] && ndc) begin   // WB
                    wb_ch       = u.ch;
                    wb_adr_r    = {ucw.ptr_s, 4'h0};
                    wb_dat_r    = {20'h0, u.tot_sz};
                    de_wb       = 1;
                end
                if (u.done) de_next = 1;     // next_ch
                else        de_busy = 0;     // aborted: IDLE, no next_ch
            end
        end
        // dma_rest with REST set: the pointer is valid at once, and the shadows
        // reload one edge later (ch_rl). After the write-back (ptr_set wins ptr_inv).
        begin
            bit [30:0] r = dma_rest.read();
            ch_t       rcw;
            for (int n = 0; n < `WBD_NCH; n++)
                if (r[n] && `WBD_CH_EN(n) && ch[n].rest_en) begin
                    if (params.ch_conf[n][2]) begin rcw = ch[n]; rcw.ptr_valid = 1; ch[n] = rcw; end
                    if (params.ch_conf[n][1]) de_rl[n] = 1;
                end
        end
        iv = 0;
        for (int i = 0; i < `WBD_NCH; i++) iv[i] = `WBD_CH_INT(i);
        inta.write((int_msk_a & iv) != 0);   // after the write-back, which is last edge's
        intb.write((int_msk_b & iv) != 0);
        if (de_wb == 1) begin
            dc        = 0;
            dc.ch     = wb_ch;
            dc.wb     = 1;
            dc.wb_adr = wb_adr_r;
            dc.wb_dat = wb_dat_r;
            if (de_cmds.give(dc)) de_wb = 2;
        end
        // The register file's edge (slave 0 only): the read data register samples
        // slv_adr (words 5..7 are not decoded and leave it unchanged); a write
        // (slv_we) or read (slv_re) of slv_adr takes effect.
        begin
            int          rn   = int'(slv_adr[7:3]) - 1;
            bit [2:0]    roff = slv_adr[2:0];
            bit [31:0]   nd;
            ch_t         fcw;
            wb_dma_csr_t rc;
            wb_dma_sz_t  rs;
            ch_t         rcw = 0;   // ch[rn], read
            `WBD_CH_GET(rcw, rn)
            if (slv_adr == REG_CSR)            nd = {31'h0, rf_paused};
            else if (slv_adr == REG_INT_MSK_A) nd = {1'b0, int_msk_a};
            else if (slv_adr == REG_INT_MSK_B) nd = {1'b0, int_msk_b};
            else if (slv_adr == REG_INT_SRC_A) nd = {1'b0, int_msk_a & iv};
            else if (slv_adr == REG_INT_SRC_B) nd = {1'b0, int_msk_b & iv};
            else if (slv_adr == 5 || slv_adr == 6 || slv_adr == 7) nd = dout;
            // a channel register as the host reads it
            else if (rn >= `WBD_NCH || !`WBD_CH_EN(rn))
                nd = (roff == CH_AM0 || roff == CH_AM1) ? AM_RESET : 32'h0;
            else if (roff == CH_CSR) begin
                rc = 0;
                {rc.sz_wb, rc.use_ed, rc.ars, rc.mode, rc.inc_src, rc.inc_dst,
                 rc.src_sel, rc.dst_sel} = rcw.csr[8:1];
                rc.ch_en   = rcw.csr[0];          // ch_enable; ch_dis is W4
                rc.busy    = rcw.busy;
                rc.done    = rcw.done;
                rc.err     = rcw.err;
                rc.prio    = rcw.prio;
                rc.rest_en = rcw.rest_en;
                {rc.ine_chk_done, rc.ine_done, rc.ine_err} = rcw.ine;
                {rc.int_chk_done, rc.int_done, rc.int_err} = rcw.int_src;
                nd = rc;
            end else if (roff == CH_SZ) begin
                rs = 0;
                rs.chk_sz = rcw.chk_sz;
                rs.sz_inf = rcw.sz_inf;
                rs.tot_sz = rcw.tot_sz;
                nd = rs;
            end else if (roff == CH_ADR0) nd = {rcw.adr0, 2'b00};
            else if (roff == CH_AM0)  nd = `WBD_CBUF(rn) ? {rcw.am0, 4'h0} : AM_RESET;
            else if (roff == CH_ADR1) nd = {rcw.adr1, 2'b00};
            else if (roff == CH_AM1)  nd = `WBD_CBUF(rn) ? {rcw.am1, 4'h0} : AM_RESET;
            else if (roff == CH_DESC) nd = {rcw.ptr, 3'b000, rcw.ptr_valid};
            else                      nd = `WBD_CBUF(rn) ? {rcw.swptr, 2'b00} : 32'h0;   // CH_SWPTR
            stop = 0;
            for (int i = 0; i < `WBD_NCH; i++)
                if (`WBD_CH_EN(i) && rl[i]) begin   // a host write below wins
                    fcw        = ch[i];
                    fcw.chk_sz = fcw.chk_sz_s;
                    fcw.tot_sz = fcw.tot_sz_s;
                    fcw.adr0   = fcw.adr0_s;
                    fcw.adr1   = fcw.adr1_s;
                    ch[i]      = fcw;
                end
            rl = 0;
            if (slv_we[0]) begin
                if (slv_adr == REG_CSR)            csr_r     = slv_dout[7:0];
                else if (slv_adr == REG_INT_MSK_A) int_msk_a = slv_dout[30:0];
                else if (slv_adr == REG_INT_MSK_B) int_msk_b = slv_dout[30:0];
            end
            if (rn >= 0 && rn < `WBD_NCH && `WBD_CH_EN(rn)) begin
                fcw = 0;
                `WBD_CH_AT(rn) begin
                    fcw = ch[n_];
                    if (slv_we[0]) begin
                        if (roff == CH_CSR) begin
                            fcw.csr     = slv_dout[8:0];
                            fcw.prio    = slv_dout[15:13];
                            fcw.rest_en = slv_dout[16];
                            fcw.ine     = slv_dout[19:17];
                            fcw.done    = !slv_dout[0];
                            stop        = slv_dout[9];
                        end else if (roff == CH_SZ) begin
                            fcw.chk_sz = slv_dout[26:16];
                            fcw.sz_inf = slv_dout[15];
                            fcw.tot_sz = slv_dout[11:0];
                            if (params.ch_conf[rn][1]) begin
                                fcw.chk_sz_s = slv_dout[26:16];
                                fcw.tot_sz_s = slv_dout[11:0];
                            end
                        end else if (roff == CH_ADR0) begin
                            fcw.adr0 = slv_dout[31:2];
                            if (params.ch_conf[rn][1]) fcw.adr0_s = slv_dout[31:2];
                        end else if (roff == CH_AM0) begin
                            fcw.am0  = slv_dout[31:4];
                        end else if (roff == CH_ADR1) begin
                            fcw.adr1 = slv_dout[31:2];
                            if (params.ch_conf[rn][1]) fcw.adr1_s = slv_dout[31:2];
                        end else if (roff == CH_AM1) begin
                            fcw.am1  = slv_dout[31:4];
                        end else if (roff == CH_DESC) begin
                            if (params.ch_conf[rn][2]) fcw.ptr = slv_dout[31:4];
                        end else begin   // CH_SWPTR
                            if (`WBD_CBUF(rn)) fcw.swptr = {2'b00, slv_dout[31:4]};
                        end
                    end
                    if (slv_re[0] && roff == CH_CSR) begin
                        fcw.int_src = 0;
                        fcw.err     = 0;
                    end
                    ch[n_] = fcw;
                end
            end
            for (int i = 0; i < `WBD_NCH; i++)
                if (`WBD_CH_EN(i)) begin
                    fcw         = ch[i];
                    fcw.int_src = fcw.int_src | int_set[i];
                    if (int_set[i][0]) fcw.err = 1;
                    ch[i]       = fcw;
                end
            for (int i = 0; i < `WBD_NCH; i++) int_set[i] = 0;
            dout = nd;
        end
        rf_paused = paused;
        rf_dout.write(dout);
        // each port's strobes (wb_dma_wb_slv): the next rf_ack, then slv_re/slv_we;
        // a write strobe lasts two edges, as upstream's
        sreq = (adr[31:28] == params.rf_addr) && wb0s.cyc.read() && wb0s.stb.read();
        rf_ack0.write((slv_re[0] || slv_we[0]) && wb0s.cyc.read() && wb0s.stb.read() && !ack[0]);
        slv_re[0] = sreq && !wb0s.we.read() && !ack[0] && !slv_re[0];
        slv_we[0] = sreq && wb0s.we.read() && !ack[0];
        sreq = (adr_1[31:28] == params.rf_addr) && wb1s.cyc.read() && wb1s.stb.read();
        rf_ack1.write((slv_re[1] || slv_we[1]) && wb1s.cyc.read() && wb1s.stb.read() && !ack[1]);
        slv_re[1] = sreq && !wb1s.we.read() && !ack[1] && !slv_re[1];
        slv_we[1] = sreq && wb1s.we.read() && !ack[1];
        if (wb0m.ack.read()) mast_din[0] = wb0m.dat_r.read();
        if (wb1m.ack.read()) mast_din[1] = wb1m.dat_r.read();
        slv_adr  = adr[9:2];
        slv_dout = wb0s.dat_w.read();
        ndr_r    = dma_nd.read() & dma_req.read();
        ndnr     = dma_nd.read() & ~dma_req.read();
        req_r    = dma_req.read() & ~ack_q;
        ack_q    = ack_next;
        ack_next = 0;
        dma_ack.write(ack_q);
    endfunction


    // The engine (dma-plan.md §3): one chunk per command, word by word.
    // It is here, not in a child, because a crossing's owner must hold both
    // its sync side and its run() (fw-hdl FW-E-XING-SIDE; zuspec-synth lowers
    // only crossings of run()'s own component). In fw-hdl's lowerable subset
    // (run-lowering-plan.md): packed structs, no task calls, only package
    // functions (wb_dma_next_adr), no foreach or do-while.
    virtual task run();
        fw_wb_dma_de::cmd_t c;
        fw_wb_dma_de::upd_t u;
        fw_wb_dma_de::req_t q;
        fw_wb_dma_de::rsp_t s;
        q.sel = 4'hf;
        forever begin
            bit [11:0] tsz;
            bit [8:0]  chk;
            bit [31:0] d;
            de_cmds.get(c);
            u.wb = c.wb;
            if (c.wb) begin
                q.adr = c.wb_adr;
                q.dat = c.wb_dat;
                q.we  = 1;
                de_req0.put(q);
                de_rsp0.get(s);
                de_upds.put(u);
                continue;
            end
            u.fetched = c.fetch;
            if (c.fetch) begin
                // The four words shift in from the top: word 0 ends in [31:0].
                bit [127:0] w;
                bit [1:0]   wi;
                wi    = 0;
                q.dat = 32'h0;
                q.we  = 0;
                for (int i = 0; i < 4; i++) begin
                    q.adr = {c.ptr, wi, 2'b00};
                    de_req0.put(q);
                    de_rsp0.get(s);
                    w  = {s.dat, w[127:32]};
                    wi = wi + 1;
                end
                u.d_csr    = w[19:16];
                u.d_eol    = w[20];
                u.d_tot_sz = w[11:0];
                u.d_adr0   = w[63:34];
                u.d_adr1   = w[95:66];
                u.d_ptr    = w[127:100];
                c.csr      = {c.csr[8:5], u.d_csr, c.csr[0]};
                c.tot_sz   = u.d_tot_sz;
                c.adr0     = u.d_adr0;
                c.adr1     = u.d_adr1;
            end
            tsz = c.tot_sz;
            chk = c.chk_sz;
            u.ch   = c.ch;
            u.adr0 = c.adr0;
            u.adr1 = c.adr1;
            forever begin
                // The counters count at the read's start; the addresses
                // advance at each access's end. An abort (err) ends the chunk
                // where it stands.
                if (tsz != 0) tsz--;
                if (chk != 0) chk--;
                q.adr = {u.adr0, 2'b00};
                q.dat = 32'h0;
                q.we  = 0;
                if (c.csr[2]) begin de_req1.put(q); de_rsp1.get(s); end
                else          begin de_req0.put(q); de_rsp0.get(s); end
                if (s.ack && c.csr[4]) u.adr0 = wb_dma_next_adr(u.adr0, c.am0);
                if (s.err) break;
                d     = s.dat;
                q.adr = {u.adr1, 2'b00};
                q.dat = d;
                q.we  = 1;
                if (c.csr[1]) begin de_req1.put(q); de_rsp1.get(s); end
                else          begin de_req0.put(q); de_rsp0.get(s); end
                if (s.ack && c.csr[3]) u.adr1 = wb_dma_next_adr(u.adr1, c.am1);
                if (s.err) break;
                if ((tsz == 0 && !c.sz_inf) || (c.chk_sz != 0 && chk == 0)) break;
            end
            u.done   = (tsz == 0 && !c.sz_inf) || (c.chk_sz != 0 && chk == 0);
            u.tot_sz = tsz;
            u.all    = (tsz == 0 && !c.sz_inf);
            u.chk0   = (chk == 0);
            de_upds.put(u);
        end
    endtask
endclass
