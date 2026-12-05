// fw_wb_dma_rtl_top (W5c2): the lowered DMA (fw_wb_dma_lowered, emitted by
// the `rtl` task) on fw_wb_dma_top's parameters and pins, so a bench can put
// it in place of the fw-hdl top. The emitted module is not parameterized: it
// bakes the eq bench's values (rf_addr 4'hb, pri_sel 1, ch0-3_conf 4'hf; see
// fw_wb_dma_rtl_pkg.sv), so the parameters here only size the dma_* pins.
module fw_wb_dma_rtl_top #(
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
    wire [30:0] dma_ack;
    assign dma_ack_o = dma_ack[ch_count-1:0];

    fw_wb_dma_lowered u (
        .clk(clk_i), .reset(rst_i),
        .wb0s_adr(wb0_addr_i), .wb0s_dat_w(wb0m_data_i), .wb0s_sel(wb0_sel_i),
        .wb0s_we(wb0_we_i), .wb0s_cyc(wb0_cyc_i), .wb0s_stb(wb0_stb_i),
        .wb0s_dat_r(wb0m_data_o), .wb0s_ack(wb0_ack_o), .wb0s_err(wb0_err_o),
        .wb1s_adr(wb1_addr_i), .wb1s_dat_w(wb1m_data_i), .wb1s_sel(wb1_sel_i),
        .wb1s_we(wb1_we_i), .wb1s_cyc(wb1_cyc_i), .wb1s_stb(wb1_stb_i),
        .wb1s_dat_r(wb1m_data_o), .wb1s_ack(wb1_ack_o), .wb1s_err(wb1_err_o),
        .wb0m_adr(wb0_addr_o), .wb0m_dat_w(wb0s_data_o), .wb0m_sel(wb0_sel_o),
        .wb0m_we(wb0_we_o), .wb0m_cyc(wb0_cyc_o), .wb0m_stb(wb0_stb_o),
        .wb0m_dat_r(wb0s_data_i), .wb0m_ack(wb0_ack_i), .wb0m_err(wb0_err_i),
        .wb1m_adr(wb1_addr_o), .wb1m_dat_w(wb1s_data_o), .wb1m_sel(wb1_sel_o),
        .wb1m_we(wb1_we_o), .wb1m_cyc(wb1_cyc_o), .wb1m_stb(wb1_stb_o),
        .wb1m_dat_r(wb1s_data_i), .wb1m_ack(wb1_ack_i), .wb1m_err(wb1_err_i),
        .dma_req(31'(dma_req_i)), .dma_nd(31'(dma_nd_i)), .dma_rest(31'(dma_rest_i)),
        .dma_ack(dma_ack), .inta(inta_o), .intb(intb_o),
        .wb0s_rty(wb0_rty_o), .wb1s_rty(wb1_rty_o),
        .wb0m_rty(wb0_rty_i), .wb1m_rty(wb1_rty_i)
    );
endmodule
