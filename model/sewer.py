"""The room under the road where those who were pulled down stand and stare. Metres; +z up.

A round brick hall: eight equal pieces of floor, wall and dome, each made once and lying ahead (+y) of
the middle, ribs over their seams, a ring of green water in the floor, a shaft in the middle of the
dome, candles, and in the middle three lights that go round each other over everybody's heads.
scripts/lib/lair.luau knows the sizes below and puts everything in its place.
"""
import numpy as np

from manhole import around
from shapes import Mesh, ball, noise, ramp, shade, tube
from zifir import middle, outwards

BRICK, MORTAR, STONE, MOSS, IRON, RUST, WAX, WATER, LIGHT, FLAME, BLACK, DAY = range(0, 192, 16)
ROOM, WALL, RISE, HOLE = 7.0, 3.2, 3.0, 0.9  # radius, height of the wall, of the dome over it, radius of the shaft
POOL = (4.6, 5.6)  # the ring of water, from here to there
SECTOR = np.pi / 4
ORBIT = 0.7  # how far the three lights are from the middle between them
# The game looks for an object where its shape is, not where its origin is (its log of 2026-12-26: it never
# found sw_sky, whose shape was 8 m above its origin; nor the pillar and arch while they were one part, 6.3 m
# high. The highest that was found is 3.7 m). So the origin of each part lies in the middle of its
# shape: here, seen from the middle of the floor. The same numbers are in scripts/lib/lair.luau.
MIDDLE = {'sw_wall': (0, 6.8, 1.45), 'sw_mouth': (0, 8.1, 1.45), 'sw_bars': (0, 8.1, 1.45), 'sw_dome': (0, 4.1, 4.85), 'sw_pillar': (0, 6.85, 1.64), 'sw_arch': (0, 5.2, 5.1),
          'sw_floor': (0, 3.65, -0.3), 'sw_shaft': (0, 0, 7.1), 'sw_sky': (0, 0, 8.1)}
MOUTH, SILL = 1.05, 0.25  # a tunnel's radius, and how high its lowest point is


def palette():
    colours = np.zeros((192, 4), np.uint8)
    colours[:, 3] = 255
    for at, a, b in ((BRICK, (22, 13, 10), (150, 92, 68)), (MORTAR, (8, 8, 8), (62, 58, 52)), (STONE, (20, 20, 20), (138, 134, 124)), (MOSS, (10, 16, 7), (74, 98, 44)),
                     (IRON, (10, 10, 11), (92, 92, 94)), (RUST, (28, 15, 9), (138, 78, 44)), (WAX, (90, 74, 50), (226, 208, 168)), (WATER, (3, 12, 8), (40, 98, 62)),
                     (LIGHT, (170, 120, 70), (255, 246, 226)), (FLAME, (200, 90, 20), (255, 232, 150)), (BLACK, (0, 0, 0), (8, 8, 9)), (DAY, (70, 100, 120), (214, 236, 250))):
        colours[at:at + 16, :3] = ramp(a, b)
    return colours.tobytes()


def dome(t):
    """Radius and height of the dome, `t` from 0 at the wall to 1 at the shaft."""
    a = np.asarray(t) * np.arccos(HOLE / ROOM)
    return ROOM * np.cos(a), WALL + RISE * np.sin(a) / np.sin(np.arccos(HOLE / ROOM))


def on(r, a, z):
    """A place at the angle `a` to the right of straight ahead."""
    return np.stack(np.broadcast_arrays(r * np.sin(a), r * np.cos(a), z), -1)


def sheet(m, grid, col, normals=None, side=None):
    """A sheet of n by k points. It is seen from the side the `normals` point to, one for each point, or `side`, one for all."""
    n, k = grid.shape[:2]
    i, j = [q.ravel() for q in np.meshgrid(np.arange(n - 1), np.arange(k - 1), indexing='ij')]
    a, b, c, d = i * k + j, i * k + j + 1, (i + 1) * k + j + 1, (i + 1) * k + j
    pos, tri = grid.reshape(-1, 3), np.concatenate([np.stack([a, b, c], 1), np.stack([a, c, d], 1)])
    face = np.cross(pos[tri[:, 1]] - pos[tri[:, 0]], pos[tri[:, 2]] - pos[tri[:, 0]])
    if normals is not None:
        normals = np.broadcast_to(normals, grid.shape).reshape(-1, 3)
        side = normals[tri].mean(1)
    tri = np.where(((face * side).sum(1) < 0)[:, None], tri[:, ::-1], tri)
    m.add(pos, tri, np.broadcast_to(col, grid.shape[:2]).ravel(), normals)


def bricks(m, rows, place, inward, long, wide, tone, keep=None, colour=BRICK, gap=0.014):
    """Rows of bricks on a bent surface. `rows`: (low, high) places along it; `place(u, a)`: a point; `wide(u)`: metres
    from the middle to the edge there; `tone(p)`: how light the brick at p is; `keep(p)`: whether there is one."""
    for k, (lo, hi) in enumerate(rows):
        half = wide((lo + hi) / 2)
        count = max(1, int(round(2 * half / long)))
        cuts = np.linspace(-1, 1, count + 1)
        if k % 2 and count > 1:
            cuts = np.concatenate([[-1], (cuts[:-1] + cuts[1:]) / 2, [1]])
        for a, b in zip(cuts[:-1], cuts[1:]):
            g = gap / 2 / half
            e = gap / 2 / np.linalg.norm(place(hi, 0) - place(lo, 0)) * (hi - lo)
            q = np.array([place(u, s * SECTOR / 2) for u, s in ((lo + e, a + g), (lo + e, b - g), (hi - e, b - g), (hi - e, a + g))])
            p = q.mean(0)
            if keep is not None and not keep(p):
                continue
            n = inward(p)
            q = q + n * (0.012 + 0.016 * m.rng.random())
            tilt = n + m.rng.normal(0, 0.055, 3)
            tilt /= np.linalg.norm(tilt)
            t = np.array([[0, 1, 2], [0, 2, 3]])
            if np.cross(q[1] - q[0], q[2] - q[0]) @ n < 0:
                t = t[:, ::-1]
            mossy = noise(p[None], 0.33, 7)[0] + 0.45 * m.rng.normal() - 0.55 * p[2] > 0.25
            lit = tone(p) * (0.72 + 0.5 * m.rng.random())
            m.add(q, t, shade(MOSS if mossy else colour, np.clip(lit + m.rng.normal(0, 0.03, 4), 0, 1)), np.tile(tilt, (4, 1)))


def towards_axis(p):
    return np.array((-p[0], -p[1], 0)) / np.hypot(p[0], p[1])


def damp(p):
    """The wall is darker near the floor and where water runs down it."""
    a = np.arctan2(p[0], p[1])
    return 0.60 - 0.16 * np.exp(-p[2] / 0.5) + 0.10 * noise(np.array([[a * 7, 0, p[2] * 0.25]]), 0.5, 3)[0]


def wall_back(m, keep):
    a = np.linspace(-1, 1, 33) * SECTOR / 2
    z = np.linspace(-0.3, WALL + 0.02, 15)
    grid = on(ROOM + 0.02, a[None], z[:, None])
    n, k = grid.shape[:2]
    i, j = [q.ravel() for q in np.meshgrid(np.arange(n - 1), np.arange(k - 1), indexing='ij')]
    p, q, r, s = i * k + j, i * k + j + 1, (i + 1) * k + j + 1, (i + 1) * k + j
    tri = np.concatenate([np.stack([p, r, q], 1), np.stack([p, s, r], 1)])
    pos = grid.reshape(-1, 3)
    tri = tri[keep(middle(pos, tri))]
    inward = -pos * (1, 1, 0) / ROOM
    m.add(pos, tri if np.cross(*(pos[tri[0, 1:]] - pos[tri[0, 0]])) @ inward[tri[0, 0]] > 0 else tri[:, ::-1], shade(MORTAR, 0.30 + 0.1 * noise(pos, 0.8, 11)), inward)
    # Seen from outside it is closed too, so that no daylight gets in.
    a, z = np.linspace(-1, 1, 5) * SECTOR / 2 * 1.02, np.linspace(-0.4, WALL + 0.1, 3)
    back = on(ROOM + 0.35, a[None], z[:, None])
    sheet(m, back, MORTAR, on(1.0, a[None], 0 * z[:, None]))


def rows(length, high):
    n = int(round(length / high))
    return list(zip(np.linspace(0, 1, n + 1)[:-1], np.linspace(0, 1, n + 1)[1:]))


def pipe(m, line, r, sides, colour, tone, seed, n=None):
    c = np.asarray(line, float)
    pos, tri = tube(c, np.full(len(c), r), np.full(len(c), r), sides, up=(0.013, 0.021, 1) if abs(c[-1] - c[0])[2] < 1 else (0.3, 1, 0.01))
    m.add(pos, tri, np.where(noise(pos, 1.6, seed) > 0.35, shade(RUST, tone + 0.2 * noise(pos, 5, seed + 1)), shade(colour, tone + 0.15 * noise(pos, 3, seed + 2))))


def wall():
    """Plain, with two pipes along it and slime that has run down."""
    m = Mesh(500)
    everything = lambda p: np.full(len(p), True)
    wall_back(m, everything)
    bricks(m, rows(1.0 * WALL, 0.168), lambda u, a: on(ROOM, a, u * WALL), towards_axis, 0.44, lambda u: ROOM * SECTOR / 2, damp)
    a = np.linspace(-1, 1, 13) * SECTOR / 2
    for z, r, out, seed in ((2.62, 0.105, 0.20, 21), (2.36, 0.06, 0.16, 31)):
        pipe(m, on(ROOM - out, a, z), r, 9, IRON, 0.45, seed)
        for at in (-0.30, 0.13):
            c = on(ROOM - out, np.array([at - 0.013, at - 0.012, at + 0.012, at + 0.013]), z)
            m.add(*tube(c, np.array((0.4, 1.45, 1.45, 0.4)) * r, np.array((0.4, 1.45, 1.45, 0.4)) * r, 10, up=(0.013, 0.021, 1)), shade(RUST, 0.5))
    for k in range(9):
        at, long = m.rng.uniform(-0.36, 0.36), m.rng.uniform(0.5, 1.7)
        t = np.linspace(0, 1, 7)
        z = m.rng.uniform(1.4, 2.5) - long * t
        wide = m.rng.uniform(0.02, 0.05) * np.array((0.5, 1.2, 1, 0.8, 0.7, 0.9, 0.2))
        m.add(*tube(on(ROOM - 0.035, at + 0.004 * np.sin(5 * t + k), z), wide, np.full(7, 0.012), 5, up=(0.01, 1, 0.02)), shade(MOSS, 0.12 + 0.2 * m.rng.random()))
    return m


def tunnel(barred):
    """A piece of wall with the mouth of a sewer pipe in it."""
    m = Mesh(510 + barred)
    high = SILL + MOUTH
    # How far a point is from the middle of the mouth, along the wall.
    def off(p):
        p = np.atleast_2d(p)
        return np.hypot(np.arctan2(p[:, 0], p[:, 1]) * ROOM, p[:, 2] - high)
    wall_back(m, lambda p: off(p) > MOUTH + 0.02)
    bricks(m, rows(1.0 * WALL, 0.168), lambda u, a: on(ROOM, a, u * WALL), towards_axis, 0.44, lambda u: ROOM * SECTOR / 2, damp, keep=lambda p: off(p)[0] > MOUTH + 0.24)
    # A ring of stones round the mouth.
    count = 22
    for k in range(count):
        a0, a1 = (np.array((k, k + 1)) + np.array((0.06, -0.06))) / count * 2 * np.pi
        lit = 0.42 + 0.3 * m.rng.random()
        out = ROOM - 0.10 - 0.03 * m.rng.random()
        def at(r, a, y):
            x = r * np.cos(a)
            return np.array((x, np.sqrt(ROOM ** 2 - x ** 2) - (ROOM - y), high + r * np.sin(a)))
        front = [at(MOUTH - 0.02, a0, out), at(MOUTH + 0.27, a0, out), at(MOUTH + 0.27, a1, out), at(MOUTH - 0.02, a1, out)]
        rear = [at(MOUTH - 0.02, a0, ROOM + 0.2), at(MOUTH + 0.27, a0, ROOM + 0.05), at(MOUTH + 0.27, a1, ROOM + 0.05), at(MOUTH - 0.02, a1, ROOM + 0.2)]
        for f in ((0, 1, 2, 3), (4, 5, 1, 0), (5, 6, 2, 1), (6, 7, 3, 2), (7, 4, 0, 3)):
            q = np.array([(front + rear)[v] for v in f])
            t = outwards(q, np.array([[0, 1, 2], [0, 2, 3]]), np.array(front + rear).mean(0))
            m.add(q, t, shade(STONE, lit * (1 if f[0] == 0 else 0.6)))
    # The pipe behind it goes off into the dark.
    y = np.array((ROOM - 0.05, ROOM + 0.4, ROOM + 0.9, ROOM + 1.5, ROOM + 2.3, ROOM + 3.2))
    a = np.linspace(0, 2 * np.pi, 29)
    grid = np.stack(np.broadcast_arrays(MOUTH * np.cos(a)[None], y[:, None], high + MOUTH * np.sin(a)[None]), -1)
    lit = np.interp(y, (ROOM, ROOM + 2.0), (0.45, 0.0))[:, None] * (0.8 + 0.4 * noise(grid.reshape(-1, 3), 1.1, 41).reshape(grid.shape[:2]))
    inward = np.stack(np.broadcast_arrays(-np.cos(a)[None], 0 * y[:, None], -np.sin(a)[None]), -1)
    sheet(m, grid, np.where(lit > 0.03, np.where(a[None] > np.pi, shade(MOSS, lit), shade(STONE, lit)), BLACK), inward)
    sheet(m, grid + (grid - (0, 0, high)) * (0.12, 0, 0.12), BLACK, -inward)
    end = np.stack([MOUTH * 1.05 * np.cos(a[:-1]), np.full(28, y[-1]), high + MOUTH * 1.05 * np.sin(a[:-1])], 1)
    m.add(end, np.stack([np.zeros(26, int), np.arange(1, 27), np.arange(2, 28)], 1), BLACK)
    if barred:
        for x in np.linspace(-0.78, 0.78, 6):
            h = np.sqrt(MOUTH ** 2 - x ** 2) + 0.03
            pipe(m, [(x, ROOM + 0.12, high + h * s) for s in (-1, -0.35, 0.35, 1)], 0.030, 7, IRON, 0.55, 50 + int(x * 9))
        for z in (-0.42, 0.42):
            h = np.sqrt(MOUTH ** 2 - z ** 2) + 0.03
            pipe(m, [(h * s, ROOM + 0.10, high + z) for s in (-1, -0.35, 0.35, 1)], 0.026, 7, IRON, 0.5, 70 + int(z * 9))
    # What still trickles out of it.
    t = np.linspace(0, 1, 9)
    for k in range(5):
        x, wide = m.rng.uniform(-0.3, 0.3), m.rng.uniform(0.03, 0.07)
        line = np.stack([x + 0.03 * np.sin(6 * t + k), np.interp(t, (0, 0.25, 0.4, 1), (ROOM + 0.3, ROOM - 0.12, ROOM - 0.17, ROOM - 0.12)),
                         np.interp(t, (0, 0.25, 0.4, 1), (SILL + 0.03, SILL + 0.02, SILL - 0.06, 0.01))], 1)
        m.add(*tube(line, wide * np.array((0.8, 1, 1, 0.9, 0.8, 0.8, 0.9, 1.2, 1.7)), np.full(9, 0.014), 5, up=(0.01, 0.6, 1)), shade(MOSS, 0.3 + 0.25 * m.rng.random()))
    return m


def vault():
    """An eighth of the dome."""
    m = Mesh(520)
    t, a = np.linspace(0, 1, 13), np.linspace(-1, 1, 9) * SECTOR / 2
    r, z = dome(t)
    grid = on(r[:, None], a[None], z[:, None])
    inward = -(grid - (0, 0, WALL - 0.6))
    inward /= np.linalg.norm(inward, axis=2, keepdims=True)
    # Its flat pieces are bigger than the bricks, so it lies a little behind them.
    sheet(m, grid - inward * 0.03, shade(MORTAR, 0.28 + 0.1 * noise(grid.reshape(-1, 3), 0.8, 13)).reshape(grid.shape[:2]), inward)
    sheet(m, grid - inward * 0.35, MORTAR, -inward)

    def look(p):
        d = np.array((0, 0, WALL - 0.6)) - p
        return d / np.linalg.norm(d)
    long = np.linalg.norm(np.diff(np.stack([r, z], 1), axis=0), axis=1).sum()
    bricks(m, rows(long, 0.205), lambda u, a: on(dome(u)[0], a, dome(u)[1]), look, 0.46, lambda u: dome(u)[0] * SECTOR / 2, lambda p: 0.50 + 0.10 * noise(p[None], 0.4, 5)[0] - 0.12 * (np.hypot(p[0], p[1]) < 1.6))
    # Roots and slime hang down from it.
    for k in range(10):
        u, b = m.rng.uniform(0.25, 0.95), m.rng.uniform(-0.36, 0.36)
        x, y, z0 = on(dome(u)[0], b, dome(u)[1])
        s = np.linspace(0, 1, 6)
        line = np.stack([x + 0.05 * np.sin(4 * s + k), y + 0.05 * np.cos(3 * s + k), z0 + 0.03 - m.rng.uniform(0.25, 0.8) * s], 1)
        m.add(*tube(line, m.rng.uniform(0.008, 0.018) * np.array((1.6, 1.1, 0.9, 0.7, 0.5, 0.15)), m.rng.uniform(0.008, 0.018) * np.array((1.6, 1.1, 0.9, 0.7, 0.5, 0.15)), 4, up=(0.2, 1, 0.01)), shade(MOSS if k % 3 else MORTAR, 0.3 + 0.2 * m.rng.random()))
    return m


def rib(arch):
    """A pillar, or the stone arch it carries, over the seam between two pieces, straight ahead."""
    m = Mesh(530 + arch)
    def block(q, lit):
        faces = np.array([(0, 1, 2, 3), (4, 5, 1, 0), (5, 6, 2, 1), (6, 7, 3, 2), (7, 4, 0, 3)])
        for f in faces:
            p = q[f]
            m.add(p, outwards(p, np.array([[0, 1, 2], [0, 2, 3]]), q.mean(0)), shade(STONE, np.clip(lit * (1 if f[0] == 0 else 0.62) + m.rng.normal(0, 0.03, 4), 0, 1)))

    def course(w, deep, low, high, lit, bottom, top):
        """A stone `w` wide between two places on the wall or dome, each a point and the way inwards."""
        (p, n), (q, k) = bottom, top
        x = np.array((w / 2, 0, 0))
        front = [p + n * deep * low - x, p + n * deep * low + x, q + k * deep * high + x, q + k * deep * high - x]
        block(np.array(front + [p - n * 0.1 - x, p - n * 0.1 + x, q - k * 0.1 + x, q - k * 0.1 - x]), lit)

    south = np.array((0, -1.0, 0))
    for lo, hi, w, deep in () if arch else ((0, 0.30, 0.66, 0.36), (0.30, 0.42, 0.56, 0.30), (0.43, 0.95, 0.44, 0.22), (0.96, 1.46, 0.44, 0.22), (1.47, 2.02, 0.44, 0.22), (2.03, 2.56, 0.44, 0.22), (2.57, 2.96, 0.44, 0.22),
                            (2.97, 3.10, 0.56, 0.30), (3.10, 3.28, 0.66, 0.36)):
        course(w, deep, 1, 1, 0.44 + 0.22 * m.rng.random(), (np.array((0, ROOM, lo)), south), (np.array((0, ROOM, hi)), south))
    t = np.linspace(0.02, 0.985, 21)
    for lo, hi in zip(t[:-1], t[1:]) if arch else ():
        def spot(u):
            r, z = dome(u)
            p = np.array((0, r, z))
            d = np.array((0, 0, WALL - 0.6)) - p
            return p, d / np.linalg.norm(d)
        course(0.34 - 0.12 * lo, 0.17, 1, 1, 0.38 + 0.24 * m.rng.random(), spot(lo + 0.002), spot(hi - 0.002))
    return m


def floor():
    """An eighth of the floor: slabs, and the channel for the water."""
    m = Mesh(540)
    a = np.linspace(-1, 1, 9) * SECTOR / 2
    # What lies between and under the slabs, down into the channel and up again.
    profile = np.array([(0.0, -0.02), (POOL[0], -0.02), (POOL[0] + 0.02, -0.5), (POOL[1] - 0.02, -0.5), (POOL[1], -0.02), (ROOM + 0.1, -0.02)])
    grid = on(profile[:, :1], a[None], profile[:, 1:])
    sheet(m, grid, shade(MORTAR, 0.22), side=np.array((0, 0, 1.0)))
    under = on(np.array((0.0, ROOM + 0.3))[:, None], a[None], np.full((2, 1), -0.62))
    sheet(m, under, MORTAR, side=np.array((0, 0, -1.0)))
    rings = [(0.0, 0.9), (0.9, 1.75), (1.75, 2.6), (2.6, 3.4), (3.4, 4.12), (4.12, POOL[0] + 0.03), (POOL[1] - 0.03, 6.1), (6.1, 6.62), (6.62, ROOM + 0.02)]
    for k, (lo, hi) in enumerate(rings):
        edge = k in (5, 6)
        count = 1 if hi < 1 else max(1, int(round((lo + hi) / 2 * SECTOR / (0.52 if edge else 0.85))))
        cuts = np.linspace(-1, 1, count + 1)
        if k % 2 and count > 1:
            cuts = np.concatenate([[-1], (cuts[:-1] + cuts[1:]) / 2, [1]])
        for c0, c1 in zip(cuts[:-1], cuts[1:]):
            g = 0.012 / max(lo, 0.4) / (SECTOR / 2)
            b = np.linspace(c0 + g, c1 - g, 3) * SECTOR / 2
            z = m.rng.uniform(-0.004, 0.012) + (0.03 if edge else 0)
            lit = (0.50 if edge else 0.36) + 0.2 * m.rng.random()
            top = np.stack([on(max(lo, 0.02) + 0.012, b, z), on((lo + hi) / 2, b, z + 0.004), on(hi - 0.012, b, z)])
            side = np.stack([on(max(lo, 0.02) + 0.006, b, z - 0.05), top[0]]), np.stack([top[2], on(hi - 0.006, b, z - (0.20 if edge else 0.05))])
            wet = np.clip(lit + 0.10 * noise(top.reshape(-1, 3), 0.9, 15) - 0.02, 0.05, 1)
            colour = np.where(noise(top.reshape(-1, 3), 0.55, 17) > 0.55, shade(MOSS, wet), shade(STONE, wet)).reshape(top.shape[:2])
            out = np.array((*top[0, 1, :2], 0))
            sheet(m, top, colour, side=np.array((0, 0, 1.0)))
            sheet(m, side[0], shade(STONE, lit * 0.4), side=-out)
            sheet(m, side[1], shade(STONE, lit * 0.5), side=out)
    # Dirt and small stones along the wall.
    for k in range(26):
        size, r, b = m.rng.uniform(0.012, 0.045), m.rng.uniform(5.8, 6.95), m.rng.uniform(-1, 1) * SECTOR / 2
        pos, tri = ball(on(r, b, size * 0.4), size * m.rng.uniform(0.6, 1.2, 3), 4, 5)
        m.add(pos, tri, shade(STONE, 0.2 + 0.3 * m.rng.random()))
    return m


def water():
    """The whole ring of water: it is turned slowly, so that it flows."""
    m = Mesh(550)
    r, a = np.linspace(POOL[0] - 0.02, POOL[1] + 0.02, 7), np.linspace(0, 2 * np.pi, 145)
    flat = on(r[:, None], a[None], 0.0)
    way = np.stack([3.1 * np.sin(a[None] * 9 + 2 * r[:, None]), 2.2 * np.cos(a[None] * 14 - 3 * r[:, None]), r[:, None] * 2 + np.sin(a[None] * 5)], -1).reshape(-1, 3)
    wave = noise(way, 0.16, 61).reshape(flat.shape[:2])
    flat[..., 2] = -0.13 + 0.016 * wave
    foam = noise(way * (1.3, 1, 2), 0.3, 62).reshape(flat.shape[:2])
    sheet(m, flat, shade(WATER, 0.42 + 0.30 * wave + 0.25 * (foam > 0.6)), side=np.array((0, 0, 1.0)))
    return m


def shaft():
    """The hole in the middle of the dome, with bars across it."""
    m = Mesh(560)
    r, z = dome(1.0)
    pos, tri, i, j = around([(HOLE + 0.02, z - 0.14), (HOLE + 0.22, z - 0.12), (HOLE + 0.26, z + 0.02), (HOLE + 0.02, z + 0.05)], 32)
    m.add(pos, tri[:, ::-1], shade(STONE, 0.45 + 0.2 * noise(pos, 1.5, 65)))
    a, h = np.linspace(0, 2 * np.pi, 33), np.linspace(z - 0.12, z + 1.9, 13)
    grid = np.stack(np.broadcast_arrays(HOLE * np.cos(a)[None], HOLE * np.sin(a)[None], h[:, None]), -1)
    inward = np.stack(np.broadcast_arrays(-np.cos(a)[None], -np.sin(a)[None], 0 * h[:, None]), -1)
    lit = 0.35 + 0.25 * m.rng.random((13, 33))
    lit[:, -1] = lit[:, 0]
    sheet(m, grid, shade(BRICK, lit), inward)
    sheet(m, grid * (1.3, 1.3, 1), MORTAR, -inward)
    for x in np.linspace(-0.66, 0.66, 5):
        w = np.sqrt((HOLE + 0.03) ** 2 - x ** 2)
        pipe(m, [(x, w * s, z + 0.02) for s in (-1, -0.3, 0.3, 1)], 0.028, 7, IRON, 0.5, 80 + int(9 * x))
        pipe(m, [(w * s, x, z + 0.07) for s in (-1, -0.3, 0.3, 1)], 0.022, 7, IRON, 0.45, 90 + int(9 * x))
    return m


def sky():
    """The pale light at the top of the shaft."""
    m = Mesh(565)
    pos, tri, _, _ = around([(0.001, 0.0), (0.5, 0.0), (HOLE * 1.05, 0.0)], 24)
    m.add(pos + (0, 0, dome(1.0)[1] + 1.88), tri[:, ::-1] if np.cross(*(pos[tri[30, 1:]] - pos[tri[30, 0]]))[2] > 0 else tri, shade(DAY, 0.7))
    return m


def orb():
    """One of the three lights that go round each other: a ball, and behind it the streak it leaves on its way.
    It flies along +y, on a circle whose middle is ORBIT to the left of it."""
    m = Mesh(570)
    pos, tri = ball((0, 0, 0), 0.18, 14, 22)
    m.add(pos, tri, shade(LIGHT, 1.0))
    t = np.linspace(0, 1, 26)
    a = 0.12 + 1.25 * t
    line = np.stack([ORBIT * (np.cos(a) - 1), -ORBIT * np.sin(a), 0 * a], 1)
    r = 0.085 * (1 - t) ** 1.5 + 0.0012
    m.add(*tube(line, r, r, 9, up=(0.01, 0.02, 1)), shade(LIGHT, 0.95 - 0.5 * np.append(np.repeat(t, 9), (0, 1))))
    return m


def eyes():
    """What makes the eyes of those who stare pale and bright: a ball as big as the eye for each, a little
    before it, so that it shows between the lids. Origin between the eyes; +y is where they look."""
    m = Mesh(580)
    for x in (-0.032, 0.032):
        pos, tri = ball((x, 0, 0), 0.0125, 10, 16)
        m.add(pos, tri, shade(LIGHT, 0.9))
    return m


CANDLES = ((0.0, 0.0, 0.34, 0.045), (0.13, 0.05, 0.22, 0.04), (-0.11, 0.07, 0.27, 0.035), (0.05, -0.13, 0.14, 0.045), (-0.09, -0.10, 0.18, 0.035), (0.20, -0.07, 0.10, 0.04), (-0.21, -0.02, 0.12, 0.04))


def candles():
    m = Mesh(590)
    for k, (x, y, h, r) in enumerate(CANDLES):
        pos, tri, _, _ = around([(0.001, h - 0.02), (r * 0.6, h - 0.015), (r * 0.9, h + 0.004), (r, h - 0.01), (r * 1.02, h * 0.5), (r * 1.15, 0.03), (r * 1.7, 0.008), (r * 2.0, 0.0)], 14)
        pos = pos + (0.006 * noise(pos, 6, k) * (pos[:, 2] > 0.02))[:, None] * (1, 1, 0)
        m.add(pos + (x, y, 0), tri, shade(WAX, np.clip(0.45 + 0.5 * pos[:, 2] / h + 0.1 * noise(pos, 9, k + 20), 0, 1)))
        for d in range(4):
            a, long = m.rng.uniform(0, 6.3), m.rng.uniform(0.3, 0.8) * h
            m.add(*tube([(x + r * 1.02 * np.cos(a), y + r * 1.02 * np.sin(a), h - long * s) for s in (0.02, 0.5, 0.9, 1)], [0.006, 0.006, 0.010, 0.003], [0.005, 0.005, 0.009, 0.003], 5, up=(0.3, 1, 0.01)), shade(WAX, 0.7))
        m.add(*tube([(x, y, h - 0.02), (x + 0.002, y, h + 0.012), (x + 0.005, y, h + 0.02)], [0.0025] * 3, [0.0025] * 3, 4, up=(0.3, 1, 0.01)), BLACK)
    return m


def flames():
    m = Mesh(595)
    for x, y, h, _ in CANDLES:
        z = np.array((0.0, 0.012, 0.03, 0.055, 0.082))
        pos, tri = tube(np.stack([x + 0.004 * np.sin(z * 50), np.full(5, y), h + 0.008 + z], 1), np.array((0.003, 0.011, 0.012, 0.006, 0.0006)), np.array((0.003, 0.011, 0.012, 0.006, 0.0006)), 8, up=(0.3, 1, 0.01))
        m.add(pos, tri, shade(FLAME, np.clip(1 - (pos[:, 2] - h) * 7, 0, 1)))
    return m


# Name: the shape, and how many files it is cut into (see build.py). scripts/lib/lair.luau knows these.
PARTS = {'sw_wall': (wall, 2), 'sw_mouth': (lambda: tunnel(0), 2), 'sw_bars': (lambda: tunnel(1), 2), 'sw_dome': (vault, 1), 'sw_pillar': (lambda: rib(0), 1), 'sw_arch': (lambda: rib(1), 1), 'sw_floor': (floor, 1),
         'sw_water': (water, 1), 'sw_shaft': (shaft, 1), 'sw_sky': (sky, 1), 'sw_orb': (orb, 1), 'sw_eyes': (eyes, 1),
         'sw_candles': (candles, 1), 'sw_flames': (flames, 1)}


def moved(make, middle):
    def made():
        m = make()
        m.pos = [p - np.asarray(middle, float) for p in m.pos]
        return m
    return made


PARTS = {name: (moved(make, MIDDLE.get(name, (0, 0, 0))), files) for name, (make, files) in PARTS.items()}
