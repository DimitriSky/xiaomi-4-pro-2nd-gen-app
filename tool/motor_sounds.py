"""Rebuild the two original, mono 44.1 kHz motor cues with Python 3."""
import math
import random
import struct
import wave
from pathlib import Path

RATE = 44100
OUT = Path(__file__).resolve().parents[1] / 'assets' / 'sounds'
OUT.mkdir(parents=True, exist_ok=True)


def render(lock):
    mix = [0.] * int(RATE * .82)
    rng = random.Random(42 if lock else 73)

    def strike(at, pitch, weight):
        # An actuating pin strikes a resonant plate, followed by a bass knock.
        start = round(at * RATE)
        for i in range(len(mix) - start):
            t = i / RATE
            p = math.tau * (pitch * t + 1.7 * (1 - math.exp(-85 * t)))
            body = (.72 * math.sin(p) + .43 * math.sin(2.07*p) +
                    .26 * math.sin(3.35*p)) * math.exp(-23*t)
            metal = sum(math.sin(math.tau * hz * t) * amp * math.exp(-decay*t)
                        for hz, amp, decay in [(537, .21, 22), (941, .18, 33),
                                               (1770, .13, 40), (3260, .08, 90)])
            contact = rng.uniform(-1, 1) * .66 * math.exp(-195*t)
            mix[start+i] += weight * min(1, 1400*t) * (body + metal + contact)

    def servo(at, length, low, high, weight):
        # Geared pitch bends with a slower rotor and a faster, modulated whine.
        start = round(at * RATE)
        phase = 0
        noise = 0
        for i in range(round(length * RATE)):
            u = i / (length * RATE)
            hz = low * (high / low) ** (.5-.5*math.cos(math.pi*u))
            phase += math.tau * hz / RATE
            carrier = phase + 2.55*math.sin(.71*phase) + .78*math.sin(1.71*phase)
            motor = (.45*math.sin(phase*.5) + .58*math.sin(carrier) +
                     .39*math.sin(carrier*2.03) + .23*math.sin(phase*4.12) +
                     .12*math.sin(phase*8.8 + 2*math.sin(phase*.73)))
            noise += .21 * (rng.uniform(-1, 1) - noise)
            teeth = (.5+.5*math.sin(phase*.22)) ** 3
            env = math.sin(math.pi*u) ** .55
            mix[start+i] += weight * env * (.25+.75*teeth) * (motor+noise*1.32)

    if lock:
        strike(0, 161, .48)
        servo(.014, .166, 294, 148, .66)
        strike(.142, 123, .57)
        servo(.152, .224, 251, 82, .87)
        strike(.347, 86, 1.14)
        strike(.384, 145, .44)
    else:
        strike(0, 102, .87)
        strike(.044, 174, .44)
        servo(.035, .196, 101, 245, .79)
        strike(.194, 161, .59)
        servo(.202, .194, 135, 345, .64)
        strike(.376, 132, .76)

    # A short run of ratchet teeth under each change of gear.
    for j in range(9):
        at = (.019 + j*.014 + .0012*j*j) if lock else (.070 + j*.026 - .0012*j*j)
        strike(at, rng.uniform(164, 247), rng.uniform(.12, .26))
    servo(.11, .29, 129 if lock else 75, 57 if lock else 133, .49)
    for i in range(int(.38 * RATE), len(mix)):
        t = i/RATE - .38
        mix[i] += .13 * math.sin(math.tau * 387*t) * math.exp(-15*t)
        mix[i] += .07 * math.sin(math.tau * 875*t) * math.exp(-11*t)

    # Short, diffuse enclosure reflections. Leave headroom for haptic ticks.
    for delay, gain in [(0.011, .16), (0.023, .12), (0.041, .09)]:
        n = int(delay * RATE)
        for i in range(n, len(mix)):
            mix[i] += mix[i-n] * gain
    frames = [int(25800 * math.tanh(1.5 * v)) for v in mix]
    with wave.open(str(OUT / ('lock.wav' if lock else 'unlock.wav')), 'wb') as wav:
        wav.setparams((1, 2, RATE, 0, 'NONE', ''))
        wav.writeframes(struct.pack('<%dh' % len(frames), *frames))


if __name__ == '__main__':
    render(True)
    render(False)
