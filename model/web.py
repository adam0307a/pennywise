"""The spider's webs: orb webs of five sizes that stand between two things, one that lies on the
ground, the ropes that hold them, and the silk round whoever is caught.

Metres. A web lies in the plane of x and z, +y is its normal; it is cut into cells, and every cell has
its origin in its own middle. A rope goes along +y and ends at a wall. The silk round a human has the
human's origin (1 m above the soles) and faces +y.
scripts/lib/net.luau knows SIZES, CORNERS, POWER, ROPE, TIE and FEET_AT.
"""
import functools

import numpy as np

from shapes import Mesh, noise, ramp, shade

SILK, DEW = 0, 16
# Name: half width, half height, cells across, cells up.
SIZES = {'a': (1.5, 1.7, 2, 1), 'b': (2.3, 2.3, 2, 2), 'c': (3.3, 2.7, 2, 2), 'd': (4.6, 3.0, 4, 2), 'e': (6.0, 3.2, 4, 2),
         'g': (3.6, 3.6, 4, 2)}
CORNERS = (0, 30, 65, 115, 150, 180, 210, 245, 295, 330)  # degrees: where ropes may hold a standing web
POWER = 3  # how square the outline of a standing web is; the one on the ground is round
ROPE, TIE = 3.6, 1.6
FEET_AT = -0.62  # the middle of the silk round the feet, from the human's origin
DEW_ROOM = 53000  # bytes: dew fills up a file to about this


def palette():
    colours = np.zeros((192, 4), np.uint8)
    colours[:, 3] = 255
    for at, a, b in ((SILK, (112, 116, 124), (246, 247, 250)), (DEW, (168, 186, 206), (255, 255, 255))):
        colours[at:at + 16, :3] = ramp(a, b)
    return colours.tobytes()


def thread(m, points, r, tone, sides=3, flat=1.0, normal=(0, 1, 0)):
    """A thread through `points`. `flat`: how thin it is along `normal`, for ribbons."""
    p = np.asarray(points, float)
    if len(p) < 2:
        return
    along = np.gradient(p, axis=0)
    along /= np.maximum(np.linalg.norm(along, axis=1, keepdims=True), 1e-9)
    one = np.broadcast_to(np.asarray(normal, float), p.shape)
    one = one - along * (one * along).sum(1, keepdims=True)
    one = one / np.maximum(np.linalg.norm(one, axis=1, keepdims=True), 1e-9)
    two = np.cross(along, one)
    a = (np.arange(sides) + 0.25) / sides * 2 * np.pi
    c, s = np.cos(a)[None, :, None], np.sin(a)[None, :, None]
    r = np.broadcast_to(np.asarray(r, float), len(p))[:, None, None]
    pos = (p[:, None] + (one[:, None] * c * flat + two[:, None] * s) * r).reshape(-1, 3)
    nor = one[:, None] * c + two[:, None] * s * flat
    nor = (nor / np.linalg.norm(nor, axis=2, keepdims=True)).reshape(-1, 3)
    i, j = np.meshgrid(np.arange(len(p) - 1) * sides, np.arange(sides), indexing='ij')
    q, k = (i + j).ravel(), (i + (j + 1) % sides).ravel()
    tri = np.concatenate([np.stack([q, k, k + sides], 1), np.stack([q, k + sides, q + sides], 1)])
    x, y, z = pos[tri[:, 0]], pos[tri[:, 1]], pos[tri[:, 2]]
    if (np.cross(y - x, z - x) * nor[tri[:, 0]]).sum() < 0:
        tri = tri[:, ::-1]
    m.add(pos, tri, shade(SILK, np.repeat(np.broadcast_to(tone, len(p)), sides)), nor)


def drops(m, at, r):
    """Dew: eight-sided, but shaded round."""
    d = np.array([(1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1.15), (0, 0, -1.3)], float)
    t = np.array([(0, 2, 4), (2, 1, 4), (1, 3, 4), (3, 0, 4), (2, 0, 5), (1, 2, 5), (3, 1, 5), (0, 3, 5)])
    n = len(at)
    pos = (at[:, None] + d[None] * r[:, None, None]).reshape(-1, 3)
    nor = np.tile(d / np.linalg.norm(d, axis=1, keepdims=True), (n, 1))
    m.add(pos, (t[None] + np.arange(n)[:, None, None] * 6).reshape(-1, 3), shade(DEW, np.repeat(m.rng.uniform(0.55, 1.0, n), 6)), nor)


def reach(a, b, power, angle):
    return (np.abs(np.cos(angle) / a) ** power + np.abs(np.sin(angle) / b) ** power) ** (-1 / power)


@functools.lru_cache(None)
def weave(size):
    """All threads of a web: { points (x, z), radius, tone }, and where dew may hang."""
    a, b, _, _ = SIZES[size]
    ground = size == 'g'
    rng = np.random.default_rng(700 + ord(size))
    corners = np.radians(np.arange(0, 360, 30) + rng.uniform(-6, 6, 12) if ground else CORNERS)
    rim = reach(a, b, 2 if ground else POWER, corners)
    if ground:
        rim *= rng.uniform(0.90, 1.0, 12)
    ends = np.stack([np.cos(corners) * rim, np.sin(corners) * rim], 1)
    out, dew = [], []
    fat = {'d': 1.2, 'e': 1.3}.get(size, 1.05)  # a big web is seen from further away: thicker threads

    # Spokes: every corner has one, and others between them end on the frame.
    spokes = []
    for i in range(len(corners)):
        p, q = ends[i], ends[(i + 1) % len(corners)]
        chord = np.linalg.norm(q - p)
        n = max(1, int(round(chord / (0.62 if a < 3 else 0.74))))
        at = np.arange(n) / n
        at[1:] += rng.uniform(-0.14, 0.14, n - 1) / n
        bow = 1 - 0.05 * np.sin(at * np.pi)  # the frame is pulled in a little by its spokes
        side = (p + (q - p) * at[:, None]) * bow[:, None]
        spokes += list(side)
        # The frame: a thick thread, and a thin one that wanders beside it.
        t = np.linspace(0, 1, 9)
        line = (p + (q - p) * t[:, None]) * (1 - 0.05 * np.sin(t * np.pi))[:, None]
        out.append((line, 0.019, 0.92))
        out.append((line * (1 - 0.030 * np.sin(t * np.pi) - 0.012 * rng.random(9) * np.sin(t * np.pi))[:, None], 0.009, 0.8))
    spokes = np.array(spokes)
    for k, end in enumerate(spokes):
        t = np.linspace(0.012, 1.0, 6)
        out.append((end * t[:, None], np.linspace(0.013, 0.0115, 6), 0.86 + 0.08 * rng.random()))

    # The catching thread goes round and round, hanging in between two spokes towards the middle.
    n, turns = len(spokes), int(round(b / (0.215 if a < 3 else 0.235)))
    first, last = 0.15, 0.955
    steps = n * turns
    t = first + (last - first) * (np.arange(steps + 1) / steps)
    t = t + rng.normal(0, 0.0045, len(t))
    at = spokes[np.arange(steps + 1) % n] * t[:, None]
    whole = rng.random(steps) > 0.022
    # Here and there a hole is torn, more of them far out.
    for _ in range(2 if size == 'a' else 5):
        hole = rng.integers(steps // 3, steps - 3 * n)
        for ring in range(rng.integers(2, 4)):
            whole[hole + ring * n:hole + ring * n + 1] = False
    line = [at[0]]
    for k in range(steps):
        p, q = at[k], at[k + 1]
        if whole[k]:
            long = np.linalg.norm(q - p)
            for s in ((0.5,) if long < 0.42 else (0.28, 0.72)):
                m = p + (q - p) * s
                m = m * (1 - min(0.16, 0.115 * long / max(np.linalg.norm(m), 0.1) * (4 * s * (1 - s))))
                line.append(m)
                dew.append((p + m) / 2)
                dew.append(m)
            line.append(q)
        else:
            out.append((np.array(line), 0.0088, 0.80 + 0.1 * rng.random()))
            loose = rng.uniform(0.25, 0.5)
            hang = np.array([q, q + (p - q) * loose * 0.4 - (0, 0.06), q + (p - q) * loose * 0.5 - (0, 0.17)]) if not ground else np.array([q, q + (p - q) * loose * 0.6, q + (p - q) * loose + q * 0.03])
            out.append((hang, 0.0075, 0.8))
            line = [q]
    out.append((np.array(line), 0.0088, 0.85))

    # The middle: a close net, and the thick zigzag band big spiders weave across it.
    w = np.linspace(0, 7 * 2 * np.pi, 7 * 14)
    r = np.linspace(0.02, 0.13, len(w)) * min(a, b)
    out.append((np.stack([np.cos(w) * r, np.sin(w) * r], 1), 0.0095, 0.95))
    for turn in ((90, 270) if not ground else (20, 110, 200, 290)):
        d = np.array([np.cos(np.radians(turn)), np.sin(np.radians(turn))])
        far = min(a, b) * 0.58
        k = np.arange(int(far / 0.042))
        wide = 0.075 * np.sin(np.clip(k / len(k) * 1.05 + 0.10, 0, 1) * np.pi) ** 0.6 + 0.010
        line = d * (0.13 + k / len(k) * far)[:, None] + np.array([-d[1], d[0]]) * (wide * np.where(k % 2 == 0, 1, -1))[:, None]
        out.append((line, 0.0125, 1.0))
    out = [(line, np.asarray(r) * fat, tone) for line, r, tone in out]
    return out, np.array(dew)


def pieces(points, r, edges_x, edges_z):
    """A thread cut at the edges of the cells: { cell, points, radii }."""
    p, r = np.asarray(points), np.broadcast_to(np.asarray(r, float), len(points))
    full, thick = [p[0]], [r[0]]
    for k in range(len(p) - 1):
        d = p[k + 1] - p[k]
        cuts = [(e - p[k][axis]) / d[axis] for axis, edges in ((0, edges_x), (1, edges_z)) for e in edges if abs(d[axis]) > 1e-9]
        for c in sorted(c for c in cuts if 1e-6 < c < 1 - 1e-6) + [1]:
            full.append(p[k] + d * c)
            thick.append(r[k] + (r[k + 1] - r[k]) * c)
    full, thick = np.array(full), np.array(thick)
    middle = (full[1:] + full[:-1]) / 2
    cell = np.searchsorted(edges_z, middle[:, 1]) * (len(edges_x) + 1) + np.searchsorted(edges_x, middle[:, 0])
    start = 0
    for k in range(1, len(cell) + 1):
        if k == len(cell) or cell[k] != cell[start]:
            yield cell[start], full[start:k + 1], thick[start:k + 1]
            start = k


def depth(p):
    """No web is quite flat: how far it is from its plane."""
    return 0.022 * np.sin(p[:, 0] * 1.7 + 0.6) * np.sin(p[:, 1] * 1.9 + 1.1)


def cell(size, number):
    def make():
        a, b, nx, nz = SIZES[size]
        edges_x, edges_z = np.linspace(-a, a, nx + 1)[1:-1], np.linspace(-b, b, nz + 1)[1:-1]
        i, k = number % nx, number // nx
        middle = np.array([(i + 0.5) / nx * 2 * a - a, 0, (k + 0.5) / nz * 2 * b - b])
        m = Mesh(710 + number)
        threads, dew = weave(size)
        flat = lambda p: np.stack([p[:, 0], depth(p), p[:, 1]], 1) - middle
        for points, r, tone in threads:
            for where, p, thick in pieces(points, r, edges_x, edges_z):
                if where == number:
                    thread(m, flat(p), thick, np.clip(tone + 0.10 * noise(flat(p) + middle, 1.3, 711), 0, 1))
        here = dew[(np.searchsorted(edges_z, dew[:, 1]) * nx + np.searchsorted(edges_x, dew[:, 0])) == number]
        # A vertex takes 30 bytes and a triangle 5, a drop has 6 and 8 of them.
        room = max(0, DEW_ROOM - 30 * m.n - 5 * sum(map(len, m.tri))) // 220
        here = here[m.rng.permutation(len(here))[:min(room, int(len(here) * 0.5))]]
        drops(m, flat(here) - (0, 0, 0.004), m.rng.uniform(0.6, 1.0, len(here)) ** 2 * 0.021)
        return m
    return make


def rope(length, tuft):
    """`tuft`: its far end is spread out where it sticks to a wall."""
    def make():
        m = Mesh(740 + tuft)
        half = length / 2
        end = half - 0.34 if tuft else half
        y = np.linspace(-half, end, max(4, int(length / 0.4)))
        thread(m, np.stack([0 * y, y, 0 * y], 1), 0.017, 0.92, 5, normal=(1, 0, 0))
        for k in range(3):  # thinner ones wound round it
            y = np.linspace(-half, end, int(length * 11))
            w = y * 5.5 + k * 2 * np.pi / 3
            thread(m, np.stack([np.cos(w) * 0.017, y, np.sin(w) * 0.017], 1), 0.0085, 0.82 + 0.06 * k, 3, normal=(0.3, 0, 1))
        if tuft:
            for k in range(11):
                w = k * 2.4 + m.rng.uniform(-0.3, 0.3)
                far = 0.05 + 0.21 * np.sqrt((k + 0.5) / 11)
                t = np.linspace(0, 1, 5)
                off = 0.012 + (far - 0.012) * t ** 1.5
                thread(m, np.stack([np.cos(w) * off, end - 0.10 + (0.44 + 0.14) * t, np.sin(w) * off], 1), 0.013 - 0.004 * t, 0.9, 3, normal=(np.sin(w), 0.1, np.cos(w)))
            for r, y in ((0.055, end + 0.12), (0.105, end + 0.23), (0.165, end + 0.325)):
                w = np.linspace(0, 2 * np.pi, 13)
                thread(m, np.stack([np.cos(w) * r, y + 0.02 * np.cos(w * 3), np.sin(w) * r], 1), 0.0075, 0.84, 3)
        return m
    return make


# Of the silk round a human: height, half width, half depth, how far the middle is in front.
BODY = np.array([(-0.93, 0.155, 0.135, 0.03), (-0.72, 0.165, 0.115, 0.0), (-0.45, 0.185, 0.130, 0.0), (-0.18, 0.262, 0.168, 0.0), (0.02, 0.288, 0.180, 0.0),
                 (0.20, 0.284, 0.182, 0.0), (0.36, 0.262, 0.172, 0.0), (0.45, 0.205, 0.145, 0.0), (0.50, 0.140, 0.120, 0.0)])


def skin(angle, z, out=0.0):
    w, d, y = [np.interp(z, BODY[:, 0], BODY[:, k]) for k in (1, 2, 3)]
    return np.stack([np.cos(angle) * (w + out), np.sin(angle) * (d + out) + y, z], 1)


def round_the_body():
    """Bands and threads wound round somebody from the ankles to the shoulders."""
    m = Mesh(760)
    rng = m.rng
    for k, (z, tilt, wide) in enumerate(((0.36, 0.05, 0.040), (0.23, -0.075, 0.046), (0.10, 0.045, 0.042), (-0.03, -0.055, 0.046), (-0.16, 0.06, 0.040), (-0.34, -0.05, 0.036), (-0.52, 0.045, 0.034), (-0.70, -0.04, 0.036), (-0.84, 0.03, 0.036))):
        w = np.linspace(0, 2 * np.pi, 29)
        at = z + tilt * np.sin(w + k * 1.9) + 0.012 * np.sin(3 * w + k)
        p = skin(w, at, 0.004 * (k % 3))
        out = np.stack([np.cos(w), np.sin(w), 0 * w], 1)
        thread(m, p, wide * (1 + 0.16 * np.sin(2 * w + k)), 0.86 + 0.10 * np.sin(5 * w + k), 5, 0.20, out)
    for way, turns, low, high, r in ((1, 11, -0.90, 0.47, 0.0125), (-1, 8.5, -0.86, 0.45, 0.0115), (1, 5.5, -0.60, 0.40, 0.0140)):
        w = np.linspace(0, turns * 2 * np.pi, int(turns * 15))
        z = low + (high - low) * w / w[-1] + 0.030 * np.sin(w * 0.53 + turns) + 0.022 * np.sin(w + turns)
        out = np.stack([np.cos(w * way), np.sin(w * way), 0 * w], 1)
        thread(m, skin(w * way, z, 0.012), r, 0.90 + 0.08 * np.sin(w * 1.7), 3, 1.0, out)
    for _ in range(15):  # slanting ones from one side to the other
        w = rng.uniform(0, 2 * np.pi) + np.linspace(0, rng.uniform(1.2, 2.4), 8)
        z = rng.uniform(-0.8, 0.2) + np.linspace(0, rng.uniform(0.15, 0.42), 8)
        thread(m, skin(w, np.minimum(z, 0.47), 0.018), 0.0085, 0.97, 3, 1.0, np.stack([np.cos(w), np.sin(w), 0 * w], 1))
    return m


WEB_AT = 0.20  # how far in front of a caught human the web is


def grip():
    """Threads from somebody's front out into the web behind it, like a small web of its own."""
    m = Mesh(770)
    rng = m.rng
    ends = []
    for k in range(22):
        w = (k + rng.uniform(-0.25, 0.25)) / 22 * 2 * np.pi
        inner = np.array([np.cos(w) * 0.20, 0.13, np.sin(w) * 0.42 - 0.12])
        outer = np.array([np.cos(w) * rng.uniform(0.48, 0.66), WEB_AT, np.sin(w) * rng.uniform(0.74, 0.94) - 0.12])
        ends.append((inner, outer))
        t = np.linspace(0, 1, 5)[:, None]
        p = inner + (outer - inner) * t
        p[:, 1] = inner[1] + (WEB_AT - inner[1]) * t[:, 0] ** 0.6
        thread(m, p, np.linspace(0.016, 0.003, 5), 0.93, 3)
    for t in (0.18, 0.38, 0.60, 0.86):
        ring = [a + (b - a) * (t + rng.uniform(-0.05, 0.05)) for a, b in ends]
        ring.append(ring[0])
        line = [ring[0]]
        for p, q in zip(ring, ring[1:]):
            line += [(p + q) / 2 * (0.95, 1, 0.95), q]
        line = np.array(line)
        line[:, 1] = 0.13 + (WEB_AT - 0.13) * t ** 0.6
        thread(m, line, 0.0095, 0.88, 3)
    return m


def round_the_feet():
    """Silk that climbs from the ground up somebody's legs. Origin FEET_AT from the human's."""
    m = Mesh(780)
    rng = m.rng
    low, high = -1.0 - FEET_AT, 0.0 - FEET_AT  # the ground, and as high as it gets
    for k in range(30):
        w = (k + rng.uniform(-0.3, 0.3)) / 30 * 2 * np.pi
        far, top = rng.uniform(0.38, 0.72), low + (high - low) * rng.uniform(0.35, 0.95)
        t = np.linspace(0, 1, 7)
        z = low + 0.012 + (top - low) * t ** 2.1
        body = skin(np.full(7, w), z + FEET_AT, 0.008)
        off = far * (1 - t) ** 1.25
        p = np.stack([np.cos(w) * off + body[:, 0] * t ** 0.5, np.sin(w) * off + body[:, 1] * t ** 0.5, z], 1)
        thread(m, p, np.linspace(0.010, 0.0135, 7), 0.90, 3, normal=(np.cos(w), np.sin(w), 0.3))
    for r, z in ((0.55, low + 0.012), (0.42, low + 0.018), (0.30, low + 0.045), (0.235, low + 0.11)):
        w = np.linspace(0, 2 * np.pi, 27)
        thread(m, np.stack([np.cos(w) * r * (1 + 0.07 * np.sin(5 * w)), np.sin(w) * r * (1 + 0.07 * np.cos(4 * w)), 0 * w + z], 1), 0.0095, 0.86, 3, normal=(0, 0, 1))
    return m


# Name: the shape, and how many files it is cut into (see build.py).
PARTS = {'wb_%s_%d' % (size, k + 1): (cell(size, k), 1) for size, (_, _, nx, nz) in SIZES.items() for k in range(nx * nz)}
PARTS.update({'wb_rope': (rope(ROPE, 1), 1), 'wb_line': (rope(ROPE, 0), 1), 'wb_tie': (rope(TIE, 1), 1),
              'wb_wrap': (round_the_body, 2), 'wb_grip': (grip, 1), 'wb_feet': (round_the_feet, 1)})
