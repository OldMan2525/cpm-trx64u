// CP/M Plus (omnicron-c64/cpm-chameleon64, cores/cpm/rtl/NOTICE) as the layer-2 module of a LARGE core. Same ports as every core (contract/layer2_ports.txt); started from
// cores/zx/layer2_zx.v (tools/gen_layer2.py, now retired: this file is maintained by hand and checked by tools/check_ports.py).
// Wiring (step 7 of cores/cpm/PLAN.md):
//   cpu_clk  cpm_machine (Z80, memory cache on c_*, text80, sound, SIO facade), cpm_sd (disks $B0-$BA on the mailbox), cpm_regs (cw_* window), cpm_pixw (frame writer on e_*)
//   sys_clk  cpm_swift (SwiftLink engine, drives SLOT_*), joined to the machine by cpm_swift_cdc (FIFOs, status, settings with a 3-sample stability filter)
//   mclk     the 48 kHz audio: held in cpu_clk, handed over by a toggle (the circuit of zxn_audio.v); audio_sample_en is not needed (the samples stay stable for 2083 clocks)
// Reset: the machine is held by cpu_rst | the register block's CTRL b0 (reset hold, set at power-up, released by the app) | the app's core_reset_req. Freeze (c64_halt_req,
// mc_halt_s[1], machine_ctl[1], CTRL b1) stops the Z80 only (cpm_machine hold); video and sound run, c64_halted answers when the frame writer and the disk are quiet.
`timescale 1ns / 1ps
module layer2_cpm #(
    parameter [25:0] REU_BASE = 26'h0800000
) (
    input  wire IEC_ATN_I,
    output wire IEC_ATN_O,
    input  wire IEC_CLOCK_I,
    output wire IEC_CLOCK_O,
    input  wire IEC_DATA_I,
    output wire IEC_DATA_O,
    output wire SLOT_ADDRDIR,
    output wire SLOT_ADDROEn,
    output wire SLOT_BA,
    input  wire [7:0] SLOT_DATA,
    output wire SLOT_DATADIR,
    output wire SLOT_DATAOEn,
    input  wire SLOT_DMAn,
    output wire SLOT_DOTCLK,
    input  wire SLOT_EXROMn,
    input  wire SLOT_GAMEn,
    output wire SLOT_IO1n,
    output wire SLOT_IO2n,
    input  wire SLOT_IRQn,
    input  wire SLOT_NMIn,
    output wire SLOT_PHI2,
    output wire SLOT_ROMHn,
    output wire SLOT_ROMLn,
    input  wire SLOT_RST_I,
    output wire [15:0] ap_addr,
    input  wire ap_gnt,
    output wire ap_req,
    output wire [7:0] ap_wdata,
    input  wire app_cart_force_tgl,
    input  wire app_cart_kill_tgl,
    input  wire app_pause,
    input  wire [5:0] app_s2,
    input  wire app_stop,
    output wire signed [23:0] audio_l,
    output wire signed [23:0] audio_r,
    input  wire audio_sample_en,
    input  wire [7:0] bus_m_s2,
    output wire c64_atn_o,
    output wire c64_ce,
    output wire c64_clk_o,
    output wire c64_data_o,
    input  wire c64_freeze,
    input  wire c64_gclk,
    input  wire c64_halt_req,
    output wire c64_halted,
    input  wire [4:0] c64_joy1,
    input  wire [4:0] c64_joy2,
    input  wire [63:0] c64_keys,
    output wire [4:0] c64_leds,
    input  wire c64_restore,
    output wire [26:0] c_addr,
    output wire [2:0] c_cmd,
    output wire c_en,
    input  wire [127:0] c_rd_data,
    input  wire c_rd_valid,
    input  wire c_rdy,
    output wire [127:0] c_wdf_data,
    output wire [15:0] c_wdf_mask,
    input  wire c_wdf_rdy,
    output wire c_wdf_wren,
    output wire cart_active,
    input  wire [7:0] cart_type_s2,
    input  wire core_reset_req,
    input  wire cpu_clk,
    input  wire cpu_rst,
    input  wire [9:0] cram_addr,
    output wire [3:0] cram_rdata,
    output wire cw_ack,
    input  wire [16:0] cw_addr,
    output wire cw_irq,
    output wire [7:0] cw_rdata,
    input  wire cw_re,
    input  wire [7:0] cw_wdata,
    input  wire cw_we,
    output wire [7:0] d7ff_data,
    output wire d7ff_ev,
    input  wire [23:0] dbg_addr,
    output wire dbg_ev,
    output wire dbg_own,
    input  wire dbg_re,
    output wire dbg_stop,
    input  wire dbg_trx_sel,
    input  wire [31:0] dbg_wdata,
    input  wire dbg_we,
    input  wire [63:0] ddr_cal,
    input  wire ddr_calib,
    input  wire [15:0] dma_addr,
    input  wire dma_bus,
    output wire dma_done_tgl,
    output wire [7:0] dma_rdata_q,
    input  wire dma_req_tgl,
    input  wire dma_rom,
    input  wire [7:0] dma_wdata,
    input  wire dma_we,
    output wire [255:0] drive_dbg,
    output wire [2:0] drive_leds_n,
    output wire [25:0] drv_addr,
    output wire [3:0] drv_be,
    input  wire drv_c64_rst_n,
    input  wire drv_c64_stop,
    output wire drv_clk_o,
    output wire drv_data_o,
    input  wire [127:0] drv_done_rdata,
    input  wire drv_done_tgl,
    input  wire [1:0] drv_halt_s,
    output wire drv_io_ack,
    input  wire [23:0] drv_io_addr,
    output wire drv_io_nc,
    input  wire drv_io_rd,
    output wire [7:0] drv_io_rdata,
    input  wire [7:0] drv_io_wdata,
    input  wire drv_io_wr,
    input  wire drv_t16,
    input  wire drv_t1k,
    input  wire drv_t4,
    output wire drv_tgl,
    output wire [31:0] drv_wdata,
    output wire drv_we,
    output wire [26:0] e_addr,
    output wire [2:0] e_cmd,
    output wire e_en,
    input  wire e_rd_valid,
    input  wire e_rdy,
    output wire [127:0] e_wdf_data,
    output wire [15:0] e_wdf_mask,
    output wire e_wdf_wren,
    output wire gate_frz,
    output wire gcr_io_ack,
    input  wire [23:0] gcr_io_addr,
    output wire gcr_io_nc,
    input  wire gcr_io_rd,
    output wire [7:0] gcr_io_rdata,
    input  wire [7:0] gcr_io_wdata,
    input  wire gcr_io_wr,
    input  wire iec_port_off,
    input  wire iec_rst_n_cpu,
    input  wire [4:0] machine_ctl,
    input  wire [1:0] mc_halt_s,
    input  wire mclk,
    input  wire mclk_rst,
    output wire [3:0] pix_color,
    output wire [9:0] pix_x,
    output wire [8:0] pix_y,
    input  wire [15:0] port_addr,
    input  wire port_req,
    input  wire port_rom,
    input  wire [7:0] port_wdata,
    input  wire port_we,
    input  wire px_ev_flip,
    input  wire px_ev_vsync,
    input  wire [7:0] px_rdata,
    output wire px_re,
    output wire px_we,
    output wire [7:0] ram_rdata,
    output wire [23:0] reu_cmd_addr,
    input  wire reu_cmd_ready,
    output wire reu_cmd_valid,
    output wire reu_cmd_we,
    input  wire [15:0] reu_rdata,
    input  wire reu_rdata_valid,
    input  wire [3:0] reu_s2,
    output wire [15:0] reu_wdata,
    output wire [1:0] reu_wdata_we,
    input  wire sid2x_clk,
    input  wire [15:0] sid_base,
    input  wire [3:0] sid_digi,
    input  wire [31:0] sid_gains,
    input  wire [31:0] sid_gains2,
    input  wire [4:0] sid_lv_addr,
    output wire [7:0] sid_lv_data,
    input  wire [15:0] sid_mask,
    input  wire [1:0] sid_res,
    input  wire [2:0] sid_split,
    input  wire [1:0] sid_waves,
    input  wire [11:0] sidcv_addr,
    input  wire [7:0] sidcv_wdata,
    input  wire sidcv_we,
    output wire [15:0] slot_a,
    output wire slot_ahi_t,
    output wire [7:0] slot_d_o,
    output wire slot_d_t,
    output wire slot_rst_o,
    output wire slot_rw,
    input  wire smp_en,
    output wire [26:0] smp_f_addr,
    input  wire [31:0] smp_f_data,
    input  wire smp_f_done_tgl,
    output wire smp_f_tgl,
    input  wire [25:0] snp_addr,
    input  wire [3:0] snp_be,
    input  wire [7:0] snp_dack_tag,
    input  wire snp_rack,
    input  wire [7:0] snp_rack_tag,
    input  wire [31:0] snp_rdata,
    input  wire snp_req,
    input  wire snp_rwn,
    input  wire [7:0] snp_tag,
    input  wire [31:0] snp_wdata,
    input  wire stop_tgl,
    input  wire sys_clk,
    input  wire sys_rst,
    output wire [31:0] trx_j_rdata,
    output wire trx_j_rvalid,
    input  wire [7:0] turbo_en,
    input  wire [7:0] turbo_prefer,
    input  wire turbo_upd,
    output wire [15:0] tx_view,
    input  wire adc_bclk,
    input  wire adc_lrck,
    input  wire adc_sdo,
    input  wire c2n_motor_i,
    output wire c2n_motor_en,
    output wire c2n_motor_o,
    input  wire c2n_read_i,
    output wire c2n_read_en,
    output wire c2n_read_o,
    input  wire c2n_sense_i,
    output wire c2n_sense_o,
    input  wire c2n_write_i,
    output wire c2n_write_en,
    output wire c2n_write_o,
    input  wire [31:0] host_caps,
    input  wire [3:0] paddle_cmp_i,
    output wire paddle_adj_en,
    output wire paddle_adj_o,
    output wire paddle_dis_en,
    output wire paddle_dis_o,
    output wire [7:0] pp_data,
    output wire pp_eof,
    input  wire pp_grant,
    input  wire pp_ready,
    output wire pp_req,
    output wire pp_valid,
    output wire sid_sock1_n,
    output wire sid_sock2_n,
    output wire sid_sock_addr,
    input  wire ui_clk,
    input  wire ui_rst,
    input  wire [31:0] usr_access,
    input  wire [1:0] vmode_sys,
    output wire [9:0] win_cram_addr,
    output wire win_cram_use,
    output wire [15:0] win_port_addr,
    output wire win_port_rom,
    output wire win_port_use,
    output wire [7:0] win_port_wdata,
    output wire win_port_we
);

    // ------------------------------------------------------------------ reset, hold
    // sys_clk / mclk-domain requests into cpu_clk by 2-flop synchronisers
    (* ASYNC_REG = "TRUE" *) reg [1:0] rq_s = 2'b11;
    (* ASYNC_REG = "TRUE" *) reg [1:0] hl_s = 2'b00;
    always @(posedge cpu_clk) begin
        rq_s <= {rq_s[0], core_reset_req};
        hl_s <= {hl_s[0], c64_halt_req | mc_halt_s[1] | machine_ctl[1]};
    end
    wire [7:0] ctrl;
    wire       mrst = cpu_rst | rq_s[1] | ctrl[0];             // the machine's reset
    reg        hold_q = 1'b0;
    always @(posedge cpu_clk) hold_q <= (hl_s[1] | ctrl[1]) & ~mrst;   // a reset takes the hold away (the menu's Reset works while frozen)
    // the SIO FIFOs are reset on both sides together: the cpu side's reset is stretched by 64 clocks, the sys side takes it through a 2-flop synchroniser
    reg  [6:0] rx_str = 7'd0;
    wire       frst_c = mrst | (rx_str != 7'd0);
    always @(posedge cpu_clk) rx_str <= mrst ? 7'd64 : (rx_str != 7'd0) ? rx_str - 7'd1 : 7'd0;
    (* ASYNC_REG = "TRUE" *) reg [1:0] frst_s = 2'b11;
    always @(posedge sys_clk) frst_s <= {frst_s[0], frst_c};
    wire       frst_sys = sys_rst | frst_s[1];

    // ------------------------------------------------------------------ the machine
    wire        sio_tx_wr, sio_rx_rd, sio_dtr, sio_rts, sio_rst;
    wire  [7:0] sio_tx_data, sio_rx_data;
    wire  [3:0] sio_baud;
    wire        sio_tx_room, sio_rx_avail, sio_tx_empty_all, sio_dcd, sio_dsr, sio_cts, sio_present;
    wire        sd_cs, sd_wr, sd_rd_end, b_req, b_we, b_ack;
    wire  [3:0] sd_a;
    wire  [7:0] sd_wdata, sd_rdata;
    wire [31:0] b_addr;
    wire [127:0] b_wdata, b_rdata;
    wire [15:0] b_wen;
    wire        pix_ce, vid_hblank, vid_vblank, vid_vpulse, vid_hs, vid_vs, vid_fg, audio_smp, m_led;
    wire  [5:0] vid_r, vid_g, vid_b;
    wire  [9:0] vid_x;
    wire  [8:0] vid_y;
    wire signed [23:0] m_audio_l, m_audio_r;
    wire  [7:0] opts;
    wire  [1:0] speed;
    wire [55:0] rtc;                     // cpm_regs -> cpm_machine, both cpu_clk: no crossing
    wire        rtc_set;
    wire        font_sel, font_we;                // cpm_regs -> text80's user font RAM (inside cpm_machine), both cpu_clk
    wire        v60_c;                            // cpm_regs VSTD b0 (cpu_clk) -> the idle raster (sys_clk)
    wire [11:0] font_addr;
    wire  [7:0] font_din, font_q;
    wire        ms_strobe;
    wire  [8:0] ms_dx, ms_dy;
    wire  [2:0] ms_btn;
    cpm_machine #(.RAM_BASE(32'h02000000)) cpm (   // ROM_FILE: the default in cpm_machine.v, which core_sources.tcl patches to an absolute path
        .clk(cpu_clk), .rst(mrst), .speed(speed), .hold(hold_q), .opts(opts), .font_sel(font_sel), .font_we(font_we), .font_addr(font_addr), .font_din(font_din), .font_q(font_q), .rtc_in(rtc), .rtc_set(rtc_set),
        .c64_keys(c64_keys), .c64_joy1(c64_joy1), .c64_joy2(c64_joy2), .ms_strobe(ms_strobe), .ms_dx(ms_dx), .ms_dy(ms_dy), .ms_btn(ms_btn),
        .ui_clk(ui_clk), .ui_rst(ui_rst), .c_addr(c_addr), .c_cmd(c_cmd), .c_en(c_en), .c_rdy(c_rdy), .c_wdf_data(c_wdf_data), .c_wdf_mask(c_wdf_mask),
        .c_wdf_wren(c_wdf_wren), .c_rd_data(c_rd_data), .c_rd_valid(c_rd_valid),
        .b_req(b_req), .b_we(b_we), .b_addr(b_addr), .b_wdata(b_wdata), .b_wen(b_wen), .b_rdata(b_rdata), .b_ack(b_ack),
        .sio_tx_wr(sio_tx_wr), .sio_tx_data(sio_tx_data), .sio_rx_rd(sio_rx_rd), .sio_dtr(sio_dtr), .sio_rts(sio_rts), .sio_baud(sio_baud), .sio_rst(sio_rst),
        .sio_tx_room(sio_tx_room), .sio_rx_data(sio_rx_data), .sio_rx_avail(sio_rx_avail), .sio_tx_empty_all(sio_tx_empty_all),
        .sio_dcd(sio_dcd), .sio_dsr(sio_dsr), .sio_cts(sio_cts), .sio_present(sio_present),
        .sd_cs(sd_cs), .sd_a(sd_a), .sd_wr(sd_wr), .sd_rd_end(sd_rd_end), .sd_wdata(sd_wdata), .sd_rdata(sd_rdata),
        .pix_ce(pix_ce), .vid_r(vid_r), .vid_g(vid_g), .vid_b(vid_b), .vid_hs(vid_hs), .vid_vs(vid_vs), .vid_hblank(vid_hblank), .vid_vblank(vid_vblank),
        .vid_vpulse(vid_vpulse), .vid_fg(vid_fg), .vid_x(vid_x), .vid_y(vid_y),
        .audio_smp(audio_smp), .audio_l(m_audio_l), .audio_r(m_audio_r), .led(m_led));

    // ------------------------------------------------------------------ disks, register window
    wire        sd_busy, mb_pend, mb_wr, mb_ack;
    wire  [1:0] mb_unit;
    wire [31:0] mb_lba, stage_base, st_reads, st_writes;
    wire  [3:0] mb_seq, mnt;
    wire [127:0] sizes;
    wire  [7:0] st_last;
    cpm_sd sdisk (.clk(cpu_clk), .rst(mrst), .sd_cs(sd_cs), .sd_a(sd_a), .sd_wr(sd_wr), .sd_rd_end(sd_rd_end), .sd_wdata(sd_wdata), .sd_rdata(sd_rdata),
        .mnt(mnt), .sizes(sizes), .stage_base(stage_base),
        .mb_pend(mb_pend), .mb_wr(mb_wr), .mb_unit(mb_unit), .mb_lba(mb_lba), .mb_seq(mb_seq), .mb_ack(mb_ack),
        .b_req(b_req), .b_we(b_we), .b_addr(b_addr), .b_wdata(b_wdata), .b_wen(b_wen), .b_rdata(b_rdata), .b_ack(b_ack),
        .busy(sd_busy), .st_reads(st_reads), .st_writes(st_writes), .st_last_cmd(st_last));

    wire        swift_en;
    wire  [1:0] swift_base;
    wire        pw_quiet, pw_frame_tgl;
    wire  [7:0] fb_latest, fb_seq;
    wire [15:0] fb_over;
    wire [31:0] fb_base, fb_stride;
    reg         pw_tgl_q = 1'b0, mbp_q = 1'b0;
    always @(posedge cpu_clk) begin pw_tgl_q <= pw_frame_tgl; mbp_q <= mb_pend; end
    reg  [15:0] frames = 16'd0;                                 // the machine's 70 Hz counter (low 16 bits), for the app
    always @(posedge cpu_clk) if (vid_vpulse) frames <= frames + 16'd1;
    // the regs' b0 "machine in reset" reports the reset hold and the requests, b1 the halted state
    wire        halted_c = hold_q & pw_quiet & ~sd_busy;
    cpm_regs regs (.clk(cpu_clk), .we(cw_we), .re(cw_re), .addr(cw_addr), .wdata(cw_wdata), .rdata(cw_rdata), .ack(cw_ack), .irq(cw_irq),
        .build(usr_access), .ddr_cal(ddr_cal), .px_we(px_we), .px_re(px_re), .px_rdata(px_rdata),
        .ev_vsync(px_ev_vsync), .ev_flip(px_ev_flip), .ev_frame(pw_frame_tgl ^ pw_tgl_q), .ev_block(mb_pend & ~mbp_q),
        .v60(v60_c), .font_sel(font_sel), .font_we(font_we), .font_addr(font_addr), .font_din(font_din), .font_q(font_q),
        .ctrl(ctrl), .opts(opts), .speed(speed), .swift_en(swift_en), .swift_base(swift_base), .status_in({halted_c, mrst}), .frames(frames), .rtc(rtc), .rtc_set(rtc_set),
        .fb_latest(fb_latest), .fb_seq(fb_seq), .fb_over(fb_over), .fb_base(fb_base), .fb_stride(fb_stride), .stage_base(stage_base),
        .mnt(mnt), .sizes(sizes), .mb_pend(mb_pend), .mb_wr(mb_wr), .mb_unit(mb_unit), .mb_lba(mb_lba), .mb_seq(mb_seq), .mb_ack(mb_ack),
        .sd_busy(sd_busy), .st_reads(st_reads), .st_writes(st_writes), .st_last_cmd(st_last),
        .ms_strobe(ms_strobe), .ms_dx(ms_dx), .ms_dy(ms_dy), .ms_btn(ms_btn));

    // ------------------------------------------------------------------ picture -> DDR2 (e_*)
    cpm_pixw pixw (.clk(cpu_clk), .rst(mrst), .pix_ce(pix_ce), .vid_r(vid_r), .vid_g(vid_g), .vid_b(vid_b), .hblank(vid_hblank), .vblank(vid_vblank),
        .quiet(pw_quiet), .frame_tgl(pw_frame_tgl), .latest(fb_latest), .seq(fb_seq), .overruns(fb_over), .fb_base(fb_base), .fb_stride(fb_stride),
        .ui_clk(ui_clk), .ui_rst(ui_rst), .e_addr(e_addr), .e_cmd(e_cmd), .e_en(e_en), .e_rdy(e_rdy), .e_wdf_data(e_wdf_data), .e_wdf_mask(e_wdf_mask),
        .e_wdf_wren(e_wdf_wren));

    // ------------------------------------------------------------------ SwiftLink: machine (cpu_clk) <-> engine (sys_clk) <-> expansion port
    wire        s_en, s_dtr, s_rts, s_tx_wr, s_tx_room, s_rx_rd, s_rx_avail, s_tx_empty_all, s_dcd, s_dsr, s_cts, s_present;
    wire  [1:0] s_base;
    wire  [3:0] s_baud;
    wire  [7:0] s_tx_data, s_rx_data;
    cpm_swift_cdc sdc (.cpu_clk(cpu_clk), .cpu_rst(frst_c), .sys_clk(sys_clk), .sys_rst(frst_sys),
        .c_en(swift_en), .c_base_sel(swift_base), .c_baud(sio_baud), .c_dtr(sio_dtr), .c_rts(sio_rts),
        .c_tx_wr(sio_tx_wr), .c_tx_data(sio_tx_data), .c_tx_room(sio_tx_room),
        .c_rx_rd(sio_rx_rd), .c_rx_data(sio_rx_data), .c_rx_avail(sio_rx_avail), .c_tx_empty_all(sio_tx_empty_all),
        .c_dcd(sio_dcd), .c_dsr(sio_dsr), .c_cts(sio_cts), .c_present(sio_present),
        .s_en(s_en), .s_base_sel(s_base), .s_baud(s_baud), .s_dtr(s_dtr), .s_rts(s_rts),
        .s_tx_wr(s_tx_wr), .s_tx_data(s_tx_data), .s_tx_room(s_tx_room),
        .s_rx_rd(s_rx_rd), .s_rx_data(s_rx_data), .s_rx_avail(s_rx_avail), .s_tx_empty_all(s_tx_empty_all),
        .s_dcd(s_dcd), .s_dsr(s_dsr), .s_cts(s_cts), .s_present(s_present));
    cpm_swift swift (.clk(sys_clk), .rst(frst_sys), .en(s_en), .base_sel(s_base), .baud_code(s_baud), .dtr(s_dtr), .rts(s_rts),
        .tx_wr(s_tx_wr), .tx_data(s_tx_data), .tx_room(s_tx_room), .rx_rd(s_rx_rd), .rx_data(s_rx_data), .rx_avail(s_rx_avail), .tx_empty_all(s_tx_empty_all),
        .dcd(s_dcd), .dsr(s_dsr), .cts(s_cts), .present(s_present),
        .phi2(SLOT_PHI2), .dotclk(SLOT_DOTCLK), .io1_n(SLOT_IO1n), .io2_n(SLOT_IO2n), .roml_n(SLOT_ROMLn), .romh_n(SLOT_ROMHn), .ba(SLOT_BA),
        .addr(slot_a), .ahi_t(slot_ahi_t), .rw(slot_rw), .d_o(slot_d_o), .d_t(slot_d_t), .adir(SLOT_ADDRDIR), .aoen_n(SLOT_ADDROEn),
        .ddir(SLOT_DATADIR), .doen_n(SLOT_DATAOEn), .rst_o(slot_rst_o), .d_i(SLOT_DATA), .irq_n(SLOT_IRQn), .nmi_n(SLOT_NMIn));

    // ------------------------------------------------------------------ audio: cpu_clk samples to mclk (toggle, 3-flop detect; the held values are stable for ~2083 clocks)
    reg signed [23:0] sl = 24'sd0, sr = 24'sd0;
    reg               a_tgl = 1'b0;
    always @(posedge cpu_clk) if (audio_smp) begin sl <= m_audio_l; sr <= m_audio_r; a_tgl <= ~a_tgl; end
    (* ASYNC_REG = "TRUE" *) reg [2:0] a_s = 3'b000;
    reg signed [23:0] au_l = 24'sd0, au_r = 24'sd0;
    always @(posedge mclk) begin
        a_s <= {a_s[1:0], a_tgl};
        if (a_s[2] != a_s[1]) begin au_l <= sl; au_r <= sr; end
    end
    assign audio_l = au_l;
    assign audio_r = au_r;

    // ------------------------------------------------------------------ Freeze answer, LEDs (to sys_clk by 2 flops)
    (* ASYNC_REG = "TRUE" *) reg [1:0] hlt_s = 2'b00, run_s = 2'b00, act_s = 2'b00;
    always @(posedge sys_clk) begin
        hlt_s <= {hlt_s[0], halted_c};
        run_s <= {run_s[0], ~mrst & ~hold_q};
        act_s <= {act_s[0], sd_busy};
    end
    assign c64_halted = hlt_s[1];
    assign c64_leds = {4'b0000, run_s[1]};
    assign drive_leds_n = {2'b11, ~act_s[1]};                 // bit 0: disk activity

    // The idle raster the host's A/V port (av_rgb) and its scaler lock to, never stopped, colour 0 (zxn_core.v's dummy raster). av_rgb runs the A/V port
    // at 60 Hz only when this raster has fewer than 288 lines (T259 D38; a constant pix_y 0 leaves it at its 312-line start value: 50 Hz, menu cut, C64U test
    // 2026-12-19). One dot = 4 sys_clk; 60 Hz: 501 x 263 (2004 x 263 sys_clk = 59.82 Hz), 50 Hz: 504 x 312 (2016 x 312 = 50.12 Hz); 10 bit counters.
    // The bit is the app's own register VSTD (0B4 b0, "Video system"), not vmode_sys (rix-multicore-management notes/large-core-60hz-menu-recipe.md).
    (* ASYNC_REG = "TRUE" *) reg [1:0] v60_s = 2'b11;
    reg [1:0] r_ph = 2'd0;
    reg [9:0] r_dx = 10'd0, r_dy = 10'd0;
    always @(posedge sys_clk) begin
        v60_s <= {v60_s[0], v60_c};
        r_ph <= r_ph + 2'd1;
        if (r_ph == 2'd3) begin
            if (r_dx == (v60_s[1] ? 10'd500 : 10'd503)) begin
                r_dx <= 10'd0;
                r_dy <= (r_dy >= (v60_s[1] ? 10'd262 : 10'd311)) ? 10'd0 : r_dy + 10'd1;
            end else r_dx <= r_dx + 10'd1;
        end
    end
    assign pix_color = 4'd0;
    assign pix_x = r_dx;
    assign pix_y = r_dy[8:0];
    assign dma_done_tgl = 1'b0;
    assign dma_rdata_q = 8'd0;
    assign ram_rdata = 8'd0;
    assign trx_j_rdata = 32'd0;
    assign trx_j_rvalid = 1'b1;         // the JTAG read of the TRX window completes at once (the decoupler's value)
    assign win_port_addr = 16'd0;
    assign win_port_rom = 1'b0;
    assign win_port_use = 1'b0;
    assign win_port_wdata = 8'd0;
    assign win_port_we = 1'b0;

    // the 1541 and the serial bus do not exist here (IEC is phase 3): the windows of the application answer at once with 0
    reg drv_ack_r = 1'b0, gcr_ack_r = 1'b0;
    always @(posedge cpu_clk) begin
        drv_ack_r <= drv_io_rd | drv_io_wr;
        gcr_ack_r <= gcr_io_rd | gcr_io_wr;
    end
    assign drv_io_ack = drv_ack_r;
    assign gcr_io_ack = gcr_ack_r;
    assign drv_io_rdata = 8'd0;
    assign gcr_io_rdata = 8'd0;
    assign drv_io_nc = 1'b0;
    assign gcr_io_nc = 1'b0;
    assign drv_tgl = 1'b0;
    assign drv_addr = 26'd0;
    assign drv_be = 4'd0;
    assign drv_we = 1'b0;
    assign drv_wdata = 32'd0;
    assign drv_clk_o = 1'b1;
    assign drv_data_o = 1'b1;
    assign drive_dbg = 256'd0;
    assign c64_atn_o = 1'b1;
    assign c64_clk_o = 1'b1;
    assign c64_data_o = 1'b1;
    assign IEC_ATN_O = 1'b0;
    assign IEC_CLOCK_O = 1'b0;
    assign IEC_DATA_O = 1'b0;

    // idle values of everything the CP/M core does not use yet (the decoupler's values, top.v)
    assign ap_addr = 'd0;
    assign ap_req = 'd0;
    assign ap_wdata = 'd0;
    // (the SLOT_* / slot_* outputs are cpm_swift's)
    assign c64_ce = 1'b1;
    assign cart_active = 'd0;
    assign cram_rdata = 'd0;
    assign d7ff_data = 'd0;
    assign d7ff_ev = 'd0;
    assign dbg_ev = 'd0;
    assign dbg_own = 'd0;
    assign dbg_stop = 'd0;
    assign gate_frz = 1'b1;
    assign reu_cmd_addr = 'd0;
    assign reu_cmd_valid = 'd0;
    assign reu_cmd_we = 'd0;
    assign reu_wdata = 'd0;
    assign reu_wdata_we = 'd0;
    assign sid_lv_data = 'd0;
    assign smp_f_addr = 'd0;
    assign smp_f_tgl = 'd0;
    assign tx_view = 'd0;
    // T103 contract v2: pins and the packet port, tied off (outputs idle, pads released, sockets deselected)
    assign c2n_motor_en = 1'b0;
    assign c2n_motor_o = 1'b0;
    assign c2n_read_en = 1'b0;
    assign c2n_read_o = 1'b0;
    assign c2n_sense_o = 1'b0;
    assign c2n_write_en = 1'b0;
    assign c2n_write_o = 1'b0;
    assign paddle_adj_en = 1'b0;
    assign paddle_adj_o = 1'b0;
    assign paddle_dis_en = 1'b0;
    assign paddle_dis_o = 1'b0;
    assign pp_data = 8'd0;
    assign pp_eof = 1'b0;
    assign pp_req = 1'b0;
    assign pp_valid = 1'b0;
    assign sid_sock1_n = 1'b1;
    assign sid_sock2_n = 1'b1;
    assign sid_sock_addr = 1'b0;
    assign win_cram_addr = 'd0;
    assign win_cram_use = 'd0;

endmodule
