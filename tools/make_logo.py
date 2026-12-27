"""Generate the BetterTransmog logo without any third-party packages.

Outputs (paths relative to the addon folder):
  media/logo.tga    64x64 32-bit TGA  - in-game icon (## IconTexture)
  art/logo.png      512x512 PNG       - the logo
  art/logo-400.png  400x400 PNG       - CurseForge project avatar (the size CurseForge asks for)
  art/logo-64.png   64x64 PNG         - preview of the in-game icon

Design: the first BetterTransmog logo (a horned helmet in two loose halves, with the four-way "move and resize" arrows
in front) in the style that all of Miauwware's logos share: the purple tile with a gold rim, and cat ears (the
signature) where the horns were. The left half is gold, the right half has the first logo's violet and pink: a look that
changes. All shapes are signed distance fields in 0..1 coordinates (x to the right, y down), so the same design renders
crisply at any size. Original artwork (no Blizzard assets). Must stay readable at 64px: look at art/logo-64.png.

Run:  python tools/make_logo.py
"""
import math
import os
import struct
import zlib
from concurrent.futures import ProcessPoolExecutor
from functools import lru_cache

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


# --------------------------------------------------------------------------- SDFs
def sd_circle(x, y, cx, cy, r):
    return math.hypot(x - cx, y - cy) - r


def sd_round_box(x, y, cx, cy, hw, hh, r):
    qx = abs(x - cx) - hw + r
    qy = abs(y - cy) - hh + r
    return math.hypot(max(qx, 0.0), max(qy, 0.0)) + min(max(qx, qy), 0.0) - r


def sd_segment(x, y, ax, ay, bx, by):
    px, py, dx, dy = x - ax, y - ay, bx - ax, by - ay
    h = max(0.0, min(1.0, (px * dx + py * dy) / (dx * dx + dy * dy)))
    return math.hypot(px - dx * h, py - dy * h)


def sd_polygon(x, y, pts):
    d = (x - pts[0][0]) ** 2 + (y - pts[0][1]) ** 2
    s = 1.0
    n = len(pts)
    j = n - 1
    for i in range(n):
        ex, ey = pts[j][0] - pts[i][0], pts[j][1] - pts[i][1]
        wx, wy = x - pts[i][0], y - pts[i][1]
        h = max(0.0, min(1.0, (wx * ex + wy * ey) / (ex * ex + ey * ey)))
        bx, by = wx - ex * h, wy - ey * h
        d = min(d, bx * bx + by * by)
        c1 = y >= pts[i][1]
        c2 = y < pts[j][1]
        c3 = ex * wy > ey * wx
        if (c1 and c2 and c3) or (not c1 and not c2 and not c3):
            s = -s
        j = i
    return s * math.sqrt(d)


def sd_star4(x, y, cx, cy, r):
    # 4-point sparkle with curved sides
    return (math.sqrt(abs(x - cx) / r) + math.sqrt(abs(y - cy) / r) - 1.0) * r * 0.45


def curve(start, *parts):
    """Points of a closed shape. A part is (x, y) for a straight line, or three points for a Bezier curve."""
    pts = [start]
    for part in parts:
        if len(part) == 2:
            pts.append(part)
            continue
        (x0, y0), ((x1, y1), (x2, y2), (x3, y3)) = pts[-1], part
        for i in range(1, 11):
            u = i / 10
            v = 1 - u
            a, b, c, d = v * v * v, 3 * v * v * u, 3 * v * u * u, u * u * u
            pts.append((a * x0 + b * x1 + c * x2 + d * x3, a * y0 + b * y1 + c * y2 + d * y3))
    if math.dist(pts[0], pts[-1]) < 1e-9:                # the shape closes by itself
        pts.pop()
    return pts


# --------------------------------------------------------------------------- colors
def hexc(h, a=1.0):
    h = h.lstrip("#")
    return (int(h[0:2], 16) / 255, int(h[2:4], 16) / 255, int(h[4:6], 16) / 255, a)


def lerp(a, b, t):
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(4))


def clamp01(t):
    return max(0.0, min(1.0, t))


BG_TOP, BG_BOT = hexc("#4b2a7a"), hexc("#1c0f30")
RIM = hexc("#d9ad45")
OUTLINE = hexc("#1a0b2e")
SHADOW = hexc("#000000", 0.35)
GOLD_LIGHT, GOLD_DARK, GOLD_EDGE = hexc("#ffeb9c"), hexc("#cf8a14"), hexc("#fff8d6", 0.75)
VIOLET_LIGHT, VIOLET_DARK, VIOLET_EDGE = hexc("#ffb8f3"), hexc("#7d47e0"), hexc("#ffe6fd", 0.75)
EAR_INNER, EAR_INNER_VIOLET = hexc("#f4a6b8"), hexc("#5a2bb0")
GLOW = hexc("#a56bff")
ARROW_LIGHT, ARROW_DARK, ARROW_OUTLINE = hexc("#e8fcff"), hexc("#45aef7"), hexc("#0b2347")
SPARKLE, SPARKLE_BLUE = hexc("#fff4c4"), hexc("#9fdcff")

# ---- the design: change from here ...
# Helmet and ears are symmetrical: these are the right half, as (distance from the middle, y), drawn at SCALE.
SCALE, MIDDLE = 0.95, (0.50, 0.505)
HALF = curve((0.03, 0.27), ((0.03, 0.25), (0.04, 0.24), (0.06, 0.243)), ((0.20, 0.27), (0.26, 0.39), (0.275, 0.50)),
             ((0.28, 0.57), (0.31, 0.62), (0.31, 0.68)), ((0.31, 0.73), (0.26, 0.75), (0.21, 0.74)),
             ((0.16, 0.73), (0.12, 0.72), (0.10, 0.71)), ((0.13, 0.64), (0.155, 0.58), (0.165, 0.53)),
             ((0.17, 0.50), (0.185, 0.49), (0.20, 0.475)), ((0.215, 0.455), (0.205, 0.43), (0.18, 0.43)), (0.06, 0.43),
             ((0.04, 0.43), (0.03, 0.42), (0.03, 0.40)))
EAR = curve((0.145, 0.215), ((0.18, 0.16), (0.23, 0.11), (0.295, 0.08)), ((0.315, 0.072), (0.333, 0.085), (0.335, 0.105)),
            ((0.35, 0.21), (0.355, 0.32), (0.335, 0.43)), ((0.33, 0.455), (0.305, 0.455), (0.30, 0.435)),
            ((0.275, 0.34), (0.225, 0.275), (0.155, 0.243)), ((0.143, 0.236), (0.14, 0.226), (0.145, 0.215)))
EAR_IN = curve((0.215, 0.205), ((0.24, 0.175), (0.27, 0.15), (0.30, 0.132)), ((0.312, 0.20), (0.315, 0.27), (0.31, 0.335)),
               ((0.29, 0.28), (0.26, 0.235), (0.215, 0.205)))
GLOW_W = 0.09
ARROWS, ARROW_LEN = (0.50, 0.685), 0.185             # centre and length of the four-way arrows


def place(x, y):
    """Tile coordinates -> the helmet's own (distance from the middle, y)."""
    return abs(x - MIDDLE[0]) / SCALE, (y - MIDDLE[1]) / SCALE + 0.5


@lru_cache(maxsize=4)
def helmet(x, y):
    m, v = place(x, y)
    return min(sd_polygon(m, v, HALF), sd_polygon(m, v, EAR)) * SCALE


def ear_inner(x, y):
    return sd_polygon(*place(x, y), EAR_IN) * SCALE


def by_side(left, right):
    return lambda x, y: left if x < 0.5 else right


def metal(x, y):
    t = clamp01((y - 0.10) / 0.63)
    return lerp(GOLD_LIGHT, GOLD_DARK, t) if x < 0.5 else lerp(VIOLET_LIGHT, VIOLET_DARK, t)


def glow(x, y):
    return GLOW[:3] + (0.55 * clamp01(1 - max(helmet(x, y), 0.0) / GLOW_W) ** 2,)


@lru_cache(maxsize=4)
def arrows(x, y):
    # all four are the same arrow: fold the plane onto it
    u, v = abs(x - ARROWS[0]), abs(y - ARROWS[1])
    u, v = max(u, v), min(u, v)
    base, half = ARROW_LEN * 0.6, ARROW_LEN * 0.37
    return min(sd_polygon(u, v, [(base, -half), (ARROW_LEN, 0.0), (base, half)]),
               max(v - ARROW_LEN * 0.14, u - base - 0.01))


DESIGN = [
    (lambda x, y: helmet(x, y) - GLOW_W, glow),
    (lambda x, y: helmet(x, y) - 0.016, lambda x, y: OUTLINE),
    (helmet, metal),
    (ear_inner, by_side(EAR_INNER, EAR_INNER_VIOLET)),
    (lambda x, y: abs(helmet(x, y) + 0.0055) - 0.0055, by_side(GOLD_EDGE, VIOLET_EDGE)),

    (lambda x, y: arrows(x - 0.010, y - 0.016) - 0.023, lambda x, y: SHADOW),
    (lambda x, y: arrows(x, y) - 0.023, lambda x, y: ARROW_OUTLINE),
    (lambda x, y: arrows(x, y) - 0.003, lambda x, y: lerp(ARROW_LIGHT, ARROW_DARK, clamp01((y - 0.50) / 0.37))),

    (lambda x, y: sd_star4(x, y, 0.13, 0.57, 0.052), lambda x, y: SPARKLE),
    (lambda x, y: sd_star4(x, y, 0.87, 0.57, 0.052), lambda x, y: SPARKLE_BLUE),
]
# ---- ... to here

LAYERS = [
    # tile + rim, the same for every addon
    (lambda x, y: sd_round_box(x, y, 0.5, 0.5, 0.47, 0.47, 0.13),
     lambda x, y: lerp(BG_TOP, BG_BOT, y)),
] + DESIGN + [
    (lambda x, y: abs(sd_round_box(x, y, 0.5, 0.5, 0.47, 0.47, 0.13) + 0.012) - 0.012,
     lambda x, y: RIM),
]


# --------------------------------------------------------------------------- render
def render_rows(job):
    """Rows of RGBA bytes, anti-aliased via the SDF. job = (size, first row, row after the last)."""
    size, first, last = job
    px = 1.0 / size
    rows = []
    for j in range(first, last):
        y = (j + 0.5) * px
        row = bytearray()
        for i in range(size):
            x = (i + 0.5) * px
            r = g = b = a = 0.0
            for sdf, color in LAYERS:
                cov = 0.5 - sdf(x, y) / px
                if cov <= 0.0:
                    continue
                cov = min(cov, 1.0)
                cr, cg, cb, ca = color(x, y)
                sa = ca * cov
                # premultiplied "over"
                r = cr * sa + r * (1 - sa)
                g = cg * sa + g * (1 - sa)
                b = cb * sa + b * (1 - sa)
                a = sa + a * (1 - sa)
            if a > 0:
                row += bytes((round(r / a * 255), round(g / a * 255), round(b / a * 255), round(a * 255)))
            else:
                row += b"\0\0\0\0"
        rows.append(bytes(row))
    return rows


def render(pool, size):
    """The whole picture, top row first. Split over the processor's cores: a lot faster."""
    jobs = [(size, j, min(j + 16, size)) for j in range(0, size, 16)]
    return [row for rows in pool.map(render_rows, jobs) for row in rows]


def downsample(rows, factor):
    """Box-filter downsample (premultiplied) for a crisp small icon."""
    size = len(rows) // factor
    out = []
    for j in range(size):
        row = bytearray()
        for i in range(size):
            acc = [0.0, 0.0, 0.0, 0.0]
            for dj in range(factor):
                src = rows[j * factor + dj]
                for di in range(factor):
                    k = (i * factor + di) * 4
                    al = src[k + 3] / 255
                    acc[0] += src[k] * al
                    acc[1] += src[k + 1] * al
                    acc[2] += src[k + 2] * al
                    acc[3] += al
            n = factor * factor
            al = acc[3] / n
            if al > 0:
                row += bytes((round(acc[0] / n / al), round(acc[1] / n / al), round(acc[2] / n / al), round(al * 255)))
            else:
                row += b"\0\0\0\0"
        out.append(bytes(row))
    return out


def write_png(path, rows):
    size = len(rows)
    raw = b"".join(b"\0" + r for r in rows)

    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(png)


def write_tga(path, rows):
    size = len(rows)
    # uncompressed true-color, 32 bpp, 8 alpha bits, top-left origin (0x28)
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, size, size, 32, 0x28)
    data = bytearray()
    for r in rows:
        for i in range(0, len(r), 4):
            data += bytes((r[i + 2], r[i + 1], r[i], r[i + 3]))  # BGRA
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(header + data)


if __name__ == "__main__":
    with ProcessPoolExecutor() as workers:
        big, avatar, small = (render(workers, size) for size in (512, 400, 256))
    write_png(os.path.join(ROOT, "art", "logo.png"), big)
    write_png(os.path.join(ROOT, "art", "logo-400.png"), avatar)
    icon = downsample(small, 4)
    write_png(os.path.join(ROOT, "art", "logo-64.png"), icon)
    write_tga(os.path.join(ROOT, "media", "logo.tga"), icon)
    print("wrote art/logo.png, art/logo-400.png, art/logo-64.png, media/logo.tga")
