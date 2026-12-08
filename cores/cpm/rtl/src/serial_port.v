// Serial port over the Chameleon USB link (docs/SERIAL.md)
//
// Copyright (C) 2026 omnicron-c64. GPL-3.0-or-later.
//
// Two 256-byte rings in one block RAM carry the data. The Z80 sees a Kaypro-style
// Z80 SIO channel A (data 04h, control 06h, baud rate 00h) plus a line status port
// E8h. The PC (pc/chammodem) reads and writes the rings and the index registers
// through the USB debug window (offsets below, from 4000_0000h). Each side writes only
// its own index, so no locking is needed; PC reads never change anything.
//
//   100h-103h "SER1"     104h tx_wr (core)    105h tx_rd (PC writes)
//   106h rx_wr (PC writes) 107h rx_rd (core)  108h lines from the PC: bit 0 DCD,
//   1 RI, 2 CTS, 3 DSR (PC writes)            109h lines to the PC: bit 0 DTR, 1 RTS
//   10Ah baud code (port 00h, low nibble)     10Bh core-reset count
//   200h-2FFh TX ring (Z80 -> PC)             300h-3FFh RX ring (PC -> Z80)
module serial_port (
	input             clk,
	input             reset,          // Z80 reset: clears the rings and the SIO state
	input             frame,          // 70 Hz pulse, for the "PC attached" timeout

	// Z80 I/O (wr_start / rd_end are one-cycle pulses; port = A[7:0])
	input       [7:0] port,
	input             wr_start,
	input             rd_end,         // end of an IN, from port rd_port
	input       [7:0] rd_port,
	input       [7:0] din,
	output reg  [7:0] q,              // read data for ports 00h-07h and E8h
	output            sel,            // port is ours

	// USB debug window (one request at a time, done one or two cycles later)
	input             dbg_go,
	input             dbg_we,
	input       [9:0] dbg_a,
	input       [7:0] dbg_wd,
	output reg  [7:0] dbg_q,
	output reg        dbg_done
);

// ----- rings: two simple dual-port block RAMs
reg [7:0] txm [0:255];                        // Z80 writes, USB reads
reg [7:0] rxm [0:255];                        // USB writes, Z80 reads
reg [7:0] tx_wr = 0, tx_rd = 0, rx_wr = 0, rx_rd = 0;
reg [7:0] rx_q = 0, tx_dq = 0, rx_dq = 0;
reg       ring_wait = 0, ring_rx = 0, resets_hold = 0;

wire tx_full  = (tx_wr + 8'd1) == tx_rd;
wire tx_empty = tx_wr == tx_rd;
wire rx_avail = rx_wr != rx_rd;

wire z_tx_we = wr_start && port == 8'h04 && !tx_full && !reset;
wire d_ring  = dbg_a[9];                      // 200h-3FFh
wire d_rx_we = dbg_go && dbg_we && d_ring && dbg_a[8];   // only the RX ring is writable

always @(posedge clk) begin
	if (z_tx_we) txm[tx_wr] <= din;
	tx_dq <= txm[dbg_a[7:0]];
end
always @(posedge clk) begin
	if (d_rx_we) rxm[dbg_a[7:0]] <= dbg_wd;
	rx_dq <= rxm[dbg_a[7:0]];
	rx_q  <= rxm[rx_rd];
end

// ----- SIO channel A subset
reg [2:0] ptr = 0;
reg       dtr = 0, rts = 0;
reg [3:0] baud = 4'hE;                        // 9600
reg [3:0] lines = 4'b0100;                    // from the PC: DSR, CTS, RI, DCD
reg [7:0] resets = 0;
reg [6:0] alive = 0;                          // frames since the PC last wrote

wire dcd = lines[0], ri = lines[1], cts = lines[2], dsr = lines[3];
wire [7:0] rr0 = {1'b0, 1'b1, cts, 1'b0, dcd, !tx_full, 1'b0, rx_avail};
wire [7:0] rr1 = {7'd0, tx_empty};

assign sel = port[7:3] == 5'd0 || port == 8'hE8;

always @(*)
	case (port)
		8'h04:   q = rx_q;
		8'h06:   q = ptr == 3'd0 ? rr0 : ptr == 3'd1 ? rr1 : 8'h00;
		8'hE8:   q = {3'd0, alive != 7'd127, dsr, cts, ri, dcd};
		default: q = 8'hFF;
	endcase

always @(posedge clk) begin
	dbg_done <= 0;
	if (frame && alive != 7'd127) alive <= alive + 1'd1;

	if (reset) begin
		tx_wr <= tx_rd; rx_rd <= rx_wr;       // both rings empty; the PC's indexes stay
		ptr <= 0; dtr <= 0; rts <= 0;
	end else begin
		if (z_tx_we) tx_wr <= tx_wr + 1'd1;
		if (rd_end && rd_port == 8'h04 && rx_avail) rx_rd <= rx_rd + 1'd1;
		if (rd_end && rd_port == 8'h06) ptr <= 0;
		if (wr_start && port == 8'h00) baud <= din[3:0];
		if (wr_start && port == 8'h06) begin
			if (ptr == 3'd0) begin
				ptr <= din[2:0];
				if (din[5:3] == 3'b011) begin dtr <= 0; rts <= 0; end   // channel reset
			end else begin
				if (ptr == 3'd5) begin dtr <= din[7]; rts <= din[1]; end
				ptr <= 0;
			end
		end
	end
	if (reset && !resets_hold) resets <= resets + 1'd1;

	// USB side: control registers answer at once, ring reads one cycle later
	if (dbg_go) begin
		if (dbg_we && !d_ring && dbg_a[8]) begin
			case (dbg_a[3:0])
				4'h5: tx_rd <= dbg_wd;
				4'h6: rx_wr <= dbg_wd;
				4'h8: lines <= dbg_wd[3:0];
				default: ;
			endcase
			alive <= 0;
		end
		if (dbg_a[8] && !d_ring)
			case (dbg_a[3:0])
				4'h0: dbg_q <= "S";
				4'h1: dbg_q <= "E";
				4'h2: dbg_q <= "R";
				4'h3: dbg_q <= "1";
				4'h4: dbg_q <= tx_wr;
				4'h5: dbg_q <= tx_rd;
				4'h6: dbg_q <= rx_wr;
				4'h7: dbg_q <= rx_rd;
				4'h8: dbg_q <= {4'd0, lines};
				4'h9: dbg_q <= {6'd0, rts, dtr};
				4'hA: dbg_q <= {4'd0, baud};
				4'hB: dbg_q <= resets;
				default: dbg_q <= 8'h00;
			endcase
		else
			dbg_q <= 8'h00;
		dbg_done <= !d_ring;
	end
	// a ring access finishes the cycle after dbg_go (block RAM read latency)
	ring_wait <= dbg_go && d_ring;
	ring_rx   <= dbg_a[8];
	if (ring_wait) begin dbg_q <= ring_rx ? rx_dq : tx_dq; dbg_done <= 1; end
	resets_hold <= reset;
end

endmodule
