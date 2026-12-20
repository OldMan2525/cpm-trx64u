// Bench of cpm_regs (step 5): ident, caps, reset values, the settings word, mount registers, frame buffer registers, mailbox status / DONE tag, page 6 forwarding, IRQ.
// Prints TB_CPM_REGS PASS.
`timescale 1ns / 1ps
module tb_cpm_regs;
    reg clk = 0; always #5 clk = ~clk;
    reg we = 0, re = 0; reg [16:0] addr = 0; reg [7:0] wdata = 0; wire [7:0] rdata; wire ack, irq;
    wire px_we, px_re; reg [7:0] px_rdata = 8'h5A;
    wire [7:0] ctrl, opts; wire [1:0] speed, swift_base; wire swift_en;
    wire [31:0] fb_base, fb_stride, stage_base; wire [3:0] mnt; wire [127:0] sizes; wire mb_ack;
    reg mb_pend = 0, mb_wr = 0; reg [1:0] mb_unit = 0; reg [31:0] mb_lba = 0; reg [3:0] mb_seq = 0;
    reg ev_block = 0;
    wire [55:0] rtc; wire rtc_set; integer npulse = 0;
    always @(posedge clk) if (rtc_set) npulse = npulse + 1;
    cpm_regs dut (.clk(clk), .we(we), .re(re), .addr(addr), .wdata(wdata), .rdata(rdata), .ack(ack), .irq(irq),
        .build(32'hCAFE0042), .ddr_cal(64'h1122334455667788), .px_we(px_we), .px_re(px_re), .px_rdata(px_rdata),
        .ev_vsync(1'b0), .ev_flip(1'b0), .ev_frame(1'b0), .ev_block(ev_block),
        .ctrl(ctrl), .opts(opts), .speed(speed), .swift_en(swift_en), .swift_base(swift_base), .status_in(2'b01), .frames(16'hBEEF), .rtc(rtc), .rtc_set(rtc_set),
        .fb_latest(8'h82), .fb_seq(8'h07), .fb_over(16'h0102), .fb_base(fb_base), .fb_stride(fb_stride), .stage_base(stage_base),
        .mnt(mnt), .sizes(sizes), .mb_pend(mb_pend), .mb_wr(mb_wr), .mb_unit(mb_unit), .mb_lba(mb_lba), .mb_seq(mb_seq), .mb_ack(mb_ack),
        .sd_busy(1'b1), .st_reads(32'd11), .st_writes(32'd22), .st_last_cmd(8'd2), .v60(v60));
    wire v60;
    integer fails = 0;
    reg [7:0] q; reg ackd;
    task wr(input [16:0] a, input [7:0] d);
        begin @(posedge clk); #1 addr = a; wdata = d; we = 1; @(posedge clk); #1 we = 0; end
    endtask
    task rd(input [16:0] a);
        begin @(posedge clk); #1 addr = a; re = 1; @(posedge clk); #1 re = 0; ackd = ack; q = rdata; end
    endtask
    task chk(input [16:0] a, input [7:0] exp, input [127:0] name);
        begin rd(a); if (q !== exp || !ackd) begin fails = fails + 1; $display("FAIL %0s @%h: got %h (ack %b) want %h", name, a, q, ackd, exp); end end
    endtask
    reg ap;
    initial begin
        repeat (3) @(posedge clk);
        chk(0, 8'h43, "id0"); chk(1, 8'h50, "id1"); chk(2, 8'h4D, "id2"); chk(3, 8'h5F, "id3");
        chk(4, 8'hC0, "caps"); chk(5, 8'h02, "caps2"); chk(6, 8'h02, "contract");
        chk(8, 8'h42, "build0"); chk(11, 8'hCA, "build3"); chk(12, 8'h01, "features");
        chk(12'h020, 8'h88, "ddr_cal0"); chk(12'h027, 8'h11, "ddr_cal7");
        // reset values
        chk(12'h0A0, 8'h01, "ctrl reset hold"); chk(12'h0A8, 8'h00, "opts"); chk(12'h0A9, 8'h00, "speed");
        chk(12'h0AA, 8'h01, "swift_en"); chk(12'h0AB, 8'h00, "swift_base");
        chk(12'h0A4, 8'h09, "status: busy, no mount, in reset");
        chk(12'h0AC, 8'hEF, "frames");
        chk(12'h0C4, 8'h00, "fb_base0"); chk(12'h0C7, 8'h01, "fb_base3"); chk(12'h0CA, 8'h10, "stride2"); chk(12'h0D7, 8'h01, "stage3"); chk(12'h0D6, 8'hF0, "stage2");
        chk(12'h0C0, 8'h82, "fb_latest"); chk(12'h0C1, 8'h07, "frame_seq"); chk(12'h0C2, 8'h02, "overruns0");
        // settings word: opts 0x8E, speed 2, swift off, base 2
        wr(12'h0A8, 8'h8E); wr(12'h0A9, 8'h02); wr(12'h0AA, 8'h00); wr(12'h0AB, 8'h02); wr(12'h0A0, 8'h00);
        chk(12'h0A8, 8'h8E, "opts rb"); chk(12'h0A9, 8'h02, "speed rb"); chk(12'h0AA, 8'h00, "swift_en rb"); chk(12'h0AB, 8'h02, "swift_base rb");
        @(posedge clk); #1;
        if (opts !== 8'h8E || speed !== 2'd2 || swift_en !== 1'b0 || swift_base !== 2'd2 || ctrl !== 8'h00) begin fails = fails + 1; $display("FAIL: settings outputs"); end
        wr(12'h0A9, 8'hFF); chk(12'h0A9, 8'h03, "speed masks to 2 bits");
        // RTC shadow 0E0-0E6 (BCD), commit 0E7
        chk(12'h0E0, 8'h00, "rtc sec reset"); chk(12'h0E7, 8'h00, "rtc commit reads 0");
        wr(12'h0E0, 8'h59); wr(12'h0E1, 8'h58); wr(12'h0E2, 8'h23); wr(12'h0E3, 8'h31); wr(12'h0E4, 8'h12); wr(12'h0E5, 8'h99); wr(12'h0E6, 8'h06);
        chk(12'h0E0, 8'h59, "rtc sec"); chk(12'h0E1, 8'h58, "rtc min"); chk(12'h0E2, 8'h23, "rtc hour"); chk(12'h0E3, 8'h31, "rtc day");
        chk(12'h0E4, 8'h12, "rtc month"); chk(12'h0E5, 8'h99, "rtc year"); chk(12'h0E6, 8'h06, "rtc wday");
        if (rtc !== 56'h06_99_12_31_23_58_59 || npulse != 0) begin fails = fails + 1; $display("FAIL: rtc bus %h pulses %0d before commit", rtc, npulse); end
        wr(12'h0E7, 8'h5A); repeat (3) @(posedge clk);
        if (npulse != 1) begin fails = fails + 1; $display("FAIL: commit pulses %0d", npulse); end
        chk(12'h0E7, 8'h00, "rtc commit still reads 0"); chk(12'h0E8, 8'h00, "0E8 unused");
        if (npulse != 1) begin fails = fails + 1; $display("FAIL: extra commit pulses %0d", npulse); end
        // mount registers, 0x180 + 8 u
        wr(12'h188, 1); wr(12'h18C, 8'h78); wr(12'h18D, 8'h56); wr(12'h18E, 8'h34); wr(12'h18F, 8'h12);
        wr(12'h198, 1); wr(12'h19C, 8'hFF);
        chk(12'h188, 8'h01, "mount1"); chk(12'h18C, 8'h78, "size1 b0"); chk(12'h18F, 8'h12, "size1 b3"); chk(12'h180, 8'h00, "mount0 empty"); chk(12'h190, 8'h00, "mount2");
        chk(12'h198, 8'h01, "mount3"); chk(12'h19C, 8'hFF, "size3");
        if (mnt !== 4'b1010 || sizes[63:32] !== 32'h12345678) begin fails = fails + 1; $display("FAIL: mnt %b sizes %h", mnt, sizes[63:32]); end
        chk(12'h0A4, 8'h0D, "status with a mount");
        wr(12'h188, 0); chk(12'h188, 8'h00, "unmount1");
        // frame buffer regs
        wr(12'h0C4, 8'h00); wr(12'h0C5, 8'h00); wr(12'h0C6, 8'h00); wr(12'h0C7, 8'h03);
        chk(12'h0C7, 8'h03, "fb_base3 rb");
        if (fb_base !== 32'h03000000 || stage_base !== 32'h01F00000) begin fails = fails + 1; $display("FAIL: fb_base %h", fb_base); end
        // mailbox
        mb_pend = 1; mb_wr = 1; mb_unit = 2'd2; mb_lba = 32'hA1B2C3D4; mb_seq = 4'h9;
        chk(12'h1A0, 8'h9B, "mbox status"); chk(12'h1A4, 8'hD4, "lba0"); chk(12'h1A7, 8'hA1, "lba3");
        ap = 0;
        @(posedge clk); #1 addr = 12'h1A8; wdata = 8'h80; we = 1; @(posedge clk); #1 we = 0; if (mb_ack) ap = 1;      // wrong tag
        @(posedge clk); #1; if (mb_ack) ap = 1;
        if (ap) begin fails = fails + 1; $display("FAIL: DONE with the wrong tag acknowledged"); end
        @(posedge clk); #1 addr = 12'h1A8; wdata = 8'h90; we = 1; @(posedge clk); #1 we = 0;
        if (!mb_ack) begin fails = fails + 1; $display("FAIL: DONE with the right tag not acknowledged"); end
        @(posedge clk); #1; if (mb_ack) begin fails = fails + 1; $display("FAIL: ack longer than a clock"); end
        chk(12'h1B0, 8'd11, "reads"); chk(12'h1B4, 8'd22, "writes"); chk(12'h1B8, 8'd2, "lastcmd");
        // page 6 forwarding and the window bit
        @(posedge clk); #1 addr = 17'h06123; we = 1; @(posedge clk); #1 we = 0;
        rd(17'h06123); if (q !== 8'h5A) begin fails = fails + 1; $display("FAIL: page 6 read %h", q); end
        @(posedge clk); #1 addr = 17'h06010; we = 1; #1 if (!px_we) begin fails = fails + 1; $display("FAIL px_we"); end
        @(posedge clk); #1 we = 0;
        chk(17'h10000, 8'h00, "other window reads 0"); chk(12'h7FF, 8'h00, "unmapped reads 0");
        // irq
        wr(12'h010, 8'h10); ev_block = 1; @(posedge clk); #1 ev_block = 0; @(posedge clk); #1;
        if (!irq) begin fails = fails + 1; $display("FAIL: irq"); end
        wr(12'h014, 8'h10); @(posedge clk); #1; if (irq) begin fails = fails + 1; $display("FAIL: irq not cleared"); end
        // VSTD (0B4): reset 1 (60 Hz raster), write 0 -> 50 Hz, back to 1
        chk(12'h0B4, 8'h01, "VSTD reset"); if (!v60) begin fails = fails + 1; $display("FAIL: v60 reset"); end
        wr(12'h0B4, 8'h00); chk(12'h0B4, 8'h00, "VSTD 0"); if (v60) begin fails = fails + 1; $display("FAIL: v60 0"); end
        wr(12'h0B4, 8'hFF); chk(12'h0B4, 8'h01, "VSTD 1"); if (!v60) begin fails = fails + 1; $display("FAIL: v60 1"); end
        if (fails == 0) $display("TB_CPM_REGS PASS"); else $display("TB_CPM_REGS FAIL (%0d)", fails);
        $finish;
    end
endmodule
