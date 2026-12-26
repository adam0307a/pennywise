"""A red balloon, three smaller ones to blow it up with, and a piece of its string.

Metres. A balloon stands on its knot: origin at the knot, +z up. A piece of string goes along +y.
"""
import numpy as np

from manhole import around
from shapes import Mesh, noise, ramp, shade, tube
from zifir import paint

RED, STRING = 0, 16
PIECE = 0.16  # metres of string; scripts/lib/balloon.luau knows it


def palette():
    colours = np.zeros((192, 4), np.uint8)
    colours[:, 3] = 255
    for at, a, b in ((RED, (40, 0, 3), (214, 10, 16)), (STRING, (70, 66, 60), (226, 220, 206))):
        colours[at:at + 16, :3] = ramp(a, b)
    return colours.tobytes()


def balloon(size, slim=1.0):
    """`size`: 1 when full. `slim`: how wide for its height, for a balloon with little air is long."""
    def make():
        m = Mesh(500)
        t = np.linspace(0, 1, 25)  # from the crown down to the neck
        a = t * np.pi
        wide = 0.158 * np.sin(a) ** 0.92 * (1 - 0.30 * t ** 2.2) * slim
        high = 0.055 + 0.335 * (0.5 + 0.5 * np.cos(a)) ** 0.86
        wide[0], wide[-1] = 0.0008, 0.011
        high[-1] = 0.028
        r = np.concatenate([wide, [0.0075, 0.0085, 0.021, 0.019, 0.001]]) * size
        z = np.concatenate([high, [0.012, 0.004, -0.012, -0.015, -0.006]]) * size
        pos, tri, _, _ = around(list(zip(r, z)), 32)
        up = pos[:, 2] / size / 0.39
        # Light comes through the skin: bright round the middle, darker at the thick crown and neck.
        tone = 0.80 - 0.42 * np.clip((up - 0.80) / 0.20, 0, 1) ** 2 * 0.5 - 0.62 * np.clip((0.34 - up) / 0.34, 0, 1) ** 1.3 + 0.03 * noise(pos / size, 9, 501)
        paint(m, pos, tri, np.full(len(tri), RED), np.clip(tone, 0.04, 1))
        # The string is wound round the neck.
        for k in range(3):
            b = np.linspace(0, 2 * np.pi, 13)
            m.add(*tube(np.stack([0.0095 * size * np.cos(b), 0.0095 * size * np.sin(b), np.full(13, (0.004 + 0.0045 * k) * size)], 1), np.full(13, 0.0028), np.full(13, 0.0028), 5, up=(0.01, 0.02, 1)), shade(STRING, 0.7))
        return m
    return make


def string():
    m = Mesh(510)
    y = np.linspace(-0.002, PIECE + 0.002, 7)
    # Thicker than a real one, or it is not seen from a few metres away.
    thick = np.full(7, 0.0036)
    pos, tri = tube(np.stack([np.zeros(7), y, np.zeros(7)], 1), thick, thick, 6)
    m.add(pos, tri, shade(STRING, 0.72 + 0.2 * noise(pos, 60, 511)))
    return m


# Name: the shape, and how many files it is cut into (see build.py). scripts/lib/balloon.luau knows these.
PARTS = {'bl_string': (string, 1), 'bl_puff_a': (balloon(0.30, 0.62), 1), 'bl_puff_b': (balloon(0.56, 0.80), 1), 'bl_puff_c': (balloon(0.80, 0.92), 1), 'bl_balloon': (balloon(1.0), 1)}
