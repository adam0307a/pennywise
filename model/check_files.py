"""Looks through the finished model files the way the game will: every pointer and count in range.

    python check_files.py <game>/mods/stream/superman
"""
import glob
import os
import struct
import sys

import numpy as np

import rage

HERE = os.path.dirname(os.path.abspath(__file__))
bad = 0
for path in sorted(glob.glob(os.path.join(HERE, '..', 'stream', '*', '*.z*'))):
    data = open(path, 'rb').read()
    s, g = rage.split(data)
    known = rage.split(open(os.path.join(sys.argv[1], 'superman_ball_d1.zdr' if path.endswith('.zdr') else 'superman_ball1.ztyp'), 'rb').read())[0]
    wrong = []
    for at in range(0, len(s) - 7, 8):
        q = struct.unpack_from('<Q', s, at)[0]
        # In a .ztyp the names' hashes and the table of records may look like pointers.
        field = (at - rage.RECORDS_AT) % rage.RECORD if at < 0x900 else 0x78
        if path.endswith('.ztyp') and rage.RECORDS_AT <= at < 0x960 and field in (0x08, 0x20, 0x70, 0x78, 0x80, 0x88, 0xA0, 0xA8):
            continue
        if s[at:at + 8] == known[at:at + 8] and q & 0xFFFFFFF > 0x10000:
            continue  # a hash that looks like a pointer, untouched by us
        if q >> 28 == 5 and (q & 0xFFFFFFF) >= len(s):
            wrong.append('pointer at %#x' % at)
        if q >> 28 == 6 and (q & 0xFFFFFFF) >= len(g):
            wrong.append('buffer pointer at %#x' % at)
    if path.endswith('.zdr'):
        m = rage.read_mesh(data)
        v_end = struct.unpack_from('<I', s, 0x968)[0] - rage.PHYSICAL + 4 * struct.unpack_from('<I', s, 0x958)[0]
        i_at = struct.unpack_from('<I', s, 0x6D8)[0] - rage.PHYSICAL
        i_end = i_at + 4 * struct.unpack_from('<I', s, 0x6C8)[0]
        p_at = struct.unpack_from('<I', s, 0x5F8)[0] - rage.PHYSICAL
        n = len(m['pos'])
        if not (v_end <= i_at and i_end <= p_at and p_at + 0x300 == len(g)):
            wrong.append('buffers overlap')
        if len(g) > 0x10000:
            wrong.append('more than one tile')
        if struct.unpack_from('<I', s, 0x4A0 + 29 * 4)[0] + 4 * n != v_end:
            wrong.append('vertex streams do not fill the buffer')
        for k, h in enumerate(m['heads']):
            verts, tris = (h[0] & 127) + 1, (h[0] >> 7 & 127) + 1
            local = m['tris'][h[3]:h[3] + tris]
            if (local >> 21 != k).any() or max((local & 127).max(), (local >> 7 & 127).max(), (local >> 14 & 127).max()) >= verts:
                wrong.append('cluster %d' % k)
        # What the game uses to leave out clusters that are not in view (see rage.sphere).
        far, cones = 0, 0
        for h in m['heads']:
            verts, low, high = (h[0] & 127) + 1, h[4] & 0xFFFFFFFF, h[4] >> 32
            centre = (np.array([low & 4095, low >> 12 & 4095, high & 4095]) - 2047.5) / 16
            radius = np.frombuffer(struct.pack('<H', h[1]), '<f2')[0]
            far += np.linalg.norm(m['pos'][m['refs'][h[2]:h[2] + verts]] - centre, axis=1).max() > radius
            cones += low >> 24 != 0 or high >> 12 != 0
        if far:
            wrong.append('%d of %d clusters are not where the game looks for them' % (far, len(m['heads'])))
        if cones:
            wrong.append('%d clusters are only drawn from some sides' % cones)
        if struct.unpack_from('<I', s, 0x5D8)[0] != n << 10 | 4 * 28 + 1:
            wrong.append('vertex count of the declaration')
        box = [np.frombuffer(s, '<f4', 3, o) for o in (0x9A0, 0x9B0, 0x9C0, 0x9D0, 0x9E0)]
        inside = m['pos'] @ np.array(box[2:]).T
        if (inside < box[0] - 1e-3).any() or (inside > box[1] + 1e-3).any():
            wrong.append('the box does not hold the mesh')
        if m['refs'].max() >= n or set(m['refs']) != set(range(n)):
            wrong.append('vertex numbers')
        if not np.isfinite(m['pos']).all() or (m['colour'] >> 16 & 255).max() >= 192:
            wrong.append('vertex values')
        lo, hi = m['pos'].min(0), m['pos'].max(0)
        # parts.luau looks 1.4 m round the origin; the game finds what reaches in there (see MIDDLE in sewer.py).
        if np.linalg.norm(lo + hi) / 2 - np.linalg.norm(hi - lo) / 2 > 1.0:
            wrong.append('its shape is too far from its origin: the game will not find it')
        a, b, c = [m['pos'][m['tri'][:, k]] for k in range(3)]
        face = np.cross(b - a, c - a)
        out = (face * m['normals'][m['tri'][:, 0]]).sum(1) > 0
        note = '%d vertices, %d triangles, %.1f%% face along their normals' % (n, len(m['tri']), out.mean() * 100)
    else:
        note = '%d models' % struct.unpack_from('<H', s, 0x980)[0]
    bad += bool(wrong)
    print('%-18s %s  %s' % (os.path.basename(path), note, 'WRONG: ' + ', '.join(wrong[:5]) if wrong else 'fine'))
raise SystemExit(bad)
