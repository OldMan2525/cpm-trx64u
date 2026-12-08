// cpm_swift_cdc.v : clock-domain crossing between the machine (cpu_clk) and cpm_swift (sys_clk).
// Two 256-deep dual-clock FIFOs (Gray pointers), 2-flop synchronised status bits, and the cfg bits
// (en, base_sel, baud_code, dtr, rts) synchronised with a 3-sample stability filter so that a
// multi-bit change is never seen half-updated. Assert cpu_rst and sys_rst together.
// The sys_clk side acts as master towards cpm_swift: it moves bytes from the TX FIFO into cpm_swift
// (s_tx_wr while s_tx_room) and from cpm_swift (s_rx_avail) into the RX FIFO.
`timescale 1ns/1ps
module cpm_swift_afifo #(parameter AW = 8) (
    input  wire          wclk, wrst, input wire we, input wire [7:0] wdata, output wire full,
    input  wire          rclk, rrst, input wire re, output wire [7:0] rdata, output wire empty,
    output wire [AW:0]   wgray_o, output wire [AW:0] rgray_o,
    input  wire [AW:0]   rgray_in_w,   // rgray synchronised into the write domain
    input  wire [AW:0]   wgray_in_r    // wgray synchronised into the read domain
);
    reg [7:0] mem [0:(1<<AW)-1];
    reg [AW:0] wptr = 0, rptr = 0, wgray = 0, rgray = 0;
    wire [AW:0] wn = wptr + 1'b1;
    wire [AW:0] wn_g = wn ^ (wn >> 1);
    wire [AW:0] rn = rptr + 1'b1;
    wire [AW:0] rn_g = rn ^ (rn >> 1);
    assign full  = wgray == {~rgray_in_w[AW:AW-1], rgray_in_w[AW-2:0]};
    assign empty = rgray == wgray_in_r;
    assign rdata = mem[rptr[AW-1:0]];
    assign wgray_o = wgray;
    assign rgray_o = rgray;
    always @(posedge wclk) begin
        if (wrst) begin wptr <= 0; wgray <= 0; end
        else if (we && !full) begin mem[wptr[AW-1:0]] <= wdata; wptr <= wn; wgray <= wn_g; end
    end
    always @(posedge rclk) begin
        if (rrst) begin rptr <= 0; rgray <= 0; end
        else if (re && !empty) begin rptr <= rn; rgray <= rn_g; end
    end
endmodule

module cpm_swift_cdc (
    input  wire        cpu_clk, cpu_rst,
    input  wire        sys_clk, sys_rst,
    // cpu_clk side
    input  wire        c_en,
    input  wire  [1:0] c_base_sel,
    input  wire  [3:0] c_baud,
    input  wire        c_dtr,
    input  wire        c_rts,
    input  wire        c_tx_wr,
    input  wire  [7:0] c_tx_data,
    output wire        c_tx_room,
    input  wire        c_rx_rd,
    output wire  [7:0] c_rx_data,
    output wire        c_rx_avail,
    output wire        c_tx_empty_all,
    output wire        c_dcd, c_dsr, c_cts, c_present,
    // sys_clk side (to cpm_swift)
    output reg         s_en = 1'b0,
    output reg   [1:0] s_base_sel = 2'd0,
    output reg   [3:0] s_baud = 4'd0,
    output reg         s_dtr = 1'b0,
    output reg         s_rts = 1'b0,
    output wire        s_tx_wr,
    output wire  [7:0] s_tx_data,
    input  wire        s_tx_room,
    output wire        s_rx_rd,
    input  wire  [7:0] s_rx_data,
    input  wire        s_rx_avail,
    input  wire        s_tx_empty_all,
    input  wire        s_dcd, s_dsr, s_cts, s_present
);
    // ---- gray pointer synchronisers ----
    reg [8:0] t_wg_s1 = 0, t_wg_s2 = 0;   // TX wgray into sys
    reg [8:0] t_rg_s1 = 0, t_rg_s2 = 0;   // TX rgray into cpu
    reg [8:0] r_wg_s1 = 0, r_wg_s2 = 0;   // RX wgray into cpu
    reg [8:0] r_rg_s1 = 0, r_rg_s2 = 0;   // RX rgray into sys
    wire [8:0] t_wg, t_rg, r_wg, r_rg;
    always @(posedge sys_clk) begin
        t_wg_s1 <= t_wg; t_wg_s2 <= t_wg_s1;
        r_rg_s1 <= r_rg; r_rg_s2 <= r_rg_s1;
    end
    always @(posedge cpu_clk) begin
        t_rg_s1 <= t_rg; t_rg_s2 <= t_rg_s1;
        r_wg_s1 <= r_wg; r_wg_s2 <= r_wg_s1;
    end

    wire tx_full, tx_empty_s, rx_full, rx_empty_c;
    wire [7:0] txq;
    assign s_tx_data = txq;
    assign s_tx_wr   = !tx_empty_s && s_tx_room;          // fire
    assign c_tx_room = !tx_full;

    cpm_swift_afifo #(.AW(8)) txf (
        .wclk(cpu_clk), .wrst(cpu_rst), .we(c_tx_wr), .wdata(c_tx_data), .full(tx_full),
        .rclk(sys_clk), .rrst(sys_rst), .re(s_tx_wr), .rdata(txq), .empty(tx_empty_s),
        .wgray_o(t_wg), .rgray_o(t_rg), .rgray_in_w(t_rg_s2), .wgray_in_r(t_wg_s2));

    assign s_rx_rd = s_rx_avail && !rx_full;
    cpm_swift_afifo #(.AW(8)) rxf (
        .wclk(sys_clk), .wrst(sys_rst), .we(s_rx_rd), .wdata(s_rx_data), .full(rx_full),
        .rclk(cpu_clk), .rrst(cpu_rst), .re(c_rx_rd), .rdata(c_rx_data), .empty(rx_empty_c),
        .wgray_o(r_wg), .rgray_o(r_rg), .rgray_in_w(r_rg_s2), .wgray_in_r(r_wg_s2));
    assign c_rx_avail = !rx_empty_c;

    // ---- "all sent" (sys: engine empty and FIFO empty and nothing being moved; cpu: local view too) ----
    reg all_s = 1'b0;
    always @(posedge sys_clk) all_s <= s_tx_empty_all && tx_empty_s && !s_tx_wr;
    reg all_m1 = 1'b0, all_m2 = 1'b0, all_c1 = 1'b0, all_c2 = 1'b0;
    wire tx_empty_c = t_wg == t_rg_s2;     // local write pointer == synchronised read pointer
    wire all_now = all_m2 && tx_empty_c;
    always @(posedge cpu_clk) begin
        all_m1 <= all_s; all_m2 <= all_m1;
        all_c1 <= all_now; all_c2 <= all_c1;
    end
    assign c_tx_empty_all = all_now && all_c1 && all_c2;

    // ---- status bits to cpu ----
    reg [3:0] st_m1 = 0, st_m2 = 0;
    always @(posedge cpu_clk) begin st_m1 <= {s_dcd, s_dsr, s_cts, s_present}; st_m2 <= st_m1; end
    assign {c_dcd, c_dsr, c_cts, c_present} = st_m2;

    // ---- cfg to sys ----
    wire [8:0] cfg_in = {c_en, c_base_sel, c_baud, c_dtr, c_rts};
    reg  [8:0] cf_m1 = 0, cf_m2 = 0, cf_m3 = 0, cf_m4 = 0;
    always @(posedge sys_clk) begin
        cf_m1 <= cfg_in; cf_m2 <= cf_m1; cf_m3 <= cf_m2; cf_m4 <= cf_m3;
        if (sys_rst) {s_en, s_base_sel, s_baud, s_dtr, s_rts} <= 9'd0;
        else if (cf_m2 == cf_m3 && cf_m3 == cf_m4) {s_en, s_base_sel, s_baud, s_dtr, s_rts} <= cf_m4;
    end
endmodule
