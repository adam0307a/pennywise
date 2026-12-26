"""Makes the mod's sounds: python spec.py. Needs the earshot command and ffmpeg.

Every sound is put together from earshot's designs (new takes of public-domain recordings, free to use).
"""
import json
import os
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'packages', 'giant_spider', 'assets', 'sounds')


def air(dur, low, gain, **more):
    return dict(source='noise', color='white', dur=dur, highpass=low, gain=gain, **more)


# name: (how many takes, layers)
SOUNDS = {
    'step': (6, [dict(sound='tick/wood', pitch=-6), dict(sound='thump/soft', pitch=-3, gain=-5), dict(sound='step/gravel', pitch=-2, gain=-14)]),
    'web': (3, [dict(sound='whoosh/fast', pitch=-2), dict(sound='tape/peel', pitch=3, cut=[0, 0.45], decay=0.25, at=0.08, gain=-5), dict(sound='swish/stick', at=0.05, gain=-6)]),
    'thread': (2, [dict(sound='tape/peel', pitch=-3, decay=0.5), dict(sound='swish/stick', gain=-8)]),
    'wrap': (2, [dict(sound='tape/roll', pitch=2, cut=[0, 0.9], decay=0.6), dict(sound='cloth/rustle', at=0.1, gain=-4), dict(sound='whoosh/fast', gain=-6)]),
    'trap': (2, [dict(sound='whoosh/cloth', pitch=-3), dict(sound='tape/peel', pitch=-2, at=0.15, decay=0.4, gain=-6), dict(sound='thump/soft', pitch=-4, at=0.3, gain=-3)]),
    'bite': (3, [dict(sound='apple/bite', pitch=-7, cut=[0, 0.5], decay=0.35), dict(sound='swing/heavy', gain=-8), air(0.45, 3500, -14, swell=0.12, decay=0.25)]),
    'leap': (2, [dict(sound='swing/heavy', pitch=-3), dict(sound='cloth/rustle', pitch=-3, gain=-9)]),
    'land': (3, [dict(sound='thump/door', pitch=-5), dict(sound='tick/wood', pitch=-7, gain=-4), dict(sound='tick/wood', pitch=-4, at=0.04, gain=-6), dict(sound='step/gravel', pitch=-5, gain=-8)]),
    'lid': (2, [dict(sound='shield/block', pitch=-9), dict(sound='gate/metal', pitch=-6, cut=[0, 0.7], decay=0.4, gain=-5), dict(sound='slide/sweep', pitch=-10, at=0.03, gain=-2), dict(sound='step/gravel', pitch=-8, at=0.10, gain=-6)]),
    'blow': (1, [dict(sound='swell/air', pitch=4, cut=[0.2, 1.5], fade_in=0.05, fade_out=0.15), dict(sound='cloth/rustle', pitch=7, gain=-14, at=0.1)]),
    'pop': (1, [dict(sound='balloon/burst')]),
    'money': (2, [dict(sound='cards/shuffle', pitch=-2, cut=[0.1, 0.75], fade_in=0.03, decay=0.35), dict(sound='flick/paper', gain=-3), dict(sound='paper/page', at=0.12, gain=-6)]),
    'drip': (4, [dict(sound='drip/drop', pitch=-2)]),
    'pace': (4, [dict(sound='step/tile', pitch=-4), dict(sound='step/puddle', pitch=2, gain=-12)]),
    'wade': (4, [dict(sound='step/puddle', pitch=-4), dict(sound='splash/small', pitch=-5, gain=-8)]),
    'change': (1, [dict(sound='bear/growl', pitch=-3, cut=[2.3, 3.9], fade_in=0.08, fade_out=0.5), dict(sound='cloth/tear', pitch=-4, gain=-6), air(1.4, 3000, -13, swell=0.7, decay=0.5)]),
}
REPLACED = ('step', 'bite')  # recorded.py makes these now; `python spec.py step bite` brings the old ones back
LOUD = dict(step=-24, web=-17, thread=-21, wrap=-18, trap=-18, bite=-16, leap=-20, land=-17, change=-15, lid=-17, blow=-26, pop=-15, money=-20, drip=-24, pace=-23, wade=-22)


def make(job):
    name, seed, layers, folder = job
    many = SOUNDS[name][0] > 1
    file = name + ('_%d' % (seed + 1) if many else '')
    take = 6 if file == 'step_3' else seed  # that one has a click in it
    layers = [dict(l) if 'source' in l else dict(l, seed=take) for l in layers]
    recipe = os.path.join(folder, file + '.json')
    with open(recipe, 'w') as f:
        json.dump(dict(name=file, says='giant spider ' + name, layers=layers), f)
    raw = os.path.join(folder, file + '.wav')
    r = subprocess.run(['earshot', 'make', '--recipe', recipe, '-o', raw, '--lufs', str(LOUD[name])], capture_output=True, text=True)
    line = (r.stdout + r.stderr).strip().splitlines()
    if not os.path.exists(raw):
        return file + ': FAILED ' + ' '.join(line)
    # The game's sound code plays these at a place in the world: one channel, 16 bits.
    subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', raw, '-ac', '1', '-ar', '44100', '-c:a', 'pcm_s16le', '-bitexact', os.path.join(OUT, file + '.wav')], check=True)
    return line[0]


if __name__ == '__main__':
    os.makedirs(OUT, exist_ok=True)
    only = sys.argv[1:]
    with tempfile.TemporaryDirectory() as folder, ThreadPoolExecutor(4) as pool:
        jobs = [(n, s, layers, folder) for n, (takes, layers) in SOUNDS.items() if (n in only if only else n not in REPLACED) for s in range(takes)]
        for line in pool.map(make, jobs):
            print(line)
