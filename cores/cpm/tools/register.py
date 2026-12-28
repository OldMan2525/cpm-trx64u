#!/usr/bin/env python3
"""Applies the registration of the CP/M core (cores/cpm/app/REGISTRATION.md) to a TRX64U-MultiCore v0.3.10 checkout.

  python3 cores/cpm/tools/register.py [--root <checkout>]

Each edit is matched exactly once (the old text must occur once); an edit whose new text is already there is skipped, so a second run changes nothing.
A text that is found zero or several times stops the run with a non-zero status and nothing is written.
0.3.10 has the machine cores in repositories of their own: the edits of tools/release_notes_mc.py, tools/core_logos/build.py and tests/rtl_check/test_rtl_check.py that
0.3.0 .. 0.3.5 took hung on rows of cores that left the tree; none of them is an input of the build. The branch mc-0.3.5 keeps them."""
import argparse, os, sys

# (file, old, new): `new` contains `old` (an insertion)
EDITS = [
    # the identity word of the register block against the app's id
    ("tools/check_core_id.py",
     '"cores/diag/app/lib/portdiag.cc"),)\n',
     '"cores/diag/app/lib/portdiag.cc"),\n         ("cores/cpm/rtl/trx/cpm_regs.v", "cores/cpm/app/lib/cpm.cc"))\n'),
    # every tracked file of cores/ is in exactly one section (ci/layers_check.sh); a large core is in ignore:
    ("host/layers.txt", "\ncores/diag\n", "\ncores/diag\ncores/cpm\n"),
]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default=os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..")))
    a = ap.parse_args()
    if not os.path.isfile(os.path.join(a.root, "tools/core_move.py")) or os.path.isdir(os.path.join(a.root, "cores/zx")):
        sys.exit("register: %s is not a MultiCore 0.3.10 tree (0.3.5: branch mc-0.3.5)" % a.root)
    texts, rc = {}, 0
    for f, old, new in EDITS:
        with open(os.path.join(a.root, f), encoding="utf-8", newline="") as h:
            t = h.read()
        if new in t:
            print("register: %s: already there" % f)
        elif t.count(old) == 1:
            texts[f] = t.replace(old, new)
            print("register: %s: edited" % f)
        else:
            print("register: %s: FAIL, the old text occurs %d times: %s" % (f, t.count(old), old.strip().splitlines()[0][:60]))
            rc = 1
    if rc:
        return rc
    for f, t in texts.items():
        with open(os.path.join(a.root, f), "w", encoding="utf-8", newline="") as h:
            h.write(t)
    return 0


if __name__ == "__main__":
    sys.exit(main())
