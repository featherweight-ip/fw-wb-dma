// New software-transfer tests (testplan.md "Scenario table"), included in
// wb_dma_ref_tb after wb_dma_bench_t2.vh. One task per +test=<name>:
//
//   sw_copy_rand     B02: random channel, interfaces, size and chunk; each
//                    copy checked word by word (and by the scoreboard).
//   sw_ars           B06, D13: ARS without USE_ED reloads and repeats; DONE
//                    and the done source never set, the chunk source does.
//   fifo_periph      B24: fixed source (dst incrementing), then fixed
//                    destination (src incrementing).
//   am_wrap          B25: AM0/AM1 narrowed: source and destination wrap in a
//                    circular buffer (checked here; the scoreboard skips them).
//   progress_rb      B27: TXSZ, ADR0, ADR1 read while a transfer runs move
//                    together a chunk at a time, and end at 0, src/dst + size.
//   desc_csr_read    B26, D15: each descriptor load copies its word0[19:16]
//                    into CSR[4:1], visible on read.
//   desc_chain_rand  B07: random descriptor chains (2-5 descriptors, random
//                    sizes, interfaces) on a random channel, EOL ends them.
//
// Memory: sources at 0x1000-0x1fff, destinations at 0x8000-0x8fff (either
// interface), descriptors at 0x100 on wb0. Channel registers via t2_*.

`define T3_ARS		(32'h1 << 6)
`define T3_INE_CHK	(32'h1 << 19)
`define T3_SRC_CHK	(32'h1 << 22)
`define T3_SRC_DONE	(32'h1 << 21)

function automatic [31:0] t3_mrd(input bit ifc, input [31:0] a);
	t3_mrd = ifc ? s1.mem[a[15:2]] : s0.mem[a[15:2]];
endfunction

task automatic t3_mwr(input bit ifc, input [31:0] a, input [31:0] d);
	if(ifc)	s1.mem[a[15:2]] = d;
	else	s0.mem[a[15:2]] = d;
endtask

// n random words at a; n sentinel words at b
task automatic t3_fill(input bit sif, input [31:0] a, input bit dif, input [31:0] b,
		input integer n);
	integer i;
	for(i=0;i<n;i=i+1)
	   begin
		t3_mwr(sif, a + i*4, $urandom);
		t3_mwr(dif, b + i*4, 32'hdead_0000 | i);
	   end
endtask

// dst word i == src word i, i < n
task automatic t3_cmp(input string what, input bit sif, input [31:0] a,
		input bit dif, input [31:0] b, input integer n);
	integer i, bad;
	bad = 0;
	for(i=0;i<n;i=i+1)
		if(t3_mrd(dif, b + i*4) !== t3_mrd(sif, a + i*4))
		   begin
			if(bad < 4)
				$display("ERROR: t3 %0s word %0d: wb%0d %h = %h, source wb%0d %h = %h",
					what, i, dif, b + i*4, t3_mrd(dif, b + i*4),
					sif, a + i*4, t3_mrd(sif, a + i*4));
			bad = bad + 1;
		   end
	t2_checks = t2_checks + 1;
	if(bad)	error_cnt = error_cnt + 1;
endtask

// Program channel ch (CSR cleared first); csr holds mode bits, EN is added
task automatic t3_go(input integer ch, input [31:0] src, input [31:0] dst,
		input integer tot, input integer chunk, input [31:0] csr);
	t2_wr(t2_choff(ch, 0), 32'h0);
	t2_wr(t2_choff(ch, 1), {chunk[15:0], tot[15:0]});
	t2_wr(t2_choff(ch, 2), src);
	t2_wr(t2_choff(ch, 4), dst);
	t2_wr(t2_choff(ch, 0), `FX_EN | csr);
endtask

// Wait for inta, then read CSR (clears the sources); csr returns it
task automatic t3_done(input string what, input integer ch, output [31:0] csr);
	bit got;
	fx_wait_inta(40000, got);
	fx_check({what, " inta"}, got, 1);
	m0.wb_rd1(`REG_BASE + t2_choff(ch, 0), 4'hf, csr);
	fx_check({what, " DONE, EN"}, csr & (`FX_EN | `T2_DONE), `T2_DONE);
endtask

task automatic sw_copy_rand;
	integer it, ch, tot, chunk;
	bit sif, dif;
	reg [31:0] src, dst, csr;

	t2_wr(`INT_MASKA, 32'h0000_000f);
	for(it=0;it<12;it=it+1)
	   begin
		ch = $urandom_range(3, 0);
		sif = $urandom_range(1, 0);
		dif = $urandom_range(1, 0);
		tot = (it == 0) ? 1 : (it == 1) ? 256 : $urandom_range(64, 1);
		chunk = $urandom_range(16, 1);
		src = 32'h1000 + ($urandom_range(255, 0) << 2);
		dst = 32'h8000 + ($urandom_range(255, 0) << 2);
		$display("sw_copy_rand %0d: ch%0d wb%0d %h -> wb%0d %h, %0d words, chunk %0d",
			it, ch, sif, src, dif, dst, tot, chunk);
		t3_fill(sif, src, dif, dst, tot);
		t3_mwr(dif, dst + tot*4, 32'hcafe_f00d);
		t3_go(ch, src, dst, tot, chunk, `FX_INC_SRC | `FX_INC_DST | `FX_INE_ERR |
			`FX_INE_DONE | (sif << 2) | (dif << 1));
		t3_done("sw_copy_rand", ch, csr);
		t3_cmp("sw_copy_rand", sif, src, dif, dst, tot);
		fx_check("sw_copy_rand word after the end", t3_mrd(dif, dst + tot*4), 32'hcafe_f00d);
	   end
	t2_report;
endtask

task automatic sw_ars;
	bit got;
	integer a0, a1;
	reg [31:0] csr;

	$display("sw_ars: ch0 ARS, 32 words in chunks of 8, chunk interrupt only");
	t3_fill(0, 32'h1000, 0, 32'h8000, 32);
	t2_wr(`INT_MASKA, 32'h0000_0001);
	t3_go(0, 32'h1000, 32'h8000, 32, 8, `FX_INC_SRC | `FX_INC_DST | `T3_ARS |
		`FX_INE_DONE | `T3_INE_CHK);
	fx_wait_inta(20000, got);
	fx_check("sw_ars chunk inta", got, 1);
	a0 = s0.accesses;
	repeat(3000)	@(posedge clk);
	a1 = s0.accesses;
	$display("sw_ars: %0d wb0 accesses in 3000 cycles", a1 - a0);
	fx_check("sw_ars still copying (> 2 passes)", (a1 - a0) > 4*32, 1);
	m0.wb_rd1(`REG_BASE + `CH0_CSR, 4'hf, csr);
	t2_checks = t2_checks + 1;
	fx_check("sw_ars EN, DONE, done source", csr & (`FX_EN | `T2_DONE | `T3_SRC_DONE), `FX_EN);
	fx_check("sw_ars chunk source", csr & `T3_SRC_CHK, `T3_SRC_CHK);
	t3_cmp("sw_ars", 0, 32'h1000, 0, 32'h8000, 32);

	// Stop it: EN=0, then let a chunk in flight finish. On the reference
	// (WB_DMA_DUT undefined) the rest of that chunk runs with frozen
	// addresses and copies the wrong words (D27); the SB counts those in
	// d27. On any other DUT they are errors.
`ifndef WB_DMA_DUT
	sb.d27_hold = 1;
`endif
	t2_wr(`CH0_CSR, 32'h0);
	repeat(200)	@(posedge clk);
	a0 = s0.accesses;
	repeat(500)	@(posedge clk);
	fx_check("sw_ars stopped", s0.accesses - a0, 0);
`ifndef WB_DMA_DUT
	sb.d27_hold = 0;
	if(sb.d27 != 0)
		$display("NOTE: D27 sw_ars: %0d ch0 writes after EN=0 copied the wrong word", sb.d27);
`endif
	// EN=0 reads DONE=1; the done source may be set if the stop came at the
	// end of a pass (ARS is cleared too), so it is not checked here
	t2_chk(`CH0_CSR, `T2_DONE, `FX_EN | `T2_DONE);
	t2_report;
endtask

task automatic fifo_periph;
	integer i;
	reg [31:0] csr;

	t2_wr(`INT_MASKA, 32'h0000_000f);
	$display("fifo_periph: fixed source wb1 0x1000 -> wb0 0x8000, 24 words");
	t3_fill(1, 32'h1000, 0, 32'h8000, 24);
	t3_go(1, 32'h1000, 32'h8000, 24, 4, `FX_INC_DST | `FX_INE_DONE | (1 << 2));
	t3_done("fifo_periph src", 1, csr);
	for(i=0;i<24;i=i+1)
		fx_check("fifo_periph fixed source", t3_mrd(0, 32'h8000 + i*4), t3_mrd(1, 32'h1000));
	t2_checks = t2_checks + 1;

	$display("fifo_periph: wb0 0x1000 -> fixed destination wb1 0x8000, 24 words");
	t3_fill(0, 32'h1000, 1, 32'h8000, 24);
	t3_go(2, 32'h1000, 32'h8000, 24, 5, `FX_INC_SRC | `FX_INE_DONE | (1 << 1));
	t3_done("fifo_periph dst", 2, csr);
	fx_check("fifo_periph fixed destination (last word)", t3_mrd(1, 32'h8000),
		t3_mrd(0, 32'h1000 + 23*4));
	fx_check("fifo_periph next word untouched", t3_mrd(1, 32'h8004), 32'hdead_0001);
	t2_checks = t2_checks + 1;
	t2_report;
endtask

// AM bit k (k >= 4) lets address bit k change; bits 3:2 always do. So AM
// 0x30 wraps in 64 bytes (16 words), 0x10 in 32 bytes (8 words).
task automatic am_wrap;
	integer i;
	reg [31:0] csr;

	t2_wr(`INT_MASKA, 32'h0000_000f);
	$display("am_wrap: source in a 16-word ring (AM0 0x30), 40 words");
	t3_fill(0, 32'h1000, 0, 32'h8000, 40);
	t3_mwr(0, 32'h1040, 32'hbad0_0040);	// first word past the ring
	t2_wr(`CH0_AM0, 32'h0000_0030);
	t2_wr(`CH0_AM1, 32'hffff_fff0);
	t3_go(0, 32'h1000, 32'h8000, 40, 8, `FX_INC_SRC | `FX_INC_DST | `FX_INE_DONE);
	t3_done("am_wrap src", 0, csr);
	for(i=0;i<40;i=i+1)
		fx_check("am_wrap source ring", t3_mrd(0, 32'h8000 + i*4),
			t3_mrd(0, 32'h1000 + (i % 16)*4));
	t2_checks = t2_checks + 1;

	$display("am_wrap: destination in an 8-word ring (AM1 0x10), 20 words");
	t3_fill(0, 32'h1100, 0, 32'h8100, 20);
	t2_wr(`CH0_AM0, 32'hffff_fff0);
	t2_wr(`CH0_AM1, 32'h0000_0010);
	t3_go(0, 32'h1100, 32'h8100, 20, 8, `FX_INC_SRC | `FX_INC_DST | `FX_INE_DONE);
	t3_done("am_wrap dst", 0, csr);
	for(i=0;i<8;i=i+1)
		fx_check("am_wrap destination ring", t3_mrd(0, 32'h8100 + i*4),
			t3_mrd(0, 32'h1100 + ((i < 4) ? i + 16 : i + 8)*4));
	for(i=8;i<20;i=i+1)
		fx_check("am_wrap past the ring untouched", t3_mrd(0, 32'h8100 + i*4),
			32'hdead_0000 | i);
	t2_checks = t2_checks + 1;
	t2_wr(`CH0_AM1, 32'hffff_fff0);
	t2_report;
endtask

task automatic progress_rb;
	integer n, mid, done, last;
	reg [31:0] sz, a0, a1, sz2, csr;

	$display("progress_rb: ch0 128 words in chunks of 8; TXSZ/ADR0/ADR1 while running");
	t3_fill(0, 32'h1000, 0, 32'h8000, 128);
	t2_wr(`INT_MASKA, 32'h0000_0001);
	t3_go(0, 32'h1000, 32'h8000, 128, 8, `FX_INC_SRC | `FX_INC_DST | `FX_INE_DONE);
	n = 0;
	mid = 0;
	last = 0;
	while(!inta_o && n < 2000)
	   begin
		m0.wb_rd1(`REG_BASE + `CH0_TXSZ, 4'hf, sz);
		m0.wb_rd1(`REG_BASE + `CH0_ADR0, 4'hf, a0);
		m0.wb_rd1(`REG_BASE + `CH0_ADR1, 4'hf, a1);
		m0.wb_rd1(`REG_BASE + `CH0_TXSZ, 4'hf, sz2);
		n = n + 1;
		if(sz != sz2)	continue;		// straddled an update
		done = 128 - sz[11:0];
		t2_checks = t2_checks + 1;
		fx_check("progress_rb CHK_SZ kept", sz[26:16], 8);
		fx_check("progress_rb ADR0 = src + done", a0, 32'h1000 + done*4);
		fx_check("progress_rb ADR1 = dst + done", a1, 32'h8000 + done*4);
		if(done < last)
			fx_check("progress_rb size only goes down", done, last);
		if(done % 8 != 0 && sz[11:0] != 0)
			fx_check("progress_rb at a chunk boundary", done % 8, 0);
		if(done > 0 && done < 128 && done != last)	mid = mid + 1;
		last = done;
	   end
	$display("progress_rb: %0d reads, %0d distinct mid-transfer states", n, mid);
	fx_check("progress_rb saw progress", mid > 0, 1);
	t3_done("progress_rb", 0, csr);
	t2_chk(`CH0_TXSZ, 32'h0008_0000, 32'h07ff_0fff);
	t2_chk(`CH0_ADR0, 32'h1000 + 128*4, 32'hffff_ffff);
	t2_chk(`CH0_ADR1, 32'h8000 + 128*4, 32'hffff_ffff);
	t3_cmp("progress_rb", 0, 32'h1000, 0, 32'h8000, 128);
	t2_report;
endtask

// Descriptor i at 0x100 + 16*i: word0 {EOL, mode[19:16], size}, src, dst, next
task automatic t3_desc(input integer i, input bit eol, input [3:0] mode,
		input integer tot, input [31:0] src, input [31:0] dst);
	s0.mem[64 + i*4] = (eol << 20) | (mode << 16) | tot[11:0];
	s0.mem[65 + i*4] = src;
	s0.mem[66 + i*4] = dst;
	s0.mem[67 + i*4] = 32'h100 + (i + 1)*16;
endtask

task automatic desc_csr_read;
	integer n;
	reg [31:0] csr;
	reg [3:0] m1;

	// mode {INC_SRC, INC_DST, SRC_SEL, DST_SEL}
	$display("desc_csr_read: desc 0 wb1 -> wb0 (mode e), desc 1 wb0 -> wb1 (mode d, EOL)");
	t3_fill(1, 32'h1000, 0, 32'h8000, 96);
	t3_fill(0, 32'h1400, 1, 32'h8400, 16);
	t3_desc(0, 0, 4'he, 96, 32'h1000, 32'h8000);
	t3_desc(1, 1, 4'hd, 16, 32'h1400, 32'h8400);
	t2_wr(`INT_MASKA, 32'h0000_0001);
	t2_wr(`PTR0, 32'h100);
	t2_wr(`CH0_TXSZ, 32'h0008_0000);
	t2_wr(`CH0_CSR, `FX_EN | `T2_USE_ED | `FX_INE_DONE);	// CSR[4:1] = 0
	n = 0;
	m1 = 0;
	while(m1 == 0 && !inta_o && n < 500)
	   begin
		m0.wb_rd1(`REG_BASE + `CH0_CSR, 4'hf, csr);
		m1 = csr[4:1];
		n = n + 1;
	   end
	$display("desc_csr_read: CSR = %h after %0d reads", csr, n);
	t2_checks = t2_checks + 1;
	fx_check("desc_csr_read CSR[4:1] after descriptor 0", m1, 4'he);
	t3_done("desc_csr_read", 0, csr);
	fx_check("desc_csr_read CSR[4:1] after descriptor 1", csr[4:1], 4'hd);
	fx_check("desc_csr_read USE_ED kept", csr & `T2_USE_ED, `T2_USE_ED);
	t3_cmp("desc_csr_read 0", 1, 32'h1000, 0, 32'h8000, 96);
	t3_cmp("desc_csr_read 1", 0, 32'h1400, 1, 32'h8400, 16);
	t2_report;
endtask

task automatic desc_chain_rand;
	integer it, nd, i, ch, chunk;
	integer tot[5];
	reg [3:0] mode[5];
	reg [31:0] csr;

	t2_wr(`INT_MASKA, 32'h0000_000f);
	for(it=0;it<6;it=it+1)
	   begin
		ch = $urandom_range(3, 0);
		nd = $urandom_range(5, 2);
		chunk = $urandom_range(16, 1);
		$display("desc_chain_rand %0d: ch%0d, %0d descriptors, chunk %0d", it, ch, nd, chunk);
		for(i=0;i<nd;i=i+1)
		   begin
			tot[i] = $urandom_range(64, 1);
			mode[i] = 4'hc | $urandom_range(3, 0);
			t3_fill(mode[i][1], 32'h1000 + i*256, mode[i][0], 32'h8000 + i*256, tot[i]);
			t3_desc(i, i == nd - 1, mode[i], tot[i], 32'h1000 + i*256, 32'h8000 + i*256);
			$display("  desc %0d: mode %h, %0d words", i, mode[i], tot[i]);
		   end
		t2_wr(t2_choff(ch, 0), 32'h0);
		t2_wr(t2_choff(ch, 6), 32'h100);
		t2_wr(t2_choff(ch, 1), chunk << 16);
		t2_wr(t2_choff(ch, 0), `FX_EN | `T2_USE_ED | `FX_INE_ERR | `FX_INE_DONE);
		t3_done("desc_chain_rand", ch, csr);
		for(i=0;i<nd;i=i+1)
			t3_cmp($sformatf("desc_chain_rand %0d desc %0d", it, i),
				mode[i][1], 32'h1000 + i*256, mode[i][0], 32'h8000 + i*256, tot[i]);
	   end
	t2_report;
endtask
