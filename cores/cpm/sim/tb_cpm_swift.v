// tb_cpm_swift.v : bench for cpm_swift + cpm_swift_cdc + m6551.
// Machine side at 100 MHz through the CDC, engine at 32.5 MHz (period 30.77 ns). Prints TB_CPM_SWIFT PASS.
`timescale 1ns/1ps

module swift_harness #(parameter WDC = 0, parameter FULL = 1, parameter NAME = 0) (
    input  wire sys_clk,
    input  wire cpu_clk,
    output reg  done = 1'b0,
    output reg [31:0] errors
);
    initial errors = 32'd0;
    // ---- machine side regs (cpu_clk) ----
    reg        cpu_rst = 1'b1, sys_rst = 1'b1;
    reg        c_en = 1'b0;
    reg  [1:0] c_base_sel = 2'd0;
    reg  [3:0] c_baud = 4'hF;
    reg        c_dtr = 1'b1, c_rts = 1'b1;
    reg        c_tx_wr = 1'b0;
    reg  [7:0] c_tx_data = 8'h00;
    reg        c_rx_rd = 1'b0;
    wire       c_tx_room, c_rx_avail, c_tx_empty_all, c_dcd, c_dsr, c_cts, c_present;
    wire [7:0] c_rx_data;
    // ---- sys side wires ----
    wire        s_en, s_dtr, s_rts, s_tx_wr, s_rx_rd, s_tx_room, s_rx_avail, s_tx_empty_all;
    wire  [1:0] s_base_sel;
    wire  [3:0] s_baud;
    wire  [7:0] s_tx_data, s_rx_data;
    wire        s_dcd, s_dsr, s_cts, s_present;
    // ---- port ----
    wire        phi2, dotclk, io1_n, io2_n, roml_n, romh_n, ba, ahi_t, rw, d_t, adir, aoen_n, ddir, doen_n, rst_o;
    wire [15:0] addr;
    wire  [7:0] d_o;
    tri1  [7:0] bus;
    wire  [7:0] d_i = bus;
    assign bus = (!d_t && ddir && !doen_n) ? d_o : 8'bzzzzzzzz;
    // ---- model controls ----
    reg  [1:0] m_base = 2'd0;
    reg        m_card = 1'b1, m_wdc = (WDC != 0), cts_hi = 1'b0, dcd_in = 1'b1, dsr_in = 1'b0;   // dcd_in = 1: status bit 5 = 0 = the terminal ready (FLOW_B5)
    wire       rts_out, dtr_out, m_drv;

    cpm_swift_cdc cdc (
        .cpu_clk(cpu_clk), .cpu_rst(cpu_rst), .sys_clk(sys_clk), .sys_rst(sys_rst),
        .c_en(c_en), .c_base_sel(c_base_sel), .c_baud(c_baud), .c_dtr(c_dtr), .c_rts(c_rts),
        .c_tx_wr(c_tx_wr), .c_tx_data(c_tx_data), .c_tx_room(c_tx_room),
        .c_rx_rd(c_rx_rd), .c_rx_data(c_rx_data), .c_rx_avail(c_rx_avail), .c_tx_empty_all(c_tx_empty_all),
        .c_dcd(c_dcd), .c_dsr(c_dsr), .c_cts(c_cts), .c_present(c_present),
        .s_en(s_en), .s_base_sel(s_base_sel), .s_baud(s_baud), .s_dtr(s_dtr), .s_rts(s_rts),
        .s_tx_wr(s_tx_wr), .s_tx_data(s_tx_data), .s_tx_room(s_tx_room),
        .s_rx_rd(s_rx_rd), .s_rx_data(s_rx_data), .s_rx_avail(s_rx_avail), .s_tx_empty_all(s_tx_empty_all),
        .s_dcd(s_dcd), .s_dsr(s_dsr), .s_cts(s_cts), .s_present(s_present));

    cpm_swift #(.WDC_TDRE_BUG(WDC), .RECHECK_CLKS(300000)) dut (
        .clk(sys_clk), .rst(sys_rst), .en(s_en), .base_sel(s_base_sel), .baud_code(s_baud), .dtr(s_dtr), .rts(s_rts),
        .tx_wr(s_tx_wr), .tx_data(s_tx_data), .tx_room(s_tx_room),
        .rx_rd(s_rx_rd), .rx_data(s_rx_data), .rx_avail(s_rx_avail), .tx_empty_all(s_tx_empty_all),
        .dcd(s_dcd), .dsr(s_dsr), .cts(s_cts), .present(s_present),
        .phi2(phi2), .dotclk(dotclk), .io1_n(io1_n), .io2_n(io2_n), .roml_n(roml_n), .romh_n(romh_n), .ba(ba),
        .addr(addr), .ahi_t(ahi_t), .rw(rw), .d_o(d_o), .d_t(d_t), .adir(adir), .aoen_n(aoen_n),
        .ddir(ddir), .doen_n(doen_n), .rst_o(rst_o), .d_i(d_i), .irq_n(1'b1), .nmi_n(1'b1));

    m6551 m (.phi2(phi2), .io1_n(io1_n), .io2_n(io2_n), .addr(addr), .rw(rw), .d(bus), .rst_o(rst_o),
             .base_sel(m_base), .card_present(m_card), .wdc(m_wdc), .cts_hi(cts_hi), .dcd_in(dcd_in), .dsr_in(dsr_in),
             .rts_out(rts_out), .dtr_out(dtr_out), .drv(m_drv));

    task err(input [255:0] msg);
        begin errors = errors + 1; $display("[%0d] ERROR t=%0t: %0s", NAME, $time, msg); end
    endtask
    task ok(input [255:0] msg);
        begin $display("[%0d] ok: %0s", NAME, msg); end
    endtask

    // ---- contention checker ----
    reg       pddir = 1'b1, pdoen = 1'b1;
    integer   strobe_cnt = 0;
    always @(negedge sys_clk) begin
        if (!d_t && ddir && !doen_n && m_drv) err("FPGA and card both drive D");
        if (!d_t && !ddir) err("FPGA drives D with DIR towards the FPGA");
        if (ddir != pddir && (!doen_n || !pdoen)) err("DIR changed with OE on");
        if ((!io1_n || !io2_n) && !phi2) err("IO strobe outside the PHI2 high half");
        pddir <= ddir; pdoen <= doen_n;
    end
    always @(negedge io1_n) strobe_cnt = strobe_cnt + 1;
    always @(negedge io2_n) strobe_cnt = strobe_cnt + 1;

    // ---- rst_o width ----
    time rst_t0 = 0, rst_w = 0;
    always @(posedge rst_o) rst_t0 = $time;
    always @(negedge rst_o) if ($time != 0) rst_w = $time - rst_t0;

    // ---- idle monitor ----
    reg expect_idle = 1'b0;
    always @(negedge sys_clk) if (expect_idle) begin
        if (phi2 !== 1'b0 || dotclk !== 1'b0 || io1_n !== 1'b1 || io2_n !== 1'b1 || roml_n !== 1'b1 || romh_n !== 1'b1 ||
            ba !== 1'b1 || addr !== 16'hFFFF || ahi_t !== 1'b1 || rw !== 1'b1 || d_o !== 8'hFF || d_t !== 1'b1 ||
            adir !== 1'b1 || aoen_n !== 1'b1 || ddir !== 1'b1 || doen_n !== 1'b1 || rst_o !== 1'b0)
            err("port not idle while disabled");
    end

    // ---- machine side receive collector ----
    reg [7:0] rxlog [0:4095];
    integer   rxn = 0;
    always @(posedge cpu_clk) begin
        #1;
        if (c_rx_avail && !c_rx_rd) begin
            rxlog[rxn % 4096] = c_rx_data; rxn = rxn + 1; c_rx_rd <= 1'b1;
        end else c_rx_rd <= 1'b0;
    end

    // ---- helpers ----
    task cw(input integer n);
        integer i;
        begin for (i = 0; i < n; i = i + 1) @(posedge cpu_clk); #1; end
    endtask
    task wait_ns(input integer ns);
        begin #(ns); @(posedge cpu_clk); #1; end
    endtask
    task send(input integer n, input integer tag);
        integer i;
        begin
            for (i = 0; i < n; i = i + 1) begin
                while (!c_tx_room) cw(1);
                c_tx_data = (i * 7 + 3 + tag) & 255; c_tx_wr = 1'b1; cw(1); c_tx_wr = 1'b0;
            end
        end
    endtask
    // wait for a condition by polling, with a time limit in ns
    integer tl;
    task wait_present(input integer val, input integer limit_ns);
        begin
            tl = 0;
            while (c_present !== val[0] && tl < limit_ns) begin wait_ns(1000); tl = tl + 1000; end
            if (c_present !== val[0]) err("present did not reach the expected value");
        end
    endtask
    task wait_ctl(input [7:0] v);
        begin
            tl = 0;
            while (m.ctl !== v && tl < 3000000) begin wait_ns(1000); tl = tl + 1000; end
            if (m.ctl !== v) begin err("control register not as expected"); $display("   got %h want %h", m.ctl, v); end
        end
    endtask
    integer tx0, rx0, i, limit;
    reg okc;
    task xfer(input integer n, input integer tag, input integer bit_ns);
        begin
            tx0 = m.tx_cnt; rx0 = rxn;
            for (i = 0; i < n; i = i + 1) m.inject((i * 13 + 5 + tag) & 255);
            send(n, tag);
            limit = n * 10 * bit_ns * 3 / 2 + 2000000;
            tl = 0;
            while ((m.tx_cnt - tx0 < n || rxn - rx0 < n) && tl < limit) begin wait_ns(10000); tl = tl + 10000; end
            okc = 1;
            if (m.tx_cnt - tx0 != n) begin okc = 0; err("TX byte count"); $display("   got %0d want %0d", m.tx_cnt - tx0, n); end
            if (rxn - rx0 != n) begin okc = 0; err("RX byte count"); $display("   got %0d want %0d", rxn - rx0, n); end
            for (i = 0; i < n && okc; i = i + 1) begin
                if (m.txlog[(tx0 + i) % 4096] !== ((i * 7 + 3 + tag) & 255)) begin okc = 0; err("TX byte order/value"); $display("   i=%0d", i); end
                if (rxlog[(rx0 + i) % 4096] !== ((i * 13 + 5 + tag) & 255)) begin okc = 0; err("RX byte order/value"); $display("   i=%0d", i); end
            end
            if (m.rx_ovr != 0) err("card RX overrun");
            if (m.tx_lost != 0) err("card TX byte lost");
            if (okc) ok("transfer");
        end
    endtask

    reg [3:0] codes [0:6];
    reg [7:0] ctls  [0:6];
    integer k, sc;

    initial begin
        codes[0] = 4'h5; ctls[0] = 8'h15;
        codes[1] = 4'h7; ctls[1] = 8'h17;
        codes[2] = 4'hA; ctls[2] = 8'h18;
        codes[3] = 4'hC; ctls[3] = 8'h1A;
        codes[4] = 4'hE; ctls[4] = 8'h1C;
        codes[5] = 4'hD; ctls[5] = 8'h1F;
        codes[6] = 4'hF; ctls[6] = 8'h1E;
        cw(5); cpu_rst = 1'b0; sys_rst = 1'b0; cw(5);
        // ---- disabled: idle ----
        expect_idle = 1'b1;
        wait_ns(200000);
        if (m.sel_cnt != 0 || strobe_cnt != 0) err("card selected while disabled"); else ok("idle while en=0");
        // ---- enable ----
        expect_idle = 1'b0;
        c_en = 1'b1;
        wait_present(1, 5000000);
        if (c_present) ok("presence");
        if (rst_w < 90000 || rst_w > 200000) begin err("port RESET pulse width"); $display("   %0t", rst_w); end else ok("reset pulse ~100 us");
        if (m.rst_cnt != 1) err("reset count");
        wait_ctl(8'h1E);
        if (m.wr_cnt < 3) err("init writes");
        if (FULL == 0) begin
            xfer(100, 1, 52083);
        end else begin
            xfer(300, 1, 52083);                       // code 0Fh = 19200
            for (k = 0; k < 7; k = k + 1) begin
                c_baud = codes[k]; wait_ctl(ctls[k]);
            end
            c_baud = 4'hD; wait_ctl(8'h1F); ok("baud table");
            xfer(300, 2, 26042);                       // code 0Dh = 38400
            // DTR / RTS: always asserted whatever WR5 says (the BIOS never writes WR5)
            c_dtr = 1'b0; c_rts = 1'b0; wait_ns(300000);
            if (dtr_out !== 1'b1 || rts_out !== 1'b1) err("DTR/RTS stay on with WR5 off"); else ok("DTR/RTS stay on with WR5 off");
            c_dtr = 1'b1; c_rts = 1'b1; wait_ns(300000);
            if (dtr_out !== 1'b1 || rts_out !== 1'b1) err("DTR/RTS on"); else ok("DTR/RTS on");
            // line status
            dcd_in = 1'b1; dsr_in = 1'b1; wait_ns(500000);
            if (c_dcd !== 1'b1 || c_dsr !== 1'b1) err("DCD/DSR asserted"); else ok("DCD/DSR asserted");
            dcd_in = 1'b0; dsr_in = 1'b0; wait_ns(500000);
            if (c_dcd !== 1'b0 || c_dsr !== 1'b0) err("DCD/DSR released"); else ok("DCD/DSR released");
            // FLOW_B5: status bit 5 = 1 (terminal busy) holds TX, bit 5 = 0 resumes it intact
            c_baud = 4'hF; wait_ctl(8'h1E);
            tx0 = m.tx_cnt;
            send(20, 5);
            wait_ns(3000000);
            if (m.tx_cnt != tx0) err("TX not held by status bit 5"); else ok("status bit 5 = 1 holds TX");
            dcd_in = 1'b1;
            tl = 0;
            while (m.tx_cnt - tx0 < 20 && tl < 20000000) begin wait_ns(10000); tl = tl + 10000; end
            okc = (m.tx_cnt - tx0 == 20);
            for (i = 0; i < 20 && okc; i = i + 1) if (m.txlog[(tx0 + i) % 4096] !== ((i * 7 + 3 + 5) & 255)) okc = 0;
            if (!okc) err("TX did not resume intact after bit 5"); else ok("bit 5 = 0 resumes TX");
            wait_ns(2000000);
            // CTS
            c_baud = 4'hF; wait_ctl(8'h1E);
            cts_hi = 1'b1; wait_ns(100000);
            tx0 = m.tx_cnt;
            send(20, 9);
            wait_ns(3000000);
            if (m.tx_cnt != tx0) err("TX not stopped by CTS high"); else ok("CTS high stops TX");
            if (c_tx_empty_all) err("all-sent while bytes wait"); 
            if (c_cts) err("cts flag while CTS high");
            cts_hi = 1'b0;
            tl = 0;
            while (m.tx_cnt - tx0 < 20 && tl < 20000000) begin wait_ns(10000); tl = tl + 10000; end
            okc = (m.tx_cnt - tx0 == 20);
            for (i = 0; i < 20 && okc; i = i + 1) if (m.txlog[(tx0 + i) % 4096] !== ((i * 7 + 3 + 9) & 255)) okc = 0;
            if (!okc) err("TX did not resume intact"); else ok("CTS release resumes TX");
            wait_ns(2000000);
            if (!c_tx_empty_all) err("all-sent not set when idle"); else ok("all-sent");
            // IO1 vs IO2 vs $D700
            c_base_sel = 2'd1; wait_ns(50000);       // the new base crosses the CDC filter first: accesses already under way at IO1 are not counted
            sc = m.sel_cnt;
            wait_present(0, 3000000);
            if (m.sel_cnt != sc) err("IO1 card selected by an IO2 access"); else ok("IO2 does not hit an IO1 card");
            m_base = 2'd1; wait_present(1, 40000000);
            xfer(20, 3, 52083);
            m_base = 2'd2; c_base_sel = 2'd2; wait_present(0, 3000000); wait_present(1, 40000000);
            sc = strobe_cnt;
            xfer(20, 4, 52083);
            if (strobe_cnt != sc) err("IO strobe pulsed in $D700 mode"); else ok("$D700 mode without strobes");
            m_base = 2'd0; c_base_sel = 2'd0; wait_present(0, 3000000); wait_present(1, 40000000);
            xfer(20, 5, 52083);
            // card removal
            m_card = 1'b0; wait_present(0, 40000000); ok("present drops without a card");
            m_card = 1'b1; wait_present(1, 40000000);
            xfer(10, 6, 52083);
            // disable again
            c_en = 1'b0; wait_ns(100000); expect_idle = 1'b1; wait_ns(300000);
            sc = m.sel_cnt; wait_ns(200000);
            if (m.sel_cnt != sc || c_present) err("engine active while disabled"); else ok("idle after en=0");
            expect_idle = 1'b0;
            c_en = 1'b1; wait_present(1, 5000000);
            xfer(10, 7, 52083);
        end
        done = 1'b1;
    end
endmodule

module tb_cpm_swift;
    reg sys_clk = 1'b0, cpu_clk = 1'b0;
    always #15.385 sys_clk = ~sys_clk;     // 32.5 MHz
    always #5 cpu_clk = ~cpu_clk;          // 100 MHz
    wire d0, d1;
    wire [31:0] e0, e1;
    swift_harness #(.WDC(0), .FULL(1), .NAME(0)) h0 (.sys_clk(sys_clk), .cpu_clk(cpu_clk), .done(d0), .errors(e0));
    swift_harness #(.WDC(1), .FULL(0), .NAME(1)) h1 (.sys_clk(sys_clk), .cpu_clk(cpu_clk), .done(d1), .errors(e1));
    initial begin
        #2000000000;
        $display("TB_CPM_SWIFT FAIL (timeout)");
        $finish;
    end
    initial begin
        wait (d0 && d1);
        #1000;
        if (e0 + e1 == 0) $display("TB_CPM_SWIFT PASS");
        else $display("TB_CPM_SWIFT FAIL (%0d errors)", e0 + e1);
        $finish;
    end
endmodule
