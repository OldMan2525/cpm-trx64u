; WYTEST.COM - try the WY-60 codes that the programmer's guide scan leaves uncertain.
; Run with CONOUT:=CRT (the menu shows on the C64U screen); each code goes out on AUX: (BDOS 4),
; which the CP/M BIOS assigns to SIO, i.e. the SwiftLink and the Wyse-60, followed by a short label.
; Press a key, look at the Wyse, note what happened. Q quits (power-cycle or reset the Wyse to undo).
bdos:    equ     5
esc:     equ     1bh
cr:      equ     0dh
lf:      equ     0ah

        org     100h
start:  ld      de,menu
        ld      c,9
        call    bdos
loop:   ld      c,1             ; console input (echoed)
        call    bdos
        cp      'a'
        jr      c,upper
        cp      'z'+1
        jr      nc,upper
        sub     20h             ; lower case -> upper case
upper:  cp      'Q'
        ret     z               ; back to CP/M
        ld      d,a             ; the key
        ld      hl,table
find:   ld      a,(hl)
        cp      0ffh
        jr      z,loop          ; not in the table
        inc     hl
        cp      d
        jr      z,send
skip:   ld      a,(hl)          ; skip this entry's string
        inc     hl
        or      a
        jr      nz,skip
        jr      find
send:   ld      a,(hl)
        or      a
        jr      z,done
        push    hl
        ld      e,a
        ld      c,4             ; auxiliary output
        call    bdos
        pop     hl
        inc     hl
        jr      send
done:   ld      de,sent
        ld      c,9
        call    bdos
        jr      loop

menu:   db      cr,lf,'WYTEST: each key sends one WY-60 code to AUX: (the Wyse), then a label',cr,lf
        db      ' 1 ESC ` ;  132 columns?        2 ESC ` :  80 columns?',cr,lf
        db      ' 3 ESC ` a  status extended?    4 ESC ` b  status standard?',cr,lf
        db      ' 5 ESC ` c  status off?',cr,lf
        db      ' 6 ESC ` 0  cursor off?         7 ESC ` 1  cursor on?',cr,lf
        db      ' 8 ESC ` 2  cursor 2            9 ESC ` 3  cursor 3',cr,lf
        db      ' A ESC ` 4  cursor 4            B ESC ` 5  cursor 5',cr,lf
        db      ' C ESC F    message on the status line',cr,lf
        db      ' D ESC e *  42 lines            E ESC e (  24 lines',cr,lf
        db      ' F ESC A 1  reverse screen      G ESC A 0  normal screen',cr,lf
        db      ' Q quit',cr,lf,'$'
sent:   db      ' sent',cr,lf,'$'

table:  db      '1',esc,'`;',cr,lf,'[1: 132 columns?]',cr,lf,0
        db      '2',esc,'`:',cr,lf,'[2: 80 columns?]',cr,lf,0
        db      '3',esc,'`a','[3: status extended?]',cr,lf,0
        db      '4',esc,'`b','[4: status standard?]',cr,lf,0
        db      '5',esc,'`c','[5: status off?]',cr,lf,0
        db      '6',esc,'`0','[6: cursor off?]',cr,lf,0
        db      '7',esc,'`1','[7: cursor on?]',cr,lf,0
        db      '8',esc,'`2','[8: cursor style 2]',cr,lf,0
        db      '9',esc,'`3','[9: cursor style 3]',cr,lf,0
        db      'A',esc,'`4','[A: cursor style 4]',cr,lf,0
        db      'B',esc,'`5','[B: cursor style 5]',cr,lf,0
        db      'C',esc,'FHELLO FROM CP/M ON THE C64U',cr,'[C: status message]',cr,lf,0
        db      'D',esc,'e*',cr,lf,'[D: 42 lines]',cr,lf,0
        db      'E',esc,'e(',cr,lf,'[E: 24 lines]',cr,lf,0
        db      'F',esc,'A1','[F: reverse screen]',cr,lf,0
        db      'G',esc,'A0','[G: normal screen]',cr,lf,0
        db      0ffh
