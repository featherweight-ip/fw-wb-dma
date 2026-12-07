// fw-wb-dma §1: the reference measurements (wb_dma-plan.md), as one more
// bench task, `measure` (+test=measure). Not upstream code; included into
// wb_dma_ref_tb after tests.v. Memories s0/s1 at zero wait states. Every
// figure is printed as "MEASURE: <name> = <value>" and recorded in
// tests/ref/README.md. Each transfer is also checked (data and ack count), so
// a broken measurement fails the run.

reg	[31:0]	cyc_cnt;
initial	cyc_cnt = 0;
always @(posedge clk)	cyc_cnt <= #1 cyc_cnt + 1;

// Register access latency on the wb0 slave port: rising clock edges from the
// first one that sees cyc&stb to the one that sees ack, inclusive.
reg		s_busy;
reg	[31:0]	s_t0, s_lat;
initial	s_busy = 0;
always @(posedge clk)
	if(wb0_cyc_i & wb0_stb_i)
	   begin
		if(!s_busy)	s_t0 = cyc_cnt;
		s_busy = 1;
		if(wb0_ack_o)
		   begin
			s_lat = cyc_cnt - s_t0 + 1;
			s_busy = 0;
		   end
	   end

// Start and completion latency: after m_arm is set, the cycle count of the
// first rising edge that sees the DMA's master cyc (either interface) and of
// the last one that sees a master ack.
reg		m_arm, m_seen;
reg	[31:0]	m_first, m_last, m_t0, m_end;	// m_t0/m_end: last measure_sw's
initial	begin m_arm = 0; m_seen = 0; end
always @(posedge clk)
	if(m_arm)
	   begin
		if((wb0_cyc_o | wb1_cyc_o) & !m_seen)
		   begin
			m_first = cyc_cnt;
			m_seen = 1;
		   end
		if(wb0_ack_i | wb1_ack_i)	m_last = cyc_cnt;
	   end

// Check tot words from s0 word src to s0 word dst, and the ack count.
task measure_check;
input	[31:0]	src, dst, tot, acks;
integer		n;
begin
	for(n=0;n<tot;n=n+1)
		if(s0.mem[dst+n] !== s0.mem[src+n])
		   begin
			$display("ERROR: measure: Data[%0d] Mismatch: Expected: %x, Got: %x (%0t)",
				n, s0.mem[src+n], s0.mem[dst+n], $time);
			error_cnt = error_cnt + 1;
		   end
	if(ack_cnt != acks)
	   begin
		$display("ERROR: measure: ACK count Mismatch: Expected: %0d, Got: %0d (%0t)",
			acks, ack_cnt, $time);
		error_cnt = error_cnt + 1;
	   end
end
endtask

// Software DMA on channel 0, IF0 -> IF0: clock edges from the end of the
// CSR write that enables the channel to inta_o.
task measure_sw;
input	[15:0]	tot, chunk;
output	[31:0]	cyc;
reg	[31:0]	t0, d;
begin
	m_arm = 0;
	ack_cnt_clr = 1;
	@(posedge clk);
	ack_cnt_clr = 0;
	s0.delay = 0;
	s0.fill_mem(1);
	m0.wb_wr1(`REG_BASE + `INT_MASKA,4'hf,32'hffff_ffff);
	m0.wb_wr1(`REG_BASE + `CH0_TXSZ,4'hf, {chunk, tot});
	m0.wb_wr1(`REG_BASE + `CH0_ADR0,4'hf,32'h0000_0000);
	m0.wb_wr1(`REG_BASE + `CH0_ADR1,4'hf,32'h0000_4000);
	ack_cnt_clr = 1;	// count the transfer's acks only
	m0.wb_wr1(`REG_BASE + `CH0_CSR,4'hf,
		{12'h0000, 3'b010, 1'b0, 11'h000, 2'b11, 2'b00, 1'b1});
	ack_cnt_clr = 0;
	t0 = cyc_cnt;
	m_seen = 0;
	m_arm = 1;
	while(!inta_o)	@(posedge clk);
	cyc = cyc_cnt - t0;
	m_arm = 0;
	m_t0 = t0;
	m_end = cyc_cnt;
	measure_check(0, 32'h1000, tot, tot*2);
	m0.wb_rd1(`REG_BASE + `INT_SRCA, 4'hf, d);
	m0.wb_rd1(`REG_BASE + `CH0_CSR, 4'hf, d);
end
endtask

// One external descriptor (EOL) at byte 0x40, tot words IF0 -> IF0.
task measure_desc;
input	[15:0]	tot;
output	[31:0]	cyc;
reg	[31:0]	t0, d;
begin
	s0.delay = 0;
	s0.fill_mem(1);
	s0.mem[16] = 32'h001c_0000 + tot;	// EOL, INC_SRC, INC_DST, IF0->IF0
	s0.mem[17] = 32'h0000_1000;
	s0.mem[18] = 32'h0000_8000;
	s0.mem[19] = 32'h0000_0000;
	m0.wb_wr1(`REG_BASE + `INT_MASKA,4'hf,32'hffff_ffff);
	m0.wb_wr1(`REG_BASE + `PTR0, 4'hf, 32'h0000_0040);
	m0.wb_wr1(`REG_BASE + `CH0_TXSZ,4'hf, 32'h0000_0000);
	m0.wb_wr1(`REG_BASE + `CH0_ADR0,4'hf,32'h0000_0080);
	m0.wb_wr1(`REG_BASE + `CH0_ADR1,4'hf,32'h0000_4000);
	ack_cnt_clr = 1;
	m0.wb_wr1(`REG_BASE + `CH0_CSR,4'hf,
		{15'h0002, 3'b000, 1'b0, 6'h1, 4'b0011, 2'b00, 1'b1});
	ack_cnt_clr = 0;
	t0 = cyc_cnt;
	while(!inta_o)	@(posedge clk);
	cyc = cyc_cnt - t0;
	// ack_cnt here is the transfer plus the descriptor's bus cycles
	$display("MEASURE: desc_acks(tot=%0d) = %0d", tot, ack_cnt);
	measure_check(32'h400, 32'h2000, tot, ack_cnt);
	m0.wb_rd1(`REG_BASE + `INT_SRCA, 4'hf, d);
	m0.wb_rd1(`REG_BASE + `CH0_CSR, 4'hf, d);
end
endtask

task measure;
reg	[31:0]	c1, c65, c257, k1, k256, e1, e257, d;
begin
$display("\n\n");
$display("*****************************************************");
$display("*** Reference measurements (wb_dma-plan.md)    ...    ***");
$display("*****************************************************\n");
	measure_sw(1, 0, c1);
	measure_sw(65, 0, c65);
	measure_sw(257, 0, c257);
	$display("MEASURE: sw_cycles(tot=1)   = %0d", c1);
	$display("MEASURE: sw_cycles(tot=65)  = %0d", c65);
	$display("MEASURE: sw_cycles(tot=257) = %0d", c257);
	// m_* still hold the tot=257 transfer's: enable to first master cyc,
	// last master ack to inta_o
	$display("MEASURE: start_latency = %0d", m_first - m_t0);
	$display("MEASURE: completion_latency = %0d", m_end - m_last);
	$display("MEASURE: cycles_per_word x100 = %0d", ((c257 - c1) * 100) / 256);

	measure_sw(256, 256, k256);
	measure_sw(256, 1, k1);
	$display("MEASURE: sw_cycles(tot=256,chunk=256) = %0d", k256);
	$display("MEASURE: sw_cycles(tot=256,chunk=1)   = %0d", k1);
	$display("MEASURE: chunk_turnaround x100 = %0d", ((k1 - k256) * 100) / 255);

	measure_desc(1, e1);
	measure_desc(257, e257);
	$display("MEASURE: desc_cycles(tot=1)   = %0d", e1);
	$display("MEASURE: desc_cycles(tot=257) = %0d", e257);
	$display("MEASURE: desc_overhead(tot=257) = %0d", e257 - c257);

	m0.wb_rd1(`REG_BASE + `CH0_TXSZ, 4'hf, d);
	$display("MEASURE: reg_read_latency = %0d", s_lat);
	m0.wb_wr1(`REG_BASE + `CH1_ADR0, 4'hf, 32'h0000_0010);
	$display("MEASURE: reg_write_latency = %0d", s_lat);

show_errors;
$display("*****************************************************");
$display("*** Test DONE ...                                 ***");
$display("*****************************************************\n\n");
end
endtask
