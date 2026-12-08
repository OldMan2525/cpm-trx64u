// Bench of the real-time clock path (T-RTC): cpm_regs (RTC_SEC..RTC_COMMIT through the cw_* window) -> cpm_machine -> a Z80 program reading ports $F0-$F8.
// Checks: before a commit $F7 = 00 and $F0-$F6 = 0; after the commit $F7 = 80, $F0-$F6 = the BCD time written (weekday as written); reading $F0 latches $F1-$F8
// (a later read of $F8 equals the one taken with the latch, a new $F0 read gives a bigger age); $F8 counts seconds since the commit and stops at 255;
// a second commit restarts the age and the new time shows; a machine reset keeps the time. The second is shortened to US_PER_S us (parameter of cpm_machine).
// Run with sim/run_rtc.sh. Prints TB_CPM_RTC PASS.
`timescale 1ns / 1ps
module tb_cpm_rtc;
    reg clk = 0, ui_clk = 0;
    always #5 clk = ~clk;
    always #6.667 ui_clk = ~ui_clk;
    reg rst = 1, ui_rst = 1;

    wire [26:0] c_addr; wire [2:0] c_cmd; wire c_en, c_rdy, c_wdf_wren, c_rd_valid;
    wire [127:0] c_wdf_data, c_rd_data; wire [15:0] c_wdf_mask;
    cpm_ddr2c ddr (.ui_clk(ui_clk), .c_addr(c_addr), .c_cmd(c_cmd), .c_en(c_en), .c_rdy(c_rdy), .c_wdf_data(c_wdf_data), .c_wdf_mask(c_wdf_mask),
                   .c_wdf_wren(c_wdf_wren), .c_rd_data(c_rd_data), .c_rd_valid(c_rd_valid));
    wire sio_tx_wr, sio_rx_rd, sio_dtr, sio_rts, sio_rst, sio_tx_room, sio_rx_avail, sio_tx_empty_all;
    wire [7:0] sio_tx_data, sio_rx_data; wire [3:0] sio_baud;
    cpm_sio_model sio (.clk(clk), .rst(sio_rst), .tx_wr(sio_tx_wr), .tx_data(sio_tx_data), .rx_rd(sio_rx_rd), .tx_room(sio_tx_room),
                       .rx_data(sio_rx_data), .rx_avail(sio_rx_avail), .tx_empty_all(sio_tx_empty_all));
    wire sd_cs, sd_wr, sd_rd_end; wire [3:0] sd_a; wire [7:0] sd_wdata, sd_rdata;
    wire sb_req, sb_we, sb_ack, sd_busy, mbp, mbw; wire [31:0] sb_addr; wire [127:0] sb_wdata, sb_rdata; wire [15:0] sb_wen; wire [1:0] mbu; wire [31:0] mbl; wire [3:0] mbs;
    wire [31:0] sd_rds, sd_wrs; wire [7:0] sd_lc;
    cpm_sd sdisk (.clk(clk), .rst(rst), .sd_cs(sd_cs), .sd_a(sd_a), .sd_wr(sd_wr), .sd_rd_end(sd_rd_end), .sd_wdata(sd_wdata), .sd_rdata(sd_rdata),
        .mnt(4'd0), .sizes(128'd0), .stage_base(32'h01F00000), .mb_pend(mbp), .mb_wr(mbw), .mb_unit(mbu), .mb_lba(mbl), .mb_seq(mbs), .mb_ack(1'b0),
        .b_req(sb_req), .b_we(sb_we), .b_addr(sb_addr), .b_wdata(sb_wdata), .b_wen(sb_wen), .b_rdata(sb_rdata), .b_ack(sb_ack),
        .busy(sd_busy), .st_reads(sd_rds), .st_writes(sd_wrs), .st_last_cmd(sd_lc));

    // the register window
    reg we = 0; reg [16:0] addr = 0; reg [7:0] wdata = 0; wire [7:0] rdata; wire cw_ack, cw_irq;
    wire [55:0] rtc; wire rtc_set;
    wire [7:0] r_ctrl, r_opts; wire [1:0] r_speed, r_swb; wire r_swen; wire [31:0] r_fb, r_fs, r_sb; wire [3:0] r_mnt; wire [127:0] r_sz; wire r_mba;
    wire px_we, px_re;
    cpm_regs regs (.clk(clk), .we(we), .re(1'b0), .addr(addr), .wdata(wdata), .rdata(rdata), .ack(cw_ack), .irq(cw_irq),
        .build(32'd0), .ddr_cal(64'd0), .px_we(px_we), .px_re(px_re), .px_rdata(8'd0),
        .ev_vsync(1'b0), .ev_flip(1'b0), .ev_frame(1'b0), .ev_block(1'b0),
        .ctrl(r_ctrl), .opts(r_opts), .speed(r_speed), .swift_en(r_swen), .swift_base(r_swb), .status_in(2'b00), .frames(16'd0), .rtc(rtc), .rtc_set(rtc_set),
        .fb_latest(8'd0), .fb_seq(8'd0), .fb_over(16'd0), .fb_base(r_fb), .fb_stride(r_fs), .stage_base(r_sb),
        .mnt(r_mnt), .sizes(r_sz), .mb_pend(1'b0), .mb_wr(1'b0), .mb_unit(2'd0), .mb_lba(32'd0), .mb_seq(4'd0), .mb_ack(r_mba),
        .sd_busy(1'b0), .st_reads(32'd0), .st_writes(32'd0), .st_last_cmd(8'd0));

    wire pix_ce, audio_smp, led; wire signed [23:0] audio_l, audio_r;
    wire [5:0] vr, vg, vb; wire vhs, vvs, vhb, vvb, vvp, vfg; wire [9:0] vx; wire [8:0] vy;
    localparam US = 20;                                       // 20 us a "second"
    cpm_machine #(.US_PER_S(US)) dut (.font_sel(1'b0), .font_we(1'b0), .font_addr(12'd0), .font_din(8'd0), .font_q(), .clk(clk), .rst(rst), .speed(2'd2), .hold(1'b0), .opts(8'h82), .rtc_in(rtc), .rtc_set(rtc_set), .ms_strobe(1'b0), .ms_dx(9'd0), .ms_dy(9'd0), .ms_btn(3'd0),
        .c64_keys(64'd0), .c64_joy1(5'd0), .c64_joy2(5'd0),
        .ui_clk(ui_clk), .ui_rst(ui_rst), .c_addr(c_addr), .c_cmd(c_cmd), .c_en(c_en), .c_rdy(c_rdy), .c_wdf_data(c_wdf_data), .c_wdf_mask(c_wdf_mask),
        .c_wdf_wren(c_wdf_wren), .c_rd_data(c_rd_data), .c_rd_valid(c_rd_valid),
        .b_req(sb_req), .b_we(sb_we), .b_addr(sb_addr), .b_wdata(sb_wdata), .b_wen(sb_wen), .b_rdata(sb_rdata), .b_ack(sb_ack),
        .sio_tx_wr(sio_tx_wr), .sio_tx_data(sio_tx_data), .sio_rx_rd(sio_rx_rd), .sio_dtr(sio_dtr), .sio_rts(sio_rts), .sio_baud(sio_baud), .sio_rst(sio_rst),
        .sio_tx_room(sio_tx_room), .sio_rx_data(sio_rx_data), .sio_rx_avail(sio_rx_avail), .sio_tx_empty_all(sio_tx_empty_all),
        .sio_dcd(1'b1), .sio_dsr(1'b0), .sio_cts(1'b1), .sio_present(1'b1),
        .sd_cs(sd_cs), .sd_a(sd_a), .sd_wr(sd_wr), .sd_rd_end(sd_rd_end), .sd_wdata(sd_wdata), .sd_rdata(sd_rdata),
        .pix_ce(pix_ce), .vid_r(vr), .vid_g(vg), .vid_b(vb), .vid_hs(vhs), .vid_vs(vvs), .vid_hblank(vhb), .vid_vblank(vvb), .vid_vpulse(vvp), .vid_fg(vfg),
        .vid_x(vx), .vid_y(vy), .audio_smp(audio_smp), .audio_l(audio_l), .audio_r(audio_r), .led(led));

    integer fails = 0;
    task check(input [8*48-1:0] name, input [7:0] got, input [7:0] exp);
        begin
            if (got !== exp) begin $display("FAIL %0s: got %02h expected %02h", name, got, exp); fails = fails + 1; end
            else $display("ok   %0s = %02h", name, got);
        end
    endtask
    function [7:0] rdb(input [23:0] a);
        rdb = ddr.mem[a >> 4][8 * a[3:0] +: 8];
    endfunction
    task wr(input [16:0] a, input [7:0] d);
        begin @(posedge clk); #1 addr = a; wdata = d; we = 1; @(posedge clk); #1 we = 0; end
    endtask
    task settime(input [7:0] s, input [7:0] mi, input [7:0] h, input [7:0] d, input [7:0] mo, input [7:0] y, input [7:0] wd);
        begin wr(12'h0E0, s); wr(12'h0E1, mi); wr(12'h0E2, h); wr(12'h0E3, d); wr(12'h0E4, mo); wr(12'h0E5, y); wr(12'h0E6, wd); end
    endtask

    reg [7:0] prog [0:110];
    reg [7:0] stub [0:6];
    integer k, tt;
    reg [127:0] w;
    reg [7:0] a1, a2;
    initial begin
        // program at D000h (common RAM), 7 byte ROM stub: DI; LD SP,FFF0h; JP D000h
        $readmemh("sim/rtcprog.hex", prog, 0, 110);
        $readmemh("sim/rtcstub.hex", stub, 0, 6);
        #100; ui_rst = 0;
        for (k = 0; k < 7; k = k + 1) dut.mem.rom[k] = stub[k];
        for (k = 0; k < 256; k = k + 1) begin
            w = ddr.mem[(24'hD000 + k) >> 4];
            w[8 * ((24'hD000 + k) & 15) +: 8] = (k < 111) ? prog[k] : 8'h00;
            ddr.mem[(24'hD000 + k) >> 4] = w;
        end
        for (k = 0; k < 512; k = k + 1) begin
            w = ddr.mem[(24'hC000 + k) >> 4];
            w[8 * ((24'hC000 + k) & 15) +: 8] = 8'hEE;
            ddr.mem[(24'hC000 + k) >> 4] = w;
        end
        for (k = 0; k < 1024; k = k + 1) dut.mem.ctag[k] = 11'd0;
        // the shadow registers read back; a write to them alone does not start the clock
        settime(8'h56, 8'h34, 8'h12, 8'h25, 8'h12, 8'h26, 8'h05);
        check("shadow seconds", rtc[7:0], 8'h56); check("shadow weekday", rtc[55:48], 8'h05);
        if (dut.rtc_ok !== 1'b0) begin $display("FAIL clock started without a commit"); fails = fails + 1; end
        @(posedge clk); #1 rst = 0;
        #50000;                                                  // 50 us: the program polls $F7, which stays 0
        check("F7 before the commit: C110 untouched", rdb(24'hC110), 8'hEE);
        wr(12'h0E7, 8'h01);                                      // commit
        tt = 0;
        while (rdb(24'hC1FF) !== 8'hA5 && tt < 1500) begin #10000; tt = tt + 1; end
        if (tt >= 1500) begin $display("FAIL program did not finish (C1FF = %02h)", rdb(24'hC1FF)); fails = fails + 1; end
        else $display("program finished after %0d us of machine time", tt * 10);
        check("F0 seconds", rdb(24'hC110), 8'h56); check("F1 minutes", rdb(24'hC111), 8'h34); check("F2 hours", rdb(24'hC112), 8'h12);
        check("F3 day", rdb(24'hC113), 8'h25); check("F4 month", rdb(24'hC114), 8'h12); check("F5 year", rdb(24'hC115), 8'h26); check("F6 weekday", rdb(24'hC116), 8'h05);
        check("F7 = 80 after the commit", rdb(24'hC117), 8'h80);
        a1 = rdb(24'hC118);
        if (a1 > 8'd1) begin $display("FAIL first F8 = %0d (expected 0 or 1)", a1); fails = fails + 1; end else $display("ok   F8 right after the commit = %0d", a1);
        check("F8 held by the latch across a delay", rdb(24'hC119), rdb(24'hC11A));
        a1 = rdb(24'hC11A); a2 = rdb(24'hC11B);
        if (a2 <= a1 || a2 - a1 > 8'd40) begin $display("FAIL new latch: F8 %0d then %0d", a1, a2); fails = fails + 1; end
        else $display("ok   F8 counts: %0d then %0d after a ~400 us delay at %0d us a second", a1, a2, US);
        check("F8 saturates at FF", rdb(24'hC11C), 8'hFF);
        // a machine reset keeps the time; a new commit (made while the Z80 is in reset) shows the new time and restarts the age
        rst = 1; #1000;
        if (dut.rtc_ok !== 1'b1 || dut.rtc_t[7:0] !== 8'h56) begin $display("FAIL machine reset lost the time"); fails = fails + 1; end else $display("ok   time kept over a machine reset");
        settime(8'h09, 8'h10, 8'h23, 8'h31, 8'h01, 8'h27, 8'h00);
        wr(12'h0E7, 8'h00);
        w = ddr.mem[24'hC1FF >> 4]; w[8 * 15 +: 8] = 8'hEE; ddr.mem[24'hC1FF >> 4] = w;
        for (k = 0; k < 1024; k = k + 1) dut.mem.ctag[k] = 11'd0;
        @(posedge clk); #1 rst = 0;
        tt = 0;
        while (rdb(24'hC1FF) !== 8'hA5 && tt < 1500) begin #10000; tt = tt + 1; end
        if (tt >= 1500) begin $display("FAIL program did not finish after the second commit"); fails = fails + 1; end
        check("recommit: F0 new seconds", rdb(24'hC110), 8'h09); check("recommit: F2 new hours", rdb(24'hC112), 8'h23); check("recommit: F6 weekday", rdb(24'hC116), 8'h00);
        a1 = rdb(24'hC118);
        if (a1 > 8'd3) begin $display("FAIL age after recommit = %0d", a1); fails = fails + 1; end else $display("ok   age restarted by the second commit: F8 = %0d", a1);
        if (fails == 0) $display("TB_CPM_RTC PASS"); else $display("TB_CPM_RTC FAIL (%0d)", fails);
        $finish;
    end
endmodule
