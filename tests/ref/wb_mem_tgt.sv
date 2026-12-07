// Wishbone memory target for the wb_dma bench (testplan.md "Bench structure":
// WB0/WB1 memory targets). Drop-in for upstream's wb_slv (same ports, and the
// `mem[]`, `delay` and `fill_mem` names the upstream tests use), plus the
// fixture rules of sw-model-architecture.md "Fixtures":
//
//   waits   per access: `delay` (set by tests) + a random 0..max_waits, where
//           max_waits comes from +waits=<n> (default 0); +seed=<n> varies the
//           draw. With max_waits=0 the cycle timing is upstream's.
//   err     err_range(lo, hi): every access with lo <= adr <= hi ends in err
//           (the matching access itself). err_after(n): after n more accesses
//           end, the next one ends in err, once (a reaction on access k acts
//           on access k+1). err_clear drops both.
//   rty     rty_range(lo, hi): every access with lo <= adr <= hi ends in rty
//           (no write, no data) until rty_clear. err wins over rty.
//
// An access that ends in err does not write memory and returns no data.
// `accesses`, `errs` and `rtys` count ended accesses, for tests and the report.

module wb_mem_tgt(clk, rst, adr, din, dout, cyc, stb, sel, we, ack, err, rty);
parameter	mem_size = 13;
parameter	[31:0] seed_salt = 0;
localparam	sz = (1<<mem_size)-1;

input		clk, rst;
input	[31:0]	adr, din;
output	[31:0]	dout;
input		cyc, stb;
input	[3:0]	sel;
input		we;
output		ack, err, rty;

reg	[31:0]	mem[sz:0];
reg	[31:0]	dout;
reg	[5:0]	delay;
integer		max_waits;

// Waits for the current access: drawn when the previous one ends
reg	[31:0]	rnd;
integer		need, cnt;
// Error rules
reg		rng_en, cnt_en, rty_en;
reg	[31:0]	rng_lo, rng_hi, rty_lo, rty_hi;
integer		cnt_left;
integer		accesses, errs, rtys;

wire		req = cyc & stb;
wire		done = req & (cnt >= need + delay);
wire		err_now = (rng_en & adr >= rng_lo & adr <= rng_hi) | (cnt_en & cnt_left == 0);
wire		rty_now = !err_now & rty_en & adr >= rty_lo & adr <= rty_hi;
wire		ack_w = done & !err_now & !rty_now;
wire		err_w = done & err_now;
wire		rty_w = done & rty_now;
wire	[31:0]	tmp = mem[adr[mem_size+1:2]];

assign	#3 ack = ack_w;
assign	#3 err = err_w;
assign	#3 rty = rty_w;

function [31:0] xs32(input [31:0] x);
reg	[31:0]	y;
begin
	y = x ^ (x << 13);
	y = y ^ (y >> 17);
	xs32 = y ^ (y << 5);
end
endfunction

function integer draw(input [31:0] r);
	draw = (max_waits == 0) ? 0 : (r % (max_waits + 1));
endfunction

integer		seed;
initial
   begin
	delay = 0;
	rng_en = 0;
	cnt_en = 0;
	rty_en = 0;
	cnt_left = 0;
	accesses = 0;
	errs = 0;
	rtys = 0;
	cnt = 0;
	if(!$value$plusargs("waits=%d", max_waits))	max_waits = 0;
	if(!$value$plusargs("seed=%d", seed))		seed = 1;
	rnd = xs32(seed ^ seed_salt ^ 32'h9e3779b9);
	need = draw(rnd);
	#2;
	$display("INFO: wb_mem_tgt %m: %0d words, random waits 0..%0d", sz+1, max_waits);
   end

always @(posedge clk)
	if(done)
	   begin
		if(we & !err_now & !rty_now)
		   begin
			if(sel[3])	mem[adr[mem_size+1:2]][31:24] <= #1 din[31:24];
			if(sel[2])	mem[adr[mem_size+1:2]][23:16] <= #1 din[23:16];
			if(sel[1])	mem[adr[mem_size+1:2]][15:08] <= #1 din[15:08];
			if(sel[0])	mem[adr[mem_size+1:2]][07:00] <= #1 din[07:00];
		   end
		accesses <= accesses + 1;
		if(err_now)	errs <= errs + 1;
		if(rty_now)	rtys <= rtys + 1;
		if(cnt_en)
		   begin
			if(cnt_left == 0)	cnt_en <= 0;
			else			cnt_left <= cnt_left - 1;
		   end
		rnd = xs32(rnd);
		need <= draw(rnd);
		cnt <= 0;
	   end
	else if(req)	cnt <= cnt + 1;
	else		cnt <= 0;

always @(sel or tmp or req or we or ack_w)
	if(req & !we & ack_w)
	   begin
		dout[31:24] <= #1 sel[3] ? tmp[31:24] : 8'hxx;
		dout[23:16] <= #1 sel[2] ? tmp[23:16] : 8'hxx;
		dout[15:08] <= #1 sel[1] ? tmp[15:08] : 8'hxx;
		dout[07:00] <= #1 sel[0] ? tmp[07:00] : 8'hxx;
	   end
	else	dout <= #1 32'hzzzz_zzzz;

task fill_mem;
input		mode;
integer		n, mode;
begin
for(n=0;n<(sz+1);n=n+1)
   begin
	case(mode)
	   0:	mem[n] = { ~n[15:0], n[15:0] };
	   1:	mem[n] = $random;
	endcase
   end
end
endtask

task err_range(input [31:0] lo, input [31:0] hi);
begin
	rng_lo = lo;
	rng_hi = hi;
	rng_en = 1;
end
endtask

task err_after(input integer n);
begin
	cnt_left = n;
	cnt_en = 1;
end
endtask

task err_clear;
begin
	rng_en = 0;
	cnt_en = 0;
end
endtask

task rty_range(input [31:0] lo, input [31:0] hi);
begin
	rty_lo = lo;
	rty_hi = hi;
	rty_en = 1;
end
endtask

task rty_clear;
	rty_en = 0;
endtask

task report;
	$display("MON: %m accesses=%0d errs=%0d rtys=%0d max_waits=%0d", accesses, errs, rtys,
		max_waits);
endtask

endmodule
