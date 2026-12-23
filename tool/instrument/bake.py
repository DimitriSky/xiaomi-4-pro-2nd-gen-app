#!/usr/bin/env python3
"""Machined parts of the Instrument theme.

Every part is a height map drawn with formulas, lit by trace.swift and saved
to assets/instrument. Sizes are in dp at three pixels per dp.

    /usr/bin/python3 tool/instrument/bake.py [--draft] [part …]
"""
import os, subprocess, sys
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, '../../assets/instrument')
TMP = os.environ.get('INSTRUMENT_TMP', '/tmp/instrument')
S = 3
PLATE = np.array([.793, .780, .757])          # the faceplate, as the app paints it
ALU, STEEL = (.80, .785, .765), (.86, .85, .84)
INK, CREAM, SIGNAL = (.018, .018, .020), (.80, .74, .61), (1.0, .205, .004)
rng = np.random.default_rng(7)


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def blur(a, r):
    """Three box passes, close to a Gaussian of radius r pixels."""
    n = max(1, int(round(r)))
    if n < 1 or r <= 0:
        return a
    for axis in (0, 1):
        for _ in range(3):
            p = np.pad(a, [(n + 1, n) if i == axis else (0, 0) for i in range(2)], mode='edge')
            c = np.cumsum(p, axis=axis, dtype=np.float64)
            take = lambda s: np.take(c, s, axis=axis)
            k = a.shape[axis]
            a = (take(np.arange(2 * n + 1, k + 2 * n + 1)) - take(np.arange(0, k))) / (2 * n + 1)
    return a


class Part:
    """A piece of faceplate, w by h dp, with the origin in its centre."""

    def __init__(self, w, h):
        self.w, self.h = int(round(w * S)), int(round(h * S))
        y, x = np.mgrid[0:self.h, 0:self.w].astype(np.float64)
        self.x, self.y = (x + .5 - self.w / 2) / S, (y + .5 - self.h / 2) / S
        # Bead-blasted skin. The bare plate stays smooth: the app draws its own.
        self.grain = blur(rng.normal(size=(self.h, self.w)), 1) / .33
        self.z = np.zeros((self.h, self.w))
        self.brush = np.zeros((self.h, self.w))
        self.rgb = np.ones((self.h, self.w, 3)) * ALU
        self.rough = np.full((self.h, self.w), .62)
        self.metal = np.ones((self.h, self.w))
        self.glow = np.zeros((self.h, self.w))
        self.solid = np.zeros((self.h, self.w))    # what replaces the plate entirely

    def pill(self, w, h, r=None):
        r = min(w, h) / 2 if r is None else r
        qx, qy = np.abs(self.x) - w / 2 + r, np.abs(self.y) - h / 2 + r
        return np.minimum(np.maximum(qx, qy), 0) + np.hypot(np.maximum(qx, 0), np.maximum(qy, 0)) - r

    def paint(self, mask, rgb=None, rough=None, metal=None):
        for name, v in (('rgb', rgb), ('rough', rough), ('metal', metal)):
            if v is None:
                continue
            a = getattr(self, name)
            m = mask[..., None] if name == 'rgb' else mask
            setattr(self, name, a * (1 - m) + np.asarray(v) * m)

    def cover(self, mask):
        self.solid = np.maximum(self.solid, mask)


def trace(part, name, samples):
    os.makedirs(TMP, exist_ok=True)
    cells = np.dstack([part.z, part.rgb, part.rough, part.metal, part.glow, part.brush])
    src, dst = f'{TMP}/{name}.in', f'{TMP}/{name}.out'
    cells.astype('<f4').tofile(src)
    subprocess.run([f'{TMP}/trace', src, dst, str(part.w), str(part.h), str(S), str(samples)], check=True)
    out = np.fromfile(dst, '<f4').reshape(part.h, part.w, 4).astype(np.float64)
    os.remove(src), os.remove(dst)
    return out


def flat(samples):
    """What the plain plate looks like, to match exposure and white balance."""
    p = Part(40, 40)
    v = trace(p, 'flat', samples)[20:-20, 20:-20, :3].mean((0, 1))
    return v


def encode(c):
    c = np.clip(c, 0, None)
    # A soft shoulder keeps the brightest bevels from burning out.
    c = np.where(c > .72, .72 + .28 * (1 - np.exp(-(c - .72) / .28)), c)
    return np.where(c <= .0031308, 12.92 * c, 1.055 * np.power(np.maximum(c, 1e-9), 1 / 2.4) - .055)


def save(name, rgba, quality=92):
    h, w = rgba.shape[:2]
    png = f'{TMP}/{name}.png'
    raw = (np.clip(rgba, 0, 1) * 255 + .5).astype(np.uint8).tobytes()
    subprocess.run(['ffmpeg', '-v', 'error', '-y', '-f', 'rawvideo', '-pix_fmt', 'rgba', '-s', f'{w}x{h}',
                    '-i', '-', png], input=raw, check=True)
    subprocess.run(['cwebp', '-quiet', '-q', str(quality), '-alpha_q', '95', '-m', '6', png, '-o',
                    f'{OUT}/{name}.webp'], check=True)
    print(f'{name:12s} {w}x{h}  {os.path.getsize(f"{OUT}/{name}.webp") / 1024:.0f} KB')


LINEAR = np.where(PLATE <= .04045, PLATE / 12.92, ((PLATE + .055) / 1.055) ** 2.4)


def finish(part, name, samples, base, light=False):
    """Colour where the part is solid, translucent shade where the plate shows."""
    out = trace(part, name, samples)
    c = out[..., :3] / base * LINEAR
    look = encode(c)
    m = np.clip(part.solid, 0, 1)
    ratio = (look / PLATE).mean(-1)
    # The app paints its own plate, so only the shade cast on it is kept.
    ratio = 1 + (blur(ratio, 2.2) - 1) * smooth(.006, .035, 1 - blur(ratio, 6))
    alpha = np.clip(1 - ratio, 0, 1)
    veil = np.array([.06, .055, .05])
    # Fade to nothing at the border of the picture.
    ex = np.minimum(np.arange(part.w) + .5, part.w - np.arange(part.w) - .5) / S
    ey = np.minimum(np.arange(part.h) + .5, part.h - np.arange(part.h) - .5) / S
    alpha = alpha * smooth(0, 5, ex)[None] * smooth(0, 5, ey)[:, None]
    a = m + (1 - m) * alpha
    rgb = (look * m[..., None] + veil * ((1 - m) * alpha)[..., None]) / np.maximum(a, 1e-4)[..., None]
    save(name, np.dstack([rgb, a]))
    return out


def edge(d, at=0.0, soft=.33):
    """1 inside the outline d < at, antialiased."""
    return smooth(soft, -soft, d - at)


# Parts ---------------------------------------------------------------------

def handle(w, h, margin=22, knurl=True, tall=11.0, dish=0.0):
    """The sliding knob: a knurled wall around a brushed top."""
    p = Part(w + 2 * margin, h + 2 * margin)
    d = p.pill(w, h)
    band = 6.0 if knurl else 2.2
    # Position along the outline, so the knurl runs evenly around the ends.
    r, flat_ = h / 2, max(0, w - h) / 2
    ang = np.arctan2(p.y, np.abs(p.x) - flat_)
    along = np.where(np.abs(p.x) > flat_, ang * r, np.sign(p.y) * r * np.pi / 2 + (flat_ - np.abs(p.x)) * np.sign(p.y))
    along = along * np.sign(p.x + 1e-9)
    body = edge(d)
    wall = smooth(0, -1.4, d)
    z = tall * (.55 + .45 * wall)
    if knurl:
        pitch = 2 * np.pi * r / round(2 * np.pi * r / 2.35)
        u, v = along / pitch, d / 2.35
        a, b = np.abs((u + v) % 1 - .5) * 2, np.abs((u - v) % 1 - .5) * 2
        teeth = np.minimum(1 - a, 1 - b)
        ring = smooth(-.7, -1.5, d) * smooth(-band - .3, -band + .4, d)
        z = z - .95 * ring * (1 - smooth(0, .75, teeth))
    # A polished shoulder steps up from the knurl to the brushed face.
    face = smooth(-band, -band - 1.5, d)
    z = z + 1.5 * face - .55 * smooth(-band + .35, -band, d) * (1 - face)
    if dish:
        z = z - dish * smooth(-band - 1, -h / 2, d)
    if w - h < 1:
        radius = np.hypot(p.x, p.y)
        steps = np.arange(0, h, .30)
        lines = np.interp(radius, steps, rng.normal(size=len(steps)))
        turn = np.arctan2(p.y, p.x) + np.pi / 2
        z = z - .5 * smooth(1.5, .4, radius)       # centre mark of the lathe
    else:
        k = 90
        c = np.cumsum(np.pad(rng.normal(size=(p.h, p.w)), ((0, 0), (k, k)), mode='wrap'), axis=1)
        lines = .4 * rng.normal(size=(p.h, 1)) + (c[:, 2 * k:] - c[:, :-2 * k])[:, :p.w] / np.sqrt(2 * k)
        turn = np.zeros_like(p.x)
        z = z - 4.2 * face * (p.y / (h / 2)) ** 2     # a barely domed top
    z = z + face * .011 * lines
    p.brush = np.where(face > .9, turn % np.pi + 10, 0)
    p.z = p.z * (1 - body) + z * body
    p.paint(body, STEEL, .30, 1.0)
    p.paint(face, np.array(STEEL) * .98, .42 if w - h < 1 else .20, 1.0)
    p.paint(body * smooth(-band + .3, -band - .2, d) * (1 - smooth(-band - 1.1, -band - 1.5, d)), STEEL, .14, 1.0)
    p.cover(body)
    return p


def slot(h, w=480, margin=10, deep=7.0, floor=None):
    """A milled channel. Its floor is bare metal or enamel."""
    p = Part(w + 2 * margin, h + 2 * margin)
    d = p.pill(w, h)
    lip = 3.0
    raised = smooth(.6, -.5, d) * smooth(-lip - .1, -lip + 1.0, d)
    inside = smooth(-lip + .1, -lip - 1.1, d)
    p.z = 1.5 * raised - deep * inside + .020 * p.grain * inside
    p.paint(edge(d) * (1 - inside), STEEL, .33, 1.0)
    if floor is not None:
        m = edge(d, -lip - .9)
        p.paint(m, floor, .5, 0.0)
        p.z = p.z - .008 * p.grain * m
    p.cover(edge(d, .2))
    return p


def button(size, h=None, margin=16):
    """A round or long push button, turned smooth with a shallow dish."""
    h = h or size
    p = Part(size + 2 * margin, h + 2 * margin)
    # A dark gap separates the button from the plate.
    d = p.pill(size, h)
    ring = p.pill(size + 2.4, h + 2.4)
    gap = edge(ring) * (1 - edge(d))
    body = edge(d)
    z = 4.6 * (.35 + .65 * smooth(0, -2.0, d)) - .9 * smooth(-3.2, -h / 2, d)
    p.z = z * body - 2.2 * gap + .012 * p.grain * body
    p.paint(gap, (.16, .16, .16), .6, .4)
    p.paint(body, STEEL, .34, 1.0)
    if size == h:
        p.brush = np.where((d < -3.4), (np.arctan2(p.y, p.x) + np.pi / 2) % np.pi + 10, 0)
    p.cover(edge(ring))
    return p


def bezel(shape, w, h, wide=5.2, high=4.4, deep=4.0, face=CREAM, margin=14):
    """A chrome-plated frame around a sunken dial."""
    p = Part(w + 2 * margin, h + 2 * margin)
    d = shape(p)
    out = edge(d)
    rise = smooth(0, -1.5, d)
    crown = 1 - ((np.clip(-d, 0, wide) - wide / 2) / (wide / 2)) ** 2
    fall = smooth(-wide, -wide - 1.6, d)
    p.z = high * rise * (.72 + .28 * crown) * (1 - fall) - deep * fall
    p.paint(out, STEEL, .20, 1.0)
    dial = edge(d, -wide - 1.3)
    p.paint(dial, face, .55, 0.0)
    p.z = p.z + .006 * p.grain * dial
    p.cover(out)
    return p


def arch(w, h, r=17, crown=15.0):
    """The big dial: a rounded box whose top edge is gently arched."""
    def shape(p):
        lift = crown * (1 - (2 * p.x / w) ** 2)
        y = p.y - crown / 2
        qx, qy = np.abs(p.x) - w / 2 + r, np.abs(y + 0) - (h - crown) / 2 + r
        qy = np.where(y < 0, qy - lift, qy)
        return np.minimum(np.maximum(qx, qy), 0) + np.hypot(np.maximum(qx, 0), np.maximum(qy, 0)) - r
    return shape


def lamp(glowing):
    """A pilot lamp. Lit, it throws its colour on the metal around it."""
    p = Part(120, 120)
    d = p.pill(38, 38)
    wide = 5.6
    crown = 1 - ((np.clip(-d, 0, wide) - wide / 2) / (wide / 2)) ** 2
    p.z = 4.8 * smooth(0, -1.5, d) * (.7 + .3 * crown)
    p.paint(edge(d), STEEL, .19, 1.0)
    r = np.hypot(p.x, p.y)
    jewel = edge(d, -wide - .2)
    dome = np.sqrt(np.clip(1 - (r / 13.6) ** 2, 0, 1))
    facet = .10 * np.cos(p.x * 2.6) * np.cos(p.y * 2.6)
    p.z = p.z * (1 - jewel) + (-1.2 + 5.2 * dome + facet) * jewel
    p.paint(jewel, (.060, .030, .018), .07, 0.0)
    p.glow = jewel * (5.0 + 3.0 * dome) if glowing else p.glow
    p.cover(edge(d))
    return p


def scooter(w=372, h=318, per_metre=258, yaw=.38, over=2):
    """The scooter as a low relief with ink run into the engraved outlines."""
    build('scooter')
    W, H = int(w * S * over), int(h * S * over)
    path = f'{TMP}/scooter.depth'
    subprocess.run([f'{TMP}/scooter', path, str(W), str(H), str(per_metre * S * over), str(yaw)], check=True)
    raw = np.fromfile(path, '<f4').reshape(H, W, 4).astype(np.float64)
    os.remove(path)
    lift = int(9 * S * over)                       # room for the ground shadow
    raw = np.roll(raw, -lift, axis=0)
    raw[-lift:] = 0
    depth, part = raw[..., 0], raw[..., 1].astype(int)
    solid = part > 0

    # Each part keeps its own roundness, but not its place in depth.
    y, x = np.mgrid[0:H, 0:W] / (S * over)
    z = np.zeros((H, W))
    for k in np.unique(part[solid]):
        m = part == k
        A = np.stack([x[m], y[m], np.ones(m.sum())], 1)
        fit, *_ = np.linalg.lstsq(A, depth[m], rcond=None)
        rest = (depth[m] - A @ fit) * per_metre
        z[m] = np.clip(rest - np.percentile(rest, 50), -5, 5)
    low = {44: 1.6, 47: 2.6, 48: 3.0, 49: 3.7, 50: 3.5, 41: 2.5, 42: 2.5, 45: 1.5, 46: 1.9, 51: 2.9, 52: 3.2,
           53: 3.6, 54: 4.2, 55: 4.2, 56: 3.6, 57: 3.4, 58: 3.5, 59: 2.6, 43: 2.6}
    wheel = {1: 2.0, 2: 2.3, 3: 1.5, 4: 2.0, 5: 2.6, 6: 3.2}
    base = np.zeros((H, W))
    for k in np.unique(part[solid]):
        base[part == k] = low.get(k, wheel.get(k % 20 if k < 41 else k, 2.0))
    z = np.where(solid, base + .42 * z, 0)

    # Outlines: where parts meet, and where one part passes in front of itself.
    line = np.zeros((H, W))
    for dx, dy in ((1, 0), (0, 1), (1, 1), (1, -1)):
        other, far = np.roll(part, (dy, dx), (0, 1)), np.roll(depth, (dy, dx), (0, 1))
        step = (other != part) | (solid & (other == part) & (np.abs(far - depth) > .022))
        line = np.maximum(line, step)
    def thick(a, r):
        return smooth(.10, .34, blur(a.astype(float), r * over))
    outer = np.zeros((H, W))
    for dx, dy in ((1, 0), (0, 1), (1, 1), (1, -1)):
        outer = np.maximum(outer, np.roll(solid, (dy, dx), (0, 1)) != solid)
    ink = np.maximum(thick(line, .8), thick(outer, 1.35))
    small = lambda a: a.reshape(H // over, over, W // over, over).mean((1, 3))

    p = Part(w, h)
    p.z = small(blur(z, 1.1 * over)) - 1.1 * small(ink) + .012 * p.grain * small(solid * 1.0)
    dark = lambda *ids: small(np.isin(part, ids).astype(float))
    p.paint(small(solid * 1.0), np.array(STEEL) * .97, .36, 1.0)
    p.paint(dark(1, 21), (.045, .045, .047), .55, .15)
    p.paint(dark(45, 54), (.05, .05, .052), .6, .1)
    p.paint(dark(3, 23), np.array(STEEL) * .62, .40, 1.0)
    p.paint(dark(55, 58), (.03, .03, .035), .12, 0.0)
    p.paint(dark(43), np.array(SIGNAL) * (.8, .5, 1), .25, 0.0)
    p.paint(small(ink), INK, .45, 0.0)
    p.cover(np.clip(small(np.maximum(solid, ink)), 0, 1))
    return p


PARTS = {
    'scooter': scooter,
    'knob': lambda: handle(72, 72),
    'pill72': lambda: handle(476, 72),
    'pill84': lambda: handle(476, 84),
    'pill50': lambda: handle(476, 50, margin=14, knurl=False, tall=5.5),
    'knob26': lambda: handle(26, 26, margin=10, knurl=False, tall=5.0),
    'slot84': lambda: slot(84),
    'slot84on': lambda: slot(84, floor=SIGNAL),
    'slot96': lambda: slot(96),
    'slot96on': lambda: slot(96, floor=SIGNAL),
    'slot58': lambda: slot(58, deep=4.5),
    'slot32': lambda: slot(32, w=54, margin=6, deep=3.5),
    'slot32on': lambda: slot(32, w=54, margin=6, deep=3.5, floor=SIGNAL),
    'button': lambda: button(48),
    'action': lambda: button(476, 64),
    'range': lambda: bezel(arch(218, 160), 218, 160),
    'battery': lambda: bezel(lambda p: p.pill(112, 112), 112, 112, wide=4.8),
    'counter': lambda: bezel(lambda p: p.pill(116, 40, 6), 116, 40, wide=3.4, high=3.0, deep=5.0, face=(.03, .03, .032)),
}


def bake_lamp(samples, base):
    finish(lamp(False), 'lamp', samples, base)
    out = trace(lamp(True), 'lamplight', samples)
    # Only the lamp's own light, tinted as it is added on screen.
    got = out[..., 3]
    r = np.hypot(*np.meshgrid(*[(np.arange(n) + .5 - n / 2) / S for n in (out.shape[1], out.shape[0])]))
    # A hot filament behind the jewel, and a wide glow on the plate.
    jewel = smooth(13.6, 12.6, r)
    got = blur(got, 1.2)
    a = np.where(r < 13.2, .62 + .38 * np.exp(-(r / 7.5) ** 2) + .03 * out[..., 0], 1 - np.exp(-got * 6.0))
    a = np.clip(a, 0, 1) * smooth(59, 40, r)
    hot = jewel * np.exp(-((r / 6.2) ** 2))
    save('lamplight', np.dstack([np.ones_like(a), .34 + .10 * jewel + .46 * hot, .03 + .62 * hot ** 1.5, a]))


def bake_grain(n=256):
    """A seamless tile of bead-blasted skin, lit from the upper left."""
    f = np.hypot(*np.meshgrid(np.fft.fftfreq(n), np.fft.fftfreq(n)))
    skin = np.fft.ifft2(np.fft.fft2(rng.normal(size=(n, n))) * np.exp(-((f - .16) / .10) ** 2)).real
    light = np.roll(skin, 1, 0) - np.roll(skin, -1, 0) + np.roll(skin, 1, 1) - np.roll(skin, -1, 1)
    light = light / light.std()
    a = np.clip(np.abs(light) * .020, 0, .09)
    save('grain', np.dstack([np.where(light > 0, 1.0, 0.0)] * 3 + [a]), 70)


def build(tool):
    src, out = f'{HERE}/{tool}.swift', f'{TMP}/{tool}'
    if not os.path.exists(out) or os.path.getmtime(src) > os.path.getmtime(out):
        subprocess.run(['swiftc', '-O', src, '-o', out], check=True)


def main():
    names = [a for a in sys.argv[1:] if not a.startswith('--')] or [*PARTS, 'lamp', 'grain']
    samples = 60 if '--draft' in sys.argv else 420
    os.makedirs(TMP, exist_ok=True), os.makedirs(OUT, exist_ok=True)
    build('trace')
    base = flat(600)
    for name in names:
        if name == 'grain':
            bake_grain()
        elif name == 'lamp':
            bake_lamp(samples, base)
        else:
            finish(PARTS[name](), name, samples, base)


if __name__ == '__main__':
    main()
