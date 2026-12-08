// SIM ONLY. Behavioural model of the host's real-time DDR2 port c_* (ui_clk), the circuit of cores/zxnext/sim/ddr2_model.v (zxn_ddr2c) for this core: 128 bit words, a command is taken
// when c_rdy is up (randomly down a quarter of the clocks), a read returns its word LAT_MIN..LAT_MIN+LAT_RND ui clocks after its command, in order; a write offers command and data at
// once (mask bit 1 = byte not written). The memory is the machine's 16 MB at BASE (`mem`, public for the bench). Defaults: 22..52 ui clocks at 75 MHz = 293..693 ns (T95 5.9).
`timescale 1ns / 1ps
module cpm_ddr2c #(
    parameter [31:0] BASE = 32'h02000000,
    parameter integer LAT_MIN = 22,
    parameter integer LAT_RND = 30,
    parameter integer SEED = 1,
    parameter integer WORDS = 1048576                          // 128 bit words of the memory at BASE (default 16 MB; the graphics bench takes 2097152 = 32 MB: the planes at 0x0300_0000)
) (
    input  wire         ui_clk,
    input  wire [26:0]  c_addr,
    input  wire [2:0]   c_cmd,
    input  wire         c_en,
    output reg          c_rdy = 1'b0,
    input  wire [127:0] c_wdf_data,
    input  wire [15:0]  c_wdf_mask,
    input  wire         c_wdf_wren,
    output reg  [127:0] c_rd_data = 128'd0,
    output reg          c_rd_valid = 1'b0
);
    reg [127:0] mem [0:WORDS-1];
    integer reads = 0, writes = 0, cyc = 0, seed = SEED;
    reg [127:0] q_data [0:15];
    integer     q_due  [0:15];
    integer     q_wr = 0, q_rd = 0, last_due = 0, lat, k;
    wire [31:0] byte_addr = {c_addr, 1'b0};
    wire [23:0] widx = (byte_addr - BASE) >> 4;
    reg [127:0] w;
    integer oob = 0;
    initial for (k = 0; k < WORDS; k = k + 1) mem[k] = 128'd0;
    always @(posedge ui_clk) begin
        cyc <= cyc + 1;
        c_rdy <= (($random(seed) & 3) != 0);
        c_rd_valid <= 1'b0;
        if (c_en && c_rdy) begin
            if (byte_addr < BASE || byte_addr >= BASE + WORDS * 16) oob = oob + 1;
            if (c_cmd == 3'b001) begin
                reads <= reads + 1;
                q_data[q_wr % 16] = mem[widx];
                lat = LAT_MIN + ({$random(seed)} % (LAT_RND + 1));
                q_due[q_wr % 16] = (cyc + lat > last_due + 1) ? cyc + lat : last_due + 1;
                last_due = q_due[q_wr % 16];
                q_wr = q_wr + 1;
            end else if (c_cmd == 3'b000 && c_wdf_wren) begin
                writes <= writes + 1;
                w = mem[widx];
                for (k = 0; k < 16; k = k + 1) if (!c_wdf_mask[k]) w[8 * k +: 8] = c_wdf_data[8 * k +: 8];
                mem[widx] <= w;
            end
        end
        if (q_rd != q_wr && cyc >= q_due[q_rd % 16]) begin
            c_rd_data <= q_data[q_rd % 16];
            c_rd_valid <= 1'b1;
            q_rd = q_rd + 1;
        end
    end
endmodule
