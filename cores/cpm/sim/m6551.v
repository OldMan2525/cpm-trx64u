// m6551.v : behavioural 6551 ACIA on the C64 expansion port (SwiftLink-232), for simulation only.
// Select: base_sel 0 = IO1n low, 1 = IO2n low, 2 = address $D700-$D703 (no strobe); all need PHI2 high.
// Registers (RS0/RS1 = A0/A1): 0 data, 1 status (write = programmed reset), 2 command, 3 control.
// Drives D only while selected for a read (rw = 1, phi2 = 1). Writes are latched on the PHI2 fall.
// Serial side is byte level: a transmitted byte is logged after 10 bit times at the rate of the control
// register (SwiftLink doubled crystal: ctl 5=300 7=1200 8=2400 A=4800 C=9600 E=19200 F=38400).
// wdc = 1: TDRE always reads 1 (W65C51 bug); a write while the holding register is full loses the byte.
// Lines are "asserted = 1" except cts_hi (the pin level: 1 = CTS high = transmitter inhibited).
`timescale 1ns/1ps
module m6551 (
    input  wire        phi2, io1_n, io2_n,
    input  wire [15:0] addr,
    input  wire        rw,
    inout  wire  [7:0] d,
    input  wire        rst_o,          // 1 = the port's RESET is low
    input  wire  [1:0] base_sel,
    input  wire        card_present,
    input  wire        wdc,
    input  wire        cts_hi,
    input  wire        dcd_in,
    input  wire        dsr_in,
    output wire        rts_out,        // asserted
    output wire        dtr_out,        // asserted
    output wire        drv             // the model drives D
);
    reg  [7:0] ctl = 8'h00, cmd = 8'h00, rdr = 8'h00, tdr = 8'h00;
    reg        rdrf = 1'b0, tdre = 1'b1, ovr = 1'b0, tdr_full = 1'b0;
    // test access
    reg  [7:0] txlog [0:4095];
    integer    tx_cnt = 0, tx_lost = 0, rx_ovr = 0, sel_cnt = 0, wr_cnt = 0, rd_cnt = 0, rst_cnt = 0;
    reg  [7:0] rxq [0:4095];
    integer    rq_wp = 0, rq_rp = 0;
    task inject(input [7:0] b);
        begin rxq[rq_wp % 4096] = b; rq_wp = rq_wp + 1; end
    endtask

    assign rts_out = cmd[3:2] != 2'b00;
    assign dtr_out = cmd[0];

    wire cs = card_present && phi2 &&
              ((base_sel == 2'd0) ? !io1_n :
               (base_sel == 2'd1) ? !io2_n :
               (addr[15:2] == 14'h35C0 && io1_n && io2_n));
    wire cs_w = card_present &&
              ((base_sel == 2'd0) ? !io1_n :
               (base_sel == 2'd1) ? !io2_n :
               (addr[15:2] == 14'h35C0 && io1_n && io2_n));
    wire [1:0] rs = addr[1:0];
    wire [7:0] stat = {1'b0, !dsr_in, !dcd_in, wdc ? 1'b1 : tdre, rdrf, ovr, 2'b00};
    reg  [7:0] rd_val;
    always @(*) case (rs)
        2'd0: rd_val = rdr;
        2'd1: rd_val = stat;
        2'd2: rd_val = cmd;
        default: rd_val = ctl;
    endcase
    assign drv = cs && rw;
    assign d = drv ? rd_val : 8'bzzzzzzzz;

    function real bit_ns(input [7:0] c);
        case (c[3:0])
        4'h5: bit_ns = 1.0e9 / 300.0;
        4'h7: bit_ns = 1.0e9 / 1200.0;
        4'h8: bit_ns = 1.0e9 / 2400.0;
        4'hA: bit_ns = 1.0e9 / 4800.0;
        4'hC: bit_ns = 1.0e9 / 9600.0;
        4'hE: bit_ns = 1.0e9 / 19200.0;
        4'hF: bit_ns = 1.0e9 / 38400.0;
        default: bit_ns = 1.0e9 / 19200.0;
        endcase
    endfunction

    always @(posedge rst_o) begin
        ctl = 8'h00; cmd = 8'h00; rdrf = 0; ovr = 0; tdre = 1; tdr_full = 0; rst_cnt = rst_cnt + 1;
    end

    // The strobes drop in the same clock as PHI2: the pins as they were 1 ns before are latched.
    reg        sh_cs = 1'b0, sh_rw = 1'b1;
    reg  [1:0] sh_rs = 2'd0;
    reg  [7:0] sh_d = 8'h00;
    always @(cs_w or rw or rs or d) begin sh_cs <= #1 cs_w; sh_rw <= #1 rw; sh_rs <= #1 rs; sh_d <= #1 d; end
    // bus cycle end: CPU latches writes, reads have their side effects
    always @(negedge phi2) begin
        if (sh_cs && !rst_o) begin
            sel_cnt = sel_cnt + 1;
            if (!sh_rw) begin
                wr_cnt = wr_cnt + 1;
                case (sh_rs)
                2'd0: begin
                    if (wdc) begin
                        if (tdr_full) tx_lost = tx_lost + 1;
                        tdr = sh_d; tdr_full = 1;
                    end else if (tdre) begin
                        tdr = sh_d; tdr_full = 1; tdre = 0;
                    end else tx_lost = tx_lost + 1;
                end
                2'd1: begin cmd[4:0] = 5'd0; ovr = 0; end
                2'd2: cmd = sh_d;
                default: ctl = sh_d;
                endcase
            end else begin
                rd_cnt = rd_cnt + 1;
                if (sh_rs == 2'd0) begin rdrf = 0; ovr = 0; end
            end
        end
    end

    // transmitter
    reg [7:0] tsr;
    initial forever begin
        wait (tdr_full && !cts_hi && cmd[0] && !rst_o);
        tsr = tdr; tdr_full = 0; tdre = 1;
        #(10.0 * bit_ns(ctl));
        txlog[tx_cnt % 4096] = tsr; tx_cnt = tx_cnt + 1;
    end
    // receiver
    initial forever begin
        wait (rq_rp != rq_wp && cmd[0] && !rst_o);
        #(10.0 * bit_ns(ctl));
        if (rdrf) begin ovr = 1; rx_ovr = rx_ovr + 1; end
        rdr = rxq[rq_rp % 4096]; rdrf = 1; rq_rp = rq_rp + 1;
    end
endmodule
