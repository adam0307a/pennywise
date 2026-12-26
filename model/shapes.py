"""The spider's parts as triangle meshes. Metres; +y is forward (along a leg), +z is up.

Sizes follow scripts/lib/gait.luau: the hips lie on a circle of 0.55 m round the body's centre,
the upper leg is 1.6 m long and the lower leg 2.1 m.
"""
import numpy as np

FEMUR, TIBIA, HIP_RADIUS, LEG_ANGLES = 1.6, 2.1, 0.55, (32, 68, 108, 146)
ABDOMEN_AT = (0.0, -0.42, 0.10)  # where the abdomen hangs on the body

# Palette places: ramps of 16 shades, dark to light.
FUR, BAND, RED, SHELL, FANG, EYE = 0, 16, 32, 48, 64, 80


def ramp(a, b, n=16):
    t = np.linspace(0, 1, n)[:, None]
    return np.rint(np.array(a) * (1 - t) + np.array(b) * t).astype(int)


def palette():
    colours = np.zeros((192, 4), np.uint8)
    colours[:] = (40, 32, 28, 255)
    for at, a, b in ((FUR, (24, 18, 16), (78, 58, 47)), (BAND, (92, 68, 50), (160, 122, 90)), (RED, (84, 10, 8), (172, 30, 18)),
                     (SHELL, (30, 22, 19), (84, 58, 44)), (FANG, (10, 8, 8), (44, 30, 26)), (EYE, (60, 8, 6), (150, 20, 14))):
        colours[at:at + 16, :3] = ramp(a, b)
    return colours.tobytes()


class Mesh:
    def __init__(self, seed):
        self.pos, self.nor, self.col, self.tri, self.n = [], [], [], [], 0
        self.rng = np.random.default_rng(seed)

    def add(self, pos, tri, col, nor=None):
        pos, tri = np.asarray(pos, float), np.asarray(tri, int)
        a, b, c = pos[tri[:, 0]], pos[tri[:, 1]], pos[tri[:, 2]]
        keep = np.linalg.norm(np.cross(b - a, c - a), axis=1) > 1e-9
        tri = tri[keep]
        if nor is None:
            nor = smooth(pos, tri)
        self.pos.append(pos)
        self.nor.append(nor)
        self.col.append(np.broadcast_to(np.asarray(col), len(pos)).astype(int))
        self.tri.append(tri + self.n)
        self.n += len(pos)
        return pos, nor

    def arrays(self):
        return [np.concatenate(x) for x in (self.pos, self.nor, self.col, self.tri)]


def smooth(pos, tri):
    """Vertex normals; vertices at the same place share one."""
    _, same = np.unique(np.round(pos, 6), axis=0, return_inverse=True)
    same = same.ravel()
    n = np.zeros((same.max() + 1, 3))
    a, b, c = pos[tri[:, 0]], pos[tri[:, 1]], pos[tri[:, 2]]
    face = np.cross(b - a, c - a)
    for k in range(3):
        np.add.at(n, same[tri[:, k]], face)
    n = n[same]
    size = np.linalg.norm(n, axis=1, keepdims=True)
    return np.where(size > 1e-12, n / np.maximum(size, 1e-12), (0, 0, 1))


def noise(p, scale, seed):
    """Smooth noise, about -1 to 1."""
    rng = np.random.default_rng(seed)
    out = np.zeros(len(p))
    for k in range(6):
        d = rng.normal(size=3)
        d /= np.linalg.norm(d)
        out += np.sin(p @ d * scale * (1 + 0.5 * k) * 2 * np.pi + rng.uniform(0, 6.3)) / (1 + 0.5 * k)
    return out / 2


def curve(points, n):
    """`n` points on a smooth curve through the given ones."""
    p = np.asarray(points, float)
    p = np.vstack([2 * p[0] - p[1], p, 2 * p[-1] - p[-2]])
    t = np.linspace(0, len(points) - 1, n)
    i = np.minimum(t.astype(int), len(points) - 2)
    u = (t - i)[:, None]
    a, b, c, d = p[i], p[i + 1], p[i + 2], p[i + 3]
    return 0.5 * (2 * b + (c - a) * u + (2 * a - 5 * b + 4 * c - d) * u ** 2 + (3 * b - a - 3 * c + d) * u ** 3)


def tube(centres, wide, high, sides, up=(0, 0, 1), square=1.0):
    """A closed tube round a line of points. Returns points and triangles; the last two are the ends."""
    c = np.asarray(centres, float)
    along = np.gradient(c, axis=0)
    along /= np.linalg.norm(along, axis=1, keepdims=True)
    side = np.cross(along, np.broadcast_to(np.asarray(up, float), c.shape))
    side /= np.linalg.norm(side, axis=1, keepdims=True)
    top = np.cross(side, along)
    a = np.arange(sides) / sides * 2 * np.pi
    x, z = np.cos(a), np.sin(a)
    x, z = np.sign(x) * np.abs(x) ** square, np.sign(z) * np.abs(z) ** square
    wide, high = np.asarray(wide)[:, None, None], np.asarray(high)[:, None, None]
    p = c[:, None] + side[:, None] * x[None, :, None] * wide + top[:, None] * z[None, :, None] * high
    n = len(c)
    pos = np.vstack([p.reshape(-1, 3), c[0], c[-1]])
    tri = []
    for i in range(n - 1):
        for j in range(sides):
            q, r = i * sides + j, i * sides + (j + 1) % sides
            tri += [(q, r + sides, r), (q, q + sides, r + sides)]
    for j in range(sides):
        k = (j + 1) % sides
        tri += [(n * sides, j, k), (n * sides + 1, (n - 1) * sides + k, (n - 1) * sides + j)]
    tri = np.array(tri)
    # Whichever way the frame came out, triangles must face outwards.
    a, b, d = pos[tri[:, 0]], pos[tri[:, 1]], pos[tri[:, 2]]
    middle = np.repeat(c[:-1] + c[1:], 2 * sides, axis=0) / 2
    out = ((np.cross(b - a, d - a)) * ((a + b + d) / 3)[:]).sum(1)[:len(middle)] - (np.cross(b - a, d - a)[:len(middle)] * middle).sum(1)
    if out.sum() < 0:
        tri = tri[:, ::-1]
    return pos, tri


def ball(centre, r, rings=8, sides=12):
    t = np.linspace(0.02, np.pi - 0.02, rings)
    r = np.broadcast_to(np.asarray(r, float), 3)
    c = np.asarray(centre, float) + np.stack([0 * t, -np.cos(t) * r[1], 0 * t], 1)
    return tube(c, np.sin(t) * r[0], np.sin(t) * r[2], sides)


def shade(at, value):
    """A palette place: value 0..1 on the ramp that starts at `at`."""
    return at + np.clip(np.rint(np.asarray(value) * 15), 0, 15).astype(int)


def hair(mesh, pos, nor, tri, count, length, lean, colour, thick=0.007, where=None):
    """Bristles standing on a surface, leaning towards `lean`, lit like the surface under them."""
    rng = mesh.rng
    a, b, c = pos[tri[:, 0]], pos[tri[:, 1]], pos[tri[:, 2]]
    area = np.linalg.norm(np.cross(b - a, c - a), axis=1)
    if where is not None:
        area = area * where((a + b + c) / 3)
    pick = rng.choice(len(tri), count, p=area / area.sum())
    u, v = rng.random(count), rng.random(count)
    swap = u + v > 1
    u[swap], v[swap] = 1 - u[swap], 1 - v[swap]
    root = a[pick] + (b - a)[pick] * u[:, None] + (c - a)[pick] * v[:, None]
    n = nor[tri[pick, 0]]
    d = n + np.asarray(lean) + rng.normal(0, 0.22, (count, 3))
    d /= np.linalg.norm(d, axis=1, keepdims=True)
    size = length * rng.uniform(0.55, 1.25, count)[:, None]
    side = np.cross(d, (0.31, 0.52, 0.79))
    side /= np.linalg.norm(side, axis=1, keepdims=True)
    other = np.cross(d, side)
    p = np.empty((count, 4, 3))
    for k in range(3):
        w = k * 2 * np.pi / 3
        p[:, k] = root - d * 0.01 + (side * np.cos(w) + other * np.sin(w)) * thick
    p[:, 3] = root + d * size
    base = np.arange(count)[:, None] * 4
    tris = np.concatenate([base + [k, (k + 1) % 3, 3] for k in range(3)])
    normals = np.repeat(n[:, None] + d[:, None] * 0.35, 4, axis=1).reshape(-1, 3)
    normals /= np.linalg.norm(normals, axis=1, keepdims=True)
    tone = np.repeat(colour + rng.integers(0, 7, count), 4)
    mesh.add(p.reshape(-1, 3), tris, tone, normals)


def body_part(mesh, rows, rings, sides, wave, seed, square=1.0):
    """Rows of (y, half width, height above, height below, z), smoothed into a lumpy hull."""
    r = curve(rows, rings)
    r[:, 1:4] = np.maximum(r[:, 1:4], 0.01)
    c = np.stack([0 * r[:, 0], r[:, 0], r[:, 4]], 1)
    pos, tri = tube(c, r[:, 1], np.ones(rings), sides, square=square)
    z = pos[:-2, 2] - np.repeat(r[:, 4], sides)
    pos[:-2, 2] = np.repeat(r[:, 4], sides) + np.where(z > 0, z * np.repeat(r[:, 2], sides), z * np.repeat(r[:, 3], sides))
    n = smooth(pos, tri)
    pos = pos + n * (noise(pos, 1.1, seed) * wave)[:, None]
    return pos, tri


def head():
    m = Mesh(1)
    rows = [(-0.62, 0.10, 0.08, 0.06, 0.02), (-0.50, 0.36, 0.22, 0.17, 0.02), (-0.20, 0.55, 0.30, 0.22, 0.02), (0.12, 0.56, 0.34, 0.23, 0.03),
            (0.42, 0.47, 0.37, 0.22, 0.05), (0.70, 0.38, 0.36, 0.20, 0.07), (0.90, 0.29, 0.27, 0.16, 0.09), (1.00, 0.10, 0.08, 0.05, 0.10)]
    pos, tri = body_part(m, rows, 34, 40, 0.012, 11, 0.92)
    # The groove in the middle of the shield, with furrows running out from it.
    dx, dy = pos[:, 0], pos[:, 1] + 0.10
    angle, far = np.arctan2(dx, dy), np.hypot(dx, dy)
    top = pos[:, 2] > 0.12
    furrow = np.cos(angle * 8) * np.clip(far / 0.45, 0, 1) * np.clip((0.62 - far) / 0.2, 0, 1)
    pos[:, 2] -= top * (0.07 * np.exp(-(far / 0.10) ** 2) + 0.018 * (1 - furrow) * np.clip((0.6 - far) / 0.3, 0, 1))
    tone = 0.30 + 0.22 * noise(pos, 2.2, 12) + 0.30 * furrow * top - 0.25 * (pos[:, 2] < 0)
    p, n = m.add(pos, tri, shade(SHELL, tone))
    hair(m, p, n, tri, 400, 0.08, (0, 0.55, 0.1), FUR + 6, 0.005, lambda q: 0.25 + (np.abs(q[:, 0]) > 0.3) + (q[:, 2] < 0.05))
    for side in (-1, 1):
        for i, deg in enumerate(LEG_ANGLES):
            a = np.radians(deg)
            d = np.array([side * np.sin(a), np.cos(a), 0])
            c = curve([d * 0.26 + (0, 0, -0.06), d * 0.42 + (0, 0, -0.04), d * 0.56, d * 0.66 + (0, 0, 0.01)], 7)
            r = np.interp(np.linspace(0, 1, 7), (0, 0.4, 0.75, 1), (0.13, 0.165, 0.15, 0.05))
            pos, tri = tube(c, r, r, 12)
            p, n = m.add(pos, tri, shade(FUR, 0.45 + 0.3 * noise(pos, 3, 20 + i)))
            hair(m, p, n, tri, 26, 0.075, d * 0.5, FUR + 7, 0.005)
        # Jaws and fangs.
        c = curve([(side * 0.15, 0.78, 0.02), (side * 0.165, 0.98, -0.02), (side * 0.17, 1.10, -0.18), (side * 0.155, 1.12, -0.40)], 11)
        r = np.interp(np.linspace(0, 1, 11), (0, 0.35, 0.8, 1), (0.10, 0.155, 0.13, 0.06))
        pos, tri = tube(c, r, r * 1.05, 15)
        p, n = m.add(pos, tri, shade(SHELL, 0.22 + 0.25 * noise(pos, 3, 31)))
        hair(m, p, n, tri, 60, 0.075, (0, 0.25, -0.6), BAND + 1, 0.005)
        c = curve([(side * 0.15, 1.13, -0.36), (side * 0.15, 1.17, -0.50), (side * 0.12, 1.10, -0.64), (side * 0.08, 0.97, -0.71)], 14)
        r = np.linspace(1, 0, 14) ** 0.8 * 0.052 + 0.002
        pos, tri = tube(c, r, r, 12, up=(1, 0, 0))
        m.add(pos, tri, shade(FANG, np.linspace(0.7, 0.0, len(pos))))
        # Feelers, beside the jaws.
        c = curve([(side * 0.27, 0.72, -0.05), (side * 0.40, 1.02, 0.12), (side * 0.47, 1.30, 0.13), (side * 0.45, 1.50, -0.10), (side * 0.40, 1.58, -0.38)], 21)
        t = np.linspace(0, 1, 21)
        r = np.interp(t, (0, 0.2, 0.42, 0.5, 0.75, 0.93, 1), (0.085, 0.085, 0.06, 0.075, 0.055, 0.065, 0.02))
        pos, tri = tube(c, r, r, 10, up=(0, 0.3, 1))
        band = np.repeat(np.exp(-((t - 0.46) / 0.06) ** 2) + np.exp(-((t - 0.80) / 0.05) ** 2), 10)
        p, n = m.add(pos, tri, np.where(np.append(band, (0, 0)) > 0.5, shade(BAND, 0.4), shade(FUR, 0.4 + 0.3 * noise(pos, 3, 41))))
        hair(m, p, n, tri, 85, 0.085, (0, 0.5, -0.1), FUR + 8, 0.005)
    return m


EYES = [(0.105, 0.965, 0.21, 0.075), (0.235, 0.905, 0.19, 0.052), (0.115, 0.895, 0.345, 0.05), (0.265, 0.76, 0.33, 0.047)]


def eyes():
    m = Mesh(2)
    for side in (-1, 1):
        for x, y, z, r in EYES:
            pos, tri = ball((side * x, y, z), r, 9, 14)
            m.add(pos, tri, shade(EYE, 0.5))
    return m


def abdomen():
    m = Mesh(3)
    rows = [(0.06, 0.07, 0.07, 0.07, 0.0), (-0.06, 0.20, 0.20, 0.16, 0.04), (-0.35, 0.60, 0.56, 0.42, 0.10), (-0.75, 0.82, 0.76, 0.54, 0.15),
            (-1.15, 0.86, 0.80, 0.55, 0.17), (-1.55, 0.70, 0.66, 0.45, 0.15), (-1.88, 0.38, 0.40, 0.28, 0.10), (-2.05, 0.10, 0.12, 0.10, 0.06)]
    pos, tri = body_part(m, rows, 46, 46, 0.022, 51)
    x, y, z = pos.T
    up = np.clip((z - 0.45) / 0.25, 0, 1)
    tone = 0.34 + 0.26 * noise(pos, 1.6, 52) + 0.10 * noise(pos, 5, 53)
    colour = shade(FUR, tone)
    # Pale chevrons down the back, and a red mark like two flames that meet.
    s = np.abs(x)
    chevron = (np.sin((y - s * 0.55) * 2 * np.pi / 0.36) > 0.62) & (s > 0.16) & (s < 0.60) & (y < -0.35) & (y > -1.75) & (up > 0)
    colour = np.where(chevron, shade(BAND, 0.25 + 0.3 * noise(pos, 3, 54)), colour)
    t = -y
    width = np.where(t < 1.0, 0.05 + 0.21 * np.clip((1.0 - t) / 0.55, 0, 1), 0.05 + 0.18 * np.clip((t - 1.0) / 0.45, 0, 1)) + 0.02 * noise(pos, 4, 55)
    mark = (s < width) & (t > 0.40) & (t < 1.55) & (up > 0)
    colour = np.where(mark, shade(RED, 0.55 + 0.35 * noise(pos, 4, 56)), colour)
    p, n = m.add(pos, tri, colour)
    hair(m, p, n, tri, 760, 0.11, (0, -0.75, 0.05), FUR + 5, 0.006)
    hair(m, p, n, tri, 150, 0.18, (0, -0.55, 0.1), BAND + 2, 0.006)
    for side in (-1, 1):
        for x0, z0, size in ((0.07, 0.06, 1.0), (0.05, -0.04, 0.75)):
            c = curve([(side * x0, -1.95, z0), (side * x0 * 1.5, -2.10, z0 - 0.01), (side * x0 * 1.7, -2.24 * (0.96 + 0.04 * size), z0 - 0.03)], 8)
            r = np.interp(np.linspace(0, 1, 8), (0, 0.6, 1), (0.06, 0.045, 0.012)) * size
            m.add(*tube(c, r, r, 10), shade(FUR, 0.7))
    return m


def leg_part(m, line, t, radius, sides, bands, seed, count, length, high=1.0):
    n = 32
    c = curve(line, n)
    u = np.linspace(0, 1, n)
    r = np.interp(u, t, radius)
    pos, tri = tube(c, r, r * high, sides)
    level = np.append(np.repeat(u, sides), (0, 1))
    tone = shade(FUR, 0.36 + 0.28 * noise(pos, 3.2, seed))
    for middle, half in bands:
        tone = np.where(np.abs(level - middle) < half + 0.006 * noise(pos, 6, seed + 1), shade(BAND, 0.35 + 0.35 * noise(pos, 4, seed + 2)), tone)
    p, nor = m.add(pos, tri, tone)
    hair(m, p, nor, tri, count, length, (0, 0.6, 0), FUR + 6, 0.005)
    hair(m, p, nor, tri, count // 8, length * 2.1, (0, 0.45, 0.1), FUR + 1, 0.006)


def femur():
    m = Mesh(4)
    leg_part(m, [(0, 0, 0), (0, 0.4, 0.035), (0, 0.9, 0.05), (0, 1.3, 0.03), (0, FEMUR, 0)],
             (0, 0.05, 0.11, 0.16, 0.45, 0.80, 0.94, 1), (0.10, 0.125, 0.115, 0.118, 0.155, 0.118, 0.10, 0.085), 14, ((0.13, 0.025), (0.90, 0.06)), 61, 250, 0.09, 1.12)
    return m


def tibia():
    m = Mesh(5)
    y = TIBIA
    leg_part(m, [(0, -0.03, 0), (0, 0.4, 0.03), (0, 1.0, 0.025), (0, 1.6, 0.005), (0, y - 0.05, 0)],
             (0, 0.03, 0.09, 0.16, 0.20, 0.35, 0.54, 0.575, 0.62, 0.84, 0.865, 0.9, 1),
             (0.05, 0.105, 0.125, 0.10, 0.088, 0.108, 0.072, 0.076, 0.064, 0.044, 0.048, 0.040, 0.026), 12,
             ((0.19, 0.03), (0.55, 0.035), (0.855, 0.022)), 71, 270, 0.08)
    for side in (-1, 1):
        c = curve([(side * 0.012, y - 0.07, 0), (side * 0.03, y - 0.01, 0.012), (side * 0.034, y + 0.03, -0.012)], 7)
        r = np.linspace(0.016, 0.002, 7)
        m.add(*tube(c, r, r, 6), shade(FANG, 0.1))
    return m


# Name: the shape, and how many files it is cut into (see build.py). scripts/lib/body.luau knows
# these names too.
PARTS = {'gs_eyes': (eyes, 1), 'gs_femur': (femur, 1), 'gs_tibia': (tibia, 1), 'gs_head': (head, 5), 'gs_abdomen': (abdomen, 4)}
