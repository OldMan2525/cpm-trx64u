#!/usr/bin/env python3
"""Make the LARGE-core glue of cores/cpm from the tag v0.3.5 of TRX64U-MultiCore (tools/check_large_copies.py rule: 'Copies instead').

  python3 cores/cpm/tools/gen_mono.py [--ref <git checkout of TRX64U-MultiCore that has the tag v0.3.5, default: the tree this core is copied into>] [--check]

WHY v0.3.5 on host 0.3.8 (decision of 2026-12-26): v0.3.5 is the last tag whose host/ can carry a core. From v0.3.6 on host/ is the menu machine alone (T284): top.v has no
layer 2, no expansion port, no engine (e_*) and no cart_fill client, and app_input.v, cart_fill.v, c64_text.v, dfx_decouple.v, pktport_host.v, portlock_clk.v, reu_ddr_map.v and
uci_unit.vhd are gone. sd_stream, crypto and trng are the host's; no large core of v0.3.7 carries them. Of the files both have, av_rgb.v, pix_layer.v, rv_dcache.vhd and
rv_icache.vhd differ from v0.3.5 to v0.3.8 in comments only; hdmi_out.v lost the C64 parts. The newest large-core copy made of the same files, cores/vc20/mono/host of v0.3.7, is
OLDER than this one (no BLING_LED gate, T290 D4) and has the same video files byte for byte. So a copy from a newer tag would lose something and gain nothing. The one gateware
fix since v0.3.5 that matters here, the WiFi UART's slip_encoder.vhd, is in vendor/gideon, which the build reads from the tree, not from the copy.

Reads (read only, out of git: the v0.3.8 tree has no cores/zx) v0.3.5:host/, v0.3.5:cores/zx/mono/{build_mono.tcl,build.sh} and writes, inside cores/cpm:
  mono/host/          this core's own copy of the host files a large core builds from = the live host/ files at rc3 (the ZX Spectrum copy was chosen as the
                      model for the FILE LIST and the two path edits: of the large cores it needs the fewest edits, and its copy is only older than host/, its
                      differences are the missing rc3 changes, T181 hotkeys, T283 D4 registers, T265 AVID pins, not core-specific edits). Edits to the copy:
                      gideon_vhdl.tcl (local VHDL names carry $hd/), overlay.v (the two $readmemh paths point into mono/host/mem/); FROM documents it.
                      host/pins.xdc already holds the AVID pins, so no avid_pins.xdc; host/hdmi_out.v takes the A/V standard from the register (av_std), so no layer2_extra.
  mono/build_mono.tcl, mono/build.sh   cores/zx/mono's, with the core's name, our source list (core_sources.tcl) and no avid_pins.xdc
Every regex edit must match EXACTLY once or the script stops. --check regenerates into a temp dir and diffs against the tree (prints 'gen_mono --check: identical' or 'differs').
"""
import argparse, filecmp, hashlib, os, re, shutil, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
CPM = os.path.normpath(os.path.join(HERE, ".."))
SRC_COMMIT = "c3435dcf6cf15335e6434227eddf563c140d312a"   # tag v0.3.5
BOOTROM = "886c4cff075681ba3df1a55db1cf78de51772815"      # git blob of the core boot ROM (T320); the same file in v0.3.5, v0.3.7 and v0.3.8

# the host files cores/zx/mono/build_mono.tcl reads (its FROM list), taken from host/
FILES = """app_i2c.v app_input.v av_rgb.v bling_io.v bling_keyboard.v bootrom_pkg.vhd c64_text.v c64u_keyboard.v cache_cfg_pkg.vhd cal_seq.v cart_fill.v case_leds.v
cdce_mode.v con_ring.v ddr2_ctrl.v ddr2_lean.v ddr2_pins.xdc ddr2_port.v dfx_decouple.v esp_ctl.v flash_gate.vhd gideon_vhdl.tcl gtp_pins.xdc hdmi_gtp.v hdmi_modes.vh
hdmi_out.v hdmi_timing.v i2s_out.v jtag_dbg.v mode_ctl.v mode_req.v overlay.v pal_ram.v pins.xdc pix_layer.v pktport_host.v portlock_clk.v pseudo_dpram_8x32_x7.vhd
reu_ddr_map.v rv_dbg.v rv_dcache.vhd rv_icache.vhd rvlite_wrapper_dc.vhd tmds_rep.v top.v trx_gain.v trx_tone.v uci_unit.vhd ui_buttons.v ultimate_sys.vhd usb_dpram.vhd
usb_phy.v usb_pins.xdc vic_scaler.v""".split()
DIRS = ["hdmi_enc", "mem"]


def sub1(txt, pat, rep, what, flags=re.S):
    new, n = re.subn(pat, lambda m: rep, txt, flags=flags)
    if n != 1:
        sys.exit("gen_mono: %s: pattern matched %d times (need exactly 1): %s" % (what, n, pat[:70]))
    return new


def rd(p):
    with open(p) as f:
        return f.read()


def wr(p, t):
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w") as f:
        f.write(t)


def edit_gideon(t):
    # local VHDL names (no directory) get $hd/; the vendor ones start with $g/
    lines, n = [], 0
    for ln in t.split("\n"):
        if not ln.lstrip().startswith("#"):
            ln, k = re.subn(r"(?<![/\w$.-])([A-Za-z0-9_]+\.vhd)(?=[ \\\]\n]|$)", r"$hd/\1", ln)
            n += k
        lines.append(ln)
    if n != 10:
        sys.exit("gen_mono: gideon_vhdl.tcl: expected 10 local VHDL names, found %d" % n)
    new = "\n".join(lines)
    return new


# v0.3.4 / v0.3.5 (T290 D2): host/pins.xdc configures the HOST from flash at SPIx2 / 33 MHz. Every large core of v0.3.5 (cores/*/mono/host/pins.xdc) keeps
# the older x1 / CONFIGRATE 16 setting; this copy does the same.
def edit_pins(t):
    t = sub1(t, r"# Configuration from the SPI flash: dual output read .*?# (?=The host's identity goes into)",
             "# Configuration from the SPI flash as Gideon's C64U bitstream (host/c64u.xdc):\n# x1, CCLK 33 MHz. ", "pins config comment")
    t = sub1(t, r"set_property CONFIG_MODE SPIx2 \[current_design\]\nset_property BITSTREAM\.CONFIG\.SPI_BUSWIDTH 2 \[current_design\]\nset_property BITSTREAM\.CONFIG\.CONFIGRATE 33 \[current_design\]\n",
             "set_property CONFIG_MODE SPIx1 [current_design]\nset_property BITSTREAM.CONFIG.CONFIGRATE 16 [current_design]\n", "pins config")
    return t


# v0.3.5 (T239.4.2 P3): host/top.v has the host's true random generator (trng.v, placed by trng.xdc), which no large core of v0.3.5 carries.
# The copy leaves it out: trng_rdata reads 0 (ultimate_sys' default for a design without it).
def edit_top(t):
    t = sub1(t, r"    trng trng \(\.clk\(cpu_clk\), \.rst\(cpu_rst\), \.re\(trng_re\), \.addr\(trng_addr\), \.rdata\(trng_rdata\)\);\n",
             "    assign trng_rdata = 8'h00;     // cores/cpm/tools/gen_mono.py: no TRNG in the large core (trng.v / trng.xdc are the host's)\n", "trng instance")
    return t


def edit_overlay(t):
    t = sub1(t, r'\$readmemh\("mem/ovl_font8\.mem", font8\)', '$readmemh("../cores/cpm/mono/host/mem/ovl_font8.mem", font8)', "font8 path")
    t = sub1(t, r'\$readmemh\("mem/ovl_font12\.mem", font12\)', '$readmemh("../cores/cpm/mono/host/mem/ovl_font12.mem", font12)', "font12 path")
    return t


def edit_tcl(t):
    t = sub1(t, r"\A.*?(?=set part xc7a50tfgg484-1)",
        "# CP/M Plus (cpm-chameleon64) as a LARGE core - one full bitstream of the XC7A50T, no partition (ADR-0065; cores/cpm/PLAN.md). Derived from cores/zx/mono/build_mono.tcl by\n"
        "# cores/cpm/tools/gen_mono.py (flow of cores/zxnext/mono/build_mono.tcl): the host top (mono/host/top.v, the live host/ files of v0.3.5) and layer2_cpm (as the module \"layer2\"\n"
        "# top.v instantiates) in ONE design: no HD.RECONFIGURABLE, no pblocks, no out-of-context checkpoints, no ICAP swap. Pins and timing constraints are the host's own (mono/host/*.xdc,\n"
        "# the A/V port's AVID pins are in host pins.xdc). The core's sources are core_sources.tcl. Nothing under host/ is edited: Vivado's working directory is host/ and this script is read from cores/cpm/mono/.\n"
        "#\n# Environment (all optional):\n#   TRX_BUILD     output directory under host/ (default build_mono)\n#   TRX_STOP      synth | place | route (default route = also writes the bitstream)\n"
        "#   TRX_FEATURES  host blocks: a list of uci, jtag, streams (default \"jtag\": the DFX build's host)\n#   TRX_DEFS      extra Verilog defines for the whole design, space separated\n"
        "# The host files this build reads are this core's OWN COPY in cores/cpm/mono/host/ ($hd; mono/host/FROM says where they come from and what was edited). Where a comment below says host/X, it means mono/host/X.\n", "tcl header")
    t = sub1(t, r"set hd     \.\./cores/zx/mono/host\nset zx     \.\./cores/zx\n", "set hd     ../cores/cpm/mono/host\nset cpm    ../cores/cpm\n", "hd/zx vars")
    t = sub1(t, r"layer 2: layer2_zx\.v becomes", "layer 2: layer2_cpm.v becomes", "l2 comment")
    t = sub1(t, r"set fh \[open \.\./cores/zx/layer2_zx\.v\]", "set fh [open $cpm/layer2_cpm.v]", "l2 open")
    t = sub1(t, r"\[regsub \{module layer2_zx \} \$txt \{module layer2 \} txt\]\nif \{\$n != 1\} \{ error \"layer2_zx\.v: 'module layer2_zx ' not found exactly once\" \}",
             "[regsub {module layer2_cpm } $txt {module layer2 } txt]\nif {$n != 1} { error \"layer2_cpm.v: 'module layer2_cpm ' not found exactly once\" }", "module rename")
    t = sub1(t, r"read_verilog -sv \[list \$zx/rtl/ula\.sv \$zx/rtl/ym2149\.sv\]\nread_verilog \[concat \[list \$zx/gen/t80pa\.v\] \[lsort \[glob \$zx/shared/\*\.v\]\] \[lsort \[glob \$zx/trx/\*\.v\]\] \[list \$bdir/layer2_mono\.v\]\]\n",
             "# the machine (core_sources.tcl: T80 VHDL, text80 / sound / dpram, rtl/trx glue)\nset cpm_out $bdir\nsource $cpm/core_sources.tcl\ncpm_read\nread_verilog $bdir/layer2_mono.v\n", "core sources")
    t = sub1(t, r"read_xdc \.\./cores/zx/mono/avid_pins\.xdc\n", "", "avid_pins")
    t = sub1(t, r"\nopt_design\nopt_design -control_set_merge\n",
             "\n# the Z80's multicycle paths (cells exist after synthesis): cores/cpm/cpm_timing.tcl\nsource $cpm/cpm_timing.tcl\nopt_design\nopt_design -control_set_merge\n", "timing source")
    t = t.replace("zx_mono.bit", "cpm_mono.bit")
    t = t.replace("T164 mono", "cpm mono").replace("T164 WP19b: the ZX Spectrum (48K/128K)", "CP/M Plus")
    if re.search(r"\bzx\b|\$zx|layer2_zx", re.sub(r"#[^\n]*", "", t)):
        sys.exit("gen_mono: build_mono.tcl still mentions zx in code")
    return t


def edit_sh(t):
    t = t.replace("the ZX Spectrum", "CP/M Plus").replace("ZX Spectrum", "CP/M Plus").replace("(T164)", "(cores/cpm/PLAN.md)")
    t = t.replace("zx-mono", "cpm-mono").replace("CORE=zx", "CORE=cpm").replace("cores/zx/", "cores/cpm/").replace("build_mono_zx", "build_mono_cpm").replace("zx_mono", "cpm_mono").replace("zx.cfw", "cpm.cfw")
    if re.search(r"\bzx\b", t):
        sys.exit("gen_mono: build.sh still mentions zx")
    return t


def source(repo, tmp):
    """v0.3.5's host/ and cores/zx/mono out of the git objects of <repo>, unpacked in tmp."""
    git = ["git", "-C", repo]
    if subprocess.run(git + ["cat-file", "-e", SRC_COMMIT + "^{commit}"], capture_output=True).returncode:
        sys.exit("gen_mono: %s has no commit %s (tag v0.3.5): git fetch --no-tags <TRX64U-MultiCore> tag v0.3.5" % (repo, SRC_COMMIT[:8]))
    tar = subprocess.run(git + ["archive", SRC_COMMIT, "host", "cores/zx/mono"], capture_output=True, check=True).stdout
    subprocess.run(["tar", "-x", "-C", tmp], input=tar, check=True)
    b = open(os.path.join(tmp, "host/bootrom_core_pkg.vhd"), "rb").read()
    if hashlib.sha1(b"blob %d\0" % len(b) + b).hexdigest() != BOOTROM:
        sys.exit("gen_mono: host/bootrom_core_pkg.vhd is not the core boot ROM %s" % BOOTROM[:10])
    return tmp


def build(ref, out):
    dst = os.path.join(out, "mono/host")
    if os.path.isdir(dst):
        shutil.rmtree(dst)
    os.makedirs(dst)
    for f in FILES:
        # T320 (MultiCore #392): host/bootrom_pkg.vhd is the HOST's boot ROM (it takes the fast-start marker FTST for a failed fast start and waits for
        # JTAG: Core program = Flash hangs); a large core carries host/bootrom_core_pkg.vhd under the name bootrom_pkg.vhd (= v0.3.0's file, the VC-20's)
        src = "bootrom_core_pkg.vhd" if f == "bootrom_pkg.vhd" else f
        shutil.copy(os.path.join(ref, "host", src), os.path.join(dst, f))
    for d in DIRS:
        shutil.copytree(os.path.join(ref, "host", d), os.path.join(dst, d), ignore=shutil.ignore_patterns("*.diff"))
    wr(os.path.join(dst, "gideon_vhdl.tcl"), edit_gideon(rd(os.path.join(ref, "host/gideon_vhdl.tcl"))))
    wr(os.path.join(dst, "overlay.v"), edit_overlay(rd(os.path.join(ref, "host/overlay.v"))))
    wr(os.path.join(dst, "top.v"), edit_top(rd(os.path.join(ref, "host/top.v"))))
    wr(os.path.join(dst, "pins.xdc"), edit_pins(rd(os.path.join(ref, "host/pins.xdc"))))
    wr(os.path.join(out, "mono/build_mono.tcl"), edit_tcl(rd(os.path.join(ref, "cores/zx/mono/build_mono.tcl"))))
    wr(os.path.join(out, "mono/build.sh"), edit_sh(rd(os.path.join(ref, "cores/zx/mono/build.sh"))))
    os.chmod(os.path.join(out, "mono/build.sh"), 0o755)
    files = sorted(os.path.relpath(os.path.join(r, f), dst) for r, _, fs in os.walk(dst) for f in fs if f != "FROM")
    frm = ("Copy of the host files cores/cpm/mono/build_mono.tcl reads, taken from host/ of TRX64U-MultiCore v0.3.5 at commit %s, made by cores/cpm/tools/gen_mono.py.\n"
           "'Copies instead' (Alex, T164 3a Q1): a change in host/ does not move this core's cache key or its build; a host fix reaches this core only by regenerating this folder\n"
           "from a newer tag on purpose (gen_mono.py SRC_COMMIT; its header says why v0.3.5 stays the source on host 0.3.8), then updating this line. The file list is the one of cores/zx/mono/host (the large core with the fewest edits);\n"
           "the files are host/'s own, NOT the zx copy's (which predates the rc3 host changes: T181 hotkeys, T283 D4 registered window buses, T265 AVID pins in pins.xdc, av_std in hdmi_out.v).\n"
           "Edits to the copies: gideon_vhdl.tcl: the local VHDL names carry $hd/ (set by build_mono.tcl); overlay.v: the two $readmemh paths point into this folder (mem/);\n"
           "top.v: no TRNG instance (trng_rdata 0; trng.v / trng.xdc are the host's, T239.4.2 P3);\n"
           "pins.xdc: flash configuration x1 / CONFIGRATE 16 as every large core of v0.3.5 (host/ has SPIx2 at 33 MHz since T290 D2, for the host only);\n"
           "bootrom_pkg.vhd is host/bootrom_core_pkg.vhd (T320, MultiCore #392: the core's boot ROM; host/bootrom_pkg.vhd is the host's and hangs Core program = Flash).\n"
           "Everything else equals host/ byte for byte (no avid_pins.xdc: host/pins.xdc has the pins; no layer2_extra: no av_v60).\n\nFiles:\n" % SRC_COMMIT) + "\n".join(files) + "\n"
    wr(os.path.join(dst, "FROM"), frm)
    return files


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ref", default=os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..")))
    ap.add_argument("--check", action="store_true")
    a = ap.parse_args()
    src = tempfile.mkdtemp()
    try:
        run(source(a.ref, src), a.check)
    finally:
        shutil.rmtree(src, ignore_errors=True)


def run(ref, check):
    if check:
        tmp = tempfile.mkdtemp()
        try:
            files = build(ref, tmp)
            same = True
            for rel in ["mono/build_mono.tcl", "mono/build.sh", "mono/host/FROM"] + ["mono/host/" + f for f in files]:
                if not os.path.isfile(os.path.join(CPM, rel)) or not filecmp.cmp(os.path.join(tmp, rel), os.path.join(CPM, rel), shallow=False):
                    print("differs: " + rel)
                    same = False
            have = sorted(os.path.relpath(os.path.join(r, f), os.path.join(CPM, "mono/host")) for r, _, fs in os.walk(os.path.join(CPM, "mono/host")) for f in fs if f != "FROM")
            if have != files:
                print("differs: the folder's file list")
                same = False
            print("gen_mono --check: " + ("identical" if same else "differs"))
            sys.exit(0 if same else 1)
        finally:
            shutil.rmtree(tmp, ignore_errors=True)
    files = build(ref, CPM)
    print("gen_mono: wrote mono/host (%d files), mono/build_mono.tcl, mono/build.sh" % len(files))


if __name__ == "__main__":
    main()
