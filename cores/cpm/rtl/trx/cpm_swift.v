// cpm_swift.v : SwiftLink-232 (6551 ACIA) bus master for the C64 Ultimate's expansion port.
// Verilog-2005, one clock (sys_clk = dot4x, 31.5-32.8 MHz; 32 ticks = one ~1 MHz bus cycle).
//
// The pin timing of every CPU-half access is the one of cores/c64ref/slot_port_c64ref.v
// (tk = tick 0..31, outputs registered, so "assigned at tk T" is visible at T+1):
//   PHI2 high tk 1-16 (visible 2-17), DOTCLK = tk[1], address and R/W from tk 0 (visible 1),
//   IO1n/IO2n low tk 1-16 (visible 2-17) = exactly the PHI2 high window, D driven for a write
//   visible 3-18 (d_t = 0), DATAOEn low visible 3-17 (3-18 for a write), DATADIR = 0 (port to FPGA)
//   only for a read from visible 2 to 19 and always while OE is off ("OE off on and before every
//   DIR change"), data sampled at the edge of tk 15.
//   ADDRDIR = 1, ROML/ROMH = 1, BA = 1 always.
// Disabled (en = 0): every pin takes the host/top.v port_off value (PHI2 = DOTCLK = 0, strobes 1, BA 1,
//   A = FFFF, A12-A15/R/W released (ahi_t = 1), D released, OE off, DIRs 1, rst_o 0).
//   PHI2 is stopped while disabled (the host's portlock_clk / port_off owns it then).
// A $D700 card (base_sel = 2) decodes the address itself: neither IO1n nor IO2n is driven low, A15..A0 =
//   $D700 + reg while selected, and $FFFF / R/W = 1 on every idle bus cycle so that the card is never
//   selected by accident; it needs a ROMs-unaffected bus only (ROML/ROMH stay high).
// Serial rates (SwiftLink with the doubled 3.6864 MHz crystal, actual = 2 x the 6551 nominal rate):
//   Kaypro code 5 = 300 (6551 ctl 5), 7 = 1200 (7), 0Ah = 2400 (8), 0Ch = 4800 (Ah), 0Eh = 9600 (Ch),
//   0Fh = 19200 (Eh), 0Dh = 38400 (Fh); any other code = 19200. Control byte = 8'h10 | ctl (8N1, baud gen).
// Command byte = 0Bh always: DTR on, RTS on with the transmitter enabled, RX IRQ off, no parity, no echo: /NMI quiet.
// Status bits of a 6551: b6 DSR (0 = asserted), b5 DCD (0 = asserted), b4 TDRE, b3 RDRF. There is no CTS bit:
//   cts = TDRE as last seen (a high CTS pin keeps the byte in the transmit register, TDRE then stays 0).
// WDC_TDRE_BUG = 1: the W65C51's TDRE reads 1 always, so TX is paced by a 10-bit-time timer instead.
// While the card is absent (present = 0) TX bytes written by the machine are dropped (no hang).
`timescale 1ns/1ps
module cpm_swift #(
    parameter WDC_TDRE_BUG  = 0,
    parameter FLOW_B5       = 1,          // wait while status bit 5 = 1 before each byte: the user's proven Merlin/Wyse-60 driver's "DSR"
                                          // hardware flow control (on the SwiftLink the RS-232 handshake the terminal drives reads in bit 5;
                                          // the 6551 datasheet calls bit 5 DCD; the board's wiring wins, tested empirically by the user)
    parameter CLK_HZ        = 32800000,   // upper end of dot4x: the pacing timer is never short
    parameter RST_CLKS      = 3200,       // port RESET low (~100 us)
    parameter RECHECK_CLKS  = 3280000     // presence re-check (~100 ms)
) (
    input  wire        clk,
    input  wire        rst,
    // cfg
    input  wire        en,
    input  wire  [1:0] base_sel,          // 0 IO1 $DE00, 1 IO2 $DF00, 2 $D700 (address decoded by the card)
    input  wire  [3:0] baud_code,         // Kaypro COM8116 code
    input  wire        dtr,
    input  wire        rts,
    // machine side FIFOs (sys_clk)
    input  wire        tx_wr,
    input  wire  [7:0] tx_data,
    output wire        tx_room,
    input  wire        rx_rd,
    output wire  [7:0] rx_data,           // first-word-fall-through
    output wire        rx_avail,
    output wire        tx_empty_all,      // everything sent (RR1 b0)
    // line status
    output reg         dcd = 1'b0,
    output reg         dsr = 1'b0,
    output reg         cts = 1'b0,
    output reg         present = 1'b0,
    // expansion port
    output reg         phi2 = 1'b0,
    output reg         dotclk = 1'b0,
    output reg         io1_n = 1'b1,
    output reg         io2_n = 1'b1,
    output wire        roml_n,
    output wire        romh_n,
    output wire        ba,
    output reg  [15:0] addr = 16'hFFFF,
    output reg         ahi_t = 1'b1,
    output reg         rw = 1'b1,
    output reg   [7:0] d_o = 8'hFF,
    output reg         d_t = 1'b1,
    output wire        adir,
    output reg         aoen_n = 1'b1,
    output reg         ddir = 1'b1,
    output reg         doen_n = 1'b1,
    output reg         rst_o = 1'b0,
    input  wire  [7:0] d_i,
    input  wire        irq_n,             // unused: the card's RX IRQ is disabled
    input  wire        nmi_n
);
    assign roml_n = 1'b1;
    assign romh_n = 1'b1;
    assign ba     = 1'b1;
    assign adir   = 1'b1;

    // ---------------- tables ----------------
    function [3:0] ctl_nib(input [3:0] c);
        case (c)
        4'h5: ctl_nib = 4'h5;   // 300
        4'h7: ctl_nib = 4'h7;   // 1200
        4'hA: ctl_nib = 4'h8;   // 2400
        4'hC: ctl_nib = 4'hA;   // 4800
        4'hE: ctl_nib = 4'hC;   // 9600
        4'hD: ctl_nib = 4'hF;   // 38400
        default: ctl_nib = 4'hE; // 0Fh and others: 19200
        endcase
    endfunction
    function [23:0] ticks10(input [3:0] nib);   // 10 bit times in clk ticks
        case (nib)
        4'h5: ticks10 = (10 * CLK_HZ) / 300;
        4'h7: ticks10 = (10 * CLK_HZ) / 1200;
        4'h8: ticks10 = (10 * CLK_HZ) / 2400;
        4'hA: ticks10 = (10 * CLK_HZ) / 4800;
        4'hC: ticks10 = (10 * CLK_HZ) / 9600;
        4'hF: ticks10 = (10 * CLK_HZ) / 38400;
        default: ticks10 = (10 * CLK_HZ) / 19200;
        endcase
    endfunction

    wire [7:0] ctl = {4'h1, ctl_nib(baud_code)};
    // DTR and RTS always asserted (board test 2026-12-08): the BIOS never writes SIO WR5, and on a 6551 DTR off disables the receiver and
    // RTS off (TIC = 00) disables the transmitter, so following WR5's reset value left the SwiftLink deaf and mute. The dtr / rts inputs are unused.
    wire [7:0] cmd_f = 8'h0B;   // {000, no echo, TIC = 10 (RTS low, transmitter on, TX IRQ off), RX IRQ off, DTR on}

    // ---------------- FIFOs (16 deep, sys_clk) ----------------
    reg [7:0] tmem [0:15];
    reg [7:0] rmem [0:15];
    reg [3:0] tw = 4'd0, tr = 4'd0, rw_p = 4'd0, rr = 4'd0;
    reg [4:0] tcnt = 5'd0, rcnt = 5'd0;
    assign tx_room  = tcnt != 5'd16;
    assign rx_data  = rmem[rr];
    assign rx_avail = rcnt != 5'd0;

    // ---------------- sequencer ----------------
    localparam S_RST = 3'd0, S_PRG = 3'd1, S_CTL = 3'd2, S_CMD = 3'd3, S_RB = 3'd4, S_RBW = 3'd5, S_WAIT = 3'd6, S_LOOP = 3'd7;
    localparam OP_NONE = 3'd0, OP_STAT = 3'd1, OP_DATA = 3'd2, OP_RB = 3'd3, OP_WR = 3'd4;

    reg        run = 1'b0;
    reg  [4:0] tk = 5'd0;
    reg  [2:0] st = S_RST;
    reg  [2:0] op = OP_NONE;
    reg [15:0] a_addr = 16'hFFFF;
    reg        a_acc = 1'b0, a_we = 1'b0, a_io1 = 1'b0, a_io2 = 1'b0;
    reg  [7:0] a_data = 8'hFF;
    reg  [7:0] dout = 8'hFF;
    reg  [7:0] ctl_w = 8'h00, cmd_w = 8'h00;
    reg  [1:0] bsel_l = 2'd0;
    reg [11:0] rstcnt = RST_CLKS;
    reg [21:0] rc_tmr = 22'd0;
    reg [23:0] tx_tmr = 24'd0;
    reg  [7:0] stat = 8'h00;
    reg        tdre_last = 1'b1;

    assign tx_empty_all = (tcnt == 5'd0) && (tx_tmr == 24'd0) && (WDC_TDRE_BUG != 0 || tdre_last || !present);

    wire on_cpu = a_acc && ((tk >= 5'd2 && tk <= 5'd16) || (tk == 5'd17 && a_we));

    // temporaries
    reg        t_pres, t_push, t_pop, t_issue, t_we, t_rx_push, t_gate;
    reg  [7:0] t_stat, t_wdata;
    reg  [1:0] t_reg, t_sel;
    reg  [2:0] t_op;
    reg  [7:0] t_rxb;

    always @(posedge clk) begin
        run <= en && !rst;
        // ---- pins ----
        phi2   <= run && tk >= 5'd1 && tk <= 5'd16;
        dotclk <= run && tk[1];
        ahi_t  <= !run;
        aoen_n <= !run;
        io1_n  <= !(run && a_acc && a_io1 && tk >= 5'd1 && tk <= 5'd16);
        io2_n  <= !(run && a_acc && a_io2 && tk >= 5'd1 && tk <= 5'd16);
        doen_n <= !(run && on_cpu);
        d_t    <= !(run && a_acc && a_we && tk >= 5'd2 && tk <= 5'd17);
        rst_o  <= run && st == S_RST;
        if (!run) begin
            addr <= 16'hFFFF; rw <= 1'b1; d_o <= 8'hFF;
            if (doen_n) ddir <= 1'b1;           // idle only after an OE-off clock
        end else begin
            if (tk == 5'd0) begin
                addr <= a_acc ? a_addr : 16'hFFFF;
                rw   <= !(a_acc && a_we);
            end
            if (tk >= 5'd1 && tk <= 5'd16) d_o <= (a_acc && a_we) ? a_data : 8'hFF;
            if (tk == 5'd1)  ddir <= !(a_acc && !a_we);
            if (tk == 5'd19) ddir <= 1'b1;
        end
        if (tk == 5'd15) dout <= d_i;
        tk <= run ? tk + 5'd1 : 5'd0;
        if (rc_tmr != 22'd0) rc_tmr <= rc_tmr - 1'b1;
        if (tx_tmr != 24'd0) tx_tmr <= tx_tmr - 1'b1;

        // ---- machine-side FIFOs ----
        t_push = tx_wr && tx_room && present && run;
        t_pop = 1'b0; t_rx_push = 1'b0; t_rxb = dout;
        if (t_push) begin tmem[tw] <= tx_data; tw <= tw + 1'b1; end

        if (!run) begin
            st <= S_RST; op <= OP_NONE; rstcnt <= RST_CLKS; present <= 1'b0;
            a_acc <= 1'b0; a_we <= 1'b0; a_io1 <= 1'b0; a_io2 <= 1'b0;
            rc_tmr <= 22'd0; tx_tmr <= 24'd0; tdre_last <= 1'b1; stat <= 8'h00;
            dcd <= 1'b0; dsr <= 1'b0; cts <= 1'b0;
        end else begin
            if (st == S_RST && rstcnt != 12'd0) rstcnt <= rstcnt - 1'b1;
            if (tk == 5'd20) begin
                // ----- complete the last access -----
                t_pres = present; t_stat = stat;
                if (op == OP_STAT) begin
                    t_stat = dout; stat <= dout;
                    tdre_last <= dout[4];
                    dcd <= !dout[5]; dsr <= !dout[6]; cts <= dout[4];
                end
                if (op == OP_DATA) t_rx_push = 1'b1;
                // ----- next access -----
                t_sel = (st == S_PRG) ? base_sel : bsel_l;
                t_issue = 1'b0; t_we = 1'b0; t_reg = 2'd0; t_wdata = 8'h00; t_op = OP_NONE;
                case (st)
                S_RST: if (rstcnt == 12'd0) st <= S_PRG;
                S_PRG: begin
                    bsel_l <= base_sel;
                    t_issue = 1'b1; t_we = 1'b1; t_reg = 2'd1; t_op = OP_WR; st <= S_CTL;
                end
                S_CTL: begin
                    t_issue = 1'b1; t_we = 1'b1; t_reg = 2'd3; t_wdata = ctl; t_op = OP_WR;
                    ctl_w <= ctl; st <= S_CMD;
                end
                S_CMD: begin
                    t_issue = 1'b1; t_we = 1'b1; t_reg = 2'd2; t_wdata = cmd_f; t_op = OP_WR;
                    cmd_w <= cmd_f; st <= S_RB;
                end
                S_RB: begin
                    t_issue = 1'b1; t_reg = 2'd3; t_op = OP_RB; st <= S_RBW;
                end
                S_RBW: begin
                    t_pres = (dout == ctl_w);
                    present <= t_pres;
                    rc_tmr <= RECHECK_CLKS;
                    if (t_pres) begin st <= S_LOOP; tdre_last <= 1'b1; end
                    else begin
                        st <= S_WAIT; dcd <= 1'b0; dsr <= 1'b0; cts <= 1'b0;
                    end
                end
                S_WAIT: begin
                    if (base_sel != bsel_l || rc_tmr == 22'd0) st <= S_PRG;
                end
                default: begin   // S_LOOP
                    if (base_sel != bsel_l) begin
                        st <= S_PRG; present <= 1'b0; dcd <= 1'b0; dsr <= 1'b0; cts <= 1'b0;
                    end else if (op != OP_STAT) begin
                        if (ctl != ctl_w) begin
                            t_issue = 1'b1; t_we = 1'b1; t_reg = 2'd3; t_wdata = ctl; t_op = OP_WR; ctl_w <= ctl;
                        end else if (cmd_f != cmd_w) begin
                            t_issue = 1'b1; t_we = 1'b1; t_reg = 2'd2; t_wdata = cmd_f; t_op = OP_WR; cmd_w <= cmd_f;
                        end else if (rc_tmr == 22'd0) begin
                            t_issue = 1'b1; t_reg = 2'd3; t_op = OP_RB; st <= S_RBW;
                        end else begin
                            t_issue = 1'b1; t_reg = 2'd1; t_op = OP_STAT;
                        end
                    end else begin
                        t_gate = ((WDC_TDRE_BUG != 0) ? (tx_tmr == 24'd0) : t_stat[4]) && !(FLOW_B5 != 0 && t_stat[5]);
                        if (t_stat[3] && rcnt != 5'd16) begin
                            t_issue = 1'b1; t_reg = 2'd0; t_op = OP_DATA;
                        end else if (t_gate && tcnt != 5'd0) begin
                            t_issue = 1'b1; t_we = 1'b1; t_reg = 2'd0; t_wdata = tmem[tr]; t_op = OP_WR;
                            t_pop = 1'b1; tr <= tr + 1'b1;
                            tx_tmr <= ticks10(ctl_nib(baud_code));
                            tdre_last <= 1'b0;
                        end
                    end
                end
                endcase
                op     <= t_issue ? t_op : OP_NONE;
                a_acc  <= t_issue;
                a_we   <= t_we;
                a_data <= t_wdata;
                a_io1  <= (t_sel == 2'd0);
                a_io2  <= (t_sel == 2'd1);
                a_addr <= {(t_sel == 2'd0) ? 8'hDE : (t_sel == 2'd1) ? 8'hDF : 8'hD7, 6'd0, t_reg};
            end
        end

        // ---- FIFO counters ----
        if (t_rx_push) begin rmem[rw_p] <= t_rxb; rw_p <= rw_p + 1'b1; end
        if (!run || !present) begin
            tw <= 4'd0; tr <= 4'd0; tcnt <= 5'd0;
            if (!run) begin rw_p <= 4'd0; rr <= 4'd0; rcnt <= 5'd0; end
            else rcnt <= rcnt + (t_rx_push ? 1'b1 : 1'b0) - ((rx_rd && rx_avail) ? 1'b1 : 1'b0);
            if (run && rx_rd && rx_avail) rr <= rr + 1'b1;
        end else begin
            tcnt <= tcnt + (t_push ? 1'b1 : 1'b0) - (t_pop ? 1'b1 : 1'b0);
            rcnt <= rcnt + (t_rx_push ? 1'b1 : 1'b0) - ((rx_rd && rx_avail) ? 1'b1 : 1'b0);
            if (rx_rd && rx_avail) rr <= rr + 1'b1;
        end
    end
endmodule
