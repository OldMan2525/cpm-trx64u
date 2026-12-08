// Single-clock true dual-port RAM (infers M9K on Cyclone III).
`timescale 1ns/1ps
module dpram #(parameter AW = 9, parameter DW = 8, parameter INIT = "") (
	input               clk,
	input      [AW-1:0] a_addr,
	input      [DW-1:0] a_din,
	input               a_we,
	output reg [DW-1:0] a_q,
	input      [AW-1:0] b_addr,
	input      [DW-1:0] b_din,
	input               b_we,
	output reg [DW-1:0] b_q
);
	reg [DW-1:0] mem [0:(1<<AW)-1];
	generate if (INIT != "") begin : init
		initial $readmemh(INIT, mem);
	end endgenerate

	always @(posedge clk) begin
		if (a_we) mem[a_addr] <= a_din;
		a_q <= mem[a_addr];
	end
	always @(posedge clk) begin
		if (b_we) mem[b_addr] <= b_din;
		b_q <= mem[b_addr];
	end
endmodule
