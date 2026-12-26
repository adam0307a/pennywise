"""Makes the model files of the spider and of Zifir.

    python build.py <game>/mods/stream/superman [names, all when none is given]

The folder is only read (see rage.py). The files go to ../stream/giant_spider and ../stream/zifir.
"""
import os
import sys
import time
from concurrent.futures import ProcessPoolExecutor

import numpy as np

import rage
import shapes
import zifir
import pennywise
import kasvet
import manhole
import balloon
import money
import sewer
import tunnels
import web

def seen(red, green, blue):
    """A glowing colour in the order the game keeps it. Measured in a picture of the sewer (v0.14.0):
    what was written as red, green, blue shone as blue, red, green. The eyes of the costumes are still
    written the old way: they were liked as they look."""
    return blue, red, green


# Folder: the shapes, and what glows in them: brightness, strength, colour.
BODIES = {'giant_spider': (shapes, {'gs_eyes': (400.0, 1.0, (0.10, 0.003, 0.0))}),
          'zifir': (zifir, {'zf_glow': (400.0, 1.0, (0.012, 0.10, 0.002))}),
          'pennywise': (pennywise, {'pw_glow': (420.0, 1.0, (0.10, 0.068, 0.005))}),
          'kasvet': (kasvet, {'kv_glow': (400.0, 1.0, (0.02, 0.07, 0.12))}),
          'manhole': (manhole, {}),
          'balloon': (balloon, {}),
          'money': (money, {}),
          'web': (web, {}),
          'sewer': (sewer, {'sw_orb': (600.0, 1.0, seen(0.13, 0.075, 0.030)), 'sw_eyes': (220.0, 1.0, seen(0.055, 0.048, 0.036)), 'sw_sky': (300.0, 1.0, seen(0.02, 0.03, 0.035)),
                            'sw_water': (12.0, 1.0, seen(0.0006, 0.0060, 0.0032)), 'sw_flames': (420.0, 1.0, seen(0.12, 0.055, 0.010))}),
          'tunnels': (tunnels, {'tn_lamp': (420.0, 1.0, seen(0.12, 0.075, 0.030)), 'tn_fire': (420.0, 1.0, seen(0.13, 0.035, 0.004)), 'tn_glow': (300.0, 1.0, seen(0.03, 0.045, 0.045)),
                                'tn_pond': (6.0, 1.0, seen(0.0006, 0.0050, 0.0036))})}
DARK = (0.0, 0.0, (0.0, 0.0, 0.0))
# The game keeps vertices, triangles and colours in tiles of 64 KB. A file whose colours lay in a
# second tile stopped the game while it was loading (2026-12-26), so every file must fit in one.
TILE, ROOM = 0x10000, 0xF000


def cut(pos, nor, col, tri, files):
    """Cuts a mesh into `files` meshes of about the same size, each of triangles near each other."""
    order = np.argsort(rage.spread(pos[tri].mean(1)), kind='stable')
    # What each triangle adds: itself, and 30 bytes for every corner that is new.
    first = np.zeros(3 * len(tri))
    first[np.unique(tri[order].ravel(), return_index=True)[1]] = 30
    size = np.cumsum(5 + first.reshape(-1, 3).sum(1))
    out = []
    for part in np.split(tri[order], np.searchsorted(size, size[-1] * np.arange(1, files) / files)):
        used, small = np.unique(part, return_inverse=True)
        out.append((pos[used], nor[used], col[used], small.reshape(-1, 3)))
    return out


def write(ball, name, mesh, palette, glow, path):
    pos, nor, col, tri = mesh
    words, base, step = rage.quantise(pos)
    clusters = rage.make_clusters([tuple(map(int, t)) for t in tri], pos)
    lo, hi = pos.min(0), pos.max(0)
    n = len(pos)
    full = lambda v: np.full(n, v, np.uint32)
    colour = 0xFF00FFFF | col.astype(np.uint32) << 16
    shade = full(0xFF282828 if glow else 0xFF0C0C0C)
    v, at = rage.vertex_buffer(words, base, step, rage.pack_normals(nor), colour, shade, full(rage.UV_TEXEL), full(rage.UV_LAYER))
    i, tris, refs = rage.index_buffer(clusters, [rage.sphere(pos[verts]) for verts, _ in clusters])
    data = rage.drawable(ball, name, lo, hi, v, at[1:], i, (len(clusters), tris, refs), palette, glow or DARK)
    data = rage.set_box(data, lo, hi)
    size = len(rage.split(data)[1])
    print('%-14s %5d vertices %5d triangles %3d clusters, %2.0f KB' % (name, n, tris, len(clusters), size / 1024))
    assert size <= ROOM, name + ' does not fit in one tile: use fewer hairs or more files'
    # What was written must be what was meant.
    m = rage.read_mesh(data)
    assert np.abs(m['pos'] - pos).max() < 2e-4 and (m['normals'] * nor).sum(1).min() > 0.999
    assert sorted(map(tuple, np.sort(m['tri'], 1))) == sorted(map(tuple, np.sort(tri, 1)))
    with open(path, 'wb') as f:
        f.write(data)
    return name, lo, hi


def build_part(folder, out, name, part):
    """The files of one part. Runs in a process of its own: several are made at a time."""
    body, glows = BODIES[name]
    make, files = body.PARTS[part]
    ball = open(os.path.join(folder, 'superman_ball_d1.zdr'), 'rb').read()
    listed = []
    for k, mesh in enumerate(cut(*make().arrays(), files)):
        model = part if files == 1 else '%s_%d' % (part, k + 1)
        listed.append(write(ball, model, mesh, body.palette(), glows.get(part), os.path.join(out, model + '.zdr')))
    return listed


def build(folder, out, name, body, pool):
    typ = open(os.path.join(folder, 'superman_ball1.ztyp'), 'rb').read()
    os.makedirs(out, exist_ok=True)
    listed = sum(pool.map(build_part, *zip(*[(folder, out, name, part) for part in body.PARTS])), [])
    names = {model + '.zdr' for model, _, _ in listed}
    # A list holds twelve models at most.
    for k in range(0, len(listed), rage.RECORDS_MOST):
        types = name + ('_%d' % (k // rage.RECORDS_MOST + 1) if k else '') + '.ztyp'
        with open(os.path.join(out, types), 'wb') as f:
            f.write(rage.types(typ, listed[k:k + rage.RECORDS_MOST]))
        names.add(types)
    for old in set(os.listdir(out)) - names:
        if old.startswith(('gs_', 'zf_', 'pw_', 'kv_', 'mh_', 'bl_', 'sw_', 'mn_', 'wb_', 'tn_')) and old.endswith('.zdr'):  # from an earlier build
            os.remove(os.path.join(out, old))


if __name__ == '__main__':
    start = time.time()
    with ProcessPoolExecutor(4) as pool:
        for name in sys.argv[2:] or BODIES:
            build(sys.argv[1], os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'stream', name), name, BODIES[name][0], pool)
    print('%.1f s' % (time.time() - start))
