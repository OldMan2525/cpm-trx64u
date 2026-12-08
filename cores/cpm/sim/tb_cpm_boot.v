// Bench of cpm_machine (step 4): the real boot ROM (rtl/src/bootrom.hex) on the machine with the DDR2 model; then a directed Z80 program for bank switching, ROM off, the cache
// (write through, eviction), the SIO ports and a few port reads. Run with sim/run_boot.sh (it supplies the Z80 core model, see T80s_sim.v). Inputs are driven #1 after clock edges.
`timescale 1ns / 1ps
module tb_cpm_boot;
    reg clk = 0, ui_clk = 0;
    always #5 clk = ~clk;                    // 100 MHz
    always #6.667 ui_clk = ~ui_clk;          // 75 MHz
    reg rst = 1, ui_rst = 1;
    reg [1:0] speed = 2'd2;
    reg [7:0] opts = 8'h82;
    reg [63:0] keys = 64'd0;
    reg [4:0] joy1 = 5'd0, joy2 = 5'd0;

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

    wire pix_ce, audio_smp, led; wire signed [23:0] audio_l, audio_r;
    wire [5:0] vr, vg, vb; wire vhs, vvs, vhb, vvb, vvp, vfg; wire [9:0] vx; wire [8:0] vy;
    cpm_machine dut (.font_sel(1'b0), .font_we(1'b0), .font_addr(12'd0), .font_din(8'd0), .font_q(), .clk(clk), .rst(rst), .speed(speed), .hold(1'b0), .opts(opts), .rtc_in(56'd0), .rtc_set(1'b0), .c64_keys(keys), .c64_joy1(joy1), .c64_joy2(joy2), .ms_strobe(1'b0), .ms_dx(9'd0), .ms_dy(9'd0), .ms_btn(3'd0),
        .ui_clk(ui_clk), .ui_rst(ui_rst), .c_addr(c_addr), .c_cmd(c_cmd), .c_en(c_en), .c_rdy(c_rdy), .c_wdf_data(c_wdf_data), .c_wdf_mask(c_wdf_mask),
        .c_wdf_wren(c_wdf_wren), .c_rd_data(c_rd_data), .c_rd_valid(c_rd_valid),
        .b_req(sb_req), .b_we(sb_we), .b_addr(sb_addr), .b_wdata(sb_wdata), .b_wen(sb_wen), .b_rdata(sb_rdata), .b_ack(sb_ack),
        .sio_tx_wr(sio_tx_wr), .sio_tx_data(sio_tx_data), .sio_rx_rd(sio_rx_rd), .sio_dtr(sio_dtr), .sio_rts(sio_rts), .sio_baud(sio_baud), .sio_rst(sio_rst),
        .sio_tx_room(sio_tx_room), .sio_rx_data(sio_rx_data), .sio_rx_avail(sio_rx_avail), .sio_tx_empty_all(sio_tx_empty_all),
        .sio_dcd(1'b1), .sio_dsr(1'b0), .sio_cts(1'b1), .sio_present(1'b1),
        .sd_cs(sd_cs), .sd_a(sd_a), .sd_wr(sd_wr), .sd_rd_end(sd_rd_end), .sd_wdata(sd_wdata), .sd_rdata(sd_rdata),
        .pix_ce(pix_ce), .vid_r(vr), .vid_g(vg), .vid_b(vb), .vid_hs(vhs), .vid_vs(vvs), .vid_hblank(vhb), .vid_vblank(vvb), .vid_vpulse(vvp), .vid_fg(vfg),
        .vid_x(vx), .vid_y(vy), .audio_smp(audio_smp), .audio_l(audio_l), .audio_r(audio_r), .led(led));

    integer fails = 0, i;
    task check(input [8*64-1:0] name, input [7:0] got, input [7:0] exp);
        begin
            if (got !== exp) begin $display("FAIL %0s: got %02h expected %02h", name, got, exp); fails = fails + 1; end
            else $display("ok   %0s = %02h", name, got);
        end
    endtask
    function [7:0] rdb(input [23:0] a);
        rdb = ddr.mem[a >> 4][8 * a[3:0] +: 8];
    endfunction
    function [7:0] vr8(input integer n);
        vr8 = dut.video.vram.mem[n];
    endfunction
    reg [8*80-1:0] line;
    task getrow(input integer r);
        integer c;
        begin
            line = 0;
            for (c = 0; c < 80; c = c + 1) line = {line[8*79-1:0], vr8(r * 80 + c)};
        end
    endtask
    function rowis(input integer r, input integer n, input [8*80-1:0] s);
        integer c;
        begin
            rowis = 1;
            for (c = 0; c < n; c = c + 1) if (vr8(r * 80 + c) !== s[8 * (n - 1 - c) +: 8]) rowis = 0;
        end
    endfunction
    task showrow(input integer r);
        integer c;
        begin
            getrow(r);
            $write("VRAM row %0d: |", r);
            for (c = 79; c >= 0; c = c - 1) $write("%c", (line[8*c +: 8] >= 8'h20 && line[8*c +: 8] < 8'h7f) ? line[8*c +: 8] : 8'h2e);
            $write("|\n");
        end
    endtask

    // ---- phase 1: the boot ROM
    integer t;
    reg ok;
    initial begin
        #100; ui_rst = 0; rst = 0;
        t = 0; ok = 0;
        while (!ok && t < 400) begin
            #50000;                                              // 50 us
            t = t + 1;
            if (rowis(0, 39, "Chameleon CP/M core - boot monitor v0.1") && rowis(3, 10, "RAM test: ")) ok = 1;
        end
        #20000;
        showrow(0); showrow(1); showrow(3);
        if (!ok) begin $display("FAIL banner not in VRAM row 0 after %0d us", t * 50); fails = fails + 1; end
        else $display("ok   banner (row 0) and RAM test line (row 3) in VRAM after %0d us of machine time", t * 50);
        if (rowis(1, 51, "Z80 (T80) at 4.2 MHz, 80x25 display, SD disk images")) $display("ok   banner line 2 in VRAM row 1");
        else begin $display("FAIL banner line 2"); fails = fails + 1; end
        if (rowis(3, 10, "RAM test: ")) $display("ok   RAM test started (row 3)");
        else begin $display("FAIL row 3"); fails = fails + 1; end
        $display("phase 1: misses %0d writes %0d, A2 tick %0d, ddr reads %0d writes %0d", dut.mem.st_miss, dut.mem.st_wr, dut.tick, ddr.reads, ddr.writes);
        $display("--- phase 2 at 16.8 MHz"); run_phase2(2'd2);
        $display("--- phase 2 again at 4.2 MHz"); run_phase2(2'd0);
        run_sound;
        if (fails == 0) $display("TB_CPM_BOOT PASS"); else $display("TB_CPM_BOOT FAIL (%0d)", fails);
        $display("sim time %0t", $time);
        $finish;
    end

    // ---- phase 2: a directed program at D000h (RAM) behind a 7 byte ROM stub
    reg [7:0] prog [0:255];
    reg [7:0] stub [0:15];
    reg rxd = 0;
    integer rom100;
    task run_phase2(input [1:0] spd);
        integer k, tt;
        reg [127:0] w;
        begin
            rst = 1;
            #1000;
            $readmemh("sim/prog.hex", prog, 0, 210);
            $readmemh("sim/stub.hex", stub, 0, 6);
            for (k = 0; k < 7; k = k + 1) dut.mem.rom[k] = stub[k];
            for (k = 0; k < 256; k = k + 1) begin
                w = ddr.mem[(24'hD000 + k) >> 4];
                w[8 * ((24'hD000 + k) & 15) +: 8] = (k < 211) ? prog[k] : 8'h00;
                ddr.mem[(24'hD000 + k) >> 4] = w;
            end
            for (k = 0; k < 256; k = k + 1) begin
                w = ddr.mem[(24'hC000 + k) >> 4];
                w[8 * ((24'hC000 + k) & 15) +: 8] = 8'hEE;
                ddr.mem[(24'hC000 + k) >> 4] = w;
            end
            for (k = 0; k < 1024; k = k + 1) dut.mem.ctag[k] = 11'd0;              // the bench changed the DDR2 behind the cache
            rom100 = dut.mem.rom[16'h0100];
            keys = 64'd0; keys[15] = 1'b1;                                          // LEFT SHIFT = PA1/PB7: port 9F bit 1 = 0
            joy1 = 5'b10001; joy2 = 5'b01000;                                       // joy1 up + fire, joy2 right
            speed = spd; rxd = 0; ph2 = 0;
            @(posedge clk); #1; rst = 0; ph2 = 1;
            tt = 0;
            while (rdb(24'hC0FF) !== 8'hA5 && tt < 3000) begin #10000; tt = tt + 1; end      // 10 us steps
            if (tt >= 3000) begin $display("FAIL program did not finish (C0FF = %02h)", rdb(24'hC0FF)); fails = fails + 1; end
            else $display("program finished after %0d us of machine time", tt * 10);
            check("ROM overlay on: read of 0100h = ROM byte", rdb(24'hC000), rom100[7:0]);
            if (rom100[7:0] === 8'h11) $display("note: ROM byte at 0100h is 11h, test ambiguous");
            check("ROM off: read of 0100h = RAM (write went below the ROM)", rdb(24'hC001), 8'h11);
            check("bank 5: write/read 0100h", rdb(24'hC002), 8'h55);
            check("bank 0: 0100h still 11h", rdb(24'hC003), 8'h11);
            check("bank 5 again: 55h", rdb(24'hC004), 8'h55);
            check("common area is bank 0 whatever A1", rdb(24'hC005), 8'h77);
            check("in A1 = 05", rdb(24'hC006), 8'h05);
            check("RAM of bank 5 in the DDR2 model (write through)", rdb({8'd5, 16'h0100}), 8'h55);
            check("RAM of bank 0 in the DDR2 model (write through)", rdb(24'h000100), 8'h11);
            check("cache: 0200h read", rdb(24'hC007), 8'hAA);
            check("cache: 4200h read (conflict)", rdb(24'hC008), 8'hBB);
            check("cache: 0200h after eviction", rdb(24'hC009), 8'hAA);
            check("cache: write hit then read", rdb(24'hC00A), 8'hCC);
            check("DDR2 model holds 0200h = CC (write through on a hit)", rdb(24'h000200), 8'hCC);
            check("DDR2 model holds 4200h = BB", rdb(24'h004200), 8'hBB);
            check("SIO: rx byte read at 04", rdb(24'hC011), 8'h5A);
            check("SIO: E8 = present, cts, dcd", rdb(24'hC012), 8'h15);
            check("SIO: RR0 after the read = 6x (b6 1, cts b5, dcd b3, tx room b2), b0 = 0", rdb(24'hC013), 8'h6C);
            check("keys: 9F with LEFT SHIFT down", rdb(24'hC014), 8'hFD);
            check("joystick 93: up + fire + right", rdb(24'hC015), 8'h19);
            check("options 94", rdb(24'hC016), 8'h82);
            check("disk stub: B5 idle", rdb(24'hC017), 8'h00);
            check("disk stub: B5 after a command = error", rdb(24'hC018), 8'h02);
            if (dut.mem.st_miss == 0) begin $display("FAIL no cache misses counted"); fails = fails + 1; end
            check("SIO tx byte", sio.txlog[0], "X");
            check("SIO tx count", sio.ntx[7:0], 8'd1);
            check("SIO baud code", {4'd0, sio_baud}, 8'h0F);
            check("SIO DTR", {7'd0, sio_dtr}, 8'h01);
            check("SIO RTS", {7'd0, sio_rts}, 8'h01);
            $display("phase 2: misses %0d writes %0d, ddr reads %0d writes %0d oob %0d", dut.mem.st_miss, dut.mem.st_wr, ddr.reads, ddr.writes, ddr.oob);
            check("no DDR2 access outside the window", ddr.oob[7:0], 8'd0);
        end
    endtask

    // sound: a tone through cpm_snd/cpm_pcm on the machine's own clock enables: samples at 48 kHz, non-zero swing while the tone plays, exactly 0 when silent
    reg  sn_we = 0; reg [7:0] sn_din = 0; wire [10:0] smix; wire s_smp; wire signed [23:0] sl, sr;
    cpm_snd tsnd (.clk(clk), .reset(1'b0), .sn_ce(dut.sn_ce), .sn_we(sn_we), .bell_we(1'b0), .din(sn_din), .mix(smix));
    cpm_pcm tpcm (.clk(clk), .smp_ce(dut.smp_ce), .mix(smix), .mute(1'b0), .smp(s_smp), .audio_l(sl), .audio_r(sr));
    integer nsmp = 0; integer smax = 0, smin = 0, sv;
    always @(posedge clk) if (s_smp) begin
        nsmp = nsmp + 1; sv = sl;
        if (ph3) begin if (sv > smax) smax = sv; if (sv < smin) smin = sv; end
    end
    reg ph3 = 0;
    task sn(input [7:0] d); begin @(posedge clk); #1 sn_din = d; sn_we = 1; @(posedge clk); #1 sn_we = 0; end endtask
    task run_sound;
        begin
            rst = 1;                       // park the Z80 (the sound parts under test are separate instances)
            sn(8'h90);                     // channel 0 volume 0 (loudest)
            sn(8'h8F); sn(8'h02);          // period = 2F -> 0x02F = 47 : 3579545/(32*47) = 2.38 kHz
            #1000000; ph3 = 1; #4000000; ph3 = 0;
            if (smax > 50000 && smin < -20000 && smax - smin > 100000) $display("ok   sound: samples swing %0d .. %0d (signed, DC removed)", smin, smax);
            else begin $display("FAIL sound: swing %0d .. %0d", smin, smax); fails = fails + 1; end
            sn(8'h9F);                     // silence
            #50000000;
            if (sl === 24'sd0) $display("ok   sound: silent machine = exactly 0"); else begin $display("FAIL sound: silent sample %0d", sl); fails = fails + 1; end
            if (nsmp * 1000 / ($time / 1000000) > 47000 && nsmp * 1000 / ($time / 1000000) < 49000) $display("ok   audio sample pulses: %0d in %0t (48 kHz)", nsmp, $time);
            else begin $display("FAIL audio sample rate: %0d pulses in %0t", nsmp, $time); fails = fails + 1; end
        end
    endtask

    // SIO: answer the transmitted byte with 5Ah
    always @(posedge clk) if (sio.ntx == 1 && !rxd) begin rxd <= 1; #1 sio.push(8'h5A); end

    // eviction markers: the program raises the LED after reading 4200h and lowers it after the refetch of 0200h
    // idx(0200h) = idx(4200h) = 020h; tag(0200h) = 0, tag(4200h) = 1 (a[23:14])
    reg led_q = 0;
    reg ph2 = 0;
    always @(posedge clk) begin
        led_q <= led;
        if (led && !led_q && ph2) begin
            if (dut.mem.ctag[10'h020] === 11'h401) $display("ok   marker 1: line 020h holds 4200h (0200h evicted)");
            else begin $display("FAIL marker 1: ctag[020h] = %h", dut.mem.ctag[10'h020]); fails = fails + 1; end
        end
        if (!led && led_q && ph2) begin
            if (dut.mem.ctag[10'h020] === 11'h400) $display("ok   marker 2: line 020h holds 0200h again (refetched)");
            else begin $display("FAIL marker 2: ctag[020h] = %h", dut.mem.ctag[10'h020]); fails = fails + 1; end
        end
    end
endmodule
