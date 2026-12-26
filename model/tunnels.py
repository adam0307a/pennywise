"""What lies beyond the round hall of sewer.py: tunnels, a cistern, an engine room and a hall with a heap of
old things. Metres; +z up. scripts/lib/tunnels.luau has the map and puts every part in its place.

Tunnels are HALF to each side of their middle, with upright sides up to KNEE and a round top. The cistern
and the engine room are made of square bays, BAY wide, each with a vault of its own on columns. The hall
with the heap is the round hall again (its files are in stream/sewer), only taller.
As in sewer.py the origin of every part lies in the middle of its shape (MIDDLE), or the game does not find it.
"""
import numpy as np

import sewer
from manhole import around
from sewer import BRICK, IRON, LIGHT, MORTAR, MOSS, ROOM, RUST, SECTOR, STONE, WATER, bricks, moved, on, pipe, rows, sheet
from shapes import Mesh, ball, noise, ramp, shade, tube
from zifir import outwards

WOOD, RED, CREAM, BLUE = 96, 144, 160, 176  # the other places of the palette are those of sewer.py
HALF, KNEE = 1.4, 1.4
LONG = 3.0  # a straight piece of tunnel
BEND, TURN = 5.0, np.pi / 6  # a bend: radius of its middle, and how far one piece goes round
BAY, SPRING, CROWN = 4.0, 2.3, 3.9  # a bay: its width, where its vault begins, and its highest point
HIGH = 3.28  # one ring of the tall round hall, as high as a pillar of sewer.py
HUB, FAN = 1.75, 1.30  # the big fan: height of its middle, radius of its hole
HEAP, TOP = 3.3, 4.1  # radius and height of the heap
# Middle of each part, seen from: the middle of the hall (door, high), of the bend's circle (bend), the foot of the wall
# with the room at -y (gate, bay, fan, pipes, boiler), or the floor in its middle (all others).
MIDDLE = {'tn_tube': (0, 0, 1.35), 'tn_bend': (0, 4.9, 1.35), 'tn_door': (0, 6.8, 1.5), 'tn_high': (0.2, 6.75, 1.6), 'tn_gate': (0, 0.05, 1.9), 'tn_bay': (0, 0.05, 1.9), 'tn_vault': (0, 0, 3.1),
          'tn_column': (0, 0, 0.95), 'tn_slabs': (0, 0, -0.1), 'tn_fan': (0, 0.45, 1.9), 'tn_glow': (0, 0.95, 1.75), 'tn_boiler': (0.44, -0.9, 1.95), 'tn_fire': (0, -1.7, 0.75), 'tn_pipes': (0, -0.25, 1.35),
          'tn_steps': (0, 0.55, -0.2), 'tn_boat': (0, 0, 0.2), 'tn_heap': (0, 1.7, 1.8), 'tn_pile': (0, 1.7, 1.8), 'tn_crown': (0, 0, 4.7)}


def palette():
    colours = np.frombuffer(sewer.palette(), np.uint8).reshape(-1, 4).copy()
    for at, a, b in ((WOOD, (20, 12, 7), (138, 98, 58)), (RED, (34, 6, 5), (176, 38, 28)), (CREAM, (50, 42, 30), (222, 204, 164)), (BLUE, (10, 16, 28), (70, 104, 142))):
        colours[at:at + 16, :3] = ramp(a, b)
    return colours.tobytes()


def turned(yaw=0.0, pitch=0.0, roll=0.0):
    """First about y (roll), then x (pitch), then z (yaw)."""
    (cx, cy, cz), (sx, sy, sz) = np.cos((pitch, roll, yaw)), np.sin((pitch, roll, yaw))
    return np.array([[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]]) @ np.array([[1, 0, 0], [0, cx, -sx], [0, sx, cx]]) @ np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]])


def put(m, pos, tri, col, at=(0, 0, 0), R=np.eye(3)):
    m.add(np.asarray(pos, float) @ R.T + at, tri, col)


def face(m, q, col, centre):
    """A flat piece with four corners that looks away from `centre`."""
    q = np.asarray(q, float)
    m.add(q, outwards(q, np.array([[0, 1, 2], [0, 2, 3]]), np.asarray(centre, float)), col)


def box(m, size, colour, lit, at=(0, 0, 0), R=np.eye(3), boards=0, sides=range(6)):
    """A box in the middle of `at`. `boards`: so many boards on each side, each a little lighter or darker."""
    h = np.asarray(size, float) / 2
    for k in sides:
        axis, s = k // 2, 1 - 2 * (k % 2)
        u, v = [np.eye(3)[(axis + n) % 3] * h[(axis + n) % 3] for n in (1, 2)]
        if np.linalg.norm(u) < np.linalg.norm(v):
            u, v = v, u
        n = max(1, boards)
        for b in range(n):
            lo, hi = 2 * b / n - 1 + (0.03 if n > 1 else 0), 2 * (b + 1) / n - 1 - (0.03 if n > 1 else 0)
            q = np.array([-u + lo * v, u + lo * v, u + hi * v, -u + hi * v]) + np.eye(3)[axis] * h[axis] * s
            face(m, q @ R.T + at, shade(colour, np.clip(lit * (0.75 + 0.4 * m.rng.random()) + m.rng.normal(0, 0.03, 4), 0, 1)), at)


def ring(m, r, thick, colour, lit, at=(0, 0, 0), R=np.eye(3), n=18, sides=6, seed=None):
    """A ring that lies flat."""
    a, b = np.arange(n) / n * 2 * np.pi, np.arange(sides) / sides * 2 * np.pi
    pos = np.stack(np.broadcast_arrays((r + thick * np.cos(b)[None]) * np.cos(a)[:, None], (r + thick * np.cos(b)[None]) * np.sin(a)[:, None], thick * np.sin(b)[None]), -1).reshape(-1, 3)
    i, j = [q.ravel() for q in np.meshgrid(np.arange(n), np.arange(sides), indexing='ij')]
    p, q = i * sides + j, i * sides + (j + 1) % sides
    k, l = (i + 1) % n * sides + j, (i + 1) % n * sides + (j + 1) % sides
    put(m, pos, np.concatenate([np.stack([p, k, l], 1), np.stack([p, l, q], 1)]), shade(colour, lit + (0.15 * noise(pos, 4, seed) if seed else 0)), at, R)


def lathe(profile, sides):
    """A round thing out of (radius, height) points, seen from outside whichever way the points go."""
    pos, tri, _, _ = around(profile, sides)
    a, b, c = pos[tri[:, 0]], pos[tri[:, 1]], pos[tri[:, 2]]
    n, mid = np.cross(b - a, c - a), (a + b + c) / 3
    return pos, tri if (n * (mid - pos.mean(0))).sum() > 0 else tri[:, ::-1]


def rod(m, a, b, r, colour, lit, sides=6, r2=None):
    a, b = np.asarray(a, float), np.asarray(b, float)
    d = (b - a) / np.linalg.norm(b - a)
    m.add(*tube(np.linspace(a, b, 3), np.linspace(r, r2 or r, 3), np.linspace(r, r2 or r, 3), sides, up=(0.3, 1, 0.01) if abs(d[2]) > 0.7 else (0.013, 0.021, 1)), shade(colour, lit))


# --- Tunnels ---------------------------------------------------------------------------------------------

ROUND = np.pi * HALF
AROUND = 2 * KNEE + ROUND  # from one foot over the top to the other


def horseshoe(u, out=0.0):
    """Place across a tunnel, `u` from 0 at the left foot over the top to 1 at the right foot, `out` metres behind its face."""
    s, w = np.asarray(u, float) * AROUND, HALF + out
    a = np.clip((s - KNEE) / ROUND, 0, 1) * np.pi
    return np.where(s < KNEE, -w, np.where(s > KNEE + ROUND, w, -w * np.cos(a))), np.where(s < KNEE, s, np.where(s > KNEE + ROUND, AROUND - s, KNEE + w * np.sin(a)))


def tunnel(bent):
    """A piece of tunnel along +y; or of a bend round the origin, with its middle straight ahead and its +x side outside."""
    m = Mesh(600 + bent)
    if bent:
        place = lambda x, t, z: on(BEND + np.asarray(x, float), np.asarray(t, float) * TURN / 2, np.asarray(z, float))
        half = lambda x: (BEND + x) * TURN / 2
        across = lambda p: (np.hypot(p[0], p[1]) - BEND, np.array((p[0], p[1], 0)) / np.hypot(p[0], p[1]))
    else:
        place = lambda x, t, z: np.stack(np.broadcast_arrays(np.asarray(x, float), np.asarray(t, float) * LONG / 2, np.asarray(z, float)), -1)
        half = lambda x: LONG / 2
        across = lambda p: (p[0], np.array((1.0, 0, 0)))

    def inward(p):
        x, right = across(p)
        n = np.array((-np.sign(x), 0.0)) if p[2] < KNEE else np.array((-x, KNEE - p[2])) / np.hypot(x, KNEE - p[2])
        return n[0] * right + n[1] * np.array((0, 0, 1.0))

    def tone(p):
        return 0.52 - 0.20 * np.exp(-p[2] / 0.35) + 0.10 * noise(p[None] * (1, 1, 0.4), 0.45, 5)[0] - 0.08 * (p[2] > 2.3)
    # What is behind the bricks, and the same from outside.
    for out, s, u, t in ((0.02, 1, np.linspace(0, 1, 21), np.linspace(-1, 1, 5) * 1.025), (0.30, -1, np.linspace(0, 1, 9), np.linspace(-1, 1, 3) * 1.025)):
        x, z = horseshoe(u, out)
        z[[0, -1]] = -0.08  # down to below the floor
        grid = place(x[:, None], t[None], z[:, None])
        normals = np.array([[inward(place(horseshoe(a)[0], b, max(horseshoe(a)[1], 0.01))) for b in t] for a in u]) * s
        sheet(m, grid, shade(MORTAR, 0.28 + 0.1 * noise(grid.reshape(-1, 3), 0.8, 11)).reshape(grid.shape[:2]) if s > 0 else MORTAR, normals)
    bricks(m, rows(AROUND, 0.215), lambda u, a: place(horseshoe(u)[0], a / (SECTOR / 2), horseshoe(u)[1]), inward, 0.56, lambda u: half(horseshoe(u)[0]), tone)
    # A stone rib over each seam; its other half belongs to the next piece.
    count = 13
    for s in (-1, 1):
        for k in range(count):
            a, b = (k + 0.04) / count, (k + 0.96) / count
            lit = 0.40 + 0.25 * m.rng.random()
            (xa, za), (xb, zb) = horseshoe(a, -0.075), horseshoe(b, -0.075)
            (xc, zc), (xd, zd) = horseshoe(a, 0.02), horseshoe(b, 0.02)
            end = 1 - 0.13 / half(xa)
            front = np.array([place(xa, s, za), place(xb, s, zb), place(xb, s * end, zb), place(xa, s * end, za)])
            back = np.array([place(xc, s * end, zc), place(xd, s * end, zd)])
            middle = (front.mean(0) + place(*[q for q in (horseshoe((a + b) / 2, 0.1)[0], s, horseshoe((a + b) / 2, 0.1)[1])]) * 3) / 4
            face(m, front, shade(STONE, np.clip(lit + m.rng.normal(0, 0.03, 4), 0, 1)), middle)
            face(m, np.array([front[3], front[2], back[1], back[0]]), shade(STONE, lit * 0.6), place(horseshoe((a + b) / 2)[0], s, horseshoe((a + b) / 2)[1]))
    # The floor: slabs at both sides, and a gutter with water between them.
    up = np.array((0, 0, 1.0))
    t = np.linspace(-1, 1, 13)
    x = np.array((-0.24, 0.0, 0.24))
    grid = place(x[:, None], t[None] * 1.02, -0.035 + 0.006 * np.sin(np.arange(39).reshape(3, 13) * 2.3))
    sheet(m, grid, shade(WATER, 0.45 + 0.3 * noise(grid.reshape(-1, 3) * (3, 1, 1), 0.9, 61)).reshape(3, 13), side=up)
    for s in (-1, 1):
        sheet(m, place(np.array((0.2, HALF + 0.03))[:, None] * s, t[None, ::3] * 1.03, -0.03), shade(MORTAR, 0.15), side=up)
        cuts = np.linspace(-1, 1, 5) + (0.0 if s > 0 else np.array((0, 0.12, 0.1, 0.13, 0)))
        for a, b in zip(cuts[:-1], cuts[1:]):
            z, lit = m.rng.uniform(-0.004, 0.012), 0.32 + 0.2 * m.rng.random()
            q = place(np.array((0.25, 0.8, HALF + 0.01))[:, None] * s, np.array((a + 0.008, (a + b) / 2, b - 0.008))[None], z)
            wet = np.clip(lit + 0.10 * noise(q.reshape(-1, 3), 0.9, 15) - np.array((0.10, 0, 0.12)).repeat(3), 0.05, 1)
            sheet(m, q, np.where(noise(q.reshape(-1, 3), 0.55, 17) > 0.6, shade(MOSS, wet), shade(STONE, wet)).reshape(3, 3), side=up)
            sheet(m, np.stack([q[0], q[0] - (0, 0, 0.10)]), shade(STONE, lit * 0.5), side=place(0, (a + b) / 2, 0) - place(0.25 * s, (a + b) / 2, 0))
    # Two pipes along the inner side, their clamps, and slime.
    t = np.linspace(-1, 1, 7)
    for z, r, seed in ((1.52, 0.075, 21), (1.30, 0.045, 31)):
        pipe(m, place(-HALF + 0.15, t, z), r, 7, IRON, 0.42, seed)
        for at in (-0.5, 0.45):
            c = place(-HALF + 0.15, np.array((-0.022, -0.02, 0.02, 0.022)) + at, z)
            m.add(*tube(c, np.array((0.4, 1.5, 1.5, 0.4)) * r, np.array((0.4, 1.5, 1.5, 0.4)) * r, 7, up=(0.013, 0.021, 1)), shade(RUST, 0.5))
    for k in range(4):
        at, long, top = m.rng.uniform(-0.85, 0.85), m.rng.uniform(0.4, 1.0), m.rng.uniform(1.0, 1.4)
        s = np.linspace(0, 1, 5)
        m.add(*tube(place((HALF - 0.035) * (1 if k % 2 else -1), at + 0.01 * np.sin(5 * s + k), top - long * s), m.rng.uniform(0.02, 0.045) * np.array((0.5, 1.2, 0.9, 0.8, 0.2)), np.full(5, 0.012), 4, up=(0.01, 1, 0.02) if not bent else (0.2, 1, 0.02)),
              shade(MOSS, 0.15 + 0.2 * m.rng.random()))
    return m


def frame(m, y, deep=(-0.10, 0.24)):
    """Stones round the way into a tunnel. `y(x)`: where the wall is. Also the stone one steps over."""
    count = 21
    for k in range(count):
        a, b = (k + 0.05) / count, (k + 0.95) / count
        lit, d = 0.42 + 0.3 * m.rng.random(), deep[0] - 0.03 * m.rng.random()
        def corner(u, out, back):
            x, z = horseshoe(u, out)
            return np.array((x, y(x) + back, z))
        q = [corner(u, out, back) for back in (d, deep[1]) for u, out in ((a, -0.03), (a, 0.27), (b, 0.27), (b, -0.03))]
        for f in ((0, 1, 2, 3), (4, 0, 3, 7), (5, 6, 2, 1), (4, 5, 6, 7)):
            face(m, [q[v] for v in f], shade(STONE, np.clip(lit * (1 if f[0] == 0 else 0.6) + m.rng.normal(0, 0.03, 4), 0, 1)), np.mean(q, 0))
    # Mortar behind the joints: towards the room, and towards the way through.
    u = np.linspace(0, 1, 22)
    def line(out, back):
        x, z = horseshoe(u, out)
        return np.stack([x, y(x) + back, np.where((u == 0) | (u == 1), -0.05, z)], 1)
    sheet(m, np.stack([line(-0.01, deep[0] + 0.03), line(0.25, deep[0] + 0.03)]), shade(MORTAR, 0.25), side=np.array((0, -1.0, 0)))
    x, z = horseshoe(u)
    sheet(m, np.stack([line(-0.012, deep[0] + 0.03), line(-0.012, deep[1] + 0.02)]), shade(MORTAR, 0.25), np.stack([np.stack([-x, 0 * x, np.where(z < KNEE, 0, KNEE - z)], 1) / HALF] * 2))
    for a, b in ((-1.42, -0.5), (-0.49, 0.47), (0.48, 1.42)):
        lit = 0.45 + 0.15 * m.rng.random()
        x = np.array((a, b))
        top = np.stack([np.stack([x, y(x) + d, np.full(2, 0.022)], 1) for d in (-0.22, 0.10)])
        sheet(m, top, shade(STONE, lit), side=np.array((0, 0, 1.0)))
        sheet(m, np.stack([top[0], top[0] - (0, 0, 0.12)]), shade(STONE, lit * 0.6), side=np.array((0, -1.0, 0)))


def in_gate(p, more=0.0):
    x, z = abs(p[0]), p[2]
    return x < HALF + more and (z < KNEE or np.hypot(x, z - KNEE) < HALF + more)


def door():
    """The piece of the round hall's wall with the way into a tunnel."""
    m = Mesh(620)
    a, z = np.linspace(-1, 1, 41) * SECTOR / 2, np.linspace(-0.3, sewer.WALL + 0.1, 19)
    backing(m, on(ROOM + 0.02, a[None], z[:, None]), lambda p: -p * (1, 1, 0) / ROOM)
    bricks(m, rows(1.0 * sewer.WALL, 0.168), lambda u, a: on(ROOM, a, u * sewer.WALL), sewer.towards_axis, 0.44, lambda u: ROOM * SECTOR / 2, sewer.damp, keep=lambda p: not in_gate(p, 0.24))
    frame(m, lambda x: np.sqrt(ROOM ** 2 - np.asarray(x, float) ** 2))
    return m


def backing(m, grid, inward):
    """The mortar behind the bricks of a wall, but not in the way into the tunnel."""
    n, k = grid.shape[:2]
    pos = grid.reshape(-1, 3)
    i, j = [q.ravel() for q in np.meshgrid(np.arange(n - 1), np.arange(k - 1), indexing='ij')]
    a, b, c, d = i * k + j, i * k + j + 1, (i + 1) * k + j + 1, (i + 1) * k + j
    tri = np.concatenate([np.stack([a, b, c], 1), np.stack([a, c, d], 1)])
    tri = tri[[not in_gate(p, 0.12) for p in pos[tri].mean(1)]]
    normals = inward(pos)
    side = np.cross(*(pos[tri[0, 1:]] - pos[tri[0, 0]])) @ normals[tri[0, 0]]
    m.add(pos, tri if side > 0 else tri[:, ::-1], shade(MORTAR, 0.30 + 0.1 * noise(pos, 0.8, 11)), normals)


def high():
    """The upper ring of the tall hall: an eighth of its wall and the pillar at the right end of it."""
    m = Mesh(625)
    a, z = np.linspace(-1, 1, 17) * SECTOR / 2, np.linspace(-0.12, HIGH + 0.05, 8)
    sheet(m, on(ROOM + 0.05, a[None], z[:, None]), MORTAR + 5, on(-1.0, a[None], 0 * z[:, None]))
    sheet(m, on(ROOM + 0.4, a[None, ::4], z[::7, None]), MORTAR, on(1.0, a[None, ::4], 0 * z[::7, None]))
    bricks(m, rows(HIGH, 0.205), lambda u, a: on(ROOM, a, u * HIGH), sewer.towards_axis, 0.48, lambda u: ROOM * SECTOR / 2, lambda p: 0.40 + 0.12 * noise(p[None] * (1, 1, 0.4), 0.5, 3)[0])
    pos, _, col, tri = sewer.rib(0).arrays()
    m.add(pos @ turned(-SECTOR / 2).T, tri, col)
    return m


# --- Bays ------------------------------------------------------------------------------------------------

def bow(t):
    """Height of a vault `t` metres beside its middle line."""
    return SPRING + (CROWN - SPRING) * np.sqrt(np.maximum(0, 1 - (np.asarray(t) / (BAY / 2)) ** 2))


def bay_wall(kind):
    """A wall under one side of a vault: plain, with the way into a tunnel, or with the hole of the fan."""
    m = Mesh(630 + kind)
    def keep(p, more):
        if p[2] > bow(p[0]) + more * 0.2 or abs(p[0]) > BAY / 2:
            return False
        return not in_gate(p, more) if kind == 1 else np.hypot(p[0], p[2] - HUB) > FAN + more if kind == 2 else True
    x, z = np.linspace(-BAY / 2, BAY / 2, 41), np.linspace(-0.4, CROWN + 0.1, 27)
    X, Z = np.meshgrid(x, z)
    pos = np.stack([X, 0 * X + 0.02, Z], -1).reshape(-1, 3)
    i, j = [q.ravel() for q in np.meshgrid(np.arange(26), np.arange(40), indexing='ij')]
    a = i * 41 + j
    tri = np.concatenate([np.stack([a, a + 1, a + 42], 1), np.stack([a, a + 42, a + 41], 1)])
    tri = tri[[p[2] < bow(p[0]) + 0.2 and not (in_gate(p, 0.12) if kind == 1 else np.hypot(p[0], p[2] - HUB) < FAN + 0.08) for p in pos[tri].mean(1)]] if kind else np.zeros((0, 3), int)
    if not kind:  # nothing is cut out of it
        x, z = np.linspace(-BAY / 2, BAY / 2, 9), np.linspace(-0.4, 1, 9)
        grid = np.stack([np.broadcast_to(x, (9, 9)), np.full((9, 9), 0.02), z[:, None] * (z[:, None] < 0) + np.maximum(z[:, None], 0) * (bow(x)[None] + 0.1)], -1)
        sheet(m, grid, shade(MORTAR, 0.30 + 0.1 * noise(grid.reshape(-1, 3), 0.8, 11)).reshape(9, 9), side=np.array((0, -1.0, 0)))
    else:
        used, small = np.unique(tri, return_inverse=True)
        m.add(pos[used], small.reshape(-1, 3), shade(MORTAR, 0.30 + 0.1 * noise(pos[used], 0.8, 11)), np.tile((0, -1.0, 0), (len(used), 1)))
    q = np.array([(-BAY / 2, 0.35, -0.4), (BAY / 2, 0.35, -0.4), (BAY / 2, 0.35, CROWN), (-BAY / 2, 0.35, CROWN)])
    if not kind:
        face(m, q, MORTAR, (0, 0, 1.8))
    bricks(m, rows(CROWN, 0.19), lambda u, a: np.array((a / (SECTOR / 2) * BAY / 2, 0, u * CROWN)), lambda p: np.array((0, -1.0, 0)), 0.45, lambda u: BAY / 2,
           lambda p: 0.55 - 0.18 * np.exp(-max(p[2], 0) / 0.45) + 0.10 * noise(p[None] * (1, 1, 0.3), 0.5, 3 + kind)[0], keep=lambda p: keep(p, (0, 0.24, 0.10)[kind]))
    # Stones along the arch over it.
    count, t = 13, np.linspace(np.pi, 0, 14)
    for a, b in zip(t[:-1] - 0.008, t[1:] + 0.008):
        def at(c, r, y):
            return np.array(((BAY / 2 - r) * np.cos(c), y, SPRING + (CROWN - SPRING - r) * np.sin(c)))
        lit, r = 0.36 + 0.25 * m.rng.random(), 0.22
        q = [at(a, 0, -0.09), at(b, 0, -0.09), at(b, r, -0.09), at(a, r, -0.09), at(b, r, 0.03), at(a, r, 0.03)]
        face(m, q[:4], shade(STONE, np.clip(lit + m.rng.normal(0, 0.03, 4), 0, 1)), np.mean(q[:4], 0) + (0, 1, 0))
        face(m, [q[3], q[2], q[4], q[5]], shade(STONE, lit * 0.6), at((a + b) / 2, 0, 0))
    if kind == 1:
        frame(m, lambda x: 0 * np.asarray(x, float))
    for k in range(6 if kind != 2 else 3):
        x, top, long = m.rng.uniform(1.72, 1.95) * (1 if k % 2 else -1) if kind else m.rng.uniform(-1.8, 1.8), m.rng.uniform(1.2, 2.2), m.rng.uniform(0.5, 1.2)
        s = np.linspace(0, 1, 6)
        m.add(*tube(np.stack([x + 0.02 * np.sin(5 * s + k), 0 * s - 0.035, top - long * s], 1), m.rng.uniform(0.02, 0.05) * np.array((0.5, 1.2, 1, 0.8, 0.9, 0.2)), np.full(6, 0.012), 5, up=(0.01, 1, 0.02)), shade(MOSS, 0.12 + 0.2 * m.rng.random()))
    if kind == 2:  # the pipe behind the hole, an iron ring round it, and bars at its far end
        a, y = np.linspace(0, 2 * np.pi, 37), np.array((-0.05, 0.3, 0.6, 0.95))
        grid = np.stack(np.broadcast_arrays(FAN * np.cos(a)[None], y[:, None], HUB + FAN * np.sin(a)[None]), -1)
        sheet(m, grid, shade(IRON, 0.40 + 0.2 * noise(grid.reshape(-1, 3), 1.5, 41)).reshape(4, 37), np.stack(np.broadcast_arrays(-np.cos(a)[None], 0 * y[:, None], -np.sin(a)[None]), -1))
        for r0, r1, y0, y1, lit in ((FAN - 0.02, FAN + 0.17, -0.07, -0.07, 0.5), (FAN + 0.17, FAN + 0.17, -0.07, 0.03, 0.3)):
            q = np.stack([np.stack([r * np.cos(a), 0 * a + d, HUB + r * np.sin(a)], 1) for r, d in ((r0, y0), (r1, y1))])
            sheet(m, q, np.where(noise(q.reshape(-1, 3), 1.6, 43) > 0.3, shade(RUST, lit), shade(IRON, lit)).reshape(2, 37), side=np.array((0, -1.0, 0)) if y0 == y1 else None,
                  normals=None if y0 == y1 else np.stack([np.stack([np.cos(a), 0 * a, np.sin(a)], 1)] * 2))
        for k in range(12):
            b = (k + 0.5) / 12 * 2 * np.pi
            pos, tri = ball(((FAN + 0.09) * np.cos(b), -0.075, HUB + (FAN + 0.09) * np.sin(b)), 0.028, 4, 6)
            m.add(pos, tri, shade(IRON, 0.6))
        for x in np.linspace(-1.05, 1.05, 7):
            h = np.sqrt(FAN ** 2 - x ** 2)
            rod(m, (x, 0.86, HUB - h), (x, 0.86, HUB + h), 0.022, IRON, 0.12, 5)
        for z in (-0.62, 0.62):
            h = np.sqrt(FAN ** 2 - z ** 2)
            rod(m, (-h, 0.84, HUB + z), (h, 0.84, HUB + z), 0.03, IRON, 0.12, 5)
        rod(m, (-FAN, 0.62, HUB), (FAN, 0.62, HUB), 0.06, IRON, 0.2, 6)  # what the fan hangs on
        rod(m, (0, 0.30, HUB), (0, 0.75, HUB), 0.17, IRON, 0.25, 12)
    return m


def vault():
    """The vault over one bay: two round ones that cross, with stone ribs where they meet."""
    m = Mesh(640)
    h = BAY / 2
    quarter = [turned(k * np.pi / 2) for k in range(4)]
    # One of its four parts: |x| < y. Its rows go along y; they are of about the same width along the bow.
    fine = np.linspace(-h, h, 4001)
    way = np.concatenate([[0], np.cumsum(np.hypot(np.diff(fine), np.diff(bow(fine))))])
    count = 25
    xs = np.interp(np.linspace(0, way[-1], count + 1), way, fine)
    def look(p):
        d = np.array((-p[0] / h ** 2, 0, -(p[2] - SPRING) / (CROWN - SPRING) ** 2))
        return d / np.linalg.norm(d)
    for R in quarter:
        x = np.interp(np.linspace(0, way[-1], 13), way, fine)
        grid = np.stack([np.stack([x, np.abs(x) + (h + 0.05 - np.abs(x)) * s, bow(x)], 1) for s in np.linspace(0, 1, 4)])
        grid[..., 2] += 0.03
        normals = np.array([[look(p) for p in line] for line in grid])
        sheet(m, grid @ R.T, shade(MORTAR, 0.28 + 0.1 * noise(grid.reshape(-1, 3), 0.8, 13)).reshape(grid.shape[:2]), normals @ R.T)
        for k in range(count):
            a, b = xs[k], xs[k + 1]
            inner = max(abs(a), abs(b)) - 0.02
            long = h - inner
            n = max(1, int(round(long / 0.48)))
            cuts = inner + np.linspace(0, 1, n + 1) * long
            if k % 2 and n > 1:
                cuts = np.concatenate([cuts[:1], (cuts[:-1] + cuts[1:]) / 2, cuts[-1:]])
            for lo, hi in zip(cuts[:-1], cuts[1:]):
                if hi - lo < 0.08:
                    continue
                e = (b - a) * 0.04
                q = np.array([(a + e, lo + 0.007, bow(a + e)), (a + e, hi - 0.007, bow(a + e)), (b - e, hi - 0.007, bow(b - e)), (b - e, lo + 0.007, bow(b - e))])
                n0 = look(q.mean(0))
                q = q + n0 * (0.004 + 0.016 * m.rng.random())
                tilt = n0 + m.rng.normal(0, 0.05, 3)
                tilt /= np.linalg.norm(tilt)
                t = np.array([[0, 1, 2], [0, 2, 3]])
                if np.cross(q[1] - q[0], q[2] - q[0]) @ n0 < 0:
                    t = t[:, ::-1]
                m.add(q @ R.T, t, shade(BRICK, np.clip(0.44 * (0.72 + 0.5 * m.rng.random()) + m.rng.normal(0, 0.03, 4), 0, 1)), np.tile(R @ tilt, (4, 1)))
        # The rib from this corner to the middle.
        t = np.linspace(0, np.pi / 2, 9)
        along, side = np.array((1, 1, 0)) / np.sqrt(2), np.array((1, -1, 0)) / np.sqrt(2)
        for a, b in zip(t[:-1] + 0.012, t[1:] - 0.012):
            p = [np.array((h * np.cos(c), h * np.cos(c), SPRING + (CROWN - SPRING) * np.sin(c))) for c in (a, b)]
            n = -(along * np.cos((a + b) / 2) + np.array((0, 0, np.sin((a + b) / 2))))
            lit, w = 0.36 + 0.25 * m.rng.random(), side * 0.12
            q = [p[0] + n * 0.13 - w, p[1] + n * 0.13 - w, p[1] + n * 0.13 + w, p[0] + n * 0.13 + w, p[0] - w, p[1] - w, p[1] + w, p[0] + w]
            for f in ((0, 1, 2, 3), (0, 1, 5, 4), (3, 2, 6, 7)):
                face(m, np.array([q[v] for v in f]) @ R.T, shade(STONE, np.clip(lit * (1 if f[2] == 2 else 0.6) + m.rng.normal(0, 0.03, 4), 0, 1)), R @ np.mean(q, 0))
    pos, tri = ball((0, 0, CROWN - 0.12), (0.22, 0.22, 0.12), 7, 12)  # the last stone
    m.add(pos, tri, shade(STONE, 0.5))
    face(m, [(-h, -h, CROWN + 0.3), (h, -h, CROWN + 0.3), (h, h, CROWN + 0.3), (-h, h, CROWN + 0.3)], MORTAR, (0, 0, 0))
    return m


def column():
    """What the vaults stand on; its foot is under water in the cistern."""
    m = Mesh(650)
    line = [(0.44, -0.5), (0.44, 0.10), (0.40, 0.14), (0.40, 0.20), (0.33, 0.27)]
    for k in range(4):
        z = 0.30 + k * 0.42
        line += [(0.285, z), (0.30, z + 0.02), (0.30, z + 0.39), (0.285, z + 0.41)]
    line += [(0.30, 1.98), (0.35, 2.02), (0.35, 2.07), (0.42, 2.20), (0.47, 2.22), (0.47, 2.36), (0.01, 2.37)]
    pos, tri = lathe(line, 18)
    lit = 0.46 + 0.16 * noise(pos * (1, 1, 0.6), 0.9, 65) - 0.18 * np.exp(-np.maximum(pos[:, 2], 0) / 0.35) - 0.25 * (np.hypot(pos[:, 0], pos[:, 1]) < 0.29)
    m.add(pos, tri, np.where((noise(pos, 0.8, 66) > 0.45) & (pos[:, 2] < 1.2), shade(MOSS, lit), shade(STONE, lit)))
    return m


def slabs():
    """The floor of one bay."""
    m = Mesh(655)
    h, up = BAY / 2, np.array((0, 0, 1.0))
    q = np.array([(-h, -h, -0.03), (h, -h, -0.03), (h, h, -0.03), (-h, h, -0.03)])
    m.add(q, [[0, 1, 2], [0, 2, 3]], shade(MORTAR, 0.18))
    face(m, q - (0, 0, 0.2), MORTAR, (0, 0, 1))
    for i in range(5):
        for j in range(5):
            x0, y0, w = -h + i * 0.8, -h + j * 0.8, 0.8
            z, lit = m.rng.uniform(-0.006, 0.012), 0.30 + 0.22 * m.rng.random()
            x, y = np.array((x0 + 0.008, x0 + w / 2, x0 + w - 0.008)), np.array((y0 + 0.008, y0 + w / 2, y0 + w - 0.008))
            g = np.stack([np.broadcast_to(x[:, None], (3, 3)), np.broadcast_to(y[None], (3, 3)), np.full((3, 3), z)], -1)
            wet = np.clip(lit + 0.10 * noise(g.reshape(-1, 3), 0.9, 15), 0.05, 1)
            sheet(m, g, np.where(noise(g.reshape(-1, 3), 0.55, 17) > 0.7, shade(MOSS, wet), shade(STONE, wet)).reshape(3, 3), side=up)
    # Oil and small coal.
    for k in range(22):
        size, x, y = m.rng.uniform(0.01, 0.04), *m.rng.uniform(-1.9, 1.9, 2)
        pos, tri = ball((x, y, size * 0.4), size * m.rng.uniform(0.6, 1.2, 3), 4, 5)
        m.add(pos, tri, shade(MORTAR, 0.1 + 0.2 * m.rng.random()))
    return m


def pond():
    """The water of the whole cistern."""
    m = Mesh(660)
    n = 33
    x = np.linspace(-6.3, 6.3, n)
    X, Y = np.meshgrid(x, x, indexing='ij')
    flat = np.stack([X, Y, 0 * X], -1)
    p = flat.reshape(-1, 3)
    wave = (noise(p, 0.16, 61) + 0.6 * noise(p, 0.33, 63)).reshape(n, n)
    flat[..., 2] = 0.016 * wave
    foam = noise(p * (1.3, 1, 1), 0.3, 62).reshape(n, n)
    sheet(m, flat, shade(WATER, 0.40 + 0.22 * wave + 0.22 * (foam > 0.62)), side=np.array((0, 0, 1.0)))
    return m


def steps():
    """The landing before a way out of the cistern; the wall is at y = 0, the water before it at +y."""
    m = Mesh(665)
    up, out = np.array((0, 0, 1.0)), np.array((0, 1.0, 0))
    for deep, top in ((0.75, 0.0), (1.12, -0.20)):
        for x0, x1 in ((-1.5, -0.55), (-0.54, 0.50), (0.51, 1.5)):
            lit = 0.36 + 0.2 * m.rng.random()
            g = np.stack([np.stack([np.linspace(x0, x1, 4), np.full(4, y), np.full(4, top)], 1) for y in (-0.05, deep / 2, deep)])
            wet = np.clip(lit + 0.1 * noise(g.reshape(-1, 3), 0.9, 15) - 0.1 * (top < 0), 0.05, 1)
            sheet(m, g, np.where(noise(g.reshape(-1, 3), 0.6, 17) > 0.45, shade(MOSS, wet), shade(STONE, wet)).reshape(3, 4), side=up)
            sheet(m, np.stack([g[2], g[2] - (0, 0, 0.35)]), shade(STONE, lit * 0.55), side=out)
        for s in (-1, 1):
            face(m, [(1.5 * s, -0.05, top), (1.5 * s, deep, top), (1.5 * s, deep, top - 0.35), (1.5 * s, -0.05, top - 0.35)], shade(STONE, 0.25), (0, 0, top))
    return m


def boat():
    """An old rowing boat; the water is at z = 0. Its bow is at +y."""
    m = Mesh(670)
    n, k = 15, 7
    s, u = np.linspace(-1, 1, n), np.linspace(0, 1, k)
    wide = 0.52 * np.where(s > 0, np.sqrt(np.maximum(0, 1 - np.abs(s) ** 2.6)), np.sqrt(np.maximum(0, 1 - 0.55 * np.abs(s) ** 3)))
    rim = 0.27 + 0.17 * s ** 2 * (s > 0) + 0.07 * s ** 2 * (s <= 0)
    keel = -0.17 + 0.12 * np.abs(s) ** 4
    for side in (-1, 1):
        for inner in (0, 1):
            w, lift = np.maximum(wide - 0.035 * inner, 0.004), 0.03 * inner
            b = np.clip(u, 0, 1) * np.pi / 2
            grid = np.stack([side * w[:, None] * np.sin(b)[None] ** 0.8, np.broadcast_to(1.35 * s[:, None], (n, k)), keel[:, None] + lift + (rim - keel - lift)[:, None] * (1 - np.cos(b)[None])], -1)
            lit = 0.34 + 0.16 * noise(grid.reshape(-1, 3) * (0.2, 1, 6), 1.2, 71).reshape(n, k) - 0.10 * inner
            sheet(m, grid, np.where(noise(grid.reshape(-1, 3), 1.1, 72).reshape(n, k) > 0.62, shade(MOSS, lit), shade(RED if not inner else WOOD, lit)) if not inner else shade(WOOD, lit),
                  np.stack([np.full((n, k), side * (1 - 2 * inner)), 0 * grid[..., 0], np.broadcast_to((-0.8 if not inner else 0.8) * np.cos(b)[None], (n, k))], -1))
        edge = np.stack([side * (wide - 0.015), 1.35 * s, rim], 1)
        m.add(*tube(edge, np.full(n, 0.030), np.full(n, 0.020), 6, up=(0.01, 0.02, 1)), shade(WOOD, 0.55))
    box(m, (0.98, 0.04, 0.42), WOOD, 0.4, (0, -1.33, 0.10), boards=3)  # the flat end
    for y, w, deep in ((-0.75, 0.94, 0.24), (0.05, 1.0, 0.46), (0.78, 0.72, 0.24)):
        box(m, (w, deep, 0.035), WOOD, 0.55, (0, y, 0.20), boards=2)
    box(m, (0.5, 1.9, 0.02), WOOD, 0.3, (0, -0.1, -0.09), boards=4)
    for sx in (-1, 1):
        a, b = np.array((sx * 0.30, -0.95, 0.27)), np.array((sx * 0.12, 0.98, 0.33))
        rod(m, a, b, 0.020, WOOD, 0.6)
        d = (b - a) / np.linalg.norm(b - a)
        m.add(*tube([b, b + d * 0.10, b + d * 0.38, b + d * 0.40], [0.02, 0.06, 0.07, 0.03], [0.02, 0.012, 0.010, 0.006], 6, up=(0.01, 0.02, 1)), shade(WOOD, 0.62))
    ring(m, 0.13, 0.022, CREAM, 0.4, (0.02, 0.42, -0.05), n=16)  # a rope
    ring(m, 0.11, 0.022, CREAM, 0.45, (0.03, 0.43, -0.01), n=16)
    return m


# --- The engine room -------------------------------------------------------------------------------------

def blades():
    """The fan; it turns about its y axis, and air goes to -y."""
    m = Mesh(675)
    pos, tri = lathe([(0.001, -0.17), (0.10, -0.16), (0.17, -0.10), (0.20, 0.0), (0.20, 0.14), (0.001, 0.15)], 16)
    put(m, pos, tri, shade(IRON, 0.5 + 0.15 * noise(pos, 3, 75)), R=turned(pitch=-np.pi / 2))
    count = 5
    for k in range(count):
        a = k / count * 2 * np.pi
        r = np.linspace(0.16, FAN - 0.07, 8)
        wide = np.interp(r, (0.16, 0.5, 1.0, FAN - 0.07), (0.16, 0.36, 0.50, 0.40))
        twist = np.interp(r, (0.16, FAN), (0.95, 0.42))
        t = np.linspace(-0.5, 0.5, 5)
        bend = r[:, None] * np.sin(0.22 * t[None] * 2) * 0.2
        grid = np.stack([wide[:, None] * t[None] * np.cos(twist)[:, None], wide[:, None] * t[None] * np.sin(twist)[:, None] + 0.10 * t[None] ** 2, r[:, None] - np.abs(bend) * 0.3], -1)
        c, s = np.cos(a), np.sin(a)
        R = np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])
        lit = 0.36 + 0.18 * noise(grid.reshape(-1, 3) + k, 1.7, 76).reshape(8, 5)
        colour = np.where(noise(grid.reshape(-1, 3) + 3 * k, 1.5, 77).reshape(8, 5) > 0.2, shade(RUST, lit), shade(IRON, lit))
        for out in (-1, 1):
            sheet(m, (grid + (0, 0.006 * out, 0)) @ R.T, colour, side=np.array((0, out, 0.0)))
    return m


def glow():
    """The pale light behind the fan."""
    m = Mesh(676)
    pos, tri = lathe([(0.001, 0), (0.6, 0), (FAN * 1.02, 0)], 28)
    pos = pos[:, (0, 2, 1)] + (0, 0.95, HUB)
    n = np.cross(*(pos[tri[40, 1:]] - pos[tri[40, 0]]))
    m.add(pos, tri if n[1] < 0 else tri[:, ::-1], shade(LIGHT, 0.55))
    return m


def boiler():
    """An old boiler with a fire in it; its back is at the wall (y = 0)."""
    m = Mesh(680)
    c = np.array((0, -0.95, 0))
    line = [(0.60, 0.28), (0.74, 0.30), (0.75, 0.34), (0.75, 1.9), (0.72, 2.05), (0.60, 2.22), (0.40, 2.34), (0.16, 2.38), (0.15, 2.39)]
    fine = [line[0]] + [tuple(np.array(a) + (np.array(b) - a) * t) for a, b in zip(line[:-1], line[1:]) for t in ((0.25, 0.5, 0.75, 1) if b[1] - a[1] > 1 else (1,))]
    pos, tri = lathe(fine, 26)
    rusty = noise(pos, 0.8, 81) > 0.05
    lit = 0.40 + 0.18 * noise(pos, 1.6, 82)
    m.add(pos + c, tri, np.where(rusty, shade(RUST, lit), shade(IRON, lit)))
    pos, tri = lathe([(0.001, 0.28), (0.6, 0.28)], 14)
    m.add(pos + c, outwards(pos, tri, np.array((0, 0, 1.0))), shade(IRON, 0.1))
    for z in (0.42, 1.10, 1.80):  # bands with rivets
        pos, tri = lathe([(0.75, z - 0.045), (0.775, z - 0.04), (0.775, z + 0.04), (0.75, z + 0.045)], 26)
        m.add(pos + c, tri, shade(IRON, 0.35))
        for k in range(16):
            a = (k + 0.5) / 16 * 2 * np.pi
            pos, tri = ball(c + (0.782 * np.cos(a), 0.782 * np.sin(a), z), 0.018, 3, 5)
            m.add(pos, tri, shade(IRON, 0.55))
    for a in (0.8, 2.35, 3.95, 5.5):
        rod(m, c + (0.55 * np.cos(a), 0.55 * np.sin(a), 0.0), c + (0.55 * np.cos(a), 0.55 * np.sin(a), 0.34), 0.07, IRON, 0.3)
    # The door of the fire, with slots that let it be seen (tn_fire is behind them), and a gauge over it.
    y = -1.74
    for s, w in (((-0.33, 0), (0.08, 0.60)), ((0.33, 0), (0.08, 0.60)), ((0, 0.28), (0.60, 0.08)), ((0, -0.28), (0.60, 0.08))):
        box(m, (w[0], 0.12, w[1]), IRON, 0.42, (s[0], y + 0.03, 0.78 + s[1]))
    for x in np.linspace(-0.22, 0.22, 5):
        box(m, (0.035, 0.04, 0.5), IRON, 0.3, (x, y - 0.02, 0.78))
    box(m, (0.05, 0.05, 0.22), IRON, 0.6, (0.40, y - 0.04, 0.78))
    for x, z, r in ((0, 1.45, 0.13), (-0.32, 1.42, 0.085)):
        at = c + (x, -np.sqrt(0.75 ** 2 - x ** 2) - 0.03, z)
        ring(m, r, 0.022, RUST, 0.7, at, turned(pitch=np.pi / 2), 16, 5)
        pos, tri = lathe([(0.001, 0), (r, 0)], 16)
        put(m, pos, outwards(pos, tri, np.array((0, 0, -1.0))), shade(CREAM, 0.7), at + (0, -0.004, 0), turned(pitch=np.pi / 2))
        rod(m, at + (0, -0.012, 0), at + (r * 0.6, -0.012, r * 0.45), 0.008, RED, 0.6, 4)
    # Its chimney, and pipes into the wall.
    pipe(m, [c + (0, 0, 2.3), c + (0, 0, 2.7), c + (0, 0.02, 3.2), c + (0, 0.05, 3.9)], 0.15, 12, IRON, 0.35, 85)
    for z, x in ((1.55, 0.35), (0.75, -0.4)):
        pipe(m, [c + (x, 0.5, z), c + (x, 0.75, z), c + (x, 0.98, z)], 0.07, 9, RUST, 0.45, 87 + int(z * 9))
    pos, tri = lathe([(0.15, 2.62), (0.20, 2.63), (0.20, 2.70), (0.15, 2.71)], 14)
    m.add(pos + c, tri, shade(RUST, 0.5))
    # Coal beside it, and a shovel.
    for k in range(34):
        r, a = 0.42 * np.sqrt(m.rng.random()), m.rng.uniform(0, 6.3)
        size = m.rng.uniform(0.05, 0.10)
        pos, tri = ball((1.2 + r * np.cos(a), -0.55 + r * np.sin(a), 0.26 * (1 - r / 0.45) + 0.03), size * m.rng.uniform(0.6, 1.1, 3), 4, 5)
        m.add(pos, tri, shade(MORTAR, 0.05 + 0.2 * m.rng.random()))
    rod(m, (1.55, -0.06, 1.25), (1.35, -0.62, 0.16), 0.018, WOOD, 0.6)
    box(m, (0.22, 0.05, 0.28), IRON, 0.5, (1.33, -0.68, 0.10), turned(0.2, 0.5))
    return m


def fire():
    """What glows behind the slots of the boiler's door."""
    m = Mesh(682)
    x, z = np.linspace(-0.29, 0.29, 9), np.linspace(-0.24, 0.24, 7)
    X, Z = np.meshgrid(x, z)
    q = np.stack([X, 0 * X - 1.72, Z + 0.78], -1)
    lit = 0.75 - 0.9 * (Z + 0.24) / 0.48 * 0.6 + 0.25 * noise(q.reshape(-1, 3), 3, 83).reshape(q.shape[:2])
    sheet(m, q, shade(LIGHT, np.clip(lit, 0.1, 1)), side=np.array((0, -1.0, 0)))
    return m


def wheel(m, at, R, r, colour, lit, spokes=5):
    ring(m, r, 0.022, colour, lit, at, R, 18, 6)
    for k in range(spokes):
        a = k / spokes * 2 * np.pi
        rod(m, np.asarray(at), np.asarray(at) + R @ np.array((r * np.cos(a), r * np.sin(a), 0)), 0.013, colour, lit * 0.8, 5)
    pos, tri = ball(at, 0.04, 6, 8)
    m.add(pos, tri, shade(colour, lit))


def pipes():
    """Pipes along a wall (y = 0), with wheels to shut them and gauges."""
    m = Mesh(685)
    flat = turned(pitch=np.pi / 2)
    for z, r, y, colour, seed in ((0.42, 0.15, -0.24, IRON, 91), (0.95, 0.09, -0.16, RUST, 93), (1.95, 0.12, -0.20, IRON, 95), (2.22, 0.05, -0.12, RUST, 97)):
        pipe(m, [(x, y, z) for x in np.linspace(-2, 2, 9)], r, 10, colour, 0.42, seed)
        for x in (-1.45, 0.05, 1.5):
            m.add(*tube([(x - 0.045, y, z), (x - 0.04, y, z), (x + 0.04, y, z), (x + 0.045, y, z)], np.array((0.6, 1.35, 1.35, 0.6)) * r, np.array((0.6, 1.35, 1.35, 0.6)) * r, 12, up=(0.013, 0.021, 1)), shade(RUST, 0.55))
    for x, z0, z1, r in ((-0.85, 0.42, 1.95, 0.08), (0.75, 0.95, 1.95, 0.06), (1.15, 0.42, 2.35, 0.05), (-1.7, 0.0, 0.95, 0.06)):
        pipe(m, [(x, -0.20, z) for z in np.linspace(z0, z1, 5)], r, 9, IRON, 0.40, 99 + int(9 * x))
    for x, z, r, colour in ((-0.85, 1.25, 0.21, RED), (0.75, 1.45, 0.16, RED), (0.35, 0.42, 0.24, BLUE)):
        rod(m, (x, -0.2, z), (x, -0.46, z), 0.022, IRON, 0.6)
        wheel(m, (x, -0.45, z), flat, r, colour, 0.62)
    for x, z in ((1.15, 1.60), (-0.35, 1.95), (-0.10, 1.62)):
        at = np.array((x, -0.36, z))
        rod(m, at, at + (0, 0.16, 0), 0.02, IRON, 0.5)
        ring(m, 0.10, 0.018, RUST, 0.7, at, flat, 14, 5)
        pos, tri = lathe([(0.001, 0), (0.10, 0)], 14)
        put(m, pos, outwards(pos, tri, np.array((0, 0, -1.0))), shade(CREAM, 0.72), at + (0, -0.004, 0), flat)
        a = m.rng.uniform(0.3, 2.8)
        rod(m, at + (0, -0.012, 0), at + (0.07 * np.cos(a), -0.012, 0.07 * np.sin(a)), 0.006, RED, 0.6, 4)
    return m


def cage():
    """The iron of a lamp on a wall (y = 0), the room at -y."""
    m = Mesh(690)
    pos, tri = lathe([(0.10, 0.0), (0.10, 0.035), (0.07, 0.05), (0.001, 0.05)], 14)
    put(m, pos, tri, shade(IRON, 0.4), R=turned(pitch=np.pi / 2))
    t = np.linspace(0, np.pi, 9)
    for k in range(3):
        a = k * np.pi / 3
        line = np.stack([0.088 * np.cos(t) * np.cos(a), -0.05 - 0.135 * np.sin(t), 0.088 * np.cos(t) * np.sin(a)], 1)
        m.add(*tube(line, np.full(9, 0.007), np.full(9, 0.007), 5, up=(0.02 + np.sin(a), 0.03, -np.cos(a))), shade(IRON, 0.35))
    ring(m, 0.080, 0.007, IRON, 0.35, (0, -0.11, 0), turned(pitch=np.pi / 2), 16, 5)
    return m


def lamp():
    m = Mesh(691)
    pos, tri = ball((0, -0.105, 0), (0.055, 0.065, 0.055), 9, 14)
    m.add(pos, tri, shade(LIGHT, 0.9))
    return m


# --- The heap --------------------------------------------------------------------------------------------

def surface(r):
    """How high the heap is `r` metres from its middle."""
    return TOP * np.maximum(0, 1 - np.asarray(r) / HEAP) ** 1.15


def crate(m, at, R):
    w = m.rng.uniform(0.35, 0.65)
    size = w * m.rng.uniform((0.9, 0.7, 0.6), (1.3, 1.0, 0.9))
    box(m, size, WOOD, 0.5, at, R, boards=4)


def trunk(m, at, R):
    size, colour = np.array((0.72, 0.42, 0.36)) * m.rng.uniform(0.8, 1.15), m.rng.choice((RED, BLUE, WOOD))
    box(m, size, colour, 0.5, at, R)
    a = np.linspace(0, np.pi, 8)
    lid = np.stack([np.stack([np.full(8, s * size[0] / 2), size[1] / 2 * np.cos(a), size[2] / 2 + 0.11 * np.sin(a)], 1) for s in (-1, 1)])
    sheet(m, lid @ R.T + at, shade(colour, 0.6), np.stack([np.stack([0 * a, np.cos(a), np.sin(a)], 1) @ R.T] * 2))
    for x in (-0.36, 0.36):
        box(m, (0.05, size[1] + 0.02, size[2] + 0.02), RUST, 0.6, at + R @ np.array((x * size[0], 0, 0)), R)


def barrel(m, at, R):
    h, r = m.rng.uniform(0.55, 0.75), m.rng.uniform(0.2, 0.27)
    z = np.linspace(-0.5, 0.5, 7)
    pos, tri = lathe([(0.001, -0.5 * h)] + [(r * (1 - 0.7 * t * t), t * h) for t in z] + [(0.001, 0.5 * h)], 14)
    put(m, pos, tri, shade(WOOD, 0.42 + 0.2 * noise(np.round(np.arctan2(pos[:, 1], pos[:, 0]) * 14 / 6.2832)[:, None] * (1, 2, 3), 0.7, 5)), at, R)
    for t in (-0.32, 0.32):
        ring(m, r * (1 - 0.7 * t * t) + 0.004, 0.014, IRON, 0.5, at + R @ np.array((0, 0, t * h)), R, 14, 4)


def toy_ball(m, at, R):
    r = m.rng.uniform(0.12, 0.26)
    pos, tri = ball((0, 0, 0), r, 9, 12)
    a, b = m.rng.choice((RED, BLUE)), CREAM
    stripes = (np.floor((np.arctan2(pos[:, 2], pos[:, 0]) + np.pi) / (np.pi / 3) + 0.25) % 2).astype(int)
    put(m, pos, tri, np.where(stripes == 0, shade(a, 0.75), shade(b, 0.75)), at, R)


def cartwheel(m, at, R):
    r = m.rng.uniform(0.32, 0.55)
    ring(m, r, 0.035, WOOD, 0.5, at, R, 18, 5)
    ring(m, r + 0.03, 0.018, IRON, 0.5, at, R, 18, 4)
    for k in range(8):
        a = k * np.pi / 4
        rod(m, at, at + R @ np.array((r * np.cos(a), r * np.sin(a), 0)), 0.018, WOOD, 0.55, 4)
    pos, tri = lathe([(0.001, -0.07), (0.06, -0.06), (0.07, 0.0), (0.06, 0.06), (0.001, 0.07)], 8)
    put(m, pos, tri, shade(WOOD, 0.6), at, R)


def chair(m, at, R):
    colour, lit = m.rng.choice((WOOD, WOOD, CREAM, RED)), 0.55
    box(m, (0.40, 0.40, 0.035), colour, lit, at, R)
    for x in (-0.17, 0.17):
        for y in (-0.17, 0.17):
            rod(m, at + R @ np.array((x, y, 0)), at + R @ np.array((x * 1.1, y * 1.1, -0.42)), 0.017, colour, lit, 5)
        rod(m, at + R @ np.array((x, 0.17, 0)), at + R @ np.array((x, 0.23, 0.48)), 0.017, colour, lit, 5)
    for z in (0.22, 0.42):
        box(m, (0.36, 0.02, 0.07), colour, lit, at + R @ np.array((0, 0.17 + 0.12 * z, z)), R)


def drum(m, at, R):
    r, h = m.rng.uniform(0.18, 0.30), m.rng.uniform(0.18, 0.3)
    pos, tri = lathe([(0.001, -h / 2), (r, -h / 2), (r, h / 2), (0.001, h / 2 - 0.004)], 16)
    side = np.hypot(pos[:, 0], pos[:, 1]) > r * 0.9
    put(m, pos, tri, np.where(side, shade(RED, 0.7), shade(CREAM, 0.8)), at, R)
    for z in (-h / 2, h / 2):
        ring(m, r, 0.018, CREAM, 0.6, at + R @ np.array((0, 0, z)), R, 16, 4)
    for k in range(8):
        a, b = k * np.pi / 4, (k + 0.5) * np.pi / 4
        rod(m, at + R @ np.array((1.02 * r * np.cos(a), 1.02 * r * np.sin(a), -h / 2)), at + R @ np.array((1.02 * r * np.cos(b), 1.02 * r * np.sin(b), h / 2)), 0.007, CREAM, 0.7, 4)


def bear(m, at, R):
    """A stuffed bear that lost an eye."""
    colour, lit = m.rng.choice((WOOD, CREAM, RUST)), m.rng.uniform(0.45, 0.65)
    for c, r in (((0, 0, 0), (0.13, 0.11, 0.15)), ((0, 0.01, 0.23), (0.105, 0.10, 0.10)), ((0, 0.10, 0.21), (0.045, 0.045, 0.04)), ((-0.08, 0, 0.32), 0.04), ((0.08, 0, 0.32), 0.04),
                 ((-0.15, 0.05, 0.05), (0.05, 0.05, 0.09)), ((0.15, 0.05, 0.05), (0.05, 0.05, 0.09)), ((-0.08, 0.13, -0.12), (0.055, 0.10, 0.05)), ((0.08, 0.13, -0.12), (0.055, 0.10, 0.05))):
        pos, tri = ball(c, r, 6, 8)
        put(m, pos, tri, shade(colour, lit + 0.08 * noise(pos, 5, 7)), at, R)
    pos, tri = ball((0.04, 0.105, 0.255), 0.013, 4, 5)
    put(m, pos, tri, MORTAR, at, R)


def picture(m, at, R):
    w, h = m.rng.uniform(0.35, 0.7, 2)
    box(m, (w, h, 0.02), m.rng.choice((BLUE, MORTAR, MOSS)), 0.3, at, R)
    for s in (-1, 1):
        box(m, (0.06, h + 0.12, 0.05), WOOD, 0.75, at + R @ np.array((s * w / 2, 0, 0.005)), R)
        box(m, (w, 0.06, 0.05), WOOD, 0.75, at + R @ np.array((0, s * h / 2, 0.005)), R)


def board(m, at, R):
    box(m, (m.rng.uniform(0.09, 0.2), m.rng.uniform(0.8, 1.7), 0.03), m.rng.choice((WOOD, WOOD, WOOD, RED, CREAM)), m.rng.uniform(0.3, 0.6), at, R)


def horn(m, at, R):
    t = np.linspace(0, 1, 9)
    line = np.stack([0 * t, -0.35 + 0.7 * t, 0.05 * np.sin(3 * t)], 1)
    r = 0.022 + 0.13 * t ** 5
    pos, tri = tube(line, r, r, 10, up=(0.01, 0.02, 1))
    put(m, pos, tri, shade(CREAM, 0.5), at, R)


KINDS = (crate, crate, trunk, barrel, toy_ball, cartwheel, chair, drum, bear, picture, board, board, board, horn)


def heap(kind):
    """A quarter of the heap, straight ahead of its middle. Two kinds, each put there twice."""
    m = Mesh(700 + kind)
    # Rubbish that has no shape any more, so that nobody sees through it.
    r, a = np.linspace(0.0, HEAP + 0.05, 13), np.linspace(-1, 1, 13) * np.pi / 4
    grid = on(r[:, None], a[None], surface(r)[:, None] - 0.12)
    p = grid.reshape(-1, 3)
    bump = (0.10 * noise(p, 0.7, 101)).reshape(13, 13) * np.minimum(1, (1 - np.abs(np.linspace(-1, 1, 13))) * 5)[None] * (r[:, None] > 0.1)
    grid[..., 2] = np.maximum(grid[..., 2] + bump, -0.02)
    sheet(m, grid, np.where(noise(p, 1.3, 102) > 0.1, shade(WOOD, 0.15 + 0.12 * m.rng.random(169)), shade(MORTAR, 0.2 + 0.2 * m.rng.random(169))).reshape(13, 13), side=np.array((0, 0.6, 1.0)))
    place = []
    tries = 0
    while len(place) < 38 and tries < 4000:
        tries += 1
        far, b = HEAP * np.sqrt(m.rng.uniform(0.012, 0.93)), m.rng.uniform(-0.93, 0.93) * np.pi / 4
        q = on(far, b, surface(far))
        if all(np.linalg.norm(q - o) > 0.40 for o in place):
            place.append(q)
    for n, q in enumerate(place):
        make = KINDS[(n * 5 + kind * 3) % len(KINDS)]
        slope = np.arctan2(1.25, 1.0) * 0.75
        b = np.arctan2(q[0], q[1])
        # Lying on the slope, more or less.
        R = turned(-b) @ turned(0, -slope) @ turned(m.rng.uniform(0, 6.3), m.rng.normal(0, 0.35), m.rng.normal(0, 0.35))
        if make is bear or make is chair:
            R = turned(-b + m.rng.normal(0, 0.4)) @ turned(0, m.rng.normal(-0.15, 0.2), m.rng.normal(0, 0.25))
        if make is board:
            R = turned(-b) @ turned(0, -slope) @ turned(m.rng.normal(0, 0.7), m.rng.normal(0.25, 0.2))
        up = 0.16 if make in (crate, trunk, barrel, chair, bear) else 0.07
        q = q + (0, 0, up)
        q[2] = max(q[2], 0.17)
        make(m, q, R)
    return m


def crown():
    """On top: what is left of a roundabout, its roof striped, hanging askew."""
    m = Mesh(710)
    n, r, z = 24, 1.25, 4.55
    R = turned(0.4, 0.16, -0.12)
    at = np.array((0, 0, z))
    a = np.linspace(0, 2 * np.pi, n + 1)
    for k in range(n):
        colour = RED if k // 2 % 2 else CREAM
        b = np.linspace(a[k], a[k + 1], 3)
        t = np.array((0.02, 0.35, 0.7, 1.0))
        # The roof hangs through a little between its ribs.
        low = 0.05 * np.sin(np.linspace(0, np.pi, 3)) if k % 2 == 0 else 0.05 * np.sin(np.linspace(0, np.pi, 3))
        top = np.stack([np.stack([t_ * r * np.cos(b), t_ * r * np.sin(b), 0.62 * (1 - t_) ** 1.25 - low * t_], 1) for t_ in t])
        lit = np.clip(0.62 - 0.25 * m.rng.random() * (np.arange(4) > 2)[:, None] + 0.1 * noise(top.reshape(-1, 3), 1.3, 111).reshape(4, 3), 0, 1)
        sheet(m, top @ R.T + at, shade(colour, lit), side=np.array((0, 0, 1.0)))
        sheet(m, (top - (0, 0, 0.015)) @ R.T + at, shade(colour, lit * 0.45), side=np.array((0, 0, -1.0)))
        hem = np.stack([top[3], top[3] - np.stack([0 * b, 0 * b, np.array((0.10, 0.20, 0.10))], 1)])
        out = np.array((np.cos(b[1]), np.sin(b[1]), 0)) @ R.T
        sheet(m, hem @ R.T + at, shade(CREAM if colour == RED else RED, 0.6), side=out)
        sheet(m, hem @ R.T + at, shade(CREAM if colour == RED else RED, 0.3), side=-out)
    ring(m, r, 0.028, CREAM, 0.6, at, R, 24, 5)
    rod(m, at + R @ np.array((0, 0, -1.15)), at + R @ np.array((0, 0, 0.95)), 0.05, RED, 0.6, 10)
    pos, tri = ball(at + R @ np.array((0, 0, 1.0)), 0.11, 9, 14)
    m.add(pos, tri, shade(CREAM, 0.8))
    for k in range(8):
        b = k * np.pi / 4
        rod(m, at + R @ np.array((0, 0, 0.56)), at + R @ np.array((r * np.cos(b), r * np.sin(b), -0.02)), 0.018, WOOD, 0.4, 4)
        if k % 2:
            rod(m, at + R @ np.array((0.98 * np.cos(b), 0.98 * np.sin(b), 0.06)), at + R @ np.array((0.98 * np.cos(b), 0.98 * np.sin(b), -0.95)), 0.016, CREAM, 0.7, 6)
    return m


# Name: the shape, and how many files it is cut into. scripts/lib/tunnels.luau knows these.
PARTS = {'tn_tube': (lambda: tunnel(0), 1), 'tn_bend': (lambda: tunnel(1), 1), 'tn_door': (door, 1), 'tn_high': (high, 1), 'tn_gate': (lambda: bay_wall(1), 1), 'tn_bay': (lambda: bay_wall(0), 1),
         'tn_vault': (vault, 1), 'tn_column': (column, 1), 'tn_slabs': (slabs, 1), 'tn_pond': (pond, 1), 'tn_steps': (steps, 1), 'tn_boat': (boat, 1), 'tn_fan': (lambda: bay_wall(2), 2), 'tn_blades': (blades, 1),
         'tn_glow': (glow, 1), 'tn_boiler': (boiler, 3), 'tn_fire': (fire, 1), 'tn_pipes': (pipes, 2), 'tn_cage': (cage, 1), 'tn_lamp': (lamp, 1), 'tn_heap': (lambda: heap(0), 5), 'tn_pile': (lambda: heap(1), 5), 'tn_crown': (crown, 1)}
PARTS = {name: (moved(make, MIDDLE.get(name, (0, 0, 0))), files) for name, (make, files) in PARTS.items()}
