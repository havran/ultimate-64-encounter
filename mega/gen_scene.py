"""Data of the 64 MHz test scene (mega/scene.asm) and a preview of its pictures.

Usage: python -I mega/gen_scene.py [--preview DIR]

Writes scene_day.bin (the colours of the moods, one for each kind of level), scene_pal.bin (the palette of
each, which the C64 sends to the Ultimate), scene_old.bin (moods in the normal colours, if that fails), scene_sky.bin (hills, clouds,
sun, stars) and scene_math.bin (tables of the projection in mega/field.asm) beside this file. The pillars
come from tools/view_ref.py, the reference of the normal game.

The display shows 160 x 122 pixels, every one in any of the 16 colours. A picture is not stored:
  * a "pattern" is one line of 160 colour numbers (0..127); plain lines are the same until a pillar gets wider
    or a new one begins, so a picture has some 20 of them, and one for each of the 34 lines that show
    something in the sky;
  * a screen line has a table of 128 colours; there are 28: 7 kinds of background, 4 rows of the dots.
Colour number = 4 * material + dot class (0..3). Materials: 0 sky / ground, 1.. pillars (1 + fog * SHADES +
shade). Then one number each: hills (lit, dark), clouds (top, bottom), sun / moon, stars; the last 16 are the
colours of the palette, for shots and enemies.
Everything but the pillars has plain colours. A mood gives the pillar materials two colours and the share of
the second in 1/16 (4 x 4 ordered dither); the C64 makes the line tables from that. The dots of a pillar
stick to it.
Mist lies on the horizon, in plain lines, thinner and thinner on the ground; the hills rise behind it, and
pillars fade to nearly its colour. In the last cell before they end they are lower and lower, so that a new one
rises out of the mist. A pillar must look solid: it never has a colour of the sky, ground, mist or hills, and its
dots mix only colours that are close to each other (checked in main).
Objects are images, scaled line by line into the patterns; below the view are rows of text.
The sky's things lie on a ring of 1024 pixels, TURN pixels a heading; the clouds also drift.
"""
import math
import os
import random
import struct
import sys
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "tools"))
import view_ref as v  # noqa: E402

LINES, HALF, WIDTH = 122, 72, 160         # (the lines below the horizon mirror those above)
FOGS, SHADES = 5, 5
START = (0x80, 0x80, 0, 0x80, 0x80, 0, 0, 0)     # X high, low, fraction, Z the same, heading, its fraction
FAR = 144                                 # pillars are in view up to here: 9 cells
RISE = 16                                 # ... and rise out of the mist in the last one
FOG_FROM, FOG_TO = 34.0, 144.0            # depth (16 units) of the first and the full fog
RADIUS = 11                               # cells to look at for that, also at the screen's sides
WIN = [int(math.sqrt((RADIUS + 1) ** 2 - 1 - b * b)) for b in range(RADIUS + 1)]
MAXN, MAXP = 48, 46                       # most pillars, most patterns of them (the C64's room)
TURN, RING = 4, 1024                      # the pillars move 3.5 (middle) to 4.2 pixels a heading
# the Ultimate's default colours
PAL = [0x000000, 0xf7f7f7, 0x8d2f34, 0x6ad4cd, 0x9835a4, 0x4cb442, 0x2c29b1, 0xefef5d,
       0x984e20, 0x5b3800, 0xd1676d, 0x4a4a4a, 0x7b7b7b, 0x9fef93, 0x6d6aef, 0xb2b2b2]
RGB = [((c >> 16) & 255, (c >> 8) & 255, c & 255) for c in PAL]
BAYER = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]

# Four moods with a palette of their own. Black (the border), WHITE, YELLOW and RED are the same in all of them, for
# text, radar, shots and warnings. The others: 2 sky (middle), 4, 5 sky (top, low), 6 mist, 7 haze, 8 ground,
# 10 the ball to collect (PRIZES; the palettes have any colour there), 11..15 a pillar's shades. The hills share two colours with the sky.
WHITE, YELLOW, RED = 1, 3, 9
FIXED = {0: "000000", WHITE: "ffffff", YELLOW: "ffe468", RED: "f03c30"}
OWN = [
    dict(name="day", stars=0, clouds=(1, 6), hills=(2, 4), sun=3, colours="000000 ffffff 7098d0 ffe468 4a80d4 8cb6ec cfe2f0 a6cf98"
         " 5fa64c f03c30 5f769c 35323f 5f5d6c 8c8c9a b5bac6 efe8da"),
    dict(name="sunset", stars=0, clouds=(6, 4), hills=(2, 4), sun=3, colours="000000 ffffff a8566e ffe468 84487c cc6660 f4b078 a4644e"
         " 54382e f03c30 643862 2c1a26 66303e 96524a cc8058 ffdca8"),
    dict(name="night", stars=1, clouds=(6, 7), hills=(2, 4), sun=1, colours="000000 ffffff 121a42 ffe468 0a1030 1a2454 3c4c82 1e2a50"
         " 101828 f03c30 161f42 34344a 585a70 7c8096 a6acc2 dce0ec"),
    dict(name="dawn", stars=0, clouds=(1, 5), hills=(2, 4), sun=3, colours="000000 ffffff b49cb8 ffe468 6ca4c8 eebcae f4d6c8 b8c8a4"
         " 7ea482 f03c30 846c9c 3a3a4e 64687c 9298a4 c4c2c4 fffaf0"),
]
# The space between two waves: no pillars, no hills; 10 is a planet, 11..15 are the spheres.
SPACE = dict(name="space", stars=1, clouds=(5, 2), hills=(5, 5), sun=10, colours="000000 ffffff 0e0b30 ffe468 060416 1d1150 6c3ca8 35196c"
             " 060416 f03c30 a860b8 0c3040 186478 30a0b0 78dce0 e0ffff")
for _m in OWN + [SPACE]:
    _m.update(rgb=[tuple(bytes.fromhex(c)) for c in _m["colours"].split()], middle=2, sky=4, low=5, veil=6, mist=6,
              haze=7, ground=8, use=[11, 12, 13, 14, 15])

# The same moods in the normal palette, for an Ultimate without its command interface, in palette numbers: sky, ground, hills (lit, dark), clouds (top, bottom), sun or moon, stars
# (0: none); mist, where it gets thin on the
# ground; a pillar's dark and light side in RGB and the colours it is made of.
MOODS = [
    dict(name="day", sky=14, ground=5, mist=3, haze=13, hills=(8, 9), clouds=(1, 15), sun=7, stars=0,
         pillar=(0x080808, 0xe0e0e0), use=[0, 11, 12, 15, 1]),
    dict(name="sunset", sky=10, ground=9, mist=4, haze=11, hills=(6, 0), clouds=(8, 2), sun=7, stars=0,
         pillar=(0x100000, 0xe8c080), use=[0, 2, 8, 7]),
    dict(name="night", sky=6, ground=0, mist=14, haze=6, hills=(0, 0), clouds=(14, 4), sun=1, stars=1,
         pillar=(0x404040, 0xc0c0c0), use=[11, 12, 15]),
    dict(name="dawn", sky=3, ground=13, mist=14, haze=3, hills=(4, 6), clouds=(1, 10), sun=7, stars=0,
         pillar=(0x101010, 0xf0e8e0), use=[0, 11, 12, 15, 1]),
]
OLDSPACE = dict(name="space", sky=0, ground=0, mist=14, haze=6, hills=(0, 0), clouds=(11, 11), sun=12, stars=1, veil=6,
                pillar=(0x404040, 0xc0c0c0), use=[11, 12, 15])
CLOSE = 50000                             # the largest colour distance of two colours dotted on a pillar
FINE = (FOGS - 1) * SHADES + 1            # steps of the fog: one shade after the other changes
HILL, CLOUD, SUN, STAR = (4 * (1 + FOGS * SHADES) + i for i in (0, 2, 4, 5))
DIRECT = 112                              # from here on: the 16 colours of the palette, for shots and enemies
PLAIN = [0, 1, 14, 7, 14, 6, 3, 13, 5, 2, 9, 11, 11, 12, 15, 1]     # ... in the normal palette
FOG_MAX = .85                             # how much of the mist's colour the farthest pillar takes

# the lines of the sky that have a pattern of their own
MIST = 6                                  # lines of mist above the horizon
THIN = "MMMMHMHHHHGHHGGH"                # below it: mist, haze, ground
SKYWARD = "T" * 17 + "TSTTSTSTSS" + "S" * 11 + "LSSLSLSLLS" + "L" * 8 + "LLLVLLVLVV"  # top, middle, low, mist in it
HILLS = 12                                # highest hill, from the mist up: lines 54..65
BAND = 16                                 # clouds and sun, from line 10
BANDTOP = 10
STARLINES = (3, 6, 29, 33, 38, 43)        # more lines with stars
SKYLINES = tuple(range(BANDTOP, BANDTOP + BAND)) + STARLINES


def make_sky():
    """(hill height + 128 if dark of every ring pixel, [(x, width, colour number, drifts)] of SKYLINES)"""
    rnd = random.Random(1983)
    x, points = 0, []
    while x < RING - 24:                   # hill tops and saddles in turn
        points.append((x, rnd.randint(7, HILLS) if len(points) & 1 else rnd.randint(1, 4)))
        x += rnd.randint(11, 30)
    if len(points) & 1:
        points.pop()
    points.append((RING, points[0][1]))
    hills = []
    for (x0, h0), (x1, h1) in zip(points, points[1:]):
        for x in range(x0, x1):
            h = h0 + (h1 - h0) * (x - x0) / (x1 - x0)
            hills.append(int(h + .5) + (128 if h1 > h0 else 0))     # the light comes from the right
    rows = [[] for _ in SKYLINES]
    x = 60
    for size in (30, 20, 36, 24, 28, 18):  # clouds: some round humps on a flat bottom
        low = rnd.randint(11, 15)
        humps = [(x + size * (i + .5) / 5 + rnd.uniform(-1, 1), low - rnd.uniform(0, 3) - rise, rnd.uniform(4, 6) + rise / 2)
                 for i, rise in enumerate(rnd.choice([(0, 3, 1, 4, 0), (0, 4, 5, 2, 0), (0, 1, 5, 3, 1)]))]
        for r in range(BAND):
            start = None
            for q in range(x - 12, x + size + 14):
                on = r <= low and any((q - c) ** 2 * 3 + (top - r) ** 2 <= rad * rad for c, top, rad in humps)
                if on and start is None:
                    start = q
                if not on and start is not None:
                    rows[r].append((start % RING, q - start, CLOUD + (1 if r > low - 3 else 0), 1))
                    start = None
        x += RING // 6 + rnd.randint(-20, 20)
    for r in range(BAND):                  # sun and moon: one disc
        w = math.sqrt(max(0, 7.5 ** 2 - (r - 7.5) ** 2)) / 1.9
        if w >= 1:
            rows[r].append((400 - int(w + .5), 2 * int(w + .5), SUN, 0))
    for i in range(44):
        rows[i % len(rows)].append((rnd.randrange(RING), 1, STAR, 0))
    return hills, rows


def linear(v):
    return tuple((c / 255) ** 2.2 for c in v)


def unpack(c):
    return (c >> 16) & 255, (c >> 8) & 255, c & 255


def mix(a, b, t):
    return tuple(x + (y - x) * t for x, y in zip(a, b))


def rgb_of(m):
    return m.get("rgb", RGB)


def distance(a, b):
    return sum(k * (x - y) ** 2 for k, x, y in zip((2, 4, 3), a, b))


def candidates(m):
    """(seen colour, penalty, pair, share): dots average in linear light; rough pairs cost."""
    rgb, use = rgb_of(m), [c for c in m["use"] if c not in behind(m)]
    order = sorted(use, key=lambda c: sum(k * x for k, x in zip((.3, .59, .11), rgb[c])))
    res = [(tuple(map(float, rgb[c])), 0.0, c * 17, 0) for c in order]
    for i, a in enumerate(order):
        for b in order[i + 1:i + 2] if "rgb" in m else order[i + 1:]:
            gap = distance(rgb[a], rgb[b])
            if gap >= CLOSE:
                continue
            for n in range(1, 16):
                seen = tuple(255 * c ** (1 / 2.2) for c in mix(linear(rgb[a]), linear(rgb[b]), n / 16))
                res.append((seen, gap * ROUGH * (.5 + 2 * (n / 16) * (1 - n / 16)), a + 16 * b, n))
    return res


ROUGH = .08                              # how much a pair of unlike colours costs


def best(target, cand):
    """(pair, share) that looks most like target."""
    r, g, b = target
    return min((2 * (s[0] - r) ** 2 + 4 * (s[1] - g) ** 2 + 3 * (s[2] - b) ** 2 + p, pair, n) for s, p, pair, n in cand)[1:]


def behind(m):
    """The colours of sky, ground, mist and hills."""
    return {m["sky"], m.get("low", m["sky"]), m.get("middle", m["sky"]), m["ground"], m["mist"], m["haze"]} | set(m["hills"])


def materials(m):
    """[(pair, share)] of the pillars in mood m."""
    rgb = rgb_of(m)
    back, cand = rgb[m["mist"]], candidates(m)
    if "rgb" in m:
        near = [rgb[c] for c in m["use"]]
    else:
        near = [mix(*map(unpack, m["pillar"]), s / (SHADES - 1)) for s in range(SHADES)]
    return [best(mix(near[s], back, f / (FOGS - 1) * FOG_MAX), cand) for f in range(FOGS) for s in range(SHADES)]


def record(m):
    """Mood m for the C64, 64 bytes: pairs, shares, hills, clouds, sun, stars, sky, ground, mist, haze, the low sky,
    the mist in it, the middle of the sky."""
    mats = materials(m)
    return bytes([p for p, _ in mats] + [n for _, n in mats] + list(m["hills"] + m["clouds"])
                 + [m["sun"], m["stars"], m["sky"], m["ground"], m["mist"], m["haze"], m.get("low", m["sky"]), m.get("veil", m["sky"]), m.get("middle", m["sky"])]).ljust(64, b"\0")


def looks(own=True):
    return OWN + [SPACE] if own else MOODS + [OLDSPACE]


def kind(y):
    """What is behind everything in line y: 0 sky, 1 ground, 2 mist, 3 haze, 4 low sky, 5 mist in it, 6 its middle."""
    if y < HALF:
        return 2 if y >= HALF - MIST else {"T": 0, "L": 4, "V": 5, "S": 6}[SKYWARD[y]]
    return {"G": 1, "M": 2, "H": 3}[THIN[y - HALF]] if y - HALF < len(THIN) else 1


def table(k, own=True):
    """The 128 colours of every line in mood number k, as the C64 makes them (low nibbles count)."""
    t, r = bytearray(), record(looks(own)[k])
    mats = FOGS * SHADES
    for y in range(LINES):
        back = r[2 * mats + 6 + kind(y)]
        t += bytes([back] * 4)
        for pair, share in zip(r[:mats], r[mats:]):
            t += bytes((pair >> 4 if share > BAYER[y & 3][x] else pair & 15) for x in range(4))
        t += r[2 * mats:2 * mats + 5] + bytes([r[2 * mats + 5] or back, 0, 0]) + bytes(range(16) if own else PLAIN)
    return bytes(t)


def fog_of(d):
    """Step of the fog, 0..FINE - 1."""
    return min(FINE - 1, max(0, int((d - FOG_FROM) / (FOG_TO - FOG_FROM) * FINE)))


def material(n, shade):
    """Colour number of a shade at step n of the fog. From one step to the next only one shade changes."""
    return 4 * (1 + (n + (0, 3, 1, 4, 2)[shade]) // SHADES * SHADES + shade)


def project(depth, lat, hf):
    """v.project_dl for up to 4096 units (there 2048): (left, width, hw, depth / 256) or None."""
    q = middle(depth, lat, hf)
    if q:
        c8, hw, d = q
        return (c8 - hw) >> 3, ((c8 + hw) >> 3) - ((c8 - hw) >> 3), hw, d


def middle(depth, lat, hf):
    """(middle on the screen, 1/8 pixel; half the width of a pillar there, 1/8 pixel; depth / 256) or None."""
    if not 512 <= depth < 256 * FAR:
        return None
    d, n = depth >> 8, 0
    if d >= 128:
        depth, lat, n = depth >> 1, lat >> 1, -1
    near = depth >> 8
    if (lat >> 8 if lat >= 0 else ~(lat >> 8)) > (near >> 1) + (near >> 3) + 5:
        return None
    if near >= 64:
        depth, lat, n = depth >> 1, lat >> 1, n - 1
    while depth < 8192:
        depth, lat, n = depth << 1, lat << 1, n + 1
    t = v.rot_g(hf)
    if t:
        m, side = depth >> 7, max(-77, min(77, lat >> 8))
        depth, lat = depth + v.rd(side + t) - v.rd(side - t), lat - v.rq(m + t) + v.rq(m - t)
        if depth >= 16384:
            depth, lat, n = depth >> 1, lat >> 1, n - 1
        elif depth < 8192:
            if n == 4:
                return None
            depth, lat, n = depth << 1, lat << 1, n + 1
    r = v.RCP[(depth >> 5) & 255]
    hi, lo = abs(lat) >> 8, abs(lat) & 255
    c8 = hi * (r >> 8) + ((hi * (r & 255) + lo * (r >> 8) + 128) >> 8)
    hw = (r * 5) >> (9 - n)
    c8 = 644 + (c8 if lat >= 0 else -c8)
    return c8, hw, d


def in_sight(state):
    """The cells that can have a visible pillar, as the C64 picks them (1/64 unit, rounded down)."""
    pxh, pxl, pxf, pzh, pzl, pzf, h, hf = state
    s16, c16 = v.SIN16[h], v.SIN16[h + 64]
    wd, wl = v.player_terms(pxl, pxf, pzl, pzf, h)
    mid_d, mid_l = ((16 * s16) >> 8) + ((16 * c16) >> 8) - wd, ((16 * c16) >> 8) - ((16 * s16) >> 8) - wl
    for rz in range(-RADIUS, RADIUS + 1):
        row_d, row_l = (((32 * rz * c16) >> 8) + mid_d >> 10) + 3, mid_l - ((32 * rz * s16) >> 8) >> 10
        for rx in range(-WIN[abs(rz)], WIN[abs(rz)] + 1):
            if (pxh + pzh + rx + rz) & 1:
                continue
            d, side = ((32 * rx * s16) >> 18) + row_d, ((32 * rx * c16) >> 18) + row_l
            if d >= 0 and (side if side >= 0 else ~side) <= limit(d):
                yield rx, rz


def limit(d):
    return min(127, (d >> 1) + (d >> 3) + 8)


def draw_list(state, cells=None):
    """[(hw, left, width, half, extra, 8 * step of the fog, step)], far to near; left may be off the
    screen, half is the height at the sides, extra what the middle is higher."""
    pxh, pxl, pxf, pzh, pzl, pzf, heading, hf = state
    wd, wl = v.player_terms(pxl, pxf, pzl, pzf, heading)
    res = []
    for rx, rz in cells or in_sight(state):
        p = v.pillar_at((pxh + rx) & 255, (pzh + rz) & 255)
        if p is None:
            continue
        pd, pl = v.pillar_terms(rx, rz, p[0], p[1], heading)
        q = project(pd - wd, pl - wl, hf)
        if q is None or q[0] + q[1] <= 0 or q[0] >= WIDTH:
            continue
        left, width, hw, d = q
        half = min(HALF, (hw + 1) >> 1)
        if d >= FAR - RISE:
            half = half * (FAR - d) + RISE - 1 >> 4
        res.append((hw, left, width, half, extra_of(hw) if half < HALF else 0, 8 * fog_of(d), step_of(width)))
    res.sort(key=lambda e: e[0])
    return res


def extra_of(hw):
    """The near side of a round pillar is nearer than its middle: rows its top rises (and its bottom falls)."""
    w = hw / 4
    return int(w * w / (140 - w / 2) + .5)


def inset(extra, k):
    """The part of the width / 256 that row k (1..extra) above the sides is narrower at each side."""
    return int(128 * (1 - math.sqrt(1 - ((k - .5) / extra) ** 2)) + .5) if 0 < k <= extra else 0


def step_of(width):
    return min(255, SHADES * 256 // max(1, width))


def first_shade(width):
    """Narrow pillars begin later, so that they show their middle shades (1/256 shade)."""
    return {1: 640, 2: 512, 3: 300, 4: 128}.get(width, 0)


def span(e, level):
    """The pixels of pillar e in the line `level` above the horizon, or None."""
    hw, left, width, half, extra, base, step = e
    if level > half + extra:
        return None
    cut = (width & 255) * inset(extra, level - half) >> 8 if level > half else 0
    a, b = max(0, left + cut), min(WIDTH - 1, left + width - 1 - cut)
    return (a, b) if a <= b else None


def patterns(dl):
    """(pattern of every level 1..72 above the horizon, how many different ones)."""
    rows, kinds = {}, 1
    for level in range(HALF, 0, -1):
        row = [x & 3 for x in range(WIDTH)]
        for e in dl:
            s = span(e, level)
            for x in range(s[0], s[1] + 1) if s else ():
                row[x] = material(e[5] >> 3, min(SHADES - 1, (x - e[1]) * e[6] + first_shade(e[2]) >> 8)) + (x - e[1] & 3)
        rows[level] = row
        kinds += any(level <= min(HALF, e[3] + e[4]) and level >= e[3] for e in dl)
    return rows, kinds


# ------------------------------------------------------------ objects: shots, enemies, explosions
POOL = MAXP + 22                          # pages for patterns: those the pillars leave are for lines with objects
COLS = 31                                 # an image: 32 or 16 rows of 31 colour numbers and a 0; 0 = nothing there
SHOT, FOESHOT, SAUCER, DRONE, BURST, SMOKE, GATE, BALL, PRIZE, GATE2 = range(10)
# half the width of a pillar at the same place (at most 192 eighths of a pixel) * these / 256, + a constant:
# width, height, how far the middle is below the horizon; then the image's rows
SIZES = [(16, 1, 32, 2, 64, 16), (16, 1, 32, 2, 8, 16), (84, 0, 64, 0, -20, 32), (40, 1, 50, 1, -10, 16),
         (64, 0, 0, 0, -20, 32), (64, 0, 0, 0, -20, 32), (56, 0, 84, 0, 0, 16), (44, 1, 84, 2, 0, 32), (26, 1, 48, 1, 0, 16)]
PRIZES = [(0x30, 0x50, 0xff), (0xe8, 0x50, 0xf0), (0x28, 0xe0, 0x58)]     # colour 10: a shield, points, rapid fire
OLDPRIZES = [6, 4, 13]                    # ... in the normal palette
MAXW, MAXH, MAXBURST = 63, 63, 38


def make_images():
    rnd = random.Random(64)
    res = []

    def image(f, rows):
        res.append([[f((x + .5) / COLS * 2 - 1, (y + .5) / rows * 2 - 1) for x in range(COLS)] + [None] for y in range(rows)])

    def shot(x, y):
        r = math.hypot(x, y)
        return None if r > 1 else WHITE if r < .55 else YELLOW

    def foeshot(x, y):
        r = math.hypot(x, y)
        return None if r > 1 else YELLOW if r < .5 else RED

    def saucer(x, y):                      # a flat hull with lamps, a cabin on it, a keel below
        if abs(y - .22) < .13 and abs((abs(x) * 5 + .5) % 1 - .5) < .22 and abs(x) < .95 and int(abs(x) * 5 + .5) & 1:
            return YELLOW
        hull = x * x + ((y - .2) / .38) ** 2
        if hull <= 1:
            if abs(y - .22) < .15:
                return 11
            light = .55 * x - .9 * (y - .2) / .38 + .1 * math.sqrt(1 - hull)
            return 11 + max(0, min(4, int(2.2 + 2.2 * light)))
        cabin = (x / .5) ** 2 + ((y + .12) / .86) ** 2
        if cabin <= 1 and y < .2:
            if math.hypot((x - .16) / .6, y + .6) < .2:
                return WHITE
            return 12 + max(0, min(3, int(1.6 + 2.4 * x - 1.2 * (y + .35))))
        if abs(x) < .32 - .6 * (y - .5) and .5 <= y < .95:
            return 11 if x < .1 else 12
        return None

    def drone(x, y):                       # a spiked red ball with an eye
        r = math.hypot(x, y)
        if r < .3:
            return WHITE if math.hypot(x - .1, y + .1) < .14 else 0
        if r < .68:
            return RED if x * .6 - y > -.35 else 11
        if min(abs(x), abs(y)) < .13 and r <= 1 or abs(abs(x) - abs(y)) < .16 and r < .92:
            return YELLOW
        return None
    image(shot, 16)
    image(foeshot, 16)
    image(saucer, 32)
    image(drone, 16)
    spikes = [rnd.uniform(.55, 1) if i & 1 else rnd.uniform(.3, .5) for i in range(22)]

    def burst(x, y):
        a = (math.atan2(y, x) / (2 * math.pi) % 1) * len(spikes)
        i = int(a)
        edge = spikes[i] + (spikes[(i + 1) % len(spikes)] - spikes[i]) * (a - i)
        r = math.hypot(x, y) / edge
        return None if r > 1 else WHITE if r < .5 else YELLOW if r < .8 else RED
    image(burst, 32)
    bits = [(rnd.uniform(0, 2 * math.pi), rnd.uniform(.35, .9), rnd.uniform(.06, .17), rnd.choice((YELLOW, RED, WHITE, 12, 13, 14)))
            for _ in range(34)]

    def smoke(x, y):
        for a, r, size, colour in bits:
            if abs(x - r * math.cos(a)) + abs(y - r * math.sin(a)) < size:
                return colour
        return None
    image(smoke, 32)
    sparks = [(rnd.uniform(0, 2 * math.pi), rnd.uniform(.05, .6)) for _ in range(26)]

    def gate():                            # a ring of light round a dark hole with sparks
        def f(x, y):
            r = math.hypot(x, y)
            if r > 1:
                return None
            if r > .9:
                return RED
            if r > .68:
                return (YELLOW, WHITE)[int(math.atan2(y, x) / math.pi * 8 + 8) & 1]
            return WHITE if any(math.hypot(x - q * math.cos(a), y - q * math.sin(a)) < .05 for a, q in sparks[::2]) else 0
        return f

    def ball(x, y):
        r = math.hypot(x, y)
        if r > 1:
            return None
        if math.hypot(x - .34, (y + .42) * 1.2) < .17:
            return WHITE
        light = .5 * x - .6 * y + .62 * math.sqrt(1 - r * r)
        return 11 + max(0, min(4, int(2.4 + 2.7 * light)))
    image(gate(), 16)
    image(ball, 32)

    def prize(x, y):                       # shining from the upper right, dark at the lower left
        r = math.hypot(x, y)
        if r > 1:
            return None
        if math.hypot(x - .3, (y + .36) * 1.1) < .27:
            return WHITE
        return 0 if math.hypot(x - .2, y + .2) > .98 else 10
    image(prize, 16)
    other = {WHITE: YELLOW, YELLOW: WHITE}  # the gate's second image
    res.append([[other.get(c, c) for c in row] for row in res[GATE]])
    return [[[DIRECT + c if c is not None else 0 for c in row] for row in im] for im in res]


def place(state, obj):
    """Where an object is on the screen: (hw, left, width, top line, height, kind) or None. obj = (kind, age of an
    explosion, X, Z), X and Z 16 bit."""
    kind, age, x, z = obj
    rx, rz = (((a >> 8) - b + 128 & 255) - 128 for a, b in ((x, state[0]), (z, state[3])))
    if max(abs(rx), abs(rz)) > RADIUS:
        return None
    wd, wl = v.player_terms(state[1], state[2], state[4], state[5], state[6])
    pd, pl = v.pillar_terms(rx, rz, x & 255, z & 255, state[6])
    q = middle(pd - wd, pl - wl, state[7])
    if q is None:
        return None
    c8, hw, d = q
    h8 = min(hw, 192)
    wm, wa, hm, ha, om, _ = SIZES[kind]
    w, h, off = (h8 * wm >> 8) + wa, min(MAXH, (h8 * hm >> 8) + ha), h8 * (52 if kind == BALL else abs(om)) >> 8
    if kind in (BURST, SMOKE):
        w = min(MAXBURST, h8 * (wm + 4 * age) >> 8)
        h = w + (w >> 2)
    if d >= FAR - RISE:                    # it comes out of the mist too
        h, off = h * (FAR - d) + 15 >> 4, off * (FAR - d) >> 4
    if kind == BALL:                       # on the player's level, above, below
        om = (0, -1, 1)[age]
        off = off if age else 0
    if kind == GATE and age:
        kind = GATE2
    w, h = max(w, 1), max(h, 1)
    left = (c8 >> 3) - (w >> 1)
    if left >= WIDTH or left + w <= 0:
        return None
    return hw, left, w, HALF - (h >> 1) + (off if om >= 0 else -off), h, kind


def put_objects(state, dl, kinds, lines, objects, text="", title=False, space=False):
    """Draw text and objects into the lines, the farthest first, as the C64 does it: where a nearer pillar is in the
    column nothing is drawn; a plain line needs a page of its own (if there are none left, it stays as it is)."""
    owner = [None] * WIDTH
    for e in dl:
        s = span(e, 1)
        for x in range(s[0], s[1] + 1) if s else ():
            owner[x] = e[0]
    ours = set(range(HALF - MIST - HILLS, HALF - MIST)) | set(SKYLINES)
    free = POOL - kinds - (4 if space else 0)

    def claim(y):
        nonlocal free
        if y not in ours:
            if not free:
                return False
            free -= 1
            ours.add(y)
            lines[y] = lines[y][:]
        return True
    top = TITLETOP if title else TEXTY
    for r in range(16 if text else 0):
        if claim(top + r):
            for row, x0, colour in ((r - 2, text_x(text) + 1, 0), (r, text_x(text), WHITE)):     # its shadow first
                for i, ch in enumerate(text if 0 <= row < 14 else ""):
                    for b in range(4):
                        if FONT[ch][row >> 1] & 8 >> b:
                            lines[top + r][x0 + 5 * i + b] = DIRECT + colour
    for r in range(30 if title else 0):
        if claim(LOGOY + r):
            for row, x0, colour in ((r - 2, LOGOX + 1, 0), (r, LOGOX, None)):
                if 0 <= row < 28:
                    for i, dot in enumerate(LOGO[row >> 2]):
                        if dot:
                            lines[LOGOY + r][x0 + 2 * i] = lines[LOGOY + r][x0 + 2 * i + 1] = DIRECT + (LOGOCOL[row >> 2] if colour is None else colour)
    placed = sorted(((q[0], i, q) for i, q in enumerate(place(state, o) if o else None for o in objects) if q), key=lambda t: t[:2])
    for hw, _, (_, left, w, top, h, kind) in placed:
        x0, x1 = max(0, left), min(WIDTH, left + w)
        step, ystep = COLS * 256 // w, 32 * 256 // h
        if len(IMAGES[kind]) == 16:
            ystep >>= 1
        cols = [COLS if owner[x] is not None and owner[x] >= hw else ((step >> 1) + step * (x - left)) >> 8 for x in range(x0, x1)]
        if all(c == COLS for c in cols):
            continue
        for y in range(top, min(LINES, top + h)):
            texels = IMAGES[kind][((ystep >> 1) + ystep * (y - top)) >> 8]
            if claim(y):
                for x, c in zip(range(x0, x1), cols):
                    if texels[c]:
                        lines[y][x] = texels[c]


# ------------------------------------------------------------ text and the panel
TEXTY = 24                                # first line of a message in the view: letters of 4 x 7, lines twice


TITLETOP, LOGOY, LOGOX = 4, 22, 18         # the title: a message above, big letters of squares 2 pixels x 4 lines
LOGOCOL = WHITE, WHITE, WHITE, YELLOW, YELLOW, RED, RED


def make_logo():
    """7 rows of 64 squares, 1 = in a letter."""
    art = dict(E="###### ##.... ##.... #####. ##.... ##.... ######", N="##..## ###.## ###### ##.### ##..## ##..## ##..##",
               C=".####. ##..## ##.... ##.... ##.... ##..## .####.", O=".####. ##..## ##..## ##..## ##..## ##..## .####.",
               U="##..## ##..## ##..## ##..## ##..## ##..## .####.", T="###### ..##.. ..##.. ..##.. ..##.. ..##.. ..##..",
               R="#####. ##..## ##..## #####. ##.##. ##..## ##..##")
    rows = [".".join(art[c].split()[r] for c in "ENCOUNTER").ljust(64, ".") for r in range(7)]
    return [[int(c == "#") for c in r] for r in rows]


def make_font():
    """Letters of 4 x 7 (a pixel is twice as wide as high): {character: 7 rows of 4 bits}."""
    art = """
    0 .##. #..# #..# #..# #..# #..# .##.|1 ..#. .##. ..#. ..#. ..#. ..#. .###|2 .##. #..# ...# ..#. .#.. #... ####
    3 ###. ...# ...# .##. ...# ...# ###.|4 #..# #..# #..# #### ...# ...# ...#|5 #### #... ###. ...# ...# #..# .##.
    6 .##. #... #... ###. #..# #..# .##.|7 #### ...# ...# ..#. .#.. .#.. .#..|8 .##. #..# #..# .##. #..# #..# .##.
    9 .##. #..# #..# .### ...# ...# .##.|A .##. #..# #..# #### #..# #..# #..#|B ###. #..# #..# ###. #..# #..# ###.
    C .##. #..# #... #... #... #..# .##.|D ###. #..# #..# #..# #..# #..# ###.|E #### #... #... ###. #... #... ####
    F #### #... #... ###. #... #... #...|G .##. #..# #... #.## #..# #..# .###|H #..# #..# #..# #### #..# #..# #..#
    I ###. .#.. .#.. .#.. .#.. .#.. ###.|J ..## ...# ...# ...# ...# #..# .##.|K #..# #.#. ##.. ##.. #.#. #..# #..#
    L #... #... #... #... #... #... ####|M #..# #### #### #..# #..# #..# #..#|N #..# ##.# ##.# #.## #.## #..# #..#
    O .##. #..# #..# #..# #..# #..# .##.|P ###. #..# #..# ###. #... #... #...|Q .##. #..# #..# #..# #.## #..# .###
    R ###. #..# #..# ###. #.#. #..# #..#|S .### #... #... .##. ...# ...# ###.|T ###. .#.. .#.. .#.. .#.. .#.. .#..
    U #..# #..# #..# #..# #..# #..# .##.|V #..# #..# #..# #..# #..# #.#. .#..|W #..# #..# #..# #..# #### #### #..#
    X #..# #..# .##. .##. .##. #..# #..#|Y #..# #..# #..# .### ...# ...# .##.|Z #### ...# ..#. ..#. .#.. #... ####"""
    res = {" ": [0] * 7}
    for g in art.replace("\n", "|").split("|"):
        g = g.split()
        if g:
            res[g[0]] = [int("".join("1" if c == "#" else "0" for c in r), 2) for r in g[1:]]
            assert len(res[g[0]]) == 7
    return res


CHARS = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ "


def text_x(text):
    return 80 - (5 * len(text) >> 1)


# the rows of text below the view are ordinary characters, 8 x 8: 0-9, A-Z, space, then these
PIPS = """
........ .####### .####### .####### .####### ..#####. ...###.. ........
........ ........ ...##... ..####.. .######. ######## ..#..#.. ........"""
RADARW, RADARX, RADARY = 10, 38, 11       # characters across (3 rows); half its width and height


def radar_half(dy):
    """Pixels of the radar left and right of its middle in row dy."""
    return int(RADARX * math.sqrt(max(0, 1 - (dy / (RADARY + .5)) ** 2)) + .5)


def make_hud():
    """The characters, then three sprites for points on the radar: saucer, drone, shot."""
    data = b"".join(bytes(sum(3 << 2 * b for b in range(4) if row >> b & 1) & 254 for row in FONT[c] + [0]) for c in CHARS)
    for rows in PIPS.split("\n")[1:]:
        data += bytes(int("".join("1" if c == "#" else "0" for c in r), 2) for r in rows.split())
    w, h = RADARW * 8, 24
    dots = [[0] * w for _ in range(h)]
    for y in range(h):
        for x in range(w):
            dx, dy = x - w / 2 + .5, y - h / 2 + .5
            r = math.hypot(dx / (RADARX + 1), dy / (RADARY + .6))
            edge = any(math.hypot((dx + a) / (RADARX + 1), (dy + b) / (RADARY + .6)) > 1 for a, b in ((1, 0), (-1, 0), (0, 1), (0, -1)))
            half = .5 - .035 < r < .5 + .035 and x & 1
            ahead = dy < 0 and abs(abs(dx) + dy * 2.4) < 1 and not y & 1     # what the view shows
            dots[y][x] = int(r <= 1 and edge or half or ahead and r < 1 or abs(dx) < 1 and abs(dy) < 1)
    for row in range(3):
        for c in range(RADARW):
            data += bytes(int("".join(map(str, dots[8 * row + y][8 * c:8 * c + 8])), 2) for y in range(8))
    for art in (".##. #### #### .##.", "#..# .##. .##. #..#", "##.. ##.."):
        rows = [int(r.replace("#", "1").replace(".", "0"), 2) << 4 for r in art.split()]
        data += bytes(b for r in rows for b in (r, 0, 0)).ljust(64, b"\0")
    return data


def picture(state, tab, drift=0, objects=(), text="", title=False, space=False):
    """The colour of every pixel; tab = table(mood); objects: see place; text: a message
    in the view; title: the big letters too; space: between two waves."""
    dl = [] if space else draw_list(state)
    rows, kinds = patterns(dl)
    lines = [rows[HALF - y if y < HALF else y - HALF + 1] for y in range(LINES)]
    view = TURN * state[6] + state[7] * TURN // 256
    for h in range(1, HILLS + 1):
        row = lines[HALF - MIST - h][:]
        for x in range(WIDTH):
            v = SKY[0][(view + x) % RING]
            if row[x] < 4 and (v & 127) >= h and not space:
                row[x] = HILL + (1 if v & 128 else 0)
        lines[HALF - MIST - h] = row
    for y, things in zip(SKYLINES, SKY[1]):
        row = lines[y][:]
        for x0, width, colour, drifts in things:
            for x in range(x0, x0 + width):
                x = (x - view + drift * drifts) % RING
                if x < WIDTH and row[x] < 4:
                    row[x] = colour
        lines[y] = row
    put_objects(state, dl, kinds, lines, objects, text, title, space)
    return [[tab[y * 128 + c] for c in lines[y]] for y in range(LINES)]


SKY = make_sky()
FONT = make_font()
LOGO = make_logo()
IMAGES = make_images()


def png(path, rows, sx=4, sy=2):
    """rows of colour numbers (normal palette) or RGB."""
    raw = b""
    for r in rows:
        raw += (b"\0" + b"".join(bytes(RGB[c] if isinstance(c, int) else c) * sx for c in r)) * sy

    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    size = struct.pack(">IIBBBBB", len(rows[0]) * sx, len(rows) * sy, 8, 2, 0, 0, 0)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", size) + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


def main(argv):
    for m in OWN + MOODS:                  # no pillar looks transparent
        for pair, share in materials(m):
            used = {pair & 15} | ({pair >> 4} if share else set())
            assert not used & behind(m), m["name"] + ": a pillar has a colour of what is behind it"
            assert all(distance(rgb_of(m)[c], rgb_of(m)[b]) > 900 for c in used for b in behind(m)), m["name"] + ": nearly"
            assert distance(rgb_of(m)[pair & 15], rgb_of(m)[pair >> 4]) < CLOSE
    assert len(SKYWARD) == HALF - MIST and max(material(n, i) for n in range(FINE) for i in range(SHADES)) < HILL
    things, at = bytearray(), []           # per line: count, then x (2), width, colour number, drifts
    for row in SKY[1]:
        at.append(3 * len(SKYLINES) + len(things))
        things.append(len(row))
        for x, width, colour, drifts in row:
            things += bytes((x & 255, x >> 8, width, colour, drifts))
    hills = bytes(SKY[0] + SKY[0][:WIDTH])
    with open(os.path.join(HERE, "scene_sky.bin"), "wb") as f:
        f.write(hills + record(SPACE) + bytes(32) + bytes(a & 255 for a in at) + bytes(a >> 8 for a in at) + bytes(SKYLINES) + things)
    with open(os.path.join(HERE, "scene_day.bin"), "wb") as f:
        f.write(b"".join(map(record, OWN)))
    with open(os.path.join(HERE, "scene_old.bin"), "wb") as f:
        f.write(b"".join(map(record, looks(False))))
    with open(os.path.join(HERE, "scene_pal.bin"), "wb") as f:
        f.write(bytes(x for m in looks() for c in m["rgb"] for x in c))
    words = [v.RCP, [v.rq(i) for i in range(256)], [v.rd(v.s8(i)) for i in range(256)]]
    maths = b"".join(bytes(w & 255 for w in t) + bytes(w >> 8 for w in t) for t in words)
    maths += bytes(map(step_of, range(512))) + bytes(8 * fog_of(d) for d in range(256))
    maths += bytes(map(limit, range(128))) + bytes(map(extra_of, range(144)))
    maths += bytes(inset(e, k) for e in range(16) for k in range(16))
    maths += bytes(first_shade(w) & 255 for w in range(5)) + bytes(first_shade(w) >> 8 for w in range(5))
    assert max(map(extra_of, range(144))) < 16
    with open(os.path.join(HERE, "scene_math.bin"), "wb") as f:
        f.write(maths)
    put = {}
    put["scene_img.bin"] = bytes(c for im in (SHOT, FOESHOT, SAUCER, BURST, SMOKE, DRONE) for row in IMAGES[im] for c in row)
    steps = [COLS * 256 // max(n, 1) for n in range(64)], [32 * 256 // max(n, 1) for n in range(64)]
    put["scene_obj.bin"] = bytes(n >> k & 255 for t in steps for k in (0, 8) for n in t)
    put["scene_rows.bin"] = bytes(4 * kind(y) + (y & 3) for y in range(LINES))
    put["scene_font.bin"] = bytes(FONT[c][r] for r in range(7) for c in CHARS)
    put["scene_hud.bin"] = make_hud()
    put["scene_mat.bin"] = bytes(material(n, i) if i < SHADES else 0 for n in range(FINE) for i in range(8))
    put["scene_gate.bin"] = bytes(c for row in IMAGES[GATE] for c in row)
    runs = []                              # the sphere: runs of at most 32 pixels
    for c in (c for row in IMAGES[BALL] for c in row):
        k = (0, *range(DIRECT + 11, DIRECT + 16), DIRECT + WHITE).index(c)
        if runs and runs[-1][0] == k and runs[-1][1] < 32:
            runs[-1][1] += 1
        else:
            runs.append([k, 1])
    few = []                               # the ball to collect: the same with at most 64
    for c in (c for row in IMAGES[PRIZE] for c in row):
        k = (0, DIRECT, DIRECT + 10, DIRECT + WHITE).index(c)
        if few and few[-1][0] == k and few[-1][1] < 64:
            few[-1][1] += 1
        else:
            few.append([k, 1])
    put["scene_prize.bin"] = bytes(k << 6 | n - 1 for k, n in few)
    put["scene_ball.bin"] = bytes(k << 5 | n - 1 for k, n in runs)
    put["scene_logo.bin"] = bytes(int("".join(map(str, r[i:i + 8])), 2) for r in LOGO for i in range(0, 64, 8)) + bytes(DIRECT + c for c in LOGOCOL)
    put["scene_rim.bin"] = bytes(radar_half(dy + 1) - 2 for dy in range(RADARY - 1))
    put["scene_atan.bin"] = bytes(int(math.atan(t / 64) * 128 / math.pi + .5) for t in range(65))
    for name, data in put.items():
        with open(os.path.join(HERE, name), "wb") as f:
            f.write(data)
    print("sky things", 3 * len(SKYLINES) + len(things), "widest", max(t[1] for r in SKY[1] for t in r), "maths", len(maths))
    if argv[:1] == ["--preview"]:
        for k, m in enumerate(OWN):
            rows = picture(START, table(k)) + [[0] * WIDTH] * 4 + picture(START[:6] + (64, 0), table(k))
            png(os.path.join(argv[1], "scene_%s.png" % m["name"]), [[m["rgb"][c] for c in r] for r in rows])


if __name__ == "__main__":
    main(sys.argv[1:])
