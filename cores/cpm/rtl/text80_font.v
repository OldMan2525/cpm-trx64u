// 80x25 text display, 640x400 @ 70 Hz (VGA text timing), 8x16 font.
// VRAM 4 KB: characters $000-$7CF, attributes $800-$FCF.
// Attribute bits: 0 reverse, 1 underline, 2 blink, 3 dim.
`timescale 1ns/1ps
module text80 (
	input             clk,        // 50.4 MHz
	input             pix_ce,     // 25.2 MHz enable

	// CPU / block engine port
	input      [11:0] a_addr,
	input       [7:0] a_din,
	input             a_we,
	output reg  [7:0] a_dout,     // one clock after a_addr

	input      [10:0] cursor_pos,
	input       [3:0] vctrl,      // 0 cursor on, 1 block cursor, 2 cursor blink, 3 screen off
	input       [1:0] color,      // 0 white, 1 green, 2 amber
	input             kgfx,       // characters 80h-FFh = Kaypro '84 block graphics

	// user font (rtl/text80-font.patch): a second 4 KB font RAM, written and read back through uf_*, shown instead of the built-in font while uf_sel = 1
	input             uf_sel,
	input             uf_we,
	input      [11:0] uf_addr,      // char * 16 + row
	input       [7:0] uf_din,
	output reg  [7:0] uf_q,         // one clock after uf_addr

	output reg  [5:0] r,
	output reg  [5:0] g,
	output reg  [5:0] b,
	output reg        hs,         // active low
	output reg        vs,         // active high (400-line mode)
	output reg        hblank,
	output reg        vblank,
	output reg        vblank_pulse,
	output reg        fg,         // with r/g/b: the pixel is a text foreground pixel
	output      [9:0] hcount,     // pixel counter (0..799), changes on pix_ce
	output      [8:0] vcount      // line counter (0..448)
);
	// ---------------- memories ----------------
	reg  [7:0] font [0:4095];
	initial $readmemh("rtl/font8x16.hex", font);
	reg  [7:0] ufont [0:4095];
	integer ufi;
	initial for (ufi = 0; ufi < 4096; ufi = ufi + 1) ufont[ufi] = 8'h00;
	always @(posedge clk) begin
		if (uf_we) ufont[uf_addr] <= uf_din;
		uf_q <= ufont[uf_addr];
	end

	reg  [11:0] b_addr;
	wire  [7:0] b_q;
	wire  [7:0] a_q;
	always @(*) a_dout = a_q;
	dpram #(.AW(12), .DW(8)) vram (
		.clk(clk),
		.a_addr(a_addr), .a_din(a_din), .a_we(a_we), .a_q(a_q),
		.b_addr(b_addr), .b_din(8'd0), .b_we(1'b0), .b_q(b_q)
	);

	reg [11:0] f_addr;
	reg  [7:0] f_q;
	always @(posedge clk) f_q <= uf_sel ? ufont[f_addr] : font[f_addr];

	// ---------------- timing ----------------
	reg [9:0] hc = 0;
	reg [8:0] vc = 0;
	reg [5:0] frame = 0;
	assign hcount = hc;
	assign vcount = vc;
	always @(posedge clk) begin
		vblank_pulse <= 0;
		if (pix_ce) begin
			if (hc == 799) begin
				hc <= 0;
				if (vc == 448) begin
					vc <= 0;
					frame <= frame + 1'd1;
					vblank_pulse <= 1;
				end else
					vc <= vc + 1'd1;
			end else
				hc <= hc + 1'd1;
		end
	end

	// fetch runs 8 pixels ahead of display; wraps into the next line at hc >= 792
	wire       wrap = (hc >= 10'd792);
	wire [9:0] fx   = wrap ? (hc - 10'd792) : (hc + 10'd8);
	wire [8:0] fv   = wrap ? ((vc == 448) ? 9'd0 : vc + 1'd1) : vc;
	wire       fact = (fx < 10'd640) && (fv < 9'd400);
	wire [2:0] sub  = fx[2:0];
	wire [4:0] crow = fv[8:4];
	wire [6:0] ccol = fx[9:3];
	wire [10:0] cpos = {crow, 6'b0} + {crow, 4'b0} + ccol;   // row*80 + col

	reg  [7:0] ch, at, fb;
	reg [10:0] pos_l;
	reg  [7:0] shreg = 0;
	reg  [3:0] at_cur = 0;
	reg  [3:0] fl;

	wire blink_on = frame[5];          // ~0.9 s period at 70 Hz
	wire cur_on   = vctrl[0] && (!vctrl[2] || frame[4]);

	always @(posedge clk) begin
		if (pix_ce) begin
			case (sub)
				// each step is 2 clocks; block RAM data is ready one clock after the address
				3'd0: begin b_addr <= {1'b0, cpos}; pos_l <= cpos; fl <= fv[3:0]; end
				3'd1: begin ch <= b_q; b_addr <= {1'b1, pos_l}; end
				3'd2: begin at <= b_q; f_addr <= {ch, fl}; end
				3'd3: fb <= f_q;
				default: ;
			endcase

			// display pixel for current hc, then shift / load
			if (sub == 3'd7) begin
				if (fact) begin : load
					reg [7:0] p;
					reg       bl, br;
					p = fb;
					// Kaypro '84 block graphics: the cell is 2 x 4 blocks, value
					// = code - 80h; row n (scanlines 4n..4n+3): left = bit 2n+1,
					// right = bit 2n (bottom left, 128, only through inverse)
					if (kgfx && ch[7]) begin
						case (fl[3:2])
							2'd0: begin bl = ch[1]; br = ch[0]; end
							2'd1: begin bl = ch[3]; br = ch[2]; end
							2'd2: begin bl = ch[5]; br = ch[4]; end
							default: begin bl = 1'b0; br = ch[6]; end
						endcase
						p = {{4{bl}}, {4{br}}};
					end
					if (at[1] && fl == 4'd15) p = 8'hFF;              // underline
					if (at[2] && !blink_on)   p = 8'h00;              // blink
					if (at[0])                p = ~p;                 // reverse
					if (cur_on && pos_l == cursor_pos &&
					    (vctrl[1] || fl >= 4'd14))  p = ~p;           // cursor
					shreg  <= p;
					at_cur <= at[3:0];
				end else begin
					shreg  <= 8'h00;
					at_cur <= 4'h0;
				end
			end else
				shreg <= {shreg[6:0], 1'b0};

			hs <= !(hc >= 10'd656 && hc < 10'd752);
			vs <=  (vc >= 9'd412 && vc < 9'd414);
			hblank <= !(hc < 10'd640);
			vblank <= !(vc < 9'd400);
			fg <= hc < 10'd640 && vc < 9'd400 && !vctrl[3] && shreg[7];
			if (hc < 10'd640 && vc < 9'd400 && !vctrl[3] && shreg[7]) begin
				case (color)
					2'd1:    begin r <= 6'd0;                    g <= at_cur[3] ? 6'd36 : 6'd63; b <= 6'd8;  end
					2'd2:    begin r <= at_cur[3] ? 6'd38 : 6'd63; g <= at_cur[3] ? 6'd26 : 6'd44; b <= 6'd0; end
					default: begin r <= at_cur[3] ? 6'd34 : 6'd56; g <= at_cur[3] ? 6'd34 : 6'd56; b <= at_cur[3] ? 6'd34 : 6'd56; end
				endcase
			end else begin
				r <= 0; g <= 0; b <= 0;
			end
		end
	end
endmodule
