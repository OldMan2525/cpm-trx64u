; WYSET.COM - set a Wyse-60 (native personality) on the SwiftLink from CP/M 3.
; Words on the command line are parsed first (left to right), then all codes are sent; an unknown word
; sends nothing. No words: a one-key menu. Codes go to AUX: (BDOS 4), which the BIOS assigns to SIO (the
; SwiftLink), so it works whether CONOUT: is CRT, SIO or both.
; After a column or line change CP/M is told the new size through BDOS 49 (Get/Set System Control Block)
; SCB parameter block = DB offset, DB set (0FFh = set byte), DW value. Offsets (CP/M 3 Programmer's Guide,
; SCB layout): 1Ah = Console Width (columns - 1), 1Ch = Console Page Length (lines).
; Assemble: z80asm -i WYSET.ASM -o WYSET.COM
bdos:    equ     5
esc:     equ     1bh
cr:      equ     0dh
lf:      equ     0ah
maxmsg:  equ     46              ; longest status-line message (80 columns)

; ---- data (above the code, so the .COM stays small) ----
pp:      equ     1000h           ; parse pointer
outp:    equ     1002h           ; end of the send buffer
scbcols: equ     1004h           ; pending SCB width (columns-1), 0 = none
scblines: equ    1005h           ; pending SCB page length, 0 = none
helpflag: equ    1006h
tok:     equ     1010h           ; current word, zero terminated (15 chars max)
dat:     equ     1020h           ; BDOS 105 date/time record
sblk:    equ     1024h           ; BDOS 49 parameter block
lbuf:    equ     1030h           ; BDOS 10 line buffer
tailbuf: equ     1080h           ; copy of the command tail, zero terminated
sendbuf: equ     1110h           ; codes collected for AUX:

        org     100h
; ---- main: copy tail, parse all words, then send ----
start:  call    init
        ld      a,(80h)
        and     7fh
        ld      c,a
        ld      b,0
        ld      hl,81h
        ld      de,tailbuf
        or      a
        jr      z,nocopy
        ldir
nocopy: xor     a
        ld      (de),a
        ld      hl,tailbuf
        ld      (pp),hl
        call    token
        jp      z,menu          ; no words: menu
ploop:  ld      de,toptab
        call    match
        jr      c,unk
        call    run_entry
        jp      c,exit
        call    token
        jr      nz,ploop
        ld      a,(helpflag)
        or      a
        jr      z,go
        ld      de,helptxt
        call    prstr
        jp      exit
go:     call    flush
exit:   jp      0               ; warm boot
unk:    call    unknown
        jp      exit

; init: reset the send buffer and pending SCB values
init:   ld      hl,sendbuf
        ld      (outp),hl
        xor     a
        ld      (scbcols),a
        ld      (scblines),a
        ld      (helpflag),a
        ret

; token: next word of the line (at (pp)) into tok; Z = no more words
token:  ld      hl,(pp)
tk1:    ld      a,(hl)
        cp      ' '
        jr      nz,tk2
        inc     hl
        jr      tk1
tk2:    or      a
        jr      z,tk6           ; end of line: Z
        ld      de,tok
        ld      b,15
tk3:    ld      a,(hl)
        or      a
        jr      z,tk5
        cp      ' '
        jr      z,tk5
        inc     hl
        ld      c,a
        ld      a,b
        or      a
        jr      z,tk3           ; word too long: drop the rest
        ld      a,c
        ld      (de),a
        inc     de
        dec     b
        jr      tk3
tk5:    xor     a
        ld      (de),a
        ld      (pp),hl
        or      1               ; NZ
        ret
tk6:    ld      (pp),hl
        ret                     ; Z

; match: DE = table; finds tok. Found: NC, HL -> kind byte of the entry. Not found: carry.
; Table entry: string,0, kind, value, n, n bytes. Table ends with a 0 byte.
match:  ld      a,(de)
        or      a
        jr      z,mnf
        ld      hl,tok
m2:     ld      a,(de)
        cp      (hl)
        jr      nz,m3
        or      a
        jr      z,mfnd
        inc     hl
        inc     de
        jr      m2
mfnd:   inc     de
        ex      de,hl
        or      a               ; NC
        ret
m3:     ld      a,(de)          ; skip to the end of this entry
        inc     de
        or      a
        jr      nz,m3
        inc     de
        inc     de
        ld      a,(de)
        inc     de
        ld      c,a
        ld      b,0
        ex      de,hl
        add     hl,bc
        ex      de,hl
        jr      match
mnf:    scf
        ret

; run_entry: HL -> kind byte. Kinds: 0 send bytes, 1 send + SCB width, 2 send + SCB lines,
; 3 sub-table (bytes = address; takes the next word), 4 routine (bytes = address). Carry = error.
run_entry:
        ld      c,(hl)
        inc     hl
        ld      d,(hl)
        inc     hl
        ld      b,(hl)
        inc     hl
        ld      a,c
        cp      3
        jr      z,k3
        cp      4
        jr      z,k4
        cp      1
        jr      nz,r2
        ld      a,d
        ld      (scbcols),a
r2:     ld      a,c
        cp      2
        jr      nz,r3
        ld      a,d
        ld      (scblines),a
r3:     ld      a,(hl)          ; emit the n bytes
        call    emit
        inc     hl
        djnz    r3
        or      a               ; NC
        ret
k3:     ld      e,(hl)
        inc     hl
        ld      d,(hl)
        push    de
        call    token
        pop     de
        jr      z,missing
        call    match
        jr      c,unknown
        jr      run_entry
k4:     ld      e,(hl)
        inc     hl
        ld      d,(hl)
        ex      de,hl
        jp      (hl)

; emit: append A to the send buffer (keeps HL, BC)
emit:   push    hl
        ld      hl,(outp)
        ld      (hl),a
        inc     hl
        ld      (outp),hl
        pop     hl
        ret

; unknown: "unknown word" error naming tok; returns with carry
unknown:
        ld      de,m_unk
        call    prstr
        ld      hl,tok
        call    putz
        ld      de,m_help
        call    prstr
        scf
        ret
; missing: "missing value" error; carry
missing:
        ld      de,m_miss
        call    prstr
        scf
        ret

; prstr: print the $-string at DE
prstr:  ld      c,9
        jp      bdos
; putz: print the zero-terminated string at HL
putz:   ld      a,(hl)
        or      a
        ret     z
        push    hl
        ld      e,a
        ld      c,2
        call    bdos
        pop     hl
        inc     hl
        jr      putz

; flush: send the buffer to AUX: then tell CP/M the new size (BDOS 49)
flush:  ld      hl,sendbuf
fl1:    ld      de,(outp)
        ld      a,l
        cp      e
        jr      nz,fl2
        ld      a,h
        cp      d
        jr      z,fl3
fl2:    ld      e,(hl)
        push    hl
        ld      c,4             ; auxiliary output
        call    bdos
        pop     hl
        inc     hl
        jr      fl1
fl3:    ld      a,(scbcols)
        or      a
        jr      z,fl4
        ld      b,1ah           ; SCB console width
        call    scbset
fl4:    ld      a,(scblines)
        or      a
        ret     z
        ld      b,1ch           ; SCB console page length
; scbset: BDOS 49 set byte at SCB offset B to A
scbset: ld      hl,sblk
        ld      (hl),b
        inc     hl
        ld      (hl),0ffh       ; set byte
        inc     hl
        ld      (hl),a
        inc     hl
        ld      (hl),0
        ld      de,sblk
        ld      c,49
        jp      bdos

; r_help: HELP word, remember to show the help text instead of sending
r_help: ld      a,1
        ld      (helpflag),a
        or      a
        ret

; r_time: ESC c 8 hhmm from BDOS 105 (BCD hours, minutes)
r_time: ld      de,dat
        ld      c,105
        call    bdos
        ld      a,esc
        call    emit
        ld      a,'c'
        call    emit
        ld      a,'8'
        call    emit
        ld      a,(dat+2)
        call    embcd
        ld      a,(dat+3)
        call    embcd
        or      a
        ret
; embcd: emit A (BCD) as two ASCII digits
embcd:  push    af
        rrca
        rrca
        rrca
        rrca
        and     0fh
        add     a,'0'
        call    emit
        pop     af
        and     0fh
        add     a,'0'
        jp      emit

; r_msg: MSG, rest of the line (optional quotes) -> ESC F text CR, at most maxmsg characters
r_msg:  ld      hl,(pp)
ms1:    ld      a,(hl)
        cp      ' '
        jr      nz,ms2
        inc     hl
        jr      ms1
ms2:    or      a
        jp      z,missing
        cp      22h
        jr      nz,ms3
        inc     hl              ; opening quote
ms3:    ld      a,esc
        call    emit
        ld      a,'F'
        call    emit
        ld      c,0             ; characters sent
ms4:    ld      a,(hl)
        or      a
        jr      z,ms7
        inc     hl
        cp      22h
        jr      nz,ms5
        ld      b,a
        ld      a,(hl)
        or      a
        ld      a,b
        jr      z,ms4           ; closing quote at the end: drop it
ms5:    ld      b,a
        ld      a,c
        cp      maxmsg
        jr      nc,ms4          ; full: skip the rest
        ld      a,b
        call    emit
        inc     c
        jr      ms4
ms7:    ld      (pp),hl
        ld      a,cr
        call    emit
        or      a
        ret

; m_msg: menu M/C, read a line with BDOS 10 and send it as a message
m_msg:  ld      de,m_prompt
        call    prstr
        ld      a,maxmsg
        ld      (lbuf),a
        ld      de,lbuf
        ld      c,10
        call    bdos
        ld      a,(lbuf+1)
        ld      e,a
        ld      d,0
        ld      hl,lbuf+2
        add     hl,de
        ld      (hl),0
        ld      hl,lbuf+2
        ld      (pp),hl
        jp      r_msg

; menu: one key per code, same table style as the command words
menu:   ld      de,menutxt
        call    prstr
mloop:  ld      c,1             ; console input (echoed)
        call    bdos
        cp      'a'
        jr      c,mup
        cp      'z'+1
        jr      nc,mup
        sub     20h
mup:    cp      'Q'
        jp      z,exit
        ld      (tok),a
        xor     a
        ld      (tok+1),a
        ld      de,mentab
        call    match
        jr      c,mloop
        push    hl
        call    init
        pop     hl
        call    run_entry
        call    flush
        ld      de,m_sent
        call    prstr
        jr      mloop

m_unk:  db      'WYSET: unknown word: $'
m_help: db      cr,lf,'Type WYSET HELP for the word list.',cr,lf,'$'
m_miss: db      'WYSET: missing value (WYSET HELP)',cr,lf,'$'
m_prompt: db    cr,lf,'Message: $'
m_sent: db      ' sent',cr,lf,'$'

menutxt: db     cr,lf,'WYSET: each key sends a WY-60 code to AUX: (the Wyse)',cr,lf
        db      ' 1 132 columns      2 80 columns       D 42 lines    E 24 lines',cr,lf
        db      ' 3 status extended  4 status standard  5 status off',cr,lf
        db      ' 6 cursor off       7 cursor on        8 steady block',cr,lf
        db      ' 9 blink underline  A steady underline B blink block',cr,lf
        db      ' F received CR off  G received CR on   T time of day',cr,lf
        db      ' M message on the status line          Q quit',cr,lf,'$'

helptxt: db     'WYSET - set a Wyse-60 (native) on the SwiftLink.  WYSET [word ...]; no word = menu',cr,lf
        db      'Words run left to right, e.g. WYSET 132 42 STATUS EXT CURSOR BLOCK TIME CROFF',cr,lf
        db      ' 80 | 132         columns        24 | 42 lines (25, 43 untested; clears screen)',cr,lf
        db      ' STATUS EXT|STD|OFF              status line',cr,lf
        db      ' CURSOR 0-5 or OFF ON BLOCK BLINKBLOCK LINE BLINKLINE (LINE = underline)',cr,lf
        db      ' CRON | CROFF     received CR mode on / off (CP/M wants CROFF)',cr,lf
        db      ' TIME             send the CP/M clock (BDOS 105) as hhmm',cr,lf
        db      ' MSG text         status-line message, rest of line, quotes optional (46 chars)',cr,lf
        db      ' CLICK ON|OFF     keyclick (untested)    SAVER ON|OFF  screen saver (untested)',cr,lf
        db      ' HELP | ?         this text',cr,lf
        db      'Codes go to AUX: (BDOS 4, the BIOS maps it to SIO = SwiftLink), so it works with',cr,lf
        db      'CONOUT: set to CRT, SIO or both. 80/132 and line changes also set the CP/M',cr,lf
        db      'console width/page length (BDOS 49). An unknown word sends nothing.',cr,lf,'$'

; ---- word tables: string,0, kind, value, n, bytes ----
toptab: db      '80',0,1,79,3,esc,'`:'
        db      '132',0,1,131,3,esc,'`;'
        db      '24',0,2,24,3,esc,'e('
        db      '25',0,2,25,3,esc,'e)'
        db      '42',0,2,42,3,esc,'e*'
        db      '43',0,2,43,3,esc,'e+'
        db      'STATUS',0,3,0,2
        dw      sttab
        db      'CURSOR',0,3,0,2
        dw      curtab
        db      'CLICK',0,3,0,2
        dw      clktab
        db      'SAVER',0,3,0,2
        dw      savtab
        db      'CRON',0,0,0,3,esc,'e5'
        db      'CROFF',0,0,0,3,esc,'e4'
        db      'TIME',0,4,0,2
        dw      r_time
        db      'MSG',0,4,0,2
        dw      r_msg
        db      'HELP',0,4,0,2
        dw      r_help
        db      '?',0,4,0,2
        dw      r_help
        db      0
sttab:  db      'EXT',0,0,0,3,esc,'`b'
        db      'STD',0,0,0,3,esc,'`a'
        db      'OFF',0,0,0,3,esc,'`c'
        db      0
curtab: db      '0',0,0,0,3,esc,'`0'
        db      '1',0,0,0,3,esc,'`1'
        db      '2',0,0,0,3,esc,'`2'
        db      '3',0,0,0,3,esc,'`3'
        db      '4',0,0,0,3,esc,'`4'
        db      '5',0,0,0,3,esc,'`5'
        db      'OFF',0,0,0,3,esc,'`0'
        db      'ON',0,0,0,3,esc,'`1'
        db      'BLOCK',0,0,0,3,esc,'`2'
        db      'BLINKBLOCK',0,0,0,3,esc,'`5'
        db      'LINE',0,0,0,3,esc,'`4'
        db      'BLINKLINE',0,0,0,3,esc,'`3'
        db      0
clktab: db      'OFF',0,0,0,3,esc,'e$'
        db      'ON',0,0,0,3,esc,'e%'
        db      0
savtab: db      'OFF',0,0,0,3,esc,'eP'
        db      'ON',0,0,0,3,esc,'eQ'
        db      0
mentab: db      '1',0,1,131,3,esc,'`;'
        db      '2',0,1,79,3,esc,'`:'
        db      '3',0,0,0,3,esc,'`b'
        db      '4',0,0,0,3,esc,'`a'
        db      '5',0,0,0,3,esc,'`c'
        db      '6',0,0,0,3,esc,'`0'
        db      '7',0,0,0,3,esc,'`1'
        db      '8',0,0,0,3,esc,'`2'
        db      '9',0,0,0,3,esc,'`3'
        db      'A',0,0,0,3,esc,'`4'
        db      'B',0,0,0,3,esc,'`5'
        db      'D',0,2,42,3,esc,'e*'
        db      'E',0,2,24,3,esc,'e('
        db      'F',0,0,0,3,esc,'e4'
        db      'G',0,0,0,3,esc,'e5'
        db      'T',0,4,0,2
        dw      r_time
        db      'M',0,4,0,2
        dw      m_msg
        db      'C',0,4,0,2
        dw      m_msg
        db      0
