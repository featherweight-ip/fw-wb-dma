// New bus-error, stop and retry tests (testplan.md "Scenario table"),
// included in wb_dma_ref_tb after wb_dma_bench_t4.vh. One task per +test=<name>:
//
//   err_bus_rd_if0/if1, err_bus_wr_if0/if1
//                 B17, B21: err_i on a read (source) or a write (destination)
//                 access on WB0 or WB1 aborts the transfer: ERR and the error
//                 source CSR[20] set on the served channel (ch0 on if0, ch1 on
//                 if1), not DONE; with INE_ERR inta rises; the bus goes quiet;
//                 the words before the failing word are copied and progress
//                 is written back up to it (D26). The channel
//                 then runs a clean copy after EN 0 -> 1.
//   err_clear     B19: the first CSR read returns ERR and the error source and
//                 drops inta; the next reads 0 for both. Without INE_ERR the
//                 source is only read back (no inta).
//   err_reenable  B22: after an error the channel (EN still set) stays idle;
//                 reading CSR clears ERR but does not restart it; EN 0 -> 1
//                 then runs the whole transfer. Re-enabling with ERR still set
//                 is not tried (D16, excluded).
//   stop_busy     B17, B20: STOP written to the busy channel's CSR mid-transfer
//                 aborts it: ERR, error source, inta, bus quiet; TXSZ and
//                 ADR0/1 hold the progress at the end of a chunk and the words
//                 before it are copied (written back mid-chunk, D26). The
//                 aborted channel's EN is cleared before the next channel runs
//                 (D25). STOP on another channel (D12) is not tried.
//   pt_rty        B33: rty_i from the WB1 target during a pass-through access
//                 from the WB0 slave port comes back on wb0_rty_o (no ack, no
//                 write); after the target stops retrying the same access
//                 completes. Engine rty (D10) is excluded.

`define T5_STOP		(32'h1 << 9)
`define T5_ERR		(32'h1 << 12)
`define T5_SRC_ERR	(32'h1 << 20)

// Error on channel ch, with the bus quiet after it; csr returns CSR
task automatic t5_err_seen(input string what, input integer ch, output [31:0] csr);
	bit got;
	integer a;
	fx_wait_inta(40000, got);
	fx_check({what, " inta"}, got, 1);
	a = s0.accesses + s1.accesses;
	repeat(300)	@(posedge clk);
	fx_check({what, " bus quiet after the abort"}, s0.accesses + s1.accesses - a, 0);
	m0.wb_rd1(`REG_BASE + t2_choff(ch, 0), 4'hf, csr);
	fx_check({what, " ERR, DONE"}, csr & (`T5_ERR | `T2_DONE), `T5_ERR);
	fx_check({what, " error source"}, csr & `T5_SRC_ERR, `T5_SRC_ERR);
	fx_check({what, " EN stays set"}, csr & `FX_EN, `FX_EN);
	t2_checks = t2_checks + 4;
endtask

// Progress registers of channel ch after an abort of a tot-word copy src ->
// dst. They are written back mid-chunk (D26): ADR1 counts the writes that
// ended in ack, ADR0 the reads (at most one ahead of ADR1), TXSZ counts the
// words started (at most one ahead of ADR1; it includes a read that ended in
// err). Returns the words written (ADR1).
task automatic t5_progress(input string what, input integer ch, input [31:0] src,
		input [31:0] dst, input integer tot, input integer chunk, output integer done);
	reg [31:0] sz, a0, a1;
	integer w0, w1, ws;
	m0.wb_rd1(`REG_BASE + t2_choff(ch, 1), 4'hf, sz);
	m0.wb_rd1(`REG_BASE + t2_choff(ch, 2), 4'hf, a0);
	m0.wb_rd1(`REG_BASE + t2_choff(ch, 4), 4'hf, a1);
	ws = tot - sz[11:0];
	w0 = (a0 - src) >> 2;
	w1 = (a1 - dst) >> 2;
	done = w1;
	$display("%0s: TXSZ %h ADR0 %h ADR1 %h (words started %0d read %0d written %0d)",
		what, sz, a0, a1, ws, w0, w1);
	fx_check({what, " TXSZ in range"}, sz[11:0] > 0 && sz[11:0] <= tot, 1);
	fx_check({what, " ADR1 <= ADR0 <= ADR1 + 1"}, w1 <= w0 && w0 <= w1 + 1, 1);
	fx_check({what, " ADR0 <= TXSZ <= ADR1 + 1"}, w0 <= ws && ws <= w1 + 1, 1);
	t2_checks = t2_checks + 3;
endtask

// rd: error on a source read, else on a destination write; ifc: the bus with
// the error (the other end of the copy is on the other bus)
task automatic t5_err_bus(input string what, input bit rd, input bit ifc);
	integer ch, done;
	bit sif, dif;
	reg [31:0] csr, src, dst;
	ch = ifc;
	sif = rd ? ifc : !ifc;
	dif = !sif;
	src = 32'h1000;
	dst = 32'h8000;
	t2_wr(`INT_MASKA, 32'h0000_0003);
	$display("%0s: ch%0d wb%0d -> wb%0d, 64 words in chunks of 8, err at word 21 %0s",
		what, ch, sif, dif, rd ? "read" : "write");
	t3_fill(sif, src, dif, dst, 64);
	if(ifc)	s1.err_range((rd ? src : dst) + 21*4, (rd ? src : dst) + 21*4);
	else	s0.err_range((rd ? src : dst) + 21*4, (rd ? src : dst) + 21*4);
	t3_go(ch, src, dst, 64, 8, `FX_INC_SRC | `FX_INC_DST | `FX_INE_ERR | `FX_INE_DONE |
		(sif << 2) | (dif << 1));
	t5_err_seen(what, ch, csr);
	s0.err_clear;
	s1.err_clear;
	t5_progress(what, ch, src, dst, 64, 8, done);
	fx_check({what, " stopped at the error word"}, done, 21);
	t3_cmp({what, " words before the error"}, sif, src, dif, dst, done);
	m0.wb_rd1(`REG_BASE + `INT_SRCA, 4'hf, csr);
	fx_check({what, " INT_SRCA cleared by the CSR read"}, csr & 3, 0);

	$display("%0s: clean copy on ch%0d after EN 0 -> 1", what, ch);
	t3_fill(sif, src, dif, dst, 64);
	t3_go(ch, src, dst, 64, 8, `FX_INC_SRC | `FX_INC_DST | `FX_INE_ERR | `FX_INE_DONE |
		(sif << 2) | (dif << 1));
	t3_done({what, " clean"}, ch, csr);
	fx_check({what, " clean no ERR"}, csr & (`T5_ERR | `T5_SRC_ERR), 0);
	t3_cmp({what, " clean"}, sif, src, dif, dst, 64);
	t2_checks = t2_checks + 2;
	t2_report;
endtask

task automatic err_bus_rd_if0;	t5_err_bus("err_bus_rd_if0", 1, 0);	endtask
task automatic err_bus_rd_if1;	t5_err_bus("err_bus_rd_if1", 1, 1);	endtask
task automatic err_bus_wr_if0;	t5_err_bus("err_bus_wr_if0", 0, 0);	endtask
task automatic err_bus_wr_if1;	t5_err_bus("err_bus_wr_if1", 0, 1);	endtask

task automatic err_clear;
	reg [31:0] csr;
	integer i, e0;

	t2_wr(`INT_MASKA, 32'h0000_0001);
	$display("err_clear: ch0 32 words, err on source word 3, INE_ERR");
	t3_fill(0, 32'h1000, 0, 32'h8000, 32);
	s0.err_range(32'h1000 + 3*4, 32'h1000 + 3*4);
	t3_go(0, 32'h1000, 32'h8000, 32, 4, `FX_INC_SRC | `FX_INC_DST | `FX_INE_ERR);
	t5_err_seen("err_clear", 0, csr);
	s0.err_clear;
	repeat(4)	@(posedge clk);
	fx_check("err_clear inta dropped by the CSR read", inta_o, 0);
	for(i=0;i<2;i=i+1)
	   begin
		m0.wb_rd1(`REG_BASE + `CH0_CSR, 4'hf, csr);
		fx_check("err_clear ERR and source read 0 after the first read",
			csr & (`T5_ERR | `T5_SRC_ERR), 0);
		t2_checks = t2_checks + 1;
	   end

	$display("err_clear: the same without INE_ERR: no inta, source read back");
	t3_fill(0, 32'h1000, 0, 32'h8000, 32);
	e0 = s0.errs;
	s0.err_range(32'h1000 + 3*4, 32'h1000 + 3*4);
	t3_go(0, 32'h1000, 32'h8000, 32, 4, `FX_INC_SRC | `FX_INC_DST | `FX_INE_DONE);
	i = 0;
	while(s0.errs == e0 && i < 5000)	begin @(posedge clk); i = i + 1; end
	repeat(300)	@(posedge clk);
	s0.err_clear;
	fx_check("err_clear no inta without INE_ERR", inta_o, 0);
	m0.wb_rd1(`REG_BASE + `CH0_CSR, 4'hf, csr);
	fx_check("err_clear ERR and source without INE_ERR",
		csr & (`T5_ERR | `T5_SRC_ERR | `T2_DONE), `T5_ERR | `T5_SRC_ERR);
	m0.wb_rd1(`REG_BASE + `CH0_CSR, 4'hf, csr);
	fx_check("err_clear second read", csr & (`T5_ERR | `T5_SRC_ERR), 0);
	t2_checks = t2_checks + 3;
	t2_report;
endtask

task automatic err_reenable;
	reg [31:0] csr;
	integer a;

	t2_wr(`INT_MASKA, 32'h0000_0001);
	$display("err_reenable: ch0 32 words, err on destination word 9");
	t3_fill(0, 32'h1000, 0, 32'h8000, 32);
	s0.err_range(32'h8000 + 9*4, 32'h8000 + 9*4);
	t3_go(0, 32'h1000, 32'h8000, 32, 4, `FX_INC_SRC | `FX_INC_DST | `FX_INE_ERR |
		`FX_INE_DONE);
	t5_err_seen("err_reenable", 0, csr);
	s0.err_clear;
	a = s0.accesses;
	repeat(500)	@(posedge clk);
	fx_check("err_reenable idle after the CSR read (EN still set)", s0.accesses - a, 0);
	m0.wb_rd1(`REG_BASE + `CH0_CSR, 4'hf, csr);
	fx_check("err_reenable ERR clear, EN set", csr & (`T5_ERR | `FX_EN), `FX_EN);
	$display("err_reenable: EN 0 -> 1 with the registers reprogrammed");
	t3_fill(0, 32'h1000, 0, 32'h8000, 32);
	t3_go(0, 32'h1000, 32'h8000, 32, 4, `FX_INC_SRC | `FX_INC_DST | `FX_INE_ERR |
		`FX_INE_DONE);
	t3_done("err_reenable", 0, csr);
	fx_check("err_reenable no ERR", csr & (`T5_ERR | `T5_SRC_ERR), 0);
	t3_cmp("err_reenable", 0, 32'h1000, 0, 32'h8000, 32);
	t2_checks = t2_checks + 3;
	t2_report;
endtask

task automatic stop_busy;
	reg [31:0] csr;
	integer a, n, done, ch;

	for(ch=0;ch<2;ch=ch+1)
	   begin
		t2_wr(`INT_MASKA, 32'h0000_0003);
		$display("stop_busy: ch%0d 256 words in chunks of 8, STOP after 80 accesses", ch);
		t3_fill(0, 32'h1000, 0, 32'h8000, 256);
		t3_go(ch, 32'h1000, 32'h8000, 256, 8, `FX_INC_SRC | `FX_INC_DST | `FX_INE_ERR |
			`FX_INE_DONE);
		n = 0;
		a = s0.accesses;
		while(s0.accesses - a < 80 && n < 20000)	begin @(posedge clk); n = n + 1; end
		t2_wr(t2_choff(ch, 0), `FX_EN | `FX_INC_SRC | `FX_INC_DST | `FX_INE_ERR |
			`FX_INE_DONE | `T5_STOP);
		t5_err_seen("stop_busy", ch, csr);
		t5_progress("stop_busy", ch, 32'h1000, 32'h8000, 256, 8, done);
		fx_check("stop_busy mid-transfer", done > 0 && done < 256, 1);
		t3_cmp("stop_busy words done", 0, 32'h1000, 0, 32'h8000, done);
		t2_checks = t2_checks + 1;
		// D25: an aborted channel left enabled holds off the others on the
		// reference, so software clears EN after an abort
		t2_wr(t2_choff(ch, 0), 32'h0);
	   end

	$display("stop_busy: clean copy on ch0 afterwards");
	t3_fill(0, 32'h1000, 0, 32'h8000, 32);
	t3_go(0, 32'h1000, 32'h8000, 32, 8, `FX_INC_SRC | `FX_INC_DST | `FX_INE_DONE);
	t3_done("stop_busy clean", 0, csr);
	t3_cmp("stop_busy clean", 0, 32'h1000, 0, 32'h8000, 32);
	t2_report;
endtask

// One access from the WB0 slave-port master m0, ended by ack, err or rty
// (m0.wb_rd1/wb_wr1 wait for ack or err only). Drives m0's bus registers.
task automatic t5_m0_acc(input [31:0] a, input bit we, input [31:0] wd,
		output [2:0] how, output [31:0] rd);
	@(posedge clk);
	#1;
	m0.adr = a;
	m0.dout = wd;
	m0.we = we;
	m0.sel = 4'hf;
	m0.cyc = 1;
	m0.stb = 1;
	@(posedge clk);
	while(!(wb0_ack_o | wb0_err_o | wb0_rty_o))	@(posedge clk);
	how = {wb0_ack_o, wb0_err_o, wb0_rty_o};
	rd = wb0m_data_o;
	#1;
	m0.cyc = 0;
	m0.stb = 0;
	m0.adr = 32'hffff_ffff;
	m0.we = 1'hx;
	m0.sel = 4'hx;
	m0.dout = 32'hxxxx_xxxx;
endtask

task automatic pt_rty;
	reg [2:0] how;
	reg [31:0] d;
	integer r0;

	$display("pt_rty: WB0 slave-port accesses to WB1 memory 0x2000, target retries 0x2004");
	t3_mwr(1, 32'h2000, 32'h1111_2222);
	t3_mwr(1, 32'h2004, 32'h3333_4444);
	t5_m0_acc(32'h2000, 0, 0, how, d);
	fx_check("pt_rty plain read acked", how, 3'b100);
	fx_check("pt_rty plain read data", d, 32'h1111_2222);
	s1.rty_range(32'h2004, 32'h2004);
	r0 = s1.rtys;
	t5_m0_acc(32'h2004, 0, 0, how, d);
	fx_check("pt_rty read ends in rty", how, 3'b001);
	t5_m0_acc(32'h2004, 1, 32'h5555_6666, how, d);
	fx_check("pt_rty write ends in rty", how, 3'b001);
	fx_check("pt_rty target saw two rty", s1.rtys - r0, 2);
	fx_check("pt_rty write was not done", t3_mrd(1, 32'h2004), 32'h3333_4444);
	s1.rty_clear;
	t5_m0_acc(32'h2004, 1, 32'h5555_6666, how, d);
	fx_check("pt_rty write acked once retries stop", how, 3'b100);
	repeat(2)	@(posedge clk);
	fx_check("pt_rty write done", t3_mrd(1, 32'h2004), 32'h5555_6666);
	t5_m0_acc(32'h2004, 0, 0, how, d);
	fx_check("pt_rty read acked once retries stop", how, 3'b100);
	fx_check("pt_rty read data", d, 32'h5555_6666);
	t2_checks = t2_checks + 10;
	t2_report;
endtask
