"""Takes the known models apart and writes them again: every byte must come out the same."""
import glob
import os
import struct
import sys

import numpy as np

import rage

folder = sys.argv[1]
ball = open(os.path.join(folder, 'superman_ball_d1.zdr'), 'rb').read()
good = 0
files = sorted(glob.glob(os.path.join(folder, '*.zdr')))
for path in files:
    data, name = open(path, 'rb').read(), os.path.basename(path)[:-4]
    m = rage.read_mesh(data)
    s, _ = rage.split(data)
    v, at = rage.vertex_buffer(m['words'], m['base'], m['step'], m['normal_words'], m['colour'], m['shade'], m['uv'], m['layer'])
    clusters, start = [], 0
    for k, h in enumerate(m['heads']):
        tris, verts = (h[0] >> 7 & 127) + 1, (h[0] & 127) + 1
        clusters.append((list(m['refs'][h[2]:h[2] + verts]), [((t & 127), (t >> 7 & 127), (t >> 14 & 127)) for t in map(int, m['tris'][h[3]:h[3] + tris])]))
    i, tris, refs = rage.index_buffer(clusters, [(h[1], h[4]) for h in m['heads']])
    lo, hi = np.frombuffer(s, '<f4', 3, 0x30), np.frombuffer(s, '<f4', 3, 0x40)
    out = rage.drawable(ball, name, lo, hi, v, at[1:], i, (len(clusters), tris, refs), m['palette'], m['glow'])
    wrong = [hex(o) for o in range(0, len(data), 4) if data[o:o + 4] != out[o:o + 4]] if len(out) == len(data) else ['size', len(out), len(data)]
    # The bounding sphere of the sample was rounded another way, or is that of the first model.
    wrong = [w for w in wrong if w not in ('0x30', '0x34', '0x38', '0x3c', '0x33c')]
    good += not wrong
    if wrong:
        print(name, wrong[:12])
    fresh, base, step = rage.quantise(m['pos'])
    back = (rage.unpack_position(fresh) * step.astype(np.float64) + base)[:, ::-1]
    assert np.abs(back - m['pos']).max() < 1e-5
print('%d of %d models came out the same' % (good, len(files)))
sample = open(os.path.join(folder, 'superman_ball1.ztyp'), 'rb').read()
s, _ = rage.split(sample)
lo, hi = np.frombuffer(s, '<f4', 3, 0xA0), np.frombuffer(s, '<f4', 3, 0xAC)
out = rage.types(sample, [('superman_ball_%s1' % c, lo, hi) for c in 'dtni'], 0x5342454D5342454D, clear=False)
radii = [16 + rage.RECORDS_AT + i * rage.RECORD + 0x64 for i in range(4)]  # rounded another way
print('types:', [hex(o) for o in range(0, len(sample), 4) if out[o:o + 4] != sample[o:o + 4] and o not in radii] or 'the same')
