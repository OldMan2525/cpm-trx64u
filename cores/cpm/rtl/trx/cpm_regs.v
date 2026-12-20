// CP/M core: the register block the app sees at its core window (cw_*, cpu_clk), modelled on zxn_regs.v of TRX64U-MultiCore v0.3.0-rc3 (same ident / caps / contract bytes, same
// mailbox, mount, frame buffer and page 6 layout). Written for this project; the layout is documented in cores/cpm/REGS.md (the TOML A gateware.toml is written from it).
//   000-003 ID "CPM_"   004 CAPS 0xC0   005 CAPS2 0x02   006 CONTRACT 2   008-00B BUILD   00C FEATURES (b0: the size registers are in 512 byte sectors)
//   010 IRQ_EN, 014 IRQ_CAUSE (W1C)   020-027 DDR_CAL
//   0A0 CTRL (b0 reset hold, reset 1; b1 halt)   0A4 STATUS   0A8 OPTS (port $94)   0A9 SPEED   0AA SWIFT_EN   0AB SWIFT_BASE   0AC-0AD FRAMES
//   0B4 VSTD (b0 V60: the idle raster at 60 Hz, reset 1; the app's "Video system")   0B0 FONT_CTRL (b0 FONT_SEL, reset 0)  0B1 FONT_DATA (W: store at FONT_ADDR, address + 1; R: byte at FONT_ADDR, address + 1)  0B2-0B3 FONT_ADDR (12 bit)
//   0C0 FB_LATEST  0C1 FRAME_SEQ  0C2-0C3 FB_OVERRUNS  0C4 FB_BASE  0C8 FB_STRIDE   0D4 STAGE_BASE
//   0E0-0E6 RTC_SEC..RTC_WDAY (BCD, weekday 0 = Sunday)  0E7 RTC_COMMIT (W: the time goes to the Z80's ports $F0-$F8)
//   180+8u MOUNT (b0 present), 184+8u SIZE (sectors) for the units u = 0..3
//   1A0 MBOX_STATUS (b0 pending, b1 write, b3:2 unit, b7:4 tag)  1A4 MBOX_LBA  1A8 MBOX_DONE (W: b7:4 = the tag)   1B0 SD_READS  1B4 SD_WRITES  1B8 SD_LASTCMD
//   page 6 (0x6000-0x6FFF) forwarded to the host's pixel layer (px_we, px_re, px_rdata); everything else reads 0 and is acknowledged.
`timescale 1ns / 1ps
module cpm_regs (
    input  wire         clk,                    // cpu_clk
    input  wire         we,
    input  wire         re,
    input  wire [16:0]  addr,
    input  wire [7:0]   wdata,
    output wire [7:0]   rdata,
    output wire         ack,
    output wire         irq,
    input  wire [31:0]  build,
    input  wire [63:0]  ddr_cal,
    output wire         px_we,
    output wire         px_re,
    input  wire [7:0]   px_rdata,
    input  wire         ev_vsync,
    input  wire         ev_flip,
    input  wire         ev_frame,
    input  wire         ev_block,
    // machine
    output wire [7:0]   ctrl,
    output wire [7:0]   opts,
    output wire [1:0]   speed,
    output wire         swift_en,
    output wire [1:0]   swift_base,
    output wire         v60,                    // VSTD b0: layer 2's idle raster at 60 Hz (cpu_clk; layer 2 synchronises it into sys_clk)
    output wire         font_sel,               // text80 shows the user font RAM
    output wire         font_we,                // write strobe of the user font RAM (cpu_clk), at font_addr
    output wire [11:0]  font_addr,
    output wire [7:0]   font_din,
    input  wire [7:0]   font_q,                 // the user font RAM at font_addr, one clock after it
    input  wire [1:0]   status_in,              // b0 machine in reset, b1 held (halted)
    input  wire [15:0]  frames,
    output wire [55:0]  rtc,                    // the shadow time, byte 0 = seconds ... byte 6 = weekday
    output wire         rtc_set,                // one cpu_clk pulse: the machine takes `rtc` now
    // frame buffer
    input  wire [7:0]   fb_latest,
    input  wire [7:0]   fb_seq,
    input  wire [15:0]  fb_over,
    output wire [31:0]  fb_base,
    output wire [31:0]  fb_stride,
    output wire [31:0]  stage_base,
    // disks
    output wire [3:0]   mnt,
    output wire [127:0] sizes,
    input  wire         mb_pend,
    input  wire         mb_wr,
    input  wire [1:0]   mb_unit,
    input  wire [31:0]  mb_lba,
    input  wire [3:0]   mb_seq,
    output wire         mb_ack,
    input  wire         sd_busy,
    input  wire [31:0]  st_reads,
    input  wire [31:0]  st_writes,
    input  wire [7:0]   st_last_cmd,
    // the host's mouse (counters, 1C0-1C2): a strobe per DY write (the pair) and per BTN write; dy is UP positive (the register's DY is the host's, down positive)
    output reg          ms_strobe = 1'b0,
    output reg  [8:0]   ms_dx = 9'd0,
    output reg  [8:0]   ms_dy = 9'd0,
    output reg  [2:0]   ms_btn = 3'd0
);
    // >>> generated from cores/cpm/app/gateware.toml (T264 S2): do not edit, `tools/toml_a_gen.py gen` rewrites it
    localparam [11:0] R_IDENT_ID = 12'h000;
    localparam [11:0] R_IDENT_CAPS = 12'h004;
    localparam [11:0] R_IDENT_CAPS2 = 12'h005;
    localparam [11:0] R_IDENT_CONTRACT = 12'h006;
    localparam [11:0] R_IDENT_BUILD = 12'h008;
    localparam [11:0] R_CPM_FEATURES_FEAT = 12'h00C;
    localparam [11:0] R_CPM_IRQ_IRQ_EN = 12'h010;
    localparam [11:0] R_CPM_IRQ_IRQ_CAUSE = 12'h014;
    localparam [11:0] R_CPM_DDR_CAL_DDR_CAL0 = 12'h020;
    localparam [11:0] R_CPM_DDR_CAL_DDR_CAL1 = 12'h024;
    localparam [11:0] R_CPM_MACHINE_CTRL = 12'h0A0;
    localparam [11:0] R_CPM_MACHINE_STATUS = 12'h0A4;
    localparam [11:0] R_CPM_MACHINE_OPTS = 12'h0A8;
    localparam [11:0] R_CPM_MACHINE_SPEED = 12'h0A9;
    localparam [11:0] R_CPM_MACHINE_SWIFT_EN = 12'h0AA;
    localparam [11:0] R_CPM_MACHINE_SWIFT_BASE = 12'h0AB;
    localparam [11:0] R_CPM_MACHINE_FRAMES = 12'h0AC;
    localparam [11:0] R_CPM_VIDEO_FB_LATEST = 12'h0C0;
    localparam [11:0] R_CPM_VIDEO_FRAME_SEQ = 12'h0C1;
    localparam [11:0] R_CPM_VIDEO_FB_OVERRUNS = 12'h0C2;
    localparam [11:0] R_CPM_VIDEO_FB_BASE = 12'h0C4;
    localparam [11:0] R_CPM_VIDEO_FB_STRIDE = 12'h0C8;
    localparam [11:0] R_CPM_MEM_STAGE_BASE = 12'h0D4;
    localparam [11:0] R_CPM_FONT_CTRL = 12'h0B0;
    localparam [11:0] R_CPM_FONT_FONT_DATA = 12'h0B1;
    localparam [11:0] R_CPM_FONT_FONT_ADDR = 12'h0B2;
    localparam [11:0] R_CPM_VSTD_STD = 12'h0B4;
    localparam [11:0] R_CPM_RTC_RTC_SEC = 12'h0E0;
    localparam [11:0] R_CPM_RTC_RTC_MIN = 12'h0E1;
    localparam [11:0] R_CPM_RTC_RTC_HOUR = 12'h0E2;
    localparam [11:0] R_CPM_RTC_RTC_DAY = 12'h0E3;
    localparam [11:0] R_CPM_RTC_RTC_MONTH = 12'h0E4;
    localparam [11:0] R_CPM_RTC_RTC_YEAR = 12'h0E5;
    localparam [11:0] R_CPM_RTC_RTC_WDAY = 12'h0E6;
    localparam [11:0] R_CPM_RTC_RTC_COMMIT = 12'h0E7;
    localparam [11:0] R_CPM_SD_SD_MOUNT = 12'h180;
    localparam [11:0] R_CPM_SD_SD_SIZE = 12'h184;
    localparam [11:0] R_CPM_MBOX_MBOX_STATUS = 12'h1A0;
    localparam [11:0] R_CPM_MBOX_MBOX_LBA = 12'h1A4;
    localparam [11:0] R_CPM_MBOX_MBOX_DONE = 12'h1A8;
    localparam [11:0] R_CPM_SD_STATS_SD_READS = 12'h1B0;
    localparam [11:0] R_CPM_SD_STATS_SD_WRITES = 12'h1B4;
    localparam [11:0] R_CPM_SD_STATS_SD_LASTCMD = 12'h1B8;
    localparam [11:0] R_CPM_MOUSE_MOUSE_DX = 12'h1C0;
    localparam [11:0] R_CPM_MOUSE_MOUSE_DY = 12'h1C1;
    localparam [11:0] R_CPM_MOUSE_MOUSE_BTN = 12'h1C2;
    // <<< generated
    reg [7:0]   ctrl_r = 8'h01;
    reg [7:0]   opts_r = 8'h00;                  // upstream defaults: white, cursor-key joystick, space fire, Kaypro graphics, ADM-31
    reg [1:0]   speed_r = 2'd0;
    reg         swen_r = 1'b1;
    reg [1:0]   swb_r = 2'd0;
    reg [31:0]  base_r = 32'h01000000;
    reg [31:0]  stride_r = 32'h00100000;
    reg [31:0]  sbase_r = 32'h01F00000;
    reg [3:0]   mnt_r = 4'd0;
    reg [127:0] sz_r = 128'd0;
    reg [55:0]  rtc_r = 56'd0;
    reg         rtc_pulse = 1'b0;
    reg         ack_pulse = 1'b0;
    reg [7:0]   irq_en = 8'd0, cause = 8'd0;
    reg         fsel_r = 1'b0;
    reg         v60_r = 1'b1;
    reg [11:0]  faddr_r = 12'd0;
    reg [7:0]   fdin_r = 8'd0;
    reg         fwe_r = 1'b0;                   // a write of FONT_DATA, executed one clock later (the address then goes up)
    reg [7:0]   q = 8'd0;
    reg [7:0]   mdx_r = 8'd0;                    // the mouse: x delta waiting for the DY write
    reg         q_p6 = 1'b0, ack_r = 1'b0;
    wire        win  = addr[16];
    wire [3:0]  page = addr[15:12];
    wire [11:0] off = addr[11:0];
    wire [1:0]  bi = off[1:0];
    wire [7:0]  ev = {ev_flip, ev_vsync, ev_frame, ev_block, 4'b0000};
    wire        reg_pg = !win && page == 4'h0;
    wire [1:0]  mu = off[4:3];

    assign px_we = we & ~win & (page == 4'h6);
    assign px_re = re & ~win & (page == 4'h6);
    assign font_sel = fsel_r;
    assign v60 = v60_r;
    assign font_we = fwe_r;
    assign font_addr = faddr_r;
    assign font_din = fdin_r;
    assign ctrl = ctrl_r;
    assign opts = opts_r;
    assign speed = speed_r;
    assign swift_en = swen_r;
    assign swift_base = swb_r;
    assign fb_base = base_r;
    assign fb_stride = stride_r;
    assign stage_base = sbase_r;
    assign mnt = mnt_r;
    assign sizes = sz_r;
    assign mb_ack = ack_pulse;
    assign rtc = rtc_r;
    assign rtc_set = rtc_pulse;
    assign ack = ack_r;
    assign irq = |(irq_en & cause);
    assign rdata = q_p6 ? px_rdata : q;

    wire [31:0] id = 32'h5F4D5043;               // bytes "CPM_", byte 0 first

    always @(posedge clk) begin
        cause <= cause | ev;
        ack_r <= 1'b0;
        ack_pulse <= 1'b0;
        rtc_pulse <= 1'b0;
        ms_strobe <= 1'b0;
        fwe_r <= 1'b0;
        if (fwe_r) faddr_r <= faddr_r + 12'd1;
        if (re | we) ack_r <= 1'b1;
        q_p6 <= 1'b0;
        if (re && !win && page == 4'h6) q_p6 <= 1'b1;

        if (we && reg_pg) begin
            if (off == R_CPM_IRQ_IRQ_EN) irq_en <= wdata;
            if (off == R_CPM_IRQ_IRQ_CAUSE) cause <= (cause & ~wdata) | ev;
            if (off == R_CPM_MACHINE_CTRL) ctrl_r <= wdata;
            if (off == R_CPM_FONT_CTRL) fsel_r <= wdata[0];
            if (off == R_CPM_VSTD_STD) v60_r <= wdata[0];
            if (off == R_CPM_FONT_FONT_DATA) begin fdin_r <= wdata; fwe_r <= 1'b1; end
            if (off == R_CPM_FONT_FONT_ADDR) faddr_r[7:0] <= wdata;
            if (off == R_CPM_FONT_FONT_ADDR + 12'd1) faddr_r[11:8] <= wdata[3:0];
            if (off == R_CPM_MACHINE_OPTS) opts_r <= wdata;
            if (off == R_CPM_MACHINE_SPEED) speed_r <= wdata[1:0];
            if (off == R_CPM_MACHINE_SWIFT_EN) swen_r <= wdata[0];
            if (off == R_CPM_MACHINE_SWIFT_BASE) swb_r <= wdata[1:0];
            if (off >= R_CPM_VIDEO_FB_BASE && off < R_CPM_VIDEO_FB_BASE + 12'd4) base_r[8 * bi +: 8] <= wdata;
            if (off >= R_CPM_VIDEO_FB_STRIDE && off < R_CPM_VIDEO_FB_STRIDE + 12'd4) stride_r[8 * bi +: 8] <= wdata;
            if (off >= R_CPM_MEM_STAGE_BASE && off < R_CPM_MEM_STAGE_BASE + 12'd4) sbase_r[8 * bi +: 8] <= wdata;
            if (off >= R_CPM_RTC_RTC_SEC && off < R_CPM_RTC_RTC_SEC + 12'd7) rtc_r[8 * off[2:0] +: 8] <= wdata;
            if (off == R_CPM_RTC_RTC_COMMIT) rtc_pulse <= 1'b1;
            if (off >= R_CPM_SD_SD_MOUNT && off < R_CPM_SD_SD_MOUNT + 12'd32) begin
                if (!off[2] && bi == 2'd0) mnt_r[mu] <= wdata[0];
                if (off[2]) sz_r[32 * mu + 8 * bi +: 8] <= wdata;
            end
            if (off == R_CPM_MBOX_MBOX_DONE && wdata[7:4] == mb_seq) ack_pulse <= 1'b1;   // only the answer to the request that is pending counts
            if (off == R_CPM_MOUSE_MOUSE_DX) mdx_r <= wdata;
            if (off == R_CPM_MOUSE_MOUSE_DY) begin ms_dx <= {mdx_r[7], mdx_r}; ms_dy <= 9'd0 - {wdata[7], wdata}; mdx_r <= 8'd0; ms_strobe <= 1'b1; end
            if (off == R_CPM_MOUSE_MOUSE_BTN) begin ms_btn <= wdata[2:0]; ms_dx <= 9'd0; ms_dy <= 9'd0; ms_strobe <= 1'b1; end
        end

        q <= 8'h00;
        if (re && reg_pg && off == R_CPM_FONT_FONT_DATA) faddr_r <= faddr_r + 12'd1;
        if (reg_pg) begin
            case (off)
                R_IDENT_ID: q <= id[7:0];
                R_IDENT_ID + 12'd1: q <= id[15:8];
                R_IDENT_ID + 12'd2: q <= id[23:16];
                R_IDENT_ID + 12'd3: q <= id[31:24];
                R_IDENT_CAPS: q <= 8'hC0;
                R_IDENT_CAPS2: q <= 8'h02;
                R_IDENT_CONTRACT: q <= 8'h02;
                R_IDENT_BUILD: q <= build[7:0];
                R_IDENT_BUILD + 12'd1: q <= build[15:8];
                R_IDENT_BUILD + 12'd2: q <= build[23:16];
                R_IDENT_BUILD + 12'd3: q <= build[31:24];
                R_CPM_FEATURES_FEAT: q <= 8'h01;
                R_CPM_IRQ_IRQ_EN: q <= irq_en;
                R_CPM_IRQ_IRQ_CAUSE: q <= cause;
                R_CPM_DDR_CAL_DDR_CAL0: q <= ddr_cal[7:0];
                R_CPM_DDR_CAL_DDR_CAL0 + 12'd1: q <= ddr_cal[15:8];
                R_CPM_DDR_CAL_DDR_CAL0 + 12'd2: q <= ddr_cal[23:16];
                R_CPM_DDR_CAL_DDR_CAL0 + 12'd3: q <= ddr_cal[31:24];
                R_CPM_DDR_CAL_DDR_CAL1: q <= ddr_cal[39:32];
                R_CPM_DDR_CAL_DDR_CAL1 + 12'd1: q <= ddr_cal[47:40];
                R_CPM_DDR_CAL_DDR_CAL1 + 12'd2: q <= ddr_cal[55:48];
                R_CPM_DDR_CAL_DDR_CAL1 + 12'd3: q <= ddr_cal[63:56];
                R_CPM_FONT_CTRL: q <= {7'd0, fsel_r};
                R_CPM_VSTD_STD: q <= {7'd0, v60_r};
                R_CPM_FONT_FONT_DATA: q <= font_q;
                R_CPM_FONT_FONT_ADDR: q <= faddr_r[7:0];
                R_CPM_FONT_FONT_ADDR + 12'd1: q <= {4'd0, faddr_r[11:8]};
                R_CPM_MACHINE_CTRL: q <= ctrl_r;
                R_CPM_MACHINE_STATUS: q <= {4'd0, sd_busy, |mnt_r, status_in};
                R_CPM_MACHINE_OPTS: q <= opts_r;
                R_CPM_MACHINE_SPEED: q <= {6'd0, speed_r};
                R_CPM_MACHINE_SWIFT_EN: q <= {7'd0, swen_r};
                R_CPM_MACHINE_SWIFT_BASE: q <= {6'd0, swb_r};
                R_CPM_MACHINE_FRAMES: q <= frames[7:0];
                R_CPM_MACHINE_FRAMES + 12'd1: q <= frames[15:8];
                R_CPM_VIDEO_FB_LATEST: q <= fb_latest;
                R_CPM_VIDEO_FRAME_SEQ: q <= fb_seq;
                R_CPM_VIDEO_FB_OVERRUNS: q <= fb_over[7:0];
                R_CPM_VIDEO_FB_OVERRUNS + 12'd1: q <= fb_over[15:8];
                R_CPM_VIDEO_FB_BASE: q <= base_r[7:0];
                R_CPM_VIDEO_FB_BASE + 12'd1: q <= base_r[15:8];
                R_CPM_VIDEO_FB_BASE + 12'd2: q <= base_r[23:16];
                R_CPM_VIDEO_FB_BASE + 12'd3: q <= base_r[31:24];
                R_CPM_VIDEO_FB_STRIDE: q <= stride_r[7:0];
                R_CPM_VIDEO_FB_STRIDE + 12'd1: q <= stride_r[15:8];
                R_CPM_VIDEO_FB_STRIDE + 12'd2: q <= stride_r[23:16];
                R_CPM_VIDEO_FB_STRIDE + 12'd3: q <= stride_r[31:24];
                R_CPM_MEM_STAGE_BASE: q <= sbase_r[7:0];
                R_CPM_MEM_STAGE_BASE + 12'd1: q <= sbase_r[15:8];
                R_CPM_MEM_STAGE_BASE + 12'd2: q <= sbase_r[23:16];
                R_CPM_MEM_STAGE_BASE + 12'd3: q <= sbase_r[31:24];
                R_CPM_RTC_RTC_SEC: q <= rtc_r[7:0];
                R_CPM_RTC_RTC_SEC + 12'd1: q <= rtc_r[15:8];
                R_CPM_RTC_RTC_SEC + 12'd2: q <= rtc_r[23:16];
                R_CPM_RTC_RTC_SEC + 12'd3: q <= rtc_r[31:24];
                R_CPM_RTC_RTC_SEC + 12'd4: q <= rtc_r[39:32];
                R_CPM_RTC_RTC_SEC + 12'd5: q <= rtc_r[47:40];
                R_CPM_RTC_RTC_SEC + 12'd6: q <= rtc_r[55:48];
                R_CPM_MBOX_MBOX_STATUS: q <= {mb_seq, mb_unit, mb_wr, mb_pend};
                R_CPM_MBOX_MBOX_LBA: q <= mb_lba[7:0];
                R_CPM_MBOX_MBOX_LBA + 12'd1: q <= mb_lba[15:8];
                R_CPM_MBOX_MBOX_LBA + 12'd2: q <= mb_lba[23:16];
                R_CPM_MBOX_MBOX_LBA + 12'd3: q <= mb_lba[31:24];
                R_CPM_SD_STATS_SD_READS: q <= st_reads[7:0];
                R_CPM_SD_STATS_SD_READS + 12'd1: q <= st_reads[15:8];
                R_CPM_SD_STATS_SD_READS + 12'd2: q <= st_reads[23:16];
                R_CPM_SD_STATS_SD_READS + 12'd3: q <= st_reads[31:24];
                R_CPM_SD_STATS_SD_WRITES: q <= st_writes[7:0];
                R_CPM_SD_STATS_SD_WRITES + 12'd1: q <= st_writes[15:8];
                R_CPM_SD_STATS_SD_WRITES + 12'd2: q <= st_writes[23:16];
                R_CPM_SD_STATS_SD_WRITES + 12'd3: q <= st_writes[31:24];
                R_CPM_SD_STATS_SD_LASTCMD: q <= st_last_cmd;
                R_CPM_MOUSE_MOUSE_BTN: q <= {5'd0, ms_btn};
                default: if (off >= R_CPM_SD_SD_MOUNT && off < R_CPM_SD_SD_MOUNT + 12'd32) begin
                    if (off[2]) q <= sz_r[32 * mu + 8 * bi +: 8];
                    else if (bi == 2'd0) q <= {7'd0, mnt_r[mu]};
                end
            endcase
        end
    end
endmodule
