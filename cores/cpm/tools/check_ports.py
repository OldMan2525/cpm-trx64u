#!/usr/bin/env python3
"""Proves cores/cpm/layer2_cpm.v is a legal layer-2 top.

  python3 cores/cpm/tools/check_ports.py [--ref <TRX checkout, default: the tree this core is copied into>]

  1. the module header's ports (direction, signedness, width, name) equal contract/layer2_ports.txt of the reference tree, line for line
     (the reading is tools/contract_ports.py's own ports()). Both come out of the git tag v0.3.5, the host copy's source: 0.3.10 has no contract/ and no contract_ports.py;
  2. every output port is driven exactly once: one `assign <name>` (whole or bit/part select counted per statement) or one instance connection `.x(<name>)`;
     an output driven twice, or never, fails.
"""
import argparse, os, re, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
TAG_COMMIT = "c3435dcf6cf15335e6434227eddf563c140d312a"   # tag v0.3.5 (tools/gen_mono.py SRC_COMMIT)
L2 = os.path.normpath(os.path.join(HERE, "..", "layer2_cpm.v"))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ref", default=os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..")))
    a = ap.parse_args()

    def show(path):
        r = subprocess.run(["git", "-C", a.ref, "show", TAG_COMMIT + ":" + path], capture_output=True, text=True)
        if r.returncode:
            sys.exit("check_ports: no v0.3.5:%s in %s (git fetch --no-tags <TRX64U-MultiCore> tag v0.3.5)" % (path, a.ref))
        return r.stdout
    cp = {"__name__": "contract_ports", "__file__": os.path.join(a.ref, "tools/contract_ports.py")}
    exec(compile(show("tools/contract_ports.py"), "contract_ports.py", "exec"), cp)
    got = cp["ports"](L2)
    want = sorted(l for l in show("contract/layer2_ports.txt").split("\n") if l.strip() and not l.startswith("#"))
    bad = []
    norm = lambda l: re.sub(r"\s+", " ", l.strip())
    g, w = {norm(x) for x in got}, {norm(x) for x in want}
    for x in sorted(w - g):
        bad.append("missing or different: " + x)
    for x in sorted(g - w):
        bad.append("not in the contract: " + x)
    src = open(L2).read()
    src = re.sub(r"//[^\n]*", "", src)
    src = re.sub(r"/\*.*?\*/", "", src, flags=re.S)
    m = re.search(r"\bmodule\s+\w+\s*(#\s*\((?:[^()]|\([^()]*\))*\)\s*)?\((.*?)\)\s*;", src, re.S)
    body = src[m.end():]
    outs = [d for d in re.findall(r"^\s*output\s+(?:wire\s+|reg\s+)?(?:signed\s+)?(?:\[[^\]]+\]\s+)?(\w+)\s*,?\s*$", m.group(2), re.M)]
    if len(outs) != sum(1 for x in got if x.startswith("output")):
        bad.append("output count mismatch (%d read, %d in ports)" % (len(outs), sum(1 for x in got if x.startswith("output"))))
    for o in outs:
        n = len(re.findall(r"\bassign\s+%s\b" % o, body)) + len(re.findall(r"\.\w+\s*\(\s*%s\s*(?:\[[^\]]*\])?\s*\)" % o, body))
        if n != 1:
            bad.append("output %s is driven %d times" % (o, n))
    for b in bad:
        print(b)
    print("check_ports: %s (%d ports, %d outputs)" % ("FAIL" if bad else "ok", len(got), len(outs)))
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
