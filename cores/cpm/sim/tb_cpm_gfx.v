// Bench of the graphics and the mouse of cpm_machine (step S9): the GDC is driven by the Z80 through its ports $D0-$D7 (a hand assembled interpreter, sim/mkgfx.py, replays a drawing scene
// whose result the upstream reference model tools/gdcmodel.py computed), the planes are checked in the DDR2 model (bank 255 of upstream = 128 KB at 0x0300_0000 here, word w at byte 2 w),
// the read-back path (RDAT, CURD), the palette and layer ports, the Z80 word port $D8-$DB, and then the mixed RGB of whole frames in four layer modes against the formula of
// docs/GDC7220.md (pixel by pixel; the gfx pixel from the model's memory and the palette, the text pixel from text80). The mouse: host counters written through cpm_regs (1C0-1C2) reach
// the ports $DC-$DF (two batches, the second saturating at +2047). cpm_sd's side of the port b_* is exercised by a concurrent reader (arbiter). Inputs are driven #1 after clock edges.
// Run with sim/run_gfx.sh (vectors in sim/gfx_*.hex are committed; mkgfx.py regenerates them from the upstream model).
`timescale 1ns / 1ps
module tb_cpm_gfx;
    reg clk = 0, ui_clk = 0;
    always #5 clk = ~clk;                    // 100 MHz
    always #6.667 ui_clk = ~ui_clk;          // 75 MHz
    reg rst = 1, ui_rst = 1;
    reg [1:0] speed = 2'd2;                  // 16.8 MHz
    reg [7:0] opts = 8'h00;

    wire [26:0] c_addr; wire [2:0] c_cmd; wire c_en, c_rdy, c_wdf_wren, c_rd_valid;
    wire [127:0] c_wdf_data, c_rd_data; wire [15:0] c_wdf_mask;
    cpm_ddr2c #(.WORDS(2097152)) ddr (.ui_clk(ui_clk), .c_addr(c_addr), .c_cmd(c_cmd), .c_en(c_en), .c_rdy(c_rdy), .c_wdf_data(c_wdf_data), .c_wdf_mask(c_wdf_mask),
                   .c_wdf_wren(c_wdf_wren), .c_rd_data(c_rd_data), .c_rd_valid(c_rd_valid));

    // the disk side of port b_*: a reader of a pattern line (the arbiter's other client)
    reg sb_req = 0; wire sb_ack; wire [127:0] sb_rdata;
    reg [31:0] sb_addr = 32'h02100000;
    // the register block (mouse counters only)
    reg [16:0] cw_addr = 0; reg [7:0] cw_wdata = 0; reg cw_we = 0;
    wire ms_strobe; wire [8:0] ms_dx, ms_dy; wire [2:0] ms_btn;
    cpm_regs regs (.clk(clk), .we(cw_we), .re(1'b0), .addr(cw_addr), .wdata(cw_wdata), .rdata(), .ack(), .irq(), .build(32'd0), .ddr_cal(64'd0), .px_we(), .px_re(), .px_rdata(8'd0),
        .ev_vsync(1'b0), .ev_flip(1'b0), .ev_frame(1'b0), .ev_block(1'b0), .ctrl(), .opts(), .speed(), .swift_en(), .swift_base(), .status_in(2'd0), .frames(16'd0),
        .fb_latest(8'd0), .fb_seq(8'd0), .fb_over(16'd0), .fb_base(), .fb_stride(), .stage_base(), .mnt(), .sizes(), .mb_pend(1'b0), .mb_wr(1'b0), .mb_unit(2'd0), .mb_lba(32'd0),
        .mb_seq(4'd0), .mb_ack(), .sd_busy(1'b0), .st_reads(32'd0), .st_writes(32'd0), .st_last_cmd(8'd0),
        .ms_strobe(ms_strobe), .ms_dx(ms_dx), .ms_dy(ms_dy), .ms_btn(ms_btn));

    wire pix_ce, audio_smp, led; wire signed [23:0] audio_l, audio_r;
    wire [5:0] vr, vg, vb; wire vhs, vvs, vhb, vvb, vvp, vfg; wire [9:0] vx; wire [8:0] vy;
    wire sio_tx_wr, sio_rx_rd, sio_dtr, sio_rts, sio_rst; wire [7:0] sio_tx_data; wire [3:0] sio_baud;
    cpm_machine dut (.font_sel(1'b0), .font_we(1'b0), .font_addr(12'd0), .font_din(8'd0), .font_q(), .clk(clk), .rst(rst), .speed(speed), .hold(1'b0), .opts(opts), .c64_keys(64'd0), .c64_joy1(5'd0), .c64_joy2(5'd0),
        .ms_strobe(ms_strobe), .ms_dx(ms_dx), .ms_dy(ms_dy), .ms_btn(ms_btn),
        .ui_clk(ui_clk), .ui_rst(ui_rst), .c_addr(c_addr), .c_cmd(c_cmd), .c_en(c_en), .c_rdy(c_rdy), .c_wdf_data(c_wdf_data), .c_wdf_mask(c_wdf_mask),
        .c_wdf_wren(c_wdf_wren), .c_rd_data(c_rd_data), .c_rd_valid(c_rd_valid),
        .b_req(sb_req), .b_we(1'b0), .b_addr(sb_addr), .b_wdata(128'd0), .b_wen(16'd0), .b_rdata(sb_rdata), .b_ack(sb_ack),
        .sio_tx_wr(sio_tx_wr), .sio_tx_data(sio_tx_data), .sio_rx_rd(sio_rx_rd), .sio_dtr(sio_dtr), .sio_rts(sio_rts), .sio_baud(sio_baud), .sio_rst(sio_rst),
        .sio_tx_room(1'b1), .sio_rx_data(8'd0), .sio_rx_avail(1'b0), .sio_tx_empty_all(1'b1), .sio_dcd(1'b0), .sio_dsr(1'b0), .sio_cts(1'b0), .sio_present(1'b0),
        .sd_cs(), .sd_a(), .sd_wr(), .sd_rd_end(), .sd_wdata(), .sd_rdata(8'd0),
        .pix_ce(pix_ce), .vid_r(vr), .vid_g(vg), .vid_b(vb), .vid_hs(vhs), .vid_vs(vvs), .vid_hblank(vhb), .vid_vblank(vvb), .vid_vpulse(vvp), .vid_fg(vfg),
        .vid_x(vx), .vid_y(vy), .audio_smp(audio_smp), .audio_l(audio_l), .audio_r(audio_r), .led(led));

    integer fails = 0;
    task fail(input [8*120-1:0] msg); begin $display("FAIL %0s", msg); fails = fails + 1; end endtask
    task okm(input [8*120-1:0] msg); begin $display("ok   %0s", msg); end endtask

    function [7:0] rdb(input [31:0] a);          // byte of the DDR2 model (a = byte address)
        rdb = ddr.mem[(a - 32'h02000000) >> 4][8 * a[3:0] +: 8];
    endfunction
    task poke(input [31:0] a, input [7:0] v);
        reg [127:0] w;
        begin w = ddr.mem[(a - 32'h02000000) >> 4]; w[8 * a[3:0] +: 8] = v; ddr.mem[(a - 32'h02000000) >> 4] = w; end
    endtask
    task cww(input [16:0] a, input [7:0] d);
        begin @(posedge clk); #1 cw_addr = a; cw_wdata = d; cw_we = 1; @(posedge clk); #1 cw_we = 0; end
    endtask
    task mpair(input [7:0] dx, input [7:0] dy); begin cww(17'h1C0, dx); cww(17'h1C1, dy); end endtask

    // ---- vectors
    reg [7:0]  prog [0:255];
    reg [7:0]  tab  [0:2047];
    reg [7:0]  stub [0:15];
    reg [7:0]  res  [0:255];
    reg [15:0] expw [0:65535];
    integer k, tt;

    // ---- concurrent reader of port b_* (cpm_sd's role): a pattern line, checked every time
    integer sd_ok = 0, sd_bad = 0;
    reg sd_run = 0;
    initial begin
        wait (sd_run);
        forever begin
            #(2500 + ($random & 1023));
            @(posedge clk); #1 sb_req = 1;
            while (!sb_ack) @(posedge clk);
            if (sb_rdata === 128'hF0E1D2C3B4A59687_78695A4B3C2D1E0F) sd_ok = sd_ok + 1; else sd_bad = sd_bad + 1;
            #1 sb_req = 0;
        end
    end

    // ---- DDR2 job statistics of the graphics (b_* jobs of cpm_gfx_mem): count and latency
    integer gj = 0, gjt = 0, glat = 0, gmax = 0;
    reg g_req_q = 0;
    always @(posedge clk) begin
        g_req_q <= dut.gmem.g_req;
        if (dut.gmem.g_req && !g_req_q) glat = 0;
        if (dut.gmem.g_req) glat = glat + 1;
        if (dut.gmem.g_ack) begin gj = gj + 1; gjt = gjt + glat; if (glat > gmax) gmax = glat; end
    end

    // ---- frame check
    function [11:0] palc(input [3:0] i);
        case (i)
            4'd0: palc = 12'h000; 4'd1: palc = 12'hA00; 4'd2: palc = 12'h0A0; 4'd3: palc = 12'h00A; 4'd4: palc = 12'h0AA; 4'd5: palc = 12'hF31;
            4'd6: palc = 12'hA0A; 4'd7: palc = 12'hAAA; 4'd8: palc = 12'h555; 4'd9: palc = 12'h123; 4'd10: palc = 12'h5F5; 4'd11: palc = 12'h55F;
            4'd12: palc = 12'h5FF; 4'd13: palc = 12'hFF5; 4'd14: palc = 12'hF5F; default: palc = 12'hFFF;
        endcase
    endfunction
    function [3:0] expidx(input integer x, input integer y);
        integer e, p; reg [3:0] r;
        begin
            e = y * 40 + (x >> 4); r = 0;
            for (p = 0; p < 4; p = p + 1) r[p] = expw[4 * e + p][x & 15];
            expidx = r;
        end
    endfunction
    reg chk = 0;
    integer nchk = 0, nbad = 0, n_fg = 0, n_gfx = 0, n_ovl = 0, nbadg = 0;
    reg [3:0] ei; reg [11:0] ec; reg [5:0] er, eg, eb, xr, xg, xb; reg in_a, gon, ton, twins;
    integer px, py;
    always @(posedge clk) if (chk && pix_ce) begin
        px = vx - 1; py = vy;
        in_a = (vx >= 1 && vx <= 640 && vy < 400);
        ei = (in_a && dut.g_lctl[0] && dut.gdc_de) ? expidx(px, py) : 4'd0;      // layer off: the fetch answers zero words (no DDR2 job)
        ec = palc(ei);
        er = in_a ? {ec[11:8], ec[11:10]} : 6'd0; eg = in_a ? {ec[7:4], ec[7:6]} : 6'd0; eb = in_a ? {ec[3:0], ec[3:2]} : 6'd0;
        // a switch-off at the frame boundary leaves line 0's buffer from the last fetch with the layer on (fetched at line 448, before the switch): not shown, so not compared
        if (!(py == 0 && !(dut.g_lctl[0] && dut.gdc_de)) && (dut.g_act !== in_a || dut.g_idx !== ei || dut.g_r !== er || dut.g_g !== eg || dut.g_b !== eb)) begin
            nbadg = nbadg + 1;
            if (nbadg < 6) $display("  gfx pixel mismatch at x %0d y %0d: act %b idx %h rgb %h/%h/%h expected %b %h %h/%h/%h", px, py, dut.g_act, dut.g_idx, dut.g_r, dut.g_g, dut.g_b, in_a, ei, er, eg, eb);
        end
        // docs/GDC7220.md layer control: b0 graphics on, b1 text on, b2 text background transparent, b3 graphics over text (colour 0 transparent)
        gon = dut.g_lctl[0] && dut.gdc_de && dut.g_act;
        twins = dut.g_lctl[1] && (dut.vid_fg || (!dut.g_lctl[2] && dut.g_act)) && !(dut.g_lctl[3] && gon && dut.g_idx != 4'd0);
        xr = twins ? dut.txt_r : gon ? dut.g_r : 6'd0; xg = twins ? dut.txt_g : gon ? dut.g_g : 6'd0; xb = twins ? dut.txt_b : gon ? dut.g_b : 6'd0;
        nchk = nchk + 1;
        if (vr !== xr || vg !== xg || vb !== xb) begin
            nbad = nbad + 1;
            if (nbad < 6) $display("  mix mismatch at hc %0d vc %0d: %h/%h/%h expected %h/%h/%h", vx, vy, vr, vg, vb, xr, xg, xb);
        end
        if (dut.vid_fg && in_a) n_fg = n_fg + 1;
        if (gon && dut.g_idx != 0) n_gfx = n_gfx + 1;
        if (dut.vid_fg && gon && dut.g_idx != 0) n_ovl = n_ovl + 1;
    end

    task frame(input [3:0] mode);
        integer j0, j1;
        begin
            @(posedge vvp); dut.g_lctl = mode; chk = 1; nchk = 0; nbad = 0; nbadg = 0; n_fg = 0; n_gfx = 0; n_ovl = 0; j0 = gj;
            @(posedge vvp); chk = 0; j1 = gj;
            $display("frame, layer control %b: %0d pixels checked, %0d mix errors, %0d gfx errors; text pixels %0d, gfx pixels (idx != 0) %0d, both %0d; graphics DDR2 jobs %0d",
                     mode, nchk, nbad, nbadg, n_fg, n_gfx, n_ovl, j1 - j0);
            if (nchk < 300000 || nbad != 0 || nbadg != 0) fail("frame mix");
            else okm("frame mix and gfx pixels");
        end
    endtask

    integer w, errs, nplanes;
    reg [15:0] got;
    reg [31:0] pa;
    initial begin
        for (k = 0; k < 2048; k = k + 1) tab[k] = 8'd0;
        for (k = 0; k < 256; k = k + 1) begin prog[k] = 8'd0; res[k] = 8'd0; end
        $readmemh("sim/gfx_prog.hex", prog, 0, 255);
        $readmemh("sim/gfx_tab.hex", tab, 0, 2047);
        $readmemh("sim/gfx_stub.hex", stub, 0, 6);
        $readmemh("sim/gfx_res.hex", res, 0, 255);
        for (k = 0; k < 65536; k = k + 1) expw[k] = 16'd0;
        $readmemh("sim/gfx_expect.hex", expw);
        #100;
        for (k = 0; k < 7; k = k + 1) dut.mem.rom[k] = stub[k];
        for (k = 0; k < 256; k = k + 1) poke(32'h0200D000 + k, prog[k]);
        for (k = 0; k < 2048; k = k + 1) poke(32'h0200D400 + k, tab[k]);
        ddr.mem[(32'h02100000 - 32'h02000000) >> 4] = 128'hF0E1D2C3B4A59687_78695A4B3C2D1E0F;
        for (k = 0; k < 1024; k = k + 1) dut.mem.ctag[k] = 11'd0;
        // mouse batch A through the register block (host counters: dx right, dy DOWN positive; the core's y is UP positive):
        //   (5,-3) -> x 5, up +3;  BTN = left + middle;  (7,+2) -> x 7, up -2;  (-16,+10) -> x -16, up -10:  sums x -4 (FCh, 12 bit FFCh), y -9 (F7h, FF7h): $DC 85h, $DD FCh, $DE F7h, $DF FFh
        mpair(8'd5, 8'hFD); cww(17'h1C2, 8'd5); mpair(8'd7, 8'd2); mpair(8'hF0, 8'd10);
        ui_rst = 0; #100; @(posedge clk); #1 rst = 0;
        sd_run = 1;
        // the program reads ports DC-DF twice, writes the marker $F0, then draws; the bench injects batch B (20 pairs of +127 / up +127) after the marker
        tt = 0; while (!led && tt < 4000) begin #1000; tt = tt + 1; end
        if (!led) fail("program never reached the marker"); else okm("marker reached (mouse batch A read)");
        for (k = 0; k < 20; k = k + 1) mpair(8'd127, 8'h81);
        tt = 0; while (rdb(32'h0200C0FF) !== 8'hA5 && tt < 40000) begin #1000; tt = tt + 1; end     // 1 us steps
        if (rdb(32'h0200C0FF) !== 8'hA5) begin fail("program did not finish"); $display("   C0FF = %02h after %0d us", rdb(32'h0200C0FF), tt); end
        else $display("program finished after %0d us of machine time (graphics DDR2 jobs %0d, mean latency %0d clk, max %0d; disk-side reads ok %0d bad %0d)", tt, gj, gjt / (gj ? gj : 1), gmax, sd_ok, sd_bad);
        // results stored by the Z80
        errs = 0;
        for (k = 0; k < 40; k = k + 1) if (rdb(32'h0200C100 + k) !== res[k]) begin
            errs = errs + 1; $display("  result byte %0d: got %02h expected %02h", k, rdb(32'h0200C100 + k), res[k]);
        end
        if (errs) fail("read-backs (RDAT, CURD, palette, layer, mouse ports)"); else okm("40 bytes read back by the Z80 as expected (RDAT, CURD, palette index/read, $D2-$D7, mouse $DC-$DF twice)");
        // the planes in the DDR2: 65536 words at 0x0300_0000
        errs = 0;
        for (w = 0; w < 65536; w = w + 1) begin
            pa = 32'h03000000 + 2 * w;
            got = {rdb(pa + 1), rdb(pa)};
            if (got !== expw[w]) begin errs = errs + 1; if (errs < 8) $display("  plane word %0d (EAD %0d plane %0d): got %04h expected %04h", w, w >> 2, w & 3, got, expw[w]); end
        end
        if (errs) begin $display("  %0d plane words differ", errs); fail("plane memory"); end else okm("all 65536 plane words in the DDR2 equal the reference model (incl. the word port $D8-$DB)");
        // palette inside gfx_video
        errs = 0;
        for (k = 0; k < 16; k = k + 1) if (dut.gfx.pal[k] !== palc(k)) begin errs = errs + 1; $display("  palette %0d = %03h expected %03h", k, dut.gfx.pal[k], palc(k)); end
        if (errs) fail("palette"); else okm("palette: 16 entries (defaults + two written through $D4/$D5)");
        if (ddr.oob != 0) begin fail("DDR2 access outside the model"); $display("   oob %0d", ddr.oob); end else okm("no DDR2 access outside the 32 MB model");
        // frames
        frame(4'b0111);       // graphics + text, text background transparent
        frame(4'b1011);       // text opaque over graphics, but graphics (colour != 0) over text
        frame(4'b0001);       // graphics only
        frame(4'b0110);       // text only (graphics off: no DDR2 fetch)
        $display("graphics-off frame cost no graphics jobs: see the count above (4th frame)");
        // mouse after: batch B read by the program (saturation) is in the results; one more read now
        if (sd_bad != 0 || sd_ok == 0) fail("disk-side reader (arbiter)"); else begin $display("ok   arbiter: %0d disk-side reads of port b_* during the run, all with the right data", sd_ok); end
        if (fails == 0) $display("TB_CPM_GFX PASS"); else $display("TB_CPM_GFX FAIL (%0d)", fails);
        $display("sim time %0t", $time);
        $finish;
    end
endmodule
