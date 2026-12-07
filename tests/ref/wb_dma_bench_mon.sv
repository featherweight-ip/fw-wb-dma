// Bench checkers for any pin-compatible wb_dma (testplan.md "Verification
// strategy"): they look only at the DUT's pins, so the same checks run on the
// reference and on the fw-hdl design (+define+WB_DMA_DUT=<module>).
//
//   wb_bus_mon   E1: Wishbone handshake rules on one port; counts accesses
//   wb_irq_mon   E1: inta_o/intb_o edges
//   wb_dma_sb    E4: every DMA master write of a register-programmed transfer
//                carries the word the DMA read from the matching source word
//
// Each keeps `errors`; the bench adds them to error_cnt in finish_run and
// each prints one summary line (grep `^SB: \|^MON: `).

module wb_bus_mon #(parameter string NAME = "wb") (
	input		clk,
	input		rst,
	input	[31:0]	adr,
	input	[31:0]	dat_w,
	input	[3:0]	sel,
	input		we,
	input		cyc,
	input		stb,
	input		ack,
	input		err,
	input		rty
);
integer		errors = 0;
integer		n_rd = 0, n_wr = 0, n_err = 0, n_rty = 0, n_abort = 0;
reg		pend = 0;	// stb seen without a response last cycle
reg	[31:0]	p_adr, p_dat;
reg	[3:0]	p_sel;
reg		p_we;

task automatic fail(input string msg);
	errors = errors + 1;
	$display("ERROR: MON %0s: %0s at %0t", NAME, msg, $time);
endtask

always @(posedge clk)
	if(rst)	pend <= 0;
	else
	   begin
		if(stb & !cyc)			fail("stb without cyc");
		if((ack + err + rty) > 1)	fail("more than one of ack/err/rty");
		if((ack | err | rty) & !(cyc & stb))
						fail("response without cyc&stb");
		if(pend & cyc & stb & ((adr != p_adr) | (we != p_we) | (sel != p_sel) |
		   (we & (dat_w != p_dat))))
					   begin
						fail("request changed before its response");
						$display("  was adr=%h we=%b sel=%h dat=%h, now adr=%h we=%b sel=%h dat=%h",
							p_adr, p_we, p_sel, p_dat, adr, we, sel, dat_w);
					   end
		// dropping cyc ends the cycle (an abort; the reference does it after
		// a bus error); dropping stb alone with cyc held is a violation
		if(pend & !cyc)			n_abort = n_abort + 1;
		else if(pend & !stb)		fail("request dropped before its response");
		if(cyc & stb & ack)	if(we) n_wr = n_wr + 1; else n_rd = n_rd + 1;
		if(cyc & stb & err)	n_err = n_err + 1;
		if(cyc & stb & rty)	n_rty = n_rty + 1;
		pend <= cyc & stb & !(ack | err | rty);
		p_adr <= adr; p_dat <= dat_w; p_sel <= sel; p_we <= we;
	   end

task report;
	$display("MON: %0s rd=%0d wr=%0d err=%0d rty=%0d abort=%0d errors=%0d",
		NAME, n_rd, n_wr, n_err, n_rty, n_abort, errors);
endtask
endmodule


module wb_irq_mon (
	input		clk,
	input		rst,
	input		inta,
	input		intb
);
integer		errors = 0;
integer		a_rise = 0, a_fall = 0, b_rise = 0, b_fall = 0;
reg		a_q = 0, b_q = 0;

always @(posedge clk)
	if(rst)	begin a_q <= 0; b_q <= 0; end
	else
	   begin
		if($isunknown({inta, intb}))
		   begin
			errors = errors + 1;
			$display("ERROR: MON irq: X on inta/intb at %0t", $time);
		   end
		if(inta & !a_q)	a_rise = a_rise + 1;
		if(!inta & a_q)	a_fall = a_fall + 1;
		if(intb & !b_q)	b_rise = b_rise + 1;
		if(!intb & b_q)	b_fall = b_fall + 1;
		a_q <= inta; b_q <= intb;
	   end

task report;
	$display("MON: irq inta rise=%0d fall=%0d intb rise=%0d fall=%0d errors=%0d",
		a_rise, a_fall, b_rise, b_fall, errors);
endtask
endmodule


// Register map and CSR bits are the reference's (wb_dma_defines.v, tests).
// ADR0 is the source on interface CSR[2] (SRC_SEL), ADR1 the destination on
// CSR[1] (DST_SEL); 0 = wb0, 1 = wb1. A USE_ED channel's PTR, and the
// next-pointer word of every descriptor the DMA reads from a known pointer,
// mark descriptor addresses; once the DMA has read words 0-2 of one, it is a
// segment like a register-programmed transfer (word0: [11:0] size, [16]
// DST_SEL, [17] SRC_SEL, [18] INC_DST, [19] INC_SRC; word1 source, word2
// destination; word3 next pointer). Transfers with a narrowed address mask
// are not modelled (`skipped`); writes outside every transfer (pass-through,
// descriptor write-back) count as `unmatched`.
module wb_dma_sb #(parameter CH_COUNT = 4, parameter [3:0] RF_ADDR = 4'hb) (
	input		clk,
	input		rst,
	// slave ports (host programming), as seen on the DUT pins
	input	[31:0]	s0_adr, s0_dat,
	input		s0_we, s0_cyc, s0_stb, s0_ack,
	input	[31:0]	s1_adr, s1_dat,
	input		s1_we, s1_cyc, s1_stb, s1_ack,
	// master ports (DMA traffic)
	input	[31:0]	m0_adr, m0_dat_w, m0_dat_r,
	input		m0_we, m0_cyc, m0_stb, m0_ack,
	input	[31:0]	m1_adr, m1_dat_w, m1_dat_r,
	input		m1_we, m1_cyc, m1_stb, m1_ack
);
integer		errors = 0;
integer		checks = 0, unmatched = 0, xfers = 0, skipped = 0, descs = 0;
// D27 (reference only): EN=0 mid-chunk finishes the chunk with frozen
// addresses. While a test sets d27_hold, ch0 data mismatches count in d27.
bit		d27_hold = 0;
integer		d27 = 0;

// programmed registers (as written) and the snapshot taken at CH_EN
reg	[31:0]	csr_w[CH_COUNT], txsz_w[CH_COUNT], adr0_w[CH_COUNT], adr1_w[CH_COUNT], ptr_w[CH_COUNT];
reg		am0_n[CH_COUNT], am1_n[CH_COUNT];	// mask narrower than reset
reg		act[CH_COUNT];		// snapshot is matchable
reg	[31:0]	x_src[CH_COUNT], x_dst[CH_COUNT];
reg	[11:0]	x_sz[CH_COUNT];
reg		x_sif[CH_COUNT], x_dif[CH_COUNT], x_isrc[CH_COUNT], x_idst[CH_COUNT];
integer		x_seq[CH_COUNT], x_wcnt[CH_COUNT];
integer		seq = 0;

// descriptors: words read so far, by byte address of word 0
bit	[31:0]	d_w[bit [31:0]][3];
bit	[2:0]	d_seen[bit [31:0]];
// segments from descriptors, by descriptor address
bit	[31:0]	g_src[bit [31:0]], g_dst[bit [31:0]];
bit	[11:0]	g_sz[bit [31:0]];
bit	[3:0]	g_mode[bit [31:0]];	// {INC_SRC, INC_DST, SRC_SEL, DST_SEL}
int		g_seq[bit [31:0]], g_wcnt[bit [31:0]];

// last word the DMA read, by {interface, word address}
bit	[31:0]	rd_mem[bit [30:0]];

initial for(int c = 0; c < CH_COUNT; c++)
   begin
	act[c] = 0; am0_n[c] = 0; am1_n[c] = 0; x_seq[c] = 0; x_wcnt[c] = 0;
	csr_w[c] = 0; ptr_w[c] = 0; txsz_w[c] = 0; adr0_w[c] = 0; adr1_w[c] = 0;
   end

task automatic reg_write(input [31:0] a, input [31:0] d);
	int c, r;
	if(a[31:28] != RF_ADDR || a[7:0] < 8'h20)	return;
	c = (a[7:0] - 8'h20) >> 5;
	r = a[4:2];
	if(c >= CH_COUNT)	return;
	case(r)
	0: begin
		csr_w[c] = d;
		if(d[0])
		   begin
			if(am0_n[c] | am1_n[c])
			   begin
				act[c] = 0; skipped = skipped + 1;
			   end
			else if(d[7])
			   begin
				act[c] = 0;
				if(!d_seen.exists({ptr_w[c][31:4], 4'h0}))
					d_seen[{ptr_w[c][31:4], 4'h0}] = 0;
			   end
			else
			   begin
				act[c] = 1; xfers = xfers + 1; seq = seq + 1;
				x_seq[c] = seq; x_wcnt[c] = 0;
				x_src[c] = {adr0_w[c][31:2], 2'b0};
				x_dst[c] = {adr1_w[c][31:2], 2'b0};
				x_sz[c] = txsz_w[c][11:0];
				x_sif[c] = d[2]; x_dif[c] = d[1];
				x_isrc[c] = d[4]; x_idst[c] = d[3];
			   end
		   end
	   end
	1: txsz_w[c] = d;
	2: adr0_w[c] = d;
	3: am0_n[c] = (d[31:4] != 28'hfffffff);
	4: adr1_w[c] = d;
	5: am1_n[c] = (d[31:4] != 28'hfffffff);
	6: ptr_w[c] = d;
	default: ;
	endcase
endtask

task automatic dma_write(input bit ifc, input [31:0] a, input [31:0] d);
	int best = -1, bseq = -1;
	bit gbest = 0;
	bit [31:0] gkey, bsrc, bdst;
	bit [11:0] bsz;
	bit bsif, bisrc, bidst;
	int k;
	bit [31:0] s;
	bit [30:0] key;
	for(int c = 0; c < CH_COUNT; c++)
		if(act[c] && x_dif[c] == ifc && x_sz[c] != 0 &&
		   (x_idst[c] ? (a[31:2] >= x_dst[c][31:2] &&
				 a[31:2] - x_dst[c][31:2] < x_sz[c])
			      : (a[31:2] == x_dst[c][31:2])) &&
		   x_seq[c] > bseq)
		   begin
			best = c; bseq = x_seq[c];
			bsrc = x_src[c]; bdst = x_dst[c]; bsz = x_sz[c];
			bsif = x_sif[c]; bisrc = x_isrc[c]; bidst = x_idst[c];
		   end
	foreach(g_seq[b])
		if(g_mode[b][0] == ifc && g_sz[b] != 0 &&
		   (g_mode[b][2] ? (a[31:2] >= g_dst[b][31:2] &&
				   a[31:2] - g_dst[b][31:2] < g_sz[b])
				: (a[31:2] == g_dst[b][31:2])) &&
		   g_seq[b] > bseq)
		   begin
			best = 0; gbest = 1; gkey = b; bseq = g_seq[b];
			bsrc = {g_src[b][31:2], 2'b0}; bdst = {g_dst[b][31:2], 2'b0}; bsz = g_sz[b];
			bsif = g_mode[b][1]; bisrc = g_mode[b][3]; bidst = g_mode[b][2];
		   end
	if(best < 0)
	   begin
		unmatched = unmatched + 1;
		return;
	   end
	if(gbest)
	   begin
		k = bidst ? (a[31:2] - bdst[31:2]) : (g_wcnt[gkey] % bsz);
		g_wcnt[gkey] = g_wcnt[gkey] + 1;
	   end
	else
	   begin
		k = bidst ? (a[31:2] - bdst[31:2]) : (x_wcnt[best] % bsz);
		x_wcnt[best] = x_wcnt[best] + 1;
	   end
	s = bisrc ? bsrc + (k << 2) : bsrc;
	key = {bsif, s[31:2]};
	checks = checks + 1;
	if(!rd_mem.exists(key))
	   begin
		errors = errors + 1;
		$display("ERROR: SB %0s: write wb%0d %h before the DMA read its source wb%0d %h at %0t",
			gbest ? $sformatf("desc %h", gkey) : $sformatf("ch%0d", best), ifc, a, bsif, s, $time);
	   end
	else if(rd_mem[key] !== d && d27_hold && !gbest && best == 0)
		d27 = d27 + 1;
	else if(rd_mem[key] !== d)
	   begin
		errors = errors + 1;
		$display("ERROR: SB %0s: write wb%0d %h data %h, source wb%0d %h read %h at %0t",
			gbest ? $sformatf("desc %h", gkey) : $sformatf("ch%0d", best), ifc, a, d, bsif, s,
			rd_mem[key], $time);
	   end
endtask

task automatic dma_read(input bit ifc, input [31:0] a, input [31:0] d);
	bit [31:0] b;
	int w;
	rd_mem[{ifc, a[31:2]}] = d;
	b = {a[31:4], 4'h0};
	w = a[3:2];
	if(!d_seen.exists(b))	return;
	if(w == 3)
	   begin
		if(!d_seen.exists({d[31:4], 4'h0}))	d_seen[{d[31:4], 4'h0}] = 0;
		return;
	   end
	d_w[b][w] = d;
	d_seen[b][w] = 1;
	if(d_seen[b] == 3'b111)
	   begin
		d_seen[b] = 0;
		descs = descs + 1; seq = seq + 1;
		g_seq[b] = seq; g_wcnt[b] = 0;
		g_sz[b] = d_w[b][0][11:0]; g_mode[b] = d_w[b][0][19:16];
		g_src[b] = d_w[b][1]; g_dst[b] = d_w[b][2];
	   end
endtask

always @(posedge clk)
	if(!rst)
	   begin
		if(s0_cyc & s0_stb & s0_we & s0_ack)	reg_write(s0_adr, s0_dat);
		if(s1_cyc & s1_stb & s1_we & s1_ack)	reg_write(s1_adr, s1_dat);
		if(m0_cyc & m0_stb & m0_ack)
			if(m0_we)	dma_write(0, m0_adr, m0_dat_w);
			else		dma_read(0, m0_adr, m0_dat_r);
		if(m1_cyc & m1_stb & m1_ack)
			if(m1_we)	dma_write(1, m1_adr, m1_dat_w);
			else		dma_read(1, m1_adr, m1_dat_r);
	   end

task report;
	$display("SB: xfers=%0d descs=%0d skipped=%0d checks=%0d mismatches=%0d unmatched=%0d d27=%0d",
		xfers, descs, skipped, checks, errors, unmatched, d27);
endtask
endmodule
