# Wyse-60 helper programs for CP/M

Small CP/M programs that drive a Wyse-60 (native personality) on the SwiftLink by escape codes.
Assemble on Ubuntu with `sudo apt install z80asm`, then `z80asm -i WYTEST.ASM -o WYTEST.COM` (likewise `z80asm -i WYSET.ASM -o WYSET.COM`), and copy the .COM onto a
CP/M disk image with cpmtools (`cpmcp -f chameleon8m DATA.IMG WYTEST.COM 0:`).

| Program | What it does |
|---|---|
| WYTEST | one key per candidate code (80/132 columns, status line, cursor, lines, reverse, status message), sent to AUX: (SIO) with a label, to find out which codes the terminal takes. Run it with `CONOUT:=CRT`, so the menu stays on the C64U screen. |
| WYCROFF / WYCRON | received-CR mode off (`ESC e 4`, for CP/M) / on (`ESC e 5`, for Merlin); 13-byte programs made by printf, see the release notes |
| WYTIME | sends CP/M's time (BDOS 105, from the C64U clock) as `ESC c 8 hhmm`; made by a Python one-off, see the release notes |
| WYSET | one program for the verified settings: `WYSET 132 42 STATUS EXT CURSOR BLOCK TIME CROFF` (words run left to right, parsed first, nothing sent on an unknown word), or no words for a one-key menu. Words: `80` `132` (verified), `24` `42` (verified), `25` `43` (untested), `STATUS EXT\|STD\|OFF`, `CURSOR 0-5` or `OFF ON BLOCK BLINKBLOCK LINE BLINKLINE`, `CRON` `CROFF`, `TIME`, `MSG text` (all verified), `CLICK ON\|OFF` and `SAVER ON\|OFF` (untested), `HELP`. Codes go to AUX: (SIO), so it works with any `CONOUT:`; column/line changes also set the CP/M console width/page length through BDOS 49 (SCB 1Ah, 1Ch). Test: `python3 test_wyset.py` (needs `pip install z80`). |

The command list with what is verified: the "WY-60 host commands" sheet.
