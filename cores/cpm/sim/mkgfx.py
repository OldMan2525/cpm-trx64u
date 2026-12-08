#!/usr/bin/env python3
"""Vector generator of tb_cpm_gfx.v: a small drawing scene run through the reference model of the µPD7220 (upstream tools/gdcmodel.py, GPL-3.0; set GDCMODEL to its directory, default
../../../../cpm-chameleon64/tools) and the Z80 program that replays it through the ports $D0-$D7 (and reads back).
Writes into <outdir>: gfx_prog.hex (Z80 interpreter at D000h, one byte a line), gfx_tab.hex (the (port, value) table at D400h), gfx_stub.hex (7 byte boot stub),
gfx_expect.hex (the model's plane memory, sparse readmemh with @address, 65536 words {4 * EAD + plane}), gfx_res.hex (the bytes the program stores at C100h, in order).
Table entries: (port, value) = an OUT; (1, x) = wait for GDC data ready, store IN $D1; (2, p) = store IN p; (3, p) = wait until bit 0 of IN p is 0; (0, 0) = end. The program then waits for the GDC to be idle and stores A5h at C0FF.
Usage: mkgfx.py <outdir>   (the file sim/gfx_vectors is what the committed copies are made from; run_gfx.sh regenerates them if the model is found)"""
import sys, os
d = os.environ.get('GDCMODEL') or next((p for p in (os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../../../cpm-chameleon64/tools'),) if os.path.exists(p + '/gdcmodel.py')), None)
sys.path.insert(0, d)
import gdcmodel as M

out = sys.argv[1]
g = M.GDC(); s = M.Stream(g)
tab = []          # (port, value)
res = []          # expected bytes stored at C100h on
def w(port, val): tab.append((port, val))
def inp(port, exp): tab.append((2, port)); res.append(exp)
# ---- palette and layer (direct ports, not through the model)
PAL = {5: 0xF31, 9: 0x123}
w(0xD4, 5); w(0xD5, 0x0F); w(0xD5, 0x31)           # entry 5 = F31, index -> 6
inp(0xD4, 6)
w(0xD4, 9); w(0xD5, 0x01); w(0xD5, 0x23)
w(0xD4, 5); inp(0xD5, 0x0F)                        # read back the red nibble of entry 5
w(0xD6, 0x07)
inp(0xD6, 0x07)
# text: "GDC 7220" on row 9 at column 45 (VRAM 9 * 80 + 45 = 765 = 02FDh)
w(0x80, 0xFD); w(0x81, 0x02)
for ch in 'GDC 7220 GFX': w(0x82, ord(ch))
w(0x80, 0xCC); w(0x81, 0x03)                       # and again on row 12 column 12 (VRAM 972 = 03CCh): over the dotted line of the scene
for ch in 'GDC 7220 GFX': w(0x82, ord(ch))
# the mouse: first read (the bench injected batch A through the register block before the Z80 ran)
inp(0xDC, 0x85); inp(0xDD, 0xFC); inp(0xDE, 0xF7); inp(0xDF, 0xFF)      # batch A: x 5+7-16 = -4, up 3-2-10 = -9
inp(0xDC, 0x85); inp(0xDD, 0x00); inp(0xDE, 0x00); inp(0xDF, 0x00)
w(0xF0, 1)                                         # marker: the bench injects batch B now
# ---- the scene through the model (every op also goes to the table)
ports = {'C': 0xD1, 'P': 0xD0, 'K': 0xD2, 'W': 0xD3, 'L': 0xD7}
def flush():
    for o in s.ops[flush.n:]:
        if o[0] == 'R':
            tab.append((1, 0)); res.append(int(o[2:], 16))
        else:
            tab.append((ports[o[0]], int(o[2:], 16)))
    flush.n = len(s.ops)
flush.n = 0
s.c(0x0E); s.p(0x02, 38, 0, 0, 0, 0, 0x90, 0x01)   # SYNC
s.c(0x47); s.p(40); s.c(0x4A); s.p(0xFF, 0xFF); s.c(0x6B)
s.c(0x70); s.p(0, 0, 0, 0); s.c(0x46); s.p(0x00)
s.color(15); s.wen(15)
s.c(0x49); s.p(0, 0); s.figs(2, 0, 119); s.c(0x20); s.p(0x00, 0x00)    # WDAT replace: 120 words cleared (3 lines)
for k in range(1, 5):                                  # stripes: one line of words in colour k each
    s.color(k); s.c(0x49); e = (20 + k) * 40; s.p(e & 0xFF, e >> 8); s.figs(2, 0, 39); s.c(0x20); s.p(0xFF, 0xFF)
s.color(14); s.c(0x4A); s.p(0xF0, 0x0F); s.c(0x49); s.p(0x40, 0x06); s.figs(0, 0, 20); s.c(0x23); s.p(0xAA, 0x55); s.c(0x4A); s.p(0xFF, 0xFF)   # partial MASK, set
s.c(0x78); s.p(0x55, 0xF0); s.color(10); s.c(0x20)                          # dashed pattern, replace
s.curs(100, 200); s.figs(2, 0, 99); s.c(0x6C)                               # 100 dots
s.color(9); s.c(0x23); s.curs(300, 210); s.figs(7, 0, 63); s.c(0x6C)       # dots diagonal, set
s.c(0x78); s.p(0xFF, 0xFF); s.c(0x20)
s.color(5); s.line(10, 10, 130, 60); s.color(6); s.line(130, 100, 20, 110); s.color(7); s.line(200, 20, 180, 120); s.color(8); s.line(300, 130, 250, 20)
s.c(0x21); s.color(15); s.line(0, 0, 90, 90); s.c(0x20)                     # complement line
s.color(3); s.curs(20, 140); s.figs(0, 8, 3, 29, 79, 0x3FFF, 0x3FFF); s.c(0x6C)    # rectangle 80 x 30
r = 40; dcv = int(r / 1.41421356); s.color(13)                              # circle as 8 arcs
for o in range(8):
    sx, sy = M.ARC_START[o]
    s.curs(400 + sx * r, 150 + sy * r); s.figs(o, 4, dcv, r - 1, (2 * (r - 1)) & 0x3FFF, 0x3FFF, 0); s.c(0x6C)
s.c(0x78); s.p(0x18, 0x3C, 0x7E, 0xFF, 0xFF, 0x7E, 0x3C, 0x18); s.color(11); s.c(0x20)
s.curs(50, 307); s.figs(2, 2, 7, 8); s.c(0x68)                             # 8x8 graphic character
s.c(0x78); s.p(0xAA, 0x55, 0xAA, 0x55, 0xAA, 0x55, 0xAA, 0x55); s.color(2)
s.curs(200, 323); s.figs(2, 2, 11, 40); s.c(0x68)                           # area fill 40 x 12
s.c(0x78); s.p(*([0xFF] * 8)); s.wen(0x5); s.color(15); s.c(0x21)
s.curs(250, 160); s.figs(2, 2, 19, 60); s.c(0x68)                           # XOR on planes 0 and 2
s.wen(15)
s.rplane(0); s.curs(0, 10); s.figs(2, 0, 5); s.c(0xA0); s.read(12)          # RDAT words of plane 0
s.curs(5, 3); s.c(0xE0); s.read(5)                                          # CURD
s.rplane(1); s.curs(0, 30); s.figs(2, 0, 3); s.c(0xB0); s.read(4)           # low bytes of plane 1
flush()
# ---- the Z80's word port: two words into bank 255's plane memory (word pointer 3FF0h, auto-increment)
w(0xD8, 0xF0); w(0xD9, 0x3F); w(0xDA, 0xEF); w(0xDB, 0xBE); tab.append((3, 0xD8))
w(0xDA, 0x34); w(0xDB, 0x12); tab.append((3, 0xD8))
g.mem[0x3FF0] = 0xBEEF; g.mem[0x3FF1] = 0x1234
# ---- readbacks and the second mouse batch (B: 20 pairs of +127/+127 -> held at +2047)
inp(0xD2, 0x0F); inp(0xD3, 0x0F); inp(0xD7, 0x01)
inp(0xDC, 0x85); inp(0xDD, 0xFF); inp(0xDE, 0xFF); inp(0xDF, 0x77)
inp(0xDC, 0x85)
tab.append((0, 0))

# ---- the Z80 interpreter
ORG = 0xD000; TAB = 0xD400; RES = 0xC100
code = bytearray(); labels = {}; fix = []
def b(*v): code.extend(v)
def label(n): labels[n] = ORG + len(code)
def jr(op, n): b(op, 0); fix.append((len(code) - 1, n))
b(0x21, TAB & 255, TAB >> 8)            # LD HL,TAB
b(0xDD, 0x21, RES & 255, RES >> 8)      # LD IX,RES
label('loop')
b(0x4E); b(0x23)                        # LD C,(HL); INC HL
b(0x79); b(0xB7); jr(0x28, 'done')      # LD A,C; OR A; JR Z,done
b(0xFE, 1); jr(0x28, 'rdd')             # CP 1
b(0xFE, 2); jr(0x28, 'rdp')             # CP 2
b(0xFE, 3); jr(0x28, 'wbz')             # CP 3
b(0x5E); b(0x23)                        # LD E,(HL); INC HL
label('wf'); b(0xDB, 0xD0); b(0xE6, 0x02); jr(0x20, 'wf')       # wait FIFO not full
b(0xED, 0x59); jr(0x18, 'loop')         # OUT (C),E
label('rdd'); b(0x23)                   # INC HL (skip the value)
label('rw'); b(0xDB, 0xD0); b(0xE6, 0x01); jr(0x28, 'rw')       # wait data ready
b(0xDB, 0xD1); b(0xDD, 0x77, 0x00); b(0xDD, 0x23); jr(0x18, 'loop')
label('rdp'); b(0x4E); b(0x23)          # LD C,(HL); INC HL
b(0xED, 0x78); b(0xDD, 0x77, 0x00); b(0xDD, 0x23); jr(0x18, 'loop')   # IN A,(C); store
label('wbz'); b(0x4E); b(0x23)          # LD C,(HL); INC HL
label('wbl'); b(0xED, 0x78); b(0xE6, 0x01); jr(0x20, 'wbl'); jr(0x18, 'loop')   # IN A,(C); AND 1; JR NZ
label('done'); b(0xDB, 0xD0); b(0xE6, 0x0C); b(0xFE, 0x04); jr(0x20, 'done')   # wait empty and not busy
b(0x3E, 0xA5); b(0x32, 0xFF, 0xC0)
label('end'); jr(0x18, 'end')
for pos, n in fix:
    dd = labels[n] - (ORG + pos + 1); assert -128 <= dd <= 127, n
    code[pos] = dd & 255
assert len(code) < 0x400
tb = bytearray()
for p, v in tab: tb += bytes((p, v))
open(out + '/gfx_prog.hex', 'w').write(''.join('%02x\n' % x for x in code))
open(out + '/gfx_tab.hex', 'w').write(''.join('%02x\n' % x for x in tb))
open(out + '/gfx_stub.hex', 'w').write(''.join('%02x\n' % x for x in (0xF3, 0x31, 0xF0, 0xFF, 0xC3, ORG & 255, ORG >> 8)))
open(out + '/gfx_res.hex', 'w').write(''.join('%02x\n' % x for x in res))
lines = []; prev = -2
for i, v in enumerate(g.mem):
    if v:
        if i != prev + 1: lines.append('@%04X' % i)
        lines.append('%04X' % v); prev = i
open(out + '/gfx_expect.hex', 'w').write('\n'.join(lines) + '\n')
print('table %d entries (%d bytes), code %d bytes, %d result bytes, %d plane words set, %d model pixel writes' % (len(tab), len(tb), len(code), len(res), sum(1 for v in g.mem if v), g.pixels))
