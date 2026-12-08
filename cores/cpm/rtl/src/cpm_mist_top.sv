// Chameleon CP/M core - guest top (MiST-style interface for DeMiSTify).
// Z80 (T80s) + SDRAM + 80x25 text display + keyboards + SD disk images.
// See ARCHITECTURE.md for the I/O port map.
`timescale 1ns/1ps
module cpm_mist_top (
	input         CLOCK_27,
	output        LED,
	output  [5:0] VGA_R,
	output  [5:0] VGA_G,
	output  [5:0] VGA_B,
	output        VGA_HS,
	output        VGA_VS,
	input         SPI_SCK,
	inout         SPI_DO,
	input         SPI_DI,
	input         SPI_SS2,
	input         SPI_SS3,
	input         CONF_DATA0,
	input         SPI_SS4,
	output [12:0] SDRAM_A,
	inout  [15:0] SDRAM_DQ,
	output        SDRAM_DQML,
	output        SDRAM_DQMH,
	output        SDRAM_nWE,
	output        SDRAM_nCAS,
	output        SDRAM_nRAS,
	output        SDRAM_nCS,
	output  [1:0] SDRAM_BA,
	output        SDRAM_CLK,
	output        SDRAM_CKE,
	output        AUDIO_L,
	output        AUDIO_R,
	input  [63:0] C64_KEYS,
	input         C64_RESTORE_N,
	input         C64_FREEZE_N,
	input         C64_RESET_N,
	input         DBG_REQ,
	input         DBG_WE,
	input  [31:0] DBG_ADDR,
	input   [7:0] DBG_WDATA,
	output  [7:0] DBG_RDATA,
	output        DBG_ACK,
	input         UART_RX,
	output        UART_TX,
	// IEC bus (Chameleon breakout cable): outputs '0' pull the line low, inputs are line levels
	output        IEC_ATN_O,
	output        IEC_CLK_O,
	output        IEC_DAT_O,
	output        IEC_SRQ_O,
	input         IEC_ATN_I,
	input         IEC_CLK_I,
	input         IEC_DAT_I,
	input         IEC_SRQ_I
);

wire snd_out;
assign AUDIO_L = snd_out;
assign AUDIO_R = snd_out;
assign UART_TX = 1'b1;
assign SDRAM_CKE = 1'b1;

// ------------------------------------------------------------------ clocks / reset
wire clk_sys, pll_locked;
pll_cpm pll (.inclk0(CLOCK_27), .c0(SDRAM_CLK), .c1(clk_sys), .locked(pll_locked));

// OSD config string (length in characters must match CONF_LEN)
localparam CONF_LEN = 366;
localparam [8*CONF_LEN-1:0] CONF_STR = {
	"CPM;;",
	"S0U,IMGDSKCPM,Drive A:;",
	"S1U,IMGDSKCPMTD0IMDD64D71D81PO ,Drive B:;",
	"S2U,IMGDSKCPMTD0IMDD64D71D81PO ,Drive C:;",
	"S3U,IMGDSKCPMTD0IMDD64D71D81PO ,Drive D:;",
	"O12,Screen colour,White,Green,Amber;",
	"O34,Joystick keys,Cursor ^E^X^S^D,Numbers 8 2 4 6,I J K L,Off;",
	"O5,Joystick fire,Space,Return;",
	"O6,Chars 80-FF,Kaypro graphics,Latin-1;",
	"O7,Terminal,ADM-31 (C128),Kaypro;",
	"T0,Reset;",
	"V,v0.6"
};

wire [63:0] status;
wire  [1:0] buttons;
wire        key_pressed, key_extended, key_strobe;
wire  [7:0] key_code;

// SD block interface (4 images)
reg  [31:0] sd_lba = 0;
reg   [3:0] sd_rd = 0, sd_wr = 0;
wire  [3:0] sd_ack_x;
wire        sd_ack;
wire [16:0] sd_buff_addr;
wire  [7:0] sd_buff_dout;
wire        sd_buff_wr;
wire  [7:0] sd_buff_din;
wire  [3:0] img_mounted;
wire [63:0] img_size;
wire [31:0] joystick_0, joystick_1;	// MiST order: 0 right, 1 left, 2 down, 3 up, 4 fire 1, 5 fire 2
wire  [8:0] mouse_dx, mouse_dy;	// PS/2 mouse packet from the controller: 9-bit signed, y up
wire  [7:0] mouse_flags;		// YOvfl, XOvfl, dy8, dx8, 1, middle, right, left
wire        mouse_strobe;

wire [63:0] rtc;            // from the controller: BCD sec, min, hour, day, month, year, weekday

user_io #(.STRLEN(CONF_LEN), .SD_IMAGES(4), .PS2DIV(1000)) user_io (
	.conf_str(CONF_STR),
	.conf_chr(8'd0),
	.uci_dout(8'd0),
	.clk_sys(clk_sys),
	.clk_sd(clk_sys),
	.SPI_CLK(SPI_SCK),
	.SPI_SS_IO(CONF_DATA0),
	.SPI_MISO(SPI_DO),
	.SPI_MOSI(SPI_DI),
	.status(status),
	.buttons(buttons),
	.sd_lba(sd_lba),
	.sd_cnt(8'd1),
	.sd_rd(sd_rd),
	.sd_wr(sd_wr),
	.sd_ack(sd_ack),
	.sd_ack_x(sd_ack_x),
	.sd_conf(1'b0),
	.sd_sdhc(1'b1),
	.sd_dout(sd_buff_dout),
	.sd_dout_strobe(sd_buff_wr),
	.sd_din(sd_buff_din),
	.sd_buff_addr(sd_buff_addr),
	.img_mounted(img_mounted),
	.img_size(img_size),
	.joystick_0(joystick_0),
	.joystick_1(joystick_1),
	.key_pressed(key_pressed),
	.key_extended(key_extended),
	.key_code(key_code),
	.key_strobe(key_strobe),
	.leds(8'd0),
	.kbd_out_data(8'd0),
	.kbd_out_strobe(1'b0),
	.ps2_kbd_clk_i(1'b1),
	.ps2_kbd_data_i(1'b1),
	.ps2_mouse_clk_i(1'b1),
	.ps2_mouse_data_i(1'b1),
	.mouse_x(mouse_dx),
	.mouse_y(mouse_dy),
	.mouse_flags(mouse_flags),
	.mouse_strobe(mouse_strobe),
	.rtc(rtc),
	.i2c_din(8'd0),
	.i2c_ack(1'b0),
	.i2c_end(1'b0),
	.serial_data(8'd0),
	.serial_strobe(1'b0)
);

// power-on: wait for the PLL, run the SDRAM init sequence, then release the Z80
reg  [12:0] por = 0;
wire        ram_ready;
wire        boot_done = (por == 13'h1fff) && ram_ready;
always @(posedge clk_sys)
	if (!pll_locked) por <= 0;
	else if (!boot_done) por <= por + 1'd1;

wire user_reset = status[0] | buttons[1] | !C64_RESET_N;
reg [3:0] rst_sync = 4'hf;
always @(posedge clk_sys) rst_sync <= {rst_sync[2:0], user_reset | !boot_done};
wire reset = rst_sync[3];

// ------------------------------------------------------------------ Z80
wire        m1_n, mreq_n, iorq_n, rd_n, wr_n, rfsh_n;
wire [15:0] A;
wire  [7:0] cpu_do;
reg   [7:0] cpu_di;
reg         cen = 0;

T80s #(.Mode(0), .T2Write(1), .IOWait(1)) cpu (
	.RESET_n(!reset),
	.CLK(clk_sys),
	.CEN(cen),
	.WAIT_n(1'b1),
	.INT_n(1'b1),
	.NMI_n(1'b1),
	.BUSRQ_n(1'b1),
	.M1_n(m1_n),
	.MREQ_n(mreq_n),
	.IORQ_n(iorq_n),
	.RD_n(rd_n),
	.WR_n(wr_n),
	.RFSH_n(rfsh_n),
	.HALT_n(),
	.BUSAK_n(),
	.OUT0(1'b0),
	.A(A),
	.DI(cpu_di),
	.DO(cpu_do)
);

// ------------------------------------------------------------------ memory map
reg        rom_en = 1;
reg  [7:0] bank = 0;                    // 256 x 64 KB = the whole 32 MB SDRAM (banks 16+: RAM disk)
reg  [7:0] bootrom [0:8191];            // 8 KB boot ROM overlay at $0000-$1FFF
initial $readmemh("rtl/bootrom.hex", bootrom);
reg  [7:0] rom_q;
always @(posedge clk_sys) rom_q <= bootrom[A[12:0]];

wire       mem_rd  = !mreq_n && !rd_n && rfsh_n;
wire       mem_wr  = !mreq_n && !wr_n;
wire       rom_sel = rom_en && (A[15:13] == 3'b000);
wire [7:0] mbank   = (A[15:14] == 2'b11) ? 8'd0 : bank;

// ------------------------------------------------------------------ SDRAM
// One Z80 byte per 16-bit word (low byte). Word address {bank, A}.
// Shared controller: Z80 / debug bridge (cpu port), graphics fetch (vid port),
// graphics drawing engine (gdc port: the µPD7220-compatible GDC, or the word port).
reg  [23:0] ram_addr = 0;
reg   [7:0] ram_din = 0;
reg         ram_we = 0, ram_req = 0;
wire [15:0] ram_dout;
wire        ram_ack;

// graphics: temporary Z80 word path into bank 255 (ports $D8-$DB, phase 2 only)
reg         gw_req = 0;
reg  [15:0] gw_ptr = 0;
reg  [15:0] gw_data = 0;
wire        gw_ack;

wire        vid_req, vid_ack;
wire [23:0] vid_addr;
wire  [2:0] vid_len;
wire        rd_valid;
wire  [1:0] rd_cli;
wire  [2:0] rd_idx;
wire [15:0] rd_data;

// µPD7220-compatible GDC (instance below the I/O block)
wire  [7:0] gdc_status, gdc_rdata;
wire [13:0] gdc_sad;
wire        gdc_de, gdc_busy;
wire        e_req, e_we, e_ack;
wire [23:0] e_addr;
wire  [2:0] e_len;
wire [127:0] e_din;
wire  [7:0] e_wen;

// gdc client owner: the GDC drawing engine or the temporary word port, held until the
// ack (a requester never drops its request before the ack, except on reset)
wire        gdc_ack;
reg   [1:0] gdc_own = 0;          // 0 none, 1 GDC, 2 word port
wire        gdc_req = (gdc_own == 2'd1) ? e_req : (gdc_own == 2'd2) ? gw_req : 1'b0;
always @(posedge clk_sys) begin
	if (gdc_own == 2'd0) begin
		if (e_req) gdc_own <= 2'd1;
		else if (gw_req) gdc_own <= 2'd2;
	end else if (gdc_ack || !gdc_req) gdc_own <= 2'd0;
end
wire         gdc_we   = (gdc_own == 2'd1) ? e_we : 1'b1;
wire  [23:0] gdc_addr = (gdc_own == 2'd1) ? e_addr : {8'hFF, gw_ptr};
wire   [2:0] gdc_len  = (gdc_own == 2'd1) ? e_len : 3'd0;
wire [127:0] gdc_din  = (gdc_own == 2'd1) ? e_din : {112'd0, gw_data};
wire   [7:0] gdc_wen  = (gdc_own == 2'd1) ? e_wen : 8'h01;
assign       e_ack    = gdc_ack && gdc_own == 2'd1;
assign       gw_ack   = gdc_ack && gdc_own == 2'd2;

sdram_ctl sdram (
	.clk(clk_sys), .init(!pll_locked), .ready(ram_ready),
	.sd_addr(SDRAM_A), .sd_data(SDRAM_DQ), .sd_ba(SDRAM_BA),
	.sd_cs(SDRAM_nCS), .sd_we(SDRAM_nWE), .sd_ras(SDRAM_nRAS), .sd_cas(SDRAM_nCAS),
	.sd_dqml(SDRAM_DQML), .sd_dqmh(SDRAM_DQMH),
	.cpu_req(ram_req), .cpu_we(ram_we), .cpu_addr(ram_addr), .cpu_din({8'h00, ram_din}),
	.cpu_bs(2'b01), .cpu_ack(ram_ack), .cpu_dout(ram_dout),
	.vid_req(vid_req), .vid_addr(vid_addr), .vid_len(vid_len), .vid_ack(vid_ack),
	.gdc_req(gdc_req), .gdc_we(gdc_we), .gdc_addr(gdc_addr), .gdc_len(gdc_len),
	.gdc_din(gdc_din), .gdc_wen(gdc_wen), .gdc_ack(gdc_ack),
	.rd_valid(rd_valid), .rd_cli(rd_cli), .rd_idx(rd_idx), .rd_data(rd_data)
);

wire [15:0] gfx_sum;
wire  [8:0] gfx_lines;

// USB debug bridge (same toggle handshake as the C64 core)
reg  [2:0] dbg_req_s = 0;
reg        dbg_ack_r = 0;
reg  [7:0] dbg_rd = 0;
assign DBG_RDATA = dbg_rd;
assign DBG_ACK   = dbg_ack_r;
wire dbg_pending = (dbg_req_s[2] != dbg_ack_r);

reg  [1:0] owner = 0;       // 0 cpu, 1 dbg
reg        busy = 0;
reg        served = 0;      // the current Z80 memory cycle has been done
reg  [7:0] ram_q = 0;
wire       cpu_mem_req = (mem_rd || mem_wr) && !served && !(mem_rd && rom_sel);

reg  [7:0] last_out_port = 0, last_out_data = 0;

// serial port (rtl/serial_port.v): its debug-window requests
reg        ser_go = 0, ser_wait = 0;
wire [7:0] ser_dq;
wire       ser_done;

// refresh is done inside sdram_ctl; here only the Z80 and the debug bridge share its cpu port
always @(posedge clk_sys) begin
	dbg_req_s <= {dbg_req_s[1:0], DBG_REQ};
	if (rd_n && wr_n) served <= 0;

	if (!busy) begin
		if (boot_done && cpu_mem_req) begin
			ram_addr <= {mbank, A};
			ram_din  <= cpu_do;
			ram_we   <= mem_wr;
			ram_req  <= 1; owner <= 2'd0; busy <= 1;
		end else if (boot_done && dbg_pending && !DBG_ADDR[30]) begin
			ram_addr <= DBG_ADDR[23:0];
			ram_din  <= DBG_WDATA;
			ram_we   <= DBG_WE;
			ram_req  <= 1; owner <= 2'd1; busy <= 1;
		end
	end else if (ram_ack) begin
		ram_req <= 0; busy <= 0;
		if (owner == 2'd0) begin ram_q <= ram_dout[7:0]; served <= 1; end
		else begin dbg_rd <= ram_dout[7:0]; dbg_ack_r <= ~dbg_ack_r; end
	end

	// debug window at 0x40000000: CPU bus state (offsets 000h-0FFh, repeating every 16
	// bytes) and the serial port (100h-3FFh, rtl/serial_port.v); no SDRAM access
	ser_go <= 0;
	if (ser_done) begin
		dbg_rd <= ser_dq;
		dbg_ack_r <= ~dbg_ack_r;
		ser_wait <= 0;
	end else if (dbg_pending && DBG_ADDR[30] && !busy && DBG_ADDR[9:8] != 2'd0) begin
		if (!ser_wait) begin ser_go <= 1; ser_wait <= 1; end
	end else if (dbg_pending && DBG_ADDR[30] && !busy) begin
		case (DBG_ADDR[3:0])
			4'h0: dbg_rd <= A[7:0];
			4'h1: dbg_rd <= A[15:8];
			4'h2: dbg_rd <= bank;
			4'h3: dbg_rd <= {reset, served, busy, m1_n, mreq_n, iorq_n, rd_n, wr_n};
			4'h4: dbg_rd <= last_out_port;
			4'h5: dbg_rd <= last_out_data;
			4'h6: dbg_rd <= gfx_sum[7:0];      // graphics fetch: low-byte sum of the last frame
			4'h7: dbg_rd <= gfx_sum[15:8];
			4'h8: dbg_rd <= gfx_lines[7:0];    // lines fetched in the last frame (400)
			4'h9: dbg_rd <= {7'd0, gfx_lines[8]};
			4'hA: dbg_rd <= gdc_status;          // GDC status register
			4'hB: dbg_rd <= {gdc_own, 4'd0, gdc_de, gdc_busy};
			default: dbg_rd <= 8'h00;
		endcase
		dbg_ack_r <= ~dbg_ack_r;
	end
end

// Z80 clock enable: ~4.2 MHz, held while a memory access is outstanding
reg [3:0] cdiv = 0;
wire stall = cpu_mem_req || (busy && owner == 2'd0);
always @(posedge clk_sys) begin
	cen <= 0;
	if (cdiv == 4'd11) begin
		if (!stall) begin cen <= 1; cdiv <= 0; end
	end else
		cdiv <= cdiv + 1'd1;
end

// ------------------------------------------------------------------ video
reg  pix_ce = 0;
always @(posedge clk_sys) pix_ce <= ~pix_ce;

reg  [11:0] vaddr = 0;
reg  [10:0] cursor = 0;
reg   [3:0] vctrl = 4'b0101;
reg  [11:0] blk_src = 0;
reg  [11:0] blk_cnt = 0;
reg   [7:0] blk_fill = 8'h20;
reg   [1:0] blk_cmd = 0;      // 0 idle, 1 fill, 2 copy
reg   [1:0] blk_phase = 0;
reg  [11:0] t_addr = 0;
reg   [7:0] t_din = 0;
reg         t_we = 0;
wire  [7:0] t_dout;
wire        vblank_pulse;
wire  [5:0] txt_r, txt_g, txt_b;
wire        txt_hs, txt_vs, txt_hb, txt_vb, txt_fg;
wire  [9:0] hcount;
wire  [8:0] vcount;

// graphics layer registers (ports $D2-$D7, see docs/GDC7220.md)
reg   [3:0] g_color = 4'hF;        // $D2 drawing colour (phase 3)
reg   [3:0] g_wen = 4'hF;          // $D3 plane write enable (phase 3)
reg   [3:0] g_pidx = 0;            // $D4 palette index
reg         g_pphase = 0;          //     palette byte phase
reg   [3:0] g_pr = 0;              //     red nibble of the entry being written
reg   [3:0] g_lctl = 4'b0110;      // $D6 layer control: 0 gfx on, 1 text on, 2 text bg transparent, 3 gfx over text
reg   [1:0] g_rplane = 0;          // $D7 read plane (phase 3)
reg         g_pal_we = 0;
reg  [11:0] g_pal_rgb = 0;
wire [11:0] g_pal_q;
wire        g_act;
wire  [3:0] g_idx;
wire  [5:0] g_r, g_g, g_b;

text80 video (
	.clk(clk_sys), .pix_ce(pix_ce),
	.a_addr(t_addr), .a_din(t_din), .a_we(t_we), .a_dout(t_dout),
	.cursor_pos(cursor), .vctrl(vctrl), .color(status[2:1]), .kgfx(!status[6]),
	.r(txt_r), .g(txt_g), .b(txt_b), .hs(txt_hs), .vs(txt_vs),
	.hblank(txt_hb), .vblank(txt_vb),
	.vblank_pulse(vblank_pulse),
	.fg(txt_fg), .hcount(hcount), .vcount(vcount)
);

// layer mixing: text and graphics pixels are registered on the same pix_ce edge
wire show_gfx  = g_lctl[0] && gdc_de && g_act;
wire text_wins = g_lctl[1] && (txt_fg || (!g_lctl[2] && g_act)) &&
                 !(g_lctl[3] && show_gfx && g_idx != 4'd0);
wire [5:0] mix_r = text_wins ? txt_r : show_gfx ? g_r : 6'd0;
wire [5:0] mix_g = text_wins ? txt_g : show_gfx ? g_g : 6'd0;
wire [5:0] mix_b = text_wins ? txt_b : show_gfx ? g_b : 6'd0;

// DeMiSTify OSD overlay (the guest has to mix the menu into its own video)
osd #(.OSD_COLOR(3'd4), .OSD_AUTO_CE(1'b0), .USE_BLANKS(1'b1), .OUT_COLOR_DEPTH(6)) osd (
	.clk_sys(clk_sys), .ce(pix_ce),
	.SPI_SCK(SPI_SCK), .SPI_SS3(SPI_SS3), .SPI_DI(SPI_DI),
	.rotate(2'b00),
	.R_in(mix_r), .G_in(mix_g), .B_in(mix_b),
	.HBlank(txt_hb), .VBlank(txt_vb), .HSync(txt_hs), .VSync(txt_vs),
	.R_out(VGA_R), .G_out(VGA_G), .B_out(VGA_B),
	.osd_enable()
);
assign VGA_HS = txt_hs;
assign VGA_VS = txt_vs;

// graphics layer: line fetch from bank 255, palette
gfx_video gfx_video (
	.clk(clk_sys), .reset(reset), .enable(boot_done), .pix_ce(pix_ce),
	.hc(hcount), .vc(vcount), .base({gdc_sad[13:1], 3'b000}),
	.vid_req(vid_req), .vid_addr(vid_addr), .vid_len(vid_len), .vid_ack(vid_ack),
	.rd_valid(rd_valid), .rd_cli(rd_cli), .rd_idx(rd_idx), .rd_data(rd_data),
	.pal_we(g_pal_we), .pal_idx(g_pidx), .pal_rgb(g_pal_rgb),
	.pal_ridx(g_pidx), .pal_rq(g_pal_q),
	.g_act(g_act), .g_idx(g_idx), .g_r(g_r), .g_g(g_g), .g_b(g_b),
	.frame_sum(gfx_sum), .lines_done(gfx_lines)
);

// ------------------------------------------------------------------ keyboard queue
reg  [9:0] kfifo [0:15];
reg  [3:0] kf_wr = 0, kf_rd = 0;
wire       kf_empty = (kf_wr == kf_rd);
wire [9:0] kf_head = kfifo[kf_rd];

// ------------------------------------------------------------------ disk
reg  [8:0] dptr = 0;
wire [7:0] dbuf_q;
reg  [7:0] dbuf_wdata = 0;
reg        dbuf_we = 0;
reg  [1:0] dsel = 0;
reg        dbusy = 0, derr = 0, dwrite = 0, dacked = 0;
reg  [3:0] mounted = 0;
reg [23:0] dsize0 = 0, dsize1 = 0, dsize2 = 0, dsize3 = 0;
wire [23:0] dsize = (dsel == 2'd0) ? dsize0 : (dsel == 2'd1) ? dsize1 : (dsel == 2'd2) ? dsize2 : dsize3;

dpram #(.AW(9), .DW(8)) dbuf (
	.clk(clk_sys),
	.a_addr(dptr), .a_din(dbuf_wdata), .a_we(dbuf_we), .a_q(dbuf_q),
	.b_addr(sd_buff_addr[8:0]), .b_din(sd_buff_dout), .b_we(sd_buff_wr && dbusy && !dwrite), .b_q(sd_buff_din)
);

// ------------------------------------------------------------------ IEC bus
// Port $C0: bit0 ATN, bit1 CLK, bit2 DATA, bit3 SRQ - 1 = pull the line low.
// Port $C1: same bits, 1 = line is low (asserted); synchronised.
// Ports $C2/$C3: free-running microsecond counter (read $C2 first, it latches $C3).
// Fast serial (SRQ clock, DATA bits, MSB first, sampled on SRQ rising edge):
//   $C4 read: bit0 byte received, bit1 transmitting, bit2 overrun
//   $C4 write: bit1 = reset receiver (bit count, flags)
//   $C5 read: received byte (clears bit0); write: send byte (receiver ignores our own clock)
//   $C6 write: transmit half-bit time in microseconds (default 4)
reg  [3:0] iec_out = 0;           // ATN, CLK, DATA, SRQ asserted by software
reg  [3:0] iec_s1 = 4'hf, iec_s2 = 4'hf;
always @(posedge clk_sys) begin
	iec_s1 <= {IEC_SRQ_I, IEC_DAT_I, IEC_CLK_I, IEC_ATN_I};
	iec_s2 <= iec_s1;
end
wire [3:0] iec_low = ~iec_s2;    // 1 = line low

// microsecond timer: 50.4 MHz / 50 (1.008 us per tick)
reg  [5:0] us_pre = 0;
reg [15:0] us_cnt = 0;
reg [15:0] us_lat = 0;
wire       us_tick = (us_pre == 6'd49);
always @(posedge clk_sys) begin
	us_pre <= us_tick ? 6'd0 : us_pre + 1'd1;
	if (us_tick) us_cnt <= us_cnt + 1'd1;
end

// fast serial
reg  [7:0] fs_rx_sh = 0, fs_rx = 0, fs_tx_sh = 0, fs_tx_byte = 0;
reg  [2:0] fs_rx_cnt = 0;
reg  [4:0] fs_tx_bits = 0;        // half-bits remaining (16 per byte)
reg  [7:0] fs_half = 8'd4, fs_tcnt = 0;
reg        fs_ready = 0, fs_over = 0;
reg        fs_srq_o = 0, fs_dat_o = 0;   // 1 = pull low
reg        fs_tx_go = 0, fs_clr = 0, fs_rd_ack = 0;
reg        srq_prev = 0;
wire       fs_txing = (fs_tx_bits != 0);

always @(posedge clk_sys) begin
	srq_prev <= iec_low[3];
	// receiver: DATA sampled on the SRQ rising edge (line going from low to high)
	if (srq_prev && !iec_low[3] && !fs_txing) begin
		fs_rx_sh <= {fs_rx_sh[6:0], !iec_low[2]};
		fs_rx_cnt <= fs_rx_cnt + 1'd1;
		if (fs_rx_cnt == 3'd7) begin
			fs_rx    <= {fs_rx_sh[6:0], !iec_low[2]};
			fs_over  <= fs_ready;
			fs_ready <= 1;
		end
	end
	if (fs_rd_ack) fs_ready <= 0;
	if (fs_clr) begin fs_rx_cnt <= 0; fs_ready <= 0; fs_over <= 0; end

	// transmitter: per bit, SRQ low + DATA set for one half, SRQ high for the other (MSB first)
	if (fs_tx_go && !fs_txing) begin
		fs_tx_sh <= fs_tx_byte; fs_tx_bits <= 5'd16; fs_tcnt <= 0;
		fs_srq_o <= 1; fs_dat_o <= !fs_tx_byte[7];
	end else if (fs_txing && us_tick) begin
		if (fs_tcnt + 1'd1 >= fs_half) begin
			fs_tcnt <= 0;
			fs_tx_bits <= fs_tx_bits - 1'd1;
			// count is even during a low half, odd during a high half
			if (!fs_tx_bits[0]) begin             // low half done: release SRQ (data valid)
				fs_srq_o <= 0;
			end else if (fs_tx_bits != 5'd1) begin // high half done: next bit, SRQ low, new data
				fs_tx_sh <= {fs_tx_sh[6:0], 1'b0};
				fs_srq_o <= 1; fs_dat_o <= !fs_tx_sh[6];
			end else begin                        // last high half done: release everything
				fs_srq_o <= 0; fs_dat_o <= 0;
			end
		end else
			fs_tcnt <= fs_tcnt + 1'd1;
	end
end

assign IEC_ATN_O = ~iec_out[0];
assign IEC_CLK_O = ~iec_out[1];
assign IEC_DAT_O = ~(iec_out[2] | fs_dat_o);
assign IEC_SRQ_O = ~(iec_out[3] | fs_srq_o);

// ------------------------------------------------------------------ I/O bus
wire io_cyc = !iorq_n && m1_n;
wire io_rd  = io_cyc && !rd_n;
wire io_wr  = io_cyc && !wr_n;
reg  io_rd_d = 0, io_wr_d = 0;
reg  [7:0] io_q;
reg  [7:0] last_rd_port = 0;
reg  [7:0] tick = 0;
reg        led = 0;
assign LED = ~led;

// PS/2 mouse (ports DCh-DFh, rtl/mouse_port.v)
wire  [7:0] mouse_q;
mouse_port mouse_port (
	.clk(clk_sys),
	.strobe(mouse_strobe), .dx(mouse_dx), .dy(mouse_dy), .btn(mouse_flags[2:0]),
	.rd_dc(io_rd && !io_rd_d && A[7:0] == 8'hDC),
	.sel(A[1:0]),
	.q(mouse_q)
);

// serial port: Kaypro-style SIO channel A on 00h-07h, line status on E8h; the PC
// side goes through the USB debug window (docs/SERIAL.md)
wire  [7:0] ser_q;
wire        ser_sel;
serial_port serial_port (
	.clk(clk_sys), .reset(reset), .frame(vblank_pulse),
	.port(A[7:0]), .wr_start(io_wr && !io_wr_d), .din(cpu_do),
	.rd_end(!io_rd && io_rd_d), .rd_port(last_rd_port),
	.q(ser_q), .sel(ser_sel),
	.dbg_go(ser_go), .dbg_we(DBG_WE), .dbg_a(DBG_ADDR[9:0]), .dbg_wd(DBG_WDATA),
	.dbg_q(ser_dq), .dbg_done(ser_done)
);

// real-time clock (ports F0h-F8h): the controller reads the Chameleon's RTC chip every
// few seconds and sends it through user_io. Reading F0h latches the time and the
// seconds since that update, so F0h-F8h belong together.
//   F0h-F6h BCD seconds, minutes, hours, day, month, year, weekday (as the chip has them)
//   F7h bit 7 a time has arrived since power-on    F8h seconds since it arrived (max 255)
reg [63:0] rtc_prev = 0, rtc_l = 0;
reg  [7:0] rtc_age = 0, rtc_age_l = 0;
reg  [6:0] rtc_fr = 0;
reg        rtc_ok = 0;
always @(posedge clk_sys) begin
	rtc_prev <= rtc;
	if (rtc != rtc_prev) begin
		rtc_age <= 0; rtc_fr <= 0; rtc_ok <= 1;
	end else if (vblank_pulse) begin
		if (rtc_fr == 7'd69) begin
			rtc_fr <= 0;
			if (rtc_age != 8'hFF) rtc_age <= rtc_age + 1'd1;
		end else
			rtc_fr <= rtc_fr + 1'd1;
	end
	if (io_rd && !io_rd_d && A[7:0] == 8'hF0) begin
		rtc_l <= rtc;
		rtc_age_l <= rtc_age;
	end
end

always @(*) begin
	case (A[7:0])
		8'hF0, 8'hF1, 8'hF2, 8'hF3, 8'hF4, 8'hF5, 8'hF6:
		       io_q = rtc_l[A[2:0]*8 +: 8];
		8'hF7: io_q = {rtc_ok, 7'd0};
		8'hF8: io_q = rtc_age_l;
		8'h00, 8'h01, 8'h02, 8'h03, 8'h04, 8'h05, 8'h06, 8'h07, 8'hE8:
		       io_q = ser_q;
		8'h82: io_q = t_dout;
		8'h85: io_q = {4'h0, vctrl};
		8'h8A: io_q = {7'd0, blk_cmd != 2'd0};
		8'h90: io_q = {7'd0, !kf_empty};
		8'h91: io_q = kf_head[7:0];
		8'h92: io_q = {kf_head[9:8], 6'd0};
		8'h98, 8'h99, 8'h9A, 8'h9B, 8'h9C, 8'h9D, 8'h9E, 8'h9F:
		       io_q = C64_KEYS[A[2:0]*8 +: 8];
		8'h93: io_q = joystick_0[7:0] | joystick_1[7:0];	// both ports merged
		8'h94: io_q = status[7:0];			// OSD options (bits 4..3 joystick keys, 5 fire)
		8'hA1: io_q = bank;
		8'hA2: io_q = tick;
		8'hB5: io_q = {mounted, 2'b00, derr, dbusy};
		8'hB7: io_q = dbuf_q;
		8'hB8: io_q = dsize[7:0];
		8'hB9: io_q = dsize[15:8];
		8'hBA: io_q = dsize[23:16];
		8'hC0: io_q = {4'h0, iec_out};
		8'hC1: io_q = {4'h0, iec_low};
		8'hC2: io_q = us_lat[7:0];
		8'hC3: io_q = us_lat[15:8];
		8'hC4: io_q = {5'd0, fs_over, fs_txing, fs_ready};
		8'hC5: io_q = fs_rx;
		8'hD0: io_q = gdc_status;
		8'hD1: io_q = gdc_rdata;
		8'hD2: io_q = {4'h0, g_color};
		8'hD3: io_q = {4'h0, g_wen};
		8'hD4: io_q = {4'h0, g_pidx};
		8'hD5: io_q = g_pphase ? g_pal_q[7:0] : {4'h0, g_pal_q[11:8]};
		8'hD6: io_q = {4'h0, g_lctl};
		8'hD7: io_q = {6'd0, g_rplane};
		8'hD8: io_q = {7'd0, gw_req};             // temporary word port: bit 0 busy
		8'hDC, 8'hDD, 8'hDE, 8'hDF: io_q = mouse_q;	// PS/2 mouse
		default: io_q = 8'hFF;
	endcase
end

always @(*) cpu_di = io_cyc ? io_q : (rom_sel ? rom_q : ram_q);

wire io_wr_start = io_wr && !io_wr_d;

always @(posedge clk_sys) begin
	io_rd_d <= io_rd;
	io_wr_d <= io_wr;
	t_we    <= 0;
	dbuf_we <= 0;
	g_pal_we <= 0;
	fs_tx_go  <= 0;
	fs_clr    <= 0;
	fs_rd_ack <= 0;
	if (io_rd) last_rd_port <= A[7:0];
	if (io_rd && !io_rd_d && A[7:0] == 8'hC2) us_lat <= us_cnt;   // both bytes from one instant

	if (vblank_pulse) tick <= tick + 1'd1;     // 70 Hz frame counter

	// keyboard queue
	if (key_strobe && (kf_wr + 1'd1) != kf_rd) begin
		kfifo[kf_wr] <= {key_pressed, key_extended, key_code};
		kf_wr <= kf_wr + 1'd1;
	end

	if (reset) begin
		rom_en  <= 1;
		bank    <= 0;
		vctrl   <= 4'b0101;
		blk_cmd <= 0;
		led     <= 0;
		iec_out <= 0;                  // release the IEC bus
		g_color <= 4'hF; g_wen <= 4'hF; g_pidx <= 0; g_pphase <= 0;
		g_lctl  <= 4'b0110; g_rplane <= 0;
		gw_req  <= 0;
	end else begin
		// ---- I/O writes (first clock of the cycle)
		if (io_wr_start) begin
			last_out_port <= A[7:0];
			last_out_data <= cpu_do;
			case (A[7:0])
				8'h80: vaddr[7:0] <= cpu_do;
				8'h81: vaddr[11:8] <= cpu_do[3:0];
				8'h82: begin t_addr <= vaddr; t_din <= cpu_do; t_we <= 1; vaddr <= vaddr + 1'd1; end
				8'h83: cursor[7:0] <= cpu_do;
				8'h84: cursor[10:8] <= cpu_do[2:0];
				8'h85: vctrl <= cpu_do[3:0];
				8'h86: blk_src[7:0] <= cpu_do;
				8'h87: blk_src[11:8] <= cpu_do[3:0];
				8'h88: blk_cnt[7:0] <= cpu_do;
				8'h89: blk_cnt[11:8] <= cpu_do[3:0];
				8'h8A: begin blk_cmd <= cpu_do[1:0]; blk_phase <= 0; end
				8'h8B: blk_fill <= cpu_do;
				8'hA0: rom_en <= !cpu_do[0];
				8'hA1: bank <= cpu_do;
				8'hB0: dsel <= cpu_do[1:0];
				8'hB1: sd_lba[7:0] <= cpu_do;
				8'hB2: sd_lba[15:8] <= cpu_do;
				8'hB3: sd_lba[23:16] <= cpu_do;
				8'hB4: sd_lba[31:24] <= cpu_do;
				8'hB5: if (!dbusy) begin
				           derr <= !mounted[dsel];
				           if (mounted[dsel] && (cpu_do[1:0] == 2'd1 || cpu_do[1:0] == 2'd2)) begin
				               dbusy <= 1; dacked <= 0; dwrite <= cpu_do[1];
				               if (cpu_do[1]) sd_wr[dsel] <= 1; else sd_rd[dsel] <= 1;
				           end
				       end
				8'hB6: dptr <= 0;
				8'hB7: begin dbuf_wdata <= cpu_do; dbuf_we <= 1; end
				8'hF0: led <= cpu_do[0];
				8'hC0: iec_out <= cpu_do[3:0];
				8'hC4: fs_clr <= cpu_do[1];
				8'hC5: begin fs_tx_byte <= cpu_do; fs_tx_go <= 1; end
				8'hC6: fs_half <= cpu_do;
				8'hD2: g_color <= cpu_do[3:0];
				8'hD3: g_wen <= cpu_do[3:0];
				8'hD4: begin g_pidx <= cpu_do[3:0]; g_pphase <= 0; end
				8'hD5: if (!g_pphase) begin
				           g_pr <= cpu_do[3:0]; g_pphase <= 1;
				       end else begin
				           g_pal_rgb <= {g_pr, cpu_do}; g_pal_we <= 1; g_pphase <= 0;
				       end
				8'hD6: g_lctl <= cpu_do[3:0];
				8'hD7: g_rplane <= cpu_do[1:0];
				8'hD8: gw_ptr[7:0] <= cpu_do;
				8'hD9: gw_ptr[15:8] <= cpu_do;
				8'hDA: gw_data[7:0] <= cpu_do;
				8'hDB: begin gw_data[15:8] <= cpu_do; gw_req <= 1; end
				default: ;
			endcase
		end

		// palette: the index advances after the second byte has been stored
		if (g_pal_we) g_pidx <= g_pidx + 1'd1;

		// temporary word port: the address advances after each stored word
		if (gw_req && gw_ack) begin gw_req <= 0; gw_ptr <= gw_ptr + 1'd1; end

		// buffer pointer advances after a write has been stored
		if (dbuf_we) dptr <= dptr + 1'd1;

		// ---- I/O read side effects, applied when the read cycle ends
		if (!io_rd && io_rd_d) begin
			case (last_rd_port)
				8'h82: vaddr <= vaddr + 1'd1;
				8'h91: if (!kf_empty) kf_rd <= kf_rd + 1'd1;
				8'hB7: dptr <= dptr + 1'd1;
				8'hC5: fs_rd_ack <= 1;
				default: ;
			endcase
		end

		// ---- block fill / copy engine (owns the VRAM CPU port while busy)
		if (blk_cmd != 2'd0 && !io_wr_start) begin
			if (blk_cnt == 0) blk_cmd <= 0;
			else if (blk_cmd == 2'd1) begin
				t_addr <= vaddr; t_din <= blk_fill; t_we <= 1;
				vaddr <= vaddr + 1'd1; blk_cnt <= blk_cnt - 1'd1;
			end else if (blk_cmd == 2'd2) begin
				case (blk_phase)
					2'd0: begin t_addr <= blk_src; blk_phase <= 2'd1; end
					2'd1: blk_phase <= 2'd2;                       // VRAM read latency
					default: begin
						t_addr <= vaddr; t_din <= t_dout; t_we <= 1;
						vaddr <= vaddr + 1'd1; blk_src <= blk_src + 1'd1;
						blk_cnt <= blk_cnt - 1'd1; blk_phase <= 2'd0;
					end
				endcase
			end
		end else if (!(io_wr_start && A[7:0] == 8'h82))
			t_addr <= vaddr;                                    // idle: point at vaddr for port $82 reads
	end

	// ---- SD block transfer handshake
	if (dbusy) begin
		if (sd_ack_x[dsel]) begin sd_rd <= 0; sd_wr <= 0; dacked <= 1; end
		if (dacked && !sd_ack_x[dsel]) dbusy <= 0;
	end

	// mounted images and their sizes in 512-byte blocks
	if (img_mounted[0]) begin mounted[0] <= (img_size != 0); dsize0 <= img_size[32:9]; end
	if (img_mounted[1]) begin mounted[1] <= (img_size != 0); dsize1 <= img_size[32:9]; end
	if (img_mounted[2]) begin mounted[2] <= (img_size != 0); dsize2 <= img_size[32:9]; end
	if (img_mounted[3]) begin mounted[3] <= (img_size != 0); dsize3 <= img_size[32:9]; end
end

// µPD7220-compatible GDC: $D0 status / parameter, $D1 read data / command. Writes to
// $D2 (colour), $D3 (plane enable) and $D7 (read plane) also go through its FIFO, so
// they take effect in order with the queued commands (the registers above are shadows
// for reading back).
gdc7220 gdc (
	.clk(clk_sys), .reset(reset),
	.wr_param(io_wr_start && A[7:0] == 8'hD0),
	.wr_cmd(io_wr_start && A[7:0] == 8'hD1),
	.wr_reg(io_wr_start && (A[7:0] == 8'hD2 || A[7:0] == 8'hD3 || A[7:0] == 8'hD7)),
	.reg_sel(A[7:0] == 8'hD2 ? 2'd0 : A[7:0] == 8'hD3 ? 2'd1 : 2'd2),
	.din(cpu_do),
	.rd_pop(!io_rd && io_rd_d && last_rd_port == 8'hD1),
	.status(gdc_status), .rdata(gdc_rdata),
	.vsync(txt_vb), .hblank(txt_hb),
	.de(gdc_de), .sad(gdc_sad),
	.mem_req(e_req), .mem_we(e_we), .mem_addr(e_addr), .mem_len(e_len), .mem_din(e_din),
	.mem_wen(e_wen), .mem_ack(e_ack),
	.rd_valid(rd_valid), .rd_cli(rd_cli), .rd_idx(rd_idx), .rd_data(rd_data),
	.busy(gdc_busy)
);

// SN76489 sound generator (port E0h) and terminal bell (port E1h)
sound sound (
	.clk(clk_sys), .reset(reset),
	.sn_we(io_wr_start && A[7:0] == 8'hE0),
	.bell_we(io_wr_start && A[7:0] == 8'hE1),
	.din(cpu_do), .audio(snd_out)
);

endmodule
