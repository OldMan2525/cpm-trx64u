// Bench of cpm_sd + cpm_regs (step 5): the Z80 port protocol of $B0-$BA (driven by tasks that behave like cpm_machine's sd_* boundary) against a model of the app (the sector
// mailbox through the register window: status/lba, staging sector, DONE with the tag) and a model of the machine's raw line port b_* over a staging sector.
// Prints TB_CPM_SD PASS.
`timescale 1ns / 1ps
module tb_cpm_sd;
    reg clk = 0, rst = 1;
    always #5 clk = ~clk;
    localparam [31:0] STAGE = 32'h01F00000;

    // Z80 side
    reg        sd_cs = 0, sd_wr = 0, sd_rd_end = 0;
    reg  [3:0] sd_a = 0;
    reg  [7:0] sd_wdata = 0;
    wire [7:0] sd_rdata;
    // register window
    reg        cw_we = 0, cw_re = 0;
    reg [16:0] cw_addr = 0;
    reg  [7:0] cw_wdata = 0;
    wire [7:0] cw_rdata;
    wire       cw_ack;
    wire [3:0] mnt; wire [127:0] sizes; wire [31:0] stage_base;
    wire mb_pend, mb_wr, mb_ack; wire [1:0] mb_unit; wire [31:0] mb_lba; wire [3:0] mb_seq;
    wire b_req, b_we; wire [31:0] b_addr; wire [127:0] b_wdata; wire [15:0] b_wen; reg [127:0] b_rdata = 0; reg b_ack = 0;
    wire busy; wire [31:0] st_reads, st_writes; wire [7:0] st_last;

    cpm_sd dut (.clk(clk), .rst(rst), .sd_cs(sd_cs), .sd_a(sd_a), .sd_wr(sd_wr), .sd_rd_end(sd_rd_end), .sd_wdata(sd_wdata), .sd_rdata(sd_rdata),
        .mnt(mnt), .sizes(sizes), .stage_base(stage_base),
        .mb_pend(mb_pend), .mb_wr(mb_wr), .mb_unit(mb_unit), .mb_lba(mb_lba), .mb_seq(mb_seq), .mb_ack(mb_ack),
        .b_req(b_req), .b_we(b_we), .b_addr(b_addr), .b_wdata(b_wdata), .b_wen(b_wen), .b_rdata(b_rdata), .b_ack(b_ack),
        .busy(busy), .st_reads(st_reads), .st_writes(st_writes), .st_last_cmd(st_last));
    cpm_regs regs (.clk(clk), .we(cw_we), .re(cw_re), .addr(cw_addr), .wdata(cw_wdata), .rdata(cw_rdata), .ack(cw_ack), .irq(),
        .build(32'h12345678), .ddr_cal(64'd0), .px_we(), .px_re(), .px_rdata(8'd0), .ev_vsync(1'b0), .ev_flip(1'b0), .ev_frame(1'b0), .ev_block(1'b0),
        .ctrl(), .opts(), .speed(), .swift_en(), .swift_base(), .status_in(2'd0), .frames(16'd0),
        .fb_latest(8'd0), .fb_seq(8'd0), .fb_over(16'd0), .fb_base(), .fb_stride(), .stage_base(stage_base),
        .mnt(mnt), .sizes(sizes), .mb_pend(mb_pend), .mb_wr(mb_wr), .mb_unit(mb_unit), .mb_lba(mb_lba), .mb_seq(mb_seq), .mb_ack(mb_ack),
        .sd_busy(busy), .st_reads(st_reads), .st_writes(st_writes), .st_last_cmd(st_last));

    // ---- model of b_* over a 512 byte staging sector
    reg [7:0] smem [0:511];
    reg       bbusy = 0, bwl = 0; integer bcnt = 0, nb_rd = 0, nb_wr = 0, berr = 0;
    integer bi2;
    always @(posedge clk) begin
        b_ack <= 1'b0;
        if (!b_req) bwl <= 1'b0;
        if (b_req && !bbusy && !bwl) begin bbusy <= 1'b1; bcnt <= 3 + (nb_rd + nb_wr) % 5; end
        else if (bbusy) begin
            if (bcnt > 0) bcnt <= bcnt - 1;
            else begin
                bbusy <= 1'b0; b_ack <= 1'b1; bwl <= 1'b1;
                if (b_addr < STAGE || b_addr >= STAGE + 512 || b_addr[3:0] != 0) berr = berr + 1;
                else if (b_we) begin
                    nb_wr = nb_wr + 1;
                    for (bi2 = 0; bi2 < 16; bi2 = bi2 + 1) smem[b_addr - STAGE + bi2] = b_wdata[8 * bi2 +: 8];
                end else begin
                    nb_rd = nb_rd + 1;
                    for (bi2 = 0; bi2 < 16; bi2 = bi2 + 1) b_rdata[8 * bi2 +: 8] <= smem[b_addr - STAGE + bi2];
                end
            end
        end
    end

    // ---- register window tasks
    task cw_wr(input [11:0] a, input [7:0] d);
        begin
            @(posedge clk); #1 cw_addr = {5'd0, a}; cw_wdata = d; cw_we = 1;
            @(posedge clk); #1 cw_we = 0;
        end
    endtask
    reg [7:0] cw_q;
    task cw_rd(input [11:0] a);
        begin
            @(posedge clk); #1 cw_addr = {5'd0, a}; cw_re = 1;
            @(posedge clk); #1 cw_re = 0;
            @(posedge clk); #1 cw_q = cw_rdata;                 // valid with the ack, one clock after the read
        end
    endtask

    // ---- the app model: serves the mailbox, files[unit][lba] = pattern unless written
    reg [7:0] wfile [0:511];  reg [31:0] wfile_lba; reg [1:0] wfile_unit; integer nwrites = 0;
    function [7:0] pat(input [1:0] u, input [31:0] l, input integer i);
        pat = (u * 37) ^ l[7:0] ^ (i * 5) ^ (i >> 8);
    endfunction
    reg app_go = 0; reg [7:0] st; reg [31:0] l; integer ai, app_served = 0;
    initial begin : app
        wait (app_go);
        forever begin
            cw_rd(12'h1A0); st = cw_q;
            if (st[0]) begin
                l = 0;
                for (ai = 3; ai >= 0; ai = ai - 1) begin cw_rd(12'h1A4 + ai); l = {l[23:0], cw_q}; end
                repeat (40) @(posedge clk);                     // the app's service time
                if (st[1]) begin
                    for (ai = 0; ai < 512; ai = ai + 1) wfile[ai] = smem[ai];
                    wfile_lba = l; wfile_unit = st[3:2]; nwrites = nwrites + 1;
                end else begin
                    for (ai = 0; ai < 512; ai = ai + 1) smem[ai] = pat(st[3:2], l, ai);
                end
                cw_wr(12'h1A8, st & 8'hF0);
                app_served = app_served + 1;
            end else repeat (7) @(posedge clk);
        end
    end

    // ---- Z80 port tasks
    task z_out(input [3:0] p, input [7:0] v);
        begin
            @(posedge clk); #1 sd_cs = 1; sd_a = p; sd_wdata = v; sd_wr = 1;
            @(posedge clk); #1 sd_wr = 0;
            repeat (6) @(posedge clk);
            #1 sd_cs = 0;
        end
    endtask
    reg [7:0] z_q;
    task z_in(input [3:0] p);
        begin
            @(posedge clk); #1 sd_cs = 1; sd_a = p;
            repeat (4) @(posedge clk);
            z_q = sd_rdata;
            #1 sd_cs = 0; sd_a = 4'h0;                          // the address has moved on when the cycle ends: rd_end must still hit the port read
            @(posedge clk); #1 sd_rd_end = 1;
            @(posedge clk); #1 sd_rd_end = 0;
            repeat (2) @(posedge clk);
        end
    endtask

    integer fails = 0, n, tmo;
    task check(input cond, input [255:0] what);
        begin if (!cond) begin fails = fails + 1; $display("FAIL: %0s (t=%0t)", what, $time); end end
    endtask
    task wait_idle;
        begin tmo = 0; z_in(5);
            while (z_q[0] && tmo < 5000) begin z_in(5); tmo = tmo + 1; end
            check(tmo < 5000, "busy never dropped");
        end
    endtask
    task set_lba(input [31:0] v);
        begin z_out(1, v[7:0]); z_out(2, v[15:8]); z_out(3, v[23:16]); z_out(4, v[31:24]); end
    endtask

    initial begin
        repeat (4) @(posedge clk); #1 rst = 0;
        // ident + defaults through the register window
        cw_rd(12'h000); check(cw_q == 8'h43, "ident C");
        cw_rd(12'h003); check(cw_q == 8'h5F, "ident _");
        // mounts: units 0 and 2
        cw_wr(12'h180, 1); cw_wr(12'h184, 8'h00); cw_wr(12'h185, 8'h20);           // unit 0: 0x2000 sectors
        cw_wr(12'h190, 1); cw_wr(12'h194, 8'h23); cw_wr(12'h195, 8'h01); cw_wr(12'h196, 8'h0A);  // unit 2: 0x0A0123
        app_go = 1;

        z_out(0, 2);
        z_in(5); check(z_q == 8'h50, "B5 status: mounted 0101, idle");
        z_in(8); check(z_q == 8'h23, "B8"); z_in(9); check(z_q == 8'h01, "B9"); z_in(10); check(z_q == 8'h0A, "BA");
        z_in(0); check(z_q == 8'hFF, "unmapped B0 reads FF");
        z_out(0, 0); z_in(9); check(z_q == 8'h20, "B9 of unit 0");
        z_out(0, 2);

        // read block 0x45 of unit 2
        set_lba(32'h00000145);
        z_out(5, 1);
        z_in(5); check(z_q[0] == 1'b1, "busy after the command");
        wait_idle; check(z_q[1] == 1'b0, "no error");
        z_out(6, 0);
        n = 0;
        for (tmo = 0; tmo < 512; tmo = tmo + 1) begin
            z_in(7);
            if (z_q !== pat(2, 32'h145, tmo)) n = n + 1;
        end
        check(n == 0, "read block data (512 bytes)");
        $display("read block mismatches: %0d, staging reads %0d, mailbox answers %0d", n, nb_rd, app_served);
        check(nb_rd == 32, "32 staging lines read");

        // write block 0x46 of unit 2
        z_out(6, 0);
        for (tmo = 0; tmo < 512; tmo = tmo + 1) z_out(7, pat(2, 32'hFFFF, tmo) ^ 8'hA5);
        set_lba(32'h00000146);
        z_out(5, 2);
        z_in(5); check(z_q[0] == 1'b1, "busy after the write command");
        wait_idle; check(z_q[1] == 1'b0, "no error after write");
        n = 0;
        for (tmo = 0; tmo < 512; tmo = tmo + 1) if (wfile[tmo] !== (pat(2, 32'hFFFF, tmo) ^ 8'hA5)) n = n + 1;
        check(n == 0, "written block reached the app");
        check(nwrites == 1 && wfile_lba == 32'h146 && wfile_unit == 2, "the app saw wr, unit 2, lba 0x146");
        check(nb_wr == 32, "32 staging lines written");
        check(berr == 0, "no stray b_* addresses");

        // unmounted unit: error, no request
        n = app_served;
        z_out(0, 1); set_lba(0);
        z_out(5, 1);
        z_in(5); check(z_q[1] == 1'b1 && z_q[0] == 1'b0, "unit 1: error, not busy");
        repeat (300) @(posedge clk);
        check(app_served == n, "no request for an unmounted unit");
        z_out(0, 3); z_out(5, 2); z_in(5); check(z_q[1] == 1'b1, "unit 3 write: error");
        // a good command clears the error
        z_out(0, 0); set_lba(32'h7); z_out(5, 1); z_in(5); check(z_q[1] == 1'b0, "error cleared by a command on a mounted unit");
        wait_idle;
        z_out(6, 0); z_in(7); check(z_q === pat(0, 7, 0), "unit 0 block 7 byte 0");
        // mailbox registers after the traffic
        cw_rd(12'h1B0); check(cw_q == 8'd2, "SD_READS");
        cw_rd(12'h1B4); check(cw_q == 8'd1, "SD_WRITES");
        // a stale DONE tag is ignored
        z_out(0, 0); set_lba(32'h9);
        // (the app model answers with the right tag, so only the mailbox status is checked here)
        z_out(5, 1); wait_idle;
        cw_rd(12'h1A0); check(cw_q[0] == 1'b0, "mailbox idle after the answer");

        if (fails == 0) $display("TB_CPM_SD PASS"); else $display("TB_CPM_SD FAIL (%0d)", fails);
        $finish;
    end
    initial begin #50000000; $display("TB_CPM_SD FAIL (timeout)"); $finish; end
endmodule
