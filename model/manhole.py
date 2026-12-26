"""A manhole that lies on the road, and its iron lid. Metres; +z up, origin in the middle on the ground.

The road cannot be cut open, so the hole is a dark disc just above it, painted so that a shaft seems
to go down: bricks at the edge that sink into black.
"""
import numpy as np

from shapes import Mesh, noise, ramp, shade, tube
from zifir import middle, outwards, paint

IRON, RUST, BLACK, BRICK, STONE, SLIME = range(0, 96, 16)
HOLE, RING, LID = 0.56, 0.72, 0.62  # radii


def palette():
    colours = np.zeros((192, 4), np.uint8)
    colours[:, 3] = 255
    for at, a, b in ((IRON, (14, 14, 16), (104, 104, 106)), (RUST, (20, 15, 12), (98, 72, 54)), (BLACK, (0, 0, 0), (10, 10, 11)), (BRICK, (5, 4, 4), (84, 58, 46)),
                     (STONE, (30, 30, 30), (128, 126, 120)), (SLIME, (6, 9, 5), (52, 62, 34))):
        colours[at:at + 16, :3] = ramp(a, b)
    return colours.tobytes()


def around(profile, sides):
    """A round thing out of (radius, height) points from the inside out; its triangles look outwards."""
    a = np.arange(sides) / sides * 2 * np.pi
    pos = np.array([(r * np.cos(t), r * np.sin(t), z) for r, z in profile for t in a])
    i, j = [q.ravel() for q in np.meshgrid(np.arange(len(profile) - 1), np.arange(sides), indexing='ij')]
    p, q = i * sides + j, i * sides + (j + 1) % sides
    return pos, np.concatenate([np.stack([p, p + sides, q + sides], 1), np.stack([p, q + sides, q], 1)]), np.tile(i, 2), np.tile(j, 2)


def hole():
    m = Mesh(400)
    rng = m.rng
    # The shaft: rows of bricks, each narrower and darker.
    sides, radii = 40, [HOLE, 0.525, 0.520, 0.480, 0.476, 0.436, 0.432, 0.392, 0.388, 0.30, 0.001]
    pos, tri, i, j = around([(r, 0.012) for r in radii[::-1]], sides)
    row = (len(radii) - 2 - i) // 2
    brick = (len(radii) - 2 - i) % 2 == 0
    joint = (j + row * 2) % 4 == 0
    c = middle(pos, tri)
    lit = 0.62 * np.clip((np.hypot(c[:, 0], c[:, 1]) - 0.36) / (HOLE - 0.36), 0, 1) ** 1.3
    lit = lit * np.where(brick & ~joint, 0.8 + 0.4 * rng.random(80)[(j + row * 2) // 4 % 13 + row * 13], 0.12)
    # Each cell in its own shade, so it has corners of its own.
    cells = (len(radii) - 1) * sides
    corners = pos[np.stack([tri[:cells, 0], tri[:cells, 1], tri[:cells, 2], tri[cells:, 2]], 1)].reshape(-1, 3)
    # Lit like the wall of a shaft: a flat disc would shine in the sun.
    inward = np.c_[-corners[:, :2] / np.linalg.norm(corners[:, :2], axis=1, keepdims=True) * 0.97, np.full(len(corners), 0.243)]
    k = 4 * np.arange(cells)
    lit = np.repeat((lit[:cells] + lit[cells:]) / 2, 4)
    m.add(corners, np.concatenate([np.stack([k, k + 1, k + 2], 1), np.stack([k, k + 2, k + 3], 1)]), np.where(lit > 0.02, shade(BRICK, lit), BLACK), inward)
    # The iron ring in the road, worn and rusty, and broken stone round it.
    pos, tri, i, j = around([(HOLE - 0.012, 0.004), (HOLE - 0.004, 0.034), (HOLE + 0.02, 0.040), (HOLE + 0.05, 0.036), (HOLE + 0.055, 0.026), (RING - 0.03, 0.028), (RING - 0.012, 0.022), (RING, 0.0)], 64)
    worn = noise(pos, 5, 401)
    paint(m, pos, tri, np.where(noise(middle(pos, tri) * (1, 1, 0), 2.2, 402) > 0.05, RUST, IRON), np.clip(0.42 + 0.25 * worn + 6 * (pos[:, 2] - 0.02) + 0.12 * noise(pos, 26, 403), 0.03, 1))
    for k in range(34):
        a, r = rng.uniform(0, 2 * np.pi), RING + abs(rng.normal(0.02, 0.05))
        size = rng.uniform(0.012, 0.035)
        faces = np.array([(0, 1, 2), (0, 2, 3), (0, 3, 4), (0, 4, 1), (5, 2, 1), (5, 3, 2), (5, 4, 3), (5, 1, 4)])
        ring = np.array([(np.cos(t), np.sin(t), 0) for t in np.arange(4) * np.pi / 2 + a]) * size * rng.uniform(0.7, 1.3, (4, 1))
        q = np.vstack([(0, 0, size * 0.7), ring, (0, 0, -size * 0.5)]) + (r * np.cos(a), r * np.sin(a), size * 0.2)
        m.add(q, outwards(q, faces, q.mean(0)), shade(STONE, 0.35 + 0.3 * rng.random() + 0.2 * rng.random(len(q))))
    # Slime that hangs over the edge.
    for k in range(16):
        a = rng.uniform(0, 2 * np.pi)
        t = np.linspace(0, 1, 7)
        r = HOLE + 0.030 - (0.07 + 0.13 * rng.random()) * t
        b = a + 0.012 * np.sin(4 * t + k)
        wide = rng.uniform(0.006, 0.012) * np.array((1.9, 1.3, 0.8, 0.6, 0.55, 0.9, 0.2))
        line = np.stack([r * np.cos(b), r * np.sin(b), np.interp(r, (HOLE - 0.02, HOLE, HOLE + 0.05), (0.018, 0.041, 0.040))], 1)
        m.add(*tube(line, wide, np.full(7, 0.005), 5, up=(0.01, 0.02, 1)), shade(SLIME, 0.12 + 0.25 * rng.random()))
    return m


def lid():
    m = Mesh(410)
    pos, tri, i, j = around([(0.001, 0.0), (LID - 0.01, 0.0), (LID, 0.008), (LID, 0.036), (LID - 0.012, 0.044), (LID - 0.05, 0.044), (LID - 0.056, 0.036), (0.42, 0.037), (0.20, 0.038), (0.001, 0.038)], 56)
    paint(m, pos, tri, np.where(np.isin(i, (1, 2, 3, 5)), RUST, IRON), np.clip(0.34 + 0.25 * noise(pos, 6, 412) + 0.12 * noise(pos, 30, 413) - 0.2 * (pos[:, 2] < 0.004), 0.03, 1))

    def plate(points, z, top, tone):
        """A flat raised piece, its corners counter-clockwise."""
        p, n = np.asarray(points, float), len(points)
        q = np.vstack([np.c_[p, np.full(n, z)], np.c_[p.mean(0) + (p - p.mean(0)) * 0.86, np.full(n, top)], [(*p.mean(0), top)]])
        k = np.arange(n)
        t = np.concatenate([np.stack([k, (k + 1) % n, n + (k + 1) % n], 1), np.stack([k, n + (k + 1) % n, n + k], 1), np.stack([n + k, n + (k + 1) % n, np.full(n, 2 * n)], 1)])
        m.add(q, t, shade(IRON, np.concatenate([np.full(n, tone - 0.25), np.full(n + 1, tone)])))

    # Raised diamonds, polished by feet; in the middle a grinning face of the mod's own.
    for r, count, size in ((0.27, 16, 0.036), (0.355, 22, 0.036), (0.44, 28, 0.036), (0.52, 34, 0.034)):
        for k in range(count):
            a = (k + (0.5 if count % 4 else 0)) / count * 2 * np.pi
            d, s = np.array((np.cos(a), np.sin(a))), np.array((-np.sin(a), np.cos(a)))
            plate([d * (r + size), d * r + s * size * 0.8, d * (r - size), d * r - s * size * 0.8], 0.036, 0.047, 0.55 + 0.25 * m.rng.random())
    a = np.linspace(0, 2 * np.pi, 41)
    m.add(*tube(np.stack([0.205 * np.cos(a), 0.205 * np.sin(a), np.full(41, 0.040)], 1), np.full(41, 0.009), np.full(41, 0.007), 6, up=(0.01, 0.02, 1)), shade(IRON, 0.75))
    for x in (-0.075, 0.075):
        plate([(x - 0.042, 0.050), (x, 0.030), (x + 0.042, 0.050), (x, 0.112)], 0.036, 0.048, 0.8)
    t = np.linspace(-1, 1, 15)
    m.add(*tube(np.stack([0.135 * t, -0.115 + 0.105 * t ** 2, np.full(15, 0.041)], 1), 0.012 * (1.05 - t ** 2 * 0.8), np.full(15, 0.007), 6, up=(0.01, 0.02, 1)), shade(IRON, 0.8))
    for x in np.linspace(-0.09, 0.09, 7):
        y = -0.115 + 0.105 * (x / 0.135) ** 2
        plate([(x - 0.010, y), (x, y - 0.042), (x + 0.010, y)], 0.036, 0.049, 0.85)
    for x in (-0.50, 0.50):  # holes to lift it by
        pos, tri, _, _ = around([(0.001, 0.0482), (0.020, 0.0482)], 10)
        m.add(pos + (x * 0.62, 0, 0), tri, np.full(len(pos), BLACK))
    return m


# Name: the shape, and how many files it is cut into (see build.py). scripts/lib/lurk.luau knows these.
PARTS = {'mh_hole': (hole, 2), 'mh_lid': (lid, 2)}
