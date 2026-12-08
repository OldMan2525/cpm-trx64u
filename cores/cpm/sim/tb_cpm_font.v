// Bench of the user font (Wyse-60 option): cpm_regs' font registers (0B0-0B3) and text80's second font RAM (rtl/text80-font.patch), driven exactly as the app's loader does it:
// FONT_ADDR = 0, 4096 writes of FONT_DATA, FONT_ADDR = 0, 4096 reads of FONT_DATA compared, then FONT_CTRL b0 = 1. The picture at text80's outputs (fg per pixel, independent capture)
// is compared with the built-in font (rtl/font8x16.hex, read here too) at reset and after FONT_CTRL = 0, and with the test pattern after FONT_CTRL = 1. Accesses are two clocks apart, the
// fastest the cw_* handshake allows. Needs rtl/font8x16.hex in the working directory (sim/run_s4.sh). Prints TB_CPM_FONT PASS.
`timescale 1ns / 1ps
module tb_cpm_font;
    reg clk = 0; always #5 clk = ~clk;
    reg [1:0] ph = 0;
    always @(posedge clk) ph <= ph + 1;
    wire pix_ce = (ph == 2'd0);

    // the register window
    reg we = 0, re = 0; reg [16:0] addr = 0; reg [7:0] wdata = 0; wire [7:0] rdata; wire ack;
    wire fsel, fwe; wire [11:0] faddr; wire [7:0] fdin, fq;
    cpm_regs regs (.clk(clk), .we(we), .re(re), .addr(addr), .wdata(wdata), .rdata(rdata), .ack(ack), .irq(),
        .build(32'd0), .ddr_cal(64'd0), .px_we(), .px_re(), .px_rdata(8'd0),
        .ev_vsync(1'b0), .ev_flip(1'b0), .ev_frame(1'b0), .ev_block(1'b0),
        .font_sel(fsel), .font_we(fwe), .font_addr(faddr), .font_din(fdin), .font_q(fq),
        .status_in(2'b00), .frames(16'd0), .fb_latest(8'd0), .fb_seq(8'd0), .fb_over(16'd0),
        .mb_pend(1'b0), .mb_wr(1'b0), .mb_unit(2'd0), .mb_lba(32'd0), .mb_seq(4'd0),
        .sd_busy(1'b0), .st_reads(32'd0), .st_writes(32'd0), .st_last_cmd(8'd0));

    // text80 with the VRAM port of its own
    reg [11:0] a_addr = 0; reg [7:0] a_din = 0; reg a_we = 0;
    wire hblank, vblank, fg;
    text80 video (.clk(clk), .pix_ce(pix_ce), .a_addr(a_addr), .a_din(a_din), .a_we(a_we), .a_dout(),
        .cursor_pos(11'd2000), .vctrl(4'b0000), .color(2'd0), .kgfx(1'b0),
        .uf_sel(fsel), .uf_we(fwe), .uf_addr(faddr), .uf_din(fdin), .uf_q(fq),
        .r(), .g(), .b(), .hs(), .vs(), .hblank(hblank), .vblank(vblank), .vblank_pulse(), .fg(fg), .hcount(), .vcount());

    // independent capture of the picture (fg per pixel of the last complete frame)
    reg cap [0:640*400-1];
    integer cx = 0, cy = -1; reg hb_d = 1;
    always @(posedge clk) if (pix_ce) begin
        hb_d <= hblank;
        if (vblank) cy = -1;
        if (hb_d && !hblank && !vblank) begin cy = cy + 1; cx = 0; end
        if (!hblank && !vblank) begin
            if (cy >= 0 && cy < 400 && cx < 640) cap[cy * 640 + cx] = fg;
            cx = cx + 1;
        end
    end

    reg [7:0] bfont [0:4095];
    initial $readmemh("rtl/font8x16.hex", bfont);
    function [7:0] pat(input [11:0] a);
        pat = (a[11:4] * 8'd29 + a[3:0] * 8'd53 + 8'd7) ^ {a[3:0], a[7:4]};
    endfunction

    reg [7:0] cells [0:5];
    integer fails = 0, i, k, r, c, bad, nb;
    reg [7:0] q, ex;
    task wr(input [16:0] a, input [7:0] d);
        begin @(posedge clk); #1 addr = a; wdata = d; we = 1; @(posedge clk); #1 we = 0; end
    endtask
    task rd(input [16:0] a);
        begin @(posedge clk); #1 addr = a; re = 1; @(posedge clk); #1 re = 0; q = rdata; end
    endtask
    task put(input [11:0] a, input [7:0] d);
        begin @(posedge clk); #1 a_addr = a; a_din = d; a_we = 1; @(posedge clk); #1 a_we = 0; end
    endtask
    task frames(input integer n);       // n full frames pass (n + 1 vblank edges: the last one leaves a complete frame in cap)
        integer j;
        begin for (j = 0; j <= n; j = j + 1) begin @(posedge vblank); end end
    endtask
    // compare cells 0..5 with the font: usr = 1 the test pattern, 0 the built-in font
    task compare(input usr, input [8*16-1:0] name);
        begin
            bad = 0;
            for (c = 0; c < 6; c = c + 1)
                for (r = 0; r < 16; r = r + 1)
                begin
                    ex = usr ? pat({cells[c], r[3:0]}) : bfont[{cells[c], r[3:0]}];
                    for (k = 0; k < 8; k = k + 1)
                        if (cap[r * 640 + c * 8 + k] !== ex[7 - k]) bad = bad + 1;
                end
            if (bad != 0) begin fails = fails + 1; $display("FAIL %0s: %0d pixels differ", name, bad); end
            else $display("ok   %0s", name);
        end
    endtask
    initial begin
        cells[0] = 8'h41; cells[1] = 8'h67; cells[2] = 8'h7E; cells[3] = 8'h80; cells[4] = 8'hE5; cells[5] = 8'hFF;
        // the pattern must differ from the built-in font in those cells, or the test proves nothing
        nb = 0;
        for (c = 0; c < 6; c = c + 1) for (r = 0; r < 16; r = r + 1) if (pat({cells[c], r[3:0]}) !== bfont[{cells[c], r[3:0]}]) nb = nb + 1;
        if (nb < 60) begin fails = fails + 1; $display("FAIL: test pattern too close to the built-in font (%0d rows differ)", nb); end
        repeat (4) @(posedge clk);
        for (i = 0; i < 6; i = i + 1) begin put(i, cells[i]); put(12'h800 + i, 8'h00); end
        // reset state: FONT_CTRL reads 0, text80 shows the built-in font
        rd(12'h0B0); if (q !== 8'h00 || fsel !== 1'b0) begin fails = fails + 1; $display("FAIL: FONT_CTRL at reset %h sel %b", q, fsel); end
        rd(12'h0B2); if (q !== 8'h00) begin fails = fails + 1; $display("FAIL: FONT_ADDR at reset %h", q); end
        frames(2);
        compare(1'b0, "reset=builtin");
        // the app's load: pointer 0, 4096 writes, pointer 0, 4096 reads
        wr(12'h0B2, 8'h00); wr(12'h0B3, 8'h00);
        for (i = 0; i < 4096; i = i + 1) wr(12'h0B1, pat(i[11:0]));
        rd(12'h0B2); r = q; rd(12'h0B3);
        if ({q[3:0], r[7:0]} !== 12'h000) begin fails = fails + 1; $display("FAIL: pointer after 4096 writes %h%h (wraps to 0)", q, r[7:0]); end
        wr(12'h0B2, 8'h00); wr(12'h0B3, 8'h00);
        bad = 0;
        for (i = 0; i < 4096; i = i + 1) begin rd(12'h0B1); if (q !== pat(i[11:0])) bad = bad + 1; end
        if (bad != 0) begin fails = fails + 1; $display("FAIL: read-back differs in %0d bytes", bad); end else $display("ok   read-back of 4096 bytes");
        // still the built-in font until FONT_SEL is set
        frames(2);
        compare(1'b0, "loaded,sel=0");
        wr(12'h0B0, 8'h01); rd(12'h0B0);
        if (q !== 8'h01 || fsel !== 1'b1) begin fails = fails + 1; $display("FAIL: FONT_CTRL set: %h sel %b", q, fsel); end
        frames(2);
        compare(1'b1, "sel=1");
        // pointer set at a place (char 0x41 row 3 = 0x413), a read returns it and the pointer moves on
        wr(12'h0B2, 8'h13); wr(12'h0B3, 8'h04); rd(12'h0B1);
        if (q !== pat(12'h413)) begin fails = fails + 1; $display("FAIL: read at 413 %h want %h", q, pat(12'h413)); end
        rd(12'h0B1); if (q !== pat(12'h414)) begin fails = fails + 1; $display("FAIL: read at 414 %h", q); end
        rd(12'h0B2); if (q !== 8'h15) begin fails = fails + 1; $display("FAIL: pointer %h want 15", q); end
        wr(12'h0B0, 8'h00);
        frames(2);
        compare(1'b0, "sel=0 again");
        if (fails == 0) $display("TB_CPM_FONT PASS"); else $display("TB_CPM_FONT FAIL (%0d)", fails);
        $finish;
    end
    initial begin #3000000000; $display("TB_CPM_FONT FAIL timeout"); $finish; end
endmodule
