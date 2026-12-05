// The lowering top for the DMA (dma-plan.md W5; fw-des's src/rtl recipe): a
// clock and a synchronous reset domain, and fw_wb_dma_bridge (the register
// file, the sync side and the engine it owns) with its pins left unbound.
// With fw-hdl-fe-sv's `lower` and `lower_run`, the bridge's
// step() code lowers as sync code, and its run() (the engine) as written;
// the engine's crossings are internal to the bridge. The pins are lifted to
// this top as in src/spl-rtl's fw_wb_dma_top_c (an input left open on a child
// is FW-E-IN-OPEN). The bridge's parameters are those of the eq bench
// (tests/eq/wb_dma_eq_tb.sv): rf_addr 4'hb, pri_sel 1, channels 0-3 with conf 4'hf;
// the emitted module is not parameterized.
`include "fw_hdl_macros.svh"

package fw_wb_dma_rtl_pkg;
    import fw_hdl_pkg::*;
    import fw_hdl_std_pkg::*;
    import fw_proto_wb_spl_pkg::*;
    import fw_wb_dma_spl_pkg::*;

    class fw_wb_dma_rtl_c extends fw_component;
        `fw_component_utils(fw_wb_dma_rtl_c)

        fw_clock_domain                  clk;
        fw_reset_domain                  rst;
        fw_input #(bit)                  reset;
        fw_mirror #(wb_bundle #(32, 32)) wb0s, wb1s;
        fw_bundle #(wb_bundle #(32, 32)) wb0m, wb1m;
        fw_input  #(bit [30:0])          dma_req, dma_nd, dma_rest;
        fw_output #(bit [30:0])          dma_ack;
        fw_output #(bit)                 inta, intb;
        fw_output #(bit)                 wb0s_rty, wb1s_rty;
        fw_input  #(bit)                 wb0m_rty, wb1m_rty;
        fw_wb_dma_bridge                 u_dma;

        virtual function void build();
            clk = fw_clock_domain::create("clk", this, fw_clock_kind::root(10ns));
            rst = fw_reset_domain::create("rst", this,
                                          fw_reset_kind::root(fw_reset_kind::SYNC, clk));
            fw_clock_domain::set(this, clk);
            fw_reset_domain::set(this, rst);
            reset    = fw_input #(bit)::create("reset", this);
            wb0s     = fw_mirror #(wb_bundle #(32, 32))::create("wb0s", this);
            wb1s     = fw_mirror #(wb_bundle #(32, 32))::create("wb1s", this);
            wb0m     = fw_bundle #(wb_bundle #(32, 32))::create("wb0m", this);
            wb1m     = fw_bundle #(wb_bundle #(32, 32))::create("wb1m", this);
            dma_req  = fw_input  #(bit [30:0])::create("dma_req", this);
            dma_nd   = fw_input  #(bit [30:0])::create("dma_nd", this);
            dma_rest = fw_input  #(bit [30:0])::create("dma_rest", this);
            dma_ack  = fw_output #(bit [30:0])::create("dma_ack", this);
            inta     = fw_output #(bit)::create("inta", this);
            intb     = fw_output #(bit)::create("intb", this);
            wb0s_rty = fw_output #(bit)::create("wb0s_rty", this);
            wb1s_rty = fw_output #(bit)::create("wb1s_rty", this);
            wb0m_rty = fw_input  #(bit)::create("wb0m_rty", this);
            wb1m_rty = fw_input  #(bit)::create("wb1m_rty", this);
            fw_param_override #(fw_wb_dma_bridge::params_t)::set(
                this, "u_dma", fw_wb_dma_bridge::mk_params(.rf_addr(4'hb), .pri_sel(2'h1),
                                                     .ch_conf(124'hffff)));
            u_dma    = fw_wb_dma_bridge::create("u_dma", this);
        endfunction

        virtual function void connect();
            rst.drive(reset);
            u_dma.wb0s.connect_up(wb0s);
            u_dma.wb1s.connect_up(wb1s);
            u_dma.wb0m.connect_up(wb0m);
            u_dma.wb1m.connect_up(wb1m);
            u_dma.wb0s_rty.connect(wb0s_rty);
            u_dma.wb1s_rty.connect(wb1s_rty);
            u_dma.wb0m_rty.connect(wb0m_rty);
            u_dma.wb1m_rty.connect(wb1m_rty);
            u_dma.inta.connect(inta);
            u_dma.intb.connect(intb);
            u_dma.dma_req.connect(dma_req);
            u_dma.dma_ack.connect(dma_ack);
            u_dma.dma_nd.connect(dma_nd);
            u_dma.dma_rest.connect(dma_rest);
        endfunction
    endclass
endpackage
