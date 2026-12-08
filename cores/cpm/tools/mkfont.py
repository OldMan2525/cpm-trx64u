#!/usr/bin/env python3
"""Makes WY60.FNT, the user font file of the CP/M core (setting Font = Wyse-60), from a font you have the right to use.

    python3 mkfont.py <font.ttf|.otf|.bdf> WY60.FNT [--size N] [--xscale F] [--threshold T] [--latin9] [--preview out.png]

Needs only Pillow (pip install pillow). Nothing of any font is part of the core: you supply the file, as you supply a ROM. Copy WY60.FNT to the core's roms
folder on the stick (the folder the core's other ROM files would go to; cores/cpm/REGS.md, "User font").

File format (the layout of the core's built-in font): 4096 bytes = 256 characters x 16 rows, character c row r at c * 16 + r, bit 7 = the leftmost of the 8 pixels, row 0 on top.

What is drawn
  0x20-0x7E     the ASCII characters of the font (always).
  0xA0-0xFF     the Latin-1 characters the font has (a character the font lacks stays blank); --latin9 takes ISO 8859-15 instead (the built-in font's set: Euro at 0xA4).
  0x00-0x1F, 0x7F, 0x80-0x9F   blank. 0x80-0x9F are the C1 controls of Latin-1; with the setting "Chars 80-FF" = Kaypro graphics (the default) the machine draws all of
                0x80-0xFF itself as 2 x 4 block graphics and the font is not used there. The built-in font has a few symbols at 0x04, 0x07, 0x18-0x1B and box
                lines at 0x80-0x93; this tool does not copy them (those are the built-in font's data), a blank cell is what a terminal font without them shows.
Fitting
  The cell is 8 x 16. The size is chosen automatically (the largest whose height ascent + descent is at most 16 rows and whose advance, after --xscale, is at most 8
  columns) unless --size is given; the baseline is placed so that no descender is clipped. A design that is 10 wide (the Wyse-60's own 10 x 16 cell) is squeezed to 8 with
  --xscale 0.8 (BDF fonts wider than 8 are squeezed automatically by 8 / advance). The picture is rendered anti-aliased, squeezed, then cut at --threshold (0-255, default 128;
  lower = bolder).
"""
import argparse
import sys

try:
    from PIL import Image, ImageDraw, ImageFont
except ImportError:
    sys.exit("mkfont.py needs Pillow: pip install pillow")

W, H = 8, 16


def latin_chars(latin9):
    """the character for each code 0xA0-0xFF"""
    return {c: bytes([c]).decode("iso8859-15" if latin9 else "latin-1") for c in range(0xA0, 0x100)}


def wanted(latin9):
    codes = {c: chr(c) for c in range(0x20, 0x7F)}
    codes.update(latin_chars(latin9))
    return codes


# ---------------------------------------------------------------- BDF (own reader: only what a bitmap font needs)
class Bdf:
    def __init__(self, path):
        self.glyphs = {}                               # unicode code point -> (advance, bbx_w, bbx_h, xoff, yoff, rows[int bit rows])
        self.ascent = self.descent = None
        bbox = None
        cur = None
        with open(path, "r", errors="replace") as f:
            lines = f.read().splitlines()
        i = 0
        while i < len(lines):
            ln = lines[i].strip()
            i += 1
            k = ln.split(None, 1)
            if not k:
                continue
            if k[0] == "FONT_ASCENT":
                self.ascent = int(k[1])
            elif k[0] == "FONT_DESCENT":
                self.descent = int(k[1])
            elif k[0] == "FONTBOUNDINGBOX":
                bbox = [int(x) for x in k[1].split()]
            elif k[0] == "STARTCHAR":
                cur = {"enc": -1, "dw": None, "bbx": None}
            elif cur is not None and k[0] == "ENCODING":
                v = [int(x) for x in k[1].split()]
                cur["enc"] = v[0] if v[0] >= 0 else (v[1] if len(v) > 1 else -1)
            elif cur is not None and k[0] == "DWIDTH":
                cur["dw"] = int(k[1].split()[0])
            elif cur is not None and k[0] == "BBX":
                cur["bbx"] = [int(x) for x in k[1].split()]
            elif cur is not None and k[0] == "BITMAP":
                bw, bh = cur["bbx"][0], cur["bbx"][1]
                rows = []
                for _ in range(bh):
                    hexrow = lines[i].strip()
                    i += 1
                    nbits = len(hexrow) * 4
                    rows.append((int(hexrow, 16) if hexrow else 0, nbits))
                if cur["enc"] >= 0:
                    self.glyphs[cur["enc"]] = (cur["dw"] if cur["dw"] is not None else bw, bw, bh, cur["bbx"][2], cur["bbx"][3], rows)
                cur = None
        if bbox is None and (self.ascent is None or self.descent is None):
            sys.exit("BDF: no FONTBOUNDINGBOX / FONT_ASCENT")
        if self.ascent is None:
            self.ascent = bbox[1] + bbox[3]
        if self.descent is None:
            self.descent = -bbox[3]
        adv = [g[0] for c, g in self.glyphs.items() if 0x21 <= c < 0x7F]
        self.advance = max(adv) if adv else 8


def bdf_cell_image(bdf, ch):
    """the glyph on a canvas of (advance) x (ascent + descent), baseline at row ascent: an 'L' image or None"""
    g = bdf.glyphs.get(ord(ch))
    if g is None:
        return None
    adv, bw, bh, xo, yo, rows = g
    img = Image.new("L", (max(adv, bw + max(xo, 0), 1), bdf.ascent + bdf.descent), 0)
    top = bdf.ascent - (yo + bh)                       # row of the glyph's top edge
    for r, (val, nbits) in enumerate(rows):
        for x in range(bw):
            if (val >> (nbits - 1 - x)) & 1:
                px, py = xo + x, top + r
                if 0 <= px < img.width and 0 <= py < img.height:
                    img.putpixel((px, py), 255)
    return img


# ---------------------------------------------------------------- TTF / OTF
def font_has(font, ch, notdef):
    try:
        from fontTools.ttLib import TTFont  # optional: exact answer when installed
        raise ImportError
    except ImportError:
        pass
    m = font.getmask(ch)
    return bytes(m) != notdef[0] or m.size != notdef[1]


def ttf_cell_image(font, ch, asc, desc, adv_px, notdef, check):
    if check and not font_has(font, ch, notdef):
        return None
    img = Image.new("L", (int(adv_px + 0.999) + 4, asc + desc), 0)
    ImageDraw.Draw(img).text((1, asc), ch, font=font, fill=255, anchor="ls")
    return img


def squeeze(img, xscale):
    if abs(xscale - 1.0) < 1e-6:
        return img
    return img.resize((max(1, round(img.width * xscale)), img.height), Image.BOX)


def to_cell(img, ox, asc, desc, adv_scaled, thr, base_row):
    """cut the squeezed glyph image into the 8 x 16 cell: image column 0 -> cell column ox, the baseline (row asc of the image) -> base_row; returns 16 bytes and the count of clipped ink pixels"""
    rows = [0] * H
    clipped = 0
    px = img.load()
    for y in range(img.height):
        ty = base_row - asc + y
        for x in range(img.width):
            if px[x, y] >= thr:
                tx = ox + x
                if 0 <= tx < W and 0 <= ty < H:
                    rows[ty] |= 0x80 >> tx
                else:
                    clipped += 1
    return rows, clipped


def main():
    ap = argparse.ArgumentParser(description="make WY60.FNT (4096 bytes: 256 characters x 8 x 16, bit 7 = leftmost pixel) from a .ttf / .otf / .bdf font", epilog=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("font")
    ap.add_argument("out")
    ap.add_argument("--size", type=int, help="pixel size (TTF/OTF); default: the largest that fits 16 rows and 8 columns")
    ap.add_argument("--xscale", type=float, help="horizontal squeeze factor, e.g. 0.8 for a 10 wide design (default 1; BDF fonts wider than 8: 8 / advance)")
    ap.add_argument("--threshold", type=int, default=128, help="ink where the squeezed grey is at least this (0-255, default 128; lower = bolder)")
    ap.add_argument("--baseline", type=int, help="row of the baseline (default: so that nothing is clipped, centred)")
    ap.add_argument("--latin9", action="store_true", help="0xA0-0xFF as ISO 8859-15 (the built-in font's set) instead of Latin-1")
    ap.add_argument("--crop", action="store_true", help="BDF wider than 8: keep the 8 columns that hold the most ink, pixel-exact, instead of squeezing (reports the ink lost)")
    ap.add_argument("--preview", metavar="PNG", help="write a 16 x 16 picture of the 256 cells")
    a = ap.parse_args()
    if not 1 <= a.threshold <= 255:
        sys.exit("--threshold is 1 to 255")
    codes = wanted(a.latin9)
    is_bdf = a.font.lower().endswith(".bdf")
    cells = {}
    clipped = 0
    if is_bdf:
        bdf = Bdf(a.font)
        asc, desc, adv = bdf.ascent, bdf.descent, bdf.advance
        xs = a.xscale if a.xscale else (8.0 / adv if adv > W else 1.0)
        if asc + desc > H:
            sys.exit("BDF: height %d + %d rows is more than 16; a bitmap font cannot be scaled here, use a smaller one" % (asc, desc))
        info = "BDF %s: ascent %d descent %d advance %d, xscale %.3f" % (a.font, asc, desc, adv, xs)
        imgs = {c: bdf_cell_image(bdf, ch) for c, ch in codes.items()}
        if a.crop and adv > W:
            # one 8-column window for the whole font (the glyphs keep their spacing): the start column that loses the least ink
            def ink_cols(img):
                return [sum(1 for y in range(img.height) if img.getpixel((x, y))) for x in range(img.width)]
            hist = [0] * adv
            for img in imgs.values():
                if img is not None:
                    for x, n in enumerate(ink_cols(img)[:adv]):
                        hist[x] += n
            best = min(range(adv - W + 1), key=lambda s: sum(hist) - sum(hist[s:s + W]))
            lost = sum(hist) - sum(hist[best:best + W])
            imgs = {c: (img.crop((best, 0, best + W, img.height)) if img is not None else None) for c, img in imgs.items()}
            xs, adv = 1.0, W
            info = "BDF %s: ascent %d descent %d advance %d; --crop: columns %d-%d kept (pixel-exact), %d ink pixels of the whole font cut off" % (a.font, asc, desc, bdf.advance, best, best + W - 1, lost)
    else:
        xs = a.xscale if a.xscale else 1.0
        sizes = [a.size] if a.size else range(40, 4, -1)
        font = None
        for s in sizes:
            try:
                f = ImageFont.truetype(a.font, s)
            except OSError as e:
                sys.exit("cannot open %s: %s" % (a.font, e))
            asc_, desc_ = f.getmetrics()
            adv_ = max(f.getlength(ch) for ch in "MWmw@")
            if a.size or (asc_ + desc_ <= H and adv_ * xs <= W + 0.25):
                font, asc, desc, adv = f, asc_, desc_, adv_
                break
        if font is None:
            sys.exit("no size fits 16 rows and 8 columns; try --xscale")
        if asc + desc > H:
            print("warning: size %d is %d rows high, more than 16: the top / bottom will be clipped" % (a.size, asc + desc), file=sys.stderr)
        notdef = (bytes(font.getmask("￿")), font.getmask("￿").size)
        imgs = {c: ttf_cell_image(font, ch, asc, desc, adv, notdef, c >= 0xA0) for c, ch in codes.items()}
        info = "%s: size %s, ascent %d descent %d advance %.2f, xscale %.3f" % (a.font, a.size or s, asc, desc, adv, xs)
    # baseline: centre the line (ascent + descent rows) in 16 rows; a descender never goes below row 15
    base = a.baseline if a.baseline is not None else (H - (asc + desc)) // 2 + asc
    base = min(base, H - desc) if a.baseline is None else base
    adv_s = adv * xs
    ox = max(0, int(round((W - adv_s) / 2.0)))         # a narrower design is centred in the cell
    data = bytearray(256 * H)
    missing = []
    for c, img in imgs.items():
        if img is None:
            if 0x20 < c < 0x7F:
                missing.append(c)
            continue
        rows, cl = to_cell(squeeze(img, xs), ox, asc, desc, adv_s, a.threshold, base)
        clipped += cl
        data[c * H:(c + 1) * H] = bytes(rows)
    with open(a.out, "wb") as f:
        f.write(data)
    inked = sum(1 for c in range(256) if any(data[c * H:(c + 1) * H]))
    print(info)
    print("baseline row %d, cell offset %d; %d characters with ink; %d ink pixels fell outside the 8 x 16 cell" % (base, ox, inked, clipped))
    if missing:
        print("warning: the font has no glyph for ASCII codes %s" % " ".join("%02X" % c for c in missing), file=sys.stderr)
    if clipped:
        print("warning: some ink was clipped: try a smaller --size or a smaller --xscale", file=sys.stderr)
    print("wrote %s (%d bytes)" % (a.out, len(data)))
    if a.preview:
        sc = 3
        pw, ph = 16 * (W * sc + 2) + 2, 16 * (H * sc + 2) + 2
        pv = Image.new("RGB", (pw, ph), (40, 40, 60))
        d = ImageDraw.Draw(pv)
        for c in range(256):
            cx, cy = 2 + (c % 16) * (W * sc + 2), 2 + (c // 16) * (H * sc + 2)
            d.rectangle([cx, cy, cx + W * sc - 1, cy + H * sc - 1], fill=(0, 0, 0))
            for r in range(H):
                b = data[c * H + r]
                for x in range(W):
                    if b & (0x80 >> x):
                        d.rectangle([cx + x * sc, cy + r * sc, cx + x * sc + sc - 1, cy + r * sc + sc - 1], fill=(235, 235, 235))
        pv.save(a.preview)
        print("preview %s" % a.preview)


if __name__ == "__main__":
    main()
