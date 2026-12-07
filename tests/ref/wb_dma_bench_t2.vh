// New register tests (testplan.md "Scenario table"), included in wb_dma_ref_tb
// after wb_dma_bench_fx.vh. One task per +test=<name>:
//
//   reg_rw_all     B01, B28, B34: reset values, then every register of the
//                  global block and ch0-3 written with patterns and read back
//                  (all written first, then all read: catches aliasing).
//                  CSR is written with EN=0 (reads DONE=1), then one transfer
//                  shows DONE=0 while EN=1 and DONE=1, EN=0 at the end.
//   reg_absent_ch  B30: channels 4-30 read 0 and ignore writes; ch0-3 keep
//                  their values.
//   wb1_reg_range  B31, D18: register-range accesses on the WB1 slave are
//                  acked, writes dropped, reads 0.
//   desc_rb        B29, D05: DESC keeps [31:4]; bit 0 reads ptr_valid, set
//                  while a descriptor is loaded (DESC then reads the loaded
//                  descriptor's next pointer) and cleared at the end.
//   int_masks      B15, B18: INT_SRCA/B = mask & channel interrupts, inta/intb
//                  follow; CSR read clears the source; CSR INE bits gate it.
//                  CSR[22:20] reads chunk/done/err sources whatever INE says.
//
// Not checked: TXSZ, ADR0/1 and DESC[31:4] reset values (no reset in the
// RTL), SWPTR (D07, excluded), TXSZ bit 15 (D20, excluded), STOP (B20),
// reserved global offsets 0x14-0x1c (not decoded by the reference).

// Writable bits per channel register (wb_dma_ch_rf.v ch_csr/ch_txsz/...)
`define T2_CSR_W	32'h000f_e1fe	// [19:13] INE/REST_EN/r2, [8:1]
`define T2_TXSZ_W	32'h07ff_0fff	// CHK_SZ [26:16] (D04), TOT_SZ [11:0]
`define T2_DONE		(32'h1 << 11)
`define T2_USE_ED	(32'h1 << 7)

integer	t2_checks = 0;

task automatic t2_wr(input [31:0] off, input [31:0] d);
	m0.wb_wr1(`REG_BASE + off, 4'hf, d);
endtask

task automatic t2_chk(input [31:0] off, input [31:0] exp, input [31:0] mask);
	reg [31:0] d;
	m0.wb_rd1(`REG_BASE + off, 4'hf, d);
	t2_checks = t2_checks + 1;
	if((d & mask) !== (exp & mask))
	   begin
		$display("ERROR: t2 reg %03h: expected %h (mask %h), got %h (%0t)",
			off, exp, mask, d, $time);
		error_cnt = error_cnt + 1;
	   end
endtask

function automatic [31:0] t2_choff(input integer ch, input integer r);
	t2_choff = 32'h20 + ch*32'h20 + r*4;
endfunction

// What a channel register reads after writing d (EN=0 written to CSR)
function automatic [31:0] t2_rb(input integer r, input [31:0] d);
	case(r)
	0:	t2_rb = (d & `T2_CSR_W) | `T2_DONE;
	1:	t2_rb = d & `T2_TXSZ_W;
	2, 4:	t2_rb = d & 32'hffff_fffc;
	3, 5:	t2_rb = d & 32'hffff_fff0;
	6:	t2_rb = d & 32'hffff_fff0;	// ptr_valid 0: nothing loaded
	default: t2_rb = 0;
	endcase
endfunction

// What a test writes to a channel register: CSR never EN or STOP, TXSZ never
// bit 15; AM only all-ones low (the scoreboard then sees no AM use) except
// in reg_rw_all, which restores AM before it ends.
function automatic [31:0] t2_wv(input integer r, input [31:0] d);
	case(r)
	0:	t2_wv = d & ~32'h0000_0201;
	1:	t2_wv = d & ~32'h0000_8000;
	default: t2_wv = d;
	endcase
endfunction

function automatic [31:0] t2_pat(input integer p, input integer ch, input integer r);
	case(p)
	0:	t2_pat = 32'hffff_ffff;
	1:	t2_pat = 32'h0000_0000;
	2:	t2_pat = 32'ha5a5_a5a5 ^ (ch << 24) ^ (r << 8);
	3:	t2_pat = 32'h5a5a_5a5a ^ (ch << 20) ^ (r << 12);
	default: t2_pat = $urandom;
	endcase
endfunction

// Start channel ch: words at src (wb0) to dst (wb0); CSR cleared first
task automatic t2_start(input integer ch, input [31:0] src, input [31:0] dst,
		input integer tot, input integer chunk, input [31:0] csr);
	t2_wr(t2_choff(ch, 0), 32'h0);
	t2_wr(t2_choff(ch, 1), {chunk[15:0], tot[15:0]});
	t2_wr(t2_choff(ch, 2), src);
	t2_wr(t2_choff(ch, 4), dst);
	t2_wr(t2_choff(ch, 0), `FX_EN | `FX_INC_DST | `FX_INC_SRC | csr);
endtask

task automatic t2_report;
	$display("T2: %0s register checks=%0d", test_name, t2_checks);
endtask

task automatic reg_rw_all;
	integer ch, r, p;
	reg [31:0] d;
	bit got;
	reg [31:0] wv[4][7];
	reg [31:0] ma, mb;

	$display("reg_rw_all: reset values");
	t2_chk(`COR, 0, 32'hffff_ffff);
	t2_chk(`INT_MASKA, 0, 32'hffff_ffff);
	t2_chk(`INT_MASKB, 0, 32'hffff_ffff);
	t2_chk(`INT_SRCA, 0, 32'hffff_ffff);
	t2_chk(`INT_SRCB, 0, 32'hffff_ffff);
	for(ch=0;ch<`CH_COUNT;ch=ch+1)
	   begin
		t2_chk(t2_choff(ch, 0), 0, 32'hffff_ffff);
		t2_chk(t2_choff(ch, 3), 32'hffff_fff0, 32'hffff_ffff);	// D06
		t2_chk(t2_choff(ch, 5), 32'hffff_fff0, 32'hffff_ffff);
		t2_chk(t2_choff(ch, 6), 0, 32'h0000_000f);		// ptr_valid 0
	   end

	for(p=0;p<8;p=p+1)
	   begin
		$display("reg_rw_all: pattern %0d", p);
		for(ch=0;ch<`CH_COUNT;ch=ch+1)
			for(r=0;r<7;r=r+1)
			   begin
				wv[ch][r] = t2_wv(r, t2_pat(p, ch, r));
				t2_wr(t2_choff(ch, r), wv[ch][r]);
			   end
		ma = t2_pat(p, 31, 1);
		mb = t2_pat(p, 31, 2);
		t2_wr(`INT_MASKA, ma);
		t2_wr(`INT_MASKB, mb);
		t2_wr(`INT_SRCA, 32'hffff_ffff);	// read-only
		t2_wr(`INT_SRCB, 32'hffff_ffff);
		for(ch=0;ch<`CH_COUNT;ch=ch+1)
			for(r=0;r<7;r=r+1)
				t2_chk(t2_choff(ch, r), t2_rb(r, wv[ch][r]), 32'hffff_ffff);
		t2_chk(`INT_MASKA, ma & 32'h7fff_ffff, 32'hffff_ffff);
		t2_chk(`INT_MASKB, mb & 32'h7fff_ffff, 32'hffff_ffff);
		t2_chk(`INT_SRCA, 0, 32'hffff_ffff);
		t2_chk(`INT_SRCB, 0, 32'hffff_ffff);
	   end

	$display("reg_rw_all: COR pause bit");
	t2_wr(`COR, 32'h1);
	repeat(4)	@(posedge clk);
	t2_chk(`COR, 32'h1, 32'hffff_ffff);
	t2_wr(`COR, 32'h0);
	repeat(4)	@(posedge clk);
	t2_chk(`COR, 32'h0, 32'hffff_ffff);

	// Back to a clean state: AM all ones, masks 0, CSR 0
	for(ch=0;ch<`CH_COUNT;ch=ch+1)
	   begin
		t2_wr(t2_choff(ch, 0), 0);
		t2_wr(t2_choff(ch, 3), 32'hffff_fff0);
		t2_wr(t2_choff(ch, 5), 32'hffff_fff0);
	   end
	t2_wr(`INT_MASKB, 0);

	$display("reg_rw_all: DONE = !EN on a CSR write (B28)");
	fx_ch0_start(64, 16, 0);
	t2_chk(`CH0_CSR, `FX_EN, `FX_EN | `T2_DONE);
	fx_wait_inta(20000, got);
	fx_check("reg_rw_all inta", got, 1);
	t2_chk(`CH0_CSR, `T2_DONE | (32'h6 << 20), `FX_EN | `T2_DONE | (32'h7 << 20));
	t2_chk(`INT_SRCA, 0, 32'hffff_ffff);
	t2_report;
endtask

task automatic reg_absent_ch;
	integer ch, r, p;
	reg [31:0] wv[4][7];

	for(ch=0;ch<`CH_COUNT;ch=ch+1)
		for(r=0;r<7;r=r+1)
		   begin
			wv[ch][r] = t2_wv(r, t2_pat(2, ch, r));
			if(r == 3 || r == 5)	wv[ch][r] = 32'hffff_fff0;
			t2_wr(t2_choff(ch, r), wv[ch][r]);
		   end
	for(p=0;p<3;p=p+1)
	   begin
		$display("reg_absent_ch: pattern %0d", p);
		for(ch=`CH_COUNT;ch<31;ch=ch+1)
			for(r=0;r<8;r=r+1)
				t2_wr(t2_choff(ch, r), p == 0 ? 32'hffff_ffff : t2_pat(4, ch, r));
		for(ch=`CH_COUNT;ch<31;ch=ch+1)
			for(r=0;r<8;r=r+1)
				t2_chk(t2_choff(ch, r), 0, 32'hffff_ffff);
	   end
	for(ch=0;ch<`CH_COUNT;ch=ch+1)
		for(r=0;r<7;r=r+1)
			t2_chk(t2_choff(ch, r), t2_rb(r, wv[ch][r]), 32'hffff_ffff);
	t2_chk(`INT_SRCA, 0, 32'hffff_ffff);
	t2_report;
endtask

task automatic wb1_reg_range;
	integer r;
	reg [31:0] d;

	t2_wr(`INT_MASKA, 32'h0000_0005);
	t2_wr(`CH0_ADR0, 32'h0000_1234);
	t2_wr(`CH0_TXSZ, 32'h0010_0020);
	for(r=0;r<16;r=r+1)
	   begin
		m1.wb_wr1(`REG_BASE + r*4 + (r >= 5 ? 32'h1c : 0), 4'hf, 32'hdead_beef);
		m1.wb_rd1(`REG_BASE + r*4 + (r >= 5 ? 32'h1c : 0), 4'hf, d);
		t2_checks = t2_checks + 1;
		fx_check("wb1 read", d, 32'h0);
	   end
	t2_chk(`INT_MASKA, 32'h0000_0005, 32'hffff_ffff);
	t2_chk(`CH0_ADR0, 32'h0000_1234, 32'hffff_ffff);
	t2_chk(`CH0_TXSZ, 32'h0010_0020, 32'hffff_ffff);
	t2_chk(`CH0_CSR, 0, 32'hffff_ffff);
	t2_chk(`COR, 0, 32'hffff_ffff);
	t2_report;
endtask

task automatic desc_rb;
	integer n;
	reg [31:0] d;
	bit got;

	$display("desc_rb: DESC keeps [31:4], bit 0 is ptr_valid");
	t2_wr(`PTR0, 32'h0000_1237);
	t2_chk(`PTR0, 32'h0000_1230, 32'hffff_ffff);
	t2_wr(`PTR0, 32'hffff_ffff);
	t2_chk(`PTR0, 32'hffff_fff0, 32'hffff_ffff);

	$display("desc_rb: one EOL descriptor at 0x100");
	s0.mem[64] = 32'h001c_0000 | 128;	// EOL, INC_SRC/DST, 128 words
	s0.mem[65] = 32'h0000_1000;
	s0.mem[66] = 32'h0000_4000;
	s0.mem[67] = 32'h0000_0230;		// next (unused: EOL)
	t2_wr(`INT_MASKA, 32'h0000_0001);
	t2_wr(`PTR0, 32'h0000_0100);
	t2_wr(`CH0_TXSZ, 32'h0010_0000);	// chunk 16
	t2_wr(`CH0_CSR, `FX_EN | `T2_USE_ED | `FX_INE_ERR | `FX_INE_DONE);
	n = 0;
	d = 0;
	while(!d[0] && !inta_o && n < 200)
	   begin
		m0.wb_rd1(`REG_BASE + `PTR0, 4'hf, d);
		n = n + 1;
	   end
	$display("desc_rb: PTR0 = %h after %0d reads", d, n);
	t2_checks = t2_checks + 1;
	fx_check("PTR0 during transfer", d, 32'h0000_0231);	// next ptr, valid
	fx_wait_inta(20000, got);
	fx_check("desc_rb inta", got, 1);
	t2_chk(`PTR0, 0, 32'h0000_000f);	// invalidated at the end
	t2_chk(`CH0_CSR, `T2_DONE, `FX_EN | `T2_DONE);
	t2_report;
endtask

task automatic int_masks;
	bit got;
	integer n;
	reg [31:0] d;

	$display("int_masks: ch0, ch1 (INE_DONE) and ch2 (no INE) copy");
	t2_wr(`INT_MASKA, 32'h0000_0007);
	t2_start(0, 32'h0000_0000, 32'h0000_4000, 16, 4, `FX_INE_DONE);
	t2_start(1, 32'h0000_0400, 32'h0000_4400, 16, 4, `FX_INE_DONE);
	t2_start(2, 32'h0000_0800, 32'h0000_4800, 16, 4, 0);
	n = 0;
	d = 0;
	while(d != 32'h3 && n < 2000)
	   begin
		m0.wb_rd1(`REG_BASE + `INT_SRCA, 4'hf, d);
		n = n + 1;
	   end
	fx_check("INT_SRCA both done", d, 32'h3);
	repeat(2000)	@(posedge clk);		// ch2 done too
	t2_chk(`INT_SRCA, 32'h3, 32'hffff_ffff);	// ch2 has no INE: no source

	$display("int_masks: partial masks");
	t2_wr(`INT_MASKA, 32'h0000_0001);
	t2_wr(`INT_MASKB, 32'h0000_0002);
	t2_chk(`INT_SRCA, 32'h1, 32'hffff_ffff);
	t2_chk(`INT_SRCB, 32'h2, 32'hffff_ffff);
	fx_check("inta", inta_o, 1);
	fx_check("intb", intb_o, 1);
	t2_wr(`INT_MASKA, 32'h0000_0000);
	repeat(2)	@(posedge clk);
	t2_chk(`INT_SRCA, 32'h0, 32'hffff_ffff);
	fx_check("inta masked", inta_o, 0);
	t2_wr(`INT_MASKB, 32'h7fff_fffc);
	repeat(2)	@(posedge clk);
	t2_chk(`INT_SRCB, 32'h0, 32'hffff_ffff);
	fx_check("intb masked", intb_o, 0);
	t2_wr(`INT_MASKB, 32'h0000_0003);
	t2_chk(`INT_SRCB, 32'h3, 32'hffff_ffff);

	$display("int_masks: CSR read clears the source");
	t2_chk(`CH0_CSR, `T2_DONE | (32'h6 << 20), `FX_EN | `T2_DONE | (32'h7 << 20));
	t2_chk(`INT_SRCB, 32'h2, 32'hffff_ffff);
	t2_chk(`CH2_CSR, `T2_DONE | (32'h6 << 20), `FX_EN | `T2_DONE | (32'h7 << 20));
	t2_chk(`CH1_CSR, `T2_DONE | (32'h6 << 20), `FX_EN | `T2_DONE | (32'h7 << 20));
	repeat(2)	@(posedge clk);
	t2_chk(`INT_SRCB, 32'h0, 32'hffff_ffff);
	fx_check("intb cleared", intb_o, 0);
	t2_chk(`CH1_CSR, `T2_DONE, `FX_EN | `T2_DONE | (32'h7 << 20));
	t2_report;
endtask
