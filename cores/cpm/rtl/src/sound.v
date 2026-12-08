// Sound for the Chameleon CP/M core: an SN76489 compatible sound generator,
// a terminal bell, and a first-order sigma-delta DAC for the 1-bit audio pins.
//
// SN76489 (written for this core from the chip's documented behaviour):
//   write a byte to the chip port (E0h):
//     1 c c t d d d d   latch: channel cc (3 = noise), t = 1 volume / 0 tone,
//                       dddd = low 4 bits of the tone period, the volume
//                       (attenuation, 0 loudest .. 15 off), or the noise
//                       control (bit 2: 1 white / 0 periodic, bits 1-0: shift
//                       rate N/512, N/1024, N/2048, or tone channel 2)
//     0 x d d d d d d   data: high 6 bits of the latched tone period (for a
//                       latched volume / noise register: its low 4 bits)
//   Input clock 3.579545 MHz (the ColecoVision / Sega / BBC rate); the chip
//   divides it by 16: tone frequency = 3579545 / (32 * period).
//   Noise: 15-bit LFSR (TI SN76489), white noise taps bits 0 and 1.
// Bell (port E1h): any write starts a ~0.15 s 880 Hz beep.

module sound (
	input             clk,        // 50.4 MHz
	input             reset,
	input             sn_we,      // one clock: write sn_din to the SN76489
	input             bell_we,    // one clock: ring the bell
	input       [7:0] din,
	output reg        audio
);
	// ---- clock enable at 3579545 / 16 = 223722 Hz from 50.4 MHz (fractional)
	reg [23:0] frac = 0;
	reg        ce = 0;
	always @(posedge clk) begin
		{ce, frac} <= {1'b0, frac} + 25'd74470;     // 2^24 * 223722 / 50.4e6
	end

	// ---- registers
	reg  [9:0] per0 = 0, per1 = 0, per2 = 0;
	reg  [3:0] vol0 = 4'hF, vol1 = 4'hF, vol2 = 4'hF, vol3 = 4'hF;
	reg  [2:0] nctl = 0;
	reg  [2:0] latch = 0;                         // {channel, type}
	reg        nreset = 0;

	always @(posedge clk) begin
		nreset <= 0;
		if (reset) begin
			vol0 <= 4'hF; vol1 <= 4'hF; vol2 <= 4'hF; vol3 <= 4'hF;
		end else if (sn_we) begin
			if (din[7]) begin
				latch <= din[6:4];
				case (din[6:4])
					3'b000: per0[3:0] <= din[3:0];
					3'b001: vol0 <= din[3:0];
					3'b010: per1[3:0] <= din[3:0];
					3'b011: vol1 <= din[3:0];
					3'b100: per2[3:0] <= din[3:0];
					3'b101: vol2 <= din[3:0];
					3'b110: begin nctl <= din[2:0]; nreset <= 1; end
					3'b111: vol3 <= din[3:0];
				endcase
			end else begin
				case (latch)
					3'b000: per0[9:4] <= din[5:0];
					3'b001: vol0 <= din[3:0];
					3'b010: per1[9:4] <= din[5:0];
					3'b011: vol1 <= din[3:0];
					3'b100: per2[9:4] <= din[5:0];
					3'b101: vol2 <= din[3:0];
					3'b110: begin nctl <= din[2:0]; nreset <= 1; end
					3'b111: vol3 <= din[3:0];
				endcase
			end
		end
	end

	// ---- tone channels: count down at ce, flip the output at zero
	reg  [9:0] cnt0 = 0, cnt1 = 0, cnt2 = 0, cntn = 0;
	reg        out0 = 0, out1 = 0, out2 = 0, ntog = 0;
	reg [14:0] lfsr = 15'h4000;
	wire [9:0] nper = (nctl[1:0] == 2'd0) ? 10'h10 : (nctl[1:0] == 2'd1) ? 10'h20 : 10'h40;
	reg        out2_d = 0;

	always @(posedge clk) begin
		if (nreset) lfsr <= 15'h4000;
		if (ce) begin
			if (cnt0 <= 10'd1) begin cnt0 <= per0; out0 <= (per0 == 0) ? 1'b1 : !out0; end else cnt0 <= cnt0 - 1'd1;
			if (cnt1 <= 10'd1) begin cnt1 <= per1; out1 <= (per1 == 0) ? 1'b1 : !out1; end else cnt1 <= cnt1 - 1'd1;
			if (cnt2 <= 10'd1) begin cnt2 <= per2; out2 <= (per2 == 0) ? 1'b1 : !out2; end else cnt2 <= cnt2 - 1'd1;
			out2_d <= out2;
			// noise: shift on the rising edge of its own divider or of tone 2
			if (nctl[1:0] == 2'd3) begin
				if (out2 && !out2_d) lfsr <= {nctl[2] ? (lfsr[0] ^ lfsr[1]) : lfsr[0], lfsr[14:1]};
			end else if (cntn <= 10'd1) begin
				cntn <= nper;
				ntog <= !ntog;
				if (!ntog) lfsr <= {nctl[2] ? (lfsr[0] ^ lfsr[1]) : lfsr[0], lfsr[14:1]};
			end else
				cntn <= cntn - 1'd1;
		end
	end

	// ---- volume: attenuation in 2 dB steps
	function [7:0] amp(input [3:0] att);
		case (att)
			4'd0: amp = 8'd255; 4'd1: amp = 8'd203; 4'd2: amp = 8'd161; 4'd3: amp = 8'd128;
			4'd4: amp = 8'd102; 4'd5: amp = 8'd81;  4'd6: amp = 8'd64;  4'd7: amp = 8'd51;
			4'd8: amp = 8'd40;  4'd9: amp = 8'd32;  4'd10: amp = 8'd26; 4'd11: amp = 8'd20;
			4'd12: amp = 8'd16; 4'd13: amp = 8'd13; 4'd14: amp = 8'd10; default: amp = 8'd0;
		endcase
	endfunction

	// ---- bell: 880 Hz square for ~0.15 s
	reg [22:0] bell_len = 0;
	reg [15:0] bell_div = 0;
	reg        bell_sq = 0;
	always @(posedge clk) begin
		if (bell_we) bell_len <= 23'd7560000;          // 0.15 s at 50.4 MHz
		else if (bell_len != 0) bell_len <= bell_len - 1'd1;
		if (bell_div == 16'd28636) begin bell_div <= 0; bell_sq <= !bell_sq; end  // 50.4M / 2 / 880
		else bell_div <= bell_div + 1'd1;
	end

	// ---- mix and sigma-delta
	reg [10:0] mix = 0;
	always @(posedge clk)
		mix <= (out0 ? amp(vol0) : 11'd0) + (out1 ? amp(vol1) : 11'd0) +
		       (out2 ? amp(vol2) : 11'd0) + (lfsr[0] ? amp(vol3) : 11'd0) +
		       ((bell_len != 0 && bell_sq) ? 11'd200 : 11'd0);

	reg [11:0] acc = 0;
	always @(posedge clk) begin
		acc   <= {1'b0, acc[10:0]} + {1'b0, mix};
		audio <= acc[11];
	end
endmodule
