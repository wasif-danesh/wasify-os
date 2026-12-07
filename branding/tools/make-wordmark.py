"""Make the "Wasify OS" wordmark and lockup SVGs, with the letters as outlines (no font needed to show them).

    python make-wordmark.py <Inter variable font: .ttf, .otf or .woff2> <branding folder>

Needs fontTools (and brotli for .woff2). Inter is under the SIL Open Font Licence.
Writes logo/wasify-os-wordmark-{dark,light}.svg and logo/wasify-os-lockup-{dark,light}.svg:
"dark" is for dark backgrounds (light letters), "light" for light backgrounds.
"""

import sys
from pathlib import Path

from fontTools.pens.boundsPen import BoundsPen
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

NAVY, PERIWINKLE = "#1A1A2E", "#7C9CFF"
COLOURS = {  # variant -> (colour of "Wasify", colour of "OS")
    "dark": ("#FFFFFF", PERIWINKLE),
    "light": (NAVY, "#4F6FE8"),  # a deeper periwinkle, so "OS" reads on white
}
WEIGHT_NAME, WEIGHT_OS = 650, 400  # "Wasify" strong, "OS" lighter
TRACKING = -0.01  # of the em, between letters (Inter is set a little tight at display sizes)
SPACE = 0.26  # of the em, between "Wasify" and "OS"


def instance(path: str, weight: int) -> TTFont:
    font = TTFont(path)
    return instantiateVariableFont(font, {"wght": weight}, inplace=False)


def kern(font: TTFont, left: str, right: str) -> int:
    """Pair kerning from GPOS (PairPos format 1 and 2), 0 when the pair has none."""
    if "GPOS" not in font:
        return 0
    for lookup in font["GPOS"].table.LookupList.Lookup:
        for sub in lookup.SubTable:
            if sub.LookupType == 9:  # extension
                sub = sub.ExtSubTable
            if getattr(sub, "LookupType", None) != 2 and type(sub).__name__ != "PairPos":
                continue
            cov = sub.Coverage.glyphs
            if left not in cov:
                continue
            if sub.Format == 1:
                for rec in sub.PairSet[cov.index(left)].PairValueRecord:
                    if rec.SecondGlyph == right and rec.Value1 is not None:
                        return getattr(rec.Value1, "XAdvance", 0) or 0
            elif sub.Format == 2:
                c1 = sub.ClassDef1.classDefs.get(left, 0)
                c2 = sub.ClassDef2.classDefs.get(right, 0)
                v = sub.Class1Record[c1].Class2Record[c2].Value1
                if v is not None and getattr(v, "XAdvance", 0):
                    return v.XAdvance
    return 0


def outline(font: TTFont, text: str, x0: float) -> tuple[str, float, tuple[float, float, float, float]]:
    """SVG path data for `text` set from x0 on the baseline (y grows up, font units); end x; ink bounds."""
    cmap, glyphs, hmtx = font.getBestCmap(), font.getGlyphSet(), font["hmtx"]
    em = font["head"].unitsPerEm
    pen = SVGPathPen(glyphs)
    bounds = BoundsPen(glyphs)
    x = x0
    names = [cmap[ord(c)] for c in text]
    for i, name in enumerate(names):
        glyphs[name].draw(TransformPen(pen, (1, 0, 0, 1, x, 0)))
        glyphs[name].draw(TransformPen(bounds, (1, 0, 0, 1, x, 0)))
        x += hmtx[name][0] + TRACKING * em
        if i + 1 < len(names):
            x += kern(font, name, names[i + 1])
    return pen.getCommands(), x, bounds.bounds


def main(font_path: str, out: Path) -> None:
    strong, light = instance(font_path, WEIGHT_NAME), instance(font_path, WEIGHT_OS)
    em = strong["head"].unitsPerEm
    cap = strong["OS/2"].sCapHeight
    name_d, end, b1 = outline(strong, "Wasify", 0)
    os_d, end2, b2 = outline(light, "OS", end + SPACE * em)
    x_min, y_min = min(b1[0], b2[0]), min(b1[1], b2[1])
    x_max, y_max = max(b1[2], b2[2]), max(b1[3], b2[3])
    pad = 0.04 * em
    w, h = x_max - x_min + 2 * pad, y_max - y_min + 2 * pad
    # font units have y up; SVG has y down: flip about the ink box
    flip = f"matrix(1 0 0 -1 {pad - x_min:.1f} {y_max + pad:.1f})"

    tile = (Path(out) / "logo" / "wasify-os.svg").read_text()
    tile_body = tile[tile.index("<rect") : tile.index("</svg>")]

    for variant, (c_name, c_os) in COLOURS.items():
        word = (
            f'<g transform="{flip}"><path fill="{c_name}" d="{name_d}"/>'
            f'<path fill="{c_os}" d="{os_d}"/></g>'
        )
        (out / "logo" / f"wasify-os-wordmark-{variant}.svg").write_text(
            f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w:.0f} {h:.0f}" '
            f'width="{w:.0f}" height="{h:.0f}">\n  <title>Wasify OS</title>\n  {word}\n</svg>\n'
        )
        # lockup: the tile as tall as 1.9 cap heights, centred on the capitals, then the wordmark
        size = 1.9 * cap
        s = size / 896  # the tile is 896 units inside its 1024 box (64 margin)
        gap = 0.55 * cap
        word_x = size + gap
        lw = word_x + (x_max - x_min)
        lh = size
        base = size / 2 + cap / 2  # baseline, so the capitals sit in the tile's middle
        (out / "logo" / f"wasify-os-lockup-{variant}.svg").write_text(
            f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {lw:.0f} {lh:.0f}" '
            f'width="{lw:.0f}" height="{lh:.0f}">\n  <title>Wasify OS</title>\n'
            f'  <g transform="matrix({s:.5f} 0 0 {s:.5f} {-64 * s:.2f} {-64 * s:.2f})">{tile_body}</g>\n'
            f'  <g transform="matrix(1 0 0 -1 {word_x - x_min:.1f} {base:.1f})">'
            f'<path fill="{c_name}" d="{name_d}"/><path fill="{c_os}" d="{os_d}"/></g>\n</svg>\n'
        )
    print("wrote the wordmark and lockup, dark and light, into", out / "logo")


if __name__ == "__main__":
    main(sys.argv[1], Path(sys.argv[2]))
