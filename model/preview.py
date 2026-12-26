"""Draws scenes of placed model parts to a picture, with sun, shadows and sky light.

    python preview.py scene.json out.png        (scenes: see tests/pose.lua)
"""
import json
import os
import sys
from concurrent.futures import ThreadPoolExecutor

import numpy as np
from numba import njit, prange
from PIL import Image

import build
import rage
import shapes

HERE = os.path.dirname(os.path.abspath(__file__))
STREAM = os.path.join(HERE, '..', 'stream')
GLOWS = {'gs_eyes': (0.9, 0.05, 0.02), 'zf_glow': (0.35, 1.6, 0.10), 'pw_glow': (1.5, 0.95, 0.12), 'kv_glow': (0.55, 1.1, 1.35),
         }  # light of its own
for _, glows in build.BODIES.values():  # in the rooms: what the files really say
    GLOWS.update({k: b * n * np.array((c[1], c[2], c[0])) for k, (b, n, c) in glows.items() if k.startswith(('sw_', 'tn_'))})
FOG = float(os.environ.get('FOG', 0))  # 0.4 a metre was measured on a foggy evening
SUN = np.array([-0.45, -0.55, 0.75])
SUN /= np.linalg.norm(SUN)


def turn(x, y, z):
    """The rotation the game makes of three angles in order 2: first y, then x, then z."""
    cx, sx, cy, sy, cz, sz = np.cos(x), np.sin(x), np.cos(y), np.sin(y), np.cos(z), np.sin(z)
    rx = np.array([[1, 0, 0], [0, cx, -sx], [0, sx, cx]])
    ry = np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]])
    rz = np.array([[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]])
    return rz @ rx @ ry


@njit(cache=True)
def raster(sx, sy, d, tri, W, H, depth, ident):
    """Fills the nearest triangle of every pixel. `d` is a depth that is straight on the screen."""
    for t in range(len(tri)):
        a, b, c = tri[t]
        if not (d[a] > 0 and d[b] > 0 and d[c] > 0):
            continue
        area = (sx[b] - sx[a]) * (sy[c] - sy[a]) - (sx[c] - sx[a]) * (sy[b] - sy[a])
        if area == 0:
            continue
        x0, x1 = max(0, int(min(sx[a], sx[b], sx[c]))), min(W - 1, int(max(sx[a], sx[b], sx[c])) + 1)
        y0, y1 = max(0, int(min(sy[a], sy[b], sy[c]))), min(H - 1, int(max(sy[a], sy[b], sy[c])) + 1)
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                px, py = x + 0.5, y + 0.5
                u = ((sx[b] - px) * (sy[c] - py) - (sx[c] - px) * (sy[b] - py)) / area
                v = ((sx[c] - px) * (sy[a] - py) - (sx[a] - px) * (sy[c] - py)) / area
                w = 1 - u - v
                if u >= 0 and v >= 0 and w >= 0:
                    z = u * d[a] + v * d[b] + w * d[c]
                    if z > depth[y, x]:
                        depth[y, x], ident[y, x] = z, t


@njit(cache=True, parallel=True)
def light(P, S, shadow, scale, half):
    """Share of the sun that reaches each point, from the picture the sun sees."""
    n, size = len(P), shadow.shape[0]
    out = np.ones(n)
    for i in prange(n):
        x, y, z = (S[i, 0] + half) * scale, (S[i, 1] + half) * scale, S[i, 2]
        lit = 0
        for dx in range(-2, 3):
            for dy in range(-2, 3):
                u, v = int(x) + dx, int(y) + dy
                if not (0 <= u < size and 0 <= v < size) or shadow[v, u] < z + 0.035 + 1000:
                    lit += 1
        out[i] = lit / 25
    return out


def load():
    return {f[:-4]: rage.read_mesh(open(os.path.join(folder, f), 'rb').read()) for folder, _, files in os.walk(STREAM) for f in files if f.endswith('.zdr')}


def person(number):
    """A dummy for somebody of the game: only where they stand and which way they look is true."""
    skin, shirt, legs = [np.array(c) for c in ((0.42, 0.26, 0.19), [(0.42, 0.10, 0.08), (0.10, 0.20, 0.42), (0.40, 0.36, 0.28), (0.09, 0.30, 0.20), (0.45, 0.30, 0.06)][number % 5], (0.06, 0.07, 0.11))]
    def limb(line, r, colour):
        c = shapes.curve(line, 9)
        r = np.interp(np.linspace(0, 1, 9), np.linspace(0, 1, len(r)), r)
        return (*shapes.tube(c, r, r, 12, up=(0.05, 1, 0.02)), colour)
    out = [limb([(0, 0, -0.05), (0, 0.01, 0.2), (0, -0.01, 0.44), (0, 0, 0.52)], [0.15, 0.13, 0.17, 0.07], shirt), limb([(0, 0, 0.48), (0, 0.02, 0.58)], [0.055, 0.05], skin),
           (*shapes.ball((0, 0.045, 0.70), (0.078, 0.082, 0.115), 14, 18), skin), (*shapes.ball((0, 0.022, 0.735), (0.086, 0.100, 0.105), 12, 16), np.array((0.05, 0.03, 0.02)) * (1 + number % 3))]
    for s in (-1, 1):
        out += [limb([(s * 0.17, 0, 0.44), (s * 0.22, -0.02, 0.16), (s * 0.23, 0.04, -0.08)], [0.055, 0.045, 0.035], shirt), limb([(s * 0.23, 0.04, -0.08), (s * 0.23, 0.07, -0.20)], [0.035, 0.03], skin),
                limb([(s * 0.09, 0, -0.03), (s * 0.10, 0.01, -0.5), (s * 0.10, -0.01, -0.92)], [0.085, 0.06, 0.045], legs), limb([(s * 0.10, -0.05, -0.96), (s * 0.11, 0.17, -0.97)], [0.045, 0.035], legs * 0.5)]
    return out


def lamps(p, n, scene):
    """What the lamps of a dark room give, as in the game: measured in a picture the user took of the
    sewer (v0.14.0). It fades with the square of the way."""
    out = np.full((len(p), 3), 0.002)
    for l in scene['lamps']:
        d = np.array(l['at']) - p
        far = np.linalg.norm(d, axis=1)
        out += (0.16 * np.maximum((d * n).sum(1) / np.maximum(far, 1e-6), 0) * np.maximum(1 - (far / l['range']) ** 4, 0) ** 2 / np.maximum(far, 0.1) ** 2 * l['power'])[:, None] * (np.array(l['colour']) / 255) ** 2.2
    return out


def draw(models, scene, W=1280, H=800, ss=int(os.environ.get('FINE', 2))):  # FINE=1: rough, but fast
    pos, nor, col, tri, glow, n = [], [], [], [], [], 0
    for part in scene['parts']:
        m, R = models[part['model']], turn(*part['rot'])
        pos.append(m['pos'] @ R.T + part['at'])
        nor.append(m['normals'] @ R.T)
        colours = np.frombuffer(m['palette'], np.uint8).reshape(-1, 4)[:, :3] / 255
        col.append(colours[m['colour'] >> 16 & 255] ** 2.2)
        glow.append(np.tile(GLOWS.get(part['model'], (0, 0, 0)), (len(m['pos']), 1)))
        tri.append(m['tri'].astype(np.int64) + n)
        n += len(m['pos'])
    for one in scene.get('people', ()):
        R = turn(*one['rot'])
        for q, t, colour in person(one['number']):
            pos.append(q @ R.T + one['at'])
            nor.append(shapes.smooth(q, t) @ R.T)
            col.append(np.tile(colour, (len(q), 1)))
            glow.append(np.zeros((len(q), 3)))
            tri.append(t + n)
            n += len(q)
    for a, b, c, d in scene['walls']:  # flat grey walls and floors: four corners
        q = np.array([a, b, c, d], float)
        k = np.cross(q[1] - q[0], q[3] - q[0])
        pos.append(q)
        nor.append(np.tile(k / np.linalg.norm(k), (4, 1)))
        col.append(np.full((4, 3), 0.33))
        glow.append(np.zeros((4, 3)))
        tri.append(np.array([[0, 1, 2], [0, 2, 3]]) + n)
        n += 4
    pos, nor, col, glow, tri = map(np.concatenate, (pos, nor, col, glow, tri))
    # What the sun sees.
    s = np.cross(SUN, (0, 0, 1))
    s /= np.linalg.norm(s)
    basis = np.stack([s, np.cross(SUN, s), SUN])
    middle = np.array(scene['look'], float)
    q = (pos - middle) @ basis.T
    half, size = scene.get('half', 9.0), 3072
    shadow, ids = np.full((size, size), -1.0), np.zeros((size, size), np.int64)
    if not scene.get('lamps'):
        raster((q[:, 0] + half) * size / 2 / half, (q[:, 1] + half) * size / 2 / half, q[:, 2] + 1000, tri, size, size, shadow, ids)
    # What the camera sees.
    eye = np.array(scene['eye'], float)
    f = middle - eye
    f /= np.linalg.norm(f)
    r = np.cross(f, (0, 0, 1))
    r /= np.linalg.norm(r)
    u = np.cross(r, f)
    w, h = W * ss, H * ss
    k = h / 2 / np.tan(np.radians(scene.get('fov', 50)) / 2)
    d = pos - eye
    z = d @ f
    inv = np.where(z > 0.1, 1 / np.maximum(z, 0.1), -1)
    # Big walls would reach behind the camera: cut into small pieces by the caller.
    depth, ident = np.zeros((h, w)), np.full((h, w), -1, np.int64)
    raster(w / 2 + d @ r * inv * k, h / 2 - d @ u * inv * k, inv, tri, w, h, depth, ident)
    yy, xx = np.nonzero(ident >= 0)
    t = tri[ident[yy, xx]]
    ray = f + ((xx + 0.5 - w / 2) / k)[:, None] * r - ((yy + 0.5 - h / 2) / k)[:, None] * u
    p = eye + ray / depth[yy, xx][:, None]
    a, b, c = pos[t[:, 0]], pos[t[:, 1]], pos[t[:, 2]]
    v0, v1, v2 = b - a, c - a, p - a
    d00, d01, d11, d20, d21 = [(x * y).sum(1) for x, y in ((v0, v0), (v0, v1), (v1, v1), (v2, v0), (v2, v1))]
    den = np.maximum(d00 * d11 - d01 * d01, 1e-18)
    v, ww = (d11 * d20 - d01 * d21) / den, (d00 * d21 - d01 * d20) / den
    bary = np.stack([1 - v - ww, v, ww], 1)
    mix = lambda q: (q[t] * (bary[..., None] if q.ndim == 2 else bary)).sum(1)
    N, C, G = mix(nor), mix(col), mix(glow)
    N /= np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-9)
    side = (N * ray).sum(1) > 0
    N[side] *= -1
    sun = np.zeros(len(p)) if scene.get('lamps') else light(p, (p - middle) @ basis.T, shadow, size / 2 / half, half) * np.maximum(N @ SUN, 0)
    sky = 0.5 + 0.5 * N[:, 2]
    to = -ray / np.linalg.norm(ray, axis=1, keepdims=True)
    hv = to + SUN
    hv /= np.linalg.norm(hv, axis=1, keepdims=True)
    shine = np.maximum((N * hv).sum(1), 0) ** 28 * (C.max(1) < 0.3) * 0.12
    lit = C * (sun[:, None] * (2.6, 2.4, 2.1) + sky[:, None] * (0.50, 0.60, 0.78) + 0.12) + (shine * (sun > 0))[:, None]
    if scene.get('lamps'):  # no sun down there
        lit = C * lamps(p, N, scene)
        lit *= np.exp(-FOG * np.linalg.norm(p - eye, axis=1))[:, None]
        G *= np.exp(-FOG * np.linalg.norm(p - eye, axis=1))[:, None]
        # The game's eye: opens in the dark, up to a point.
        open_ = np.clip(0.10 / np.exp(np.log((lit + G).mean(1) + 1e-3).mean()), 0.8, float(os.environ.get('EYE', 14)))
        print('%s: exposure %.2f' % (scene['name'], open_), flush=True)
        lit, G = lit * open_, G * open_
    lit += G
    img = np.empty((h, w, 3))
    img[:] = np.linspace((0.32, 0.48, 0.72), (0.72, 0.78, 0.82), h)[:, None]
    img[yy, xx] = lit
    img = img.reshape(H, ss, W, ss, 3).mean((1, 3))
    if scene.get('lamps'):
        img = img ** 2.2 / (img ** 2.2 + 0.35 ** 2.2)  # the game's picture swallows what is dark: measured too
    else:
        img = img * (1 + img / 4) / (1 + img)  # soft shoulder
    return Image.fromarray((np.clip(img, 0, 1) ** (1 / 2.2) * 255).astype(np.uint8))


if __name__ == '__main__':
    scenes = json.load(open(sys.argv[1]))
    models = load()
    if len(sys.argv) > 3:
        scenes = [s for s in scenes if s['name'] in sys.argv[3:]]

    def save(s):
        draw(models, s).save(os.path.join(sys.argv[2], s['name'] + '.png'))

    save(scenes[0])  # numba compiles once, before the rest runs side by side
    with ThreadPoolExecutor(4) as pool:
        list(pool.map(save, scenes[1:]))
