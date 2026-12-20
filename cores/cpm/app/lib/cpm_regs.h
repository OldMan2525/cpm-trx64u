// The CP/M Plus core's register block as the application uses it. Source: cores/cpm/rtl/trx/cpm_regs.v (cores/cpm/REGS.md). Only what the library's operations need: the base's drivers
// (the sector service, the picture, Freeze) take their registers from the descriptor.
#ifndef COREAPP_CPM_REGS_H
#define COREAPP_CPM_REGS_H

// The registers are named by the driver table of the app (drvtab.h, made from the TOML A: cores/cpm/app/gateware.toml and the blocks of the base that sdk.toml names); the offset the
// core's register interface (RegBind, CoreIo rd/wr) takes is the address in the table minus the address of the block "ident", which sits at the start of the core's window.
#include "drvtab.h"
#define CPM_OFS(addr)  ((addr) - DRV_ident_ADDR)

#define CPM_ID0          CPM_OFS(DRV_ident_id_ADDR)                        // "CPM_"
#define CPM_FEAT         CPM_OFS(DRV_cpm_features_feat_ADDR)               // b0 the size registers are in 512 byte sectors
#define CPM_CTRL         CPM_OFS(DRV_cpm_machine_ctrl_ADDR)                // b0 machine reset hold (reset 1), b1 halt (Freeze)
#define CPM_HOLD         DRV_cpm_machine_ctrl_reset_hold_MASK
#define CPM_STATUS       CPM_OFS(DRV_cpm_machine_status_ADDR)              // b0 in reset, b1 held (Freeze), b2 a disk is mounted, b3 a transfer is busy
#define CPM_ST_HELD      DRV_cpm_machine_status_held_MASK
#define CPM_OPTS         CPM_OFS(DRV_cpm_machine_opts_ADDR)                // the Z80's port $94: b2:1 colour, b4:3 joystick keys, b5 fire, b6 chars 80-FF, b7 terminal (settings bound in desc.toml)
#define CPM_SPEED        CPM_OFS(DRV_cpm_machine_speed_ADDR)               // b1:0 Z80 speed: 0 4.2 MHz, 1 8.4 MHz, 2 and 3 16.8 MHz
#define CPM_SWIFT_EN     CPM_OFS(DRV_cpm_machine_swift_en_ADDR)            // b0 the SwiftLink engine is on (reset 1)
#define CPM_SWIFT_BASE   CPM_OFS(DRV_cpm_machine_swift_base_ADDR)          // b1:0 the card's address: 0 $DE00 (IO1), 1 $DF00 (IO2), 2 $D700
#define CPM_VSTD         CPM_OFS(DRV_cpm_vstd_std_ADDR)                   // b0 V60: the idle raster (A/V port standard) at 60 Hz (reset 1), 0 at 50 Hz
#define CPM_FONT_CTRL    CPM_OFS(DRV_cpm_font_ctrl_ADDR)                  // b0 FONT_SEL: the text screen shows the user font RAM (reset 0 = built-in)
#define CPM_FONT_DATA    CPM_OFS(DRV_cpm_font_font_data_ADDR)             // write: store at FONT_ADDR, pointer + 1; read: byte at FONT_ADDR, pointer + 1
#define CPM_FONT_ADDR    CPM_OFS(DRV_cpm_font_font_addr_ADDR)             // 12 bit pointer (char * 16 + row), low byte first
#define CPM_FB_LATEST    CPM_OFS(DRV_cpm_video_fb_latest_ADDR)
#define CPM_FRAME_SEQ    CPM_OFS(DRV_cpm_video_frame_seq_ADDR)
#define CPM_FB_BASE      CPM_OFS(DRV_cpm_video_fb_base_ADDR)
#define CPM_FB_STRIDE    CPM_OFS(DRV_cpm_video_fb_stride_ADDR)
#define CPM_STAGE_BASE   CPM_OFS(DRV_cpm_mem_stage_base_ADDR)              // 32 bit DDR2 byte address of the disk staging sector (default 0x01F00000)
#define CPM_SD_MOUNT     CPM_OFS(DRV_cpm_sd_sd_mount_ADDR)                 // unit u: + 8 * u, b0 an image is present; the size in sectors at +4
#define CPM_MBOX_STATUS  CPM_OFS(DRV_cpm_mbox_mbox_status_ADDR)            // b0 pending, b1 write, b3:2 unit, b7:4 request tag (DONE carries it back in b7:4)
#define CPM_MBOX_LBA     CPM_OFS(DRV_cpm_mbox_mbox_lba_ADDR)
#define CPM_MBOX_DONE    CPM_OFS(DRV_cpm_mbox_mbox_done_ADDR)
#define CPM_MOUSE_DX     CPM_OFS(DRV_cpm_mouse_mouse_dx_ADDR)              // host mouse counters (1C0-1C2): signed x delta, written first
#define CPM_MOUSE_DY     CPM_OFS(DRV_cpm_mouse_mouse_dy_ADDR)              // signed y delta (down positive); this write sends the pair
#define CPM_MOUSE_BTN    CPM_OFS(DRV_cpm_mouse_mouse_btn_ADDR)             // b0 left, b1 right, b2 middle

// the real-time clock (REGS.md): BCD seconds .. weekday (0 = Sunday), then a write to COMMIT hands the time to the Z80's ports $F0-$F8
#define CPM_RTC_SEC     CPM_OFS(DRV_cpm_rtc_rtc_sec_ADDR)
#define CPM_RTC_MIN     CPM_OFS(DRV_cpm_rtc_rtc_min_ADDR)
#define CPM_RTC_HOUR    CPM_OFS(DRV_cpm_rtc_rtc_hour_ADDR)
#define CPM_RTC_DAY     CPM_OFS(DRV_cpm_rtc_rtc_day_ADDR)
#define CPM_RTC_MONTH   CPM_OFS(DRV_cpm_rtc_rtc_month_ADDR)
#define CPM_RTC_YEAR    CPM_OFS(DRV_cpm_rtc_rtc_year_ADDR)
#define CPM_RTC_WDAY    CPM_OFS(DRV_cpm_rtc_rtc_wday_ADDR)
#define CPM_RTC_COMMIT   CPM_OFS(DRV_cpm_rtc_rtc_commit_ADDR)

// the DDR2 window (offsets from 0x01000000): the frame buffers (four buffers 1 MiB apart, 640 x 400 RGB565) at +0, the disk staging sector at +0xF00000 (the Z80's 16 MB RAM is outside the window, at 0x02000000)
#define CPM_W_FB         0x000000u
#define CPM_W_STAGE      0xF00000u

#endif
