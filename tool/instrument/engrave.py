"""The scooter as an engraving, computed from its 3D model.

scooter.swift gives, for every pixel, the distance to the viewer and the number
of the part. Contours run where the part or the distance changes. Hatching
follows the form: along tubes, around wheels. Its lines grow thicker with the
shade. inlay() then sinks the drawing into the faceplate.
"""
import os
import subprocess
import numpy as np

W, H, PPM, PAD = 3840, 3240, 2640, 80      # twice the size of the drawing
YAW = .38
REAR, FRONT, AXLE, TYRE = -.47, .47, .131, .1035


def grow(m, r):
    """A round brush of radius r."""
    out = m.copy()
    for dy in range(-r, r + 1):
        k = int((r * r - dy * dy) ** .5)
        c = np.cumsum(np.pad(np.roll(m, dy, 0).astype(np.int32), ((0, 0), (k + 1, k))), 1)
        out |= (c[:, 2 * k + 1:] - c[:, :-2 * k - 1]) > 0
    return out


def soft(d, w):
    return (d / w + .5).clip(0, 1)


def borders(m):
    e = np.zeros(m.shape, bool)
    e[:, 1:] |= m[:, 1:] != m[:, :-1]
    e[1:] |= m[1:] != m[:-1]
    return e


def normals(z, part):
    gx, gy, d = np.zeros_like(z), np.zeros_like(z), z * PPM
    gx[:, 1:-1] = np.where(part[:, 2:] == part[:, :-2], (d[:, 2:] - d[:, :-2]) / 2, 0)
    gy[1:-1] = np.where(part[2:] == part[:-2], (d[2:] - d[:-2]) / 2, 0)
    n = np.sqrt(gx * gx + gy * gy + 1)
    return -gx / n, -gy / n, 1 / n


def draw(tool, tmp):
    """Grey picture, 1 is bare metal and 0 is ink."""
    path = f'{tmp}/scooter.depth'
    subprocess.run([tool, path, str(W), str(H), str(PPM), str(YAW)], check=True)
    raw = np.pad(np.fromfile(path, '<f4').reshape(H, W, 4), ((0, PAD), (0, 0), (0, 0)))
    os.remove(path)
    z, part = raw[..., 0].astype(float), raw[..., 1].round().astype(int)
    h, w = part.shape
    nx, ny, nz = normals(z, part)
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    turn = np.cos(YAW)
    at = lambda x, y, side=0: (w / 2 + (x * turn - side * np.sin(YAW)) * PPM, H - y * PPM)
    light = -.50 * nx - .62 * ny + .60 * nz
    shade = 1 - light.clip(0, 1)
    tone = ((shade - .33) / .55).clip(0, 1)
    is_ = lambda *ids: np.isin(part, ids)

    # Flat greys: metal, painted parts, rubber.
    dark, rubber = is_(53, 55), is_(45, 54)
    metal = (part > 0) & ~is_(1, 21) & ~rubber & ~dark
    img = np.ones((h, w), np.float32)
    img[metal] = (1 - .34 * shade[metal]).clip(.5, .95)
    img[dark] = (.42 - .30 * shade[dark]).clip(.07, .5)
    img[is_(43)] = .75 - .35 * shade[is_(43)]

    def hatch(m, u, step, width):
        """Lines where u is a multiple of step, width is their share of it."""
        u = u / step
        t, width = np.abs(u % 1 - .5) * 2, width.clip(0, .95)
        slope = np.hypot(*np.gradient(u)) * 2 + 1e-6
        ink = ((width - t) / slope + .5).clip(0, 1) * (width > .03)
        ink[slope > 1.1] = 0                    # too fine to print
        img[m] = np.minimum(img, 1 - ink * .93)[m]

    def tube(m, px, py, step):
        """Lines of equal angle run along a tube. (px, py) points across it."""
        hatch(m, np.degrees(np.arcsin((nx * px + ny * py).clip(-1, 1))), step, .62 * tone)

    for ids, (dx, dy), step in (((48, 49, 50), (.166, -.783), 9), ((57,), (1, 0), 9),
                                ((51,), (.13, .009), 17), ((52,), (-.084, .187), 17)):
        n = np.hypot(dx * turn, dy)
        for k in ids:
            tube(part == k, dy / n, dx * turn / n, step if k != 50 else 17)
    cx, cy = at(.19, .47)                       # the neck bends around this point
    r = np.hypot(xx - cx, yy - cy) + 1e-6
    tube(is_(47), (xx - cx) / r, (yy - cy) / r, 9)
    for k, x in ((41, REAR), (42, FRONT)):
        cx, cy = at(x, AXLE)
        hatch(part == k, np.hypot((xx - cx) / turn, yy - cy), 7.5, .55 * (tone * 1.1 + .06).clip(0, 1))
    for k in (44, 46, 55):
        m = part == k
        down = (yy - yy[m].min()) / (np.ptp(yy[m]) + 1)
        hatch(m, yy, 10, .55 * (tone * .9 + down * .32 - .05).clip(0, 1))

    for k, x in ((0, REAR), (20, FRONT)):
        cx, cy = at(x, AXLE)
        r = np.hypot((xx - cx) / turn, yy - cy)
        cx, cy = at(x, AXLE, .0275)             # the near side of the tyre
        rim, a = np.hypot((xx - cx) / turn, yy - cy) / PPM, np.arctan2(yy - cy, (xx - cx) / turn)
        m = part == 1 + k
        # Rings on the side wall, brighter towards the light.
        sheen = ((light - .45) / .5).clip(0, 1) * (.45 + .55 * np.cos(a + 2.25).clip(0, 1))
        ring = np.abs(rim * PPM / 9.5 % 1 - .5) * 2
        img[m] = (.10 + .62 * soft(sheen * .62 - ring, .25) * (sheen > .05))[m]
        # Slanted tread blocks with a nick in each.
        out, v = m & (rim > TYRE), (rim - TYRE) / .0275
        turns = (a * 44 / (2 * np.pi) + v * .95) % 1
        block = soft(np.minimum(turns - .12, .78 - turns), .05) * soft(np.minimum(v - .16, 1.05 - v), .10)
        lit = .34 + .42 * ((light + .1) / 1.1).clip(0, 1) * (.5 + .5 * np.cos(a + 2.25))
        nick = soft(.10 - np.abs(turns - .44), .05) * block
        img[out] = ((.05 + (lit - .05) * block) * (1 - .75 * nick))[out]
        # Lathe marks with two bright fans.
        fan = (.62 - .75 * np.abs(np.cos(a - .9)) ** 6 + .35 * tone).clip(0, .8)
        for n, step, width in ((3, 10.8, fan), (5, 9.2, fan), (2, 10.0, tone * .8 + .1)):
            hatch(part == n + k, r, step, .50 * width)
    img[is_(54)] = np.where(light > .55, .52, .10)[is_(54)]
    img[is_(45)] = .13

    # Contours: heavy around the scooter, lighter inside, thin on small parts.
    inner, outer = borders(part), borders(part > 0)
    inner[:, 1:] |= (np.abs(np.diff(z, axis=1)) > .012) & (part[:, 1:] > 0)
    inner[1:] |= (np.abs(np.diff(z, axis=0)) > .012) & (part[1:] > 0)
    fine = inner & (grow(is_(4, 24), 3) | grow(is_(59, 56, 46, 3, 23, 5, 25), 2))
    wire = outer & grow(is_(59, 56), 2)
    for m, r in ((inner & ~fine, 3), (fine, 2)):
        img[grow(m, r)] = .05
    for m, r in ((outer & ~wire, 6), (wire, 3)):
        img[grow(m, r)] = .04
    return img.reshape(h // 2, 2, w // 2, 2).mean((1, 3))


def fit(img, width):
    """Crop to the drawing and scale it to width pixels."""
    solid = img < .93
    x, y = np.where(solid.sum(0) > 2)[0], np.where(solid.sum(1) > 2)[0]
    img = img[y[0]:y[-1] + 1, x[0]:x[-1] + 1]
    h, w = img.shape
    height = round(width * h / w)
    out = subprocess.run(['ffmpeg', '-v', 'error', '-f', 'rawvideo', '-pix_fmt', 'gray', '-s', f'{w}x{h}', '-i', '-',
                          '-vf', f'scale={width}:{height}:flags=lanczos', '-f', 'rawvideo', '-pix_fmt', 'gray', '-'],
                         input=(img.clip(0, 1) * 255 + .5).astype(np.uint8).tobytes(), capture_output=True, check=True)
    return np.frombuffer(out.stdout, np.uint8).reshape(height, width) / 255


def inlay(a, plate, blur, margin):
    """Transparent picture that looks cut into a plate of the given colour."""
    a = np.pad(a, margin, constant_values=1)
    a = np.where(a > .96, 1, a)
    # Metal stays close to the plate, ink stays ink.
    tone = np.where(a > .55, 1 - (1 - a) * .40, np.where(a > .4, np.interp(a, [.4, .55], [.4, .82]), a))
    # Light from the upper left catches the far edge of every cut.
    ink = blur(1 - a, 1)
    lit = (np.roll(ink, (2, 2), (0, 1)) - ink).clip(0, 1)
    dim = (np.roll(ink, (-2, -2), (0, 1)) - ink).clip(0, 1)
    tone = tone * (1 - .16 * dim)
    gain = .30 * lit * a
    level = plate * tone + gain
    # Black darkens the plate, white lightens it. The grain shows through both.
    up = level > plate
    alpha = np.where(up, (level - plate) / (1 - plate), 1 - level / plate)
    return np.dstack([up * 1.0] * 3 + [alpha])
