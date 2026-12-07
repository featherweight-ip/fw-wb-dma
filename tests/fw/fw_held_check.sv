// The wb_dma held-crossing contract (packages/fw-hdl/docs/design/
// held-crossing.md "Checking the contract"), sim only, RTL views of the
// single shape: while the engine is busy, the settings of its channel that
// run() reads after the start (regs_c c_st, muxed by e_ch) do not change.
// adr0/adr1/sz/ld and CSR[4:1] are read only at the start: a descriptor load
// rewrites them while busy, so they are not checked. A failure stops the run
// (the image is built with --no-assert, so no SVA).
module fw_held_check(
    input logic clk,
    input logic rst,
    input logic busy,
    input logic [1:0] e_ch,
    input wb_dma_fw_core_types_pkg::eng_start_t c_st);
    logic busy_q = 1'b0;
    logic [1:0] ch_q;
    wb_dma_fw_core_types_pkg::eng_start_t st_q;
    always @(posedge clk) begin
        if (!rst && busy && busy_q && e_ch == ch_q
            && (c_st.am0 != st_q.am0 || c_st.am1 != st_q.am1
                || c_st.chk != st_q.chk || c_st.wrb != st_q.wrb
                || c_st.ptr != st_q.ptr))
            $fatal(1, "FAIL: held: channel %0d settings changed while busy", e_ch);
        busy_q <= !rst && busy;
        ch_q <= e_ch;
        st_q <= c_st;
    end
endmodule

bind regs_c fw_held_check u_held_check(.clk(clk), .rst(rst), .busy(busy),
                                       .e_ch(e_ch), .c_st(c_st));
