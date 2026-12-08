// CP/M Plus machine for TRX64U-MultiCore: the Z80 (T80s), the I/O port map of upstream's ARCHITECTURE.md (cpm_mist_top.sv is the reference), the memory (cpm_mem.v), text80 video,
// the SN76489 sound (cpm_snd.v), clock enables (cpm_clk.v). Everything runs on clk = cpu_clk (100 MHz) with clock enables.
//
// Ports implemented here: $80-$8B text80 (VRAM, cursor, block engine), $90-$92 PS/2 queue (always empty), $93 joysticks, $94 options, $98-$9F C64 keyboard rows, $A0 boot ROM off,
// $A1 bank, $A2 70 Hz counter, $C2/$C3 microsecond timer, $E0/$E1 sound, $F0 LED, $F0-$F8 RTC (below), SIO channel A $00/$04/$06/$E8 (docs/SERIAL.md) over the sio_* FIFO interface.
// Brought out to a sub-module: $B0-$BA disk (sd_*; cpm_sd.v, with the app's sector mailbox behind it).
// RTC: $F0-$F6 BCD time, $F7 b7 arrived, $F8 age in seconds (saturating), latched by a read of $F0; the time comes from cpm_regs (rtc_in / rtc_set).
// Graphics $D0-$DB (upstream's cpm_mist_top.sv, docs/GDC7220.md): gdc7220 ($D0/$D1, colour $D2, plane enable $D3, read plane $D7 through its FIFO), the palette $D4/$D5, layer control $D6,
// the word port $D8-$DB; gfx_video fetches the planes and mixes with text80 exactly as upstream (show_gfx / text_wins below). The planes are in the DDR2 behind cpm_gfx_mem (see there).
// User font: font_* (cpm_regs 0B0-0B3) write and read back the second 4 KB font RAM inside text80 and select it; reset = the built-in font.
// Mouse $DC-$DF: mouse_port.v fed by the host's counters through cpm_regs (ms_*).
// Idle values an absent device gives upstream: $C0 $C1 $C4 $C5 = 0; other unused ports read FFh. Writes to those ports are ignored.
//
// Keyboard: c64_keys is the host's matrix, index = PA*8 + PB (PA = column strobe, PB = row read; keys[15] = LEFT SHIFT = PA1/PB7, keys[52] = RIGHT SHIFT), 1 = down
// (cores/zx/trx/zx_keys.v, skill trx-core-glue-patterns). Upstream's ports $98+PB return the row PB with bit PA, 0 = pressed:  port($98+r)[c] = ~c64_keys[c*8 + r].
// Joysticks: c64_joy1/2 = {fire, right, left, down, up}; $93 = {3'b0, fire1|fire2, up, down, left, right}, 1 = active.
//
// The Z80 is held with WAIT_n only while a memory cycle waits for the cache (cpm_mem a_ready). The SIO needs no wait states (FIFOs).
`timescale 1ns / 1ps
module cpm_machine #(
    parameter [31:0] RAM_BASE = 32'h02000000,
    parameter [31:0] US_PER_S = 32'd1000000,   // us_ce ticks per RTC second (the bench shortens it)
    parameter        ROM_FILE = "rtl/src/bootrom.hex"
) (
    input  wire         clk,               // cpu_clk
    input  wire         rst,
    input  wire [1:0]   speed,             // 0: 4.2 MHz, 1: 8.4 MHz, 2/3: 16.8 MHz
    input  wire         hold,              // stops the Z80 (freeze); the video and the sound keep running
    input  wire [7:0]   opts,              // port $94: b2:1 colour, b4:3 joystick keys, b5 fire key, b6 Latin-1, b7 Kaypro terminal
    input  wire         font_sel,          // the user font RAM of text80 (rtl/text80-font.patch), from cpm_regs: shown instead of the built-in font while 1
    input  wire         font_we,
    input  wire [11:0]  font_addr,
    input  wire [7:0]   font_din,
    output wire [7:0]   font_q,
    input  wire [55:0]  rtc_in,            // BCD seconds, minutes, hours, day, month, year, weekday (cpm_regs)
    input  wire         rtc_set,           // pulse: take rtc_in, a time has arrived, restart the seconds counter
    input  wire [63:0]  c64_keys,
    input  wire [4:0]   c64_joy1,
    input  wire [4:0]   c64_joy2,
    // the host's mouse (cpm_regs counters): one strobe per motion pair / button change; dx right positive, dy UP positive (9 bit signed), btn b0 left b1 right b2 middle
    input  wire         ms_strobe,
    input  wire [8:0]   ms_dx,
    input  wire [8:0]   ms_dy,
    input  wire [2:0]   ms_btn,
    // DDR2 real-time port (ui_clk)
    input  wire         ui_clk,
    input  wire         ui_rst,
    output wire [26:0]  c_addr,
    output wire [2:0]   c_cmd,
    output wire         c_en,
    input  wire         c_rdy,
    output wire [127:0] c_wdf_data,
    output wire [15:0]  c_wdf_mask,
    output wire         c_wdf_wren,
    input  wire [127:0] c_rd_data,
    input  wire         c_rd_valid,
    // second DDR2 client (see cpm_mem.v): the disk's side; the graphics share the port inside (cpm_gfx_mem)
    input  wire         b_req,
    input  wire         b_we,
    input  wire [31:0]  b_addr,
    input  wire [127:0] b_wdata,
    input  wire [15:0]  b_wen,
    output wire [127:0] b_rdata,
    output wire         b_ack,
    // SIO channel A FIFO interface (cpm_swift_cdc.v)
    output reg          sio_tx_wr = 1'b0,
    output reg  [7:0]   sio_tx_data = 8'd0,
    output reg          sio_rx_rd = 1'b0,
    output reg          sio_dtr = 1'b0,
    output reg          sio_rts = 1'b0,
    output reg  [3:0]   sio_baud = 4'd0,
    output wire         sio_rst,           // the Z80 reset: empty both FIFOs
    input  wire         sio_tx_room,
    input  wire [7:0]   sio_rx_data,
    input  wire         sio_rx_avail,
    input  wire         sio_tx_empty_all,
    input  wire         sio_dcd,
    input  wire         sio_dsr,
    input  wire         sio_cts,
    input  wire         sio_present,
    // disk ports $B0-$BA (step 5)
    output wire         sd_cs,
    output wire [3:0]   sd_a,
    output wire         sd_wr,             // one clock at the start of a write cycle (sd_wdata valid)
    output wire         sd_rd_end,         // one clock at the end of a read cycle (auto-increment)
    output wire [7:0]   sd_wdata,
    input  wire [7:0]   sd_rdata,          // answer for sd_a (combinational from sd_a, valid during the cycle)
    // text80 picture (pix_ce domain = clk with enable) for the frame writer
    output wire         pix_ce,
    output wire [5:0]   vid_r,
    output wire [5:0]   vid_g,
    output wire [5:0]   vid_b,
    output wire         vid_hs,
    output wire         vid_vs,
    output wire         vid_hblank,
    output wire         vid_vblank,
    output wire         vid_vpulse,        // one clock per frame (70 Hz)
    output wire         vid_fg,
    output wire [9:0]   vid_x,             // 0..799 (640 visible), changes on pix_ce
    output wire [8:0]   vid_y,             // 0..448 (400 visible)
    // audio: a new signed 24 bit sample (mono on both) every audio_smp
    output wire         audio_smp,
    output wire signed [23:0] audio_l,
    output wire signed [23:0] audio_r,
    output wire         led
);
    // ------------------------------------------------------------------ clocks
    wire z80_ce, sn_ce, us_ce, smp_ce;
    cpm_clk clkgen (.clk(clk), .rst(rst), .speed(speed), .hold(hold),
                    .z80_ce(z80_ce), .pix_ce(pix_ce), .sn_ce(sn_ce), .us_ce(us_ce), .smp_ce(smp_ce));

    // ------------------------------------------------------------------ Z80
    wire        m1_n, mreq_n, iorq_n, rd_n, wr_n, rfsh_n;
    wire [15:0] A;
    wire  [7:0] cpu_do;
    wire  [7:0] cpu_di;
    wire        wait_n;
    T80s #(.Mode(0), .T2Write(1), .IOWait(1)) cpu (
        .RESET_n(!rst), .CLK(clk), .CEN(z80_ce), .WAIT_n(wait_n),
        .INT_n(1'b1), .NMI_n(1'b1), .BUSRQ_n(1'b1),
        .M1_n(m1_n), .MREQ_n(mreq_n), .IORQ_n(iorq_n), .RD_n(rd_n), .WR_n(wr_n), .RFSH_n(rfsh_n),
        .HALT_n(), .BUSAK_n(), .OUT0(1'b0), .A(A), .DI(cpu_di), .DO(cpu_do));

    // ------------------------------------------------------------------ memory
    reg        rom_en = 1'b1;
    reg  [7:0] bank = 8'd0;
    wire [7:0] mbank = (A[15:14] == 2'b11) ? 8'd0 : bank;
    wire       mem_cyc = !mreq_n && rfsh_n && (!rd_n || !wr_n);
    wire [7:0] mem_q;
    wire       mem_rdy;
    wire         m_req, m_we, m_ack;
    wire [31:0]  m_addr;
    wire [127:0] m_wdata, m_rdata;
    wire [15:0]  m_wen;
    assign wait_n = !(mem_cyc && !mem_rdy);
    cpm_mem #(.RAM_BASE(RAM_BASE), .ROM_FILE(ROM_FILE)) mem (
        .clk(clk), .rst(rst), .rom_en(rom_en),
        .a_req(mem_cyc), .a_we(!wr_n), .a_addr({mbank, A}), .a_wdata(cpu_do), .a_rdata(mem_q), .a_ready(mem_rdy),
        .b_req(m_req), .b_we(m_we), .b_addr(m_addr), .b_wdata(m_wdata), .b_wen(m_wen), .b_rdata(m_rdata), .b_ack(m_ack),
        .ui_clk(ui_clk), .ui_rst(ui_rst), .c_addr(c_addr), .c_cmd(c_cmd), .c_en(c_en), .c_rdy(c_rdy), .c_wdf_data(c_wdf_data),
        .c_wdf_mask(c_wdf_mask), .c_wdf_wren(c_wdf_wren), .c_rd_data(c_rd_data), .c_rd_valid(c_rd_valid),
        .st_miss(), .st_wr());

    // ------------------------------------------------------------------ I/O bus
    wire io_cyc = !iorq_n && m1_n;
    wire io_rd  = io_cyc && !rd_n;
    wire io_wr  = io_cyc && !wr_n;
    reg  io_rd_d = 1'b0, io_wr_d = 1'b0;
    wire io_wr_start = io_wr && !io_wr_d;
    wire io_rd_start = io_rd && !io_rd_d;
    wire io_rd_end   = !io_rd && io_rd_d;
    reg  [7:0] last_rd_port = 8'd0;
    reg  [7:0] io_q;
    wire [7:0] P = A[7:0];
    assign cpu_di = io_cyc ? io_q : mem_q;

    // ------------------------------------------------------------------ text80
    reg  [11:0] vaddr = 12'd0;
    reg  [10:0] cursor = 11'd0;
    reg   [3:0] vctrl = 4'b0101;
    reg  [11:0] blk_src = 12'd0;
    reg  [11:0] blk_cnt = 12'd0;
    reg   [7:0] blk_fill = 8'h20;
    reg   [1:0] blk_cmd = 2'd0;       // 0 idle, 1 fill, 2 copy
    reg   [1:0] blk_phase = 2'd0;
    reg  [11:0] t_addr = 12'd0;
    reg   [7:0] t_din = 8'd0;
    reg         t_we = 1'b0;
    wire  [7:0] t_dout;
    wire [5:0] txt_r, txt_g, txt_b;
    text80 video (
        .clk(clk), .pix_ce(pix_ce),
        .a_addr(t_addr), .a_din(t_din), .a_we(t_we), .a_dout(t_dout),
        .cursor_pos(cursor), .vctrl(vctrl), .color(opts[2:1]), .kgfx(!opts[6]),
        .uf_sel(font_sel), .uf_we(font_we), .uf_addr(font_addr), .uf_din(font_din), .uf_q(font_q),
        .r(txt_r), .g(txt_g), .b(txt_b), .hs(vid_hs), .vs(vid_vs),
        .hblank(vid_hblank), .vblank(vid_vblank), .vblank_pulse(vid_vpulse),
        .fg(vid_fg), .hcount(vid_x), .vcount(vid_y));

    // ------------------------------------------------------------------ graphics (µPD7220 GDC, 4 planes, palette), the circuit of upstream's cpm_mist_top.sv
    reg   [3:0] g_color = 4'hF;        // $D2 drawing colour (read back; the GDC takes the write through its FIFO)
    reg   [3:0] g_wen = 4'hF;          // $D3 plane write enable
    reg   [3:0] g_pidx = 4'd0;         // $D4 palette index
    reg         g_pphase = 1'b0;       //     palette byte phase
    reg   [3:0] g_pr = 4'd0;           //     red nibble of the entry being written
    reg   [3:0] g_lctl = 4'b0110;      // $D6 layer control: 0 gfx on, 1 text on, 2 text bg transparent, 3 gfx over text
    reg   [1:0] g_rplane = 2'd0;       // $D7 read plane
    reg         g_pal_we = 1'b0;
    reg  [11:0] g_pal_rgb = 12'd0;
    wire [11:0] g_pal_q;
    reg         gw_req = 1'b0;         // word port ($D8-$DB): a word write is pending
    reg  [15:0] gw_ptr = 16'd0, gw_data = 16'd0;
    wire        gw_ack;
    wire        g_act;
    wire  [3:0] g_idx;
    wire  [5:0] g_r, g_g, g_b;
    wire  [7:0] gdc_status, gdc_rdata;
    wire [13:0] gdc_sad;
    wire        gdc_de, gdc_busy;
    wire        e_req, e_we, e_ack;
    wire [23:0] e_addr;
    wire [127:0] e_din;
    wire  [7:0] e_wen;
    wire        gv_req, gv_ack, rd_valid;
    wire [23:0] gv_addr;
    wire  [1:0] rd_cli;
    wire  [2:0] rd_idx;
    wire [15:0] rd_data;

    gdc7220 gdc (
        .clk(clk), .reset(rst),
        .wr_param(io_wr_start && P == 8'hD0),
        .wr_cmd(io_wr_start && P == 8'hD1),
        .wr_reg(io_wr_start && (P == 8'hD2 || P == 8'hD3 || P == 8'hD7)),
        .reg_sel(P == 8'hD2 ? 2'd0 : P == 8'hD3 ? 2'd1 : 2'd2),
        .din(cpu_do),
        .rd_pop(io_rd_end && last_rd_port == 8'hD1),
        .status(gdc_status), .rdata(gdc_rdata),
        .vsync(vid_vblank), .hblank(vid_hblank),
        .de(gdc_de), .sad(gdc_sad),
        .mem_req(e_req), .mem_we(e_we), .mem_addr(e_addr), .mem_len(), .mem_din(e_din), .mem_wen(e_wen), .mem_ack(e_ack),
        .rd_valid(rd_valid), .rd_cli(rd_cli), .rd_idx(rd_idx), .rd_data(rd_data),
        .busy(gdc_busy));

    gfx_video gfx (
        .clk(clk), .reset(rst), .enable(!rst), .pix_ce(pix_ce),
        .hc(vid_x), .vc(vid_y), .base({gdc_sad[13:1], 3'b000}),
        .vid_req(gv_req), .vid_addr(gv_addr), .vid_len(), .vid_ack(gv_ack),
        .rd_valid(rd_valid), .rd_cli(rd_cli), .rd_idx(rd_idx), .rd_data(rd_data),
        .pal_we(g_pal_we), .pal_idx(g_pidx), .pal_rgb(g_pal_rgb), .pal_ridx(g_pidx), .pal_rq(g_pal_q),
        .g_act(g_act), .g_idx(g_idx), .g_r(g_r), .g_g(g_g), .g_b(g_b),
        .frame_sum(), .lines_done());

    cpm_gfx_mem gmem (
        .clk(clk), .rst(rst), .vid_on(g_lctl[0] && gdc_de),
        .vid_req(gv_req), .vid_addr(gv_addr), .vid_ack(gv_ack),
        .e_req(e_req), .e_we(e_we), .e_addr(e_addr), .e_din(e_din), .e_wen(e_wen), .e_ack(e_ack),
        .gw_req(gw_req), .gw_ptr(gw_ptr), .gw_data(gw_data), .gw_ack(gw_ack),
        .rd_valid(rd_valid), .rd_cli(rd_cli), .rd_idx(rd_idx), .rd_data(rd_data),
        .s_req(b_req), .s_we(b_we), .s_addr(b_addr), .s_wdata(b_wdata), .s_wen(b_wen), .s_ack(b_ack),
        .m_req(m_req), .m_we(m_we), .m_addr(m_addr), .m_wdata(m_wdata), .m_wen(m_wen), .m_rdata(m_rdata), .m_ack(m_ack));
    assign b_rdata = m_rdata;

    // layer mixing (upstream): text and graphics pixels are registered on the same pix_ce edge
    wire show_gfx  = g_lctl[0] && gdc_de && g_act;
    wire text_wins = g_lctl[1] && (vid_fg || (!g_lctl[2] && g_act)) && !(g_lctl[3] && show_gfx && g_idx != 4'd0);
    assign vid_r = text_wins ? txt_r : show_gfx ? g_r : 6'd0;
    assign vid_g = text_wins ? txt_g : show_gfx ? g_g : 6'd0;
    assign vid_b = text_wins ? txt_b : show_gfx ? g_b : 6'd0;

    // ------------------------------------------------------------------ mouse ($DC-$DF)
    wire [7:0] mouse_q;
    mouse_port mouse (.clk(clk), .strobe(ms_strobe), .dx(ms_dx), .dy(ms_dy), .btn(ms_btn),
                      .rd_dc(io_rd_start && P == 8'hDC), .sel(P[1:0]), .q(mouse_q));

    // ------------------------------------------------------------------ keys, joystick
    wire [63:0] kbm;
    genvar gr, gc;
    generate for (gr = 0; gr < 8; gr = gr + 1) begin : kr
        for (gc = 0; gc < 8; gc = gc + 1) begin : kc
            assign kbm[gr * 8 + gc] = ~c64_keys[gc * 8 + gr];
        end
    end endgenerate
    wire [4:0] jj = c64_joy1 | c64_joy2;
    wire [7:0] joy_q = {3'b000, jj[4], jj[0], jj[1], jj[2], jj[3]};

    // ------------------------------------------------------------------ misc registers
    reg  [7:0]  tick = 8'd0;
    reg         ledr = 1'b0;
    assign      led = ledr;
    // RTC ports $F0-$F8 (upstream cpm_mist_top.sv): reading $F0 latches $F0-$F6 and $F8 ($F7 is live); $F7 b7 a time has arrived, $F8 seconds since it arrived (stops at 255).
    // Not touched by the machine reset: the time survives a Z80 reset.
    reg  [55:0] rtc_t = 56'd0, rtc_l = 56'd0;
    reg  [7:0]  rtc_age = 8'd0, rtc_age_l = 8'd0;
    reg  [31:0] rtc_us = 32'd0;
    reg         rtc_ok = 1'b0;
    reg  [15:0] us_cnt = 16'd0, us_lat = 16'd0;

    // ------------------------------------------------------------------ SIO channel A
    reg  [2:0]  sio_ptr = 3'd0;
    wire [7:0]  rr0 = {1'b0, 1'b1, sio_cts, 1'b0, sio_dcd, sio_tx_room, 1'b0, sio_rx_avail};
    wire [7:0]  rr1 = {7'd0, sio_tx_empty_all};
    wire [7:0]  sio_rr = (sio_ptr == 3'd0) ? rr0 : (sio_ptr == 3'd1) ? rr1 : 8'd0;
    assign      sio_rst = rst;

    // ------------------------------------------------------------------ disk sub-module boundary
    wire sd_range = (P[7:4] == 4'hB) && (P[3:0] <= 4'hA);
    assign sd_cs    = io_cyc && sd_range;
    assign sd_a     = P[3:0];
    assign sd_wr    = io_wr_start && sd_range;
    assign sd_rd_end = io_rd_end && (last_rd_port[7:4] == 4'hB) && (last_rd_port[3:0] <= 4'hA);
    assign sd_wdata = cpu_do;

    // ------------------------------------------------------------------ read data
    always @(*) begin
        io_q = 8'hFF;
        case (P)
            8'h04: io_q = sio_rx_data;
            8'h06: io_q = sio_rr;
            8'hE8: io_q = {3'b000, sio_present, sio_dsr, sio_cts, 1'b0, sio_dcd};
            8'h82: io_q = t_dout;
            8'h85: io_q = {4'h0, vctrl};
            8'h8A: io_q = {7'd0, blk_cmd != 2'd0};
            8'h90, 8'h91, 8'h92: io_q = 8'h00;                 // PS/2 queue: empty
            8'h93: io_q = joy_q;
            8'h94: io_q = opts;
            8'h98, 8'h99, 8'h9A, 8'h9B, 8'h9C, 8'h9D, 8'h9E, 8'h9F: io_q = kbm[P[2:0] * 8 +: 8];
            8'hA1: io_q = bank;
            8'hA2: io_q = tick;
            8'hC0, 8'hC1, 8'hC4, 8'hC5: io_q = 8'h00;           // IEC absent
            8'hC2: io_q = us_lat[7:0];
            8'hC3: io_q = us_lat[15:8];
            8'hD0: io_q = gdc_status;
            8'hD1: io_q = gdc_rdata;
            8'hD2: io_q = {4'h0, g_color};
            8'hD3: io_q = {4'h0, g_wen};
            8'hD4: io_q = {4'h0, g_pidx};
            8'hD5: io_q = g_pphase ? g_pal_q[7:0] : {4'h0, g_pal_q[11:8]};
            8'hD6: io_q = {4'h0, g_lctl};
            8'hD7: io_q = {6'd0, g_rplane};
            8'hD8: io_q = {7'd0, gw_req};                       // word port: bit 0 busy
            8'hDC, 8'hDD, 8'hDE, 8'hDF: io_q = mouse_q;
            8'hF0, 8'hF1, 8'hF2, 8'hF3, 8'hF4, 8'hF5, 8'hF6: io_q = rtc_l[P[2:0] * 8 +: 8];
            8'hF7: io_q = {rtc_ok, 7'd0};                       // not latched (upstream: the BIOS tests it before reading $F0)
            8'hF8: io_q = rtc_age_l;
            default: io_q = sd_range ? sd_rdata : 8'hFF;
        endcase
    end

    // ------------------------------------------------------------------ port writes, side effects, text80 block engine
    wire vpulse = vid_vpulse;
    always @(posedge clk) begin
        io_rd_d <= io_rd;
        io_wr_d <= io_wr;
        t_we <= 1'b0;
        g_pal_we <= 1'b0;
        sio_tx_wr <= 1'b0;
        sio_rx_rd <= 1'b0;
        if (io_rd) last_rd_port <= P;
        if (io_rd_start && P == 8'hC2) us_lat <= us_cnt;
        if (us_ce) us_cnt <= us_cnt + 16'd1;
        if (us_ce) begin
            if (rtc_us + 32'd1 >= US_PER_S) begin
                rtc_us <= 32'd0;
                if (rtc_age != 8'hFF) rtc_age <= rtc_age + 8'd1;
            end else rtc_us <= rtc_us + 32'd1;
        end
        if (io_rd_start && P == 8'hF0) begin rtc_l <= rtc_t; rtc_age_l <= rtc_age; end
        if (rtc_set) begin rtc_t <= rtc_in; rtc_ok <= 1'b1; rtc_age <= 8'd0; rtc_us <= 32'd0; end
        if (vpulse) tick <= tick + 8'd1;

        if (rst) begin
            rom_en <= 1'b1; bank <= 8'd0; vctrl <= 4'b0101; blk_cmd <= 2'd0; ledr <= 1'b0;
            sio_ptr <= 3'd0; sio_dtr <= 1'b0; sio_rts <= 1'b0;
            g_color <= 4'hF; g_wen <= 4'hF; g_pidx <= 4'd0; g_pphase <= 1'b0; g_lctl <= 4'b0110; g_rplane <= 2'd0; gw_req <= 1'b0;
        end else begin
            if (io_wr_start) begin
                case (P)
                    8'h00: sio_baud <= cpu_do[3:0];
                    8'h04: if (sio_tx_room) begin sio_tx_data <= cpu_do; sio_tx_wr <= 1'b1; end
                    8'h06: begin
                        if (sio_ptr == 3'd0) begin
                            sio_ptr <= cpu_do[2:0];
                            if (cpu_do[5:3] == 3'b011) begin sio_dtr <= 1'b0; sio_rts <= 1'b0; end   // channel reset
                        end else begin
                            if (sio_ptr == 3'd5) begin sio_dtr <= cpu_do[7]; sio_rts <= cpu_do[1]; end // WR5
                            sio_ptr <= 3'd0;
                        end
                    end
                    8'h80: vaddr[7:0] <= cpu_do;
                    8'h81: vaddr[11:8] <= cpu_do[3:0];
                    8'h82: begin t_addr <= vaddr; t_din <= cpu_do; t_we <= 1'b1; vaddr <= vaddr + 12'd1; end
                    8'h83: cursor[7:0] <= cpu_do;
                    8'h84: cursor[10:8] <= cpu_do[2:0];
                    8'h85: vctrl <= cpu_do[3:0];
                    8'h86: blk_src[7:0] <= cpu_do;
                    8'h87: blk_src[11:8] <= cpu_do[3:0];
                    8'h88: blk_cnt[7:0] <= cpu_do;
                    8'h89: blk_cnt[11:8] <= cpu_do[3:0];
                    8'h8A: begin blk_cmd <= cpu_do[1:0]; blk_phase <= 2'd0; end
                    8'h8B: blk_fill <= cpu_do;
                    8'hA0: rom_en <= !cpu_do[0];
                    8'hA1: bank <= cpu_do;
                    8'hD2: g_color <= cpu_do[3:0];
                    8'hD3: g_wen <= cpu_do[3:0];
                    8'hD4: begin g_pidx <= cpu_do[3:0]; g_pphase <= 1'b0; end
                    8'hD5: if (!g_pphase) begin g_pr <= cpu_do[3:0]; g_pphase <= 1'b1; end
                           else begin g_pal_rgb <= {g_pr, cpu_do}; g_pal_we <= 1'b1; g_pphase <= 1'b0; end
                    8'hD6: g_lctl <= cpu_do[3:0];
                    8'hD7: g_rplane <= cpu_do[1:0];
                    8'hD8: gw_ptr[7:0] <= cpu_do;
                    8'hD9: gw_ptr[15:8] <= cpu_do;
                    8'hDA: gw_data[7:0] <= cpu_do;
                    8'hDB: begin gw_data[15:8] <= cpu_do; gw_req <= 1'b1; end
                    8'hF0: ledr <= cpu_do[0];
                    default: ;
                endcase
            end

            if (g_pal_we) g_pidx <= g_pidx + 4'd1;                              // the palette index advances after the second byte
            if (gw_req && gw_ack) begin gw_req <= 1'b0; gw_ptr <= gw_ptr + 16'd1; end   // word port: the pointer advances after each stored word

            // read side effects, applied when the read cycle ends
            if (io_rd_end) begin
                case (last_rd_port)
                    8'h04: if (sio_rx_avail) sio_rx_rd <= 1'b1;
                    8'h06: sio_ptr <= 3'd0;
                    8'h82: vaddr <= vaddr + 12'd1;
                    default: ;
                endcase
            end

            // block fill / copy engine (owns the VRAM CPU port while busy)
            if (blk_cmd != 2'd0 && !io_wr_start) begin
                if (blk_cnt == 12'd0) blk_cmd <= 2'd0;
                else if (blk_cmd == 2'd1) begin
                    t_addr <= vaddr; t_din <= blk_fill; t_we <= 1'b1;
                    vaddr <= vaddr + 12'd1; blk_cnt <= blk_cnt - 12'd1;
                end else if (blk_cmd == 2'd2) begin
                    case (blk_phase)
                        2'd0: begin t_addr <= blk_src; blk_phase <= 2'd1; end
                        2'd1: blk_phase <= 2'd2;                        // VRAM read latency
                        default: begin
                            t_addr <= vaddr; t_din <= t_dout; t_we <= 1'b1;
                            vaddr <= vaddr + 12'd1; blk_src <= blk_src + 12'd1;
                            blk_cnt <= blk_cnt - 12'd1; blk_phase <= 2'd0;
                        end
                    endcase
                end
            end else if (!(io_wr_start && P == 8'h82))
                t_addr <= vaddr;                                        // idle: point at vaddr for port $82 reads
        end
    end

    // ------------------------------------------------------------------ sound
    wire [10:0] snd_mix;
    cpm_snd snd (.clk(clk), .reset(rst), .sn_ce(sn_ce),
                 .sn_we(io_wr_start && P == 8'hE0), .bell_we(io_wr_start && P == 8'hE1), .din(cpu_do), .mix(snd_mix));
    cpm_pcm pcm (.clk(clk), .smp_ce(smp_ce), .mix(snd_mix), .mute(rst), .smp(audio_smp), .audio_l(audio_l), .audio_r(audio_r));
endmodule
