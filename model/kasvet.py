"""Kasvet, a clown of our own, as triangle meshes. Metres; made for a body 1.15 times human size.

A cracked plaster face with a torn, sewn-up grin, running black round the eyes, thin greasy hair, a
crooked paper hat and a patched circus suit. Axes and origins as in zifir.py; arms and legs are made
for each side. The soles are 0.08 below the ankle.
"""
import numpy as np

from shapes import Mesh, ball, curve, noise, ramp, shade, smooth, tube
from zifir import hull, middle, outwards, paint

# Palette places: ramps of 16 shades, dark to light.
PLASTER, PAINT, TEAL, CREAM, WINE, HAIR, TOOTH, GUM, WOOD, LEATHER, ROPE, ICE = range(0, 192, 16)


def palette():
    colours = np.zeros((192, 4), np.uint8)
    colours[:, 3] = 255
    for at, a, b in ((PLASTER, (58, 55, 46), (222, 216, 198)), (PAINT, (5, 5, 7), (52, 50, 54)), (TEAL, (8, 24, 28), (66, 122, 120)),
                     (CREAM, (58, 48, 34), (204, 188, 150)), (WINE, (28, 5, 11), (122, 34, 44)), (HAIR, (7, 9, 8), (66, 72, 52)),
                     (TOOTH, (84, 58, 24), (216, 196, 138)), (GUM, (26, 4, 6), (124, 32, 34)), (WOOD, (40, 24, 12), (168, 116, 66)),
                     (LEATHER, (20, 12, 8), (108, 66, 38)), (ROPE, (56, 44, 26), (178, 150, 100)), (ICE, (70, 130, 150), (190, 235, 250))):
        colours[at:at + 16, :3] = ramp(a, b)
    return colours.tobytes()


# --- cloth ---

def grid(rows, cols, closed):
    """Two triangles for every cell of a grid of points, and the cells' row and column."""
    i, j = [q.ravel() for q in np.meshgrid(np.arange(rows - 1), np.arange(cols if closed else cols - 1), indexing='ij')]
    a, b = i * cols + j, i * cols + (j + 1) % cols
    return np.concatenate([np.stack([a, b, b + cols], 1), np.stack([a, b + cols, a + cols], 1)]), np.tile(i, 2), np.tile(j, 2)


def cloth(m, rows, rings, sides, axis, colour, seed, tone=0.62, creases=0.008, scale=6, gathers=(), sags=(), ragged=0.0, caps=True, patches=(),
          dirt=(0.0, 0.0)):
    """A baggy tube of cloth: rows as for hull. gathers: (place 0..1, width, depth, count) folds along
    the tube; sags: (place, width, depth, waves) folds round it; dirt: how much darker the two ends are."""
    rng = np.random.default_rng(seed)
    pos = hull(rows, rings, sides, axis)
    u, a = np.repeat(np.linspace(0, 1, rings), sides), np.tile(np.arange(sides) / sides * 2 * np.pi, rings)
    out = np.stack([np.sin(a), np.cos(a), 0 * a], 1) if axis == 'z' else np.stack([np.sin(a), 0 * a, -np.cos(a)], 1)
    slow = noise(pos, 2.5, seed + 1)
    fold = creases * (0.8 - 2.0 * np.abs(noise(pos * ((1, 1, 0.55) if axis == 'z' else (1, 0.55, 1)), scale, seed + 2)))
    for at, wide, deep, n in gathers:
        s = np.sin(n * a + 1.3 * slow + rng.uniform(0, 6))
        fold += deep * np.exp(-((u - at) / wide) ** 2) * (np.abs(s) * 2 - 1.2)
    for at, wide, deep, waves in sags:
        s = np.sin(2 * np.pi * waves * (u - at) + 0.9 * np.sin(a + rng.uniform(0, 6)) + 0.8 * slow)
        fold += deep * np.exp(-((u - at) / wide) ** 2) * (1.0 - 2 * np.abs(s) ** 1.3)
    pos = pos + out * np.maximum(fold, -0.03)[:, None]
    along = 2 if axis == 'z' else 1
    if ragged:
        way = np.sign(pos[-1, along] - pos[0, along])
        cut = np.abs(np.interp(np.arange(sides), np.linspace(0, sides, sides // 2 + 1), rng.uniform(-1, 1, sides // 2 + 1)))
        pos[-sides:, along] -= way * ragged * cut
    light = tone + 15 * fold + 0.10 * slow + 0.05 * noise(pos, 22, seed + 3) - dirt[0] * np.clip(1 - u / 0.25, 0, 1) - dirt[1] * np.clip(1 - (1 - u) / 0.35, 0, 1)
    light -= 0.22 * np.clip(noise(pos, 4.5, seed + 4) - 0.45, 0, 1)  # stains
    tri, i, j = grid(rings, sides, True)
    tri = outwards(pos, tri, pos.mean(0))
    paint(m, pos, tri, colour(i, j), np.clip(light, 0.03, 1))
    if caps:
        for ring, lining, lit in ((0, int(colour(np.zeros(1, int), np.zeros(1, int))[0]), 0.3), (rings - 1, PAINT, 0.08)):
            q = pos[ring * sides:(ring + 1) * sides]
            c = np.vstack([q, q.mean(0)])
            t = np.stack([np.arange(sides), (np.arange(sides) + 1) % sides, np.full(sides, sides)], 1)
            m.add(c, outwards(c, t, pos.mean(0)), shade(lining, lit))
    nor = smooth(pos, tri)
    for i0, i1, j0, j1, kind, lit in patches:
        ii, jj = np.meshgrid(np.arange(i0, i1 + 1), np.arange(j0, j1 + 1), indexing='ij')
        pick = (ii * sides + jj % sides)
        q = pos[pick.ravel()] + nor[pick.ravel()] * 0.0045
        t = grid(i1 - i0 + 1, j1 - j0 + 1, False)[0]
        a0 = np.cross(q[t[0, 1]] - q[t[0, 0]], q[t[0, 2]] - q[t[0, 0]]) @ nor[pick.ravel()[t[0, 0]]]
        m.add(q, t if a0 > 0 else t[:, ::-1], shade(kind, lit + 12 * fold[pick.ravel()] + 0.12 * noise(q, 14, seed + 5)))
        g = q.reshape(i1 - i0 + 1, j1 - j0 + 1, 3)
        n = nor[pick]
        for edge, inner, en in ((g[0], g[1], n[0]), (g[-1], g[-2], n[-1]), (g[:, 0], g[:, 1], n[:, 0]), (g[:, -1], g[:, -2], n[:, -1])):
            for k in np.arange(0.5, len(edge) - 1, 0.5):
                p, q2 = [np.array([np.interp(k, range(len(e)), e[:, c]) for c in range(3)]) for e in (edge, inner)]
                w = (q2 - p) / np.linalg.norm(q2 - p) * 0.009
                stitch(m, p - w + en[int(k)] * 0.002, p + w + en[int(k)] * 0.002, en[int(k)])
    return pos, nor, u, a


def stitch(m, a, b, n, thick=0.0016, colour=PAINT, tone=0.35):
    mid = (np.asarray(a) + b) / 2 + np.asarray(n) * thick * 1.6
    m.add(*tube([a, mid, b], [thick] * 3, [thick] * 3, 3, up=tuple(n)), shade(colour, tone))


def button(m, at, n, r, colour=WOOD):
    """A big wooden button, sewn on crosswise, facing along +y."""
    at = np.asarray(at, float)
    pos, tri = tube([at - (0, 0.006, 0), at + (0, 0.004, 0), at + (0, 0.010, 0), at + (0, 0.008, 0), at + (0, 0.006, 0)],
                    np.array((1, 1.02, 0.9, 0.74, 0.70)) * r, np.array((1, 1.02, 0.9, 0.74, 0.70)) * r, 18)
    m.add(pos, tri, shade(colour, 0.62 + 0.25 * noise(pos * (1, 1, 0.3), 45, n)))
    for s in (-1, 1):
        d = np.array((0.36 * r, 0, 0.36 * r * s))
        m.add(*tube([at - d + (0, 0.006, 0), at + (0, 0.0105, 0), at + d + (0, 0.006, 0)], [0.0026] * 3, [0.0026] * 3, 5, up=(0, 1, 0.01)), shade(CREAM, 0.75))


def rope(m, line, n, thick, twists, sides=9):
    c = curve(line, n)
    pos, tri = tube(c, np.full(n, thick), np.full(n, thick), sides, up=(0.02, 0.03, 1))
    i, j = np.repeat(np.arange(n), sides), np.tile(np.arange(sides), n)
    lit = np.append(0.5 + 0.38 * np.sin(3 * j / sides * 2 * np.pi + twists * 2 * np.pi * i / n), (0.4, 0.4))
    grow = np.append(1 + 0.16 * np.sin(3 * j / sides * 2 * np.pi + twists * 2 * np.pi * i / n), (1, 1))[:, None]
    centre = np.vstack([np.repeat(c, sides, 0), c[0], c[-1]])
    m.add(centre + (pos - centre) * grow, tri, shade(ROPE, lit))


# --- the head: origin at the bottom of the skull ---

# height, half width, how far forward, how far back
HEAD = curve([(-0.172, 0.006, 0.090, 0.004), (-0.160, 0.026, 0.106, 0.012), (-0.135, 0.043, 0.112, 0.022), (-0.09, 0.061, 0.108, 0.045), (-0.04, 0.078, 0.106, 0.080),
              (0.01, 0.094, 0.110, 0.112), (0.06, 0.103, 0.117, 0.138), (0.11, 0.103, 0.119, 0.146), (0.16, 0.093, 0.110, 0.136), (0.20, 0.073, 0.088, 0.108),
              (0.228, 0.045, 0.056, 0.068), (0.242, 0.016, 0.022, 0.024), (0.245, 0.003, 0.004, 0.004)], 300)
EYES = {-1: (0.046, 0.070, 0.031, 0.024, 0.18), 1: (0.047, 0.068, 0.032, 0.0165, 0.40)}  # x, z, half width, half height, slant
GRIN = 0.080


def side_of(z, k):
    return np.interp(z, HEAD[:, 0], HEAD[:, k])


def grin(s):
    """Height of the middle of the mouth and half its opening, `s` metres from the middle."""
    s = np.abs(s)
    return -0.084 + 13.0 * s ** 2, 0.031 * np.clip(1 - (s / GRIN) ** 2, 0, 1) ** 0.62


def in_eye(x, z):
    """1 on the rim of the eye on that side, less inside."""
    out = np.full(np.broadcast(x, z).shape, 9.0)
    for way, (ex, ez, w, h, slant) in EYES.items():
        s, dz = way * x - ex, z - ez
        c, k = np.cos(slant), np.sin(slant)
        out = np.where(way * x > 0, np.hypot((s * c + dz * k) / w, (-s * k + dz * c) / h), out)
    return out


def in_mouth(x, z):
    m, h = grin(x)
    return np.where(h > 1e-4, np.abs(z - m) / np.maximum(h, 1e-4), 9)


def groove(x, z, line, wide):
    """1 on a line of (x, z) points, both sides of the face, fading out over `wide`."""
    line = np.asarray(line, float)
    best = np.full(np.broadcast(x, z).shape, 9.0)
    for (ax, az), (bx, bz) in zip(line[:-1], line[1:]):
        t = np.clip(((np.abs(x) - ax) * (bx - ax) + (z - az) * (bz - az)) / ((bx - ax) ** 2 + (bz - az) ** 2), 0, 1)
        best = np.minimum(best, np.hypot(np.abs(x) - ax - t * (bx - ax), z - az - t * (bz - az)))
    return np.exp(-(best / wide) ** 2)


def front(x, z):
    """How far forward the face is."""
    x, z = np.broadcast_arrays(np.asarray(x, float), np.asarray(z, float))
    w, d, s = side_of(z, 1), side_of(z, 2), np.abs(x)
    y = d * np.clip(1 - (s / np.maximum(w, 1e-6)) ** 2, 0, 1) ** 0.47
    edge = np.clip((w - s) / 0.02, 0, 1)  # nothing changes where the back of the head begins
    g = lambda a, b, ra, rb: np.exp(-(a / ra) ** 2 - (b / rb) ** 2)
    eye, mouth = in_eye(x, z), in_mouth(x, z)
    # The brow: heavy, low in the middle, with creases between the eyes and over the forehead.
    along = np.clip((s - 0.008) / 0.075, 0, 1)
    more = 0.018 * np.exp(-((z - (0.092 + 0.030 * along + 0.010 * (x > 0) * along)) / 0.013) ** 2) * np.clip((0.092 - s) / 0.03, 0, 1) * np.clip(s / 0.014, 0.45, 1)
    more -= 0.006 * groove(x, z, [(0.009, 0.088), (0.012, 0.122)], 0.0035)
    for k, h in enumerate((0.138, 0.157, 0.175)):
        more -= 0.0035 * np.exp(-((z - h + 0.10 * s - 1.2 * s ** 2 - 0.003 * np.sin(70 * x + k)) / 0.0042) ** 2) * np.clip((0.07 - s) / 0.02, 0, 1)
    # The bridge of the nose, cheekbones, hollow cheeks, chin.
    more += 0.016 * g(s, z - 0.045, 0.012, 0.030)
    more += 0.017 * g(s - 0.066, z - 0.018, 0.024, 0.016) - 0.013 * g(s - 0.074, z + 0.040, 0.020, 0.028)
    more += 0.020 * g(s, z + 0.146, 0.022, 0.014) - 0.004 * g(s, z + 0.148, 0.004, 0.012)
    # Folds from the nose round the mouth, and bags under the eyes.
    more -= 0.009 * groove(x, z, [(0.022, 0.016), (0.044, -0.004), (0.066, -0.004), (0.080, 0.012)], 0.0055)
    more += 0.006 * groove(x, z, [(0.030, 0.026), (0.052, 0.012), (0.074, 0.012)], 0.008)
    more -= 0.004 * groove(x, z, [(0.022, 0.046), (0.046, 0.038), (0.074, 0.050)], 0.004)
    # Sockets and mouth.
    more -= 0.036 * np.clip(1.45 - eye, 0, 1) ** 1.2
    more += 0.005 * np.exp(-((eye - 1.55) / 0.22) ** 2)
    lips = s < GRIN * 1.02
    more -= 0.034 * np.clip(1.35 - mouth, 0, 1) * lips * np.clip((GRIN * 1.02 - s) / 0.012, 0, 1)
    more += 0.006 * np.exp(-((np.clip(mouth, 0, 6) - 1.55) / 0.30) ** 2) * lips * (1 + 0.35 * np.sin(s * 620))
    return y + more * edge


def on_face(points, lift=0.0):
    p = np.asarray(points, float)
    return np.stack([p[:, 0], front(p[:, 0], p[:, 1]) + lift, p[:, 1]], 1)


def facing(m, pos, tri, colour):
    """Adds something painted on the face, turned outwards."""
    m.add(pos, outwards(pos, tri, np.array((0, -0.3, 0.05))), colour)


def ribbon(m, line, wide, colour, tone, lift=0.0014, across=3):
    """A painted line: points (x, z), widths."""
    p, wide = np.asarray(line, float), np.broadcast_to(wide, len(line))
    d = np.gradient(p, axis=0)
    n = np.stack([-d[:, 1], d[:, 0]], 1) / np.maximum(np.linalg.norm(d, axis=1, keepdims=True), 1e-9)
    q = np.stack([p + n * wide[:, None] * k for k in np.linspace(-1, 1, across)], 1).reshape(-1, 2)
    facing(m, on_face(q, lift), grid(len(p), across, False)[0], shade(colour, tone))


def spot(m, centre, radius, colour, tone, lift=0.0014, inner=0.0):
    """A painted patch: radius for every direction."""
    n, k = len(radius), 5
    a = np.arange(n) / n * 2 * np.pi
    t = np.linspace(inner, 1, k)
    r = np.asarray(radius)[None] * t[:, None]
    q = np.stack([centre[0] + r * np.cos(a), centre[1] + r * np.sin(a)], -1).reshape(-1, 2)
    facing(m, on_face(q, lift), grid(k, n, True)[0], shade(colour, tone))


def head():
    m = Mesh(201)
    rng = m.rng
    rows, ahead, behind = 66, 58, 16
    z = np.interp(np.linspace(0, 1, rows), (0, 0.05, 0.93, 1), (-0.172, -0.155, 0.225, 0.245))
    a = np.radians(np.concatenate([np.linspace(-90, 90, ahead + 1), np.linspace(90, 270, behind + 1)[1:-1]]))
    cols = len(a)
    w = side_of(z, 1)[:, None]
    x = w * np.sin(a)[None]
    zz = np.broadcast_to(z[:, None], x.shape)
    y = np.where(np.arange(cols) <= ahead, front(x, zz), side_of(z, 3)[:, None] * np.minimum(np.cos(a), 0)[None])
    y[:, [0, ahead]] = 0
    pos = np.stack([x, y, zz], -1).reshape(-1, 3)
    tri, i, j = grid(rows, cols, True)
    tri = outwards(pos, tri, np.array((0, -0.01, 0.05)))
    # Hollows are darker: how far a point lies behind what is around it.
    soft = y.copy()
    for _ in range(14):
        soft = (soft + np.roll(soft, 1, 1) + np.roll(soft, -1, 1) + np.vstack([soft[:1], soft[:-1]]) + np.vstack([soft[1:], soft[-1:]])) / 5
    deep = np.where(np.arange(cols) <= ahead, y - soft, 0).ravel()
    lit = 0.74 + 55 * np.clip(deep, -0.012, 0.004) + 0.09 * noise(pos, 9, 202) + 0.05 * noise(pos, 38, 203)
    lit -= 0.34 * np.clip(noise(pos, 7, 204) - 0.25, 0, 1) + 0.22 * np.clip(np.abs(pos[:, 0]) / side_of(pos[:, 2], 1).clip(0.02) - 0.55, 0, 1)
    lit -= 0.25 * np.clip((pos[:, 2] - 0.16) / 0.08, 0, 1) + 0.18 * np.clip((-0.11 - pos[:, 2]) / 0.05, 0, 1)
    lit -= 0.35 * np.clip(2.6 - in_eye(pos[:, 0], pos[:, 2]), 0, 1) * (pos[:, 1] > 0) + 0.35 * np.clip((-0.02 - pos[:, 1]) / 0.05, 0, 1)
    px, pz, ahead_of = pos[:, 0], pos[:, 2], pos[:, 1] > 0
    dirt = 0.55 * groove(px, pz, [(0.022, 0.016), (0.044, -0.004), (0.066, -0.004), (0.080, 0.012)], 0.0060) + 0.45 * groove(px, pz, [(0.009, 0.088), (0.012, 0.122)], 0.0045)
    dirt += 0.40 * groove(px, pz, [(0.022, 0.034), (0.046, 0.024), (0.072, 0.034)], 0.0060) + 0.30 * groove(px, pz, [(0.0, -0.128), (0.024, -0.124)], 0.0060)
    for k, h in enumerate((0.138, 0.157, 0.175)):
        dirt = dirt + 0.42 * np.exp(-((pz - h + 0.10 * np.abs(px) - 1.2 * px ** 2 - 0.003 * np.sin(70 * px + k)) / 0.0048) ** 2) * np.clip((0.07 - np.abs(px)) / 0.02, 0, 1)
    dirt = dirt + 0.30 * np.exp(-((np.abs(px) - 0.080) / 0.016) ** 2 - ((pz + 0.040) / 0.035) ** 2)
    lit -= dirt * ahead_of * (0.8 + 0.4 * noise(pos, 24, 215))
    c = middle(pos, tri)
    mouth = (in_mouth(c[:, 0], c[:, 2]) < 1) & (np.abs(c[:, 0]) < GRIN) & (c[:, 1] > 0)
    eye = (in_eye(c[:, 0], c[:, 2]) < 1.20) & (c[:, 1] > 0)
    paint(m, pos, tri, np.where(mouth, GUM, np.where(eye, PAINT, PLASTER)), np.clip(np.where((in_mouth(pos[:, 0], pos[:, 2]) < 1.05) & (pos[:, 1] > 0), 0.05, lit), 0.02, 1))

    for way, (ex, ez, ew, eh, slant) in EYES.items():
        # Black paint round the eye, smeared, and what has run down from it.
        n = 40
        t = np.arange(n) / n * 2 * np.pi
        u, v = np.cos(t) * ew, np.sin(t) * eh
        rough = 1.45 + 0.13 * np.sin(3 * t + way) + 0.10 * np.sin(7 * t + 2 * way) + 0.25 * np.clip(-np.sin(t), 0, 1)
        ring = [np.stack([way * (ex + (u * np.cos(slant) - v * np.sin(slant)) * k), ez + (u * np.sin(slant) + v * np.cos(slant)) * k], 1)
                for k in (np.full(n, 0.96), 0.66 + rough * 0.33, 0.33 + rough * 0.67, rough)]
        facing(m, on_face(np.concatenate(ring), 0.0020), grid(4, n, True)[0], shade(PAINT, 0.16))
        for x0, long, wide in ((ex - 0.022, 0.052, 0.0030), (ex - 0.008, 0.094, 0.0042), (ex + 0.004, 0.040, 0.0026), (ex + 0.015, 0.072, 0.0036), (ex + 0.025, 0.034, 0.0022)):
            long *= 1.0 if way < 0 else 0.82
            t = np.linspace(0, 1, 14)
            top = ez - eh * 1.25
            xs = way * (x0 + 0.0018 * np.sin(5 * t + x0 * 300) + 0.006 * t * np.sign(x0 - ex))
            zs = top - long * t
            clear = np.array([in_mouth(p, q) > 1.35 or abs(p) > GRIN for p, q in zip(xs, zs)])
            stop = len(t) if clear.all() else max(4, int(np.argmin(clear)))
            t, xs, zs = np.linspace(0, 1, stop), xs[:stop], zs[:stop]
            ribbon(m, np.stack([xs, zs], 1), wide * np.interp(t, (0, 0.2, 0.8, 0.93, 1), (1.5, 0.8, 0.55, 0.95, 0.15)), PAINT, 0.14)
        # The eyeball, yellowed, with a black pupil in the light of the iris.
        at = np.array((way * ex, front(way * ex, ez) - 0.0015, ez))
        pos, tri = ball(at, (0.018, 0.012, min(eh * 0.92, 0.018)), 11, 16)
        up = (pos[:, 2] - ez) / 0.018
        m.add(pos, tri, shade(TOOTH, 0.42 - 0.38 * up - 0.25 * np.abs(pos[:, 0] - way * ex) / 0.018 + 0.2 * noise(pos, 60, 205)))
        pos, tri = ball(at + (-way * 0.003, 0.0125, 0), (0.0026, 0.0022, 0.0026), 6, 8)
        m.add(pos, tri, shade(PAINT, 0.0))
        # A thin brow painted much too high.
        s = np.linspace(-0.030, 0.034, 16)
        ribbon(m, np.stack([way * (ex + s), 0.142 + 0.016 * np.cos(s * 45) + 0.10 * s * (1 if way > 0 else 0.3)], 1), 0.0030 * np.sqrt(np.clip(1 - (s / 0.036) ** 2, 0.02, 1)), TEAL, 0.45)

    # Gums and too many long teeth.
    s = np.linspace(-GRIN * 0.95, GRIN * 0.95, 35)
    mid, half = grin(s)
    for way in (-1, 1):
        gum = np.stack([s, front(s, mid + way * half * 1.25) - 0.010, mid + way * half * 0.98], 1)
        thick = 0.0085 * np.sqrt(np.clip(half / 0.031, 0.05, 1))
        pos, tri = tube(gum, thick * 0.9, thick, 8, up=(0, 1, 0))
        m.add(pos, tri, shade(GUM, 0.55 + 0.25 * noise(pos, 60, 206)))
        for k, x0 in enumerate(np.linspace(-0.070, 0.070, 16 if way > 0 else 15)):
            x0 = x0 + rng.uniform(-0.0012, 0.0012)
            z0, h = grin(x0)
            size = h * rng.uniform(0.85, 1.22)
            lean = rng.uniform(-0.14, 0.14) + x0 * 2.0 * -way * 0.4
            root = z0 + way * h * 0.92
            y = front(x0, z0 + way * h * 1.25) - 0.0045 + rng.uniform(-0.002, 0.002)
            t = np.linspace(0, 1, 6)
            c = np.stack([x0 + lean * size * t, y + 0.004 * np.sin(np.pi * t), root - way * size * t], 1)
            wide = rng.uniform(0.0040, 0.0049) * np.array((0.80, 1.0, 1.0, 0.86, 0.60, 0.14))
            lit = np.append(np.repeat((0.18, 0.55, 0.78, 0.86, 0.90, 0.92), 7), (0.1, 0.9)) - rng.uniform(0, 0.22)
            m.add(*tube(c, wide, wide * 0.72, 7, up=(0, 1, 0)), shade(TOOTH, lit))
    # The torn corners of the mouth, sewn up again.
    for way in (-1, 1):
        t = np.linspace(0, 1, 9)
        x = way * (GRIN * 0.95 + 0.007 * np.sin(2 * t))
        z = grin(GRIN * 0.95)[0] + 0.034 * t
        ribbon(m, np.stack([x, z], 1), 0.0030 * (1 - 0.8 * t), GUM, 0.25)
        for k in range(1, 8, 2):
            p = on_face([(x[k] - way * 0.009, z[k] + 0.003), (x[k] + way * 0.003, z[k] - 0.002)], 0.0022)
            stitch(m, p[0], p[1], (way * 0.5, 0.8, 0.1), 0.0017)
    # A round nose, cracked like the rest.
    at = np.array((0, front(0, 0.016) + 0.010, 0.016))
    pos, tri = ball(at, 0.0235, 14, 20)
    pos += (pos - at) * (0.05 * noise(pos, 26, 207))[:, None]
    m.add(pos, tri, shade(TEAL, 0.58 + 0.16 * (pos[:, 2] - at[2]) / 0.0235 + 0.15 * noise(pos, 50, 208)))
    for a0 in (0.4, 1.9, 2.6):
        t = np.linspace(0, 1.5, 9)
        b = a0 + 0.25 * np.sin(t * 7)
        c = at + 0.0243 * np.stack([np.sin(t) * np.cos(b), np.cos(t), np.sin(t) * np.sin(b)], 1)
        m.add(*tube(c, 0.0009 * (1.2 - t / 1.6), 0.0009 * (1.2 - t / 1.6), 4, up=(0.3, 0.2, 1)), shade(PAINT, 0.1))
    # Cracks: they branch, and pieces have come off.
    def crack(x, z, way, steps, wide, left):
        line = [(x, z)]
        for k in range(steps):
            way += rng.normal(0, 0.55)
            x, z = x + 0.008 * np.cos(way), z + 0.008 * np.sin(way)
            if abs(x) > side_of(z, 1) * 0.90 or z > 0.20 or z < -0.155 or in_mouth(x, z) < 1.5 and abs(x) < GRIN or in_eye(x, z) < 1.3:
                break
            line.append((x, z))
            if left and rng.random() < 0.30:
                crack(x, z, way + rng.choice((-1, 1)) * 0.9, steps // 2, wide * 0.7, left - 1)
        if len(line) > 2:
            n = len(line)
            ribbon(m, line, wide * np.minimum(np.linspace(1, 0.25, n), 0.35 + 0.4 * np.arange(n)), PAINT, 0.22, 0.0011, 2)

    for x, z, way in ((-0.030, 0.205, -1.9), (0.055, 0.185, -2.4), (0.020, 0.200, -1.2), (-0.075, 0.110, -0.6), (0.088, 0.030, 2.8), (-0.080, 0.020, 0.2), (-0.020, -0.128, -1.0), (0.030, -0.130, -2.2), (0.0, 0.130, 1.4)):
        crack(x, z, way, 13, 0.0016, 2)
    for x, z, r in ((-0.052, 0.170, 0.012), (0.066, 0.128, 0.009), (0.078, -0.006, 0.007), (-0.030, -0.134, 0.006), (0.012, 0.183, 0.006)):
        n = 11
        edge = r * (1 + 0.35 * rng.uniform(-1, 1, n))
        spot(m, (x, z), edge * 1.22, PLASTER, 0.98, 0.0012)
        spot(m, (x, z), edge, LEATHER, 0.22, 0.0021)
    # The neck.
    pos, tri = tube(curve([(0, -0.045, -0.02), (0, -0.040, -0.10), (0, -0.030, -0.21)], 9), np.linspace(0.056, 0.060, 9), np.linspace(0.056, 0.062, 9), 16, up=(0, 1, 0))
    m.add(pos, tri, shade(PLASTER, 0.36 + 0.12 * noise(pos, 18, 209)))
    return m


def glow():
    m = Mesh(210)
    for way, (ex, ez, _, eh, _) in EYES.items():
        at = np.array((way * (ex - 0.003), front(way * ex, ez) + 0.0098, ez))
        pos, tri = ball(at, (0.0054, 0.0018, 0.0054), 7, 14)
        m.add(pos, tri, shade(ICE, 0.8))
    return m


def strands(share):
    """Thin greasy hair: round the sides and the back, hanging; a few over the top. Every file gets
    whole hairs, every fourth from number `share` on: cut across they would need more room."""
    m, rng = Mesh(211), np.random.default_rng(211)

    def add(pos, tri, colour, keep):
        if keep:
            m.add(pos, tri, colour)

    for k in range(46):
        a = np.radians(70 + 220 * (k + rng.uniform(0, 1)) / 46)
        z = (0.150, 0.095)[k % 2] + rng.uniform(-0.02, 0.02)
        out, across = np.array((np.sin(a), np.cos(a), 0.0)), np.array((np.cos(a), -np.sin(a), 0))
        root = out * (side_of(z, 1) * np.sin(a) ** 2 + (side_of(z, 2) if np.cos(a) > 0 else side_of(z, 3)) * np.cos(a) ** 2)
        t = np.linspace(0, 1, 7)
        c = root + (0, 0, z) + out * (0.010 * np.sin(np.clip(t * 3, 0, np.pi / 2)) + 0.040 * t ** 2 - 0.008 * (t == 0))[:, None]
        c += across * (rng.uniform(0.004, 0.012) * np.sin(t * 6 + rng.uniform(0, 6)))[:, None]
        c[:, 2] -= rng.uniform(0.15, 0.29) * t ** 1.15
        wide = rng.uniform(0.008, 0.014) * np.array((0.7, 1, 1.05, 0.95, 0.75, 0.45, 0.05))
        add(*tube(c, wide, 0.24 * wide + 0.0008, 5, up=tuple(out + (0, 0, 0.05))), shade(HAIR, np.append(np.repeat(np.linspace(0.05, 0.42, 7), 5), (0.1, 0.4)) + rng.uniform(-0.05, 0.12)), keep=k % 4 == share)
    count = 140
    for k in range(count):
        top = k >= count - 18
        a = rng.uniform(np.radians(66), np.radians(294)) if not top else rng.uniform(0, 2 * np.pi)
        z = rng.uniform(0.045, 0.175) if not top else rng.uniform(0.19, 0.225)
        w, back, ahead = side_of(z, 1), side_of(z, 3), side_of(z, 2)
        root = np.array((w * np.sin(a), (ahead if np.cos(a) > 0 else back) * np.cos(a) * (0.80 if np.cos(a) > 0 else 1), z))
        out = np.array((np.sin(a), np.cos(a), 0.0))
        wild = rng.random() < 0.10
        long = rng.uniform(0.17, 0.34) if not top else rng.uniform(0.12, 0.24)
        n = 7
        t = np.linspace(0, 1, n)
        lift = rng.uniform(0.008, 0.024) + (0.022 if wild else 0)
        wave = rng.uniform(0.005, 0.016)
        ph = rng.uniform(0, 6)
        across = np.array((np.cos(a), -np.sin(a), 0))
        c = root + out * (lift * np.sin(np.clip(t * 2.2, 0, np.pi / 2)) + 0.045 * t ** 2)[:, None] + across * (wave * np.sin(t * 7 + ph) + rng.normal(0, 0.03) * t)[:, None]
        c[:, 2] += (0.022 if wild or top else 0.006) * np.sin(np.clip(t * 3, 0, np.pi / 2)) - long * t ** 1.25
        c[0] -= out * 0.012
        thick = rng.uniform(0.0019, 0.0042) * np.array((0.8, 1, 1, 0.95, 0.8, 0.55, 0.06))
        lit = np.append(np.repeat(np.linspace(0.18, 0.75, n), 4), (0.1, 0.7)) + rng.uniform(-0.14, 0.18)
        add(*tube(c, thick * 1.5, thick * 0.7, 4, up=tuple(out + (0, 0, 0.05))), shade(HAIR, lit), keep=k % 4 == share)
    return m


def hat():
    """A tall paper hat, bent, tied on askew."""
    m = Mesh(212)
    n, sides = 22, 24
    t = np.linspace(0, 1, n)
    line = curve([(0.026, -0.012, 0.208), (0.045, -0.018, 0.272), (0.072, -0.030, 0.345), (0.118, -0.045, 0.400), (0.168, -0.052, 0.408)], n)
    r = 0.069 * (1 - t) ** 0.92 + 0.006
    r = r * (1 + 0.05 * np.sin(t * 40) * (t > 0.45))
    pos, tri = tube(line, r, r, sides, up=(0, 1, 0.1))
    pos[:-2] += (pos[:-2] - np.repeat(line, sides, 0)) * (0.10 * noise(pos[:-2], 12, 213))[:, None]
    # The cells are cut from corner to corner, so a stripe that climbs one cell a cell has straight edges.
    k = np.arange(2 * sides * (n - 1))
    i, j, half = k // (2 * sides), k // 2 % sides, k % 2
    swirl = np.append(np.floor((i - j + np.where(half == 1, 1 / 3, -1 / 3)) / 4) % 2, np.zeros(2 * sides))
    paint(m, pos, tri, np.where(swirl == 0, TEAL, CREAM), np.clip(0.60 + 0.22 * noise(pos, 10, 214) + 0.10 * noise(pos, 40, 215), 0.05, 1))
    # A frill round its foot and a ball of threads on its tip.
    a = np.linspace(0, 2 * np.pi, 109)
    up = (line[1] - line[0]) / np.linalg.norm(line[1] - line[0])
    s1 = np.cross(up, (0, 1, 0)); s1 /= np.linalg.norm(s1); s2 = np.cross(s1, up)
    rim = [line[0] + (np.cos(a)[:, None] * s1 + np.sin(a)[:, None] * s2) * (k + 0.004 * np.sin(18 * a))[:, None] + up * (h * np.sin(18 * a) + 0.010 - (k / 0.104) ** 3 * 0.016)[:, None]
           for k, h in ((0.062, 0.002), (0.082, 0.006), (0.104, 0.010))]
    sheet(m, np.stack(rim), WINE, lambda q: 0.55 + 0.25 * np.tile(np.sin(18 * a), 3), 0.0025)
    tip = line[-1]
    for k in range(34):
        d = m.rng.normal(size=3)
        d /= np.linalg.norm(d)
        c = tip + d * np.array((0.002, 0.018, 0.030))[:, None] + (0, 0, -0.002)
        m.add(*tube(c, (0.0052, 0.0044, 0.001), (0.0052, 0.0044, 0.001), 3, up=(0.31, 0.52, 0.79)), shade(WINE, np.append(np.repeat((0.15, 0.55, 0.9), 3), (0.1, 0.9))))
    return m


def sheet(m, p, colour, tone, thick):
    """A thin cloth seen from both sides: rows of points, inner row first."""
    rows, cols = p.shape[:2]
    pos = p.reshape(-1, 3)
    tri = grid(rows, cols, False)[0]
    n = smooth(pos, tri)
    if n[:, 2].mean() < 0:
        tri, n = tri[:, ::-1], -n
    lit = tone(pos)
    m.add(pos + n * thick / 2, tri, shade(colour, lit), n)
    m.add(pos - n * thick / 2, tri[:, ::-1], shade(colour, np.asarray(lit) * 0.55), -n)


# --- the body ---

def ruff():
    """A pleated collar in three layers, torn at the edge; origin at the neck."""
    m = Mesh(220)
    for layer, (far, lift, pleats, colour) in enumerate(((0.262, -0.052, 26, CREAM), (0.215, -0.022, 23, TEAL), (0.165, 0.004, 19, CREAM))):
        cols = pleats * 4 + 1
        a = np.linspace(0, 2 * np.pi, cols)
        torn = 1 - 0.10 * np.abs(noise(np.stack([np.sin(a), np.cos(a), 0 * a], 1), 1.6, 221 + layer)) - 0.05 * m.rng.random(cols)
        torn[-1] = torn[0]
        wave = np.sin(pleats * a + 1.2 * np.sin(2 * a + layer))
        p, lit = [], []
        for t in np.linspace(0, 1, 5):
            r = 0.066 + (far * (torn if t == 1 else 1) - 0.066) * t
            z = lift + 0.026 * np.sin(t * 2.4) - 0.050 * t ** 2 - 0.030 * np.cos(a) * (0.4 + 0.6 * t) + wave * 0.021 * t ** 0.8
            p.append(np.stack([r * np.sin(a), r * np.cos(a) * 0.94, z], 1))
            lit.append(0.24 + 0.40 * t + 0.26 * wave * (0.4 + 0.6 * t) - 0.16 * (t == 1) * m.rng.random(cols))
        lit = np.concatenate(lit)
        sheet(m, np.stack(p), colour, lambda q: np.clip(lit + 0.10 * noise(q, 7, 224), 0.05, 1), 0.004)
    return m


STRIPE = lambda i, j: np.where(j // 4 % 2 == 0, CREAM, TEAL)


def chest():
    """Origin at the neck."""
    m = Mesh(230)
    rows = [(0.02, 0.070, 0.070, 0.0), (-0.025, 0.150, 0.095, -0.002), (-0.075, 0.212, 0.124, 0.0), (-0.15, 0.214, 0.146, 0.008), (-0.26, 0.190, 0.146, 0.010),
            (-0.38, 0.176, 0.140, 0.008), (-0.47, 0.158, 0.124, 0.004), (-0.52, 0.146, 0.112, 0.0)]
    pos, nor, u, a = cloth(m, rows, 27, 64, 'z', STRIPE, 231, 0.62, 0.010, 5.5, gathers=((0.0, 0.18, 0.006, 15), (1.0, 0.30, 0.013, 13)), sags=((0.86, 0.12, 0.006, 5),),
                           caps=False, patches=((12, 16, 6, 12, WINE, 0.55), (17, 21, 52, 57, LEATHER, 0.60)), dirt=(0.30, 0.15))
    line = pos.reshape(27, 64, 3)[:, 0]
    # The flap down the front and big buttons that do not match.
    z = np.linspace(-0.085, -0.50, 26)
    y = np.interp(-z, -line[:, 2], line[:, 1])
    flap = np.stack([np.stack([np.full(26, x) + 0.003 * np.sin(z * 60 + x * 90), y + 0.007 - abs(x) * 0.10, z], 1) for x in (0.027, 0.009, -0.009, -0.027)])
    pos2 = flap.transpose(1, 0, 2).reshape(-1, 3)
    m.add(pos2, outwards(pos2, grid(26, 4, False)[0], np.array((0, -1, -0.3))), shade(WINE, 0.55 + 0.2 * noise(pos2, 12, 232)))
    for k, (z0, r, colour) in enumerate(((-0.135, 0.030, WOOD), (-0.240, 0.025, TEAL), (-0.335, 0.031, WOOD), (-0.430, 0.022, LEATHER))):
        button(m, (0.004 * (-1) ** k, np.interp(-z0, -line[:, 2], line[:, 1]) + 0.013, z0), 233 + k, r, colour)
    return m


def hips():
    """Origin at the pelvis."""
    m = Mesh(240)
    rows = [(0.17, 0.150, 0.114, 0.0), (0.11, 0.150, 0.116, 0.0), (0.05, 0.176, 0.138, 0.0), (-0.04, 0.198, 0.160, 0.0), (-0.11, 0.190, 0.152, 0.0), (-0.17, 0.130, 0.110, 0.0)]
    pos, nor, u, a = cloth(m, rows, 16, 48, 'z', lambda i, j: np.where((j >= 0) & (j < 24), WINE, STRIPE(i, j)), 241, 0.58, 0.009, 5.5, gathers=((0.15, 0.25, 0.012, 15),), caps=False, dirt=(0.15, 0.30))
    t = np.linspace(0, 2 * np.pi, 33)
    for k in range(2):
        rope(m, np.stack([np.sin(t) * 0.163, np.cos(t) * 0.130, 0.105 + k * 0.021 + 0.007 * np.sin(2 * t + k)], 1), 56, 0.0105, 18, 7)
    for end in ((-0.045, 0.150, -0.10), (-0.012, 0.158, -0.16)):
        rope(m, [(-0.030, 0.134, 0.115), (-0.034, 0.152, 0.07), (end[0], end[1] + 0.012, 0.0), end], 13, 0.0095, 4, 6)
    pos, tri = ball((-0.030, 0.142, 0.113), (0.021, 0.017, 0.022), 9, 12)
    m.add(pos, tri, shade(ROPE, 0.55 + 0.35 * np.sin(pos[:, 0] * 260 + pos[:, 2] * 200)))
    # Knotted handkerchiefs out of the pocket.
    c = curve([(0.172, 0.075, 0.035), (0.200, 0.085, -0.02), (0.206, 0.088, -0.12), (0.198, 0.084, -0.24), (0.205, 0.090, -0.36)], 37)
    kinds = (TEAL, CREAM, WINE, CREAM)
    for k in range(4):
        q = c[k * 9:k * 9 + 10]
        s = np.linspace(0, 1, 10)
        wide = 0.007 + 0.027 * np.sin(np.pi * s) ** 0.7 if k < 3 else 0.007 + 0.036 * s ** 0.8
        pos, tri = tube(q, wide, 0.4 * wide + 0.002, 10, up=(1, 0.3, 0.05))
        pos[:-2] += (pos[:-2] - np.repeat(q, 10, 0)) * (0.28 * np.sin(np.tile(np.arange(10), 10) * 2.513 + k) * np.repeat(np.sin(np.pi * np.clip(s, 0, 0.9)), 10))[:, None]
        m.add(pos, tri, shade(kinds[k], 0.58 + 0.24 * np.sin(np.append(np.tile(np.arange(10), 10), (0, 0)) * 2.513 + k) + 0.1 * noise(pos, 20, 242)))
        if k:
            pos, tri = ball(q[0], (0.013, 0.012, 0.011), 7, 9)
            m.add(pos, tri, shade(kinds[k], 0.45 + 0.2 * noise(pos, 60, 243)))
    return m


def arm(side):
    """`side` 1: right, striped; -1: left, of another cloth."""
    m = Mesh(250 + side)
    colour = STRIPE if side > 0 else lambda i, j: np.full(len(i), WINE)
    cloth(m, [(-0.080, 0.012, 0.014, 0), (-0.066, 0.056, 0.056, 0), (-0.030, 0.094, 0.090, 0), (0.05, 0.108, 0.104, 0), (0.17, 0.098, 0.096, 0), (0.28, 0.088, 0.086, 0), (0.355, 0.080, 0.080, 0), (0.41, 0.064, 0.064, 0)],
          25, 32, 'y', colour, 251 + side, 0.60, 0.010, 7, gathers=((0.0, 0.22, 0.010, 9),), sags=((0.85, 0.25, 0.011, 3.2),), dirt=(0.25, 0.15),
          patches=((9, 14, 6, 11, CREAM, 0.58),) if side < 0 else ())
    return m


def forearm(side):
    m = Mesh(260 + side)
    colour = STRIPE if side > 0 else lambda i, j: np.full(len(i), WINE)
    cloth(m, [(-0.045, 0.058, 0.058, 0), (0.0, 0.082, 0.080, 0), (0.09, 0.084, 0.082, 0), (0.18, 0.076, 0.074, 0), (0.245, 0.062, 0.060, 0), (0.262, 0.046, 0.046, 0), (0.275, 0.050, 0.050, 0), (0.335, 0.078, 0.078, 0)],
          29, 32, 'y', colour, 261 + side, 0.60, 0.009, 7, gathers=((0.80, 0.16, 0.010, 10), (1.0, 0.12, 0.010, 10)), sags=((0.08, 0.22, 0.010, 3.0), (0.60, 0.16, 0.007, 4)), ragged=0.030, dirt=(0.15, 0.30))
    t = np.linspace(0, 2 * np.pi, 25)
    rope(m, np.stack([np.cos(t) * 0.053, 0.268 + 0.003 * np.sin(2 * t), np.sin(t) * 0.053], 1), 31, 0.0065, 11, 7)
    return m


def hand(side):
    """A dirty glove; long nails have come through its fingertips."""
    m = Mesh(270 + side)

    def put(pos, tri, colour):
        pos = np.array(pos)
        pos[:, 2] *= side
        m.add(pos, tri if side > 0 else tri[:, ::-1], colour)

    t = np.linspace(0, 1, 13)
    pos, tri = tube(curve([(0, -0.045, 0), (0, 0.02, 0), (0.004, 0.07, 0.004), (0.004, 0.115, 0.008)], 13), np.interp(t, (0, 0.35, 0.75, 1), (0.034, 0.041, 0.050, 0.040)),
                    np.interp(t, (0, 0.5, 1), (0.028, 0.024, 0.021)), 16)
    pos[:-2] += np.stack([0 * pos[:-2, 0], 0 * pos[:-2, 0], 0.0022 * np.sin(pos[:-2, 1] * 190 + pos[:-2, 0] * 40)], 1)
    put(pos, tri, shade(CREAM, 0.60 + 0.22 * noise(pos, 14, 271) + 14 * (pos[:, 2] - 0.02) * 0.2))
    for x in (-0.018, 0.004, 0.026):  # the three seams on the back
        line = np.stack([np.linspace(x * 0.8, x, 7), np.linspace(0.03, 0.095, 7), np.full(7, -0.0195) + 0.004 * np.linspace(0, 1, 7)], 1)
        put(*tube(line, np.full(7, 0.0024), np.full(7, 0.0024), 5), shade(PAINT, 0.25))
    #          root x, y, z       length  spread  bend  thickness
    fingers = [(0.038, 0.100, 0.006, 0.205, 0.17, 0.80, 1.0), (0.014, 0.110, 0.006, 0.232, 0.04, 0.70, 1.05), (-0.012, 0.106, 0.006, 0.218, -0.08, 0.85, 1.0),
               (-0.035, 0.092, 0.006, 0.176, -0.24, 1.00, 0.9), (0.038, 0.030, 0.010, 0.158, 0.85, 0.65, 1.1)]
    for x, y, z, size, spread, bend, fat in fingers:
        n, s = 18, 9
        t = np.linspace(0, 1, n)
        turn = bend * np.interp(t, (0, 0.28, 0.34, 0.54, 0.60, 1), (0.0, 0.10, 0.55, 0.70, 1.15, 1.45))
        step = np.stack([np.sin(spread) * np.cos(turn), np.cos(spread) * np.cos(turn), np.sin(turn)], 1) * size / (n - 1)
        line = np.array((x, y, z)) + np.vstack([np.zeros(3), np.cumsum(step[:-1], 0)])
        r = fat * np.interp(t, (0, 0.26, 0.31, 0.37, 0.52, 0.57, 0.62, 0.72, 0.745, 0.76, 1), (0.0150, 0.0118, 0.0148, 0.0116, 0.0104, 0.0130, 0.0104, 0.0112, 0.0116, 0.0072, 0.0004))
        pos, tri = tube(line, r, r, s, up=(0.2, 0, 1))
        ring = tri.min(1) // s
        claw = np.where(tri.max(1) < n * s, ring >= 13, tri.max(1) == n * s + 1)
        lit = np.append(np.repeat(np.interp(t, (0, 0.3, 0.6, 0.73, 0.76, 1), (0.55, 0.62, 0.55, 0.25, 0.30, 0.85)), s), (0.4, 0.85)) + 0.12 * noise(pos, 30, 272)
        pos = np.array(pos)
        pos[:, 2] *= side
        paint(m, pos, tri if side > 0 else tri[:, ::-1], np.where(claw, HAIR, CREAM), np.clip(lit, 0, 1))
    return m


def thigh(side):
    m = Mesh(280 + side)
    colour = (lambda i, j: np.full(len(i), WINE)) if side > 0 else STRIPE
    cloth(m, [(-0.08, 0.090, 0.095, 0), (0.0, 0.124, 0.136, 0), (0.12, 0.134, 0.142, 0), (0.27, 0.126, 0.132, 0), (0.42, 0.112, 0.116, 0), (0.52, 0.104, 0.108, 0), (0.58, 0.090, 0.092, 0)],
          26, 32, 'y', colour, 281 + side, 0.58, 0.011, 6, gathers=((0.0, 0.30, 0.012, 9),), sags=((0.88, 0.22, 0.011, 3.5),), dirt=(0.20, 0.20),
          patches=((13, 19, 13, 19, TEAL, 0.60),) if side > 0 else ())
    return m


def calf(side):
    m = Mesh(290 + side)
    colour = (lambda i, j: np.full(len(i), WINE)) if side > 0 else STRIPE
    cloth(m, [(-0.055, 0.092, 0.096, 0), (0.0, 0.104, 0.110, 0), (0.12, 0.102, 0.110, 0), (0.26, 0.098, 0.106, 0), (0.38, 0.100, 0.108, 0), (0.46, 0.104, 0.112, 0), (0.525, 0.100, 0.110, 0)],
          30, 32, 'y', colour, 291 + side, 0.57, 0.010, 6, sags=((0.05, 0.18, 0.010, 3.5), (0.86, 0.26, 0.015, 4.2)), gathers=((0.5, 0.35, 0.006, 7),), ragged=0.045, dirt=(0.10, 0.42))
    return m


def foot():
    """Much too long; the sole has come off in front and shows nails like teeth. Origin at the ankle."""
    m = Mesh(300)
    #       y       half width  half height  middle
    rows = [(-0.105, 0.014, 0.020, -0.040), (-0.092, 0.042, 0.044, -0.030), (-0.05, 0.050, 0.066, -0.010), (0.02, 0.052, 0.062, -0.014), (0.09, 0.056, 0.046, -0.028), (0.17, 0.066, 0.044, -0.028),
            (0.25, 0.080, 0.056, -0.012), (0.32, 0.082, 0.062, -0.002), (0.375, 0.064, 0.050, -0.004), (0.405, 0.026, 0.022, -0.010), (0.410, 0.004, 0.004, -0.012)]
    r = curve(rows, 27)
    s = 18
    pos, tri = tube(np.stack([0 * r[:, 0], r[:, 0], r[:, 3]], 1), np.maximum(r[:, 1], 0.003), np.maximum(r[:, 2], 0.003), s, up=(0, 0, 1))
    pos[:, 2] = np.maximum(pos[:, 2], np.interp(pos[:, 1], (0.16, 0.30, 0.42), (-0.062, -0.052, -0.030)))
    crease = noise(pos * (0.6, 1, 0.6), 14, 301)
    pos[:-2] += (pos[:-2] - np.stack([0 * pos[:-2, 0], pos[:-2, 1], np.repeat(r[:, 3], s)], 1)) * (0.045 * (0.6 - 2 * np.abs(crease[:-2])))[:, None]
    c = middle(pos, tri)
    paint(m, pos, tri, np.where((c[:, 1] > 0.225) | (c[:, 1] < -0.045), WINE, LEATHER), np.clip(0.62 + 0.26 * (0.4 - np.abs(crease)) + 0.12 * noise(pos, 5, 302) + 1.6 * np.clip(pos[:, 2], -0.1, 0.05), 0.05, 1))
    # The sole: flat, hanging down in front.
    y = np.linspace(-0.108, 0.425, 17)
    half = np.interp(y, (-0.108, -0.09, 0.0, 0.10, 0.25, 0.33, 0.39, 0.415, 0.425), (0.018, 0.044, 0.053, 0.058, 0.083, 0.087, 0.066, 0.036, 0.008))
    pos, tri = tube(np.stack([0 * y, y, np.full(17, -0.0705)], 1), half, np.full(17, 0.0095), 10, up=(0, 0, 1), square=0.5)
    m.add(pos, tri, shade(LEATHER, 0.20 + 0.15 * noise(pos, 16, 303)))
    # Nails between the two, up from the sole and down from the shoe.
    for k, x in enumerate(np.linspace(-0.068, 0.068, 11)):
        y0 = 0.385 - 9.5 * x ** 2 - 0.004
        for way, z0 in ((1, -0.062), (-1, -0.026 - 1.2 * x ** 2 * 3)):
            q = np.array([(x + 0.004 * way, y0, z0), (x + 0.004 * way, y0 + 0.004, z0 + way * 0.013), (x + 0.004 * way, y0 + 0.002, z0 + way * (0.021 + 0.004 * np.sin(k * 2)))])
            m.add(*tube(q, (0.0052, 0.0038, 0.0004), (0.0052, 0.0038, 0.0004), 4, up=(0, 1, 0)), shade(TOOTH, 0.75))
    # Dark inside, laces and an ankle.
    pos, tri = ball((0, 0.315, -0.042), (0.072, 0.075, 0.016), 9, 14)
    m.add(pos, tri, shade(GUM, 0.10))
    for k, y0 in enumerate((0.045, 0.080, 0.115, 0.150)):
        top = np.interp(y0, r[:, 0], r[:, 3] + r[:, 2]) + 0.003
        for way in (-1, 1):
            rope(m, [(-0.030 * way, y0 - 0.012, top - 0.012), (0, y0, top + 0.003), (0.030 * way, y0 + 0.012, top - 0.012)], 6, 0.0044, 2, 5)
    pos, tri = tube(curve([(0, -0.02, 0.10), (0, -0.018, 0.05), (0, -0.012, 0.0)], 6), np.full(6, 0.046), np.full(6, 0.050), 14, up=(0, 1, 0))
    m.add(pos, tri, shade(PAINT, 0.3))
    return m


# Name: the shape, and how many files it is cut into (see build.py). scripts/lib/kasvet.luau knows
# these names too.
PARTS = {'kv_glow': (glow, 1), 'kv_hand_l': (lambda: hand(-1), 1), 'kv_hand_r': (lambda: hand(1), 1), 'kv_arm_l': (lambda: arm(-1), 1), 'kv_arm_r': (lambda: arm(1), 1),
         'kv_fore_l': (lambda: forearm(-1), 1), 'kv_fore_r': (lambda: forearm(1), 1), 'kv_thigh_l': (lambda: thigh(-1), 1), 'kv_thigh_r': (lambda: thigh(1), 1),
         'kv_calf_l': (lambda: calf(-1), 1), 'kv_calf_r': (lambda: calf(1), 1), 'kv_foot': (foot, 1), 'kv_hat': (hat, 2), 'kv_ruff': (ruff, 2),
         'kv_chest': (chest, 3), 'kv_hips': (hips, 2), 'kv_head': (head, 8),
         **{'kv_hair_%d' % (k + 1): (lambda k=k: strands(k), 1) for k in range(4)}}
