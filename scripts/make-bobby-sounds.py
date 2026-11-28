"""Synthesizes Bobby's 28 sounds: short robot chirps (made for Bobby, see LICENSE-ASSETS.md).

usage: python3 -I scripts/make-bobby-sounds.py <out_dir>
Standard library only. 44.1 kHz, 16-bit, stereo WAV, same file names the app plays.
"""
import math, os, random, struct, sys, wave

SR = 44100


def tone(f0, f1, dur, vol=0.5, shape='sine', vib=0.0):
    """A glide from f0 to f1 Hz with a soft attack and an exponential release."""
    n = int(SR * dur)
    out, ph = [], 0.0
    for i in range(n):
        t = i / n
        f = f0 * (f1 / f0) ** t if f0 > 0 and f1 > 0 else f0
        f *= 1 + vib * math.sin(2 * math.pi * 7 * i / SR)
        ph += 2 * math.pi * f / SR
        if shape == 'square':
            s = 0.6 * math.tanh(4 * math.sin(ph))
        elif shape == 'tri':
            s = 2 / math.pi * math.asin(math.sin(ph))
        else:
            s = math.sin(ph) + 0.18 * math.sin(2 * ph)
        env = min(1.0, i / (SR * 0.006)) * math.exp(-3.2 * t)
        out.append(vol * env * s)
    return out


def rest(dur):
    return [0.0] * int(SR * dur)


def noise(dur, vol=0.3, decay=12.0):
    rnd = random.Random(7)
    n = int(SR * dur)
    return [vol * math.exp(-decay * i / n) * (rnd.random() * 2 - 1) for i in range(n)]


def seq(*parts):
    out = []
    for p in parts:
        out += p
    return out


def notes(*spec, shape='sine', gap=0.02):
    """spec: (start Hz, end Hz, seconds) tuples, played one after the other."""
    return seq(*[tone(a, b, d, shape=shape) + rest(gap) for a, b, d in spec])


C5, E5, G5, A5, C6, E6, G6 = 523.3, 659.3, 784.0, 880.0, 1046.5, 1318.5, 1568.0
SOUNDS = {
    'blip': lambda: tone(1400, 1700, 0.09, 0.4),
    'tick': lambda: tone(2200, 2000, 0.06, 0.3, 'tri'),
    'hover': lambda: tone(1800, 2100, 0.07, 0.2),
    'pop': lambda: tone(500, 1200, 0.18, 0.5) + rest(0.1),
    'open': lambda: notes((G5, G5, 0.12), (C6, C6, 0.2)),
    'close': lambda: notes((C6, C6, 0.12), (G5, G5, 0.2)),
    'peek': lambda: notes((900, 1300, 0.12), (1300, 1300, 0.15)),
    'wink': lambda: tone(1200, 1900, 0.16, 0.4),
    'send': lambda: tone(600, 2000, 0.3, 0.45) + rest(0.1),
    'attach': lambda: notes((C5, C5, 0.15), (E5, E5, 0.15), (G5, G5, 0.15), (C6, C6, 0.3)),
    'search': lambda: notes((1200, 1500, 0.1), (1200, 1500, 0.1), (1200, 1500, 0.1)),
    'think': lambda: notes((700, 760, 0.12), (760, 700, 0.12), (700, 760, 0.12)),
    'work': lambda: notes((800, 800, 0.08), (1000, 1000, 0.08), (800, 800, 0.08), shape='square', gap=0.03),
    'question': lambda: notes((G5, G5, 0.15), (700, 1400, 0.4)),
    'approval': lambda: notes((A5, A5, 0.14), (A5, A5, 0.14), (E6, E6, 0.45)),
    'approve': lambda: notes((E5, E5, 0.12), (A5, A5, 0.12), (E6, E6, 0.25)),
    'finish': lambda: notes((C5, C5, 0.14), (E5, E5, 0.14), (G5, G5, 0.14), (C6, C6, 0.6)),
    'proud': lambda: notes((G5, G5, 0.16), (C6, C6, 0.16), (E6, E6, 0.4), shape='tri'),
    'error': lambda: notes((400, 380, 0.25), (300, 260, 0.45), shape='square'),
    'annoyed': lambda: notes((500, 420, 0.2), (480, 380, 0.3), shape='square'),
    'slap': lambda: noise(0.12, 0.5, 20) + tone(300, 150, 0.35, 0.4),
    'dizzy': lambda: tone(900, 500, 0.9, 0.4, vib=0.08),
    'gulp': lambda: notes((300, 700, 0.18), (250, 600, 0.3)),
    'love': lambda: notes((E5, E5, 0.18), (G5, G5, 0.18), (E6, E6, 0.4), shape='tri'),
    'rate': lambda: notes((C6, C6, 0.1), (E6, E6, 0.1), (G6, G6, 0.35)),
    'greet': lambda: notes((C6, C6, 0.12), (G5, G5, 0.12), (E6, E6, 0.4)),
    'greeting': lambda: seq(notes((C5, C5, 0.2), (E5, E5, 0.2), (G5, G5, 0.2), (C6, C6, 0.5), shape='tri'),
                            rest(0.3), notes((G5, G5, 0.2), (A5, A5, 0.2), (G5, G5, 0.2), (E6, E6, 0.8)), rest(0.4)),
    'sleep': lambda: tone(500, 250, 0.4, 0.35, 'tri'),
    'yawn': lambda: notes((400, 650, 0.3), (650, 300, 0.4), shape='tri'),
}


def write(path, mono):
    peak = max(1e-9, max(abs(x) for x in mono))
    gain = min(1.0, 0.89 / peak)
    with wave.open(path, 'wb') as w:
        w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes(b''.join(struct.pack('<hh', v, v) for v in (int(x * gain * 32767) for x in mono)))


if __name__ == '__main__':
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    for name, make in SOUNDS.items():
        write(os.path.join(out, name + '.wav'), make())
    assert len(SOUNDS) == 29, len(SOUNDS)
    print(len(SOUNDS), 'sons écrits dans', out)
