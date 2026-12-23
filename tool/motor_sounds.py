"""Deterministic motor cues: two mechanical sets and two for Glass v2.

Mono PCM16, 44.1 kHz.
"""
import math
import random
import struct
import wave
from pathlib import Path

RATE = 44100
OUT = Path(__file__).resolve().parents[1] / 'assets' / 'sounds'
OUT.mkdir(parents=True, exist_ok=True)


def render(name, deep, release):
    rng = random.Random(name)
    length = (.37 if deep else .23) + (.135 if release else 0)
    mix = [0.] * int(RATE * length)

    def contact(at, gain, scale, weight):
        # A short broadband impulse excites a handful of fixed, inharmonic
        # modes. Short decay on the highest partials keeps the attack dry.
        modes = [(133, .69, 30), (248, .51, 37), (415, .24, 53), (627, .19, 66),
                 (912, .11, 78), (1427, .11, 83), (2314, .07, 130)] if weight else [
                 (364, .38, 73), (582, .36, 83), (998, .27, 88), (1559, .25, 93),
                 (2764, .16, 104), (3613, .09, 132), (5187, .08, 218)]
        partials = [(math.tau * scale * hz, amp, decay, rng.uniform(0, math.tau))
                    for hz, amp, decay in modes]
        start = round(at * RATE)
        smooth = 0
        for i in range(len(mix) - start):
            t = i / RATE
            noise = rng.uniform(-1, 1)
            smooth += (.12 if weight else .5) * (noise - smooth)
            impact = sum(math.sin(w*t + phi)*amp*math.exp(-decay*t)
                         for w, amp, decay, phi in partials)
            impact += (smooth * 1.1 + noise * .13) * math.exp(-152*t)
            mix[start+i] += gain * min(1., 2700*t) * impact

    # One bolt seating vs. two lighter catches disengaging. No oscillator glides.
    if release:
        gap = .136 if deep else .111
        contact(0, .79, 1.31, deep)
        contact(.008, .28, 1.56, False)
        contact(gap, 1., 1.63, deep)
        contact(gap+.012, .29, 1.83, False)
        contact(gap+.024, .12, 1.17, deep)
    else:
        contact(0, .57, 1.14, False)
        contact(.009, 1., .94, deep)
        contact(.018, .39, .79, deep)
        contact(.034, .19, 1.17, False)
    # Diffuse early reflections and a small enclosure return.
    for delay, gain in [(.0037, .18), (.0063, .11), (.0131, .12), (.023, .065)]:
        n = round(delay * RATE)
        for i in range(n, len(mix)):
            mix[i] += mix[i-n] * gain
    save(name, mix)


def save(name, mix, drive=1.9, level=25700):
    peak = max(map(abs, mix))
    frames = [int(level * math.tanh(drive*v/peak)) for v in mix]
    with wave.open(str(OUT / (name + '.wav')), 'wb') as wav:
        wav.setparams((1, 2, RATE, 0, 'NONE', ''))
        wav.writeframes(struct.pack('<%dh' % len(frames), *frames))


def tone(mix, at, hz, gain, decay, attack=.0012, glide=1., bend=.03):
    """One decaying partial. A glide settles from hz * glide to hz."""
    phase = 0.
    for i in range(len(mix) - round(at * RATE)):
        t = i / RATE
        phase += math.tau * hz * (1 + (glide - 1) * math.exp(-t / bend)) / RATE
        mix[round(at * RATE) + i] += (
            gain * min(1., t / attack) * math.exp(-t / decay) * math.sin(phase))


def air(mix, at, gain, length, low, high, shape, seed):
    """Band-limited noise with a smooth envelope, shape(0..1)."""
    rng = random.Random(seed)
    a, b = (1 - math.exp(-math.tau * f / RATE) for f in (high, low))
    fast = slow = 0.
    for i in range(round(length * RATE)):
        fast += a * (rng.uniform(-1, 1) - fast)
        slow += b * (fast - slow)
        n = round(at * RATE) + i
        if n < len(mix):
            mix[n] += gain * (fast - slow) * shape(i / (length * RATE))


def room(mix, echoes):
    """A few damped early returns. Enough space to stop sounding synthetic."""
    dry = list(mix)
    for delay, gain in echoes:
        n, smooth = round(delay * RATE), 0.
        for i in range(n, len(mix)):
            smooth += .32 * (dry[i - n] - smooth)
            mix[i] += smooth * gain


def fade(mix, length=.04):
    n = round(length * RATE)
    for i in range(n):
        mix[-1 - i] *= .5 - .5 * math.cos(math.pi * i / n)


def chime(name, release):
    """A struck crystal bar. Locking falls a fifth and rests. Unlocking rises."""
    mix = [0.] * int(RATE * .92)
    notes = ([(0, 523.25, .62, .13), (.085, 783.99, .74, .17), (.175, 1046.5, .66, .20)]
             if release else [(0, 783.99, .60, .10), (.095, 523.25, .95, .21)])
    for at, hz, gain, ring in notes:
        # Free-bar modes. The slightly split fundamental gives a slow shimmer.
        for ratio, amp, decay in [(1, .62, 1.), (1.0031, .38, .92), (2.756, .20, .36),
                                  (5.404, .075, .15), (8.933, .028, .07)]:
            if hz * ratio < 15000:
                tone(mix, at, hz * ratio, gain * amp, ring * decay)
        tone(mix, at, hz / 2, gain * .16, ring * .55, attack=.004)
        air(mix, at, gain * .55, .011, 1800, 9000, lambda x: (1 - x) ** 3, name + str(at))
    if not release:
        tone(mix, .095, 130.8, .34, .055, attack=.002, glide=1.35)
    room(mix, [(.0113, .16), (.0197, .13), (.0311, .10), (.0473, .075), (.0709, .05)])
    fade(mix, .12)
    save(name, mix, drive=.35, level=42000)


def magnet(name, release):
    """Two padded magnets. Locking pulls in and seats. Unlocking lets go."""
    mix = [0.] * int(RATE * .36)

    def contact(at, gain, scale):
        tone(mix, at, 164 * scale, gain * .62, .040, attack=.0016, glide=1.6, bend=.011)
        tone(mix, at, 328 * scale, gain * .58, .030, glide=1.22, bend=.009)
        for hz, amp, decay in [(612, .50, .019), (1010, .34, .012), (1730, .22, .0075), (3180, .12, .0040)]:
            tone(mix, at, hz * scale, gain * amp, decay, attack=.0006)
        air(mix, at, gain * .50, .007, 900, 6500, lambda x: (1 - x) ** 2.5, name + str(at))

    if release:
        air(mix, 0, .11, .055, 350, 2100, lambda x: math.sin(math.pi * x) * x, name)
        contact(.050, .72, 1.62)
        contact(.122, .40, 2.14)
        air(mix, .058, .13, .16, 500, 3000, lambda x: math.sin(math.pi * min(1, x * 6) / 2) * (1 - x) ** 2, name + 'out')
    else:
        air(mix, 0, .15, .062, 300, 2400, lambda x: x ** 2.6, name)
        contact(.060, 1., 1.)
        contact(.089, .30, 1.36)
    room(mix, [(.0041, .13), (.0087, .10), (.0149, .06)])
    fade(mix)
    save(name, mix, drive=1.2, level=25000)


if __name__ == '__main__':
    for deep in (False, True):
        for release in (False, True):
            render(('deep_' if deep else '') + ('unlock' if release else 'lock'), deep, release)
    for release in (False, True):
        chime('chime_' + ('unlock' if release else 'lock'), release)
        magnet('magnet_' + ('unlock' if release else 'lock'), release)
