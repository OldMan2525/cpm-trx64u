// Graphics layer: 640x400, 4 bit planes, 16 colours from a 4096-colour palette.
//
// Memory layout (SDRAM words): plane words interleaved, word = base + line*160 + x*4 + p,
// x = 0..39 (16 pixels each, bit 0 = leftmost pixel), p = plane 0..3.
//
// Fetch: during line y the next line (y+1, or line 0 during line 448) is read with
// 20 bursts of 8 words into the line buffer of its parity, while line y is shown from
// the other one. Display: the four plane words of a 16-pixel group are read in parallel
// and shifted out one pixel per pix_ce; the colour index goes through the palette.
// The outputs are registered on the same pix_ce edge as text80's r/g/b.
//
// Copyright (C) 2026 the cpm-chameleon64 authors. GPL-3.0-or-later.
`timescale 1ns/1ps
module gfx_video (
	input             clk,
	input             reset,
	input             enable,       // fetch on (after SDRAM init)
	input             pix_ce,
	input       [9:0] hc,           // from text80 (0..799)
	input       [8:0] vc,           // from text80 (0..448)
	input      [15:0] base,         // word offset of line 0 in bank 255 (multiple of 8)

	// SDRAM vid client
	output reg        vid_req = 0,
	output reg [23:0] vid_addr = 0,
	output      [2:0] vid_len,
	input             vid_ack,
	input             rd_valid,
	input       [1:0] rd_cli,
	input       [2:0] rd_idx,
	input      [15:0] rd_data,

	// palette write: index, then 12-bit colour (RRRRGGGGBBBB)
	input             pal_we,
	input       [3:0] pal_idx,
	input      [11:0] pal_rgb,
	input       [3:0] pal_ridx,     // palette read port (for the Z80)
	output     [11:0] pal_rq,

	// pixel out (valid with the text pixel of the same hc)
	output reg        g_act = 0,    // in_area the 640x400 area
	output reg  [3:0] g_idx = 0,
	output reg  [5:0] g_r = 0,
	output reg  [5:0] g_g = 0,
	output reg  [5:0] g_b = 0,

	// checksum of the low bytes fetched in the last frame, lines fetched
	output reg [15:0] frame_sum = 0,
	output reg  [8:0] lines_done = 0
);
	assign vid_len = 3'd7;

	// ---------------------------------------------------------------- palette
	reg [11:0] pal [0:15];
	function [11:0] pal_default(input [3:0] i);
		case (i)
			4'd0:  pal_default = 12'h000;  4'd1:  pal_default = 12'hA00;
			4'd2:  pal_default = 12'h0A0;  4'd3:  pal_default = 12'h00A;
			4'd4:  pal_default = 12'h0AA;  4'd5:  pal_default = 12'hAA0;
			4'd6:  pal_default = 12'hA0A;  4'd7:  pal_default = 12'hAAA;
			4'd8:  pal_default = 12'h555;  4'd9:  pal_default = 12'hF55;
			4'd10: pal_default = 12'h5F5;  4'd11: pal_default = 12'h55F;
			4'd12: pal_default = 12'h5FF;  4'd13: pal_default = 12'hFF5;
			4'd14: pal_default = 12'hF5F;  default: pal_default = 12'hFFF;
		endcase
	endfunction
	integer k;
	initial for (k = 0; k < 16; k = k + 1) pal[k] = pal_default(k);
	reg [4:0] pal_rst = 0;
	always @(posedge clk) begin
		if (reset) pal_rst <= 5'd16;
		if (pal_rst != 0) begin
			pal[pal_rst - 1'd1] <= pal_default(pal_rst - 1'd1);
			pal_rst <= pal_rst - 1'd1;
		end else if (pal_we)
			pal[pal_idx] <= pal_rgb;
	end
	assign pal_rq = pal[pal_ridx];

	// ---------------------------------------------------------------- fetch
	wire [8:0] vnext = (vc == 9'd448) ? 9'd0 : vc + 1'd1;
	wire       line_start = pix_ce && hc == 10'd0;

	reg        fbuf = 0;                // buffer being filled (= target line parity)
	reg  [4:0] burst = 0, got = 0;
	reg        active = 0;
	reg [15:0] sum = 0;
	reg  [8:0] lcount = 0;

	// line buffers: one memory per plane, address {buffer, x}
	reg [15:0] lb0 [0:127], lb1 [0:127], lb2 [0:127], lb3 [0:127];
	wire [7:0] w  = {got, rd_idx};      // word 0..159 of the line
	wire [6:0] wa = {fbuf, w[7:2]};
	wire       vid_data = rd_valid && rd_cli == 2'd1 && active;

	always @(posedge clk) begin
		if (vid_data) begin
			case (w[1:0])
				2'd0: lb0[wa] <= rd_data;
				2'd1: lb1[wa] <= rd_data;
				2'd2: lb2[wa] <= rd_data;
				default: lb3[wa] <= rd_data;
			endcase
			sum <= sum + {8'd0, rd_data[7:0]};
			if (rd_idx == 3'd7) got <= got + 1'd1;
		end

		if (line_start && enable && !active && vnext < 9'd400) begin
			if (vnext == 9'd0) begin          // new frame: publish last frame's figures
				frame_sum  <= sum;
				lines_done <= lcount;
				sum        <= 0;
				lcount     <= 0;
			end
			active   <= 1;
			fbuf     <= vnext[0];
			burst    <= 0;
			got      <= 0;
			vid_addr <= {8'hFF, base + {vnext, 7'd0} + {2'b00, vnext, 5'd0}};   // + line * 160, wraps in the bank
			vid_req  <= 1;
		end

		if (active) begin
			if (vid_ack) begin
				burst    <= burst + 1'd1;
				vid_addr <= {8'hFF, vid_addr[15:0] + 16'd8};
				if (burst == 5'd19) vid_req <= 0;
			end
			if (got == 5'd20) begin
				active <= 0;
				lcount <= lcount + 1'd1;
			end
		end
	end

	// ---------------------------------------------------------------- display
	// read address runs 2 pixels ahead; at the end of a line it points at group 0
	// of the next line's buffer
	wire       wrap = (hc >= 10'd798);
	wire [9:0] hx   = hc + 10'd2;
	wire [6:0] ra   = wrap ? {vnext[0], 6'd0} : {vc[0], hx[9:4]};
	reg [15:0] q0, q1, q2, q3;
	always @(posedge clk) begin
		q0 <= lb0[ra]; q1 <= lb1[ra]; q2 <= lb2[ra]; q3 <= lb3[ra];
	end

	reg [15:0] s0 = 0, s1 = 0, s2 = 0, s3 = 0;
	wire [3:0] idx = {s3[0], s2[0], s1[0], s0[0]};
	wire [11:0] c  = pal[idx];
	wire       in_area = (hc < 10'd640) && (vc < 9'd400);

	always @(posedge clk) begin
		if (pix_ce) begin
			g_act <= in_area;
			g_idx <= in_area ? idx : 4'd0;
			g_r   <= in_area ? {c[11:8], c[11:10]} : 6'd0;
			g_g   <= in_area ? {c[7:4],  c[7:6]}   : 6'd0;
			g_b   <= in_area ? {c[3:0],  c[3:2]}   : 6'd0;
			if (hc[3:0] == 4'd15) begin
				s0 <= q0; s1 <= q1; s2 <= q2; s3 <= q3;
			end else begin
				s0 <= s0 >> 1; s1 <= s1 >> 1; s2 <= s2 >> 1; s3 <= s3 >> 1;
			end
		end
	end
endmodule
