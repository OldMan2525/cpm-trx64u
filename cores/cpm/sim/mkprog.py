#!/usr/bin/env python3
"""Hand assembler for the directed Z80 program of tb_cpm_boot.v (phase 2). Writes prog.hex: one byte per line, the program image for Z80 address D000h (common RAM, bank 0)
plus the 6 byte ROM stub (DI; LD SP,FFF0h; JP D000h) as stub.hex. Usage: mkprog.py <outdir>"""
import sys
ORG = 0xD000
code = bytearray()
labels = {}
fix = []
def b(*v): code.extend(v)
def ld_a(n): b(0x3E, n & 255)
def st(addr): b(0x32, addr & 255, addr >> 8)       # LD (nn),A
def lda(addr): b(0x3A, addr & 255, addr >> 8)      # LD A,(nn)
def out(p): b(0xD3, p)
def inp(p): b(0xDB, p)
def xor_a(): b(0xAF)
def label(n): labels[n] = ORG + len(code)
def jr(op, n): b(op, 0); fix.append((len(code) - 1, n))
def bit(n): b(0xCB, 0x47 | (n << 3))

MB = 0xC000
# ---- T1: boot ROM overlay: a write goes to the RAM below, a read comes from the ROM until $A0 b0
ld_a(0x11); st(0x0100); lda(0x0100); st(MB + 0)      # C000 = the ROM byte at 0100h
ld_a(1); out(0xA0); lda(0x0100); st(MB + 1)          # C001 = 11h (RAM beneath, ROM off)
# ---- T2: banks: $A1 selects $0000-$BFFF, $C000-$FFFF is always bank 0
ld_a(5); out(0xA1); ld_a(0x55); st(0x0100); lda(0x0100); st(MB + 2)      # 55
xor_a(); out(0xA1); lda(0x0100); st(MB + 3)                              # 11
ld_a(5); out(0xA1); lda(0x0100); st(MB + 4)                              # 55
ld_a(0x77); st(0xC100); xor_a(); out(0xA1); lda(0xC100); st(MB + 5)      # 77: written with bank 5, read with bank 0
ld_a(5); out(0xA1); inp(0xA1); st(MB + 6)                                # 05
xor_a(); out(0xA1)
# ---- T3: write through, miss, eviction (0200h and 4200h share one cache line index, tags differ)
ld_a(0xAA); st(0x0200); lda(0x0200); st(MB + 7)                          # AA
ld_a(0xBB); st(0x4200); lda(0x4200); st(MB + 8)                          # BB (evicts the line of 0200h)
ld_a(1); out(0xF0)                                                       # marker 1: the bench looks at the cache tag
lda(0x0200); st(MB + 9)                                                  # AA again: refetched from the DDR2
xor_a(); out(0xF0)                                                       # marker 2
ld_a(0xCC); st(0x0200); lda(0x0200); st(MB + 10)                         # CC: write hit then read hit
# ---- SIO
ld_a(0x0F); out(0x00)                                                    # baud code 0Fh
ld_a(0x05); out(0x06); ld_a(0xEA); out(0x06)                             # WR5: DTR (b7) and RTS (b1)
label('w1'); inp(0x06); bit(2); jr(0x28, 'w1')                           # wait RR0 b2 (transmit buffer has room)
ld_a(ord('X')); out(0x04)
label('w2'); inp(0x06); bit(0); jr(0x28, 'w2')                           # wait RR0 b0 (byte received)
inp(0x04); st(MB + 0x11)
inp(0xE8); st(MB + 0x12)
inp(0x06); st(MB + 0x13)                                                 # RR0 after the read: b0 = 0
inp(0x9F); st(MB + 0x14)
inp(0x93); st(MB + 0x15)
inp(0x94); st(MB + 0x16)
inp(0xB5); st(MB + 0x17); ld_a(1); out(0xB5); inp(0xB5); st(MB + 0x18)   # no image: 00h, then error (02h)
inp(0xA2); st(MB + 0x19)
ld_a(0xA5); st(MB + 0xFF)
label('end'); jr(0x18, 'end')
for pos, n in fix:
    d = labels[n] - (ORG + pos + 1)
    assert -128 <= d <= 127
    code[pos] = d & 255
out = sys.argv[1] if len(sys.argv) > 1 else '.'
open(out + '/prog.hex', 'w').write(''.join('%02x\n' % x for x in code))
stub = bytes([0xF3, 0x31, 0xF0, 0xFF, 0xC3, ORG & 255, ORG >> 8])
open(out + '/stub.hex', 'w').write(''.join('%02x\n' % x for x in stub))
print('prog %d bytes at %04X, stub %d bytes' % (len(code), ORG, len(stub)))
