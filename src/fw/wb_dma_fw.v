// wb_dma_fw: the fw-hdl wb_dma (wb_dma_fw_core, generated from
// wb_dma_fw_pkg.sv) behind wb_dma_top's parameters and pins, so a bench
// built with +define+WB_DMA_DUT=wb_dma_fw instances it in place of the
// reference. Increment I1: rf_addr is fixed at 4'hb in the fw-hdl source
// (wb_dma_fw_pkg::RF_ADDR); the channel parameters are not used yet.
module wb_dma_fw #(
	parameter	rf_addr = 4'hb,
	parameter [1:0]	pri_sel = 2'h0,
	parameter	ch_count = 1,
	parameter [3:0]	ch0_conf = 4'h1,
	parameter [3:0]	ch1_conf = 4'h0,
	parameter [3:0]	ch2_conf = 4'h0,
	parameter [3:0]	ch3_conf = 4'h0
	) (
	input		clk_i, rst_i,
	input  [31:0]	wb0s_data_i, wb0_addr_i,
	output [31:0]	wb0s_data_o,
	input  [3:0]	wb0_sel_i,
	input		wb0_we_i, wb0_cyc_i, wb0_stb_i,
	output		wb0_ack_o, wb0_err_o, wb0_rty_o,
	input  [31:0]	wb0m_data_i,
	output [31:0]	wb0m_data_o, wb0_addr_o,
	output [3:0]	wb0_sel_o,
	output		wb0_we_o, wb0_cyc_o, wb0_stb_o,
	input		wb0_ack_i, wb0_err_i, wb0_rty_i,
	input  [31:0]	wb1s_data_i, wb1_addr_i,
	output [31:0]	wb1s_data_o,
	input  [3:0]	wb1_sel_i,
	input		wb1_we_i, wb1_cyc_i, wb1_stb_i,
	output		wb1_ack_o, wb1_err_o, wb1_rty_o,
	input  [31:0]	wb1m_data_i,
	output [31:0]	wb1m_data_o, wb1_addr_o,
	output [3:0]	wb1_sel_o,
	output		wb1_we_o, wb1_cyc_o, wb1_stb_o,
	input		wb1_ack_i, wb1_err_i, wb1_rty_i,
	input  [ch_count-1:0]	dma_req_i, dma_nd_i, dma_rest_i,
	output [ch_count-1:0]	dma_ack_o,
	output		inta_o, intb_o
	);

initial if (rf_addr != 4'hb)
	$display("ERROR: wb_dma_fw: rf_addr %h is not supported (fixed at b)", rf_addr);

// The core has four handshake channels; pins beyond ch_count read 0.
wire [3:0]	req4 = dma_req_i, nd4 = dma_nd_i, rest4 = dma_rest_i;
wire [3:0]	ack4;
wire [31:0]	ack32 = {28'h0, ack4};
assign dma_ack_o = ack32[ch_count-1:0];

wb_dma_fw_core u_core(
	.clk(clk_i), .rst_i(rst_i),
	.wb0s_data_i(wb0s_data_i), .wb0_addr_i(wb0_addr_i), .wb0_sel_i(wb0_sel_i),
	.wb0_we_i(wb0_we_i), .wb0_cyc_i(wb0_cyc_i), .wb0_stb_i(wb0_stb_i),
	.wb0s_data_o(wb0s_data_o), .wb0_ack_o(wb0_ack_o), .wb0_err_o(wb0_err_o),
	.wb0_rty_o(wb0_rty_o),
	.wb0m_data_o(wb0m_data_o), .wb0_addr_o(wb0_addr_o), .wb0_sel_o(wb0_sel_o),
	.wb0_we_o(wb0_we_o), .wb0_cyc_o(wb0_cyc_o), .wb0_stb_o(wb0_stb_o),
	.wb0m_data_i(wb0m_data_i), .wb0_ack_i(wb0_ack_i), .wb0_err_i(wb0_err_i),
	.wb0_rty_i(wb0_rty_i),
	.wb1s_data_i(wb1s_data_i), .wb1_addr_i(wb1_addr_i), .wb1_sel_i(wb1_sel_i),
	.wb1_we_i(wb1_we_i), .wb1_cyc_i(wb1_cyc_i), .wb1_stb_i(wb1_stb_i),
	.wb1s_data_o(wb1s_data_o), .wb1_ack_o(wb1_ack_o), .wb1_err_o(wb1_err_o),
	.wb1_rty_o(wb1_rty_o),
	.wb1m_data_o(wb1m_data_o), .wb1_addr_o(wb1_addr_o), .wb1_sel_o(wb1_sel_o),
	.wb1_we_o(wb1_we_o), .wb1_cyc_o(wb1_cyc_o), .wb1_stb_o(wb1_stb_o),
	.wb1m_data_i(wb1m_data_i), .wb1_ack_i(wb1_ack_i), .wb1_err_i(wb1_err_i),
	.wb1_rty_i(wb1_rty_i),
	.dma_req_i(req4), .dma_nd_i(nd4), .dma_rest_i(rest4), .dma_ack_o(ack4),
	.inta_o(inta_o), .intb_o(intb_o)
	);

endmodule
