// PS/2 mouse port for the CP/M core (I/O ports DCh-DFh)
//
// Copyright (C) 2026 omnicron-c64. GPL-3.0-or-later.
//
// The controller sends each PS/2 mouse packet through user_io (command 70h), which
// gives a strobe with 9-bit signed movement (y up) and the button bits. Movement adds
// up (12-bit signed, held at +-2047) until the Z80 reads DCh: that read latches the
// count for DDh-DFh and starts again from zero, so software gets the movement since
// its last read without wrap-around arithmetic.
//
//   DCh  bit 7 a packet has been seen, bit 2 middle, bit 1 right, bit 0 left button
//   DDh  x movement bits 7-0      DEh  y movement bits 7-0 (positive = up)
//   DFh  bits 7-4 y movement bits 11-8, bits 3-0 x movement bits 11-8
module mouse_port (
	input             clk,
	input             strobe,     // packet valid (user_io mouse_strobe)
	input       [8:0] dx, dy,     // user_io mouse_x, mouse_y
	input       [2:0] btn,        // user_io mouse_flags[2:0]: middle, right, left
	input             rd_dc,      // one-cycle pulse at the start of an IN from DCh
	input       [1:0] sel,        // port - DCh
	output reg  [7:0] q
);

reg [11:0] ax = 0, ay = 0;      // movement since the last DCh read
reg [11:0] lx = 0, ly = 0;      // latched by the DCh read
reg  [2:0] b = 0;
reg        seen = 0;

function [11:0] sat(input [11:0] acc, input [8:0] d);	// acc + d, held at +-2047
	reg [12:0] s;
	begin
		s = {acc[11], acc} + {{4{d[8]}}, d};
		sat = (s[12] != s[11]) ? (s[12] ? 12'h801 : 12'h7FF) : s[11:0];
	end
endfunction

always @(posedge clk) begin
	if (rd_dc) begin
		lx <= ax;
		ly <= ay;
		ax <= strobe ? {{3{dx[8]}}, dx} : 12'd0;   // a packet in the same cycle: next count
		ay <= strobe ? {{3{dy[8]}}, dy} : 12'd0;
	end else if (strobe) begin
		ax <= sat(ax, dx);
		ay <= sat(ay, dy);
	end
	if (strobe) begin
		b    <= btn;
		seen <= 1;
	end
end

always @(*)
	case (sel)
		2'd0: q = {seen, 4'd0, b};
		2'd1: q = lx[7:0];
		2'd2: q = ly[7:0];
		2'd3: q = {ly[11:8], lx[11:8]};
	endcase

endmodule
