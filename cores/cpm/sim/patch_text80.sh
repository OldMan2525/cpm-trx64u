#!/bin/sh
# patch_text80.sh <out.v>: writes the patched text80.v the benches compile (rtl/src/text80.v + rtl/text80-font.patch; rtl/src stays pristine).
# patch_text80.sh --check: proves that the committed rtl/text80_font.v (what the build reads, so Vivado needs no `patch`) equals that result.
here=$(cd "$(dirname "$0")/.." && pwd)
if [ "$1" = "--check" ]; then
    t=$(mktemp); patch -F0 -s -o "$t" "$here/rtl/src/text80.v" "$here/rtl/text80-font.patch" || exit 1
    if cmp -s "$t" "$here/rtl/text80_font.v"; then echo "text80_font.v: identical to text80.v + text80-font.patch"; rm -f "$t"; exit 0; fi
    echo "text80_font.v differs from text80.v + text80-font.patch"; rm -f "$t"; exit 1
fi
patch -F0 -s -o "$1" "$here/rtl/src/text80.v" "$here/rtl/text80-font.patch"
