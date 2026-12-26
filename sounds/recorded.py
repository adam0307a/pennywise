"""Cuts the sounds the user downloaded into what the mod plays: python recorded.py. Needs ffmpeg, numpy.

step_1..8: single footfalls out of a recording of many legs walking. bite_1..3: the spider's bite, the attack
without the quiet after it and without the whistle at 16 kHz, as recorded and a little lower and higher.
grab_1..3: somebody is pulled into the manhole; another bite without the hum after it, as recorded and a little lower and higher, so that two in a row differ. That
recording is nearly all above 1 kHz and strong for a sixth of a second only, so it was hardly heard
over the footsteps: a deeper copy of it gives it a body, and its quiet parts are raised.
hello, creep: what is heard of Zifir, whole, without the silence round them.
"""
import os
import subprocess
import wave

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
FROM = os.path.join(HERE, '..', '..', 'indirilenler', 'sesler')
OUT = os.path.join(HERE, '..', 'packages', 'giant_spider', 'assets', 'sounds')
RATE = 44100

WALK = 'dragon-studio-giant-spider-walking-504034.mp3'
STEPS = [0.084, 0.676, 1.064, 1.476, 1.844, 2.280, 3.084, 3.488]  # seconds: where a foot comes down hard
STEP_LENGTH, STEP_LOUD = 0.28, -18.0  # seconds; dB of the loudest 50 ms
BITE = 'yodguard-spider-attack-2-482539.mp3'
BITE_FROM, BITE_TO, BITE_LOUD = 0.03, 1.62, -9.0
GRAB = 'ısırma.mp3'
GRAB_FROM, GRAB_TO, GRAB_LOUD = 0.12, 1.12, -9.0
BODY_PITCH, BODY = 0.36, 1.5  # the deeper copy, and how strong it is
BITE_PITCH = [1.0, 0.94, 1.06]
# Zifir: file, from, to (seconds), dB of the loudest 50 ms. The first is recorded very softly.
ZIFIR = {'hello': ('Im Pennywise, the Dancing Clown.mp4', 0.36, 5.82, -8.0),
         'creep': ('Pennywise creepy sound.mp4', 0.19, 5.62, -9.0)}


def read(name, pitch=1.0, clean=''):
    more = 'highpass=f=45' + clean + (',asetrate=%d,aresample=%d' % (RATE * pitch, RATE) if pitch != 1 else '')
    raw = subprocess.run(['ffmpeg', '-v', 'error', '-i', os.path.join(FROM, name), '-map', '0:a:0', '-ac', '1',
                          '-af', 'aresample=%d,' % RATE + more, '-f', 'f32le', '-'], capture_output=True, check=True).stdout
    return np.frombuffer(raw, '<f4').astype(float)


def loud(x):
    n = int(RATE * 0.05)
    x = np.pad(x, (0, max(0, n - len(x))))
    power = np.convolve(x * x, np.ones(n) / n, 'valid')
    return 10 * np.log10(power.max() + 1e-12)


def dense(x, amount=0.42):
    """Raises what is quiet: `amount` of the difference to the loudest is taken away."""
    n = int(RATE * 0.012)
    level = np.sqrt(np.convolve(x * x, np.hanning(n) / np.hanning(n).sum(), 'same')) + 1e-9
    top = level.max()
    return x * np.maximum(level / top, 0.02) ** -amount


def write(name, x, target, fade_in, fade_out):
    a, b = int(RATE * fade_in), int(RATE * fade_out)
    x = x.copy()
    x[:a] *= np.linspace(0, 1, a)
    x[-b:] *= np.cos(np.linspace(0, np.pi / 2, b)) ** 2
    x *= 10 ** ((target - loud(x)) / 20)
    peak = np.abs(x).max()
    if peak > 0.89:
        x *= 0.89 / peak  # -1 dB
    with wave.open(os.path.join(OUT, name + '.wav'), 'wb') as f:
        f.setparams((1, 2, RATE, 0, 'NONE', ''))
        f.writeframes((x * 32767).round().astype('<i2').tobytes())
    print('%s: %.2f s, loudest 50 ms %.1f dB, peak %.1f dB' % (name, len(x) / RATE, loud(x), 20 * np.log10(np.abs(x).max())))


if __name__ == '__main__':
    walk = read(WALK)
    for i, t in enumerate(STEPS):
        write('step_%d' % (i + 1), walk[int((t - 0.006) * RATE):int((t + STEP_LENGTH) * RATE)], STEP_LOUD, 0.004, 0.12)
    for i, pitch in enumerate(BITE_PITCH):
        x = read(BITE, pitch, ',lowpass=f=13500:p=2,lowpass=f=13500:p=2')[int(BITE_FROM / pitch * RATE):int(BITE_TO / pitch * RATE)]
        x = dense(x / np.abs(x).max())
        write('bite_%d' % (i + 1), np.tanh(2.2 * x / np.abs(x).max()), BITE_LOUD, 0.004, 0.25)
    for i, pitch in enumerate(BITE_PITCH):
        def part(p, seconds):
            return read(GRAB, p)[int(GRAB_FROM / p * RATE):][:int(seconds * RATE)]
        x, low = part(pitch, (GRAB_TO - GRAB_FROM) / pitch), part(pitch * BODY_PITCH, (GRAB_TO - GRAB_FROM) / pitch)
        x = dense(x / np.abs(x).max() + BODY * low / np.abs(low).max())
        x = np.tanh(1.8 * x / np.abs(x).max())  # rounds off the few highest peaks
        write('grab_%d' % (i + 1), x, GRAB_LOUD, 0.004, 0.2)
    for name, (file, a, b, target) in ZIFIR.items():
        write(name, read(file)[int(a * RATE):int(b * RATE)], target, 0.005, 0.12)
