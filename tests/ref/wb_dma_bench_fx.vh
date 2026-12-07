// Bench fixtures (testplan.md "Bench structure"), included in wb_dma_ref_tb:
//
//   hs_run(ch, n, gap, nd_at, rest_at)
//           peripheral driver for channel ch: n chunk requests, each `gap`
//           cycles after the previous ack; req_i[ch] is raised and held until
//           ack_o[ch], then dropped (one chunk per request). Before request
//           number nd_at (rest_at) it pulses nd_i[ch] (rest_i[ch]) for one
//           cycle; -1 never. So nd/rest act at a chunk boundary. hs_acks[ch]
//           counts the acks it saw.
//   handshake window checker: req/nd/rest may only rise while ack_o is low
//           for that channel (between ack and the next request).
//   fx_selftest
//           +test=fx_selftest: the fixtures themselves (driver, wait/err
//           memory targets) on a few short transfers.

integer		hs_acks[`CH_COUNT];
integer		hs_errors = 0;
reg	[`CH_COUNT-1:0]	hs_req_q, hs_nd_q, hs_rest_q;

integer		hs_i;
initial	for(hs_i=0;hs_i<`CH_COUNT;hs_i=hs_i+1)	hs_acks[hs_i] = 0;

always @(posedge clk)
   begin
	for(hs_i=0;hs_i<`CH_COUNT;hs_i=hs_i+1)
		if(!rst & ack_o[hs_i] & ((req_i[hs_i] & !hs_req_q[hs_i]) |
		   (nd_i[hs_i] & !hs_nd_q[hs_i]) | (rest_i[hs_i] & !hs_rest_q[hs_i])))
		   begin
			hs_errors = hs_errors + 1;
			$display("ERROR: MON hs ch%0d: req/nd/rest rose while ack_o high at %0t",
				hs_i, $time);
		   end
	hs_req_q <= req_i;
	hs_nd_q <= nd_i;
	hs_rest_q <= rest_i;
   end

task automatic hs_run(input integer ch, input integer n, input integer gap,
		input integer nd_at, input integer rest_at);
	integer m;
	for(m=0;m<n;m=m+1)
	   begin
		repeat(gap)	@(posedge clk);
		#1;
		if(m == nd_at || m == rest_at)
		   begin
			if(m == nd_at)		nd_i[ch] = 1;
			if(m == rest_at)	rest_i[ch] = 1;
			@(posedge clk);
			#1;
			nd_i[ch] = 0;
			rest_i[ch] = 0;
			@(posedge clk);
			#1;
		   end
		req_i[ch] = 1;
		while(!ack_o[ch])	@(posedge clk);
		hs_acks[ch] = hs_acks[ch] + 1;
		#1;
		req_i[ch] = 0;
	   end
endtask

// Wait for inta_o (at most `lim` cycles); 0 on timeout
task automatic fx_wait_inta(input integer lim, output bit got);
	integer c;
	c = 0;
	while(!inta_o && c < lim)	begin @(posedge clk); c = c + 1; end
	got = inta_o;
endtask

task automatic fx_check(input string what, input [31:0] got, input [31:0] exp);
	if(got !== exp)
	   begin
		$display("ERROR: fx %0s: expected %h, got %h (%0t)", what, exp, got, $time);
		error_cnt = error_cnt + 1;
	   end
endtask

// CSR bits (wb_dma_ch_rf.v ch_csr)
`define FX_EN		(32'h1)
`define FX_INC_DST	(32'h1 << 3)
`define FX_INC_SRC	(32'h1 << 4)
`define FX_MODE_HW	(32'h1 << 5)
`define FX_INE_ERR	(32'h1 << 17)
`define FX_INE_DONE	(32'h1 << 18)

// Program ch0 to copy `tot` words wb0 0x0 -> wb0 0x4000 in chunks of `chunk`.
// CSR is cleared first: after a bus error the reference leaves EN set but the
// channel idle, and only a new 0->1 of EN starts it again.
task automatic fx_ch0_start(input integer tot, input integer chunk, input [31:0] extra);
	m0.wb_wr1(`REG_BASE + `CH0_CSR, 4'hf, 32'h0);
	m0.wb_wr1(`REG_BASE + `INT_MASKA, 4'hf, 32'h0000_000f);
	m0.wb_wr1(`REG_BASE + `CH0_TXSZ, 4'hf, {chunk[15:0], tot[15:0]});
	m0.wb_wr1(`REG_BASE + `CH0_ADR0, 4'hf, 32'h0000_0000);
	m0.wb_wr1(`REG_BASE + `CH0_ADR1, 4'hf, 32'h0000_4000);
	m0.wb_wr1(`REG_BASE + `CH0_CSR, 4'hf,
		`FX_EN | `FX_INC_DST | `FX_INC_SRC | `FX_INE_ERR | `FX_INE_DONE | extra);
endtask

task automatic fx_selftest;
	bit got;
	reg [31:0] d;
	integer n, e0;

	// 1: hardware handshake through the driver, 8 chunks of 4
	$display("fx_selftest: hw copy through hs_run");
	s0.fill_mem(1);
	fx_ch0_start(32, 4, `FX_MODE_HW);
	hs_run(0, 8, 2, -1, -1);
	fx_wait_inta(2000, got);
	fx_check("hw: inta", got, 1);
	fx_check("hw: acks", hs_acks[0], 8);
	m0.wb_rd1(`REG_BASE + `INT_SRCA, 4'hf, d);
	fx_check("hw: INT_SRCA", d, 1);
	m0.wb_rd1(`REG_BASE + `CH0_CSR, 4'hf, d);
	fx_check("hw: CSR done/err", d[12:11], 2'b01);
	for(n=0;n<32;n=n+1)	fx_check("hw: data", s0.mem[32'h1000 + n], s0.mem[n]);

	// 2: err on an address range (destination word 5)
	$display("fx_selftest: err on a destination address");
	s0.fill_mem(1);
	e0 = s0.errs;
	s0.err_range(32'h4000 + 4*5, 32'h4000 + 4*5);
	fx_ch0_start(32, 0, 0);
	fx_wait_inta(2000, got);
	s0.err_clear;
	fx_check("range: inta", got, 1);
	// the reference repeats the failed write once more before it aborts
	fx_check("range: errs>0", s0.errs - e0 > 0, 1);
	m0.wb_rd1(`REG_BASE + `CH0_CSR, 4'hf, d);
	fx_check("range: CSR err", d[12], 1);
	fx_check("range: CSR int_src err", d[20], 1);
	fx_check("range: word 4 copied", s0.mem[32'h1000 + 4], s0.mem[4]);

	// 3: err after a count of accesses
	$display("fx_selftest: err after 10 accesses");
	s0.fill_mem(1);
	e0 = s0.errs;
	s0.err_after(10);
	fx_ch0_start(32, 0, 0);
	fx_wait_inta(2000, got);
	s0.err_clear;
	fx_check("count: inta", got, 1);
	fx_check("count: errs", s0.errs - e0, 1);
	m0.wb_rd1(`REG_BASE + `CH0_CSR, 4'hf, d);
	fx_check("count: CSR err", d[12], 1);

	// 4: a clean copy afterwards (the rules are gone)
	$display("fx_selftest: clean copy");
	s0.fill_mem(1);
	e0 = s0.errs;
	fx_ch0_start(32, 0, 0);
	fx_wait_inta(2000, got);
	fx_check("clean: inta", got, 1);
	fx_check("clean: errs", s0.errs - e0, 0);
	m0.wb_rd1(`REG_BASE + `CH0_CSR, 4'hf, d);
	fx_check("clean: CSR done/err", d[12:11], 2'b01);
	for(n=0;n<32;n=n+1)	fx_check("clean: data", s0.mem[32'h1000 + n], s0.mem[n]);
	show_errors;
endtask
