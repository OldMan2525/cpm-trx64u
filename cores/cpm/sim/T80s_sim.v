// SIM ONLY. Stand-in for rtl/src/T80/T80s.vhd (iverilog cannot read VHDL and this machine has no VHDL simulator): the T80s wrapper process transliterated to Verilog around the GHDL-converted
// T80 core of cores/zx (t80pa.v of TRX64U-MultiCore, module t80_0_1_0_1_2_3_4_5_6_7 = T80 Mode 0, IOWait 1). The wrapper is line for line T80s.vhd (T2Write = 1 branch, async reset).
// The core is the ZX core's copy of T80 (DIRSet/R800 variant), not cores/cpm/rtl/src/T80: same ISA and bus timing, but not bit-identical VHDL.
`timescale 1ns / 1ps
module T80s #(parameter Mode = 0, parameter T2Write = 1, parameter IOWait = 1) (
    input  wire        RESET_n,
    input  wire        CLK,
    input  wire        CEN,
    input  wire        WAIT_n,
    input  wire        INT_n,
    input  wire        NMI_n,
    input  wire        BUSRQ_n,
    output wire        M1_n,
    output reg         MREQ_n,
    output reg         IORQ_n,
    output reg         RD_n,
    output reg         WR_n,
    output wire        RFSH_n,
    output wire        HALT_n,
    output wire        BUSAK_n,
    input  wire        OUT0,
    output wire [15:0] A,
    input  wire [7:0]  DI,
    output wire [7:0]  DO
);
    wire        IntCycle_n, NoRead, Write, IORQ;
    wire [2:0]  MCycle, TState;
    reg  [7:0]  DI_Reg;
    t80_0_1_0_1_2_3_4_5_6_7 u0 (
        .reset_n(RESET_n), .clk_n(CLK), .cen(CEN), .wait_n(WAIT_n), .int_n(INT_n), .nmi_n(NMI_n), .busrq_n(BUSRQ_n),
        .dinst(DI), .di(DI_Reg), .r800_mode(1'b0), .out0(OUT0), .dirset(1'b0), .dir(212'd0),
        .m1_n(M1_n), .iorq(IORQ), .noread(NoRead), .write(Write), .rfsh_n(RFSH_n), .halt_n(HALT_n), .busak_n(BUSAK_n),
        .a(A), .do_(DO), .mc(MCycle), .ts(TState), .intcycle_n(IntCycle_n), .inte(), .stop());
    always @(posedge CLK or negedge RESET_n) begin
        if (!RESET_n) begin
            RD_n <= 1'b1; WR_n <= 1'b1; IORQ_n <= 1'b1; MREQ_n <= 1'b1; DI_Reg <= 8'd0;
        end else if (CEN) begin
            RD_n <= 1'b1; WR_n <= 1'b1; IORQ_n <= 1'b1; MREQ_n <= 1'b1;
            if (MCycle == 3'd1) begin
                if (TState == 3'd1 || (TState == 3'd2 && !WAIT_n)) begin
                    RD_n <= ~IntCycle_n; MREQ_n <= ~IntCycle_n; IORQ_n <= IntCycle_n;
                end
                if (TState == 3'd3) MREQ_n <= 1'b0;
            end else begin
                if ((TState == 3'd1 || (TState == 3'd2 && !WAIT_n)) && !NoRead && !Write) begin
                    RD_n <= 1'b0; IORQ_n <= ~IORQ; MREQ_n <= IORQ;
                end
                if ((TState == 3'd1 || (TState == 3'd2 && !WAIT_n)) && Write) begin
                    WR_n <= 1'b0; IORQ_n <= ~IORQ; MREQ_n <= IORQ;
                end
            end
            if (TState == 3'd2 && WAIT_n) DI_Reg <= DI;
        end
    end
endmodule
