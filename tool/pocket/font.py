"""Build the Pocket pixel face from its original 5x7 glyphs. Requires fonttools."""
from pathlib import Path

from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen

# Each pair of hex digits is one row of dots, starting at the cap line.
# Lowercase descenders extend two rows below the baseline.
rows = {
    "A": "0e11111f111111", "B": "1e11111e11111e", "C": "0f10101010100f",
    "D": "1e11111111111e", "E": "1f10101e10101f", "F": "1f10101e101010",
    "G": "0f10101311110f", "H": "1111111f111111", "I": "07020202020207",
    "J": "0702020202120c", "K": "11121418141211", "L": "1010101010101f",
    "M": "111b1515111111", "N": "11191513111111", "O": "0e11111111110e",
    "P": "1e11111e101010", "Q": "0e11111115120d", "R": "1e11111e141211",
    "S": "0e11100e01110e", "T": "1f040404040404", "U": "1111111111110e",
    "V": "11111111110a04", "W": "1111111515150a", "X": "11110a040a1111",
    "Y": "11110a04040404", "Z": "1f01020408101f",
    "a": "00000e010f110f", "b": "10101e1111111e", "c": "00000e1110110e",
    "d": "01010f1111110f", "e": "00000e111f100f", "f": "03040e04040404",
    "g": "00000f1111110f010e", "h": "10101e11111111", "i": "01000101010101",
    "j": "010001010101010106", "k": "101011121c1211", "l": "01010101010101",
    "m": "00001a15151515", "n": "00001e11111111", "o": "00000e1111110e",
    "p": "00001e1111111e1010", "q": "00000f1111110f0101", "r": "00000b0c080808",
    "s": "00000f100e011e", "t": "04040f04040403", "u": "0000111111110f",
    "v": "00001111110a04", "w": "0000111115150a", "x": "0000110a040a11",
    "y": "00001111110a04040c", "z": "00001f0204081f",
    "0": "0e11111111110e", "1": "02060202020207", "2": "0e11010204081f",
    "3": "1e01010e01011e", "4": "02060a121f0202", "5": "1f10101e01011e",
    "6": "0e10101e11110e", "7": "1f010204080808", "8": "0e11110e11110e",
    "9": "0e11110f01010e", " ": "", "!": "01010101010001", "?": "0e110102040004",
    ".": "00000000000001", ",": "000000000000010102", ":": "00000100000100",
    "%": "19190204081313", "/": "01010204081010", "-": "0000000f000000",
    "—": "0000001f000000", "…": "00000000000015", "+": "0004041f040400",
    "'": "01010000000000", "’": "01010200000000", "(": "01020202020201",
    ")": "02010101010102", "·": "00000001000000", "÷": "0004001f000400",
    "→": "0002011f010200", "°": "02050200000000",
}

def face():
    fb = FontBuilder(1000, isTTF=True)
    cmap = {ord(c): f"uni{ord(c):04X}" for c in rows}
    fb.setupGlyphOrder([".notdef", *cmap.values()])
    fb.setupCharacterMap(cmap)
    glyphs = {".notdef": TTGlyphPen(None).glyph()}
    metrics = {".notdef": (500, 0)}
    for ch, data in rows.items():
        pen = TTGlyphPen(None)
        pattern = bytes.fromhex(data)
        width = max(pattern, default=4).bit_length()
        for y, bits in enumerate(pattern):
            # Merge contiguous dots so the renderer never introduces seams.
            x = 0
            while x < width:
                start = x
                while x < width and bits & (1 << (width - 1 - x)):
                    x += 1
                if x > start:
                    # Slightly overlap the strokes to keep stair steps connected
                    # when the layout lands between physical pixels.
                    lo, hi = (6-y)*100 - 5, (7-y)*100 + 5
                    pen.moveTo((start*100, lo))
                    pen.lineTo((start*100, hi))
                    pen.lineTo((x*100 + 13, hi))
                    pen.lineTo((x*100 + 13, lo))
                    pen.closePath()
                x += 1
        name = cmap[ord(ch)]
        glyphs[name] = pen.glyph()
        metrics[name] = ((width+1)*100, 0)
    fb.setupGlyf(glyphs)
    fb.setupHorizontalMetrics(metrics)
    fb.setupHorizontalHeader(ascent=800, descent=-200)
    fb.setupNameTable(dict(familyName="Pocket", styleName="Regular",
                          fullName="Pocket Regular", psName="Pocket-Regular"))
    fb.setupOS2(sTypoAscender=800, sTypoDescender=-200, usWinAscent=800,
                usWinDescent=200, fsSelection=0x40)
    fb.setupPost()
    fb.setupMaxp()
    fb.font.recalcTimestamp = False
    fb.font["head"].created = fb.font["head"].modified = 3800000000
    fb.save(Path(__file__).resolve().parents[2] / "assets/fonts/Pocket.ttf")

if __name__ == "__main__":
    face()
