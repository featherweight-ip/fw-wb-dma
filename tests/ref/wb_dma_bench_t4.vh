// New handshake, arbitration, interrupt and pause tests (testplan.md
// "Scenario table"), included in wb_dma_ref_tb after wb_dma_bench_t3.vh. One
// task per +test=<name>:
//
//   hw_nd_noreq   B10: nd pulsed with req low. In a descriptor that is not
//                 the last, DESC bit 0 (pointer valid) clears and the next
//                 request loads the next descriptor (the rest is skipped);
//                 in the EOL descriptor the channel ends: DONE, EN=0, inta.
//   arb_chunk     B13: two channels at one priority alternate a chunk at a
//                 time; a higher-priority channel armed mid-transfer takes
//                 over at the next chunk boundary and runs to its end.
//   int_chunk     B16: chunk-done source CSR[22] sets at each chunk; with
//                 INE_CHK it raises inta until the CSR read; without, it
//                 is only read back.
//   pause_resume  B23: COR[0] pauses the engine at a chunk boundary; COR
//                 reads paused, the bus is quiet, progress registers hold
//                 still at a chunk boundary; clearing it resumes. Pausing an
//                 idle engine holds back a newly enabled channel. The
//                 reference does not resume by itself (D24, t4_resume).
//
// Reads on wb0 by the DMA are recorded as runs of one channel when t4_rec is
// set; a channel is told by its source address (ch k at 0x1000 + k*0x400).

`define T4_PRI(p)	((p) << 13)

reg		t4_rec = 0;
integer		t4_n = 0;
integer		t4_ch[256];
integer		t4_len[256];

always @(posedge clk)
	if(t4_rec & wb0_cyc_o & wb0_stb_o & wb0_ack_i & !wb0_we_o & t4_n < 256)
	   begin
		if(t4_n > 0 && t4_ch[t4_n-1] == ((wb0_addr_o - 32'h1000) >> 10))
			t4_len[t4_n-1] = t4_len[t4_n-1] + 1;
		else
		   begin
			t4_ch[t4_n] = (wb0_addr_o - 32'h1000) >> 10;
			t4_len[t4_n] = 1;
			t4_n = t4_n + 1;
		   end
	   end

task automatic t4_runs(input string what);
	integer i;
	string s;
	s = "";
	for(i=0;i<t4_n;i=i+1)	s = {s, $sformatf(" ch%0d:%0d", t4_ch[i], t4_len[i])};
	$display("%0s: %0d runs:%0s", what, t4_n, s);
endtask

task automatic t4_nd_pulse(input integer ch);
	@(posedge clk);
	#1;
	nd_i[ch] = 1;
	@(posedge clk);
	#1;
	nd_i[ch] = 0;
	repeat(4)	@(posedge clk);
endtask

task automatic hw_nd_noreq;
	bit got;
	integer i;
	reg [31:0] csr, p;

	t2_wr(`INT_MASKA, 32'h0000_0001);
	$display("hw_nd_noreq: desc 0 16 words, desc 1 8 words (EOL); nd after 2 chunks of desc 0");
	t3_fill(0, 32'h1000, 0, 32'h8000, 16);
	t3_fill(0, 32'h1100, 0, 32'h8100, 8);
	t3_desc(0, 0, 4'hc, 16, 32'h1000, 32'h8000);
	t3_desc(1, 1, 4'hc, 8, 32'h1100, 32'h8100);
	t2_wr(`CH0_CSR, 32'h0);
	t2_wr(`PTR0, 32'h100);
	t2_wr(`CH0_TXSZ, 32'h0004_0000);
	t2_wr(`CH0_CSR, `FX_EN | `T2_USE_ED | `FX_MODE_HW | `FX_INE_ERR | `FX_INE_DONE);
	hs_run(0, 2, 5, -1, -1);
	repeat(10)	@(posedge clk);
	m0.wb_rd1(`REG_BASE + `PTR0, 4'hf, p);
	fx_check("hw_nd_noreq DESC in desc 0 (next, valid)", p & 32'hffff_fff1, 32'h111);
	t4_nd_pulse(0);
	m0.wb_rd1(`REG_BASE + `PTR0, 4'hf, p);
	fx_check("hw_nd_noreq DESC after nd (valid cleared)", p & 32'hffff_fff1, 32'h110);
	m0.wb_rd1(`REG_BASE + `CH0_CSR, 4'hf, csr);
	fx_check("hw_nd_noreq EN, DONE after nd in desc 0", csr & (`FX_EN | `T2_DONE), `FX_EN);
	fx_check("hw_nd_noreq no inta after nd in desc 0", inta_o, 0);
	hs_run(0, 2, 5, -1, -1);
	t3_done("hw_nd_noreq chain", 0, csr);
	t3_cmp("hw_nd_noreq desc 0 head", 0, 32'h1000, 0, 32'h8000, 8);
	for(i=8;i<16;i=i+1)
		fx_check("hw_nd_noreq desc 0 tail skipped", t3_mrd(0, 32'h8000 + i*4), 32'hdead_0000 | i);
	t3_cmp("hw_nd_noreq desc 1", 0, 32'h1100, 0, 32'h8100, 8);
	t2_checks = t2_checks + 3;

	$display("hw_nd_noreq: one EOL descriptor, 16 words; nd after 2 chunks ends the channel");
	t3_fill(0, 32'h1200, 0, 32'h8200, 16);
	t3_desc(0, 1, 4'hc, 16, 32'h1200, 32'h8200);
	t2_wr(`CH0_CSR, 32'h0);
	t2_wr(`PTR0, 32'h100);
	t2_wr(`CH0_TXSZ, 32'h0004_0000);
	t2_wr(`CH0_CSR, `FX_EN | `T2_USE_ED | `FX_MODE_HW | `FX_INE_ERR | `FX_INE_DONE);
	hs_run(0, 2, 5, -1, -1);
	repeat(10)	@(posedge clk);
	fx_check("hw_nd_noreq no inta before nd", inta_o, 0);
	t4_nd_pulse(0);
	t3_done("hw_nd_noreq EOL", 0, csr);
	fx_check("hw_nd_noreq done source", csr & `T3_SRC_DONE, `T3_SRC_DONE);
	m0.wb_rd1(`REG_BASE + `PTR0, 4'hf, p);
	fx_check("hw_nd_noreq DESC valid cleared at the end", p[0], 0);
	t3_cmp("hw_nd_noreq EOL head", 0, 32'h1200, 0, 32'h8200, 8);
	for(i=8;i<16;i=i+1)
		fx_check("hw_nd_noreq EOL tail skipped", t3_mrd(0, 32'h8200 + i*4), 32'hdead_0000 | i);
	t2_checks = t2_checks + 3;
	t2_report;
endtask

task automatic arb_chunk;
	bit got;
	integer i, mx, sw, first1;
	reg [31:0] csr;

	t2_wr(`INT_MASKA, 32'h0000_0003);
	$display("arb_chunk: ch0 and ch1 at priority 0, 32 words each, chunks of 4");
	t3_fill(0, 32'h1000, 0, 32'h8000, 32);
	t3_fill(0, 32'h1400, 0, 32'h8400, 32);
	t2_wr(`CH0_CSR, 32'h0);
	t2_wr(`CH1_CSR, 32'h0);
	t2_wr(`CH0_TXSZ, 32'h0004_0020);
	t2_wr(`CH0_ADR0, 32'h1000);
	t2_wr(`CH0_ADR1, 32'h8000);
	t2_wr(`CH1_TXSZ, 32'h0004_0020);
	t2_wr(`CH1_ADR0, 32'h1400);
	t2_wr(`CH1_ADR1, 32'h8400);
	t4_n = 0;
	t4_rec = 1;
	// ch1 first: its EN lands while ch0 is idle, then ch0 follows
	t2_wr(`CH1_CSR, `FX_EN | `FX_INC_SRC | `FX_INC_DST | `FX_INE_DONE);
	t2_wr(`CH0_CSR, `FX_EN | `FX_INC_SRC | `FX_INC_DST | `FX_INE_DONE);
	i = 0;
	while(i < 2)
	   begin
		fx_wait_inta(40000, got);
		fx_check("arb_chunk same-priority inta", got, 1);
		if(!got)	break;
		m0.wb_rd1(`REG_BASE + `INT_SRCA, 4'hf, csr);
		if(csr[0])	begin m0.wb_rd1(`REG_BASE + `CH0_CSR, 4'hf, csr); i = i + 1; end
		if(csr[1])	begin m0.wb_rd1(`REG_BASE + `CH1_CSR, 4'hf, csr); i = i + 1; end
	   end
	t4_rec = 0;
	t4_runs("arb_chunk same priority");
	mx = 0;
	for(i=0;i<t4_n;i=i+1)	if(t4_len[i] > mx)	mx = t4_len[i];
	fx_check("arb_chunk longest run = one chunk", mx, 4);
	fx_check("arb_chunk runs (one per chunk)", t4_n, 16);
	t3_cmp("arb_chunk ch0", 0, 32'h1000, 0, 32'h8000, 32);
	t3_cmp("arb_chunk ch1", 0, 32'h1400, 0, 32'h8400, 32);
	t2_checks = t2_checks + 2;

	$display("arb_chunk: ch0 priority 0, 96 words; ch1 priority 3, 16 words, armed mid-transfer");
	t3_fill(0, 32'h1000, 0, 32'h8000, 96);
	t3_fill(0, 32'h1400, 0, 32'h8400, 16);
	t2_wr(`CH1_TXSZ, 32'h0004_0010);
	t2_wr(`CH1_ADR0, 32'h1400);
	t2_wr(`CH1_ADR1, 32'h8400);
	t4_n = 0;
	t4_rec = 1;
	t3_go(0, 32'h1000, 32'h8000, 96, 4, `FX_INC_SRC | `FX_INC_DST | `FX_INE_DONE);
	i = 0;
	while(t4_n == 0 || t4_len[0] < 10)
	   begin
		@(posedge clk);
		i = i + 1;
		if(i > 20000)	break;
	   end
	t2_wr(`CH1_CSR, `FX_EN | `FX_INC_SRC | `FX_INC_DST | `FX_INE_DONE | `T4_PRI(3));
	fx_wait_inta(40000, got);
	fx_check("arb_chunk ch1 inta", got, 1);
	m0.wb_rd1(`REG_BASE + `INT_SRCA, 4'hf, csr);
	fx_check("arb_chunk ch1 ends first", csr[1:0], 2'b10);
	m0.wb_rd1(`REG_BASE + `CH1_CSR, 4'hf, csr);
	repeat(4)	@(posedge clk);		// inta follows the source a cycle late
	t3_done("arb_chunk ch0", 0, csr);
	t4_rec = 0;
	t4_runs("arb_chunk priority");
	first1 = -1;
	for(i=0;i<t4_n;i=i+1)	if(first1 < 0 && t4_ch[i] == 1)	first1 = i;
	fx_check("arb_chunk ch0 / ch1 / ch0", t4_n, 3);
	if(first1 > 0)
	   begin
		fx_check("arb_chunk ch0 stops at a chunk boundary", t4_len[first1-1] % 4, 0);
		fx_check("arb_chunk ch1 runs to its end", t4_len[first1], 16);
	   end
	t3_cmp("arb_chunk ch0 low", 0, 32'h1000, 0, 32'h8000, 96);
	t3_cmp("arb_chunk ch1 high", 0, 32'h1400, 0, 32'h8400, 16);
	t2_checks = t2_checks + 3;
	t2_report;
endtask

task automatic int_chunk;
	bit got;
	integer k;
	reg [31:0] csr;

	t2_wr(`INT_MASKA, 32'h0000_0001);
	$display("int_chunk: ch0 handshake, 16 words in chunks of 4, INE_CHK only");
	t3_fill(0, 32'h1000, 0, 32'h8000, 16);
	t3_go(0, 32'h1000, 32'h8000, 16, 4, `FX_INC_SRC | `FX_INC_DST | `FX_MODE_HW | `T3_INE_CHK);
	for(k=0;k<4;k=k+1)
	   begin
		fx_check("int_chunk no inta before the chunk", inta_o, 0);
		hs_run(0, 1, 5, -1, -1);
		fx_wait_inta(500, got);
		fx_check("int_chunk inta after the chunk", got, 1);
		m0.wb_rd1(`REG_BASE + `CH0_CSR, 4'hf, csr);
		fx_check("int_chunk chunk source", csr & `T3_SRC_CHK, `T3_SRC_CHK);
		fx_check("int_chunk done source only at the end", (csr & `T3_SRC_DONE) != 0, k == 3);
		repeat(4)	@(posedge clk);
		fx_check("int_chunk inta cleared by the CSR read", inta_o, 0);
		t2_checks = t2_checks + 1;
	   end
	fx_check("int_chunk DONE", csr & (`FX_EN | `T2_DONE), `T2_DONE);
	t3_cmp("int_chunk", 0, 32'h1000, 0, 32'h8000, 16);

	$display("int_chunk: 16 words in chunks of 8, INE_DONE only");
	t3_fill(0, 32'h1100, 0, 32'h8100, 16);
	t3_go(0, 32'h1100, 32'h8100, 16, 8, `FX_INC_SRC | `FX_INC_DST | `FX_MODE_HW | `FX_INE_DONE);
	hs_run(0, 1, 5, -1, -1);
	repeat(200)	@(posedge clk);
	fx_check("int_chunk no inta without INE_CHK", inta_o, 0);
	m0.wb_rd1(`REG_BASE + `CH0_CSR, 4'hf, csr);
	fx_check("int_chunk source read back without INE_CHK", csr & (`T3_SRC_CHK | `T3_SRC_DONE),
		`T3_SRC_CHK);
	hs_run(0, 1, 5, -1, -1);
	t3_done("int_chunk INE_DONE", 0, csr);
	t3_cmp("int_chunk INE_DONE", 0, 32'h1100, 0, 32'h8100, 16);
	t2_checks = t2_checks + 2;
	t2_report;
endtask

// After COR[0] is cleared, channel ch (CSR mode bits csr) should go on.
// D24 (behavior-inventory.md): the reference drops the one-cycle engine start
// that came while it was paused, so the channel stays enabled and never runs.
// On the reference that stall is expected (and checked); the channel is then
// restarted by EN 0 -> 1, which continues from the written-back progress. On
// any other DUT (WB_DMA_DUT defined) the stall is an error.
task automatic t4_resume(input integer ch, input [31:0] csr);
	integer a;
	a = s0.accesses;
	repeat(500)	@(posedge clk);
`ifdef WB_DMA_DUT
	fx_check("pause_resume runs again after resume", s0.accesses != a, 1);
`else
	fx_check("pause_resume D24: reference stalls after resume", s0.accesses - a, 0);
	$display("NOTE: D24 pause_resume: reference stalled after resume; EN 0 -> 1 restarts it");
	t2_wr(t2_choff(ch, 0), 32'h0);
	t2_wr(t2_choff(ch, 0), `FX_EN | csr);
`endif
endtask

task automatic pause_resume;
	integer n, a;
	reg [31:0] cor, sz, sz2, a0, a1, csr;

	t2_wr(`INT_MASKA, 32'h0000_0001);
	$display("pause_resume: ch0 256 words in chunks of 8, pause after 80 accesses");
	t3_fill(0, 32'h1000, 0, 32'h8000, 256);
	t3_go(0, 32'h1000, 32'h8000, 256, 8, `FX_INC_SRC | `FX_INC_DST | `FX_INE_DONE);
	n = 0;
	a = s0.accesses;
	while(s0.accesses - a < 80 && n < 20000)	begin @(posedge clk); n = n + 1; end
	t2_wr(`COR, 32'h1);
	n = 0;
	cor = 0;
	while(!cor[0] && n < 200)
	   begin
		m0.wb_rd1(`REG_BASE + `COR, 4'hf, cor);
		n = n + 1;
	   end
	fx_check("pause_resume COR reads paused", cor[0], 1);
	a = s0.accesses;
	m0.wb_rd1(`REG_BASE + `CH0_TXSZ, 4'hf, sz);
	m0.wb_rd1(`REG_BASE + `CH0_ADR0, 4'hf, a0);
	m0.wb_rd1(`REG_BASE + `CH0_ADR1, 4'hf, a1);
	repeat(500)	@(posedge clk);
	fx_check("pause_resume bus quiet", s0.accesses - a, 0);
	m0.wb_rd1(`REG_BASE + `CH0_TXSZ, 4'hf, sz2);
	fx_check("pause_resume size holds", sz2, sz);
	$display("pause_resume: paused with %0d words left", sz[11:0]);
	fx_check("pause_resume mid-transfer", sz[11:0] > 0 && sz[11:0] < 256, 1);
	fx_check("pause_resume at a chunk boundary", (256 - sz[11:0]) % 8, 0);
	fx_check("pause_resume ADR0", a0, 32'h1000 + (256 - sz[11:0])*4);
	fx_check("pause_resume ADR1", a1, 32'h8000 + (256 - sz[11:0])*4);
	m0.wb_rd1(`REG_BASE + `CH0_CSR, 4'hf, csr);
	fx_check("pause_resume channel still enabled", csr & (`FX_EN | `T2_DONE), `FX_EN);
	fx_check("pause_resume no inta while paused", inta_o, 0);
	t2_wr(`COR, 32'h0);
	t4_resume(0, `FX_INC_SRC | `FX_INC_DST | `FX_INE_DONE);
	t3_done("pause_resume", 0, csr);
	t2_chk(`COR, 32'h0, 32'h1);
	t3_cmp("pause_resume", 0, 32'h1000, 0, 32'h8000, 256);
	t2_checks = t2_checks + 2;

	$display("pause_resume: pause the idle engine, enable ch0 (32 words), then resume");
	t3_fill(0, 32'h1400, 0, 32'h8400, 32);
	t2_wr(`COR, 32'h1);
	repeat(10)	@(posedge clk);
	t2_chk(`COR, 32'h1, 32'h1);
	a = s0.accesses;
	t3_go(0, 32'h1400, 32'h8400, 32, 8, `FX_INC_SRC | `FX_INC_DST | `FX_INE_DONE);
	repeat(300)	@(posedge clk);
	fx_check("pause_resume held back while paused", s0.accesses - a, 0);
	t2_wr(`COR, 32'h0);
	t4_resume(0, `FX_INC_SRC | `FX_INC_DST | `FX_INE_DONE);
	t3_done("pause_resume idle", 0, csr);
	t3_cmp("pause_resume idle", 0, 32'h1400, 0, 32'h8400, 32);
	t2_checks = t2_checks + 2;
	t2_report;
endtask
