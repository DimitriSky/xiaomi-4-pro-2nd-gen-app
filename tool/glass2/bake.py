"""Pack the path-traced light groups into the four Glass 2 textures.

python3 tool/glass2/bake.py out.raw 1248 1536 assets/glass2

light  R: filament radiance (sqrt)   G: mean position on the path   B: its spread
glass  R: studio softboxes           G: horizon backlight           B: transmission
lamps  R: wheel rings                G: headlamp                    B: tail light
day    grey: the same glass in a white studio
The filament texture stores moments, so any fill level or travelling pulse can be
evaluated per pixel. Needs numpy and cwebp.
"""
import os, struct, subprocess, sys, zlib
import numpy as np

raw, w, h, target = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4]
S = np.fromfile(raw, np.float32).reshape(h, w, 12)
u = w / 1248


def blur(a, sigma):
    r = int(sigma * 3 + 1)
    k = np.exp(-np.arange(-r, r + 1) ** 2 / (2 * sigma * sigma)); k /= k.sum()
    n = 1
    while n < max(h, w) + 2 * r: n *= 2
    for axis in (0, 1):
        size = a.shape[axis]
        p = np.pad(a, [(r, r) if i == axis else (0, 0) for i in (0, 1)], mode='edge')
        shape = [-1 if i == axis else 1 for i in (0, 1)]
        f = np.fft.irfft(np.fft.rfft(p, n, axis) * np.fft.rfft(k, n).reshape(shape), n, axis)
        a = np.take(f, range(2 * r, 2 * r + size), axis)
    return a.astype(np.float32)


def spikes(a, limit=2.2):
    """Tame isolated paths that found a lamp by luck."""
    s = np.stack([np.roll(np.roll(a, dy, 0), dx, 1) for dy in (-1, 0, 1) for dx in (-1, 0, 1) if dx or dy])
    return np.minimum(a, np.sort(s, 0)[5] * limit + .004)


floor = np.clip(S[..., 10], 0, 1)
inner, outer = blur(floor, 1.6 * u), blur(floor, 5 * u)


def clean(a):
    """The floor is smooth by nature. Denoise it without touching the glass."""
    a = spikes(a)
    near = blur(a * floor, 1.6 * u) / np.maximum(inner, 1e-3)
    far = blur(a * floor, 5 * u) / np.maximum(outer, 1e-3)
    soft = np.clip((outer - .80) / .2, 0, 1)
    return a * (1 - floor) + floor * (near * (1 - soft) + far * soft)


def bloom(a, near=.05, wide=.05):
    return a + near * blur(a, 9 * u) + wide * blur(a, 38 * u)


def png(path, a):
    a = np.ascontiguousarray((np.clip(a, 0, 1) * 255 + .5).astype(np.uint8))
    chunk = lambda t, d: struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))
    rows = b''.join(b'\0' + a[y].tobytes() for y in range(h))
    open(path, 'wb').write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0))
                           + chunk(b'IDAT', zlib.compress(rows, 1)) + chunk(b'IEND', b''))


def save(name, *channels):
    os.makedirs(target, exist_ok=True)
    path = f'{target}/{name}.png'
    png(path, np.stack(channels, -1))
    subprocess.run(['cwebp', '-quiet', '-near_lossless', '60', '-m', '6', path, '-o', f'{target}/{name}.webp'], check=True)
    os.remove(path)
    print(name, os.path.getsize(f'{target}/{name}.webp') // 1024, 'KB')


# Moments are linear in light, so bloom stays correct at every fill level.
I, M, Q = (bloom(clean(S[..., i])) for i in (0, 1, 2))
mean = M / np.maximum(I, 1e-6)
spread = np.sqrt(np.maximum(Q / np.maximum(I, 1e-6) - mean ** 2, 0))
quiet = np.clip(I / .004, 0, 1)
ease = lambda a: np.sqrt(np.clip(a, 0, 1))
save('light', ease(I / 1.6), mean * quiet + blur(mean, 12 * u) * (1 - quiet), spread * 2 * quiet + blur(spread * 2, 12 * u) * (1 - quiet))
save('glass', ease(clean(S[..., 3]) / 2), ease(clean(S[..., 4])), np.clip(clean(S[..., 5]), 0, 1))
save('lamps', ease(bloom(clean(S[..., 6])) / 1.6), ease(bloom(clean(S[..., 7]), .10, .16) / 4), ease(bloom(clean(S[..., 8]), .12, .12) / 2))
grey = np.clip(clean(S[..., 9]) / 1.4, 0, 1) ** (1 / 2.2)
save('day', grey, grey, grey)
