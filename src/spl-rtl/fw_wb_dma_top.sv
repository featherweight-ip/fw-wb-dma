// The fw-hdl DMA on wb_dma_top's pins (freecores wb_dma, src/ref): the same
// module parameters in the same order, and the same ports, names and widths,
// so a bench instantiates either (tests/ref/wb_dma_ref_tb.sv, +define+
// WB_DMA_DUT=fw_wb_dma_top).
//
// The class side runs on fw-hdl-rt-sv: fw_wb_dma_top_c holds the two slave
// ports (mirrors), the two master ports (bundles), the handshake and
// interrupt pins, and the blocks; fw_pin_bridge joins each class signal to a
// module pin, and the clock pin drives the class clock domain. Today the only
// block is the bridge (fw_wb_dma_bridge) with the register file and data
// engine it owns, which also drives inta_o/intb_o and the hardware handshake
// (dma_req_i/dma_ack_o). Simulation only; one instance per
// simulation (it is rt-sv's root, "top"), as fw-des's fw_des_top.
`include "fw_hdl_macros.svh"

package fw_wb_dma_top_pkg;
    import fw_hdl_pkg::*;
    import fw_hdl_std_pkg::*;
    import fw_proto_wb_spl_pkg::*;
    import fw_wb_dma_spl_pkg::*;

    class fw_wb_dma_top_c extends fw_component;
        `fw_component_utils(fw_wb_dma_top_c)

        // From the pin module, before elaboration: its rf_addr, pri_sel and
        // chN_conf parameters.
        static bit [3:0]       rf_addr;
        static bit [1:0]       pri_sel;
        static bit [30:0][3:0] ch_conf;

        fw_clock_domain                  clk;
        fw_reset_domain                  rst;
        fw_input #(bit)                  reset;
        fw_mirror #(wb_bundle #(32, 32)) wb0s, wb1s;
        fw_bundle #(wb_bundle #(32, 32)) wb0m, wb1m;
        fw_input  #(bit [30:0])          dma_req, dma_nd, dma_rest;
        fw_output #(bit [30:0])          dma_ack;
        fw_output #(bit)                 inta, intb;
        // rty is not in the kit's bundle; the pins reach the bridge's ports here.
        fw_output #(bit)                 wb0s_rty, wb1s_rty;
        fw_input  #(bit)                 wb0m_rty, wb1m_rty;

        fw_wb_dma_bridge                 u_br;

        virtual function void build();
            // The period is unused: the clock pin's bridge drives the domain.
            clk      = fw_clock_domain::create("clk", this, fw_clock_kind::root(10ns));
            rst      = fw_reset_domain::create("rst", this,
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
                this, "u_br", fw_wb_dma_bridge::mk_params(.rf_addr(rf_addr), .pri_sel(pri_sel),
                                                    .ch_conf(ch_conf)));
            u_br     = fw_wb_dma_bridge::create("u_br", this);
        endfunction

        virtual function void connect();
            rst.drive(reset);
            u_br.wb0s.connect_up(wb0s);
            u_br.wb1s.connect_up(wb1s);
            u_br.wb0m.connect_up(wb0m);
            u_br.wb1m.connect_up(wb1m);
            u_br.wb0s_rty.connect(wb0s_rty);
            u_br.wb1s_rty.connect(wb1s_rty);
            u_br.wb0m_rty.connect(wb0m_rty);
            u_br.wb1m_rty.connect(wb1m_rty);
            u_br.inta.connect(inta);
            u_br.intb.connect(intb);
            u_br.dma_req.connect(dma_req);
            u_br.dma_ack.connect(dma_ack);
            u_br.dma_nd.connect(dma_nd);
            u_br.dma_rest.connect(dma_rest);
        endfunction
    endclass
endpackage

module fw_wb_dma_top
    import fw_hdl_pkg::*;
    import fw_wb_dma_top_pkg::*;
#(
    parameter       rf_addr  = 0,
    parameter [1:0] pri_sel  = 2'h0,
    parameter       ch_count = 1,
    parameter [3:0] ch0_conf = 4'h1,
    parameter [3:0] ch1_conf = 4'h0,
    parameter [3:0] ch2_conf = 4'h0,
    parameter [3:0] ch3_conf = 4'h0,
    parameter [3:0] ch4_conf = 4'h0,
    parameter [3:0] ch5_conf = 4'h0,
    parameter [3:0] ch6_conf = 4'h0,
    parameter [3:0] ch7_conf = 4'h0,
    parameter [3:0] ch8_conf = 4'h0,
    parameter [3:0] ch9_conf = 4'h0,
    parameter [3:0] ch10_conf = 4'h0,
    parameter [3:0] ch11_conf = 4'h0,
    parameter [3:0] ch12_conf = 4'h0,
    parameter [3:0] ch13_conf = 4'h0,
    parameter [3:0] ch14_conf = 4'h0,
    parameter [3:0] ch15_conf = 4'h0,
    parameter [3:0] ch16_conf = 4'h0,
    parameter [3:0] ch17_conf = 4'h0,
    parameter [3:0] ch18_conf = 4'h0,
    parameter [3:0] ch19_conf = 4'h0,
    parameter [3:0] ch20_conf = 4'h0,
    parameter [3:0] ch21_conf = 4'h0,
    parameter [3:0] ch22_conf = 4'h0,
    parameter [3:0] ch23_conf = 4'h0,
    parameter [3:0] ch24_conf = 4'h0,
    parameter [3:0] ch25_conf = 4'h0,
    parameter [3:0] ch26_conf = 4'h0,
    parameter [3:0] ch27_conf = 4'h0,
    parameter [3:0] ch28_conf = 4'h0,
    parameter [3:0] ch29_conf = 4'h0,
    parameter [3:0] ch30_conf = 4'h0
) (
    input                 clk_i,
    input                 rst_i,

    // WISHBONE interface 0: slave, then master
    input  [31:0]         wb0s_data_i,
    output [31:0]         wb0s_data_o,
    input  [31:0]         wb0_addr_i,
    input  [3:0]          wb0_sel_i,
    input                 wb0_we_i,
    input                 wb0_cyc_i,
    input                 wb0_stb_i,
    output                wb0_ack_o,
    output                wb0_err_o,
    output                wb0_rty_o,
    input  [31:0]         wb0m_data_i,
    output [31:0]         wb0m_data_o,
    output [31:0]         wb0_addr_o,
    output [3:0]          wb0_sel_o,
    output                wb0_we_o,
    output                wb0_cyc_o,
    output                wb0_stb_o,
    input                 wb0_ack_i,
    input                 wb0_err_i,
    input                 wb0_rty_i,

    // WISHBONE interface 1: slave, then master
    input  [31:0]         wb1s_data_i,
    output [31:0]         wb1s_data_o,
    input  [31:0]         wb1_addr_i,
    input  [3:0]          wb1_sel_i,
    input                 wb1_we_i,
    input                 wb1_cyc_i,
    input                 wb1_stb_i,
    output                wb1_ack_o,
    output                wb1_err_o,
    output                wb1_rty_o,
    input  [31:0]         wb1m_data_i,
    output [31:0]         wb1m_data_o,
    output [31:0]         wb1_addr_o,
    output [3:0]          wb1_sel_o,
    output                wb1_we_o,
    output                wb1_cyc_o,
    output                wb1_stb_o,
    input                 wb1_ack_i,
    input                 wb1_err_i,
    input                 wb1_rty_i,

    // Misc
    input  [ch_count-1:0] dma_req_i,
    input  [ch_count-1:0] dma_nd_i,
    output [ch_count-1:0] dma_ack_o,
    input  [ch_count-1:0] dma_rest_i,
    output                inta_o,
    output                intb_o
);
    typedef bit [31:0] u32_t;
    typedef bit [30:0] u31_t;
    typedef bit [3:0]  u4_t;

    fw_pin_bridge #(bit, "top.clk")   b_clk (.i(clk_i), .o());
    fw_pin_bridge #(bit, "top.reset") b_rst (.i(rst_i), .o());

    // Slave 0 (wb0s) and master 0 (wb0m). The reference names the data pins
    // after the far end: wb0m_data_* is the slave port's data (from the bus
    // master), wb0s_data_* the master port's (to the bus slave); likewise wb1.
    fw_pin_bridge #(u32_t, "top.wb0s.adr")   b_s0_adr (.i(wb0_addr_i),  .o());
    fw_pin_bridge #(u32_t, "top.wb0s.dat_w") b_s0_dw  (.i(wb0m_data_i), .o());
    fw_pin_bridge #(u4_t,  "top.wb0s.sel")   b_s0_sel (.i(wb0_sel_i),   .o());
    fw_pin_bridge #(bit,   "top.wb0s.we")    b_s0_we  (.i(wb0_we_i),    .o());
    fw_pin_bridge #(bit,   "top.wb0s.cyc")   b_s0_cyc (.i(wb0_cyc_i),   .o());
    fw_pin_bridge #(bit,   "top.wb0s.stb")   b_s0_stb (.i(wb0_stb_i),   .o());
    fw_pin_bridge #(u32_t, "top.wb0s.dat_r") b_s0_dr  (.i('0),   .o(wb0m_data_o));
    fw_pin_bridge #(bit,   "top.wb0s.ack")   b_s0_ack (.i(1'b0), .o(wb0_ack_o));
    fw_pin_bridge #(bit,   "top.wb0s.err")   b_s0_err (.i(1'b0), .o(wb0_err_o));
    fw_pin_bridge #(bit,   "top.wb0s_rty") b_s0_rty (.i(1'b0), .o(wb0_rty_o));
    fw_pin_bridge #(u32_t, "top.wb0m.adr")   b_m0_adr (.i('0),   .o(wb0_addr_o));
    fw_pin_bridge #(u32_t, "top.wb0m.dat_w") b_m0_dw  (.i('0),   .o(wb0s_data_o));
    fw_pin_bridge #(u4_t,  "top.wb0m.sel")   b_m0_sel (.i('0),   .o(wb0_sel_o));
    fw_pin_bridge #(bit,   "top.wb0m.we")    b_m0_we  (.i(1'b0), .o(wb0_we_o));
    fw_pin_bridge #(bit,   "top.wb0m.cyc")   b_m0_cyc (.i(1'b0), .o(wb0_cyc_o));
    fw_pin_bridge #(bit,   "top.wb0m.stb")   b_m0_stb (.i(1'b0), .o(wb0_stb_o));
    fw_pin_bridge #(u32_t, "top.wb0m.dat_r") b_m0_dr  (.i(wb0s_data_i), .o());
    fw_pin_bridge #(bit,   "top.wb0m.ack")   b_m0_ack (.i(wb0_ack_i),   .o());
    fw_pin_bridge #(bit,   "top.wb0m.err")   b_m0_err (.i(wb0_err_i),   .o());
    fw_pin_bridge #(bit,   "top.wb0m_rty") b_m0_rty (.i(wb0_rty_i), .o());

    // Slave 1 (wb1s) and master 1 (wb1m).
    fw_pin_bridge #(u32_t, "top.wb1s.adr")   b_s1_adr (.i(wb1_addr_i),  .o());
    fw_pin_bridge #(u32_t, "top.wb1s.dat_w") b_s1_dw  (.i(wb1m_data_i), .o());
    fw_pin_bridge #(u4_t,  "top.wb1s.sel")   b_s1_sel (.i(wb1_sel_i),   .o());
    fw_pin_bridge #(bit,   "top.wb1s.we")    b_s1_we  (.i(wb1_we_i),    .o());
    fw_pin_bridge #(bit,   "top.wb1s.cyc")   b_s1_cyc (.i(wb1_cyc_i),   .o());
    fw_pin_bridge #(bit,   "top.wb1s.stb")   b_s1_stb (.i(wb1_stb_i),   .o());
    fw_pin_bridge #(u32_t, "top.wb1s.dat_r") b_s1_dr  (.i('0),   .o(wb1m_data_o));
    fw_pin_bridge #(bit,   "top.wb1s.ack")   b_s1_ack (.i(1'b0), .o(wb1_ack_o));
    fw_pin_bridge #(bit,   "top.wb1s.err")   b_s1_err (.i(1'b0), .o(wb1_err_o));
    fw_pin_bridge #(bit,   "top.wb1s_rty") b_s1_rty (.i(1'b0), .o(wb1_rty_o));
    fw_pin_bridge #(u32_t, "top.wb1m.adr")   b_m1_adr (.i('0),   .o(wb1_addr_o));
    fw_pin_bridge #(u32_t, "top.wb1m.dat_w") b_m1_dw  (.i('0),   .o(wb1s_data_o));
    fw_pin_bridge #(u4_t,  "top.wb1m.sel")   b_m1_sel (.i('0),   .o(wb1_sel_o));
    fw_pin_bridge #(bit,   "top.wb1m.we")    b_m1_we  (.i(1'b0), .o(wb1_we_o));
    fw_pin_bridge #(bit,   "top.wb1m.cyc")   b_m1_cyc (.i(1'b0), .o(wb1_cyc_o));
    fw_pin_bridge #(bit,   "top.wb1m.stb")   b_m1_stb (.i(1'b0), .o(wb1_stb_o));
    fw_pin_bridge #(u32_t, "top.wb1m.dat_r") b_m1_dr  (.i(wb1s_data_i), .o());
    fw_pin_bridge #(bit,   "top.wb1m.ack")   b_m1_ack (.i(wb1_ack_i),   .o());
    fw_pin_bridge #(bit,   "top.wb1m.err")   b_m1_err (.i(wb1_err_i),   .o());
    fw_pin_bridge #(bit,   "top.wb1m_rty") b_m1_rty (.i(wb1_rty_i), .o());

    // Handshake and interrupts, at the class's 31 channels.
    u31_t dma_ack;
    fw_pin_bridge #(u31_t, "top.dma_req")  b_req  (.i(u31_t'(dma_req_i)),  .o());
    fw_pin_bridge #(u31_t, "top.dma_nd")   b_nd   (.i(u31_t'(dma_nd_i)),   .o());
    fw_pin_bridge #(u31_t, "top.dma_rest") b_rest (.i(u31_t'(dma_rest_i)), .o());
    fw_pin_bridge #(u31_t, "top.dma_ack")  b_ack  (.i('0),   .o(dma_ack));
    fw_pin_bridge #(bit,   "top.inta")     b_inta (.i(1'b0), .o(inta_o));
    fw_pin_bridge #(bit,   "top.intb")     b_intb (.i(1'b0), .o(intb_o));
    assign dma_ack_o = dma_ack[ch_count-1:0];

    fw_wb_dma_top_c t;

    initial begin
        fw_wb_dma_top_c::rf_addr = rf_addr;
        fw_wb_dma_top_c::pri_sel = pri_sel;
        fw_wb_dma_top_c::ch_conf = {ch30_conf, ch29_conf, ch28_conf, ch27_conf, ch26_conf,
            ch25_conf, ch24_conf, ch23_conf, ch22_conf, ch21_conf, ch20_conf, ch19_conf,
            ch18_conf, ch17_conf, ch16_conf, ch15_conf, ch14_conf, ch13_conf, ch12_conf,
            ch11_conf, ch10_conf, ch9_conf, ch8_conf, ch7_conf, ch6_conf, ch5_conf,
            ch4_conf, ch3_conf, ch2_conf, ch1_conf, ch0_conf};
        t = fw_wb_dma_top_c::create("top", null);
        if (__fw_rt::elaborate(t) != 0) begin
            foreach (__fw_rt::diags[i])
                $display("D %s %s", __fw_rt::diags[i].id, __fw_rt::diags[i].path);
            $fatal(1, "fw_wb_dma_top: elaboration failed");
        end
    end
endmodule
