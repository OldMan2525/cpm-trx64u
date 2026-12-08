// Bench of the whole layer2_cpm (step 7): the contract's ports driven like the host does. cpu_clk 100 MHz, sys_clk 32.5 MHz, ui_clk 75 MHz, mclk 12.288 MHz-ish; DDR2 models on c_* (Z80 RAM)
// and e_* (frame buffers); the m6551 model on the SLOT pins through the pin mapping of host/top.v (A0-A11 / D0-D7 through the transceivers by ADDRDIR/ADDROEn and DATADIR/DATAOEn,
// A12-A15 and R/W tristated by slot_ahi_t, D by slot_d_t; pull-ups on the port). The register window is written through cw_* as the app would.
// Proves: (1) the boot monitor banner reaches VRAM after the app releases the reset hold; (2) a complete frame is written through e_* (pixels set, latest/seq in the window);
// (3) a tiny Z80 program (put in the boot ROM image, run after a reset through CTRL b0) writes bytes to port $04: they come out of the 6551 model's transmitter; a byte injected
// into the model's receiver comes back to the Z80, which echoes it; (4) no bus contention between the FPGA and the card; the audio toggle path delivers samples; the
// Freeze (c64_halt_req) stops the Z80. Prints TB_CPM_TOP PASS.
`timescale 1ns / 1ps
module tb_cpm_top;
`include "top_decl.vh"
    always #5      cpu_clk = ~cpu_clk;
    always #15.385 sys_clk = ~sys_clk;
    always #13.333 ui_clk = ~ui_clk;
    always #40.69  mclk = ~mclk;

    // ---- DDR2 models: Z80 RAM at 0x02000000 on c_*, frame buffers at 0x01000000 on e_*
    cpm_ddr2c #(.BASE(32'h02000000)) ddr (.ui_clk(ui_clk), .c_addr(c_addr), .c_cmd(c_cmd), .c_en(c_en), .c_rdy(c_rdy), .c_wdf_data(c_wdf_data), .c_wdf_mask(c_wdf_mask),
        .c_wdf_wren(c_wdf_wren), .c_rd_data(c_rd_data), .c_rd_valid(c_rd_valid));
    wire [127:0] e_rd_data_unused;
    cpm_ddr2c #(.BASE(32'h01000000), .SEED(7)) fbm (.ui_clk(ui_clk), .c_addr(e_addr), .c_cmd(e_cmd), .c_en(e_en), .c_rdy(e_rdy), .c_wdf_data(e_wdf_data), .c_wdf_mask(e_wdf_mask),
        .c_wdf_wren(e_wdf_wren), .c_rd_data(e_rd_data_unused), .c_rd_valid(e_rd_valid));

    // ---- the expansion port, as host/top.v and the transceivers
    tri1  [7:0]  SLOT_DATA;            // the FPGA's D pins (pad)
    tri1  [7:0]  port_d;               // the cartridge port's D
    tri1  [15:0] port_a;
    tri1         port_rw;
    assign SLOT_DATA = slot_d_t ? 8'bzzzzzzzz : slot_d_o;                          // top.v
    wire [15:0] slot_pad_a = {slot_ahi_t ? 4'bzzzz : slot_a[15:12], slot_a[11:0]};   // (A12-A15 pads)
    assign port_a[15:12] = slot_ahi_t ? 4'bzzzz : slot_a[15:12];
    assign port_a[11:0]  = (!SLOT_ADDROEn && SLOT_ADDRDIR) ? slot_a[11:0] : 12'hzzz;
    assign port_rw       = slot_ahi_t ? 1'bz : slot_rw;
    assign port_d = (!SLOT_DATAOEn && SLOT_DATADIR)  ? SLOT_DATA : 8'bzzzzzzzz;     // FPGA -> port
    assign SLOT_DATA = (!SLOT_DATAOEn && !SLOT_DATADIR) ? port_d : 8'bzzzzzzzz;     // port -> FPGA
    reg  cts_hi = 1'b0;
    wire rts_out, dtr_out, m_drv;
    m6551 card (.phi2(SLOT_PHI2), .io1_n(SLOT_IO1n), .io2_n(SLOT_IO2n), .addr(port_a), .rw(port_rw), .d(port_d), .rst_o(slot_rst_o), .base_sel(2'd0), .card_present(1'b1),
                .wdc(1'b0), .cts_hi(cts_hi), .dcd_in(1'b1), .dsr_in(1'b0), .rts_out(rts_out), .dtr_out(dtr_out), .drv(m_drv));
    integer contention = 0, a_edges = 0;
    always @(dut.a_tgl) a_edges = a_edges + 1;
    always @(posedge sys_clk) begin
        if (!slot_d_t && !SLOT_DATAOEn && !SLOT_DATADIR) contention = contention + 1;     // FPGA drives while the transceiver points at the FPGA
        if (m_drv && !SLOT_DATAOEn && SLOT_DATADIR) contention = contention + 1;         // the card drives while the transceiver points at the card
        if (m_drv && !slot_d_t) contention = contention + 1;
    end

    // ---- the register window, as the app (cpu_clk)
    task wr(input [11:0] a, input [7:0] v);
        begin
            @(posedge cpu_clk); #1; cw_addr = {5'd0, a}; cw_wdata = v; cw_we = 1;
            @(posedge cpu_clk); #1; cw_we = 0;
        end
    endtask
    reg [7:0] rd_v;
    task rdb(input [11:0] a);
        begin
            @(posedge cpu_clk); #1; cw_addr = {5'd0, a}; cw_re = 1;
            @(posedge cpu_clk); #1; cw_re = 0;
            wait (cw_ack); #1 rd_v = cw_rdata;
        end
    endtask

    // ---- VRAM
    integer fails = 0, i;
    function [7:0] vr8(input integer n); vr8 = dut.cpm.video.vram.mem[n]; endfunction
    function rowis(input integer r, input integer n, input [8*80-1:0] s);
        integer c;
        begin rowis = 1; for (c = 0; c < n; c = c + 1) if (vr8(r * 80 + c) !== s[8 * (n - 1 - c) +: 8]) rowis = 0; end
    endfunction
    task check(input [8*60-1:0] name, input cond);
        begin if (!cond) begin $display("FAIL %0s", name); fails = fails + 1; end else $display("ok   %0s", name); end
    endtask

    layer2_cpm dut (
`include "top_conn.vh"
    );

    // ---- Z80 program for the serial check (ROM image from address 0)
    reg [7:0] prog [0:63];
    integer np;
    task emit(input [7:0] b); begin prog[np] = b; np = np + 1; end endtask
    integer t, k, nz, tx0;
    reg [7:0] cnt0;
    initial begin
        // power up: cpu_rst / sys_rst / ui_rst / mclk_rst released after a while (the host's); the window reads CTRL = 1 (held)
        cpu_rst = 1; sys_rst = 1; ui_rst = 1; mclk_rst = 1; usr_access = 32'hC0DE0001; ddr_calib = 1; ddr_cal = 64'h1;
        #200; cpu_rst = 0; sys_rst = 0; ui_rst = 0; mclk_rst = 0;
        #500;
        rdb(12'h0A0); check("CTRL resets to 1 (held)", rd_v == 8'h01);
        rdb(12'h000); check("ident byte 0 = C", rd_v == 8'h43);
        #20000;
        wr(12'h0A9, 8'h02);                               // speed 16.8 MHz keeps the sim short
        wr(12'h0A8, 8'h00);
        wr(12'h0AA, 8'h01); wr(12'h0AB, 8'h00);           // SwiftLink on, $DE00
        wr(12'h0A0, 8'h00);                               // the app releases the reset
        // (1) the banner
        t = 0;
        while (t < 400 && !(rowis(0, 39, "Chameleon CP/M core - boot monitor v0.1") && rowis(3, 10, "RAM test: "))) begin #50000; t = t + 1; end
        check("boot monitor banner in VRAM row 0 and RAM test line (row 3)", t < 400);
        $display("     banner after %0d us", t * 50);
        // (2) a frame through e_*  (+nofb: skipped, for a quick look at the serial part)
        if (!$test$plusargs("nofb")) begin
        t = 0;
        rdb(12'h0C0);
        while (t < 400 && !rd_v[7]) begin #100000; rdb(12'h0C0); t = t + 1; end
        check("window: FB_LATEST valid (a complete frame)", rd_v[7]);
        rdb(12'h0C1); check("window: FRAME_SEQ != 0", rd_v != 8'h00);
        nz = 0;
        for (k = 0; k < 1280 * 16 / 16; k = k + 1) if (fbm.mem[k] != 128'd0) nz = nz + 1;       // first 16 rows of buffer 0 (the banner text rows)
        $display("     e_* model: %0d writes, buffer 0 rows 0-15: %0d non-zero 128 bit words", fbm.writes, nz);
        check("e_* wrote a whole frame (>= 32000 lines)", fbm.writes >= 32000);
        check("frame buffer 0 holds picture data in the text rows", nz > 0);
        rdb(12'h0AC); $display("     FRAMES low byte %0d", rd_v);
        // (4) Freeze: the Z80 stands
        rdb(12'h0A0);
        c64_halt_req = 1; #5000; cnt0 = dut.cpm.tick; i = dut.cpm.cpu.A;
        #200000;
        check("Freeze: c64_halted answers", c64_halted === 1'b1);
        check("Freeze: the Z80 address does not move", dut.cpm.cpu.A == i[15:0]);
        c64_halt_req = 0; #5000;
        check("Freeze released: c64_halted low", c64_halted === 1'b0);
        end
        // (3) serial: reset hold through the window, program into the ROM, release
        wr(12'h0A0, 8'h01);
        #2000;
        rdb(12'h0A4); check("MACHINE.STATUS b0: in reset", rd_v[0]);
        np = 0;
        emit(8'hDB); emit(8'hE8); emit(8'hE6); emit(8'h10); emit(8'h28); emit(8'hFA);    // L0: IN A,(E8h); AND 10h; JR Z,L0   wait for the card (the engine drops TX bytes while it is absent)
        emit(8'h3E); emit(8'h0D); emit(8'hD3); emit(8'h00);                      // LD A,0Dh ; OUT (00),A      Kaypro code 0Dh = 38400
        emit(8'h3E); emit(8'h05); emit(8'hD3); emit(8'h06);                      // WR pointer 5
        emit(8'h3E); emit(8'hEA); emit(8'hD3); emit(8'h06);                      // WR5: DTR, 8 bits, TX on, RTS
        emit(8'h3E); emit(8'h48); emit(8'hD3); emit(8'h04);                      // 'H'
        emit(8'h3E); emit(8'h69); emit(8'hD3); emit(8'h04);                      // 'i'
        emit(8'h3E); emit(8'h21); emit(8'hD3); emit(8'h04);                      // '!'
        emit(8'hDB); emit(8'h06); emit(8'hE6); emit(8'h01); emit(8'h28); emit(8'hFA);    // L: IN A,(6); AND 1; JR Z,L
        emit(8'hDB); emit(8'h04); emit(8'hD3); emit(8'h04); emit(8'h18); emit(8'hF4);    // IN A,(4); OUT (4),A; JR L
        for (k = 0; k < np; k = k + 1) dut.cpm.mem.rom[k] = prog[k];
        tx0 = card.tx_cnt;
        wr(12'h0A0, 8'h00);
        t = 0;
        while (t < 200 && card.tx_cnt < tx0 + 3) begin #20000; t = t + 1; end
        check("6551 TX: 'H' 'i' '!' sent by OUT (04)", card.tx_cnt == tx0 + 3 && card.txlog[tx0 % 4096] == 8'h48 && card.txlog[(tx0 + 1) % 4096] == 8'h69 && card.txlog[(tx0 + 2) % 4096] == 8'h21);
        $display("     3 bytes after %0d us; log %02h %02h %02h", t * 20, card.txlog[tx0 % 4096], card.txlog[(tx0 + 1) % 4096], card.txlog[(tx0 + 2) % 4096]);
        if (0) $display("     card: ctl=%02h cmd=%02h tdr_full=%b tdre=%b tx_cnt=%0d wr_cnt=%0d rd_cnt=%0d rst_cnt=%0d cts_hi=%b rst_o=%b", card.ctl, card.cmd, card.tdr_full, card.tdre, card.tx_cnt, card.wr_cnt, card.rd_cnt, card.rst_cnt, cts_hi, slot_rst_o);
        check("DTR and RTS follow WR5 at the card", dtr_out && rts_out);
        card.inject(8'h5A);
        t = 0;
        while (t < 200 && card.tx_cnt < tx0 + 4) begin #20000; t = t + 1; end
        check("6551 RX -> Z80 -> TX echo 5Ah", card.tx_cnt == tx0 + 4 && card.txlog[(tx0 + 3) % 4096] == 8'h5A);
        check("no bus contention between the FPGA and the card", contention == 0);
        check("no TX byte lost at the card", card.tx_lost == 0);
        check("audio: the 48 kHz toggle reached mclk (samples), no X", a_edges > 100 && ^{audio_l, audio_r} !== 1'bx);
        check("expansion port outputs known (no X)", ^{slot_a, slot_rw, slot_d_o, SLOT_PHI2, SLOT_IO1n} !== 1'bx);
        if (fails == 0) $display("TB_CPM_TOP PASS"); else $display("TB_CPM_TOP FAIL (%0d)", fails);
        $display("sim time %0t", $time);
        $finish;
    end
    initial begin #400000000; $display("TB_CPM_TOP FAIL (timeout)"); $finish; end
endmodule
