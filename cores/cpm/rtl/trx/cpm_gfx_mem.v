// CP/M core: the memory side of the graphics. Upstream's gdc7220 / gfx_video talk to a 16 bit word SDRAM controller (sdram_ctl.v: three clients, bursts of 4 / 8 words, answers as a stream
// of rd_valid / rd_cli / rd_idx / rd_data words). Here the planes are in the DDR2 and the only door with a read path is the machine's raw line port b_* of cpm_mem (the host's e_* port is
// write only: the contract has no e_* read data), so this module is the adapter plus the arbiter in front of that port:
//
//   clients (all on clk = cpu_clk):  vid  = gfx_video's line fetch (20 bursts of 8 words a line), highest priority;
//                                    gdc  = gdc7220's one-group cache (bursts of 4 words, read or write);  gw = the Z80's word port ($D8-$DB, one word write).
//                                    gdc and gw are never active together (upstream: "do not mix the two"); gdc is served before gw.
//   plane memory: PLANE_BASE (default 0x0300_0000, 128 KB, GDC only, not in the Z80's 16 MB window) holds upstream's bank 255 as it is: the 16 bit word at the 16 bit word address
//   {FFh, w} (w = 4 * EAD + plane: plane words interleaved) is at byte PLANE_BASE + 2 * w, little endian. A group of four plane words (one EAD) is 8 bytes, two groups to a 16 byte line.
//   One 128 bit line job moves a whole burst: the data is replayed to the client one word per clock as rd_valid with its client number (1 = vid, 2 = gdc) and rd_idx.
//   vid_on = 0 (graphics layer off): the fetch is answered with zero words without touching the DDR2 (no bandwidth is spent on a text-only screen).
//
//   sd side: s_* is the other user of b_* (cpm_sd, the staging sector); the arbiter hands b_* to one job at a time, alternating when both ask, and never changes the grant before
//   the ack of the job (cpm_mem's rule: hold the request until b_ack, drop it within one clock after).
`timescale 1ns / 1ps
module cpm_gfx_mem #(
    parameter [31:0] PLANE_BASE = 32'h03000000
) (
    input  wire         clk,
    input  wire         rst,
    input  wire         vid_on,
    // gfx_video's fetch client
    input  wire         vid_req,
    input  wire [23:0]  vid_addr,
    output reg          vid_ack = 1'b0,
    // gdc7220's client
    input  wire         e_req,
    input  wire         e_we,
    input  wire [23:0]  e_addr,
    input  wire [127:0] e_din,
    input  wire [7:0]   e_wen,
    output reg          e_ack = 1'b0,
    // the Z80's word port
    input  wire         gw_req,
    input  wire [15:0]  gw_ptr,
    input  wire [15:0]  gw_data,
    output reg          gw_ack = 1'b0,
    // the read stream
    output reg          rd_valid = 1'b0,
    output reg  [1:0]   rd_cli = 2'd0,
    output reg  [2:0]   rd_idx = 3'd0,
    output reg  [15:0]  rd_data = 16'd0,
    // the other user of the port (cpm_sd): the machine's b_* ports
    input  wire         s_req,
    input  wire         s_we,
    input  wire [31:0]  s_addr,
    input  wire [127:0] s_wdata,
    input  wire [15:0]  s_wen,
    output wire         s_ack,
    // cpm_mem's port B
    output wire         m_req,
    output wire         m_we,
    output wire [31:0]  m_addr,
    output wire [127:0] m_wdata,
    output wire [15:0]  m_wen,
    input  wire [127:0] m_rdata,
    input  wire         m_ack
);
    // ------------------------------------------------------------------ the jobs
    localparam [2:0] S_IDLE = 3'd0, S_REQ = 3'd1, S_ACK = 3'd2, S_STREAM = 3'd3, S_GAP = 3'd4;
    localparam [1:0] K_VID = 2'd1, K_GDC = 2'd2, K_GW = 2'd3;
    reg  [2:0]   st = S_IDLE;
    reg  [1:0]   kind = 2'd0;
    reg          jwe = 1'b0;
    reg          half = 1'b0;                // the gdc group is the upper 8 bytes of the line
    reg  [3:0]   nstream = 4'd0;             // words to replay (4 or 8)
    reg  [3:0]   sidx = 4'd0;
    reg          g_req = 1'b0;
    reg  [31:0]  g_addr = 32'd0;
    reg  [127:0] g_wdata = 128'd0;
    reg  [15:0]  g_wen = 16'd0;
    reg  [127:0] rline = 128'd0;
    wire         g_ack;

    wire [31:0] vid_by = PLANE_BASE + {14'd0, vid_addr[15:3], 4'd0};
    wire [31:0] gdc_by = PLANE_BASE + {14'd0, e_addr[15:3], 4'd0};
    wire [31:0] gw_by  = PLANE_BASE + {14'd0, gw_ptr[15:3], 4'd0};
    wire        gdc_hi = e_addr[2];
    wire [127:0] gdc_w = gdc_hi ? {e_din[63:0], 64'd0} : {64'd0, e_din[63:0]};
    wire [15:0]  gdc_m = {{2{e_wen[3]}}, {2{e_wen[2]}}, {2{e_wen[1]}}, {2{e_wen[0]}}};
    wire [15:0]  gw_m  = 16'h0003 << {gw_ptr[2:0], 1'b0};

    wire [3:0]   widx = ((kind == K_GDC && half) ? 4'd4 : 4'd0) + sidx;     // word of the line
    wire [127:0] rsh  = rline >> {widx, 4'b0000};

    always @(posedge clk) begin
        vid_ack <= 1'b0; e_ack <= 1'b0; gw_ack <= 1'b0; rd_valid <= 1'b0;
        if (rst) begin
            st <= S_IDLE; g_req <= 1'b0;
        end else case (st)
            S_IDLE: begin
                if (vid_req) begin
                    kind <= K_VID; jwe <= 1'b0; nstream <= 4'd8; sidx <= 4'd0;
                    if (vid_on) begin
                        g_addr <= vid_by; g_wen <= 16'd0; g_req <= 1'b1; st <= S_REQ;
                    end else begin
                        rline <= 128'd0; vid_ack <= 1'b1; st <= S_STREAM;      // layer off: zero words, no DDR2 job
                    end
                end else if (e_req) begin
                    kind <= K_GDC; jwe <= e_we; half <= gdc_hi; nstream <= 4'd4; sidx <= 4'd0;
                    g_addr <= gdc_by; g_wdata <= gdc_w; g_wen <= e_we ? (gdc_hi ? {gdc_m[7:0], 8'd0} : {8'd0, gdc_m[7:0]}) : 16'd0;
                    g_req <= 1'b1; st <= S_REQ;
                end else if (gw_req) begin
                    kind <= K_GW; jwe <= 1'b1; nstream <= 4'd0;
                    g_addr <= gw_by; g_wdata <= {8{gw_data}}; g_wen <= gw_m; g_req <= 1'b1; st <= S_REQ;
                end
            end
            S_REQ: if (g_ack) begin
                g_req <= 1'b0;
                rline <= m_rdata;
                st <= S_ACK;
            end
            S_ACK: begin                                    // the client's ack, one clock; then the read data follows
                case (kind)
                    K_VID: vid_ack <= 1'b1;
                    K_GDC: e_ack <= 1'b1;
                    default: gw_ack <= 1'b1;
                endcase
                sidx <= 4'd0;
                st <= (kind == K_GW || (kind == K_GDC && jwe)) ? S_GAP : S_STREAM;
            end
            S_STREAM: begin
                rd_valid <= 1'b1; rd_cli <= kind; rd_idx <= sidx[2:0];
                rd_data <= rsh[15:0];
                sidx <= sidx + 4'd1;
                if (sidx == nstream - 4'd1) st <= S_GAP;
            end
            S_GAP: st <= S_IDLE;                            // one clock for the client to drop its request
            default: st <= S_IDLE;
        endcase
    end

    // ------------------------------------------------------------------ arbiter in front of cpm_mem's port B
    reg  [1:0] sel = 2'd0;                                  // 0 none, 1 sd, 2 gfx
    reg        last_g = 1'b0;
    always @(posedge clk) begin
        if (rst) sel <= 2'd0;
        else if (sel == 2'd0) begin
            if (g_req && (!s_req || !last_g)) begin sel <= 2'd2; last_g <= 1'b1; end
            else if (s_req) begin sel <= 2'd1; last_g <= 1'b0; end
        end else if (m_ack) sel <= 2'd0;
    end
    assign m_req   = (sel == 2'd1) ? s_req : (sel == 2'd2) ? g_req : 1'b0;
    assign m_we    = (sel == 2'd1) ? s_we : (sel == 2'd2) ? jwe : 1'b0;
    assign m_addr  = (sel == 2'd1) ? s_addr : g_addr;
    assign m_wdata = (sel == 2'd1) ? s_wdata : g_wdata;
    assign m_wen   = (sel == 2'd1) ? s_wen : g_wen;
    assign s_ack   = m_ack && sel == 2'd1;
    assign g_ack   = m_ack && sel == 2'd2;
endmodule
