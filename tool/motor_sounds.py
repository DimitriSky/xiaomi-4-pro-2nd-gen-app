"""Deterministic latch and clunk cues. Mono PCM16, 44.1 kHz."""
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
    peak = max(map(abs, mix))
    frames = [int(25700 * math.tanh(1.9*v/peak)) for v in mix]
    with wave.open(str(OUT / (name + '.wav')), 'wb') as wav:
        wav.setparams((1, 2, RATE, 0, 'NONE', ''))
        wav.writeframes(struct.pack('<%dh' % len(frames), *frames))


if __name__ == '__main__':
    for deep in (False, True):
        for release in (False, True):
            render(('deep_' if deep else '') + ('unlock' if release else 'lock'), deep, release)
