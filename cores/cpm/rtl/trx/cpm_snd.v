// CP/M core: sound. cpm_snd is rtl/src/sound.v (SN76489 + bell, written for the upstream core) re-timed for the TRX machine: sound.v runs every register and the sigma-delta on its
// 50.4 MHz clock with a hard-wired fractional enable, so on cpu_clk (100 MHz) it would play twice too high; this copy takes sn_ce (3.579545 MHz) from cpm_clk, divides it by 16 like the
// chip and outputs the 11 bit mix instead of the sigma-delta bit. The tone, noise, volume and bell logic is the upstream's, line for line (rtl/src/sound.v stays pristine and unused).
// cpm_pcm averages that mix over each 48 kHz sample (smp_ce) and turns it into signed 24 bit PCM; a slow tracker takes the DC level out (a silent machine is exactly 0).
`timescale 1ns / 1ps
module cpm_snd (
    input  wire        clk,
    input  wire        reset,
    input  wire        sn_ce,       // 3.579545 MHz
    input  wire        sn_we,       // one clock: write din to the SN76489
    input  wire        bell_we,
    input  wire [7:0]  din,
    output reg  [10:0] mix = 11'd0
);
    reg [3:0] dv = 4'd0;
    reg       ce = 1'b0;             // 3579545 / 16 = 223722 Hz
    always @(posedge clk) begin
        ce <= 1'b0;
        if (sn_ce) begin dv <= dv + 4'd1; ce <= (dv == 4'd15); end
    end

    reg  [9:0] per0 = 0, per1 = 0, per2 = 0;
    reg  [3:0] vol0 = 4'hF, vol1 = 4'hF, vol2 = 4'hF, vol3 = 4'hF;
    reg  [2:0] nctl = 0;
    reg  [2:0] latch = 0;
    reg        nreset = 0;
    always @(posedge clk) begin
        nreset <= 0;
        if (reset) begin
            vol0 <= 4'hF; vol1 <= 4'hF; vol2 <= 4'hF; vol3 <= 4'hF;
        end else if (sn_we) begin
            if (din[7]) begin
                latch <= din[6:4];
                case (din[6:4])
                    3'b000: per0[3:0] <= din[3:0];
                    3'b001: vol0 <= din[3:0];
                    3'b010: per1[3:0] <= din[3:0];
                    3'b011: vol1 <= din[3:0];
                    3'b100: per2[3:0] <= din[3:0];
                    3'b101: vol2 <= din[3:0];
                    3'b110: begin nctl <= din[2:0]; nreset <= 1; end
                    3'b111: vol3 <= din[3:0];
                endcase
            end else begin
                case (latch)
                    3'b000: per0[9:4] <= din[5:0];
                    3'b001: vol0 <= din[3:0];
                    3'b010: per1[9:4] <= din[5:0];
                    3'b011: vol1 <= din[3:0];
                    3'b100: per2[9:4] <= din[5:0];
                    3'b101: vol2 <= din[3:0];
                    3'b110: begin nctl <= din[2:0]; nreset <= 1; end
                    3'b111: vol3 <= din[3:0];
                endcase
            end
        end
    end

    reg  [9:0] cnt0 = 0, cnt1 = 0, cnt2 = 0, cntn = 0;
    reg        out0 = 0, out1 = 0, out2 = 0, ntog = 0;
    reg [14:0] lfsr = 15'h4000;
    wire [9:0] nper = (nctl[1:0] == 2'd0) ? 10'h10 : (nctl[1:0] == 2'd1) ? 10'h20 : 10'h40;
    reg        out2_d = 0;
    always @(posedge clk) begin
        if (nreset) lfsr <= 15'h4000;
        if (ce) begin
            if (cnt0 <= 10'd1) begin cnt0 <= per0; out0 <= (per0 == 0) ? 1'b1 : !out0; end else cnt0 <= cnt0 - 1'd1;
            if (cnt1 <= 10'd1) begin cnt1 <= per1; out1 <= (per1 == 0) ? 1'b1 : !out1; end else cnt1 <= cnt1 - 1'd1;
            if (cnt2 <= 10'd1) begin cnt2 <= per2; out2 <= (per2 == 0) ? 1'b1 : !out2; end else cnt2 <= cnt2 - 1'd1;
            out2_d <= out2;
            if (nctl[1:0] == 2'd3) begin
                if (out2 && !out2_d) lfsr <= {nctl[2] ? (lfsr[0] ^ lfsr[1]) : lfsr[0], lfsr[14:1]};
            end else if (cntn <= 10'd1) begin
                cntn <= nper;
                ntog <= !ntog;
                if (!ntog) lfsr <= {nctl[2] ? (lfsr[0] ^ lfsr[1]) : lfsr[0], lfsr[14:1]};
            end else
                cntn <= cntn - 1'd1;
        end
    end

    function [7:0] amp(input [3:0] att);
        case (att)
            4'd0: amp = 8'd255; 4'd1: amp = 8'd203; 4'd2: amp = 8'd161; 4'd3: amp = 8'd128;
            4'd4: amp = 8'd102; 4'd5: amp = 8'd81;  4'd6: amp = 8'd64;  4'd7: amp = 8'd51;
            4'd8: amp = 8'd40;  4'd9: amp = 8'd32;  4'd10: amp = 8'd26; 4'd11: amp = 8'd20;
            4'd12: amp = 8'd16; 4'd13: amp = 8'd13; 4'd14: amp = 8'd10; default: amp = 8'd0;
        endcase
    endfunction

    // bell: 880 Hz square for ~0.15 s, counted in sn_ce (3579545 Hz): 0.15 s = 536932, half period = 2034
    reg [19:0] bell_len = 0;
    reg [11:0] bell_div = 0;
    reg        bell_sq = 0;
    always @(posedge clk) begin
        if (bell_we) bell_len <= 20'd536932;
        else if (sn_ce && bell_len != 0) bell_len <= bell_len - 1'd1;
        if (sn_ce) begin
            if (bell_div == 12'd2033) begin bell_div <= 0; bell_sq <= !bell_sq; end
            else bell_div <= bell_div + 1'd1;
        end
    end

    always @(posedge clk)
        mix <= (out0 ? amp(vol0) : 11'd0) + (out1 ? amp(vol1) : 11'd0) +
               (out2 ? amp(vol2) : 11'd0) + (lfsr[0] ? amp(vol3) : 11'd0) +
               ((bell_len != 0 && bell_sq) ? 11'd200 : 11'd0);
endmodule

module cpm_pcm (
    input  wire               clk,
    input  wire               smp_ce,      // 48 kHz
    input  wire [10:0]        mix,
    input  wire               mute,
    output reg                smp = 1'b0,  // one clock when audio_l/r hold a new sample
    output reg signed [23:0]  audio_l = 24'sd0,
    output reg signed [23:0]  audio_r = 24'sd0
);
    // sum of the mix over the interval between two smp_ce (2083 or 2084 clocks): 11 + 12 = 23 bits; average x 256 = sum * 32212 >> 18 (32212 = 2^26 / 2083.33)
    // Pipelined (timing: the one-clock version was 27 logic levels, -3.8 ns at 100 MHz). One sample per 48 kHz,
    // so the result may come 4 clocks after smp_ce: stage 0 latches the sum, 1 the product (DSP), 2 the difference,
    // 3 the rounding, the outputs and the DC tracker.
    reg  [22:0] sum = 23'd0;
    wire [22:0] sum_n = sum + {12'd0, mix};
    reg  [22:0] s_lat = 23'd0;
    reg  [37:0] prod_r = 38'd0;
    reg signed [24:0] dd_r = 25'sd0;
    reg  [3:1]  st = 3'd0;
    reg         mute_r = 1'b0;
    reg signed [24:0] dc = 25'sd0;                         // the tracked average x 256
    wire [19:0] avg256 = prod_r[37:18];
    wire signed [24:0] dz = dd_r + (dd_r[24] ? 25'sd255 : 25'sd0);   // toward zero: |diff| < 256 is exactly 0
    wire signed [16:0] qq = dz >>> 8;                      // the average minus its tracked level, in mix units
    always @(posedge clk) begin
        smp <= 1'b0;
        st  <= {st[2:1], smp_ce};
        if (!smp_ce) sum <= sum_n;
        else begin
            sum <= 23'd0;
            s_lat <= sum_n;
            mute_r <= mute;
        end
        if (st[1]) prod_r <= s_lat * 15'd32212;
        if (st[2]) dd_r <= $signed({5'd0, avg256}) - dc;
        if (st[3]) begin
            smp <= 1'b1;
            if (mute_r) begin audio_l <= 24'sd0; audio_r <= 24'sd0; end
            else begin
                audio_l <= {qq[14:0], 9'd0};                // x 512: the full mix (about 1200) is about 0.6 M of the 8.4 M
                audio_r <= {qq[14:0], 9'd0};
                dc <= dc + {{8{qq[16]}}, qq};
            end
        end
    end
endmodule
