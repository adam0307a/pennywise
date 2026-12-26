"""Pennywise, the dancing clown, as triangle meshes. Metres; made for a body 1.15 times human size.

This is the model of the "zifir" slot: piece names, counts and joints follow model/zifir.py so the
costume scripts do not change. Axes and origins match zifir.py / kasvet.py; the soles rest at
z = -0.080 below the ankle. A high, chalk-white sculpted face with glowing amber eyes and a wide
fanged grin, a thick swept-back copper-orange mane, a three-tier pleated ivory ruff, a tailored
antique silver-ivory doublet with crimson braided cords and yarn pom-poms, white gloves, and
creased black boots.
"""
import numpy as np

from kasvet import cloth, grid, groove, sheet
from shapes import Mesh, ball, curve, noise, ramp, shade, smooth, tube
from zifir import hull, middle, outwards, paint

# Palette places: 12 ramps of 16 shades, dark to light (192 colours total).
# SHADOW sits at index 16, the same place kasvet.PAINT has, so any kasvet helper painting a
# lining stays dark.
SKIN, SHADOW, SUIT, RUFF, CRIMSON, POMPOM, GLOVE, HAIR, TOOTH, GUM, BOOT, AMBER = range(0, 192, 16)

SUIT_COL = lambda i, j: np.full(len(i), SUIT)
BOOT_COL = lambda i, j: np.full(len(i), BOOT)


def palette():
    colours = np.zeros((192, 4), np.uint8)
    colours[:, 3] = 255
    for at, a, b in (
        (SKIN, (60, 56, 56), (250, 247, 242)),        # chalk-white greasepaint, cool grey hollows
        (SHADOW, (5, 5, 8), (44, 42, 52)),            # sockets, pupils, mouth depth
        (SUIT, (66, 61, 56), (246, 240, 226)),        # antique silver-ivory silk doublet and breeches
        (RUFF, (78, 68, 54), (250, 243, 226)),        # warm ivory pleated ruff, cuffs and laces
        (CRIMSON, (74, 5, 9), (232, 34, 30)),         # face paint, nose, lips, braided cords
        (POMPOM, (116, 8, 12), (255, 62, 44)),        # plush crimson yarn pom-poms
        (GLOVE, (114, 108, 102), (252, 248, 242)),    # warm white cotton gloves
        (HAIR, (48, 16, 5), (255, 138, 42)),          # dark auburn roots to fiery copper-orange tips
        (TOOTH, (130, 114, 82), (252, 246, 224)),     # yellowed sclera and individual teeth
        (GUM, (24, 4, 8), (136, 28, 32)),             # dark recessed mouth
        (BOOT, (10, 9, 11), (86, 82, 80)),            # creased black Victorian leather
        (AMBER, (168, 76, 6), (255, 214, 68)),        # glowing amber-gold irises (zf_glow)
    ):
        colours[at:at + 16, :3] = ramp(a, b)
    return colours.tobytes()


# --- shared Pennywise helpers (modeled on kasvet.py) ---

def cord(m, line, n, thick, twists, colour=CRIMSON, sides=6, base_tone=0.60):
    """Braided twisted cord modeled on kasvet.rope(), parameterized by colour ramp."""
    c = curve(line, n)
    pos, tri = tube(c, np.full(n, thick), np.full(n, thick), sides, up=(0.02, 0.03, 1.0))
    i, j = np.repeat(np.arange(n), sides), np.tile(np.arange(sides), n)
    wave = np.sin(3 * j / sides * 2 * np.pi + twists * 2 * np.pi * i / n)
    lit = np.append(base_tone + 0.30 * wave, (base_tone * 0.75, base_tone * 0.75))
    grow = np.append(1.0 + 0.16 * wave, (1.0, 1.0))[:, None]
    centre = np.vstack([np.repeat(c, sides, 0), c[0], c[-1]])
    m.add(centre + (pos - centre) * grow, tri, shade(colour, np.clip(lit, 0.08, 1.0)))


def pompom(m, at, r, seed=201, tufts=24):
    """Soft fuzzy dusk-readable crimson yarn pom-pom: large core + short blunt overlapping tufts."""
    at = np.asarray(at, float)
    rng = np.random.default_rng(seed)
    t = np.linspace(0.08, np.pi - 0.08, 7)
    c = at + np.stack([0 * t, 0 * t, -np.cos(t) * r * 0.90], 1)
    pos, tri = tube(c, np.sin(t) * r * 0.90, np.sin(t) * r * 0.90, 12, up=(0, 1, 0))
    d_core = pos - at
    m.add(pos + d_core * (0.08 * noise(pos, 45, seed))[:, None], outwards(pos, tri, at),
          shade(POMPOM, np.clip(0.50 + 0.30 * (pos[:, 2] - at[2]) / r + 0.14 * noise(pos, 40, seed + 1), 0.30, 0.98)))
    for _ in range(tufts):
        d = rng.normal(size=3)
        d /= np.maximum(np.linalg.norm(d), 1e-8)
        ln = r * rng.uniform(0.84, 1.00)
        line = at + d * np.array((r * 0.35, ln * 0.72, ln))[:, None]
        w = r * rng.uniform(0.28, 0.36)
        t_pos, t_tri = tube(line, (w, w * 0.96, w * 0.58), (w, w * 0.96, w * 0.58), 4, up=(0.31, 0.52, 0.79))
        lit = np.append(np.repeat((0.52, 0.76, 0.94), 4), (0.50, 0.94))
        m.add(t_pos, t_tri, shade(POMPOM, lit))


def facing(m, pos, tri, colour):
    """Adds something painted on the face, turned outwards."""
    m.add(pos, outwards(pos, tri, np.array((0.0, -0.30, 0.05))), colour)


def ribbon(m, line, wide, colour, tone, lift=0.0016, across=3):
    """A crisp painted line conforming to the face surface: points (x, z), widths."""
    p, wide = np.asarray(line, float), np.broadcast_to(wide, len(line))
    d = np.gradient(p, axis=0)
    n = np.stack([-d[:, 1], d[:, 0]], 1) / np.maximum(np.linalg.norm(d, axis=1, keepdims=True), 1e-9)
    q = np.stack([p + n * wide[:, None] * k for k in np.linspace(-1, 1, across)], 1).reshape(-1, 2)
    facing(m, on_face(q, lift), grid(len(p), across, False)[0], shade(colour, tone))


# --- the head: origin at the bottom of the skull ---

# (height, half width, how far forward, how far back) — high bulbous forehead dome, narrow chin
HEAD = curve([
    (-0.158, 0.010, 0.090, 0.006),
    (-0.146, 0.034, 0.110, 0.018),
    (-0.122, 0.054, 0.114, 0.034),
    (-0.082, 0.072, 0.112, 0.058),
    (-0.034, 0.089, 0.110, 0.090),
    ( 0.016, 0.102, 0.114, 0.118),
    ( 0.066, 0.109, 0.118, 0.138),
    ( 0.116, 0.109, 0.121, 0.143),
    ( 0.166, 0.099, 0.117, 0.130),
    ( 0.206, 0.080, 0.098, 0.102),
    ( 0.231, 0.050, 0.070, 0.068),
    ( 0.244, 0.022, 0.034, 0.032),
    ( 0.249, 0.005, 0.007, 0.007),
], 300)

EYE = (0.045, 0.070)
EYE_WIDE, EYE_HIGH, EYE_SLANT = 0.0285, 0.0170, 0.20
SMILE_WIDE = 0.061


def side_of(z, k):
    return np.interp(z, HEAD[:, 0], HEAD[:, k])


def smile(x):
    """Height of mouth centerline and half its opening at horizontal coordinate x."""
    s = np.abs(x)
    return -0.085 + 7.6 * (s ** 2), 0.0230 * np.clip(1.0 - (s / SMILE_WIDE) ** 2, 0.0, 1.0) ** 0.55


def in_eye(x, z):
    s, dz = np.abs(x) - EYE[0], z - EYE[1]
    c, k = np.cos(EYE_SLANT), np.sin(EYE_SLANT)
    return np.hypot((s * c + dz * k) / EYE_WIDE, (-s * k + dz * c) / EYE_HIGH)


def in_mouth(x, z):
    mid, h = smile(x)
    return np.where(h > 1e-4, np.abs(z - mid) / np.maximum(h, 1e-4), 9.0)


def front(x, z):
    """Forward depth (+y) of Pennywise's deeply sculpted face using groove() & Gaussians."""
    x, z = np.broadcast_arrays(np.asarray(x, float), np.asarray(z, float))
    w, d, s = side_of(z, 1), side_of(z, 2), np.abs(x)
    y = d * np.clip(1.0 - (s / np.maximum(w, 1e-6)) ** 2, 0.0, 1.0) ** 0.50
    edge = np.clip((w - s) / 0.02, 0.0, 1.0)
    g = lambda a, b, ra, rb: np.exp(-(a / ra) ** 2 - (b / rb) ** 2)
    eye, mouth = in_eye(x, z), in_mouth(x, z)

    # High bulbous dome forehead with subtle frown creases
    more = 0.016 * g(x, z - 0.162, 0.068, 0.052)
    for k, h in enumerate((0.145, 0.166)):
        more -= 0.0024 * np.exp(-((z - h + 0.08 * s - 1.0 * s ** 2 - 0.002 * np.sin(65 * x + k)) / 0.0044) ** 2) * np.clip((0.066 - s) / 0.02, 0.0, 1.0)
    # Heavy overhanging angry brow bone dipping toward glabella + vertical frown furrow
    along = np.clip((s - 0.010) / 0.060, 0.0, 1.0)
    more += 0.021 * np.exp(-((z - (0.084 + 0.022 * along)) / 0.013) ** 2) * np.clip((0.086 - s) / 0.024, 0.0, 1.0) * np.clip(s / 0.012, 0.45, 1.0)
    more -= 0.009 * groove(x, z, [(0.008, 0.082), (0.011, 0.118)], 0.0038)
    # Nose bridge, prominent cheekbones, hollow lower cheeks, narrow pointed chin
    more += 0.015 * g(s, z - 0.042, 0.012, 0.028)
    more += 0.020 * g(s - 0.058, z - 0.010, 0.024, 0.018) - 0.014 * g(s - 0.072, z + 0.044, 0.020, 0.029)
    more += 0.020 * g(s, z + 0.132, 0.022, 0.016) - 0.006 * g(s, z + 0.108, 0.022, 0.010)
    # Nasolabial smile folds & lower eye bags
    more -= 0.010 * groove(x, z, [(0.020, 0.014), (0.042, -0.008), (0.060, -0.036), (0.056, -0.062)], 0.0052)
    more += 0.006 * groove(x, z, [(0.028, 0.024), (0.050, 0.004), (0.068, -0.024)], 0.0075)
    more -= 0.004 * groove(x, z, [(0.022, 0.046), (0.046, 0.038), (0.070, 0.048)], 0.0042)
    # Deeply carved eye sockets (~3.2 cm) + sculpted rim
    more -= 0.033 * np.clip(1.42 - eye, 0.0, 1.0) ** 1.18
    more += 0.004 * np.exp(-((eye - 1.52) / 0.22) ** 2)
    # Deep mouth opening + cheek dimple corners
    lips = s < SMILE_WIDE * 1.04
    more -= 0.031 * np.clip(1.34 - mouth, 0.0, 1.0) * lips * np.clip((SMILE_WIDE * 1.04 - s) / 0.010, 0.0, 1.0)
    more -= 0.008 * g(s - SMILE_WIDE * 0.96, z + 0.060, 0.009, 0.010)
    more += 0.005 * np.exp(-((np.clip(mouth, 0, 6) - 1.55) / 0.28) ** 2) * lips
    return y + more * edge


def on_face(points, lift=0.0):
    p = np.asarray(points, float)
    return np.stack([p[:, 0], front(p[:, 0], p[:, 1]) + lift, p[:, 1]], 1)


def _sharp_tooth(mesh, base_x, base_y, base_z, w, d, length, point_dir, tone_lo=0.68, tone_hi=0.95):
    """Individual sculpted sharp tapered tooth (5 sides x 4 rings to sharp tip)."""
    sides, rings = 5, 4
    t = np.linspace(0.0, 1.0, rings)
    z = base_z + point_dir * length * t
    wt = w * np.array([1.0, 0.94, 0.62, 0.0])
    dt = d * np.array([1.0, 0.90, 0.56, 0.0])
    y_curve = base_y + 0.0022 * np.sin(t * np.pi * 0.85)
    a = np.arange(sides) / sides * 2 * np.pi + np.pi * 0.1
    ca, sa = np.cos(a), np.sin(a)
    ring_pts = np.stack([
        base_x + wt[:-1, None] * ca[None, :],
        y_curve[:-1, None] + dt[:-1, None] * sa[None, :],
        np.broadcast_to(z[:-1, None], (rings - 1, sides)),
    ], -1).reshape(-1, 3)
    pos = np.vstack([ring_pts, [[base_x, y_curve[-1], z[-1]]]])
    tip_idx = len(pos) - 1
    tri = grid(rings - 1, sides, True)[0]
    j = np.arange(sides)
    last_r = (rings - 2) * sides
    cone = np.stack([last_r + j, last_r + (j + 1) % sides, np.full(sides, tip_idx)], 1)
    tri = outwards(pos, np.vstack([tri, cone]), np.array((base_x, base_y, base_z + point_dir * length * 0.35)))
    v_t = np.append(np.repeat(t[:-1], sides), 1.0)
    mesh.add(pos, tri, shade(TOOTH, tone_lo + (tone_hi - tone_lo) * v_t))


def mask():
    """Front face with kasvet.head()-style Laplacian `deep` + `dirt` crevice shading."""
    m = Mesh(201)
    rows, cols = 54, 48
    z = np.interp(np.linspace(0, 1, rows), (0, 0.05, 0.93, 1), (-0.158, -0.140, 0.232, 0.248))
    u = np.linspace(-1.0, 1.0, cols)
    a = np.radians(90.0 * (0.72 * u + 0.28 * (u ** 3)))
    x = side_of(z, 1)[:, None] * np.sin(a)[None]
    zz = np.broadcast_to(z[:, None], x.shape)
    y = front(x, zz)
    y[:, [0, -1]] = 0.0
    pos = np.stack([x, y, zz], -1).reshape(-1, 3)
    tri = outwards(pos, grid(rows, cols, False)[0], np.array((0.0, -0.25, 0.05)))

    # kasvet.head()-style Laplacian hollow shading: `deep` = how far a point lies behind its neighbours
    soft = y.copy()
    for _ in range(14):
        left = np.hstack([soft[:, :1], soft[:, :-1]])
        right = np.hstack([soft[:, 1:], soft[:, -1:]])
        up = np.vstack([soft[:1], soft[:-1]])
        down = np.vstack([soft[1:], soft[-1:]])
        soft = (soft + left + right + up + down) / 5.0
    deep = (y - soft).ravel()
    px, pz = pos[:, 0], pos[:, 2]
    lit = 0.80 + 52 * np.clip(deep, -0.012, 0.0045) + 0.08 * noise(pos, 10, 202) + 0.05 * noise(pos, 36, 203)
    lit -= 0.26 * np.clip(noise(pos, 7, 204) - 0.30, 0, 1)
    lit -= 0.22 * np.clip(np.abs(px) / side_of(pz, 1).clip(0.02) - 0.62, 0, 1)
    lit -= 0.16 * np.clip((pz - 0.19) / 0.06, 0, 1) + 0.16 * np.clip((-0.11 - pz) / 0.05, 0, 1)
    lit -= 0.36 * np.clip(2.2 - in_eye(px, pz), 0, 1)

    # kasvet.head()-style `dirt` darkened into every anatomical groove & wrinkle
    dirt = 0.44 * groove(px, pz, [(0.020, 0.014), (0.042, -0.008), (0.060, -0.036), (0.056, -0.062)], 0.0058)
    dirt += 0.40 * groove(px, pz, [(0.008, 0.082), (0.011, 0.118)], 0.0045)
    dirt += 0.32 * groove(px, pz, [(0.022, 0.046), (0.046, 0.038), (0.070, 0.048)], 0.0052)
    dirt += 0.28 * groove(px, pz, [(0.0, -0.108), (0.022, -0.106)], 0.0055)
    for k, h in enumerate((0.145, 0.166)):
        dirt = dirt + 0.24 * np.exp(-((pz - h + 0.08 * np.abs(px) - 1.0 * px ** 2 - 0.002 * np.sin(65 * px + k)) / 0.0048) ** 2) * np.clip((0.066 - np.abs(px)) / 0.02, 0, 1)
    dirt = dirt + 0.26 * np.exp(-((np.abs(px) - 0.072) / 0.018) ** 2 - ((pz + 0.044) / 0.032) ** 2)
    lit -= dirt * (0.8 + 0.4 * noise(pos, 24, 215))

    c = middle(pos, tri)
    mouth_c = (in_mouth(c[:, 0], c[:, 2]) < 1.0) & (np.abs(c[:, 0]) < SMILE_WIDE)
    eye_c = in_eye(c[:, 0], c[:, 2]) < 1.05
    kind = np.where(mouth_c, GUM, np.where(eye_c, SHADOW, SKIN))
    v_lit = np.clip(np.where(in_mouth(px, pz) < 1.02, 0.04, lit), 0.04, 1.0)
    paint(m, pos, tri, kind, v_lit)

    # Hooded eyes: smeared dark eyeshadow rim, yellowed sclera, crisp dark pupil, angry V-brows
    for side in (-1, 1):
        ex, ez = side * EYE[0], EYE[1]
        ey = float(front(ex, ez)) + 0.0148
        # Eyeball (slightly yellowed sclera visible on both sides of the iris)
        ep, et = ball((ex, ey - 0.0034, ez), (0.0228, 0.0145, 0.0162), 7, 12)
        scl_ao = 0.42 * np.clip((ep[:, 2] - (ez + 0.002)) / 0.011, 0, 1)
        m.add(ep, et, shade(TOOTH, np.clip(0.84 - scl_ao - 0.24 * np.abs(ep[:, 0] - ex) / 0.023 + 0.12 * noise(ep, 55, 205), 0.15, 0.98)))
        # Crisp dark pupil proud of zf_glow
        pp, pt = ball((ex + side * 0.0006, ey + 0.0092, ez - 0.0006), (0.0056, 0.0024, 0.0056), 5, 8)
        m.add(pp, pt, shade(SHADOW, 0.02))

        # Smeared dark upper-lid hood lowering over top ~30% of the eye + crisp lower lash crease
        tu = np.linspace(-0.98, 0.98, 13)
        hx = side * (EYE[0] + tu * EYE_WIDE * 1.05)
        hz = EYE[1] + 0.0100 * np.sqrt(np.clip(1.0 - tu ** 2, 0, 1)) + side * tu * 0.0026
        m.add(*tube(on_face(np.stack([hx, hz], 1), 0.0038), 0.0074 * (1 - 0.4 * tu ** 2) + 0.0015, np.full(13, 0.0050), 6, up=(0, 1, 0)), shade(SHADOW, 0.08))
        lx = side * (EYE[0] + tu * EYE_WIDE * 0.98)
        lz = EYE[1] - 0.0136 * np.sqrt(np.clip(1.0 - tu ** 2, 0, 1)) + side * tu * 0.0018
        m.add(*tube(on_face(np.stack([lx, lz], 1), 0.0016), 0.0028 * (1 - 0.35 * tu ** 2) + 0.0008, np.full(13, 0.0025), 5, up=(0, 1, 0)), shade(SHADOW, 0.14))

        # Angry V-scowl eyebrows proud of face paint (no stripe collision!)
        bx = side * np.array([0.015, 0.030, 0.046, 0.061, 0.073])
        bz = np.array([0.083, 0.090, 0.099, 0.105, 0.100])
        ribbon(m, np.stack([bx, bz], 1), np.array([0.0046, 0.0044, 0.0036, 0.0024, 0.0010]), SHADOW, 0.08, lift=0.0032, across=3)

    # Smoothly blended 100% SKIN nose bridge + glossy crimson horizontal bean tip
    bridge = curve([
        (0.0, float(front(0.0, 0.072)) - 0.005, 0.074),
        (0.0, float(front(0.0, 0.044)) + 0.009, 0.045),
        (0.0, float(front(0.0, 0.016)) + 0.022, 0.016),
        (0.0, float(front(0.0, 0.000)) + 0.021, 0.000),
    ], 10)
    nr = np.interp(np.linspace(0, 1, 10), (0, 0.35, 0.78, 1), (0.0102, 0.0114, 0.0150, 0.0098))
    npos, ntri = tube(bridge, nr, nr * 1.02, 10, up=(0, 0.25, 1))
    m.add(npos, ntri, shade(SKIN, 0.80 + 0.08 * np.clip((npos[:, 2] - 0.01) / 0.06, 0, 1) - 0.16 * np.clip((np.abs(npos[:, 0]) - 0.008) / 0.008, 0, 1)))
    ntip = np.array([0.0, float(front(0.0, 0.001)) + 0.027, 0.001])
    bp, bt = ball(ntip, (0.0235, 0.0162, 0.0146), 8, 12)
    m.add(bp, bt, shade(CRIMSON, np.clip(0.46 + 0.44 * (bp[:, 2] - ntip[2]) / 0.014 + 0.12 * noise(bp, 40, 208), 0.15, 0.98)))

    # Crisp crimson vertical stripes via ribbon() — upper ends cleanly above brow arch!
    for side in (-1, 1):
        ux = side * np.linspace(0.041, 0.045, 10)
        uz = np.linspace(0.194, 0.098, 10)
        uw = np.interp(np.linspace(0, 1, 10), (0, 0.25, 0.72, 1.0), (0.0007, 0.0040, 0.0062, 0.0050))
        ribbon(m, np.stack([ux, uz], 1), uw, CRIMSON, 0.80, lift=0.0018, across=3)
        ctrl = np.array([
            (side * 0.046, 0.050), (side * 0.060, 0.027), (side * 0.069, 0.002),
            (side * 0.068, -0.030), (side * 0.062, -0.058), (side * 0.054, -0.076),
        ])
        lc = curve(np.column_stack([ctrl, np.zeros(len(ctrl))]), 14)[:, :2]
        lw = np.interp(np.linspace(0, 1, 14), (0, 0.30, 0.72, 1.0), (0.0050, 0.0064, 0.0054, 0.0026))
        ribbon(m, lc, lw, CRIMSON, 0.80, lift=0.0018, across=3)

    # Sharp crimson Cupid's bow lips framing the dark GUM mouth cavity
    s = np.linspace(-SMILE_WIDE * 1.06, SMILE_WIDE * 1.06, 25)
    mid, h = smile(s)
    cupid = 0.0092 * np.exp(-((np.abs(s) - 0.0095) / 0.0068) ** 2) - 0.0048 * np.exp(-(s / 0.0042) ** 2)
    hook = 0.0050 * np.clip((np.abs(s) - SMILE_WIDE * 0.76) / (SMILE_WIDE * 0.30), 0.0, 1.0) ** 1.4
    t_lip = np.abs(s) / (SMILE_WIDE * 1.06)
    ur = 0.0058 * (1.0 - 0.62 * t_lip ** 1.3) + 0.0012
    lr = 0.0058 * (1.0 - 0.64 * t_lip ** 1.3) + 0.0010
    m.add(*tube(on_face(np.stack([s, mid + h * 1.02 + cupid + hook], 1), 0.0022), ur, ur * 0.82, 6, up=(0, 1, 0)), shade(CRIMSON, 0.80))
    m.add(*tube(on_face(np.stack([s, mid - h * 1.04 + hook * 0.85], 1), 0.0016), lr, lr * 0.86, 6, up=(0, 1, 0)), shade(CRIMSON, 0.66))

    # 14 individual sharp teeth (2 prominent gapped buck incisors + long canines + darker rear teeth)
    upper_row = [
        (-0.0082, 0.0058, 0.0038, 0.0210, 0.0054, 0.76, 0.98),
        ( 0.0082, 0.0058, 0.0038, 0.0210, 0.0054, 0.76, 0.98),
        (-0.0202, 0.0042, 0.0033, 0.0148, 0.0032, 0.68, 0.92),
        ( 0.0202, 0.0042, 0.0033, 0.0148, 0.0032, 0.68, 0.92),
        (-0.0308, 0.0042, 0.0032, 0.0196, 0.0016, 0.62, 0.90),
        ( 0.0308, 0.0042, 0.0032, 0.0196, 0.0016, 0.62, 0.90),
        (-0.0404, 0.0035, 0.0028, 0.0134, -0.0004, 0.48, 0.76),
        ( 0.0404, 0.0035, 0.0028, 0.0134, -0.0004, 0.48, 0.76),
        (-0.0486, 0.0029, 0.0024, 0.0092, -0.0022, 0.38, 0.62),
        ( 0.0486, 0.0029, 0.0024, 0.0092, -0.0022, 0.38, 0.62),
    ]
    for tx, tw, td, tl, ypush, tlo, thi in upper_row:
        tm, th = smile(tx)
        z_top = tm + th * 0.96
        _sharp_tooth(m, tx, float(front(tx, z_top)) + ypush, z_top, tw, td, tl, -1.0, tlo, thi)
    lower_row = [
        (-0.0290, 0.0032, 0.0026, 0.0098, 0.0000, 0.44, 0.68),
        (-0.0190, 0.0035, 0.0028, 0.0112, 0.0012, 0.60, 0.84),
        (-0.0095, 0.0035, 0.0028, 0.0124, 0.0017, 0.64, 0.88),
        (-0.0032, 0.0032, 0.0026, 0.0096, 0.0017, 0.62, 0.86),
        ( 0.0032, 0.0032, 0.0026, 0.0096, 0.0017, 0.62, 0.86),
        ( 0.0095, 0.0035, 0.0028, 0.0124, 0.0017, 0.64, 0.88),
        ( 0.0190, 0.0035, 0.0028, 0.0112, 0.0012, 0.60, 0.84),
        ( 0.0290, 0.0032, 0.0026, 0.0098, 0.0000, 0.44, 0.68),
    ]
    for tx, tw, td, tl, ypush, tlo, thi in lower_row:
        tm, th = smile(tx)
        z_bot = tm - th * 0.94
        _sharp_tooth(m, tx, float(front(tx, z_bot)) - 0.0018 + ypush, z_bot, tw, td, tl, 1.0, tlo, thi)

    return m


def glow():
    """Glowing warm amber-gold irises with dark limbal rim."""
    m = Mesh(202)
    for side in (-1, 1):
        ex, ez = side * EYE[0] + side * 0.0006, EYE[1] - 0.0006
        ey = float(front(side * EYE[0], EYE[1])) + 0.0228
        pos, tri = ball((ex, ey, ez), (0.0108, 0.0034, 0.0104), 7, 14)
        r = np.hypot(pos[:, 0] - ex, pos[:, 2] - ez) / 0.0108
        tone = np.where(r > 0.74, 0.18, 0.96 - 0.38 * np.clip(r, 0, 0.74))
        m.add(pos, tri, shade(AMBER, tone))
    return m


def cowl():
    """Back and sides of skull, neck hidden inside ruff, and sculpted concave ears."""
    m = Mesh(203)
    rows, sides = 22, 28
    z = np.interp(np.linspace(0, 1, rows), (0, 0.22, 0.78, 1.0), (-0.156, -0.05, 0.18, 0.249))
    a = np.radians(np.linspace(84, 276, sides))[None]
    pos = np.stack([
        side_of(z, 1)[:, None] * np.sin(a),
        side_of(z, 3)[:, None] * np.minimum(np.cos(a), 0.0),
        np.broadcast_to(z[:, None], (rows, sides)),
    ], -1).reshape(-1, 3)
    tri = outwards(pos, grid(rows, sides, False)[0], np.array((0.0, 0.0, 0.05)))
    m.add(pos, tri, shade(SKIN, 0.62 + 0.12 * np.clip((pos[:, 2] - 0.02) / 0.22, -1, 1) - 0.24 * np.clip((-pos[:, 2] - 0.06) / 0.08, 0, 1) + 0.07 * noise(pos, 7, 204)))

    # Neck column (hidden cleanly under ruff collar, like kasvet.head())
    npos, ntri = tube(curve([(0, -0.042, -0.02), (0, -0.036, -0.10), (0, -0.028, -0.20)], 8),
                      np.linspace(0.056, 0.060, 8), np.linspace(0.056, 0.062, 8), 14, up=(0, 1, 0))
    m.add(npos, ntri, shade(SKIN, 0.34 + 0.10 * noise(npos, 16, 209)))

    # Sculpted ears with C-shaped outer helix rim and dark concha hollow
    for side in (-1, 1):
        ep, et = ball((side * 0.105, -0.010, 0.056), (0.013, 0.022, 0.036), 6, 10)
        m.add(ep, et, shade(SKIN, 0.56 + 0.14 * (ep[:, 0] * side - 0.10) / 0.02))
        ta = np.linspace(-np.pi * 0.65, np.pi * 0.62, 11)
        hx = side * (0.111 + 0.005 * np.cos(ta))
        hy = -0.010 - 0.019 * np.cos(ta)
        hz = 0.058 + 0.033 * np.sin(ta)
        m.add(*tube(np.stack([hx, hy, hz], 1), np.full(11, 0.0062), np.full(11, 0.0056), 6, up=(side, 0, 0)), shade(SKIN, 0.78))
        ip, it = ball((side * 0.113, -0.006, 0.056), (0.0055, 0.012, 0.020), 5, 8)
        m.add(ip, it, shade(SKIN, 0.28))
    return m


def _hair_low(a):
    ca = np.cos(a)
    return 0.166 - 0.058 * np.sin(a) ** 2 - 0.186 * np.clip(-ca, 0, 1) ** 0.85 - 0.010 * np.clip(ca, 0, 1) ** 4


def _hair_pt(a, z, lift=1.0):
    """Point on the waved hair shell at azimuth a (0 front, pi back) and height z, and its outward normal."""
    ca, sa = np.cos(a), np.sin(a)
    fr, bk = max(ca, 0.0), max(-ca, 0.0)
    low = 0.166 - 0.058 * sa * sa - 0.186 * bk ** 0.85 - 0.010 * fr ** 4
    ts = float(np.clip((z - low) / (0.2505 - low), 0.0, 1.0))
    g = np.sin(np.pi * ts ** 0.84) ** 0.68
    amp = 0.036 + 0.075 * sa * sa + 0.080 * bk ** 1.2
    waves = 8.0 * a + 1.1 * np.sin(2 * a + 0.4) - 2.6 * np.cos(np.pi * ts) + 2.4 * ts + 0.5 * np.sin(3 * a - 3.0 * ts)
    ridge = (0.042 * np.sin(waves) + 0.017 * np.sin(2 * waves + 1.0)) * g ** 0.55
    grow = (1.028 + amp * g + ridge) * lift
    w = float(side_of(z, 1))
    ry = float(side_of(z, 2) if ca >= 0 else side_of(z, 3))
    return np.array((grow * w * sa, grow * ry * ca - 0.006, z)), np.array((sa, ca, 0.30))


def _flow_path(a0, a1, z0, z1, lift, sway=0.0, ph=0.0):
    """A lock lying along the mane shell from (a0, z0) to (a1, z1), raised by a smooth bump."""
    c = np.empty((5, 3))
    for i, ti in enumerate((0.0, 0.25, 0.50, 0.75, 1.0)):
        a = a0 + (a1 - a0) * ti ** 1.05 + sway * np.sin(np.pi * ti * 1.6 + ph) * ti
        z = z0 + (z1 - z0) * ti
        p, n = _hair_pt(a, z)
        lift_i = lift * np.sin(np.pi * ti) ** 0.7 - 0.010 * (1.0 - ti) ** 2
        c[i] = p + n / max(np.linalg.norm(n), 1e-9) * lift_i
    return c


def _drop_path(a0, da, drop, lift, sway, ph, tuck=0.0):
    """A lock hanging off the shell's rim at azimuth a0, curling out and then falling free."""
    low = float(_hair_low(a0))
    c = np.empty((5, 3))
    for i, ti in enumerate((0.0, 0.25, 0.50, 0.75, 1.0)):
        a = a0 + da * ti + sway * np.sin(np.pi * ti * 1.5 + ph) * ti
        z = low + 0.020 * (1.0 - ti) - drop * ti
        p, n = _hair_pt(a, z, 1.0 + tuck * ti)
        c[i] = p + n / max(np.linalg.norm(n), 1e-9) * (lift * np.sin(np.pi * min(ti * 1.15, 1.0)) ** 0.9)
    return c


def hair():
    """A thick, fiery copper-orange mane swept back from a high forehead. One sculpted, deeply waved
    shell carries the mass over the crown, round the temples and down the nape. Rounded locks flow
    along it from the forehead back and down, and loose curls hang from its rim behind the ears and
    at the nape, broken up by fine bright wisps."""
    m, rng = Mesh(211), np.random.default_rng(1996)

    # The waved mane shell just outside cowl().
    cols, rows = 48, 16
    a = np.arange(cols) / cols * 2 * np.pi
    frontness, backness = np.clip(np.cos(a), 0, 1), np.clip(-np.cos(a), 0, 1)
    low = 0.166 - 0.058 * np.sin(a) ** 2 - 0.186 * backness ** 0.85 - 0.010 * frontness ** 4
    ts = np.linspace(0, 1, rows)[:, None]
    zz = low[None, :] + (0.2505 - low[None, :]) * ts
    g = np.sin(np.pi * ts ** 0.84) ** 0.68
    amp = 0.036 + 0.075 * np.sin(a)[None, :] ** 2 + 0.080 * backness[None, :] ** 1.2
    waves = 8.0 * a[None, :] + 1.1 * np.sin(2 * a[None, :] + 0.4) - 2.6 * np.cos(np.pi * ts) + 2.4 * ts + 0.5 * np.sin(3 * a[None, :] - 3.0 * ts)
    ridge = (0.042 * np.sin(waves) + 0.017 * np.sin(2 * waves + 1.0)) * g ** 0.55
    grow = 1.028 + amp * g + ridge
    w, ahead, behind = side_of(zz, 1), side_of(zz, 2), side_of(zz, 3)
    ry = np.where(np.cos(a)[None, :] > 0, ahead, behind)
    pos = np.stack([grow * w * np.sin(a)[None, :], grow * ry * np.cos(a)[None, :] - 0.006, zz], -1).reshape(-1, 3)
    tri = outwards(pos, grid(rows, cols, True)[0], np.array((0.0, -0.015, 0.10)))
    ridge_lit = 0.5 + 0.5 * np.sin(waves - 0.8)
    lit = 0.09 + 0.16 * ts + 0.46 * ridge_lit * g ** 0.85 + 0.10 * g
    lit = lit + 0.08 * noise(pos, 13, 212).reshape(rows, cols) + 0.05 * noise(pos, 36, 213).reshape(rows, cols)
    paint(m, pos, tri, np.full(len(tri), HAIR), np.clip(lit.ravel(), 0.06, 0.84))

    def add_lock(c, wide, depth, sides, tones, out_ref, tip):
        """A tapered round lock: smooth rings along `c`, closed by a soft tip at c[-1]."""
        n_rings, ang = len(c) - 1, np.linspace(0, 2 * np.pi, sides, endpoint=False)
        ca, sa, verts, u_vec = np.cos(ang), np.sin(ang), [], None
        for i in range(n_rings):
            t = c[1] - c[0] if i == 0 else c[i + 1] - c[i - 1]
            t = t / max(np.linalg.norm(t), 1e-9)
            ref = out_ref if u_vec is None else u_vec
            proj = ref - t * np.dot(ref, t)
            if np.linalg.norm(proj) < 1e-6:
                fb = np.array((1.0, 0.0, 0.0)) if abs(t[0]) < 0.8 else np.array((0.0, 1.0, 0.0))
                proj = fb - t * np.dot(fb, t)
            u_vec = proj / max(np.linalg.norm(proj), 1e-9)
            v_vec = np.cross(t, u_vec)
            v_vec /= max(np.linalg.norm(v_vec), 1e-9)
            verts.append(c[i][None, :] + (wide[i] * ca)[:, None] * u_vec[None, :] + (depth[i] * sa)[:, None] * v_vec[None, :])
        verts.append(c[-1][None, :])
        pos = np.vstack(verts)
        tris = []
        for i in range(n_rings - 1):
            r0, r1 = i * sides, (i + 1) * sides
            for j in range(sides):
                jn = (j + 1) % sides
                tris.append((r0 + j, r0 + jn, r1 + j))
                tris.append((r0 + jn, r1 + jn, r1 + j))
        last, apex = (n_rings - 1) * sides, n_rings * sides
        for j in range(sides):
            tris.append((last + j, last + (j + 1) % sides, apex))
        tri = np.array(tris, dtype=np.int32)
        t0 = tri[:2 * sides]
        fn = np.cross(pos[t0[:, 1]] - pos[t0[:, 0]], pos[t0[:, 2]] - pos[t0[:, 0]])
        tc = (pos[t0[:, 0]] + pos[t0[:, 1]] + pos[t0[:, 2]]) / 3.0 - c[0]
        if np.sum(fn * tc) < 0.0:
            tri = tri[:, (0, 2, 1)]
        shade_tones = np.append(np.repeat(tones, sides), np.clip(tip, 0.08, 1.0))
        m.add(pos, tri, shade(HAIR, shade_tones))

    # Width / depth profiles over the five rings: root, three bends, tip.
    bw, bd = np.array((0.78, 1.12, 1.04, 0.74)), np.array((0.72, 1.00, 0.92, 0.66))
    fw, fd = np.array((0.80, 1.08, 1.00, 0.70)), np.array((0.74, 1.00, 0.90, 0.64))
    BROAD_FLOW = np.array((0.20, 0.50, 0.76, 0.86))
    FINE_FLOW = np.array((0.42, 0.70, 0.88, 0.95))
    BROAD_DROP = np.array((0.14, 0.36, 0.62, 0.80))
    FINE_DROP = np.array((0.34, 0.62, 0.82, 0.92))

    def place(kind, c, w, tones, tip, spread=0.05):
        mid = c[2]
        ref = mid - np.array((0.0, -0.006, mid[2]))
        if kind == 'broad':
            add_lock(c, w * bw, w * 0.80 * bd, 5, np.array(tones) + rng.uniform(-spread, spread * 1.3), ref, tip)
        else:
            add_lock(c, w * fw, w * 0.72 * fd, 3, np.array(tones) + rng.uniform(-spread, spread * 1.5), ref + (0, 0, 0.02), tip)

    # 1. Swept-back crown: root at the high forehead line, flow over the top and down the back.
    for kind, count in (('broad', 11), ('fine', 13)):
        for _ in range(count):
            sgn = 1.0 if rng.random() < 0.5 else -1.0
            a0, z0 = sgn * rng.uniform(0.05, 1.00), rng.uniform(0.190, 0.243)
            a1, z1 = sgn * rng.uniform(1.65, 2.75), rng.uniform(0.045, 0.115)
            lift = rng.uniform(0.004, 0.011) if kind == 'broad' else rng.uniform(0.008, 0.019)
            c = _flow_path(a0, a1, z0, z1, lift, rng.uniform(-0.08, 0.08), rng.uniform(0.0, 6.28))
            if kind == 'broad':
                place('broad', c, rng.uniform(0.0120, 0.0170), BROAD_FLOW + 0.30 * (z0 - 0.19), 0.92)
            else:
                place('fine', c, rng.uniform(0.0056, 0.0086), FINE_FLOW, 0.97)

    # 2. Sides: from the front hairline by the temples, swept back and down past the ears.
    for sgn in (-1.0, 1.0):
        for kind, count in (('broad', 4), ('fine', 5)):
            for _ in range(count):
                a0 = sgn * rng.uniform(0.92, 1.45)
                z0 = float(_hair_low(a0)) + rng.uniform(0.025, 0.085)
                a1, z1 = sgn * rng.uniform(1.95, 2.65), rng.uniform(0.035, 0.095)
                lift = rng.uniform(0.004, 0.010) if kind == 'broad' else rng.uniform(0.007, 0.016)
                c = _flow_path(a0, a1, z0, z1, lift, rng.uniform(-0.07, 0.07), rng.uniform(0.0, 6.28))
                if kind == 'broad':
                    place('broad', c, rng.uniform(0.0115, 0.0160), BROAD_FLOW, 0.91)
                else:
                    place('fine', c, rng.uniform(0.0056, 0.0084), FINE_FLOW, 0.97)

    # 3. Back: locks flowing down the back of the mane toward the nape.
    for sgn in (-1.0, 1.0):
        for kind, count in (('broad', 4), ('fine', 4)):
            for _ in range(count):
                a0 = sgn * rng.uniform(1.75, 3.02)
                z0 = rng.uniform(0.130, 0.215)
                a1 = sgn * min(3.12, abs(a0) * rng.uniform(0.92, 1.06))
                z1 = rng.uniform(0.025, 0.075)
                lift = rng.uniform(0.004, 0.010) if kind == 'broad' else rng.uniform(0.007, 0.015)
                c = _flow_path(a0, a1, z0, z1, lift, rng.uniform(-0.10, 0.10), rng.uniform(0.0, 6.28))
                if kind == 'broad':
                    place('broad', c, rng.uniform(0.0115, 0.0160), BROAD_FLOW, 0.91)
                else:
                    place('fine', c, rng.uniform(0.0056, 0.0084), FINE_FLOW, 0.96)

    # 4. Nape curls: hanging off the rim at the back, wavy, ending free below the mane.
    for kind, count in (('broad', 11), ('fine', 15)):
        for _ in range(count):
            sgn = 1.0 if rng.random() < 0.5 else -1.0
            a0 = sgn * rng.uniform(1.62, 3.08)
            drop = rng.uniform(0.045, 0.105) if kind == 'broad' else rng.uniform(0.040, 0.120)
            c = _drop_path(a0, rng.uniform(-0.22, 0.22), drop, rng.uniform(0.004, 0.014), rng.uniform(0.03, 0.09), rng.uniform(0.0, 6.28), rng.uniform(-0.008, 0.014))
            if kind == 'broad':
                place('broad', c, rng.uniform(0.0115, 0.0160), BROAD_DROP, 0.88)
            else:
                place('fine', c, rng.uniform(0.0056, 0.0084), FINE_DROP, 0.95)

    # 5. Temple curls: short curls falling from the hairline beside the face, tucked behind the ears.
    for sgn in (-1.0, 1.0):
        for kind, count in (('broad', 3), ('fine', 4)):
            for _ in range(count):
                a0 = sgn * rng.uniform(0.98, 1.38)
                drop = rng.uniform(0.030, 0.062) if kind == 'broad' else rng.uniform(0.026, 0.068)
                c = _drop_path(a0, sgn * rng.uniform(0.06, 0.26), drop, rng.uniform(0.003, 0.009), rng.uniform(0.02, 0.06), rng.uniform(0.0, 6.28), rng.uniform(0.0, 0.016))
                if kind == 'broad':
                    place('broad', c, rng.uniform(0.0105, 0.0145), BROAD_DROP, 0.88)
                else:
                    place('fine', c, rng.uniform(0.0052, 0.0078), FINE_DROP, 0.95)
    return m


# --- the body (cloth via kasvet.cloth, ruff via kasvet.sheet) ---

def ruff():
    """3-layer pleated collar with irregular torn edge & dark fold roots via kasvet.sheet()."""
    m = Mesh(220)
    for layer, (far, lift, pleats) in enumerate(((0.250, -0.052, 24), (0.206, -0.022, 21), (0.158, 0.004, 17))):
        cols = pleats * 4 + 1
        a = np.linspace(0, 2 * np.pi, cols)
        torn = 1.0 - 0.10 * np.abs(noise(np.stack([np.sin(a), np.cos(a), 0 * a], 1), 1.6, 221 + layer)) - 0.05 * m.rng.random(cols)
        torn[-1] = torn[0]
        wave = np.sin(pleats * a + 1.2 * np.sin(2 * a + layer))
        p, lit = [], []
        for t in np.linspace(0, 1, 4):
            r = 0.056 + (far * (torn if t == 1 else 1.0) - 0.056) * t
            # Slopes down in front (-0.032*cos(a)) to clear chin and lower lip cleanly!
            z = lift + 0.024 * np.sin(t * 2.4) - 0.048 * (t ** 2) - 0.032 * np.cos(a) * (0.4 + 0.6 * t) + wave * 0.020 * (t ** 0.8)
            p.append(np.stack([r * np.sin(a), r * np.cos(a) * 0.92, z], 1))
            lit.append(0.20 + 0.44 * t + 0.28 * wave * (0.4 + 0.6 * t) - 0.16 * (t == 1) * m.rng.random(cols))
        lit_flat = np.concatenate(lit)
        sheet(m, np.stack(p), RUFF, lambda q, lf=lit_flat: np.clip(lf + 0.10 * noise(q, 7, 224), 0.05, 1.0), 0.004)
    return m


def chest():
    """Tailored silver-ivory doublet via kasvet.cloth(), armhole cords, & 2 dusk-bright crimson pom-poms."""
    m = Mesh(230)
    rows = [
        ( 0.02, 0.068, 0.068, 0.000),
        (-0.03, 0.145, 0.092, 0.000),
        (-0.08, 0.188, 0.118, 0.002),
        (-0.16, 0.188, 0.138, 0.008),
        (-0.27, 0.166, 0.134, 0.010),
        (-0.39, 0.148, 0.122, 0.006),
        (-0.48, 0.140, 0.112, 0.002),
        (-0.52, 0.138, 0.110, 0.000),
    ]
    pos, nor, u, a = cloth(
        m, rows, 26, 52, 'z', SUIT_COL, 231,
        tone=0.68, creases=0.010, scale=5.5,
        gathers=((0.02, 0.16, 0.008, 16), (0.96, 0.26, 0.014, 15)),
        sags=((0.84, 0.14, 0.007, 4.5),),
        caps=False, dirt=(0.30, 0.22),
    )
    # Braided crimson armhole cords riding cleanly outside shoulder folds
    for side in (-1, 1):
        t = np.linspace(0, 2 * np.pi, 21)
        ax = side * (0.178 + 0.014 * np.cos(t))
        ay = 0.092 * np.sin(t) + 0.004
        az = -0.138 + 0.082 * np.cos(t)
        cord(m, np.stack([ax, ay, az], 1), 24, 0.0072, 10, CRIMSON, sides=6, base_tone=0.62)

    front_line = pos.reshape(26, 52, 3)[:, 0]
    zs = np.linspace(-0.085, -0.495, 11)
    ys = np.interp(-zs, -front_line[:, 2], front_line[:, 1]) + 0.014
    cord(m, np.stack([np.zeros(11), ys, zs], 1), 16, 0.0054, 8, CRIMSON, sides=5, base_tone=0.62)

    # 2 dusk-bright plush crimson yarn pom-poms down the front centerline
    for k, (zp, rp) in enumerate(((-0.160, 0.041), (-0.318, 0.043))):
        yp = float(np.interp(-zp, -front_line[:, 2], front_line[:, 1])) + rp * 0.62
        pompom(m, (0.0, yp, zp), rp, seed=330 + k * 5)
    return m


def hips():
    """Twin-corded waist sash, 3rd yarn pom-pom, & 2-tier kasvet.cloth() peplum + bloomer skirt."""
    m = Mesh(240)
    # Pelvis core
    p_rows = [(0.17, 0.140, 0.110, 0), (0.10, 0.144, 0.114, 0), (0.02, 0.168, 0.132, 0), (-0.08, 0.168, 0.132, 0), (-0.16, 0.128, 0.106, 0)]
    cloth(m, p_rows, 10, 30, 'z', SUIT_COL, 241, tone=0.58, creases=0.008, scale=6, gathers=((0.10, 0.25, 0.010, 12),), caps=False, dirt=(0.18, 0.30))

    # Flared pleated upper peplum
    pep_rows = [(0.092, 0.142, 0.114, 0), (0.035, 0.188, 0.150, 0), (-0.032, 0.236, 0.188, 0), (-0.098, 0.254, 0.200, 0), (-0.112, 0.238, 0.188, 0)]
    cloth(m, pep_rows, 14, 52, 'z', SUIT_COL, 242, tone=0.66, creases=0.010, scale=5.5,
          gathers=((0.05, 0.28, 0.018, 16), (0.85, 0.35, 0.016, 16)), sags=((0.55, 0.28, 0.008, 3.0),), ragged=0.004, caps=False, dirt=(0.24, 0.34))

    # Fuller gathered lower bloomer under-skirt
    bl_rows = [(0.012, 0.150, 0.120, 0), (-0.050, 0.214, 0.168, 0), (-0.125, 0.252, 0.196, 0), (-0.192, 0.238, 0.186, 0), (-0.238, 0.190, 0.148, 0)]
    cloth(m, bl_rows, 12, 40, 'z', SUIT_COL, 243, tone=0.62, creases=0.010, scale=5.5,
          gathers=((0.15, 0.30, 0.016, 14), (0.92, 0.25, 0.012, 14)), sags=((0.75, 0.25, 0.010, 3.5),), caps=False, dirt=(0.35, 0.34))

    # Twin braided crimson waist cords + 3rd protruding yarn-tufted pom-pom
    t = np.linspace(0, 2 * np.pi, 33)
    for k, (rx, ry, zc) in enumerate(((0.146, 0.118, 0.156), (0.154, 0.124, 0.092))):
        cord(m, np.stack([np.sin(t) * rx, np.cos(t) * ry, zc + 0.008 * np.cos(t)], 1), 40, 0.0095, 16, CRIMSON, sides=6, base_tone=0.62)
    pompom(m, (0.0, 0.168, 0.124), 0.044, seed=345)
    return m


def arm():
    """Upper sleeve via kasvet.cloth(): shoulders ~25% smaller and drooping natural oval (NOT spheres!)."""
    m = Mesh(251)
    # Max radius ~0.104 (down ~27% from previous 0.142 sphere!)
    rows = [
        (-0.068, 0.016, 0.016, 0),
        (-0.052, 0.054, 0.052, 0),
        (-0.018, 0.088, 0.082, 0),
        ( 0.045, 0.104, 0.096, 0),
        ( 0.130, 0.098, 0.092, 0),
        ( 0.185, 0.072, 0.070, 0),
        ( 0.205, 0.054, 0.054, 0),
        ( 0.242, 0.076, 0.074, 0),
        ( 0.286, 0.082, 0.080, 0),
        ( 0.326, 0.056, 0.056, 0),
        ( 0.365, 0.052, 0.052, 0),
    ]
    cloth(m, rows, 24, 28, 'y', SUIT_COL, 252, tone=0.68, creases=0.010, scale=7,
          gathers=((0.06, 0.22, 0.012, 10), (0.58, 0.14, 0.008, 10), (0.94, 0.14, 0.006, 9)),
          sags=((0.42, 0.18, 0.008, 3.2),), caps=False, dirt=(0.24, 0.18))
    t = np.linspace(0, 2 * np.pi, 23)
    cord(m, np.stack([np.cos(t) * 0.068, np.full(23, 0.205), np.sin(t) * 0.068], 1), 24, 0.0082, 10, CRIMSON, sides=6, base_tone=0.64)
    cord(m, np.stack([np.cos(t) * 0.068, np.full(23, 0.326), np.sin(t) * 0.068], 1), 24, 0.0074, 10, CRIMSON, sides=5, base_tone=0.64)
    return m


def forearm():
    """Baggy forearm sleeve via kasvet.cloth() with ragged flared cuff + inner antique-ivory sheet ruffle."""
    m = Mesh(261)
    rows = [
        (-0.040, 0.052, 0.052, 0),
        ( 0.000, 0.072, 0.070, 0),
        ( 0.080, 0.078, 0.076, 0),
        ( 0.165, 0.074, 0.072, 0),
        ( 0.225, 0.056, 0.054, 0),
        ( 0.244, 0.044, 0.044, 0),
        ( 0.264, 0.052, 0.052, 0),
        ( 0.330, 0.090, 0.088, 0),
    ]
    cloth(m, rows, 24, 26, 'y', SUIT_COL, 262, tone=0.66, creases=0.009, scale=7,
          gathers=((0.76, 0.16, 0.011, 10), (0.98, 0.14, 0.011, 10)),
          sags=((0.10, 0.22, 0.009, 3.0), (0.58, 0.18, 0.008, 3.8)), ragged=0.018, caps=False, dirt=(0.14, 0.30))
    t = np.linspace(0, 2 * np.pi, 23)
    cord(m, np.stack([np.cos(t) * 0.050, 0.244 + 0.003 * np.sin(2 * t), np.sin(t) * 0.050], 1), 24, 0.0068, 10, CRIMSON, sides=6, base_tone=0.62)
    # Inner antique-ivory pleated cuff ruffle via sheet()
    cols = 43
    a = np.linspace(0, 2 * np.pi, cols)
    wave = np.sin(14 * a)
    p, lit = [], []
    for f in (0.0, 1.0):
        r = 0.046 + 0.054 * f
        y = 0.262 + 0.072 * f + 0.008 * wave * f
        p.append(np.stack([r * np.cos(a), y, r * np.sin(a)], 1))
        lit.append(0.30 + 0.44 * f + 0.20 * wave * f)
    lf = np.concatenate(lit)
    sheet(m, np.stack(p), RUFF, lambda q, lf=lf: np.clip(lf + 0.08 * noise(q, 14, 263), 0.12, 1.0), 0.0035)
    return m


def hand(side):
    """Weathered white cloth glove modeled on kasvet.hand(), lifted dark tones so readable at dusk!"""
    m = Mesh(270 + side)

    def put(pos, tri, colour):
        pos = np.array(pos, float)
        pos[:, 2] *= side
        m.add(pos, tri if side > 0 else tri[:, ::-1], colour)

    t = np.linspace(0, 1, 12)
    pos, tri = tube(curve([(0, -0.040, 0), (0, 0.020, 0), (0.003, 0.070, 0.003), (0.003, 0.108, 0.006)], 12),
                    np.interp(t, (0, 0.35, 0.75, 1), (0.032, 0.042, 0.050, 0.040)),
                    np.interp(t, (0, 0.5, 1), (0.024, 0.022, 0.019)), 14)
    pos[:-2] += np.stack([0 * pos[:-2, 0], 0 * pos[:-2, 0], 0.0020 * np.sin(pos[:-2, 1] * 180 + pos[:-2, 0] * 40)], 1)
    put(pos, tri, shade(GLOVE, np.clip(0.68 + 0.18 * noise(pos, 14, 271), 0.42, 0.94)))
    for x in (-0.018, 0.004, 0.026):
        line = np.stack([np.linspace(x * 0.8, x, 6), np.linspace(0.028, 0.092, 6), np.full(6, -0.018) + 0.003 * np.linspace(0, 1, 6)], 1)
        put(*tube(line, np.full(6, 0.0022), np.full(6, 0.0022), 5), shade(GLOVE, 0.36))
    # Lanky natural gloved fingers with clear MCP/PIP/DIP knuckles & dusk-bright shading
    fingers = [
        ( 0.037, 0.096, 0.005, 0.118,  0.13, 0.62, 1.00),
        ( 0.013, 0.104, 0.005, 0.134,  0.03, 0.54, 1.04),
        (-0.011, 0.100, 0.005, 0.126, -0.06, 0.68, 1.00),
        (-0.034, 0.088, 0.005, 0.104, -0.18, 0.80, 0.90),
        ( 0.038, 0.032, 0.009, 0.086,  0.58, 0.50, 1.08),
    ]
    for x, y, z, size, spread, bend, fat in fingers:
        n, s = 14, 8
        t = np.linspace(0, 1, n)
        turn = bend * np.interp(t, (0, 0.28, 0.35, 0.60, 0.68, 1.0), (0.0, 0.10, 0.50, 0.68, 1.04, 1.28))
        step = np.stack([np.sin(spread) * np.cos(turn), np.cos(spread) * np.cos(turn), np.sin(turn)], 1) * size / (n - 1)
        line = np.array((x, y, z)) + np.vstack([np.zeros(3), np.cumsum(step[:-1], 0)])
        r = fat * np.interp(t, (0, 0.24, 0.32, 0.40, 0.56, 0.64, 0.72, 0.90, 1.0),
                            (0.0142, 0.0102, 0.0138, 0.0100, 0.0094, 0.0124, 0.0094, 0.0078, 0.0042))
        fp, ft = tube(line, r, r * 0.94, s, up=(0.2, 0, 1))
        lit = np.append(np.repeat(np.interp(t, (0, 0.32, 0.64, 0.85, 1.0), (0.58, 0.78, 0.72, 0.56, 0.50)), s), (0.52, 0.52)) + 0.10 * noise(fp, 24, 272)
        put(fp, ft, shade(GLOVE, np.clip(lit, 0.40, 0.96)))
    return m


def thigh():
    """Loose baggy pleated trousers via kasvet.cloth() with knee sag & grime."""
    m = Mesh(281)
    rows = [
        (-0.07, 0.092, 0.096, 0),
        ( 0.00, 0.114, 0.122, 0),
        ( 0.12, 0.118, 0.124, 0),
        ( 0.27, 0.108, 0.114, 0),
        ( 0.42, 0.096, 0.100, 0),
        ( 0.51, 0.088, 0.092, 0),
        ( 0.57, 0.082, 0.084, 0),
    ]
    cloth(m, rows, 22, 28, 'y', SUIT_COL, 282, tone=0.66, creases=0.011, scale=6,
          gathers=((0.04, 0.28, 0.013, 10),), sags=((0.84, 0.24, 0.005, 3.5),), caps=False, dirt=(0.22, 0.26))
    return m


def calf():
    """Baggy lower trouser via kasvet.cloth(), ragged ankle cuff + inner sheet ruffle + creased boot shaft."""
    m = Mesh(291)
    rows = [
        (-0.065, 0.088, 0.088, 0),
        ( 0.010, 0.088, 0.092, 0),
        ( 0.130, 0.090, 0.094, 0),
        ( 0.240, 0.074, 0.076, 0),
        ( 0.292, 0.050, 0.050, 0),
        ( 0.312, 0.058, 0.058, 0),
        ( 0.358, 0.096, 0.096, 0),
    ]
    cloth(m, rows, 22, 26, 'y', SUIT_COL, 292, tone=0.66, creases=0.010, scale=6,
          gathers=((0.78, 0.16, 0.012, 10), (0.98, 0.14, 0.012, 10)),
          sags=((0.10, 0.20, 0.005, 3.2), (0.60, 0.18, 0.008, 3.8)), ragged=0.016, caps=False, dirt=(0.20, 0.34))
    # Braided crimson ankle tie
    t = np.linspace(0, 2 * np.pi, 21)
    cord(m, np.stack([np.cos(t) * 0.056, 0.292 + 0.003 * np.sin(2 * t), np.sin(t) * 0.056], 1), 22, 0.0072, 10, CRIMSON, sides=6, base_tone=0.62)
    # Inner antique-ivory ankle ruffle clearing the rear boot collar
    cols = 43
    a = np.linspace(0, 2 * np.pi, cols)
    wave = np.sin(14 * a + 0.4)
    p, lit = [], []
    for f in (0.0, 1.0):
        r = 0.050 + 0.056 * f
        y = 0.312 + 0.064 * f + 0.009 * wave * f
        p.append(np.stack([r * np.cos(a), y, r * np.sin(a)], 1))
        lit.append(0.30 + 0.44 * f + 0.20 * wave * f)
    lf = np.concatenate(lit)
    sheet(m, np.stack(p), RUFF, lambda q, lf=lf: np.clip(lf + 0.08 * noise(q, 14, 293), 0.12, 1.0), 0.0035)
    # Creased black Victorian boot shaft reaching down to ankle
    cloth(m, [(0.33, 0.052, 0.054, 0), (0.42, 0.054, 0.056, 0), (0.50, 0.052, 0.054, 0), (0.54, 0.048, 0.050, 0)],
          8, 16, 'y', BOOT_COL, 294, tone=0.52, creases=0.006, scale=8, dirt=(0.15, 0.18))
    return m


def foot():
    """Victorian laced clown boot modeled on kasvet.foot(); flat sole sits cleanly at z = -0.080!"""
    m = Mesh(300)
    #       y       half width  half height  middle
    rows = [
        (-0.095, 0.018, 0.028, -0.044),
        (-0.075, 0.048, 0.054, -0.028),
        (-0.025, 0.055, 0.068, -0.012),
        ( 0.040, 0.055, 0.052, -0.024),
        ( 0.110, 0.058, 0.042, -0.036),
        ( 0.185, 0.058, 0.038, -0.038),
        ( 0.238, 0.044, 0.030, -0.042),
        ( 0.264, 0.018, 0.018, -0.048),
    ]
    r = curve(rows, 22)
    s = 18
    pos, tri = tube(np.stack([0 * r[:, 0], r[:, 0], r[:, 3]], 1), np.maximum(r[:, 1], 0.004), np.maximum(r[:, 2], 0.004), s, up=(0, 0, 1))
    pos[:, 2] = np.maximum(pos[:, 2], -0.072)
    crease = noise(pos * (0.6, 1.0, 0.6), 14, 301)
    pos[:-2] += (pos[:-2] - np.stack([0 * pos[:-2, 0], pos[:-2, 1], np.repeat(r[:, 3], s)], 1)) * (0.075 * (0.6 - 2 * np.abs(crease[:-2])))[:, None]
    m.add(pos, tri, shade(BOOT, np.clip(0.56 + 0.32 * (0.4 - np.abs(crease)) + 0.14 * noise(pos, 5, 302) + 1.4 * np.clip(pos[:, 2], -0.08, 0.05), 0.10, 0.94)))

    # Solid flat sole resting cleanly at z = -0.080 (center -0.0725, half-height 0.0075)
    y = np.linspace(-0.098, 0.268, 15)
    half = np.interp(y, (-0.098, -0.078, 0.0, 0.11, 0.20, 0.245, 0.268), (0.020, 0.048, 0.055, 0.062, 0.060, 0.044, 0.016))
    spos, stri = tube(np.stack([0 * y, y, np.full(15, -0.0725)], 1), half, np.full(15, 0.0075), 10, up=(0, 0, 1), square=0.5)
    m.add(spos, stri, shade(BOOT, 0.22 + 0.14 * noise(spos, 16, 303)))

    # Crisscrossed antique-cream braided boot laces proud on top of instep
    for y0 in (0.032, 0.066, 0.100, 0.134):
        top = float(np.interp(y0, r[:, 0], r[:, 3] + r[:, 2])) + 0.004
        for way in (-1, 1):
            cord(m, [(-0.028 * way, y0 - 0.011, top - 0.010), (0.0, y0, top + 0.004), (0.028 * way, y0 + 0.011, top - 0.010)], 6, 0.0044, 2, RUFF, sides=5, base_tone=0.72)

    # Ankle collar & plush dusk-bright crimson toe pom-pom
    apos, atri = tube(curve([(0, -0.018, 0.095), (0, -0.015, 0.045), (0, -0.010, -0.005)], 6), np.full(6, 0.047), np.full(6, 0.050), 14, up=(0, 1, 0))
    m.add(apos, atri, shade(BOOT, 0.34))
    pompom(m, (0.0, 0.214, -0.004), 0.026, seed=420, tufts=18)
    return m


# Name: the shape, and how many files it is cut into (see build.py). scripts/lib/pennywise.luau knows
# these names too.
PARTS = {
    'zf_glow': (glow, 1),
    'zf_hand_l': (lambda: hand(-1), 1),
    'zf_hand_r': (lambda: hand(1), 1),
    'zf_arm': (arm, 1),
    'zf_fore': (forearm, 1),
    'zf_thigh': (thigh, 1),
    'zf_calf': (calf, 1),
    'zf_foot': (foot, 1),
    'zf_ruff': (ruff, 2),
    'zf_chest': (chest, 2),
    'zf_hips': (hips, 2),
    'zf_mask': (mask, 4),
    'zf_cowl': (cowl, 1),
    'zf_horns': (hair, 2),
}
