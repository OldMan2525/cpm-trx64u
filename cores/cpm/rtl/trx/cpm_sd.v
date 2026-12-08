// CP/M core: the disk ports $B0-$BA of the Z80 (bit-exact to upstream cpm_mist_top.sv) on the app's sector mailbox ([sector_media], the pattern of zxn_sd.v / zxn_mem.v).
//   $B0 W drive select (b1:0)       $B1-$B4 W block number, LSB first      $B5 W command 1 = read the block into the buffer, 2 = write the buffer to the block
//   $B5 R {mounted[3:0], 00, error, busy}   $B6 W buffer pointer reset   $B7 R/W buffer data (512 bytes, auto-increment after a read cycle / a stored write)
//   $B8-$BA R the selected drive's image size in 512-byte blocks (the low 24 bits of the mount register's size)
//   Every other port of the range reads $FF like upstream's unmapped ports.
// Upstream rule kept: a $B5 write while busy is ignored; otherwise error <= !mounted[drive], and with a mounted drive and a command of 1 or 2 the transfer starts.
// The Z80 waits for nothing: it polls busy.
//
// Read:  post a request (pend, wr = 0, unit, lba, a new 4-bit tag) -> the app copies the 512 bytes into the DDR2 staging sector and writes DONE with the tag (mb_ack)
//        -> this module reads the 32 lines of 16 bytes through the machine's raw line port b_* and stores them in the buffer -> busy drops.
// Write: the 32 lines of the buffer go to the staging sector over b_* -> post (wr = 1) -> the app writes the sector into its file and writes DONE -> busy drops.
// The staging sector is at stage_base (register 0x0D4 of cpm_regs; default 0x01F0_0000, 16 byte aligned): inside the app's 16 MB DDR2 window (0x0100_0000..0x01FF_FFFF,
// the only part the application's ddr_read/ddr_write reach; desc_check refuses a stage_off beyond it) and clear of the frame buffers (0x0100_0000.., 4 x 1 MB) and the
// Z80 RAM (0x0200_0000..). Byte n of the sector is at stage_base + n (lane n mod 16 of a 128 bit line = bits 8*lane+7:8*lane).
// A request made while the app does not answer keeps busy up (the Z80's problem, as with upstream when the SD controller hangs); a Z80/machine reset (rst) forgets it.
`timescale 1ns / 1ps
module cpm_sd (
    input  wire         clk,               // cpu_clk
    input  wire         rst,
    // the Z80 side (cpm_machine's sd_* boundary)
    input  wire         sd_cs,
    input  wire [3:0]   sd_a,
    input  wire         sd_wr,
    input  wire         sd_rd_end,
    input  wire [7:0]   sd_wdata,
    output reg  [7:0]   sd_rdata,
    // from the app (cpm_regs)
    input  wire [3:0]   mnt,               // unit present
    input  wire [127:0] sizes,             // 4 x 32 bit size in sectors
    input  wire [31:0]  stage_base,
    // the mailbox (to cpm_regs)
    output reg          mb_pend = 1'b0,
    output reg          mb_wr = 1'b0,
    output reg  [1:0]   mb_unit = 2'd0,
    output reg  [31:0]  mb_lba = 32'd0,
    output reg  [3:0]   mb_seq = 4'd0,
    input  wire         mb_ack,
    // the machine's raw line port
    output reg          b_req = 1'b0,
    output reg          b_we = 1'b0,
    output reg  [31:0]  b_addr = 32'd0,
    output reg  [127:0] b_wdata = 128'd0,
    output wire [15:0]  b_wen,
    input  wire [127:0] b_rdata,
    input  wire         b_ack,
    output wire         busy,
    output reg  [31:0]  st_reads = 32'd0,
    output reg  [31:0]  st_writes = 32'd0,
    output reg  [7:0]   st_last_cmd = 8'd0
);
    assign b_wen = 16'hFFFF;

    // ------------------------------------------------------------------ Z80 registers
    reg [1:0]  dsel = 2'd0;
    reg [31:0] lba = 32'd0;
    reg        dbusy = 1'b0, derr = 1'b0, dwrite = 1'b0;
    reg [8:0]  dptr = 9'd0;
    reg [7:0]  bw_d = 8'd0;
    reg        bw_we = 1'b0;
    reg [3:0]  last_a = 4'd0;
    assign busy = dbusy;

    // buffer: port A the Z80, port B the transfer engine
    reg  [8:0] eb_a = 9'd0;
    reg  [7:0] eb_d = 8'd0;
    reg        eb_we = 1'b0;
    wire [7:0] dbuf_q, eb_q;
    dpram #(.AW(9), .DW(8)) dbuf (
        .clk(clk),
        .a_addr(dptr), .a_din(bw_d), .a_we(bw_we), .a_q(dbuf_q),
        .b_addr(eb_a), .b_din(eb_d), .b_we(eb_we), .b_q(eb_q));

    wire [31:0] dsize = sizes[32 * dsel +: 32];
    always @(*) begin
        case (sd_a)
            4'h5: sd_rdata = {mnt, 2'b00, derr, dbusy};
            4'h7: sd_rdata = dbuf_q;
            4'h8: sd_rdata = dsize[7:0];
            4'h9: sd_rdata = dsize[15:8];
            4'hA: sd_rdata = dsize[23:16];
            default: sd_rdata = 8'hFF;
        endcase
    end

    // ------------------------------------------------------------------ transfer engine
    localparam [3:0] S_IDLE = 4'd0, S_POST = 4'd1, S_WAIT = 4'd2, S_LREQ = 4'd3, S_LACK = 4'd4, S_LSC = 4'd5, S_LEND = 4'd6,
                     S_GA = 4'd7, S_GW = 4'd8, S_GC = 4'd9, S_WREQ = 4'd10, S_WACK = 4'd11, S_FIN = 4'd12;
    reg [3:0]   st = S_IDLE;
    reg [5:0]   k = 6'd0;                // line 0..31
    reg [4:0]   i = 5'd0;                // byte 0..15
    reg [1:0]   unit_q = 2'd0;
    reg [127:0] line = 128'd0;

    always @(posedge clk) begin
        bw_we <= 1'b0;
        if (bw_we) dptr <= dptr + 9'd1;                        // after a write has been stored (upstream)
        eb_we <= 1'b0;

        if (rst) begin
            st <= S_IDLE; dbusy <= 1'b0; derr <= 1'b0; mb_pend <= 1'b0; b_req <= 1'b0; dsel <= 2'd0;
        end else begin
            // ---- Z80 port side
            if (sd_cs) last_a <= sd_a;
            if (sd_wr) begin
                case (sd_a)
                    4'h0: dsel <= sd_wdata[1:0];
                    4'h1: lba[7:0] <= sd_wdata;
                    4'h2: lba[15:8] <= sd_wdata;
                    4'h3: lba[23:16] <= sd_wdata;
                    4'h4: lba[31:24] <= sd_wdata;
                    4'h5: if (!dbusy) begin
                        derr <= !mnt[dsel];
                        if (mnt[dsel] && (sd_wdata[1:0] == 2'd1 || sd_wdata[1:0] == 2'd2)) begin
                            dbusy <= 1'b1; dwrite <= sd_wdata[1]; unit_q <= dsel; k <= 6'd0; i <= 5'd0;
                            st_last_cmd <= {6'd0, sd_wdata[1:0]};
                            if (sd_wdata[1]) begin st <= S_GA; st_writes <= st_writes + 32'd1; end
                            else begin st <= S_POST; st_reads <= st_reads + 32'd1; end
                        end
                    end
                    4'h6: dptr <= 9'd0;
                    4'h7: begin bw_d <= sd_wdata; bw_we <= 1'b1; end
                    default: ;
                endcase
            end
            if (sd_rd_end && (sd_cs ? sd_a : last_a) == 4'h7) dptr <= dptr + 9'd1;

            // ---- engine
            case (st)
            S_IDLE: ;
            S_POST: begin                                     // post the request (read: first; write: after the buffer is in the staging sector)
                mb_pend <= 1'b1; mb_wr <= dwrite; mb_unit <= unit_q; mb_lba <= lba; mb_seq <= mb_seq + 4'd1;
                st <= S_WAIT;
            end
            S_WAIT: if (mb_ack && mb_pend) begin
                mb_pend <= 1'b0;
                if (dwrite) st <= S_FIN;
                else begin st <= S_LREQ; k <= 6'd0; end
            end
            // ---- staging sector -> buffer
            S_LREQ: begin
                b_req <= 1'b1; b_we <= 1'b0; b_addr <= stage_base + {23'd0, k[4:0], 4'd0};
                st <= S_LACK;
            end
            S_LACK: if (b_ack) begin
                b_req <= 1'b0; line <= b_rdata; i <= 5'd0; st <= S_LSC;
            end
            S_LSC: begin                                      // one byte a clock; byte i is written the clock after it is set up
                eb_a <= {k[4:0], i[3:0]}; eb_d <= line[8 * i[3:0] +: 8]; eb_we <= 1'b1;
                i <= i + 5'd1;
                if (i == 5'd15) st <= S_LEND;
            end
            S_LEND: begin
                if (k == 6'd31) st <= S_FIN;
                else begin k <= k + 6'd1; st <= S_LREQ; end
            end
            // ---- buffer -> staging sector
            S_GA: begin eb_a <= {k[4:0], i[3:0]}; st <= S_GW; end            // set the address; the byte is on eb_q two clocks later
            S_GW: st <= S_GC;
            S_GC: begin
                line[8 * i[3:0] +: 8] <= eb_q;
                if (i == 5'd15) begin
                    st <= S_WREQ;
                end else begin i <= i + 5'd1; st <= S_GA; end
            end
            S_WREQ: begin
                b_req <= 1'b1; b_we <= 1'b1; b_addr <= stage_base + {23'd0, k[4:0], 4'd0}; b_wdata <= line;
                st <= S_WACK;
            end
            S_WACK: if (b_ack) begin
                b_req <= 1'b0; i <= 5'd0;
                if (k == 6'd31) st <= S_POST;
                else begin k <= k + 6'd1; st <= S_GA; end
            end
            S_FIN: begin dbusy <= 1'b0; st <= S_IDLE; end
            default: st <= S_IDLE;
            endcase
        end
    end
endmodule
