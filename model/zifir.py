"""Zifir, the jester, as triangle meshes. Metres; made for a body 1.15 times human size.

Limbs run along +y from their joint. Head, chest, hips and feet: +y forward, +z up. The hands:
+y along the fingers, +x from the little finger to the first, palm at +z (right) or -z (left).
"""
import numpy as np

from shapes import Mesh, ball, curve, noise, ramp, shade, smooth, tube

ARM, FORE, THIGH, CALF = 0.32, 0.30, 0.48, 0.47

# Palette places: ramps of 16 shades, dark to light.
PLUM, BLACK, MUSTARD, IVORY, BRASS, TOOTH, GREEN = 0, 16, 32, 48, 64, 80, 96


def palette():
    colours = np.zeros((192, 4), np.uint8)
    colours[:] = (30, 26, 32, 255)
    for at, a, b in ((PLUM, (34, 10, 44), (112, 44, 132)), (BLACK, (9, 8, 11), (46, 42, 52)), (MUSTARD, (86, 56, 10), (206, 152, 36)),
                     (IVORY, (104, 94, 78), (226, 216, 194)), (BRASS, (92, 62, 18), (232, 188, 92)), (TOOTH, (116, 92, 44), (222, 202, 140)),
                     (GREEN, (30, 90, 10), (150, 240, 50))):
        colours[at:at + 16, :3] = ramp(a, b)
    return colours.tobytes()


def paint(mesh, pos, tri, ramps, tone):
    """Adds a mesh with a sharp colour for every triangle: `ramps` one per triangle, `tone` per vertex."""
    pos, tri, ramps = np.asarray(pos, float), np.asarray(tri), np.broadcast_to(ramps, len(tri))
    nor, tone = smooth(pos, tri), np.broadcast_to(tone, len(pos))
    for r in np.unique(ramps):
        used, small = np.unique(tri[ramps == r], return_inverse=True)
        mesh.add(pos[used], small.reshape(-1, 3), shade(r, tone[used]), nor[used])


def middle(pos, tri):
    return pos[tri].mean(1)


def diamonds(sides, rows, k, flip=False):
    """Triangles of a tube of rings, cut along the edges of diamonds k cells wide, and which kind each is in."""
    tri, kind = [], []
    for i in range(rows - 1):
        for j in range(sides):
            a, b = i * sides + j, i * sides + (j + 1) % sides
            c, d = a + sides, b + sides
            two = [((a, b, c), (i + 1 / 3, j + 1 / 3)), ((b, d, c), (i + 2 / 3, j + 2 / 3))] if (i + j + 1) % k == 0 else \
                  [((a, b, d), (i + 1 / 3, j + 2 / 3)), ((a, d, c), (i + 2 / 3, j + 1 / 3))]
            for t, (u, v) in two:
                tri.append(t[::-1] if flip else t)
                kind.append((int(np.floor((u + v) / k)) + int(np.floor((u - v) / k))) % 2)
    return np.array(tri), np.array(kind)


def outwards(pos, tri, centre):
    """Turns all triangles the same way if they face inwards."""
    a, b, c = pos[tri[:, 0]], pos[tri[:, 1]], pos[tri[:, 2]]
    n = np.cross(b - a, c - a)
    return tri[:, ::-1] if (n * ((a + b + c) / 3 - centre)).sum() < 0 else tri


def hull(rows, rings, sides, axis):
    """Rings round a straight line: rows of (place, half width, half depth, shift forward)."""
    r = curve(rows, rings)
    a = np.arange(sides) / sides * 2 * np.pi
    x, y = r[:, 1:2] * np.sin(a), r[:, 2:3] * np.cos(a)
    along = np.repeat(r[:, 0], sides)
    p = np.stack([x.ravel(), y.ravel() + np.repeat(r[:, 3], sides), along], 1)
    return p if axis == 'z' else np.stack([p[:, 0], p[:, 2], -p[:, 1]], 1)


def bell(mesh, at, r):
    pos, tri = ball(at, r, 9, 12)
    mesh.add(pos, tri, shade(BRASS, 0.55 + 0.3 * (pos[:, 2] - at[2]) / r))
    c = np.asarray(at) + [(np.sin(t) * r * 0.98, 0, -np.cos(t) * r * 0.98) for t in np.linspace(-1.0, 1.0, 7)]
    mesh.add(*tube(c, np.full(7, r * 0.10), np.full(7, r * 0.10), 5, up=(0, 1, 0)), shade(BLACK, 0.0))


def leaf(mesh, line, wide, thick, colour, tone, sides=8, rings=8, up=(0, 0, 1)):
    """A pointed strip of stiff cloth."""
    t = np.linspace(0, 1, rings)
    w = wide * np.interp(t, (0, 0.55, 1), (1, 0.85, 0.02))
    pos, tri = tube(curve(line, rings), w, np.full(rings, thick) * np.interp(t, (0, 1), (1, 0.4)), sides, up=up)
    mesh.add(pos, tri, shade(colour, tone + 0.25 * np.append(np.repeat(t, sides), (0, 1)) + 0.12 * noise(pos, 6, 7)))


# --- the head: origin at the bottom of the skull ---

FACE = np.array([(-0.155, 0.010, 0.095), (-0.135, 0.034, 0.112), (-0.10, 0.056, 0.108), (-0.05, 0.080, 0.106), (0.0, 0.098, 0.114),
                 (0.06, 0.104, 0.120), (0.12, 0.100, 0.118), (0.17, 0.082, 0.100), (0.205, 0.050, 0.070), (0.222, 0.012, 0.040)])
EYE, SLANT, EYE_WIDE, EYE_HIGH = (0.047, 0.070), 0.42, 0.031, 0.019
GRIN_WIDE = 0.083


def grin(s):
    """Height of the middle of the mouth, and half its opening, `s` metres from the middle of the face."""
    return -0.068 + 9.5 * s ** 2, 0.021 * np.sqrt(np.clip(1 - (s / GRIN_WIDE) ** 2, 0, 1))


def in_eye(x, z):
    s, dz = np.abs(x) - EYE[0], z - EYE[1]
    c, k = np.cos(SLANT), np.sin(SLANT)
    return np.hypot((s * c + dz * k) / EYE_WIDE, (-s * k + dz * c) / EYE_HIGH)  # 1 on the rim


def in_mouth(x, z):
    m, h = grin(np.abs(x))
    return np.where(h > 1e-4, np.abs(z - m) / np.maximum(h, 1e-4), 9)


def front(x, z):
    """How far forward the mask is."""
    x, z = np.asarray(x, float), np.asarray(z, float)
    w, d = np.interp(z, FACE[:, 0], FACE[:, 1]), np.interp(z, FACE[:, 0], FACE[:, 2])
    s = np.abs(x)
    y = d * np.clip(1 - (s / np.maximum(w, 1e-6)) ** 2, 0, 1) ** 0.45
    g = lambda a, b, ra, rb: np.exp(-(a / ra) ** 2 - (b / rb) ** 2)
    along = np.clip((s - 0.010) / 0.075, 0, 1)
    y = y + 0.017 * np.exp(-((z - (0.078 + 0.052 * along)) / 0.011) ** 2) * np.clip((0.095 - s) / 0.03, 0, 1) * np.clip(s / 0.012, 0.3, 1)
    y = y + 0.017 * g(s - 0.064, z - 0.014, 0.022, 0.020) + 0.022 * g(x, z + 0.130, 0.024, 0.020)
    y = y - 0.030 * np.clip(1.35 - in_eye(x, z), 0, 1)
    y = y - 0.024 * np.clip(1.5 - in_mouth(x, z), 0, 1) * (s < GRIN_WIDE)
    return y + 0.007 * g(np.clip(in_mouth(x, z), 0, 5) - 1.9, 0, 0.5, 1) * (s < GRIN_WIDE)


def on_face(points, lift=0.0):
    p = np.asarray(points, float)
    return np.stack([p[:, 0], front(p[:, 0], p[:, 1]) + lift, p[:, 1]], 1)


def mask():
    m = Mesh(101)
    rows, cols = 54, 46
    z = np.interp(np.linspace(0, 1, rows), (0, 0.04, 0.96, 1), (-0.155, -0.140, 0.214, 0.222))
    # Columns are closer together in the middle; none lies on x = 0 except the one the colours meet at.
    a = np.radians(np.linspace(-86, 86, cols + 1))
    w = np.interp(z, FACE[:, 0], FACE[:, 1])
    x = w[:, None] * np.sin(a)[None]
    zz = np.broadcast_to(z[:, None], x.shape)
    pos = np.stack([x, front(x, zz), zz], -1).reshape(-1, 3)
    i, j = np.meshgrid(np.arange(rows - 1), np.arange(cols), indexing='ij')
    q = (i * (cols + 1) + j).ravel()
    tri = np.concatenate([np.stack([q, q + 1, q + cols + 2], 1), np.stack([q, q + cols + 2, q + cols + 1], 1)])
    tri = outwards(pos, tri, np.array((0, -0.2, 0.05)))
    c = middle(pos, tri)
    hole = (in_eye(c[:, 0], c[:, 2]) < 1) | (in_mouth(c[:, 0], c[:, 2]) < 1) & (np.abs(c[:, 0]) < GRIN_WIDE)
    kind = np.where(hole, BLACK, np.where(c[:, 0] < 0, IVORY, PLUM))
    deep = np.clip(1.9 - in_eye(pos[:, 0], pos[:, 2]), 0, 1) + np.clip(1.0 - np.abs(in_mouth(pos[:, 0], pos[:, 2]) - 1.2), 0, 1) * 0.5
    paint(m, pos, tri, kind, np.where(pos[:, 0] < 0, 0.86, 0.62) - 0.55 * deep + 0.10 * noise(pos, 5, 102))
    # The nose: long and hooked, in both colours.
    line = curve([(0, 0.108, 0.090), (0, 0.140, 0.052), (0, 0.172, 0.022), (0, 0.176, -0.008), (0, 0.162, -0.026)], 15)
    r = np.interp(np.linspace(0, 1, 15), (0, 0.45, 0.72, 0.9, 1), (0.010, 0.0185, 0.0175, 0.009, 0.002))
    pos, tri = tube(line, r, r, 16, up=(0, 0.3, 1))  # 16: two edges lie on x = 0
    c = middle(pos, tri)
    paint(m, pos, tri, np.where(c[:, 0] < 0, IVORY, PLUM), np.where(pos[:, 0] < 0, 0.84, 0.62))
    # Black paint round the eyes and the mouth.
    for side in (-1, 1):
        t = np.linspace(0, 2 * np.pi, 25)
        u, v = np.cos(t) * EYE_WIDE * 1.05, np.sin(t) * EYE_HIGH * 1.10
        x, z = side * (EYE[0] + u * np.cos(SLANT) - v * np.sin(SLANT)), EYE[1] + u * np.sin(SLANT) + v * np.cos(SLANT)
        m.add(*tube(on_face(np.stack([x, z], 1), 0.001), np.full(25, 0.0042), np.full(25, 0.0042), 6, up=(0, 1, 0)), shade(BLACK, 0.12))
        # A diamond over and under each eye, painted on.
        for low, high in ((0.100, 0.164), (0.040, -0.022)):
            t, across = np.linspace(0, 1, 11), np.linspace(-1, 1, 5)
            wide = np.interp(t, (0, 0.22, 1), (0.007, 0.0125, 0.0002))
            x = side * EYE[0] + wide[:, None] * across[None]
            z = np.broadcast_to((low + (high - low) * t)[:, None], x.shape)
            pos = on_face(np.stack([x.ravel(), z.ravel()], 1), 0.0016)
            i, j = [q.ravel() for q in np.meshgrid(np.arange(10), np.arange(4), indexing='ij')]
            q = i * 5 + j
            tri = np.concatenate([np.stack([q, q + 1, q + 6], 1), np.stack([q, q + 6, q + 5], 1)])
            m.add(pos, outwards(pos, tri, np.array((0, -0.2, 0.05))), shade(BLACK if side < 0 else MUSTARD, 0.2 if side < 0 else 0.75))
    s = np.linspace(-GRIN_WIDE, GRIN_WIDE, 31)
    mid, half = grin(np.abs(s))
    for way in (-1, 1):
        m.add(*tube(on_face(np.stack([s, mid + way * half * 1.08], 1), 0.001), np.full(31, 0.0040), np.full(31, 0.0040), 6, up=(0, 1, 0)), shade(BLACK, 0.15))
        # Needle teeth, the upper ones between the lower ones, some longer than others.
        for k, x in enumerate(np.linspace(-0.069, 0.069, 14) if way > 0 else np.linspace(-0.0635, 0.0635, 13)):
            z0, h = grin(abs(x))
            size = h * (1.45 + 0.35 * np.sin(k * 2.4 + way))
            root = z0 + way * h * 1.05
            y = front(x, z0 + way * h * 1.5) - 0.001
            c = np.stack([np.full(6, x), y + 0.003 * np.sin(np.linspace(0, np.pi, 6)), root - way * size * np.linspace(0, 1, 6)], 1)
            wide = 0.0044 * (1 - np.linspace(0, 1, 6) ** 1.4) + 0.0002
            m.add(*tube(c, wide, wide * 0.8, 6, up=(0, 1, 0)), shade(TOOTH, 0.15 * (k % 3) / 2 + 0.85 * np.append(np.repeat(np.linspace(0, 1, 6), 6), (0, 1))))
    # Cracks in the porcelain, mended with brass.
    for line in ([(-0.030, 0.205), (-0.022, 0.182), (-0.033, 0.163), (-0.020, 0.140), (-0.026, 0.118), (-0.012, 0.100)],
                 [(-0.033, 0.163), (-0.052, 0.156), (-0.062, 0.140), (-0.080, 0.134)],
                 [(-0.088, 0.050), (-0.074, 0.036), (-0.078, 0.020), (-0.060, 0.002), (-0.064, -0.012)],
                 [(-0.018, -0.105), (-0.030, -0.116), (-0.026, -0.130), (-0.034, -0.140)],
                 [(0.052, 0.186), (0.040, 0.170), (0.050, 0.150), (0.038, 0.134)]):
        n = 3 * len(line)
        t = np.linspace(0, len(line) - 1, n)
        p = np.stack([np.interp(t, range(len(line)), [q[k] for q in line]) for k in (0, 1)], 1)
        m.add(*tube(on_face(p, 0.0004), 0.0016 * np.interp(t, (0, 1, t[-1]), (0.7, 1, 0.5)), np.full(n, 0.0014), 4, up=(0, 1, 0)), shade(BRASS, 0.75))
    return m


def glow():
    m = Mesh(102)
    for side in (-1, 1):
        # Narrow slits of light deep in the sockets.
        t = np.linspace(-1, 1, 11)
        x = side * (EYE[0] + t * EYE_WIDE * 0.80 * np.cos(SLANT))
        z = EYE[1] + t * EYE_WIDE * 0.80 * np.sin(SLANT) - 0.002
        y = front(np.full(11, side * EYE[0]), np.full(11, EYE[1])) + 0.006 + 0.004 * (1 - t ** 2)
        r = 0.0095 * np.clip(1 - t ** 2, 0.004, 1) ** 0.6
        m.add(*tube(np.stack([x, y, z], 1), r, r, 10, up=(0, 1, 0)), shade(GREEN, 0.8))
    s = np.linspace(-0.066, 0.066, 21)
    z, h = grin(np.abs(s))
    p = np.stack([s, front(s, z) + 0.001, z], 1)
    m.add(*tube(p, h * 0.5, np.full(21, 0.0015), 8, up=(0, 1, 0)), shade(GREEN, 0.35))
    return m


def cowl():
    m = Mesh(103)
    # The cap round the skull, open at the face, down to the neck.
    rows, sides, k = 25, 32, 4
    t = np.linspace(0, 1, rows)
    z = np.interp(t, (0, 0.3, 1), (-0.16, -0.05, 0.262))
    wide = np.interp(z, (-0.16, -0.10, 0.0, 0.08, 0.16, 0.22, 0.25, 0.262), (0.088, 0.094, 0.116, 0.124, 0.115, 0.082, 0.045, 0.006))
    deep = np.interp(z, (-0.16, -0.10, 0.0, 0.08, 0.16, 0.22, 0.25, 0.262), (0.095, 0.105, 0.140, 0.152, 0.140, 0.100, 0.055, 0.006))
    open_at = np.radians(np.interp(z, (-0.16, -0.12, 0.0, 0.10, 0.17, 0.205, 0.23), (34, 42, 64, 66, 54, 22, 2)))
    a = open_at[:, None] + (2 * np.pi - 2 * open_at)[:, None] * np.linspace(0, 1, sides + 1)[None]
    pos = np.stack([wide[:, None] * np.sin(a), deep[:, None] * np.cos(a) - 0.012, np.broadcast_to(z[:, None], a.shape)], -1).reshape(-1, 3)
    n = sides + 1
    i, j = np.meshgrid(np.arange(rows - 1), np.arange(sides), indexing='ij')
    q = (i * n + j).ravel()
    tri = np.concatenate([np.stack([q, q + 1, q + n + 1], 1), np.stack([q, q + n + 1, q + n], 1)])
    tri = outwards(pos, tri, np.array((0, -0.01, 0.05)))
    paint(m, pos, tri, np.where(np.tile(j.ravel(), 2) // 8 % 2 == 0, BLACK, PLUM), 0.5 + 0.18 * noise(pos, 4, 104))
    # Its rolled edge.
    edge = np.concatenate([pos.reshape(rows, n, 3)[:, 0], pos.reshape(rows, n, 3)[::-1, -1]])
    edge = curve(edge[np.r_[0:rows - 3, rows + 3:2 * rows]][::2], 60)
    r = np.full(60, 0.0095)
    m.add(*tube(edge, r, r, 7, up=(0, 1, 0.2)), shade(MUSTARD, 0.55))
    return m


HORNS = [  # line, first colour, second colour
    ([(-0.045, -0.015, 0.170), (-0.125, -0.02, 0.265), (-0.235, -0.015, 0.310), (-0.315, 0.0, 0.245), (-0.335, 0.015, 0.140), (-0.300, 0.03, 0.075)], PLUM, MUSTARD),
    ([(0.045, -0.015, 0.170), (0.105, -0.03, 0.290), (0.185, -0.03, 0.385), (0.300, -0.01, 0.400), (0.372, 0.01, 0.310), (0.350, 0.03, 0.225)], BLACK, IVORY),
    ([(0.0, -0.050, 0.175), (-0.015, -0.130, 0.275), (-0.005, -0.250, 0.300), (0.030, -0.345, 0.220), (0.050, -0.375, 0.100), (0.030, -0.345, 0.020)], MUSTARD, PLUM)]


def horns():
    m = Mesh(104)
    for number, (line, one, two) in enumerate(HORNS):
        n, sides = 37, 14
        t = np.linspace(0, 1, n)
        # Crooked, with folds in the cloth.
        r = np.interp(t, (0, 0.18, 0.45, 0.8, 1), (0.090, 0.076, 0.052, 0.026, 0.013)) * (1 + 0.07 * np.sin(t * 34 + number))
        pos, tri = tube(curve(line, n), r, r, sides, up=(0, 1, 0.1))
        ring = np.where(tri.max(1) < n * sides, tri.min(1) // sides, 0)
        paint(m, pos, tri, np.where(ring // 4 % 2 == 0, one, two), 0.55 + 0.2 * noise(pos, 5, 105 + number))
        bell(m, np.array(line[-1]) + (0, 0, -0.024), 0.027)
    return m


# --- the body ---

def ruff():
    """The collar; origin at the neck, over the chest."""
    m = Mesh(105)
    for layer, (count, far, lift, one, two) in enumerate(((13, 0.255, 0.000, BLACK, PLUM), (12, 0.205, 0.032, IVORY, MUSTARD))):
        for k in range(count):
            a = (k + 0.5 * layer) / count * 2 * np.pi
            d = np.array((np.sin(a), np.cos(a) * 0.92, 0))
            low = lift - 0.034 - 0.030 * np.cos(a)
            line = [d * 0.070 + (0, 0, 0.012 + low), d * 0.130 + (0, 0, 0.034 + low), d * (far * 0.80) + (0, 0, 0.010 + low), d * far + (0, 0, -0.040 + low)]
            leaf(m, line, 0.044 - 0.007 * layer, 0.0075, one if k % 2 else two, 0.45, up=(0, 0, 1))
    a = np.linspace(0, 2 * np.pi, 29)
    c = np.stack([np.sin(a) * 0.078, np.cos(a) * 0.078, 0.010 - 0.028 * np.cos(a)], 1)
    m.add(*tube(c, np.full(29, 0.014), np.full(29, 0.020), 8), shade(MUSTARD, 0.5))
    return m


def chest():
    """Origin at the neck."""
    m = Mesh(106)
    rows, sides, k = 15, 40, 4
    pos = hull([(0.03, 0.062, 0.066, 0.0), (-0.03, 0.150, 0.092, 0.0), (-0.09, 0.208, 0.122, 0.004), (-0.18, 0.200, 0.138, 0.012), (-0.30, 0.166, 0.124, 0.006),
                (-0.42, 0.142, 0.108, 0.0), (-0.50, 0.146, 0.110, 0.0)], rows, sides, 'z')
    tri, kind = diamonds(sides, rows, k)
    tri = outwards(pos, tri, np.array((0, 0, -0.2)))
    paint(m, pos, tri, np.where(kind == 1, PLUM, BLACK), 0.55 + 0.2 * noise(pos, 3, 107))
    # Brass buttons down the front, and ribs of cord across.
    line = pos.reshape(rows, sides, 3)[:, 0]
    for z in (-0.105, -0.180, -0.255, -0.330, -0.405):
        y = np.interp(-z, -line[:, 2], line[:, 1])
        b, t = ball((0, y + 0.004, z), 0.017, 7, 10)
        m.add(b, t, shade(BRASS, 0.7))
        wide = np.interp(-z, -line[:, 2], pos.reshape(rows, sides, 3)[:, 10, 0])
        for side in (-1, 1):
            a = np.linspace(0.06, 0.95, 12)
            deep = np.interp(-z, -line[:, 2], line[:, 1])
            c = np.stack([side * np.sin(a) * (wide + 0.003), np.cos(a) * (deep + 0.003), z + 0.035 * np.sin(a)], 1)
            m.add(*tube(c, np.full(12, 0.0065), np.full(12, 0.0065), 6), shade(MUSTARD, 0.6))
    return m


def hips():
    """Origin at the pelvis."""
    m = Mesh(107)
    rows, sides = 9, 32
    pos = hull([(0.16, 0.136, 0.106, 0.0), (0.08, 0.142, 0.110, 0.0), (0.0, 0.166, 0.128, 0.0), (-0.08, 0.172, 0.134, 0.0), (-0.15, 0.120, 0.100, 0.0)], rows, sides, 'z')
    tri, _ = diamonds(sides, rows, 4)
    m.add(pos, outwards(pos, tri, np.array((0, 0, 0))), shade(BLACK, 0.45 + 0.2 * noise(pos, 3, 108)))
    a = np.linspace(0, 2 * np.pi, 37)
    c = np.stack([np.sin(a) * 0.150, np.cos(a) * 0.118, 0.105 + 0.012 * np.cos(a)], 1)
    m.add(*tube(c, np.full(37, 0.012), np.full(37, 0.026), 8), shade(MUSTARD, 0.45))
    b, t = ball((0, 0.128, 0.117), (0.034, 0.014, 0.034), 8, 12)
    m.add(b, t, shade(BRASS, 0.75))
    # Coat tails: long pointed strips, short in front.
    for layer in range(2):
        count = 11
        for k in range(count):
            a = (k + 0.5 * layer) / count * 2 * np.pi
            d = np.array((np.sin(a), np.cos(a) * 0.80, 0))
            long = (0.24 + 0.17 * (1 - np.cos(a)) / 2) * (1.0 if layer else 0.80)
            line = [d * 0.148 + (0, 0, 0.095), d * (0.195 + 0.008 * layer) + (0, 0, -0.02), d * (0.230 - 0.006 * layer) + (0, 0, 0.02 - long * 0.70), d * (0.262 - 0.02 * layer) + (0, 0, 0.03 - long)]
            leaf(m, line, 0.050, 0.0065, ((PLUM, BLACK, MUSTARD) if layer == 0 else (BLACK, PLUM))[k % (3 if layer == 0 else 2)], 0.40, rings=9, up=tuple(d))
    return m


def limb(m, rows, rings, sides, colour, seed, tone=0.52):
    """A sleeve or a leg along +y: rows of (place, radius). `colour`(ring, column) gives the ramp."""
    pos = hull([(y, r, r, 0.0) for y, r in rows], rings, sides, 'y')
    n = len(pos)
    ends = np.array([[0, rows[0][0], 0], [0, rows[-1][0], 0]])
    i, j = np.meshgrid(np.arange(rings - 1), np.arange(sides), indexing='ij')
    i, j = i.ravel(), j.ravel()
    a, b = i * sides + j, i * sides + (j + 1) % sides
    tri = np.concatenate([np.stack([a, b, b + sides], 1), np.stack([a, b + sides, a + sides], 1)])
    kind = np.tile(colour(i, j), 2)
    pos = np.vstack([pos, ends])
    tri = outwards(pos, tri, np.array((0, (rows[0][0] + rows[-1][0]) / 2, 0)))
    s = np.arange(sides)
    cap = np.concatenate([np.stack([np.full(sides, n), s, (s + 1) % sides], 1), np.stack([np.full(sides, n + 1), n - sides + s, n - sides + (s + 1) % sides], 1)])
    out = np.cross(pos[cap[:, 1]] - pos[cap[:, 0]], pos[cap[:, 2]] - pos[cap[:, 0]])[:, 1] * np.repeat((-1, 1), sides) < 0
    cap[out] = cap[out][:, ::-1]
    paint(m, pos, np.vstack([tri, cap]), np.append(kind, np.full(2 * sides, BLACK)), tone + 0.2 * noise(pos, 4, seed))


def arm():
    m = Mesh(108)
    limb(m, [(-0.055, 0.050), (-0.02, 0.092), (0.06, 0.122), (0.14, 0.112), (0.20, 0.072), (0.23, 0.062), (0.35, 0.052)], 21, 24,
         lambda i, j: np.where(i < 13, np.where(j // 2 % 2, PLUM, BLACK), np.where(i % 4 < 2, BLACK, PLUM)), 109)
    ring = np.linspace(0, 2 * np.pi, 21)
    c = np.stack([np.cos(ring) * 0.068, np.full(21, 0.208), np.sin(ring) * 0.068], 1)
    m.add(*tube(c, np.full(21, 0.011), np.full(21, 0.011), 7, up=(0, 1, 0)), shade(MUSTARD, 0.55))
    return m


def forearm():
    m = Mesh(109)
    limb(m, [(-0.035, 0.040), (0.0, 0.054), (0.07, 0.057), (0.18, 0.047), (0.27, 0.040), (0.32, 0.038)], 19, 16,
         lambda i, j: np.where(i % 4 < 2, BLACK, PLUM), 110)
    # A cuff of points that opens towards the hand.
    for k in range(9):
        a = k / 9 * 2 * np.pi
        d = np.array((np.cos(a), 0, np.sin(a)))
        leaf(m, [d * 0.040 + (0, 0.205, 0), d * 0.060 + (0, 0.255, 0), d * 0.082 + (0, 0.300, 0), d * 0.112 + (0, 0.345, 0)], 0.026, 0.0055,
             MUSTARD if k % 3 == 0 else BLACK if k % 3 == 1 else PLUM, 0.45, up=tuple(d))
    c = np.stack([np.cos(np.linspace(0, 2 * np.pi, 19)) * 0.050, np.full(19, 0.205), np.sin(np.linspace(0, 2 * np.pi, 19)) * 0.050], 1)
    m.add(*tube(c, np.full(19, 0.009), np.full(19, 0.009), 7, up=(0, 1, 0)), shade(BRASS, 0.55))
    return m


def hand(side):
    """`side` 1: the right hand, -1: the left."""
    m = Mesh(110)

    def put(pos, tri, colour):
        pos = np.array(pos)
        pos[:, 2] *= side
        m.add(pos, tri if side > 0 else tri[:, ::-1], colour)

    pos, tri = tube(curve([(0, -0.03, 0), (0, 0.02, 0), (0.004, 0.07, 0.004), (0.004, 0.112, 0.008)], 9),
                    np.interp(np.linspace(0, 1, 9), (0, 0.4, 0.8, 1), (0.026, 0.040, 0.046, 0.036)), np.full(9, 0.019), 12)
    put(pos, tri, shade(BLACK, 0.45 + 0.2 * noise(pos, 6, 111)))
    #          root x, y, z    length  spread  bend
    fingers = [(0.036, 0.098, 0.006, 0.235, 0.16, 0.85), (0.013, 0.108, 0.006, 0.265, 0.04, 0.75), (-0.011, 0.104, 0.006, 0.250, -0.07, 0.90),
               (-0.033, 0.090, 0.006, 0.205, -0.22, 1.05), (0.036, 0.030, 0.010, 0.180, 0.85, 0.7)]
    for number, (x, y, z, size, spread, bend) in enumerate(fingers):
        n = 17
        t = np.linspace(0, 1, n)
        turn = bend * np.interp(t, (0, 0.3, 0.36, 0.6, 0.66, 1), (0.0, 0.10, 0.55, 0.70, 1.15, 1.45))
        step = np.stack([np.sin(spread) * np.cos(turn), np.cos(spread) * np.cos(turn), np.sin(turn)], 1) * size / (n - 1)
        line = np.array((x, y, z)) + np.vstack([np.zeros(3), np.cumsum(step[:-1], 0)])
        r = np.interp(t, (0, 0.30, 0.34, 0.60, 0.64, 0.70, 0.72, 1), (0.0125, 0.0092, 0.0122, 0.0082, 0.0106, 0.0088, 0.0086, 0.0004))
        pos, tri = tube(line, r, r, 8, up=(0.2, 0, 1))
        ring = tri.min(1) // 8
        claw = np.where(tri.max(1) < n * 8, ring >= 11, tri.max(1) == n * 8 + 1)
        pos = np.array(pos)
        pos[:, 2] *= side
        paint(m, pos, tri if side > 0 else tri[:, ::-1], np.where(claw, TOOTH, BLACK), np.where(np.append(np.repeat(t, 8), (0, 1)) > 0.68, 0.75, 0.5))
    return m


def thigh():
    m = Mesh(112)
    rows, sides = 17, 32
    pos = hull([(y, r, r, 0.0) for y, r in ((-0.06, 0.080), (0.0, 0.112), (0.10, 0.128), (0.22, 0.130), (0.34, 0.112), (0.43, 0.078), (0.50, 0.066))], rows, sides, 'y')
    pos[:, 0] *= 0.94
    pos *= (1 + 0.02 * np.sin(np.arctan2(pos[:, 2], pos[:, 0]) * 8))[:, None] ** np.array([1, 0, 1])
    tri, kind = diamonds(sides, rows, 4)
    paint(m, pos, outwards(pos, tri, np.array((0, 0.2, 0))), np.where(kind == 1, PLUM, BLACK), 0.52 + 0.2 * noise(pos, 3, 113))
    t = np.linspace(0, 2 * np.pi, 23)
    c = np.stack([np.cos(t) * 0.074, np.full(23, 0.455), np.sin(t) * 0.074], 1)
    m.add(*tube(c, np.full(23, 0.013), np.full(23, 0.013), 7, up=(0, 1, 0)), shade(MUSTARD, 0.55))
    return m


def calf():
    m = Mesh(113)
    limb(m, [(-0.05, 0.050), (0.0, 0.066), (0.10, 0.071), (0.22, 0.062), (0.36, 0.046), (0.45, 0.044), (0.50, 0.040)], 25, 18,
         lambda i, j: np.where(i % 4 < 2, BLACK, IVORY), 114, 0.42)
    return m


def foot():
    """Origin at the ankle, 0.08 above the ground."""
    m = Mesh(114)
    rows = [(-0.095, 0.012, 0.020, -0.075), (-0.080, 0.040, 0.050, -0.055), (-0.02, 0.050, 0.075, -0.030), (0.06, 0.055, 0.058, -0.047), (0.14, 0.060, 0.040, -0.065),
            (0.21, 0.050, 0.030, -0.075), (0.27, 0.034, 0.024, -0.070), (0.32, 0.024, 0.019, -0.042), (0.345, 0.017, 0.015, 0.0), (0.330, 0.012, 0.011, 0.038), (0.300, 0.007, 0.007, 0.050)]
    r = curve(rows, 33)
    pos, tri = tube(np.stack([0 * r[:, 0], r[:, 0], r[:, 3]], 1), np.maximum(r[:, 1], 0.004), np.maximum(r[:, 2], 0.004), 16, up=(0, -0.35, 1))
    flat = pos[:, 1] < 0.24
    pos[flat, 2] = np.maximum(pos[flat, 2], -0.103)
    c = middle(pos, tri)
    paint(m, pos, tri, np.where(c[:, 0] < 0, PLUM, BLACK), 0.5 + 0.18 * noise(pos, 4, 115))
    c = curve([(0.052, -0.05, -0.094), (0.062, 0.08, -0.094), (0.058, 0.17, -0.094), (0.0, 0.262, -0.090), (-0.058, 0.17, -0.094), (-0.062, 0.08, -0.094), (-0.052, -0.05, -0.094),
               (0, -0.10, -0.094), (0.052, -0.05, -0.094)], 41)
    m.add(*tube(c, np.full(41, 0.008), np.full(41, 0.010), 6), shade(MUSTARD, 0.35))
    for k in range(7):
        a = (k + 0.5) / 7 * 2 * np.pi
        d = np.array((np.sin(a), np.cos(a), 0))
        leaf(m, [d * 0.040 + (0, -0.01, 0.050), d * 0.062 + (0, -0.01, 0.040), d * 0.082 + (0, -0.01, 0.010), d * 0.094 + (0, -0.01, -0.022)], 0.026, 0.005, MUSTARD if k % 2 else BLACK, 0.4,
             rings=6, up=tuple(d * 0.6 + (0, 0, 0.8)))
    bell(m, (0, 0.288, 0.040), 0.020)
    # Drawn for an ankle 0.105 above the ground; the game has it lower.
    for pos in m.pos:
        pos[:, 2] = np.where(pos[:, 2] < 0, pos[:, 2] * 0.080 / 0.105, pos[:, 2])
    return m


# Name: the shape, and how many files it is cut into (see build.py). scripts/lib/zifir.luau knows
# these names too.
PARTS = {'zf_glow': (glow, 1), 'zf_hand_l': (lambda: hand(-1), 1), 'zf_hand_r': (lambda: hand(1), 1), 'zf_arm': (arm, 1), 'zf_fore': (forearm, 1),
         'zf_thigh': (thigh, 1), 'zf_calf': (calf, 1), 'zf_foot': (foot, 1), 'zf_ruff': (ruff, 2), 'zf_chest': (chest, 2), 'zf_hips': (hips, 2),
         'zf_mask': (mask, 4), 'zf_cowl': (cowl, 1), 'zf_horns': (horns, 2)}
