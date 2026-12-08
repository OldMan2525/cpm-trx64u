// CP/M core: the Z80's memory. 16 MB address space {bank[7:0], A15..A0} (24 bit BYTE address; the caller does the banking: bank for $0000-$BFFF from port $A1,
// bank 0 for $C000-$FFFF), BYTE-PACKED in the DDR2 behind a direct-mapped write-through cache, over the host's real-time 128 bit port c_* (ui_clk).
//
// DDR2 placement: RAM_BASE = 0x0200_0000 .. 0x02FF_FFFF (16 MB). The core owns 0x0100_0000-0x07FF_FFFF of the DDR2 (docs/specs/T142-snes.md, T143: 112 MiB for a core,
// the application writes below 0x0400_0000 with plain stores); 0x0100_0000 + is where the frame buffers (step 5, default fb_base 0x01D0_0000 pattern) and the SD staging
// sector live, 0x0200_0000 stays out of their way, and the application can still peek the Z80's RAM (below 64 MB). The Z80 RAM is never cleared by this module
// (it survives a Z80 reset: the RAM disk M:).
//
// Cache: 1024 lines x 16 bytes = 16 KB (block RAM: 1024 x 128 bit data, 1024 x 11 bit tag = valid + a[23:14]). Index = a[13:4] with a[16] folded into bit 9 and a[17]
// into bit 8 (so banks 0 and 1 do not collide on their low 8 KB); the tag a[23:14] makes it exact. Write through, NO allocate on a write miss: a written byte
// updates the line when it hits and goes to the DDR2 as a 128 bit write with one lane enabled (a one entry write buffer: the next write waits for the previous
// one). A read miss fetches the whole line (the Z80 is held with WAIT_n: a_ready = 0), then the lookup repeats and hits.
// Timing (cpu_clk): the lookup is a 3 clock pipeline on the registered address (q1, q2 with the block RAM output); a_ready for a hit is up 3 clocks after the
// address has settled, so at 16.8 MHz (6 clocks per Z80 clock) a hit never waits. The address changes in T1, the request (MREQ/RD/WR) comes in T2.
//
// Boot ROM: 8 KB ($readmemh ROM_FILE, relative to the working directory; cores/cpm/core_sources.tcl patches the path to an absolute one) overlays READS at
// $0000-$1FFF of any bank while rom_en = 1; writes go to the RAM below it.
//
// Port B (a second client: graphics, sector staging; a raw 128 bit line port, bypasses the cache): hold b_req (with b_we, b_addr = byte address in the DDR2 (bits 31:4 used),
// b_wdata, b_wen[15:0] = byte lanes to write, 1 = write) until b_ack (one cpu_clk pulse; b_rdata is valid and stays until the next job); drop b_req within
// one clock of the ack. Priority: the CPU's buffered write, the CPU's read miss, then B. A write of B inside the Z80 RAM window invalidates the cache line at the
// index it hits (conservative: whatever is there), so GDC drawing into RAM cannot leave stale lines.
`timescale 1ns / 1ps
module cpm_mem #(
    parameter [31:0] RAM_BASE = 32'h02000000,
    parameter        ROM_FILE = "rtl/src/bootrom.hex"
) (
    input  wire         clk,               // cpu_clk
    input  wire         rst,
    input  wire         rom_en,
    // port A: the Z80
    input  wire         a_req,             // a memory cycle is on (MREQ and (RD or WR) and not refresh), held for the whole cycle
    input  wire         a_we,
    input  wire [23:0]  a_addr,
    input  wire [7:0]   a_wdata,
    output wire [7:0]   a_rdata,
    output wire         a_ready,           // read: a_rdata valid; write: accepted. WAIT_n = !(a_req & !a_ready)
    // port B
    input  wire         b_req,
    input  wire         b_we,
    input  wire [31:0]  b_addr,
    input  wire [127:0] b_wdata,
    input  wire [15:0]  b_wen,
    output reg  [127:0] b_rdata = 128'd0,
    output reg          b_ack = 1'b0,
    // the host's real-time DDR2 port (ui_clk)
    input  wire         ui_clk,
    input  wire         ui_rst,
    output reg  [26:0]  c_addr = 27'd0,
    output reg  [2:0]   c_cmd = 3'd0,
    output wire         c_en,
    input  wire         c_rdy,
    output reg  [127:0] c_wdf_data = 128'd0,
    output reg  [15:0]  c_wdf_mask = 16'hFFFF,
    output wire         c_wdf_wren,
    input  wire [127:0] c_rd_data,
    input  wire         c_rd_valid,
    // counters
    output reg  [31:0]  st_miss = 32'd0,
    output reg  [31:0]  st_wr = 32'd0
);
    function [9:0] idx(input [23:0] a);
        idx = a[13:4] ^ {a[16], a[17], 8'd0};
    endfunction

    // ---------------------------------------------------------------- arrays and the lookup pipeline
    (* ram_style = "block" *) reg [127:0] cdat [0:1023];
    (* ram_style = "block" *) reg [10:0]  ctag [0:1023];
    reg [7:0] rom [0:8191];
    integer ii;
    initial begin
        for (ii = 0; ii < 1024; ii = ii + 1) begin cdat[ii] = 128'd0; ctag[ii] = 11'd0; end
        $readmemh(ROM_FILE, rom);
    end

    reg  [23:0]  q1 = 24'd0, q2 = 24'd0;
    reg  [127:0] dq = 128'd0;
    reg  [10:0]  tq = 11'd0;
    reg  [7:0]   rom_q = 8'd0;
    reg  [15:0]  cd_we = 16'd0;
    reg  [9:0]   cd_a = 10'd0;
    reg  [127:0] cd_d = 128'd0;
    reg          ct_we = 1'b0;
    reg  [9:0]   ct_a = 10'd0;
    reg  [10:0]  ct_d = 11'd0;
    reg  [2:0]   w_busy = 3'd0;          // an array write is on its way (set with the control registers): the lookup is not trusted for 2 clocks after it
    integer kk;
    always @(posedge clk) begin
        q1 <= a_addr;
        q2 <= q1;
        dq <= cdat[idx(q1)];
        tq <= ctag[idx(q1)];
        rom_q <= rom[q1[12:0]];
        for (kk = 0; kk < 16; kk = kk + 1) if (cd_we[kk]) cdat[cd_a][8 * kk +: 8] <= cd_d[8 * kk +: 8];
        if (ct_we) ctag[ct_a] <= ct_d;
    end

    wire        stable  = (a_addr == q1) && (q1 == q2);
    wire        lv      = stable && !w_busy[1];                      // dq/tq/rom_q describe a_addr
    wire        hit     = tq[10] && (tq[9:0] == q2[23:14]);
    wire        rom_sel = rom_en && (q2[15:13] == 3'd0) && !a_we;
    assign      a_rdata = rom_sel ? rom_q : dq[8 * q2[3:0] +: 8];
    wire        rd_rdy  = lv && (rom_sel || hit);
    reg         wdone = 1'b0;
    assign      a_ready = a_we ? wdone : rd_rdy;

    // ---------------------------------------------------------------- the engine (cpu_clk side)
    localparam [1:0] J_NONE = 2'd0, J_WR = 2'd1, J_FILL = 2'd2, J_B = 2'd3;
    reg [1:0]   job = J_NONE;
    reg         rq_tgl = 1'b0;
    reg         rq_wr = 1'b0;
    reg [26:0]  rq_addr = 27'd0;
    reg [15:0]  rq_mask = 16'hFFFF;
    reg [127:0] rq_data = 128'd0;
    reg         dn_tgl = 1'b0;
    (* ASYNC_REG = "TRUE" *) reg [2:0] dn_s = 3'b000;
    reg [127:0] ui_line = 128'd0;
    wire        dn_ev = dn_s[2] ^ dn_s[1];

    reg         wb_v = 1'b0;
    reg [23:0]  wb_a = 24'd0;
    reg [7:0]   wb_d = 8'd0;
    reg [23:0]  mline = 24'd0;
    reg         b_wl = 1'b0;                 // B has been acked and its request is not low yet
    reg [31:0]  b_aq = 32'd0;
    reg         b_wq = 1'b0;

    wire        miss  = a_req && !a_we && lv && !rom_sel && !hit;
    wire        wacc  = a_req && a_we && !wdone && lv && !wb_v && !dn_ev;
    wire [31:0] wb_by = RAM_BASE + {4'd0, wb_a[23:4], 4'd0};
    wire [31:0] ms_by = RAM_BASE + {4'd0, q2[23:4], 4'd0};
    wire [31:0] b_by  = {b_addr[31:4], 4'd0};

    always @(posedge clk) begin
        cd_we <= 16'd0;
        ct_we <= 1'b0;
        b_ack <= 1'b0;
        w_busy <= {1'b0, w_busy[2:1]};
        dn_s <= {dn_s[1:0], dn_tgl};
        if (!a_req || rst) wdone <= 1'b0;
        if (!b_req) b_wl <= 1'b0;

        // CPU write accepted: update the line if it is there, queue the DDR2 write
        if (wacc) begin
            wdone <= 1'b1;
            wb_v <= 1'b1; wb_a <= a_addr; wb_d <= a_wdata;
            st_wr <= st_wr + 32'd1;
            if (hit) begin
                cd_we <= 16'd1 << q2[3:0]; cd_a <= idx(q2); cd_d <= {16{a_wdata}};
                w_busy <= 3'b111;
            end
        end

        case (job)
        J_NONE: if (!dn_ev) begin
            if (wb_v) begin
                rq_addr <= wb_by[27:1]; rq_wr <= 1'b1; rq_data <= {16{wb_d}}; rq_mask <= ~(16'd1 << wb_a[3:0]);
                rq_tgl <= ~rq_tgl; job <= J_WR;
            end else if (miss) begin
                rq_addr <= ms_by[27:1]; rq_wr <= 1'b0; rq_mask <= 16'hFFFF;
                mline <= q2; rq_tgl <= ~rq_tgl; job <= J_FILL;
            end else if (b_req && !b_wl) begin
                rq_addr <= b_by[27:1]; rq_wr <= b_we; rq_data <= b_wdata; rq_mask <= ~b_wen;
                b_aq <= b_addr; b_wq <= b_we; rq_tgl <= ~rq_tgl; job <= J_B;
            end
        end
        J_WR: if (dn_ev) begin wb_v <= 1'b0; job <= J_NONE; end
        J_FILL: if (dn_ev) begin
            cd_we <= 16'hFFFF; cd_a <= idx(mline); cd_d <= ui_line;
            ct_we <= 1'b1; ct_a <= idx(mline); ct_d <= {1'b1, mline[23:14]};
            w_busy <= 3'b111; st_miss <= st_miss + 32'd1; job <= J_NONE;
        end
        J_B: if (dn_ev) begin
            b_rdata <= ui_line; b_ack <= 1'b1; b_wl <= 1'b1; job <= J_NONE;
            if (b_wq && b_aq[31:24] == RAM_BASE[31:24]) begin
                ct_we <= 1'b1; ct_a <= idx(b_aq[23:0]); ct_d <= 11'd0; w_busy <= 3'b111;
            end
        end
        endcase
    end

    // ---------------------------------------------------------------- the DDR2 side (ui_clk): one command at a time, as zxn_mem
    localparam [1:0] U_IDLE = 2'd0, U_ISSUE = 2'd1, U_WAITR = 2'd2;
    reg [1:0]   us = U_IDLE;
    (* ASYNC_REG = "TRUE" *) reg [2:0] rq_s = 3'b000;
    reg [26:0]  u_addr = 27'd0;
    reg         u_wr = 1'b0;
    reg [127:0] u_data = 128'd0;
    reg [15:0]  u_mask = 16'hFFFF;
    reg         c_en_i = 1'b0, c_wr_i = 1'b0;
    always @(posedge ui_clk) begin
        rq_s <= {rq_s[1:0], rq_tgl};
        if (ui_rst) begin
            us <= U_IDLE; c_en_i <= 1'b0; c_wr_i <= 1'b0;
        end else begin
            case (us)
            U_IDLE: if (rq_s[2] != rq_s[1]) begin
                u_addr <= rq_addr; u_wr <= rq_wr; u_data <= rq_data; u_mask <= rq_mask; us <= U_ISSUE;
            end
            U_ISSUE: begin
                c_en_i <= 1'b1;
                c_addr <= u_addr;
                if (u_wr) begin
                    c_cmd <= 3'b000; c_wr_i <= 1'b1; c_wdf_data <= u_data; c_wdf_mask <= u_mask;
                end else begin
                    c_cmd <= 3'b001; c_wr_i <= 1'b0; c_wdf_mask <= 16'hFFFF;
                end
                if (c_en_i && c_rdy) begin
                    c_en_i <= 1'b0; c_wr_i <= 1'b0;
                    if (u_wr) begin dn_tgl <= ~dn_tgl; us <= U_IDLE; end else us <= U_WAITR;
                end
            end
            U_WAITR: if (c_rd_valid) begin ui_line <= c_rd_data; dn_tgl <= ~dn_tgl; us <= U_IDLE; end
            default: us <= U_IDLE;
            endcase
        end
    end
    assign c_en = c_en_i;
    assign c_wdf_wren = c_wr_i;
endmodule
