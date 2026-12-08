// µPD7220-compatible graphics display controller: command FIFO, parameter decoding and
// the drawing engine (dots, lines, arcs, rectangles, graphic characters / area fill,
// WDAT, RDAT, CURD). Display timing is done by text80/gfx_video; this module only gives
// them the display enable and the start address SAD.
//
// Behaviour matches tools/gdcmodel.py (the reference model, itself following the
// µPD7220 data sheet and MAME's upd7220 device), with the colour extension of
// docs/GDC7220.md: every operation is applied to each plane p with wen[p] = 1, with the
// data ANDed with color[p].
//
// Display memory: SDRAM bank 255, plane words interleaved: word FF0000h + 4*EAD + p.
// Pixel operations go through a one-group cache (the four plane words of one EAD): a
// miss writes the group back if it was changed and reads the new one (4-word bursts);
// the cache is written back and dropped at the end of every command. WDAT in replace
// mode with MASK = FFFFh writes directly, without reading.
//
// Host interface: the strobes wr_param / wr_cmd / wr_reg put one entry into the 16-entry
// FIFO (dropped when full, see status bit 1). wr_reg entries set the colour (sel 0),
// plane write enable (sel 1) or read plane (sel 2) in order with the commands.
// rd_pop takes the head byte of the 16-byte read FIFO (rdata, FFh when empty).
//
// Copyright (C) 2026 the cpm-chameleon64 authors. GPL-3.0-or-later.
`timescale 1ns/1ps
module gdc7220 (
	input             clk,
	input             reset,

	input             wr_param,
	input             wr_cmd,
	input             wr_reg,
	input       [1:0] reg_sel,
	input       [7:0] din,
	input             rd_pop,
	output      [7:0] status,
	output      [7:0] rdata,
	input             vsync,
	input             hblank,

	output reg        de = 1,
	output     [13:0] sad,

	output reg        mem_req = 0,
	output reg        mem_we = 0,
	output reg [23:0] mem_addr = 0,
	output      [2:0] mem_len,
	output    [127:0] mem_din,
	output reg  [7:0] mem_wen = 0,
	input             mem_ack,
	input             rd_valid,
	input       [1:0] rd_cli,
	input       [2:0] rd_idx,
	input      [15:0] rd_data,

	output reg        busy = 0      // a command is executing (status bit 3)
);

assign mem_len = 3'd3;

// ------------------------------------------------------------------ command decoding
localparam C_RESET = 5'd0, C_SYNC = 5'd1, C_VSYNC = 5'd2, C_CCHAR = 5'd3, C_START = 5'd4,
           C_BCTRL = 5'd5, C_ZOOM = 5'd6, C_CURS = 5'd7, C_PRAM = 5'd8, C_PITCH = 5'd9,
           C_WDAT = 5'd10, C_MASK = 5'd11, C_FIGS = 5'd12, C_FIGD = 5'd13, C_GCHRD = 5'd14,
           C_RDAT = 5'd15, C_CURD = 5'd16, C_LPRD = 5'd17, C_DMA = 5'd18, C_INVALID = 5'd19;

function [4:0] translate(input [7:0] b);
	case (b)
	8'h00: translate = C_RESET;
	8'h4B: translate = C_CCHAR;
	8'h6B: translate = C_START;
	8'h46: translate = C_ZOOM;
	8'h49: translate = C_CURS;
	8'h47: translate = C_PITCH;
	8'h4A: translate = C_MASK;
	8'h4C: translate = C_FIGS;
	8'h6C: translate = C_FIGD;
	8'h68: translate = C_GCHRD;
	8'hE0: translate = C_CURD;
	8'hC0: translate = C_LPRD;
	default:
		if      ((b & 8'hFE) == 8'h0E) translate = C_SYNC;
		else if ((b & 8'hFE) == 8'h6E) translate = C_VSYNC;
		else if ((b & 8'hFE) == 8'h0C) translate = C_BCTRL;
		else if ((b & 8'hF0) == 8'h70) translate = C_PRAM;
		else if ((b & 8'hE4) == 8'h20) translate = C_WDAT;
		else if ((b & 8'hE4) == 8'hA0) translate = C_RDAT;
		else if ((b & 8'hE4) == 8'hA4 || (b & 8'hE4) == 8'h24) translate = C_DMA;
		else translate = C_INVALID;
	endcase
endfunction

// ------------------------------------------------------------------ dot address steps
// next_pixel: move EAD one dot in direction dr, rotating the dot mask
function [33:0] next_pixel(input [17:0] e, input [15:0] m, input [2:0] dr, input [7:0] pitch);
	reg [17:0] ne;
	reg [15:0] nm;
	begin
		ne = e; nm = m;
		if (dr == 3'd0 || dr == 3'd1 || dr == 3'd7) ne = ne + {10'd0, pitch};
		if (dr == 3'd3 || dr == 3'd4 || dr == 3'd5) ne = ne - {10'd0, pitch};
		if (dr == 3'd1 || dr == 3'd2 || dr == 3'd3) begin
			if (m[15]) ne = ne + 1'd1;
			nm = {m[14:0], m[15]};
		end
		if (dr == 3'd5 || dr == 3'd6 || dr == 3'd7) begin
			if (m[0]) ne = ne - 1'd1;
			nm = {m[0], m[15:1]};
		end
		next_pixel = {ne, nm};
	end
endfunction

// word step for WDAT / RDAT: one word in x and/or one pitch in y
function [17:0] next_word(input [17:0] e, input [2:0] dr, input [7:0] pitch);
	reg [17:0] ne;
	begin
		ne = e;
		if (dr == 3'd0 || dr == 3'd1 || dr == 3'd7) ne = ne + {10'd0, pitch};
		if (dr == 3'd3 || dr == 3'd4 || dr == 3'd5) ne = ne - {10'd0, pitch};
		if (dr == 3'd1 || dr == 3'd2 || dr == 3'd3) ne = ne + 1'd1;
		if (dr == 3'd5 || dr == 3'd6 || dr == 3'd7) ne = ne - 1'd1;
		next_word = ne;
	end
endfunction

function [15:0] rmw(input [15:0] cur, input [15:0] dp, input [15:0] m, input [1:0] md);
	case (md)
	2'd0: rmw = (cur & ~m) | (dp & m);
	2'd1: rmw = cur ^ (dp & m);
	2'd2: rmw = cur & ~(dp & m);
	default: rmw = cur | (dp & m);
	endcase
endfunction

function signed [31:0] sext14(input [13:0] v);
	sext14 = {{18{v[13]}}, v};
endfunction

// ------------------------------------------------------------------ host FIFOs
reg  [9:0] cf [0:15];             // {kind, byte}: kind 0 param, 1 command, 2 register
reg  [4:0] cf_wp = 0, cf_rp = 0;
wire       cf_empty = (cf_wp == cf_rp);
wire       cf_full  = (cf_wp - cf_rp) == 5'd16;

reg  [7:0] rf [0:15];
reg  [4:0] rf_wp = 0, rf_rp = 0;
wire       rf_empty = (rf_wp == rf_rp);
wire [4:0] rf_count = rf_wp - rf_rp;

assign rdata  = rf_empty ? 8'hFF : rf[rf_rp[3:0]];
assign status = {1'b0, hblank, vsync, 1'b0, busy, cf_empty, cf_full, !rf_empty};

// ------------------------------------------------------------------ GDC registers
reg  [3:0] color = 4'hF, wen = 4'hF;
reg  [1:0] rplane = 0;
reg  [7:0] ra [0:15];
reg  [4:0] ra_addr = 0;
reg [17:0] ead = 0;
reg [15:0] mask = 16'hFFFF;
reg  [7:0] pitch = 8'd40;
reg  [1:0] mod = 0;
reg  [3:0] gchr = 0;
reg  [7:0] cr = 0;
reg  [4:0] pp = 0;
reg  [7:0] p1 = 0, p2 = 0, prv = 0;
reg [13:0] dc = 0, d = 14'd8, d1 = 14'h3FFF, d2 = 14'd8, dm = 14'h3FFF;
reg  [4:0] ftype = 0;
reg  [2:0] dir = 0;
reg        gd = 0;
reg [15:0] pattern = 0;

assign sad = {ra[1][5:0], ra[0]};

integer k;
initial for (k = 0; k < 16; k = k + 1) ra[k] = 8'd0;

// ------------------------------------------------------------------ drawing engine state
localparam S_IDLE = 4'd0, S_EXEC = 4'd1, S_FIG = 4'd2, S_MW = 4'd3, S_MR = 4'd4,
           S_MD = 4'd5, S_END = 4'd6, S_EW = 4'd7, S_FW = 4'd8, S_CURD = 4'd9, S_LPRD = 4'd10;
localparam K_DOT = 3'd0, K_LINE = 3'd1, K_ARC = 3'd2, K_RECT = 3'd3, K_CHAR = 3'd4,
           K_WDAT = 3'd5, K_RDAT = 3'd6, K_WFAST = 3'd7;

reg  [3:0] st = S_IDLE;
reg  [2:0] kind = 0;
reg  [9:0] ent = 0;               // FIFO entry being executed

reg [13:0] i = 0, j = 0;
reg  [3:0] zd = 0, rep = 0;
reg  [1:0] side = 0;
reg        odd = 0, turn = 0;
reg signed [31:0] acc = 0, ad = 0;
reg [15:0] wd_data = 0, wd_m = 0;
reg  [1:0] rd_typ = 0;

// one-group cache
reg [15:0] cw [0:3];
reg        cvalid = 0, cdirty = 0;
reg [13:0] cead = 0;
wire       hit = cvalid && (cead == ead[13:0]);

reg [63:0] mem_d = 0;
assign mem_din = {64'd0, mem_d};

// ---- per-cycle figure step (combinational)
wire [15:0] pat_dot   = pattern[i[3:0]]  ? 16'hFFFF : 16'h0000;
wire [15:0] pat_rect  = pattern[j[3:0]]  ? 16'hFFFF : 16'h0000;
wire  [7:0] crow      = ra[{1'b1, ~i[2:0]}];
wire        cbit      = odd ? crow[3'd7 - j[2:0]] : crow[j[2:0]];
wire [13:0] rect_dist = side[0] ? d2 : d;
wire        char_last = (j == d - 1'd1) && (zd == gchr);
wire        slant     = ftype[4];
wire  [2:0] ch_c0     = slant ? (odd ? 3'd5 : 3'd1) : (odd ? 3'd6 : 3'd2);   // +1/-3 or +2/-2
wire  [2:0] ch_c1     = slant ? (odd ? 3'd7 : 3'd3) : (odd ? 3'd6 : 3'd2);   // +3/-1 or +2/-2
wire  [2:0] line_dr   = dir[0] ? (acc[31] ? dir + 1'd1 : dir) : (acc[31] ? dir : dir + 1'd1);
wire  [2:0] arc_dr    = dir[0] ? (acc[31] ? dir + 1'd1 : dir) : (acc[31] ? dir : dir + 1'd1);
wire  [2:0] rect_dir  = (side != 2'd0 && j == 14'd0) ? dir + 3'd2 : dir;
wire  [2:0] turn_dir  = dir + ch_c0;

// does this step access the cache, and with which data
reg        need;
reg [15:0] wdat_v, wmask;
reg        wr_op;
always @(*) begin
	need = 0; wr_op = 0; wdat_v = 16'h0000; wmask = mask;
	case (kind)
	K_DOT:  begin need = 1; wr_op = 1; wdat_v = pat_dot; end
	K_LINE: begin need = 1; wr_op = 1; wdat_v = pat_dot; end
	K_ARC:  begin need = (i >= dm); wr_op = need; wdat_v = pat_dot; end
	K_RECT: begin need = (j < rect_dist); wr_op = need; wdat_v = pat_rect; end
	K_CHAR: begin need = !turn && d != 14'd0; wr_op = need; wdat_v = cbit ? 16'hFFFF : 16'h0000; end
	K_WDAT: begin need = 1; wr_op = 1; wdat_v = wd_data; wmask = wd_m; end
	K_RDAT: begin need = 1; wr_op = 0; end
	default: ;
	endcase
end

// reset_figs
task reset_figs;
	begin
		dc <= 0; d <= 14'd8; d1 <= 14'h3FFF; d2 <= 14'd8; dm <= 14'h3FFF;
		gd <= 0; ftype <= 0; pattern <= {ra[9], ra[8]};
	end
endtask

wire [4:0] c_cr  = translate(cr);
wire [4:0] c_new = translate(ent[7:0]);
wire [7:0] b     = ent[7:0];
wire [4:0] pp_n  = (pp == 5'd31) ? pp : pp + 1'd1;
wire [33:0] np_dot  = next_pixel(ead, mask, dir, pitch);
wire [33:0] np_line = next_pixel(ead, mask, line_dr, pitch);
wire [33:0] np_rect = next_pixel(ead, mask, rect_dir, pitch);
wire [33:0] np_turn = next_pixel(ead, mask, turn_dir, pitch);
wire [17:0] nw      = next_word(ead, dir, pitch);

always @(posedge clk) begin
	// ---- host side
	if ((wr_param || wr_cmd || wr_reg) && !cf_full) begin
		cf[cf_wp[3:0]] <= {wr_reg ? 2'd2 : wr_cmd ? 2'd1 : 2'd0,
		                   wr_reg ? {reg_sel, 2'b00, din[3:0]} : din};
		cf_wp <= cf_wp + 1'd1;
	end
	if (rd_pop && !rf_empty) rf_rp <= rf_rp + 1'd1;

	// ---- read data for cache fills
	if ((st == S_MR || st == S_MD) && rd_valid && rd_cli == 2'd2)
		cw[rd_idx[1:0]] <= rd_data;

	case (st)
	S_IDLE: begin
		busy <= 0;
		if (!cf_empty) begin
			ent <= cf[cf_rp[3:0]];
			cf_rp <= cf_rp + 1'd1;
			busy <= 1;
			st <= S_EXEC;
		end
	end

	// -------- one FIFO entry
	S_EXEC: begin
		st <= S_IDLE;
		if (ent[9:8] == 2'd2) begin
			case (b[7:6])
			2'd0: color <= b[3:0];
			2'd1: wen <= b[3:0];
			default: rplane <= b[1:0];
			endcase
		end else if (ent[8]) begin
			// command
			cr <= b; pp <= 5'd1;
			rf_rp <= rf_wp;                       // a new command drops unread data
			i <= 0; j <= 0; zd <= 0; rep <= 0; side <= 0; odd <= 0; turn <= 0;
			case (c_new)
			C_RESET: begin de <= 0; ead <= 0; end
			C_SYNC:  de <= b[0];
			C_START: de <= 1;
			C_BCTRL: de <= b[0];
			C_PRAM:  ra_addr <= {1'b0, b[3:0]};
			C_WDAT:  mod <= b[1:0];
			C_FIGD: begin
				st <= S_FIG;
				acc <= sext14(d);
				case (ftype)
				5'd0: kind <= K_DOT;
				5'd1: kind <= K_LINE;
				5'd4: begin kind <= K_ARC; acc <= -$signed({18'd0, d}); ad <= {18'd0, d} + 1; end
				5'd8: kind <= K_RECT;
				default: begin reset_figs; st <= S_IDLE; end
				endcase
			end
			C_GCHRD: begin
				if (ftype[3:0] == 4'd2) begin kind <= K_CHAR; st <= S_FIG; end
				else reset_figs;
			end
			C_RDAT: begin
				mod <= b[1:0];
				rd_typ <= b[4:3];
				if (b[4:3] != 2'd1) begin kind <= K_RDAT; st <= S_FIG; end
				else reset_figs;
			end
			C_CURD: st <= S_CURD;
			C_LPRD: st <= S_LPRD;
			default: ;
			endcase
		end else begin
			// parameter
			pp <= pp_n; prv <= b;
			if (pp == 5'd1) p1 <= b;
			if (pp == 5'd2) p2 <= b;
			case (c_cr)
			C_RESET, C_SYNC: if (pp == 5'd8) pitch <= p2 + 8'd2;
			C_ZOOM:  gchr <= b[3:0];
			C_CURS: begin
				if (pp == 5'd2) ead <= {2'b00, b, p1};
				if (pp == 5'd3) begin ead <= {b[1:0], p2, p1}; mask <= 16'd1 << b[7:4]; end
			end
			C_PRAM: begin
				if (!ra_addr[4]) begin
					ra[ra_addr[3:0]] <= b;
					if (ra_addr == 5'd8) pattern[7:0] <= b;
					if (ra_addr == 5'd9) pattern[15:8] <= b;
					ra_addr <= ra_addr + 1'd1;
				end
				pp <= 5'd1;
			end
			C_PITCH: if (pp == 5'd1) pitch <= b;
			C_WDAT: if (pp == 5'd2 || (pp == 5'd1 && cr[4])) begin
				pp <= 5'd1;
				if (pp == 5'd2) pattern <= {b, p1}; else pattern[7:0] <= b;
				if (ftype == 5'd0) begin
					case (cr[4:3])
					2'd0: begin wd_data <= {b, p1}; wd_m <= mask; end
					2'd2: begin wd_data <= {8'h00, b}; wd_m <= {8'h00, mask[7:0]}; end
					default: begin wd_data <= {b, 8'h00}; wd_m <= {mask[15:8], 8'h00}; end
					endcase
					if (cr[4:3] != 2'd1) begin
						i <= 0;
						kind <= (mod == 2'd0 && cr[4:3] == 2'd0 && mask == 16'hFFFF) ? K_WFAST : K_WDAT;
						st <= S_FIG;
					end else
						reset_figs;
				end
			end
			C_MASK: if (pp == 5'd2) mask <= {b, p1};
			C_FIGS: begin
				case (pp)
				5'd1: begin dir <= b[2:0]; ftype <= b[7:3]; end
				5'd2: dc[7:0] <= b;
				5'd3: begin dc <= {b[5:0], prv}; gd <= b[6]; end
				5'd5: d  <= {b[5:0], prv};
				5'd7: d2 <= {b[5:0], prv};
				5'd9: d1 <= {b[5:0], prv};
				5'd11: dm <= {b[5:0], prv};
				default: ;
				endcase
			end
			default: ;
			endcase
		end
	end

	// -------- figure loop: one dot / word per clock while the cache hits
	S_FIG: begin
		if (kind == K_WFAST) begin
			mem_req <= 1; mem_we <= 1;
			mem_addr <= {8'hFF, ead[13:0], 2'b00};
			mem_d <= {color[3] ? wd_data : 16'h0, color[2] ? wd_data : 16'h0,
			          color[1] ? wd_data : 16'h0, color[0] ? wd_data : 16'h0};
			mem_wen <= {4'h0, wen};
			st <= S_FW;
		end else if (need && !hit) begin
			// cache miss: write back, then read the group of EAD
			if (cvalid && cdirty) begin
				mem_req <= 1; mem_we <= 1;
				mem_addr <= {8'hFF, cead, 2'b00};
				mem_d <= {cw[3], cw[2], cw[1], cw[0]};
				mem_wen <= 8'h0F;
				st <= S_MW;
			end else begin
				mem_req <= 1; mem_we <= 0;
				mem_addr <= {8'hFF, ead[13:0], 2'b00};
				st <= S_MR;
			end
		end else if (kind == K_RDAT && (rd_typ == 2'd0 ? rf_count > 5'd14 : rf_count > 5'd15)) begin
			// wait for room in the read FIFO
		end else begin
			if (wr_op) begin
				for (k = 0; k < 4; k = k + 1)
					if (wen[k]) cw[k] <= rmw(cw[k], color[k] ? wdat_v : 16'h0000, wmask, mod);
				cdirty <= 1;
			end
			case (kind)
			K_DOT: begin
				{ead, mask} <= np_dot;
				if (i == dc) st <= S_END; else i <= i + 1'd1;
			end
			K_LINE: begin
				{ead, mask} <= np_line;
				acc <= acc + (acc[31] ? sext14(d1) : sext14(d2));
				if (i == dc) st <= S_END; else i <= i + 1'd1;
			end
			K_ARC: begin
				{ead, mask} <= next_pixel(ead, mask, arc_dr, pitch);
				if (acc[31]) acc <= acc + (({18'd0, i} + 32'd1) << 1);
				else begin
					ad <= ad - 1;
					acc <= acc + (($signed({18'd0, i}) - ad + 32'sd2) <<< 1);
				end
				if (i == dc) st <= S_END; else i <= i + 1'd1;
			end
			K_RECT: begin
				if (j < rect_dist) begin
					dir <= rect_dir;
					{ead, mask} <= np_rect;
					j <= j + 1'd1;
				end else begin
					j <= 0;
					if (side == 2'd3) st <= S_END; else side <= side + 1'd1;
				end
			end
			K_CHAR: begin
				if (!turn && d != 14'd0) begin
					if (!char_last) {ead, mask} <= np_dot;
					if (zd == gchr) begin zd <= 0; j <= j + 1'd1; end
					else zd <= zd + 1'd1;
					if (char_last) turn <= 1;
				end else begin
					{ead, mask} <= np_turn;
					dir <= turn_dir + ch_c1;
					odd <= !odd;
					turn <= 0; j <= 0; zd <= 0;
					if (rep == gchr) begin
						rep <= 0;
						if (i == dc) st <= S_END; else i <= i + 1'd1;
					end else rep <= rep + 1'd1;
				end
			end
			K_WDAT: begin
				ead <= nw;
				if (i == dc) st <= S_END; else i <= i + 1'd1;
			end
			K_RDAT: begin
				case (rd_typ)
				2'd0: begin
					rf[rf_wp[3:0]] <= cw[rplane][7:0];
					rf[rf_wp[3:0] + 1'd1] <= cw[rplane][15:8];
					rf_wp <= rf_wp + 5'd2;
				end
				2'd2: begin rf[rf_wp[3:0]] <= cw[rplane][7:0]; rf_wp <= rf_wp + 1'd1; end
				default: begin rf[rf_wp[3:0]] <= cw[rplane][15:8]; rf_wp <= rf_wp + 1'd1; end
				endcase
				ead <= nw;
				if (i == dc) st <= S_END; else i <= i + 1'd1;
			end
			default: st <= S_END;
			endcase
		end
	end

	// -------- cache miss
	S_MW: if (mem_ack) begin
		mem_req <= 0; cdirty <= 0; cvalid <= 0;
		st <= S_FIG;                              // comes back here for the read
	end
	S_MR: if (mem_ack) begin mem_req <= 0; st <= S_MD; end
	S_MD: if (rd_valid && rd_cli == 2'd2 && rd_idx == 3'd3) begin
		cvalid <= 1; cdirty <= 0; cead <= ead[13:0];
		st <= S_FIG;
	end

	// -------- WDAT without read
	S_FW: if (mem_ack) begin
		mem_req <= 0;
		ead <= nw;
		if (i == dc) st <= S_END; else begin i <= i + 1'd1; st <= S_FIG; end
	end

	// -------- end of a drawing command: write back the cache, drop it
	S_END: begin
		reset_figs;
		if (cvalid && cdirty) begin
			mem_req <= 1; mem_we <= 1;
			mem_addr <= {8'hFF, cead, 2'b00};
			mem_d <= {cw[3], cw[2], cw[1], cw[0]};
			mem_wen <= 8'h0F;
			st <= S_EW;
		end else begin
			cvalid <= 0;
			st <= S_IDLE;
		end
	end
	S_EW: if (mem_ack) begin
		mem_req <= 0; cvalid <= 0; cdirty <= 0;
		st <= S_IDLE;
	end

	S_CURD: begin
		rf[rf_wp[3:0]]        <= ead[7:0];
		rf[rf_wp[3:0] + 4'd1] <= ead[15:8];
		rf[rf_wp[3:0] + 4'd2] <= {6'd0, ead[17:16]};
		rf[rf_wp[3:0] + 4'd3] <= mask[7:0];
		rf[rf_wp[3:0] + 4'd4] <= mask[15:8];
		rf_wp <= rf_wp + 5'd5;
		st <= S_IDLE;
	end
	S_LPRD: begin
		rf[rf_wp[3:0]]        <= 8'd0;
		rf[rf_wp[3:0] + 4'd1] <= 8'd0;
		rf[rf_wp[3:0] + 4'd2] <= 8'd0;
		rf_wp <= rf_wp + 5'd3;
		st <= S_IDLE;
	end
	default: st <= S_IDLE;
	endcase

	if (reset) begin
		st <= S_IDLE; busy <= 0;
		mem_req <= 0;
		cf_wp <= 0; cf_rp <= 0; rf_wp <= 0; rf_rp <= 0;
		cvalid <= 0; cdirty <= 0;
		color <= 4'hF; wen <= 4'hF; rplane <= 0;
		ra_addr <= 0; ead <= 0; mask <= 16'hFFFF; pitch <= 8'd40; mod <= 0; gchr <= 0;
		cr <= 0; pp <= 0; dir <= 0; de <= 1;
		dc <= 0; d <= 14'd8; d1 <= 14'h3FFF; d2 <= 14'd8; dm <= 14'h3FFF;
		gd <= 0; ftype <= 0; pattern <= 0;
		for (k = 0; k < 16; k = k + 1) ra[k] <= 8'd0;
	end
end

endmodule
