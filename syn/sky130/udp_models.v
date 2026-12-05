// Behavioural stand-ins for the sky130_fd_sc_hd UDPs (primitives.v), enough
// for zero-delay functional gate-level simulation of routed netlists
// (make_vcd.sh): Verilator does not take UDP tables. Copied from fw-des for
// the W6b gate (gate_sim.sh).
module \sky130_fd_sc_hd__udp_dff$P (output reg Q, input D, input CLK);
    always @(posedge CLK) Q <= D;
endmodule
module \sky130_fd_sc_hd__udp_dff$PR (output reg Q, input D, input CLK, input RESET);
    always @(posedge CLK or posedge RESET) Q <= RESET ? 1'b0 : D;
endmodule
module \sky130_fd_sc_hd__udp_dff$PS (output reg Q, input D, input CLK, input SET);
    always @(posedge CLK or posedge SET) Q <= SET ? 1'b1 : D;
endmodule
module \sky130_fd_sc_hd__udp_dff$NSR (output reg Q, input SET, input RESET, input CLK, input D);
    always @(posedge CLK or posedge SET or posedge RESET)
        Q <= RESET ? 1'b0 : SET ? 1'b1 : D;
endmodule
module \sky130_fd_sc_hd__udp_dlatch$P (output reg Q, input D, input GATE);
    always @* if (GATE) Q = D;
endmodule
module \sky130_fd_sc_hd__udp_dlatch$lP (output reg Q, input D, input GATE);
    always @* if (GATE) Q = D;
endmodule
module \sky130_fd_sc_hd__udp_dlatch$PR (output reg Q, input D, input GATE, input RESET);
    always @* if (RESET) Q = 1'b0; else if (GATE) Q = D;
endmodule
module \sky130_fd_sc_hd__udp_mux_2to1 (output X, input A0, input A1, input S);
    assign X = S ? A1 : A0;
endmodule
module \sky130_fd_sc_hd__udp_mux_2to1_N (output Y, input A0, input A1, input S);
    assign Y = ~(S ? A1 : A0);
endmodule
module \sky130_fd_sc_hd__udp_mux_4to2 (output X, input A0, input A1, input A2, input A3, input S0, input S1);
    assign X = S1 ? (S0 ? A3 : A2) : (S0 ? A1 : A0);
endmodule
