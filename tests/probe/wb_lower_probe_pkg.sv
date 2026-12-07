// Probe (construct assessment, item 4.2): what fw-hdl-fe-sv lowers of the
// kit's Wishbone layer (fw-proto-wb/src/wb_fw_hdl.svh). Four tops:
//   init_top  a wb_initiator alone; its export t left for the lowering top
//   tgt_top   a wb_target alone; its port p left unbound
//   eng_top   an engine whose run() makes accesses through a port bound to
//             a wb_initiator (the DMA engine's shape; P6 in fw-hdl's
//             run-lowering plan)
//   wa_top    the workaround: the engine extends wb_initiator and its run()
//             uses the crossings (std put/get) instead of access()
// Run: wb_lower_probe.py, next to this file.
`include "fw_hdl_macros.svh"

package wb_lower_probe_pkg;
    import fw_hdl_pkg::*;
    import fw_hdl_std_pkg::*;

    `include "wb_proto_if.svh"
    `include "wb_fw_hdl.svh"

    typedef wb_proto_if  #(32, 32) wb_api_t;
    typedef wb_bundle    #(32, 32) wb_bundle_t;
    typedef wb_initiator #(32, 32) wb_initiator_t;
    typedef wb_target    #(32, 32) wb_target_t;

    class init_top extends fw_component;
        `fw_component_utils(init_top)
        fw_clock_domain clk;
        fw_reset_domain rst;
        fw_bundle #(wb_bundle_t) wb;
        wb_initiator_t x;
        virtual function void build();
            clk = fw_clock_domain::create("clk", this, fw_clock_kind::root(10ns));
            fw_clock_domain::set(this, clk);
            rst = fw_reset_domain::create("rst", this, fw_reset_kind::root(fw_reset_kind::SYNC, clk));
            fw_reset_domain::set(this, rst);
            wb = fw_bundle #(wb_bundle_t)::create("wb", this);
            x = wb_initiator_t::create("x", this);
        endfunction
        virtual function void connect();
            x.pins.connect_up(wb);
        endfunction
    endclass

    class tgt_top extends fw_component;
        `fw_component_utils(tgt_top)
        fw_clock_domain clk;
        fw_reset_domain rst;
        fw_mirror #(wb_bundle_t) wb;
        wb_target_t x;
        virtual function void build();
            clk = fw_clock_domain::create("clk", this, fw_clock_kind::root(10ns));
            fw_clock_domain::set(this, clk);
            rst = fw_reset_domain::create("rst", this, fw_reset_kind::root(fw_reset_kind::SYNC, clk));
            fw_reset_domain::set(this, rst);
            wb = fw_mirror #(wb_bundle_t)::create("wb", this);
            x = wb_target_t::create("x", this);
        endfunction
        virtual function void connect();
            x.pins.connect_up(wb);
        endfunction
    endclass

    // Copies word 0 to word 1, forever: two accesses through p per pass.
    class eng_c extends fw_component implements fw_run_if;
        `fw_component_utils(eng_c)
        fw_port #(wb_api_t) p;
        virtual function void build();
            p = fw_port #(wb_api_t)::create("p", this);
        endfunction
        virtual task run();
            wb_api_t i = p.get_if();
            forever begin
                bit [31:0] d;
                bit [31:0] d2;
                bit        e;
                i.access(32'h0, 32'h0, 4'hf, 1'b0, d, e);
                i.access(32'h4, d, 4'hf, 1'b1, d2, e);
            end
        endtask
    endclass

    class eng_top extends fw_component;
        `fw_component_utils(eng_top)
        fw_clock_domain clk;
        fw_reset_domain rst;
        fw_bundle #(wb_bundle_t) wb;
        eng_c e;
        wb_initiator_t x;
        virtual function void build();
            clk = fw_clock_domain::create("clk", this, fw_clock_kind::root(10ns));
            fw_clock_domain::set(this, clk);
            rst = fw_reset_domain::create("rst", this, fw_reset_kind::root(fw_reset_kind::SYNC, clk));
            fw_reset_domain::set(this, rst);
            wb = fw_bundle #(wb_bundle_t)::create("wb", this);
            e = eng_c::create("e", this);
            x = wb_initiator_t::create("x", this);
        endfunction
        virtual function void connect();
            e.p.connect(x.t);
            x.pins.connect_up(wb);
        endfunction
    endclass

    // The workaround: the engine is the initiator. run() puts each request
    // in the initiator's own crossings (std put/get, which lower) instead of
    // calling access(); the initiator's comb()/step() drive the bus.
    class eng_init_c extends wb_initiator_t implements fw_run_if;
        `fw_component_utils(eng_init_c)
        virtual task run();
            forever begin
                req_t q;
                rsp_t s;
                bit [31:0] d;
                q.adr = 32'h0; q.dat = 32'h0; q.sel = 4'hf; q.we = 1'b0;
                reqs.put(q);
                rsps.get(s);
                d = s.dat;
                q.adr = 32'h4; q.dat = d; q.we = 1'b1;
                reqs.put(q);
                rsps.get(s);
            end
        endtask
    endclass

    class wa_top extends fw_component;
        `fw_component_utils(wa_top)
        fw_clock_domain clk;
        fw_reset_domain rst;
        fw_bundle #(wb_bundle_t) wb;
        eng_init_c x;
        virtual function void build();
            clk = fw_clock_domain::create("clk", this, fw_clock_kind::root(10ns));
            fw_clock_domain::set(this, clk);
            rst = fw_reset_domain::create("rst", this, fw_reset_kind::root(fw_reset_kind::SYNC, clk));
            fw_reset_domain::set(this, rst);
            wb = fw_bundle #(wb_bundle_t)::create("wb", this);
            x = eng_init_c::create("x", this);
        endfunction
        virtual function void connect();
            x.pins.connect_up(wb);
        endfunction
    endclass
endpackage
