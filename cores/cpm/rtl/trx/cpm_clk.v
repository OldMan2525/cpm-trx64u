// CP/M core: clock enables on cpu_clk (100 MHz), one 32 bit phase accumulator each (step = round(2^32 * f / 100 MHz)); the enable is the carry, high for one
// cpu_clk (registered). Frequencies are exact to better than 0.1 ppm; the pulses are 3 or 4 (z80: 23..24) cpu_clk apart.
//   z80_ce  speed 0: 4.2 MHz (upstream: 50.4 MHz / 12), 1: 8.4 MHz, 2 and 3: 16.8 MHz   (the "4 / 8 / 16 MHz" settings)
//   pix_ce  25.2 MHz (640x400 @ 70 Hz, text80)
//   sn_ce   3.579545 MHz (SN76489 input clock)
//   us_ce   1 MHz (microsecond timer, ports $C2/$C3)
//   smp_ce  48 kHz (audio sample pulse)
// `hold` gates z80_ce only (the accumulator keeps running): an external freeze or a pause.
`timescale 1ns / 1ps
module cpm_clk (
    input  wire       clk,
    input  wire       rst,
    input  wire [1:0] speed,
    input  wire       hold,
    output reg        z80_ce = 1'b0,
    output reg        pix_ce = 1'b0,
    output reg        sn_ce = 1'b0,
    output reg        us_ce = 1'b0,
    output reg        smp_ce = 1'b0
);
    localparam [31:0] STEP_Z80_4  = 32'd180388626;    // 4.2 MHz
    localparam [31:0] STEP_Z80_8  = 32'd360777253;    // 8.4 MHz
    localparam [31:0] STEP_Z80_16 = 32'd721554506;    // 16.8 MHz
    localparam [31:0] STEP_PIX    = 32'd1082331759;   // 25.2 MHz
    localparam [31:0] STEP_SN     = 32'd153740287;    // 3.579545 MHz
    localparam [31:0] STEP_US     = 32'd42949673;     // 1 MHz
    localparam [31:0] STEP_SMP    = 32'd2061584;      // 48 kHz

    reg [31:0] a_z = 32'd0, a_p = 32'd0, a_s = 32'd0, a_u = 32'd0, a_m = 32'd0;
    wire [31:0] step_z = (speed == 2'd0) ? STEP_Z80_4 : (speed == 2'd1) ? STEP_Z80_8 : STEP_Z80_16;
    wire [32:0] n_z = {1'b0, a_z} + {1'b0, step_z};
    wire [32:0] n_p = {1'b0, a_p} + {1'b0, STEP_PIX};
    wire [32:0] n_s = {1'b0, a_s} + {1'b0, STEP_SN};
    wire [32:0] n_u = {1'b0, a_u} + {1'b0, STEP_US};
    wire [32:0] n_m = {1'b0, a_m} + {1'b0, STEP_SMP};
    always @(posedge clk) begin
        a_z <= n_z[31:0]; a_p <= n_p[31:0]; a_s <= n_s[31:0]; a_u <= n_u[31:0]; a_m <= n_m[31:0];
        z80_ce <= n_z[32] & ~hold & ~rst;
        pix_ce <= n_p[32];
        sn_ce  <= n_s[32];
        us_ce  <= n_u[32];
        smp_ce <= n_m[32];
    end
endmodule
