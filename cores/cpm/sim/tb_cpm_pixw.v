// Bench of cpm_pixw (step 5) on text80's real picture: VRAM row 0 holds text (one reverse cell), the picture is captured independently at the text80 outputs (RGB565), and after two
// frames the whole 640 x 400 frame buffer in a model of the host's e_* port is compared with it. latest / seq advance and the buffer ring moves. Needs rtl/font8x16.hex in the working
// directory (sim/run_s4.sh). Prints TB_CPM_PIXW PASS.
`timescale 1ns / 1ps
module tb_cpm_pixw;
    reg clk = 0, ui_clk = 0, rst = 1, ui_rst = 1;
    always #5 clk = ~clk;
    always #2.5 ui_clk = ~ui_clk;
    reg [1:0] ph = 0;
    always @(posedge clk) ph <= ph + 1;
    wire pix_ce = (ph == 2'd0);

    reg [11:0] a_addr = 0; reg [7:0] a_din = 0; reg a_we = 0;
    wire [5:0] r, g, b; wire hblank, vblank;
    text80 video (.uf_sel(1'b0), .uf_we(1'b0), .uf_addr(12'd0), .uf_din(8'd0), .uf_q(), .clk(clk), .pix_ce(pix_ce), .a_addr(a_addr), .a_din(a_din), .a_we(a_we), .a_dout(),
        .cursor_pos(11'd2000), .vctrl(4'b0000), .color(2'd1), .kgfx(1'b1),
        .r(r), .g(g), .b(b), .hs(), .vs(), .hblank(hblank), .vblank(vblank), .vblank_pulse(), .fg(), .hcount(), .vcount());

    wire quiet, frame_tgl; wire [7:0] latest, seq; wire [15:0] overruns;
    wire [26:0] e_addr; wire [2:0] e_cmd; wire e_en; reg e_rdy = 0; wire [127:0] e_wdf_data; wire [15:0] e_wdf_mask; wire e_wdf_wren;
    cpm_pixw dut (.clk(clk), .rst(rst), .pix_ce(pix_ce), .vid_r(r), .vid_g(g), .vid_b(b), .hblank(hblank), .vblank(vblank),
        .quiet(quiet), .frame_tgl(frame_tgl), .latest(latest), .seq(seq), .overruns(overruns),
        .fb_base(32'h01000000), .fb_stride(32'h00100000), .ui_clk(ui_clk), .ui_rst(ui_rst),
        .e_addr(e_addr), .e_cmd(e_cmd), .e_en(e_en), .e_rdy(e_rdy), .e_wdf_data(e_wdf_data), .e_wdf_mask(e_wdf_mask), .e_wdf_wren(e_wdf_wren));

    // host e_* model: random rdy, 128 bit words, address in 16 bit units
    reg [127:0] mem [0:262143];                       // 4 MB from 0x0100_0000 (4 buffers of 1 MB)
    integer ewr = 0, ebad = 0, seed = 7;
    always @(posedge ui_clk) begin
        e_rdy <= ($random(seed) & 3) != 0;
        if (e_en && e_rdy) begin
            if (e_cmd != 3'b000 || !e_wdf_wren || e_wdf_mask != 16'd0 || e_addr < 27'h800000 || e_addr >= 27'hA00000 || e_addr[2:0] != 0) ebad = ebad + 1;
            else begin mem[(e_addr - 27'h800000) >> 3] = e_wdf_data; ewr = ewr + 1; end
        end
    end

    // independent capture of the picture
    reg [15:0] exp [0:640*400-1];
    integer cx = 0, cy = -1; reg hb_d = 1, vb_d = 1;
    always @(posedge clk) if (pix_ce) begin
        hb_d <= hblank; vb_d <= vblank;
        if (vblank) cy = -1;
        if (hb_d && !hblank && !vblank) begin cy = cy + 1; cx = 0; end
        if (!hblank && !vblank) begin
            if (cy >= 0 && cy < 400 && cx < 640) exp[cy * 640 + cx] = {r[5:1], g, b[5:1]};
            cx = cx + 1;
        end
    end

    integer fails = 0, i, n, nz, bufn, w, p;
    reg [127:0] wd; reg [15:0] got;
    task put(input [11:0] a, input [7:0] d);
        begin @(posedge clk); #1 a_addr = a; a_din = d; a_we = 1; @(posedge clk); #1 a_we = 0; end
    endtask
    reg [8*10-1:0] txt = "CP/M Plus!";
    reg [7:0] prev_seq;
    initial begin
        for (i = 0; i < 640*400; i = i + 1) exp[i] = 16'hxxxx;
        repeat (4) @(posedge clk); #1 rst = 0; ui_rst = 0;
        for (i = 0; i < 80; i = i + 1) put(i, 8'h20);
        for (i = 0; i < 10; i = i + 1) put(i, txt[8 * (9 - i) +: 8]);
        put(12'h800 + 3, 8'h01);                       // cell 3 reverse
        for (i = 0; i < 80; i = i + 1) if (i >= 10) put(12'h800 + i, 8'h00);
        wait (seq == 8'd1); prev_seq = seq;
        wait (seq == 8'd2);
        repeat (50) @(posedge clk);
        check_frame;
        $display("seq %0d latest %h overruns %0d e_* writes %0d bad %0d", seq, latest, overruns, ewr, ebad);
        if (!(latest[7] && seq == 8'd2)) begin fails = fails + 1; $display("FAIL: latest/seq"); end
        if (latest[1:0] != 2'd1) begin fails = fails + 1; $display("FAIL: buffer ring did not advance (latest %h)", latest); end
        if (ebad != 0 || overruns != 0) begin fails = fails + 1; $display("FAIL: ebad %0d overruns %0d", ebad, overruns); end
        if (fails == 0) $display("TB_CPM_PIXW PASS"); else $display("TB_CPM_PIXW FAIL (%0d)", fails);
        $finish;
    end
    task check_frame;
        begin
            bufn = latest[1:0]; n = 0; nz = 0;
            for (i = 0; i < 640*400; i = i + 1) begin
                wd = mem[(bufn * 27'h80000) / 8 + (i / 8)];
                got = wd[16 * (i % 8) +: 16];
                if (got !== exp[i]) n = n + 1;
                if (i < 640 * 16 && exp[i] != 16'd0) nz = nz + 1;
            end
            $display("frame compare: %0d of %0d pixels differ; non-black pixels in the first text row: %0d; sample px(1,8)=%h", n, 640*400, nz, exp[8 + 640 * 1]);
            if (n != 0) begin fails = fails + 1; $display("FAIL: pixels"); end
            if (nz < 20) begin fails = fails + 1; $display("FAIL: first row is blank"); end
        end
    endtask
    initial begin #400000000; $display("TB_CPM_PIXW FAIL (timeout)"); $finish; end
endmodule
