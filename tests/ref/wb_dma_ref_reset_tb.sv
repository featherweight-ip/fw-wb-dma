// W0 smoke: the pinned reference (wb_dma_top at the bench configuration,
// dma-plan.md §2) builds under Verilator and comes out of reset idle: no
// master cycle, no slave response, no interrupt, no handshake acknowledge.
// The reference's own bench replaces this in W1 (ref-smoke).
module wb_dma_ref_reset_tb;
    localparam int CH = 4;

    logic clk_i = 0, rst_i = 1;   // rst_i is active high at the top (inverted inside)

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
    initial begin
        repeat (5) @(posedge clk_i);
        rst_i = 0;
        repeat (100) begin
            @(posedge clk_i);
            if (wb0_cyc_o || wb1_cyc_o || wb0_ack_o || wb1_ack_o
                    || wb0_err_o || wb1_err_o || inta_o || intb_o
                    || dma_ack_o != '0)
                n_err++;
        end
        if (n_err == 0) $display("[tb] PASS");
        else            $error("[tb] FAIL: %0d cycles not idle after reset", n_err);
        $finish;
    end
endmodule
