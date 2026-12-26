"""Reads and writes the game's model files: .zdr (a drawable) and .ztyp (its archetypes).

The material, and the tables that describe the file to the game, are not written from scratch:
they are taken from a small model that is known to load, the one the "superman" mod installs in
mods/stream/superman. Only that structure is used; mesh, colours, names and bounds are ours.
"""
import math
import struct

import numpy as np

VIRTUAL, PHYSICAL = 0x50000000, 0x60000000
M64 = (1 << 64) - 1
UV_TEXEL = 0x07A52561  # one plain spot of the material's texture, for every vertex
UV_LAYER = 0x18BC1E84
NORMAL_TOP = 0xB64 << 20  # flat normal map, so the tangent bits do not matter
CLUSTER_VERTS, CLUSTER_TRIS = 96, 120  # the format allows 128 and 128


def _rot(x, r):
    return ((x << r) | (x >> (64 - r))) & M64


def _mix(k):
    k ^= k >> 33
    k = k * 0xFF51AFD7ED558CCD & M64
    k ^= k >> 33
    k = k * 0xC4CEB9FE1A85EC53 & M64
    return k ^ (k >> 33)


def name_hash(name):
    """The 64-bit name of a model: the first half of MurmurHash3 x64 128."""
    b = name.lower().encode()
    c1, c2, h1, h2, n = 0x87C37B91114253D5, 0x4CF5AD432745937F, 0, 0, len(b)
    for i in range(n // 16):
        k1, k2 = struct.unpack_from('<QQ', b, i * 16)
        h1 ^= _rot(k1 * c1 & M64, 31) * c2 & M64
        h1 = ((_rot(h1, 27) + h2) * 5 + 0x52DCE729) & M64
        h2 ^= _rot(k2 * c2 & M64, 33) * c1 & M64
        h2 = ((_rot(h2, 31) + h1) * 5 + 0x38495AB5) & M64
    k1, k2 = struct.unpack('<QQ', b[n // 16 * 16:].ljust(16, b'\0'))
    if n % 16 > 8:
        h2 ^= _rot(k2 * c2 & M64, 33) * c1 & M64
    if n % 16 > 0:
        h1 ^= _rot(k1 * c1 & M64, 31) * c2 & M64
    h1 ^= n
    h2 ^= n
    h1 = (h1 + h2) & M64
    h2 = (h2 + h1) & M64
    return (_mix(h1) + _mix(h2)) & M64


def joaat(name):
    h = 0
    for c in name.lower().encode():
        h = (h + c) & 0xFFFFFFFF
        h = (h + (h << 10)) & 0xFFFFFFFF
        h ^= h >> 6
    h = (h + (h << 3)) & 0xFFFFFFFF
    h ^= h >> 11
    return (h + (h << 15)) & 0xFFFFFFFF


def split(data):
    """A resource file as (virtual part, physical part)."""
    magic, _, v, p = struct.unpack_from('<4I', data)
    assert magic == 0x38435352, 'not an RSC8 file'
    v, p = v & 0x7FFFFFF0, p & 0xFFFFFFF0
    assert len(data) == 16 + v + p, 'size does not fit the header'
    return data[16:16 + v], data[16 + v:]


def _align(b, n):
    return b + bytes(-len(b) % n)


# ---- mesh ----

def quantise(pos):
    """Positions as 64-bit words, with the base and step of each field. Fields: z, y, x."""
    lo, hi = pos.min(0), pos.max(0)
    size = np.maximum(hi - lo, 1e-6)
    base = np.array([lo[2], lo[1], lo[0]], np.float32)
    step = np.array([size[2] / 0xFFFFFF, size[1] / 0xFFFFFF, size[0] / 0xFFFF], np.float32)
    raw = np.stack([pos[:, 2], pos[:, 1], pos[:, 0]], 1)
    raw = np.rint((raw - base) / step.astype(np.float64))
    raw = np.clip(raw, 0, [0xFFFFFF, 0xFFFFFF, 0xFFFF]).astype(np.uint64)
    return pack_position(raw), base, step


def pack_position(raw):
    a, b, c = raw[:, 0], raw[:, 1], raw[:, 2]
    u = np.uint64
    return (a & u(255)) | (b & u(255)) << u(8) | (a >> u(8)) << u(16) | (b >> u(8)) << u(32) | c << u(48)


def unpack_position(q):
    u = np.uint64
    a = ((q >> u(16)) & u(0xFFFF)) << u(8) | (q & u(255))
    b = ((q >> u(32)) & u(0xFFFF)) << u(8) | ((q >> u(8)) & u(255))
    return np.stack([a, b, q >> u(48)], 1)


def pack_normals(n):
    n = n / np.abs(n).sum(1, keepdims=True)
    x, y = n[:, 0].copy(), n[:, 1].copy()
    low = n[:, 2] < 0
    sx, sy = np.where(x >= 0, 1, -1), np.where(y >= 0, 1, -1)
    x[low], y[low] = ((1 - np.abs(n[:, 1])) * sx)[low], ((1 - np.abs(n[:, 0])) * sy)[low]
    f = lambda v: np.rint((v + 1) / 2 * 1023).astype(np.uint32)
    return f(x) | f(y) << 10 | np.uint32(NORMAL_TOP)


def unpack_normals(w):
    x, y = (w & 1023) / 1023 * 2 - 1, ((w >> 10) & 1023) / 1023 * 2 - 1
    z = 1 - np.abs(x) - np.abs(y)
    low = z < 0
    fx, fy = (1 - np.abs(y)) * np.where(x >= 0, 1, -1), (1 - np.abs(x)) * np.where(y >= 0, 1, -1)
    n = np.stack([np.where(low, fx, x), np.where(low, fy, y), z], 1)
    return n / np.linalg.norm(n, axis=1, keepdims=True)


def spread(p):
    """Interleaves the bits of 10-bit grid places, so that sorting by it keeps neighbours together."""
    size = np.maximum(p.max(0) - p.min(0), 1e-9)
    q = ((p - p.min(0)) / size.max() * 1023).astype(np.int64)
    return sum(((q[:, k] >> b) & 1) << (3 * b + k) for b in range(10) for k in range(3))


def make_clusters(tris, pos):
    """Splits triangles into small groups of neighbours: a list of (vertex list, triangles)."""
    around = {}
    for i, t in enumerate(tris):
        for v in t:
            around.setdefault(v, []).append(i)
    # Loose pieces, such as single hairs, are put together with the ones next to them.
    order = np.argsort(spread(pos[np.array(tris)].mean(1)), kind='stable').tolist()
    left, out, at = set(range(len(tris))), [], 0
    while left:
        verts, local, group, front, seen, full = [], {}, [], [], set(), False
        while not full and len(group) < CLUSTER_TRIS:
            if not front:
                while at < len(order) and order[at] not in left:
                    at += 1
                if at == len(order):
                    break
                front.append(order[at])
                seen.add(order[at])
            # The waiting triangle that brings the fewest new vertices.
            k = min(range(min(len(front), 24)), key=lambda j: sum(v not in local for v in tris[front[j]]))
            i = front.pop(k)
            new = [v for v in tris[i] if v not in local]
            if len(verts) + len(new) > CLUSTER_VERTS:
                full = True
                continue
            for v in new:
                local[v] = len(verts)
                verts.append(v)
            group.append(tuple(local[v] for v in tris[i]))
            left.discard(i)
            for v in tris[i]:
                for j in around[v]:
                    if j in left and j not in seen:
                        seen.add(j)
                        front.append(j)
        out.append((verts, group))
    return out


def vertex_buffer(words, base, step, normals, colour, shade, uv, layer):
    n = len(words)
    streams = [words.astype('<u8').tobytes()] + [s.astype('<u4').tobytes() for s in (normals, colour, shade, uv, layer)]
    at = [0x80]
    for s in streams[:-1]:
        at.append(at[-1] + len(s))
    head = bytearray(0x80)
    struct.pack_into('<I', head, 0, 0x4042)
    for slot, offset, form in ((2, at[1], 0x21), (1, at[2], 0x26), (12, at[3], 0x26), (3, at[4], 0x28), (4, at[5], 0x28)):
        struct.pack_into('<I', head, slot * 4, offset // 2 << 8 | form)
    struct.pack_into('<I3fI4f', head, 0x5C, 0x200, *base, 0, *step, 4)
    assert at[1] == 0x80 + 8 * n
    return bytes(head) + b''.join(streams), at


def sphere(points):
    """The sphere round a cluster as (radius, centre), the way the game keeps it: a cluster whose
    sphere is out of view is not drawn. The centre is three cells of 12 bits, 1/16 m each. The bits
    above them are a cone, for clusters that are seen from some sides only; 0 is no cone.
    (docs/FORMAT.md of github.com/0x000NULL/vicerpf, "A meshlet's centre")"""
    cell = np.floor((points.min(0) + points.max(0)) / 2 * 16).astype(int) + 2048
    assert (cell >= 0).all() and (cell < 4096).all(), 'more than 128 m from the middle'
    far = np.linalg.norm(points - (cell - 2047.5) / 16, axis=1).max() + 0.002
    radius = np.float16(far)
    if radius < far:
        radius = np.nextafter(radius, np.float16(np.inf))
    x, y, z = map(int, cell)
    return int(np.frombuffer(radius.tobytes(), '<u2')[0]), x | y << 12 | z << 32


def index_buffer(clusters, spheres):
    tris = sum(len(t) for _, t in clusters)
    refs = sum(len(v) for v, _ in clusters)
    assert tris < 65536 and refs < 65536 and len(clusters) < 2048
    out, first_ref, first_tri = [struct.pack('<HHII', len(clusters), 0x8000, tris, refs)], 0, 0
    for (verts, group), (radius, centre) in zip(clusters, spheres):
        out.append(struct.pack('<4HQ', (len(group) - 1) << 7 | (len(verts) - 1), radius, first_ref, first_tri, centre))
        first_ref += len(verts)
        first_tri += len(group)
    for i, (_, group) in enumerate(clusters):
        out.append(struct.pack('<%dI' % len(group), *(a | b << 7 | c << 14 | i << 21 for a, b, c in group)))
    for verts, _ in clusters:
        out.append(struct.pack('<%dH' % len(verts), *verts))
    return _align(b''.join(out), 16), tris, refs


# ---- files ----

def drawable(sample, name, lo, hi, vertices, places, indices, counts, palette, glow=None):
    """A .zdr with one mesh. `glow`: (brightness, strength, (r, g, b)) of the light it gives off."""
    s = bytearray(split(sample)[0])
    physical = _align(vertices, 64)
    index_at = len(physical)
    physical = _align(physical + indices, 2048)
    palette_at = len(physical)
    assert len(palette) == 0x300
    physical = physical + palette

    lo, hi = [np.asarray(v, np.float32) for v in (lo, hi)]
    centre = (lo + hi) / 2
    struct.pack_into('<4f', s, 0x20, *centre, float(np.linalg.norm(hi - centre)))
    struct.pack_into('<3f', s, 0x30, *lo)
    struct.pack_into('<3f', s, 0x40, *hi)
    struct.pack_into('<8f', s, 0xB20, *lo, lo[0], *hi, hi[0])
    if glow:
        struct.pack_into('<f', s, 0x320, glow[0])
        struct.pack_into('<f', s, 0x328, glow[1])
        struct.pack_into('<3f', s, 0x330, *glow[2])
    for slot, at in zip((4, 24, 25, 28, 29), places):
        struct.pack_into('<I', s, 0x4A0 + slot * 4, at)
    struct.pack_into('<I', s, 0x5D8, (places[0] - 0x80) // 8 << 10 | 4 * 28 + 1)  # vertices, bytes a vertex
    struct.pack_into('<I', s, 0x5F8, PHYSICAL + palette_at)
    struct.pack_into('<I', s, 0x6C8, len(indices) // 4)
    struct.pack_into('<I', s, 0x6D8, PHYSICAL + index_at)
    struct.pack_into('<I', s, 0x958, len(vertices) // 4)
    clusters, tris, refs = counts
    struct.pack_into('<HHBHB', s, 0xB48, clusters, tris, 0, refs, 0)
    label = (name + '.#dr').encode()
    assert len(label) < 0x30
    s[0xAF0:0xB20] = label.ljust(0x30, b'\0')
    return struct.pack('<4I', *struct.unpack_from('<2I', sample), len(s) | 0xB, len(physical) | 1) + bytes(s) + physical


def set_box(data, lo, hi):
    """The box of the mesh, along plain axes. The sample's own is tilted and metres away from it."""
    b = bytearray(data)
    struct.pack_into('<20f', b, 16 + 0x9A0, *lo, 0, *hi, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0)
    return bytes(b)


RECORD, RECORDS_AT, RECORDS_MOST = 0xB8, 0x60, 12


def types(sample, models, unique=0x5250_4453_5250_4453, clear=True):
    """A .ztyp. `models`: list of (name, lo, hi)."""
    s = bytearray(split(sample)[0])
    first = bytes(s[RECORDS_AT:RECORDS_AT + RECORD])
    assert len(models) <= RECORDS_MOST
    if clear:
        s[RECORDS_AT:RECORDS_AT + RECORD * RECORDS_MOST] = bytes(RECORD * RECORDS_MOST)
    for i in range(RECORDS_MOST):
        struct.pack_into('<Q', s, 0x900 + 8 * i, (i * RECORD) << 20 | 3 if i < len(models) else 0)
    struct.pack_into('<H', s, 0x980, len(models))
    for i, (name, lo, hi) in enumerate(models):
        r, h, j = bytearray(first), name_hash(name), joaat(name)
        lo, hi = [np.asarray(v, np.float32) for v in (lo, hi)]
        centre = (lo + hi) / 2
        struct.pack_into('<Q', r, 0x08, h)
        struct.pack_into('<Q', r, 0x20, h)
        struct.pack_into('<10f', r, 0x40, *lo, *hi, *centre, float(np.linalg.norm(hi - centre)))
        for at in (0x74, 0x78, 0x80, 0x88):
            struct.pack_into('<I', r, at, j)
        struct.pack_into('<2Q', r, 0xA0, h ^ unique, h ^ unique)
        s[RECORDS_AT + i * RECORD:RECORDS_AT + (i + 1) * RECORD] = r
    return sample[:16] + bytes(s)


def read_mesh(data):
    """The mesh of a .zdr back as arrays: positions, normals, colours, triangles."""
    s, g = split(data)
    at = struct.unpack_from('<I', s, 0x968)[0] - PHYSICAL
    v = g[at:at + 4 * struct.unpack_from('<I', s, 0x958)[0]]
    slot = lambda k: (struct.unpack_from('<I', v, 4 * k)[0] >> 8) * 2
    n = (slot(2) - 0x80) // 8
    words = np.frombuffer(v, '<u8', n, 0x80)
    base, step = np.frombuffer(v, '<f4', 3, 0x60), np.frombuffer(v, '<f4', 3, 0x70)
    pos = (unpack_position(words) * step.astype(np.float64) + base)[:, ::-1]
    normals = unpack_normals(np.frombuffer(v, '<u4', n, slot(2)))
    colour = np.frombuffer(v, '<u4', n, slot(1))
    i = struct.unpack_from('<I', s, 0x6D8)[0] - PHYSICAL
    m, _, t, r = struct.unpack_from('<HHII', g, i)
    heads = [struct.unpack_from('<4HQ', g, i + 12 + 16 * k) for k in range(m)]
    tris = np.frombuffer(g, '<u4', t, i + 12 + 16 * m)
    refs = np.frombuffer(g, '<u2', r, i + 12 + 16 * m + 4 * t)
    first = np.array([h[2] for h in heads])[tris >> 21]
    tri = np.stack([refs[first + ((tris >> k) & 127)] for k in (0, 7, 14)], 1)
    p = struct.unpack_from('<I', s, 0x5F8)[0] - PHYSICAL
    return dict(pos=pos, normals=normals, colour=colour, shade=np.frombuffer(v, '<u4', n, slot(12)),
                uv=np.frombuffer(v, '<u4', n, slot(3)), layer=np.frombuffer(v, '<u4', n, slot(4)), tri=tri,
                heads=heads, tris=tris, refs=refs, words=words, base=base, step=step,
                normal_words=np.frombuffer(v, '<u4', n, slot(2)), palette=g[p:p + 0x300], glow=(
                    struct.unpack_from('<f', s, 0x320)[0], struct.unpack_from('<f', s, 0x328)[0], struct.unpack_from('<3f', s, 0x330)))
