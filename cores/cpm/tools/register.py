#!/usr/bin/env python3
"""Applies the registration of the CP/M core (cores/cpm/app/REGISTRATION.md) to a TRX64U-MultiCore v0.3.5 checkout (written for v0.3.0; every edit applies unchanged to v0.3.4 and v0.3.5).

  python3 cores/cpm/tools/register.py [--root <checkout>] [--no-logos]

Each edit is matched exactly once (the old text must occur once); an edit whose new text is already there is skipped, so a second run changes nothing.
A text that is found zero or several times stops the run with a non-zero status and nothing of that file is written.
Without --no-logos it also tries tools/core_logos/build.py (the contact sheet depends on the number of cores; 0.3.0's own run is red on 'diag', which has no logo)."""
import argparse, os, subprocess, sys

CPM_ROWS = '''    dict(id="cpm", match=("cp/m",), title="CP/M Plus", folder="cpm", files="none", needed="a disk image (A:)",
         sources="cores/cpm/app/lib/cpm.cc; cores/cpm/app/desc.toml"),
'''
# (file, old, new): `new` must contain `old` (an insertion) or replace it
EDITS = [
    ("tools/check_core_id.py",
     '         ("cores/zxnext/trx/zxn_regs.v", "cores/zxnext/app/lib/zxnext.cc"),\n',
     '         ("cores/zxnext/trx/zxn_regs.v", "cores/zxnext/app/lib/zxnext.cc"),\n'
     '         ("cores/cpm/rtl/trx/cpm_regs.v", "cores/cpm/app/lib/cpm.cc"),\n'),
    ("tools/core_logos/build.py",
     '"cpc": "Amstrad CPC",\n',
     '"cpc": "Amstrad CPC",\n        "cpm": "CP/M Plus",\n'),
    ("tools/core_logos/build.py",
     '    elif identity == "cpc":\n        centred_text(draw, "CPC", 83, y_adjust=-2)\n',
     '    elif identity == "cpc":\n        centred_text(draw, "CPC", 83, y_adjust=-2)\n'
     '    elif identity == "cpm":\n        centred_text(draw, "CP/M", 72, y_adjust=-2)\n'),
    ("tools/core_logos/build.py",
     '"coleco", "cpc", "neogeo",',
     '"coleco", "cpc", "cpm", "neogeo",'),
    ("tests/rtl_check/test_rtl_check.py",
     'rc, out = run("check", "--design", os.path.join(ROOT, "host"), "--list", "../cores/apple2/core_sources.tcl",\n',
     'rc, out = run("check", "--design", os.path.join(ROOT, "host"), "--list", "../cores/cpm/app/rtl_check_sources.tcl",\n'
     '              "--top", "layer2_cpm",\n'
     '              "--bus", "layer2_cpm:write=cw_we,read=cw_re,address=cw_addr,data=cw_wdata,response=cw_rdata", "--window", "0x101A0000:0x10000",\n'
     '              "--toml-a", os.path.join(ROOT, "cores", "cpm", "app", "gateware.toml"), "--maps", os.path.join(ROOT, "app", "sdkpkg", "maps"))\n'
     'must(rc == 0 and "10 block(s), 31 properties agree" in out, "cpm: 10 blocks, 31 properties of gateware.toml agree with the RTL of the core window (cpm_regs.v)", out)\n\n'
     'rc, out = run("check", "--design", os.path.join(ROOT, "host"), "--list", "../cores/apple2/core_sources.tcl",\n'),
    ("tools/release_notes_mc.py",
     '         sources="cores/cpc/app/lib/cpc.cc (roms[]); cores/cpc/app/lib/cpc_regs.h (the sizes); coreapp/src/romfind.cc (sets)"),\n',
     '         sources="cores/cpc/app/lib/cpc.cc (roms[]); cores/cpc/app/lib/cpc_regs.h (the sizes); coreapp/src/romfind.cc (sets)"),\n' + CPM_ROWS),
    ("tools/release_notes_mc.py",
     '    "zxnext": "next.img (a whole SD card image)",\n',
     '    "zxnext": "next.img (a whole SD card image)",\n    "cpm": "no ROM files (the disk image A: is the only file)",\n'),
    ("tools/release_notes_mc.py",
     '    "cpc": [\n        "Needs the files of **one model**',
     '    "cpm": [\n        "Needs no ROM files: the boot ROM is in the core. It needs **a disk image** (`CPM3A.IMG`, a whole CP/M Plus system disk) as drive A: (Mount A: in the F1 menu).",\n'
     '    ],\n    "cpc": [\n        "Needs the files of **one model**'),
    ("tools/release_notes_mc.py",
     '    "zxnext": "`.img` (Mount SD image and reset',
     '    "cpm": "`.img` (Mount A:, Mount B:; a CP/M disk image, written back into the file).",\n    "zxnext": "`.img` (Mount SD image and reset'),
]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default=os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..")))
    ap.add_argument("--no-logos", action="store_true")
    a = ap.parse_args()
    texts, rc = {}, 0
    for f, old, new in EDITS:
        p = os.path.join(a.root, f)
        t = texts.get(f)
        if t is None:
            t = texts[f] = open(p, encoding="utf-8").read()
        if new in t:
            print("register: %s: already there: %s" % (f, old.strip().splitlines()[0][:60]))
        elif t.count(old) == 1:
            texts[f] = t.replace(old, new)
            print("register: %s: edited: %s" % (f, old.strip().splitlines()[0][:60]))
        else:
            print("register: %s: FAIL, the old text occurs %d times: %s" % (f, t.count(old), old.strip().splitlines()[0][:60]))
            rc = 1
    if rc:
        return rc
    for f, t in texts.items():
        p = os.path.join(a.root, f)
        if open(p, encoding="utf-8").read() != t:
            open(p, "w", encoding="utf-8").write(t)
    if not a.no_logos:
        r = subprocess.run([sys.executable, "-I", "tools/core_logos/build.py"], cwd=a.root).returncode
        if r:
            print("register: note: core_logos/build.py is red on 'diag' (no logo) in 0.3.0 itself; the contact sheet was not regenerated, which is upstream's state")
    return rc


if __name__ == "__main__":
    sys.exit(main())
