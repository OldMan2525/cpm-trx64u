#!/usr/bin/env python3
"""Hand assembler for the Z80 program of tb_cpm_rtc.v: reads ports $F7 (poll for arrival), $F0-$F8, delays, polls $F8 until 255, then loops on $F0/$F1/$F8.
Results go to C110-C11C and C120/C121, C1FF = A5 when done. Writes rtcprog.hex (image at D000h) and rtcstub.hex (DI; LD SP,FFF0h; JP D000h) into <outdir>."""
code=bytearray(); labels={}; fix=[]
ORG=0xD000
def b(*v): code.extend(v)
def label(n): labels[n]=len(code)
def jr(op,n): b(op,0); fix.append((len(code)-1,n))
def inp(p): b(0xDB,p)
def st(a): b(0x32,a&255,a>>8)
label('wait'); inp(0xF7); b(0x17); jr(0x30,'wait')      # RLA; JR NC
inp(0xF0); st(0xC110)
for i in range(1,9): inp(0xF0+i); st(0xC110+i)
inp(0xF0); inp(0xF8); b(0x5F)                           # LD E,A
b(0x0E,2); label('d1'); b(0x06,0); label('d2'); b(0x10,0); fix.append((len(code)-1,'d2')); b(0x0D); jr(0x20,'d1')
inp(0xF8); st(0xC119); b(0x7B); st(0xC11A)
inp(0xF0); inp(0xF8); st(0xC11B)
label('s'); inp(0xF0); inp(0xF8); b(0x3C); jr(0x20,'s')
inp(0xF8); st(0xC11C)
b(0x3E,0xA5); st(0xC1FF)
label('f'); inp(0xF0); inp(0xF1); st(0xC120); inp(0xF8); st(0xC121); jr(0x18,'f')
for pos,n in fix: code[pos]=(labels[n]-(pos+1))&255
import sys
out=sys.argv[1] if len(sys.argv)>1 else '.'
open(out+'/rtcprog.hex','w').write(''.join('%02X\n'%x for x in code))
open(out+'/rtcstub.hex','w').write(''.join('%02X\n'%x for x in (0xF3,0x31,0xF0,0xFF,0xC3,0x00,0xD0)))
print(len(code),'bytes')
