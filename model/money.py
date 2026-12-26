"""A fan of banknotes, held at its lower end, and a heap of them that lies on the ground. The notes are
made up: a frame, an oval and a $.

Metres; the fan: +z up along it, +y the way he looks. Origin in the middle of the shape, so that the game
finds it; the hand holds it GRIP below that (scripts/lib/money.luau knows the number). The heap: +z up,
origin on the ground in its middle.
"""
import numpy as np

from shapes import Mesh, curve, noise, ramp, shade

NOTE, INK, PAPER = 0, 16, 32
WIDE, LONG = 0.100, 0.230  # a little bigger than real ones, or they are not seen from across the street
COUNT, OPEN = 3, 0.40  # notes; radians from the middle one to the outermost
PIVOT = 0.030  # the notes turn about a place this far from their lower end
GRIP = 0.095
LAYER, GAP = 0.00045, 0.0056  # metres between what is printed on top of each other; between two notes: more than ten layers and SKIN twice
SKIN = 0.0003
BEND = 0.5  # 1/metres


def palette():
    colours = np.zeros((192, 4), np.uint8)
    colours[:, 3] = 255
    for at, a, b in ((NOTE, (18, 46, 24), (122, 186, 112)), (INK, (4, 22, 10), (30, 92, 48)), (PAPER, (70, 88, 58), (214, 228, 184))):
        colours[at:at + 16, :3] = ramp(a, b)
    return colours.tobytes()


def strip(line, width):
    """A flat band `width` wide along a line of points (x, z)."""
    p = np.asarray(line, float)
    along = np.gradient(p, axis=0)
    along /= np.linalg.norm(along, axis=1, keepdims=True)
    side = np.stack([-along[:, 1], along[:, 0]], 1) * width / 2
    n = len(p)
    tri = [t for i in range(n - 1) for t in ((i, i + 1, n + i), (i + 1, n + i + 1, n + i))]
    return np.vstack([p + side, p - side]), tri


def plate(x0, x1, z0, z1, rows=7, columns=4):
    p = [(x, z) for z in np.linspace(z0, z1, rows) for x in np.linspace(x0, x1, columns)]
    tri = []
    for i in range(rows - 1):
        for j in range(columns - 1):
            q = i * columns + j
            tri += [(q, q + 1, q + columns), (q + 1, q + columns + 1, q + columns)]
    return p, tri


def oval(rx, rz, sides=20):
    a = np.arange(sides) / sides * 2 * np.pi
    ring = np.stack([rx * np.cos(a), rz * np.sin(a)], 1)
    tri = [(0, k + 1, (k + 1) % sides + 1) for k in range(sides)]
    for k in range(sides):
        q, r = k + 1, (k + 1) % sides + 1
        tri += [(q, q + sides, r), (r, q + sides, r + sides)]
    return np.vstack([[0, 0], ring / 2, ring]) + (0, LONG / 2), tri


def printed():
    """What is on a note: points (x from the middle line, z from the lower end), triangles, layer, colours, tone."""
    w, e = WIDE / 2, 0.007
    yield (*plate(-w, w, 0, LONG), 0, PAPER, 0.80)
    yield (*plate(-w + e, w - e, e, LONG - e), 1, INK, 0.85)
    yield (*plate(-w + 1.7 * e, w - 1.7 * e, 1.7 * e, LONG - 1.7 * e), 2, NOTE, 0.74)
    yield (*oval(0.0315, 0.051), 3, INK, 0.70)
    yield (*oval(0.0275, 0.046), 4, PAPER, 0.92)
    s = curve([(0.0130, 0.0200), (0.0050, 0.0262), (-0.0085, 0.0225), (-0.0110, 0.0110), (0, 0.0005), (0.0110, -0.0110), (0.0085, -0.0225), (-0.0050, -0.0262), (-0.0130, -0.0200)], 20)
    yield (*strip(s + (0, LONG / 2), 0.0068), 5, INK, 0.45)
    yield (*strip([(0, LONG / 2 - 0.035), (0, LONG / 2), (0, LONG / 2 + 0.035)], 0.0046), 5, INK, 0.45)
    for x in (-1, 1):
        for z in (0.034, LONG - 0.034):
            yield (*plate(x * 0.0245 - 0.0085, x * 0.0245 + 0.0085, z - 0.0125, z + 0.0125, 2, 2), 3, PAPER, 0.88)
            yield (*plate(x * 0.0245 - 0.0025, x * 0.0245 + 0.0025, z - 0.0080, z + 0.0080, 2, 2), 4, INK, 0.45)


def fan():
    m = Mesh(700)
    for k in range(COUNT):
        t = (k - (COUNT - 1) / 2) / ((COUNT - 1) / 2)
        c, s = np.cos(OPEN * t), np.sin(OPEN * t)
        for side in (1, -1):  # both faces are printed; the player mostly sees the back
            for p, tri, layer, colour, tone in printed():
                p, tri = np.asarray(p, float), np.asarray(tri)
                x, z = -side * p[:, 0], p[:, 1] - PIVOT  # to be read from either side
                # They bend back. It goes by how far from the hand, so that no note gets into its neighbour.
                y = GAP * (k - (COUNT - 1) / 2) - BEND * (x ** 2 + z ** 2) + side * (SKIN + LAYER * layer)
                pos = np.stack([x * c + z * s, y, z * c - x * s], 1)
                a, b, d = pos[tri[:, 0]], pos[tri[:, 1]], pos[tri[:, 2]]
                away = np.cross(b - a, d - a)[:, 1] * side < 0
                tri = np.where(away[:, None], tri[:, ::-1], tri)
                # Darker towards the hand, where the notes lie on each other.
                lit = tone * (0.55 + 0.45 * np.clip((z + PIVOT) / 0.10, 0, 1)) + 0.05 * noise(pos, 14, 701 + k)
                m.add(pos - (0, 0, GRIP), tri, shade(colour, np.clip(lit, 0.03, 1)))
    return m


LYING, SPREAD = 5, 0.23  # notes; metres from the middle to the outermost one's


def heap():
    """Notes dropped on each other: each lies on whatever is under it."""
    m, rng = Mesh(720), np.random.default_rng(29)
    lie = []  # x, y, cosine, sine, how it curls, height

    def bent(k, u, v):
        curl, skew = k[4]
        return curl * v ** 2 + skew * u * v

    def over(k, x, y):
        """A note's height at places, -1 where it is not."""
        u, v = (x - k[0]) * k[2] + (y - k[1]) * k[3], (y - k[1]) * k[2] - (x - k[0]) * k[3]
        inside = (abs(u) <= WIDE / 2 + 0.004) & (abs(v) <= LONG / 2 + 0.004)
        return np.where(inside, k[5] + bent(k, u, v), -1)

    u, v = [a.ravel() for a in np.meshgrid(np.linspace(-WIDE / 2, WIDE / 2, 13), np.linspace(-LONG / 2, LONG / 2, 27))]
    for n in range(LYING):
        far, way = SPREAD * np.sqrt((n + 0.3) / LYING), n * 2.4 + rng.uniform(-0.4, 0.4)
        a = rng.uniform(0, 2 * np.pi)
        k = [far * np.cos(way), far * np.sin(way), np.cos(a), np.sin(a), (rng.uniform(0.15, 1.1), rng.uniform(-0.5, 0.5)), 0]
        x, y = k[0] + u * k[2] - v * k[3], k[1] + u * k[3] + v * k[2]
        under = np.max([over(o, x, y) for o in lie] + [np.zeros(len(x))], axis=0)
        k[5] = (under - bent(k, u, v)).max() + 0.004
        lie.append(k)
    for n, k in enumerate(lie):
        for face in (1, -1):
            for p, tri, layer, colour, tone in printed():
                if face < 0 and layer:
                    continue  # from below only the paper is seen, where a note curls up
                p, tri = np.asarray(p, float), np.asarray(tri)
                u1, v1 = p[:, 0], p[:, 1] - LONG / 2
                pos = np.stack([k[0] + u1 * k[2] - v1 * k[3], k[1] + u1 * k[3] + v1 * k[2], k[5] + bent(k, u1, v1) + (SKIN + LAYER * layer) * face], 1)
                a, b, d = pos[tri[:, 0]], pos[tri[:, 1]], pos[tri[:, 2]]
                away = np.cross(b - a, d - a)[:, 2] * face < 0
                tri = np.where(away[:, None], tri[:, ::-1], tri)
                m.add(pos, tri, shade(colour, np.clip(tone * (0.80 + 0.02 * n) + 0.05 * noise(pos, 9, 731 + n), 0.03, 1)))
    return m


# Name: the shape, and how many files it is cut into (see build.py).
PARTS = {'mn_fan': (fan, 3), 'mn_heap': (heap, 3)}
