#!/usr/bin/env python3
"""Test harness for WYSET.COM: runs it in the z80 emulator with a fake CP/M 3 BDOS.
Assembles WYSET.ASM with z80asm first. Prints TEST_WYSET PASS when all checks hold."""
import os, subprocess, sys, tempfile
import z80

HERE = os.path.dirname(os.path.abspath(__file__))
ESC = b"\x1b"
com = os.path.join(tempfile.mkdtemp(), "WYSET.COM")
subprocess.check_call(["z80asm", "-i", os.path.join(HERE, "WYSET.ASM"), "-o", com])
code = open(com, "rb").read()


def run(tail, keys=b"", lines=()):
    """Run WYSET with the command tail; returns (aux bytes, console text, SCB writes)."""
    m = z80.Z80Machine()
    m.set_memory_block(0x100, code)
    t = (" " + tail).encode() if tail else b""
    m.memory[0x80] = len(t)
    for i, b in enumerate(t):
        m.memory[0x81 + i] = b
    m.set_memory_block(0, bytes([0xC3, 0x00, 0x00]))   # warm boot = jp 0 (run ends there)
    m.set_memory_block(5, bytes([0xC9]))               # ret; breakpoint on 5 fakes the BDOS
    m.set_breakpoint(5)
    m.set_breakpoint(0)
    m.sp = 0xF000
    m.pc = 0x100
    aux, con, scb = bytearray(), bytearray(), []
    keys = bytearray(keys)
    lines = list(lines)
    for _ in range(200000):
        m.run()
        if m.pc == 0:
            return bytes(aux), bytes(con), scb
        if m.pc != 5:
            continue            # run() also returns on its tick budget; just resume
        c = m.c
        if c == 1:
            k = keys.pop(0)
            con.append(k)
            m.a = k
        elif c == 2:
            con.append(m.e)
        elif c == 4:
            aux.append(m.e)
        elif c == 9:
            a = m.de
            while m.memory[a] != 0x24:
                con.append(m.memory[a]); a += 1
        elif c == 10:
            a = m.de
            s = lines.pop(0).encode()[:m.memory[a]]
            m.memory[a + 1] = len(s)
            for i, b in enumerate(s):
                m.memory[a + 2 + i] = b
        elif c == 49:
            a = m.de
            assert m.memory[a + 1] == 0xFF
            scb.append((m.memory[a], m.memory[a + 2] | m.memory[a + 3] << 8))
        elif c == 105:
            a = m.de
            for i, b in enumerate([0x34, 0x12, 0x13, 0x07]):   # day 0x1234, 13:07
                m.memory[a + i] = b
            m.a = 0x30
        else:
            raise AssertionError("unexpected BDOS %d" % c)
        # return from the fake BDOS call: pop the return address
        m.pc = m.memory[m.sp] | m.memory[m.sp + 1] << 8
        m.sp += 2
    raise AssertionError("no warm boot")


fails = []
def check(name, got, want):
    if got != want:
        fails.append(name)
        print("FAIL", name, "\n  got ", got, "\n  want", want)

a, c, s = run("132 42")
check("132 42", (a, s), (ESC + b"`;" + ESC + b"e*", [(0x1A, 131), (0x1C, 42)]))
a, c, s = run("80 24 STATUS STD")
check("80 24 STATUS STD", (a, s), (ESC + b"`:" + ESC + b"e(" + ESC + b"`a", [(0x1A, 79), (0x1C, 24)]))
a, c, s = run("CURSOR BLINKBLOCK CROFF")
check("cursor crof", (a, s), (ESC + b"`5" + ESC + b"e4", []))
a, c, s = run("STATUS EXT CURSOR 3 CURSOR LINE CRON CLICK ON SAVER OFF 25 43")
check("misc", a, ESC + b"`b" + ESC + b"`3" + ESC + b"`4" + ESC + b"e5" + ESC + b"e%" + ESC + b"eP" + ESC + b"e)" + ESC + b"e+")
a, c, s = run("TIME")
check("TIME", (a, s), (ESC + b"c81307", []))
a, c, s = run("MSG HELLO WORLD")
check("MSG", (a, s), (ESC + b"FHELLO WORLD\r", []))
a, c, s = run('MSG "HI THERE"')
check("MSG quoted", a, ESC + b"FHI THERE\r")
a, c, s = run("80 BOGUS 24")
check("unknown", (a, s), (b"", []))
if b"BOGUS" not in c:
    fails.append("unknown error text"); print("FAIL error text", c)
a, c, s = run("CURSOR")
check("missing", (a, s), (b"", []))
a, c, s = run("HELP")
check("HELP", (a, s), (b"", []))
if b"AUX:" not in c or b"untested" not in c:
    fails.append("help text"); print("FAIL help text")
a, c, s = run("1 2 ?")
check("unknown digit", a, b"")
a, c, s = run("", keys=b"1TQ")
check("interactive", (a, s), (ESC + b"`;" + ESC + b"c81307", [(0x1A, 131)]))
a, c, s = run("", keys=b"mq", lines=["HI"])
check("interactive msg", a, ESC + b"FHI\r")

print("TEST_WYSET PASS" if not fails else "TEST_WYSET FAIL " + ",".join(fails))
sys.exit(1 if fails else 0)
