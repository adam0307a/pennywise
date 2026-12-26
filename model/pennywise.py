"""Pennywise (2017/2019 Bill Skarsgard), as triangle meshes. Metres; made for a body 1.15 times human size.

Built using the proven cloth, face-depth, two-layer hair strand, and pleated-sheet ruff techniques
from model/kasvet.py (without modifying kasvet.py). Axes and origins match zifir.py / kasvet.py.
The soles rest cleanly at z = -0.080 below the ankle.
"""
import numpy as np

from kasvet import cloth, grid, groove, sheet
from shapes import Mesh, ball, curve, noise, ramp, shade, smooth, tube
from zifir import hull, middle, outwards, paint

# Palette places: 12 ramps of 16 shades, dark to light (192 colours total).
# IMPORTANT: SHADOW sits at index 16 to match kasvet.PAINT = 16 so kasvet.cloth(..., caps=True)
# lines cuff/hem interiors cleanly with dark shadow.
SKIN, SHADOW, SUIT, RUFF, CRIMSON, POMPOM, GLOVE, HAIR, TOOTH, GUM, BOOT, AMBER = range(0, 192, 16)

SUIT_COL = lambda i, j: np.full(len(i), SUIT)
BOOT_COL = lambda i, j: np.full(len(i), BOOT)


def palette():
    colours = np.zeros((192, 4), np.uint8)
    colours[:, 3] = 255
    for at, a, b in (
        (SKIN, (66, 64, 58), (234, 232, 224)),       # chalk-white plaster face with rich hollow contrast
        (SHADOW, (6, 6, 8), (48, 48, 52)),           # matches kasvet.PAINT = 16
        (SUIT, (62, 62, 58), (216, 214, 206)),       # antique weathered silver-ivory cloth
        (RUFF, (64, 58, 48), (228, 222, 208)),       # aged antique parchment cream ruff & boot laces
        (CRIMSON, (68, 8, 10), (208, 28, 28)),       # facial stripes, nose tip, lips, braided cords
        (POMPOM, (132, 20, 22), (246, 52, 48)),      # lifted dark end: clearly crimson at dusk!
        (GLOVE, (128, 126, 118), (240, 238, 230)),   # lifted dark end: clearly white hands at dusk!
        (HAIR, (48, 14, 5), (244, 114, 34)),         # rich dark-auburn base -> bright fiery copper wisps
        (TOOTH, (108, 98, 76), (246, 240, 220)),     # sclera & gleaming individual teeth
        (GUM, (28, 5, 7), (136, 30, 32)),            # dark recessed oral cavity
        (BOOT, (14, 13, 14), (82, 78, 76)),          # rich dark creased Victorian leather
        (AMBER, (156, 68, 6), (255, 196, 38)),       # glowing amber-gold irises in pw_glow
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
    (-0.145, 0.032, 0.110, 0.016),
    (-0.122, 0.050, 0.113, 0.030),
    (-0.082, 0.068, 0.110, 0.054),
    (-0.034, 0.084, 0.108, 0.086),
    ( 0.016, 0.098, 0.112, 0.116),
    ( 0.066, 0.106, 0.116, 0.138),
    ( 0.120, 0.108, 0.122, 0.144),
    ( 0.172, 0.100, 0.120, 0.134),
    ( 0.212, 0.078, 0.098, 0.106),
    ( 0.236, 0.044, 0.062, 0.066),
    ( 0.246, 0.014, 0.022, 0.024),
    ( 0.249, 0.003, 0.004, 0.004),
], 300)

EYE = (0.044, 0.066)
EYE_WIDE, EYE_HIGH, EYE_SLANT = 0.025, 0.0145, 0.18
SMILE_WIDE = 0.056


def side_of(z, k):
    return np.interp(z, HEAD[:, 0], HEAD[:, k])


def smile(x):
    """Height of mouth centerline and half its opening at horizontal coordinate x."""
    s = np.abs(x)
    return -0.082 + 7.2 * (s ** 2), 0.0185 * np.clip(1.0 - (s / SMILE_WIDE) ** 2, 0.0, 1.0) ** 0.56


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
        ey = float(front(ex, ez)) + 0.0130
        # Eyeball (slightly yellowed sclera visible on both sides of the iris)
        ep, et = ball((ex, ey - 0.0030, ez), (0.0195, 0.0125, 0.0138), 7, 12)
        scl_ao = 0.38 * np.clip((ep[:, 2] - (ez + 0.002)) / 0.009, 0, 1)
        m.add(ep, et, shade(TOOTH, np.clip(0.80 - scl_ao - 0.20 * np.abs(ep[:, 0] - ex) / 0.020 + 0.14 * noise(ep, 55, 205), 0.15, 0.96)))
        # Crisp dark pupil proud of pw_glow
        pp, pt = ball((ex + side * 0.0006, ey + 0.0118, ez - 0.0006), (0.0052, 0.0022, 0.0052), 5, 8)
        m.add(pp, pt, shade(SHADOW, 0.02))

        # Smeared dark upper-lid hood lowering over top ~28% of the eye + crisp lower lash crease
        tu = np.linspace(-0.98, 0.98, 13)
        hx = side * (EYE[0] + tu * EYE_WIDE * 1.05)
        hz = EYE[1] + 0.0086 * np.sqrt(np.clip(1.0 - tu ** 2, 0, 1)) + side * tu * 0.0024
        m.add(*tube(on_face(np.stack([hx, hz], 1), 0.0034), 0.0066 * (1 - 0.4 * tu ** 2) + 0.0014, np.full(13, 0.0046), 6, up=(0, 1, 0)), shade(SHADOW, 0.08))
        lx = side * (EYE[0] + tu * EYE_WIDE * 0.98)
        lz = EYE[1] - 0.0118 * np.sqrt(np.clip(1.0 - tu ** 2, 0, 1)) + side * tu * 0.0018
        m.add(*tube(on_face(np.stack([lx, lz], 1), 0.0014), 0.0024 * (1 - 0.35 * tu ** 2) + 0.0008, np.full(13, 0.0022), 5, up=(0, 1, 0)), shade(SHADOW, 0.14))

        # Angry V-scowl eyebrows proud of face paint (no stripe collision!)
        bx = side * np.array([0.016, 0.029, 0.044, 0.058, 0.069])
        bz = np.array([0.079, 0.086, 0.095, 0.101, 0.097])
        ribbon(m, np.stack([bx, bz], 1), np.array([0.0042, 0.0040, 0.0032, 0.0022, 0.0010]), SHADOW, 0.08, lift=0.0030, across=3)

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
        ux = side * np.linspace(0.042, 0.044, 10)
        uz = np.linspace(0.186, 0.106, 10)
        uw = np.interp(np.linspace(0, 1, 10), (0, 0.25, 0.72, 1.0), (0.0006, 0.0034, 0.0054, 0.0044))
        ribbon(m, np.stack([ux, uz], 1), uw, CRIMSON, 0.76, lift=0.0016, across=3)
        ctrl = np.array([
            (side * 0.044, 0.052), (side * 0.058, 0.028), (side * 0.066, 0.004),
            (side * 0.065, -0.026), (side * 0.059, -0.052), (side * 0.052, -0.067),
        ])
        lc = curve(np.column_stack([ctrl, np.zeros(len(ctrl))]), 14)[:, :2]
        lw = np.interp(np.linspace(0, 1, 14), (0, 0.30, 0.72, 1.0), (0.0044, 0.0056, 0.0048, 0.0024))
        ribbon(m, lc, lw, CRIMSON, 0.76, lift=0.0016, across=3)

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
        (-0.0076, 0.0052, 0.0036, 0.0195, 0.0052, 0.74, 0.96),
        ( 0.0076, 0.0052, 0.0036, 0.0195, 0.0052, 0.74, 0.96),
        (-0.0182, 0.0038, 0.0031, 0.0132, 0.0030, 0.66, 0.90),
        ( 0.0182, 0.0038, 0.0031, 0.0132, 0.0030, 0.66, 0.90),
        (-0.0276, 0.0038, 0.0030, 0.0176, 0.0014, 0.60, 0.88),
        ( 0.0276, 0.0038, 0.0030, 0.0176, 0.0014, 0.60, 0.88),
        (-0.0365, 0.0030, 0.0025, 0.0108, -0.0005, 0.42, 0.66),
        ( 0.0365, 0.0030, 0.0025, 0.0108, -0.0005, 0.42, 0.66),
    ]
    for tx, tw, td, tl, ypush, tlo, thi in upper_row:
        tm, th = smile(tx)
        z_top = tm + th * 0.96
        _sharp_tooth(m, tx, float(front(tx, z_top)) + ypush, z_top, tw, td, tl, -1.0, tlo, thi)
    lower_row = [
        (-0.022, 0.0030, 0.0025, 0.0095, 0.0000, 0.44, 0.68),
        (-0.012, 0.0032, 0.0026, 0.0110, 0.0012, 0.60, 0.84),
        (-0.004, 0.0030, 0.0026, 0.0088, 0.0016, 0.62, 0.86),
        ( 0.004, 0.0030, 0.0026, 0.0088, 0.0016, 0.62, 0.86),
        ( 0.012, 0.0032, 0.0026, 0.0110, 0.0012, 0.60, 0.84),
        ( 0.022, 0.0030, 0.0025, 0.0095, 0.0000, 0.44, 0.68),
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
        ey = float(front(side * EYE[0], EYE[1])) + 0.0196
        pos, tri = ball((ex, ey, ez), (0.0090, 0.0036, 0.0088), 7, 14)
        r = np.hypot(pos[:, 0] - ex, pos[:, 2] - ez) / 0.0090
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


def _strand_root(a_rad, z):
    """Organic root point on skull surface buried slightly inside so no gap or straight hairline shows."""
    w, back, ahead = side_of(z, 1), side_of(z, 3), side_of(z, 2)
    r_y = ahead if np.cos(a_rad) > 0 else back
    return np.array((w * np.sin(a_rad) * 0.94, r_y * np.cos(a_rad) * (0.86 if np.cos(a_rad) > 0 else 0.95), z))


def _dome_z(x, y):
    """Skull surface height z on the upper dome for a given (x, y), searching downward from apex."""
    for z in np.linspace(0.248, 0.170, 40):
        rx = float(side_of(z, 1))
        ry = float(side_of(z, 2) if y >= 0 else side_of(z, 3))
        if (x / max(rx, 1e-4)) ** 2 + (y / max(ry, 1e-4)) ** 2 <= 1.0:
            return z
    return 0.195


def hair():
    """Two-layer full billowing hair with classic M-shaped bald upper-right/upper-left temple bays.
    206 strands total (78 broad dark-auburn base locks + 128 fine fiery copper wisps) over a
    tightly-sampled rear backing cap that clears cowl() at every dome chord and seals the nape."""
    m, rng = Mesh(211), np.random.default_rng(1996)

    # Rear occiput backing cap OUTSIDE cowl() (1.036x); dense z rows on the upper dome guarantee
    # NO flat chord ever dips inside cowl()! open_deg(z) keeps front upper-left/right temples bald
    # while curving cleanly around behind the coronal plane to seal the entire rear crown & nape.
    rz = np.array((-0.095, -0.040, 0.020, 0.080, 0.132, 0.172, 0.200, 0.220, 0.236, 0.246, 0.249))
    n_rz, n_ra = len(rz), 15
    open_deg = np.interp(rz, (-0.095, 0.120, 0.172, 0.215, 0.249), (104.0, 104.0, 114.0, 122.0, 130.0))
    u = np.linspace(0.0, 1.0, n_ra)[None]
    ra = np.radians(open_deg[:, None] + (360.0 - 2.0 * open_deg[:, None]) * u)
    rp = np.stack([
        side_of(rz, 1)[:, None] * 1.036 * np.sin(ra),
        side_of(rz, 3)[:, None] * 1.036 * np.cos(ra),
        np.broadcast_to(rz[:, None], (n_rz, n_ra)),
    ], -1).reshape(-1, 3)
    # Lift upper dome rows gently above cowl() curvature so no chord ever dips inside at the apex.
    rp[:, 2] += 0.005 * np.clip((rp[:, 2] - 0.185) / 0.064, 0.0, 1.0)
    m.add(rp, outwards(rp, grid(n_rz, n_ra, False)[0], np.array((0.0, 0.0, 0.06))),
          shade(HAIR, np.clip(0.16 + 0.24 * np.clip((rp[:, 2] + 0.02) / 0.24, 0, 1) + 0.16 * noise(rp, 16, 212), 0.10, 0.60)))

    def add_strand(c, rx, ry, sides, ref_up, lit_rings, lit_tip):
        """Open-root rounded-tip strand: (n-1) plump elliptical rings + short soft apex tip,
        parallel-transported frame, and root-ring outward normal check."""
        n = len(c)
        n_rings = n - 1
        ang = np.linspace(0.0, 2.0 * np.pi, sides, endpoint=False)
        ca, sa = np.cos(ang), np.sin(ang)
        verts = []
        u_vec = None
        for i in range(n_rings):
            t = c[1] - c[0] if i == 0 else c[i + 1] - c[i - 1]
            t = t / np.maximum(np.linalg.norm(t), 1e-8)
            base_ref = ref_up if u_vec is None else u_vec
            proj = base_ref - t * np.dot(base_ref, t)
            if np.linalg.norm(proj) < 1e-6:
                fb = np.array((1.0, 0.0, 0.0)) if abs(t[0]) < 0.8 else np.array((0.0, 1.0, 0.0))
                proj = fb - t * np.dot(fb, t)
            u_vec = proj / np.maximum(np.linalg.norm(proj), 1e-8)
            v_vec = np.cross(t, u_vec)
            v_vec /= np.maximum(np.linalg.norm(v_vec), 1e-8)
            verts.append(c[i][None, :] + (rx[i] * ca)[:, None] * u_vec[None, :] + (ry[i] * sa)[:, None] * v_vec[None, :])
        verts.append(c[-1][None, :])
        pos = np.vstack(verts)
        tris = []
        for i in range(n_rings - 1):
            r0, r1 = i * sides, (i + 1) * sides
            for j in range(sides):
                jn = (j + 1) % sides
                tris.append((r0 + j, r0 + jn, r1 + j))
                tris.append((r0 + jn, r1 + jn, r1 + j))
        last = (n_rings - 1) * sides
        apex = n_rings * sides
        for j in range(sides):
            tris.append((last + j, last + (j + 1) % sides, apex))
        tri = np.asarray(tris, dtype=np.int32)
        rc = 0.5 * (c[0] + c[1])
        t0 = tri[:2 * sides]
        fn = np.cross(pos[t0[:, 1]] - pos[t0[:, 0]], pos[t0[:, 2]] - pos[t0[:, 0]])
        tc = (pos[t0[:, 0]] + pos[t0[:, 1]] + pos[t0[:, 2]]) / 3.0 - rc
        if np.sum(fn * tc) < 0.0:
            tri = tri[:, (0, 2, 1)]
        lit = np.append(np.repeat(lit_rings, sides), lit_tip)
        m.add(pos, tri, shade(HAIR, np.clip(lit, 0.06, 1.0)))

    def make_wing_strand(a, z, wide_base, is_fine):
        root = _strand_root(a, z)
        out = np.array((np.sin(a), np.cos(a), 0.0))
        # Billow outward (+-x) and backward (-y), curving softly back inward/down at tips (fluffy puffs, not spikes!)
        side_s = 1.0 if np.sin(a) >= 0 else -1.0
        sweep = np.array((np.sin(a) * 1.12, np.cos(a) - 0.48, -0.06))
        sweep /= np.maximum(np.linalg.norm(sweep), 1e-8)
        across = np.array((np.cos(a), -np.sin(a), 0.0))
        # Tighter tip spacing (0.74 -> 0.94) gives soft rounded curl ends instead of needle points.
        t = np.array((0.0, 0.34, 0.72, 0.94))
        sides = 3 if is_fine else 4
        high_f = np.clip((z + 0.04) / 0.19, 0.0, 1.0)
        puff = rng.uniform(0.036, 0.072) * (0.76 + 0.38 * high_f)
        side_lift = rng.uniform(0.006, 0.030) * (0.40 + 0.85 * high_f)
        drop = rng.uniform(0.088, 0.148) * (1.06 - 0.22 * high_f)
        wave = rng.uniform(0.010, 0.022)
        ph = rng.uniform(0.0, 6.28)
        curl_in = rng.uniform(0.010, 0.024)
        c = root[None, :] + sweep[None, :] * (puff * np.sin(np.clip(t * 2.25, 0, np.pi * 0.72)) - 0.010 * (t == 0))[:, None]
        c[:, 0] -= side_s * curl_in * (t ** 2.6)
        c += across[None, :] * (wave * np.sin(t * 5.2 + ph) + rng.normal(0.0, 0.012) * t)[:, None]
        c[:, 2] += side_lift * np.sin(np.clip(t * 2.6, 0, np.pi * 0.65)) - drop * (t ** 1.48)
        jitter = rng.uniform(-0.08, 0.10)
        if is_fine:
            rad = wide_base * np.array((0.94, 1.18, 0.78))
            add_strand(c, rad * 1.40, rad * 0.82, sides, out + (0.0, 0.0, 0.12), np.array((0.40, 0.72, 0.92)) + jitter, 0.94 + jitter)
        else:
            rad = wide_base * np.array((0.92, 1.18, 0.80))
            add_strand(c, rad * 1.08, rad * 0.94, sides, out + (0.0, 0.0, 0.12), np.array((0.14, 0.30, 0.46)) + jitter, 0.52 + jitter)

    def make_crown_strand(is_fine):
        # Broader, taller central crest bridging from forehead apex seamlessly into the sealed rear cap.
        x = rng.uniform(-0.034, 0.034)
        y = rng.uniform(-0.095, 0.050)
        z = _dome_z(x, y) - 0.008
        t = np.array((0.0, 0.34, 0.72, 0.95))
        sides = 3 if is_fine else 4
        center_f = 1.0 - 0.28 * (abs(x) / 0.034)
        lift = rng.uniform(0.038, 0.064) * center_f
        back = rng.uniform(0.042, 0.072)
        sway = rng.uniform(-0.012, 0.012)
        c = np.stack([
            x + sway * t + rng.uniform(-0.005, 0.005) * np.sin(t * 4.5),
            y - back * (t ** 1.32) + 0.004 * (t == 0),
            z + lift * np.sin(np.clip(t * 2.0, 0.0, np.pi * 0.68)) - 0.018 * (t ** 2.2),
        ], 1)
        jitter = rng.uniform(-0.08, 0.10)
        wide = rng.uniform(0.0065, 0.0105) if is_fine else rng.uniform(0.016, 0.023)
        if is_fine:
            rad = wide * np.array((0.94, 1.18, 0.76))
            add_strand(c, rad * 1.36, rad * 0.84, sides, np.array((0.0, 0.3, 1.0)), np.array((0.40, 0.74, 0.94)) + jitter, 0.96 + jitter)
        else:
            rad = wide * np.array((0.92, 1.18, 0.80))
            add_strand(c, rad, rad * 0.92, sides, np.array((0.0, 0.3, 1.0)), np.array((0.14, 0.28, 0.46)) + jitter, 0.52 + jitter)

    def make_back_strand(a, z, wide_base, is_fine):
        root = _strand_root(a, z)
        out = np.array((np.sin(a), np.cos(a), 0.0))
        across = np.array((np.cos(a), -np.sin(a), 0.0))
        t = np.array((0.0, 0.34, 0.72, 0.95))
        sides = 3 if is_fine else 4
        flare = rng.uniform(0.020, 0.044)
        drop = rng.uniform(0.085, 0.138)
        wave = rng.uniform(0.008, 0.018)
        ph = rng.uniform(0.0, 6.28)
        c = root[None, :] + out[None, :] * (flare * np.sin(np.clip(t * 2.2, 0, np.pi * 0.72)) - 0.008 * (t == 0))[:, None]
        c += across[None, :] * (wave * np.sin(t * 5.0 + ph))[:, None]
        c[:, 2] += 0.014 * np.sin(np.clip(t * 2.4, 0, np.pi * 0.65)) - drop * (t ** 1.40)
        jitter = rng.uniform(-0.08, 0.08)
        if is_fine:
            rad = wide_base * np.array((0.94, 1.18, 0.78))
            add_strand(c, rad * 1.42, rad * 0.84, sides, out + (0.0, 0.0, 0.12), np.array((0.36, 0.68, 0.90)) + jitter, 0.92 + jitter)
        else:
            rad = wide_base * np.array((0.92, 1.18, 0.80))
            add_strand(c, rad * 1.08, rad * 0.92, sides, out + (0.0, 0.0, 0.12), np.array((0.12, 0.28, 0.44)) + jitter, 0.48 + jitter)

    # Regions 1 & 2: Lush billowing Right (side=+1) and Left (side=-1) side wings (64 each = 128)
    for side in (1, -1):
        for k in range(24):
            if k < 10:
                a_deg = rng.uniform(76.0, 106.0)
                z = rng.uniform(-0.020, 0.120)
            else:
                a_deg = rng.uniform(106.0, 134.0)
                z = rng.uniform(-0.045, 0.162)
            a = np.radians(a_deg if side == 1 else 360.0 - a_deg)
            make_wing_strand(a, z, rng.uniform(0.017, 0.026), is_fine=False)
        for k in range(40):
            if k < 16:
                a_deg = rng.uniform(76.0, 106.0)
                z = rng.uniform(-0.020, 0.122)
            else:
                a_deg = rng.uniform(106.0, 134.0)
                z = rng.uniform(-0.045, 0.162)
            a = np.radians(a_deg if side == 1 else 360.0 - a_deg)
            make_wing_strand(a, z, rng.uniform(0.0062, 0.0102), is_fine=True)

    # Region 3: Fuller, taller central top-crown tuft (12 broad + 20 fine = 32 strands)
    for _ in range(12):
        make_crown_strand(is_fine=False)
    for _ in range(20):
        make_crown_strand(is_fine=True)

    # Region 4: Dense rear skull & sealed center nape (18 broad + 28 fine = 46 strands)
    for k in range(18):
        if k < 5:
            # Extra center-nape locks closing the lower vertical V-gap
            a = np.radians(164.0 + 32.0 * (k + rng.uniform(0.1, 0.9)) / 5.0)
            z = rng.uniform(-0.078, 0.050)
        else:
            a = np.radians(122.0 + 116.0 * (k - 5 + rng.uniform(0.08, 0.92)) / 13.0)
            z = (0.040, 0.125, 0.195, 0.228)[k % 4] + rng.uniform(-0.018, 0.018)
        make_back_strand(a, z, rng.uniform(0.020, 0.029), is_fine=False)
    for k in range(28):
        if k < 8:
            a = np.radians(rng.uniform(160.0, 200.0))
            z = rng.uniform(-0.082, 0.075)
        else:
            a = np.radians(rng.uniform(122.0, 238.0))
            z = rng.uniform(-0.035, 0.232)
        make_back_strand(a, z, rng.uniform(0.0062, 0.0100), is_fine=True)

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
    'pw_glow': (glow, 1),
    'pw_hand_l': (lambda: hand(-1), 1),
    'pw_hand_r': (lambda: hand(1), 1),
    'pw_arm': (arm, 1),
    'pw_fore': (forearm, 1),
    'pw_thigh': (thigh, 1),
    'pw_calf': (calf, 1),
    'pw_foot': (foot, 1),
    'pw_ruff': (ruff, 2),
    'pw_chest': (chest, 2),
    'pw_hips': (hips, 2),
    'pw_mask': (mask, 4),
    'pw_cowl': (cowl, 1),
    'pw_hair': (hair, 2),
}
