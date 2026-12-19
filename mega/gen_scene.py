"""Data of the 64 MHz test scene (mega/scene.asm) and a preview of its pictures.

Usage: python -I mega/gen_scene.py [--preview DIR]

Writes scene_day.bin (the colours of the moods, one for each kind of level), scene_pal.bin (the palette of
each, which the C64 sends to the Ultimate), scene_old.bin (moods in the normal colours, if that fails), scene_sky.bin (hills, clouds,
sun, stars) and scene_math.bin (tables of the projection in mega/field.asm) beside this file. The pillars
come from tools/view_ref.py, the reference of the normal game.

The display shows 160 x 144 pixels, every one in any of the 16 colours. A picture is not stored:
  * a "pattern" is one line of 160 colour numbers (0..127); plain lines are the same until a pillar gets wider
    or a new one begins, so a picture has some 20 of them, and one for each of the 34 lines that show
    something in the sky;
  * every screen line has its own table of 128 colours.
Colour number = 4 * material + dot class (0..3). Materials: 0 sky / ground, 1.. pillars (1 + fog * SHADES +
shade), then hills (lit, dark), clouds (top, bottom), sun / moon, stars.
Everything but the pillars has plain colours. A mood gives the pillar materials two colours and the share of
the second in 1/16 (4 x 4 ordered dither); the C64 makes the line tables from that. The dots of a pillar
stick to it.
Mist lies on the horizon, in plain lines, thinner and thinner on the ground; the hills rise behind it, and
pillars fade to nearly its colour. In the last cell before they end they are lower and lower, so that a new one
rises out of the mist. A pillar must look solid: it never has a colour of the sky, ground, mist or hills, and its
dots mix only colours that are close to each other (checked in main).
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

LINES, HALF, WIDTH = 144, 72, 160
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

# Four moods with a palette of their own. Every one uses the numbers the same way: 0 black (the border),
# clouds, sky (middle), sun / moon, sky (top, low), mist, haze, ground, hills (lit, dark), a pillar's 5 shades.
OWN = [
    dict(name="day", stars=0, clouds=(1, 6), colours="000000 ffffff 6a9ae0 ffe66e 4a80d4 8cb6ec cfe2f0 a6cf98 5fa64c 7d92b4 5f769c"
                                      " 35323f 5f5d6c 8c8c9a b5bac6 efe8da"),
    dict(name="sunset", stars=0, clouds=(1, 9), colours="000000 ffcf98 a8566e fff0a8 84487c cc6660 f4b078 a4644e 54382e 8c4a70 643862"
                                         " 2c1a26 66303e 96524a cc8058 ffdca8"),
    dict(name="night", stars=3, clouds=(1, 7), colours="000000 46548a 121a42 f6f2dc 0a1030 1a2454 3c4c82 1e2a50 101828 161f42 0a0f24"
                                        " 34344a 585a70 7c8096 a6acc2 dce0ec"),
    dict(name="dawn", stars=0, clouds=(1, 5), colours="000000 fff4ec acb0bc fff0a0 6ca4c8 eebcae f4d6c8 b8c8a4 7ea482 b088ac 846c9c"
                                       " 3a3a4e 64687c 9298a4 c4c2c4 fffaf0"),
]
for _m in OWN:
    _m.update(rgb=[tuple(bytes.fromhex(c)) for c in _m["colours"].split()], middle=2, sun=3, sky=4, low=5, veil=6, mist=6,
              haze=7, ground=8, hills=(9, 10), use=[11, 12, 13, 14, 15])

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
CLOSE = 50000                             # the largest colour distance of two colours dotted on a pillar
FINE = (FOGS - 1) * SHADES + 1            # steps of the fog: one shade after the other changes
HILL, CLOUD, SUN, STAR = (4 * (1 + FOGS * SHADES + i) for i in (0, 2, 4, 5))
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
                    rows[r].append((start % RING, q - start, CLOUD + (4 if r > low - 3 else 0), 1))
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


def kind(y):
    """What is behind everything in line y: 0 sky, 1 ground, 2 mist, 3 haze, 4 low sky, 5 mist in it, 6 its middle."""
    if y < HALF:
        return 2 if y >= HALF - MIST else {"T": 0, "L": 4, "V": 5, "S": 6}[SKYWARD[y]]
    return {"G": 1, "M": 2, "H": 3}[THIN[y - HALF]] if y - HALF < len(THIN) else 1


def table(k, own=True):
    """The 128 colours of every line in mood number k, as the C64 makes them (low nibbles count)."""
    t, r = bytearray(), record((OWN if own else MOODS)[k])
    mats = FOGS * SHADES
    for y in range(LINES):
        back = r[2 * mats + 6 + kind(y)]
        t += bytes([back] * 4)
        for pair, share in zip(r[:mats], r[mats:]):
            t += bytes((pair >> 4 if share > BAYER[y & 3][x] else pair & 15) for x in range(4))
        for c in r[2 * mats:2 * mats + 5] + bytes([r[2 * mats + 5] or back]):
            t += bytes([c] * 4)
    return bytes(t)


def fog_of(d):
    """Step of the fog, 0..FINE - 1."""
    return min(FINE - 1, max(0, int((d - FOG_FROM) / (FOG_TO - FOG_FROM) * FINE)))


def material(n, shade):
    """Colour number of a shade at step n of the fog. From one step to the next only one shade changes."""
    return 4 * (1 + (n + (0, 3, 1, 4, 2)[shade]) // SHADES * SHADES + shade)


def project(depth, lat, hf):
    """v.project_dl for up to 4096 units (there 2048): (left, width, hw, depth / 256) or None."""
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
    return (c8 - hw) >> 3, ((c8 + hw) >> 3) - ((c8 - hw) >> 3), hw, d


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


def picture(state, tab, drift=0):
    """The colour of every pixel; tab = table(mood)."""
    rows = patterns(draw_list(state))[0]
    lines = [rows[HALF - y if y < HALF else y - HALF + 1] for y in range(LINES)]
    view = TURN * state[6] + state[7] * TURN // 256
    for h in range(1, HILLS + 1):
        row = lines[HALF - MIST - h][:]
        for x in range(WIDTH):
            v = SKY[0][(view + x) % RING]
            if row[x] < 4 and (v & 127) >= h:
                row[x] = HILL + (4 if v & 128 else 0)
        lines[HALF - MIST - h] = row
    for y, things in zip(SKYLINES, SKY[1]):
        row = lines[y][:]
        for x0, width, colour, drifts in things:
            for x in range(x0, x0 + width):
                x = (x - view + drift * drifts) % RING
                if x < WIDTH and row[x] < 4:
                    row[x] = colour
        lines[y] = row
    return [[tab[y * 128 + c] for c in lines[y]] for y in range(LINES)]


SKY = make_sky()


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
        f.write(hills + bytes(96) + bytes(a & 255 for a in at) + bytes(a >> 8 for a in at) + bytes(SKYLINES) + things)
    with open(os.path.join(HERE, "scene_day.bin"), "wb") as f:
        f.write(b"".join(map(record, OWN)))
    with open(os.path.join(HERE, "scene_old.bin"), "wb") as f:
        f.write(b"".join(map(record, MOODS)))
    with open(os.path.join(HERE, "scene_pal.bin"), "wb") as f:
        f.write(bytes(x for m in OWN for c in m["rgb"] for x in c))
        f.write(bytes(material(n, i) if i < SHADES else 0 for n in range(FINE) for i in range(8)))
    words = [v.RCP, [v.rq(i) for i in range(256)], [v.rd(v.s8(i)) for i in range(256)]]
    maths = b"".join(bytes(w & 255 for w in t) + bytes(w >> 8 for w in t) for t in words)
    maths += bytes(map(step_of, range(512))) + bytes(8 * fog_of(d) for d in range(256))
    maths += bytes(map(limit, range(128))) + bytes(map(extra_of, range(144)))
    maths += bytes(inset(e, k) for e in range(16) for k in range(16))
    maths += bytes(first_shade(w) & 255 for w in range(5)) + bytes(first_shade(w) >> 8 for w in range(5))
    assert max(map(extra_of, range(144))) < 16
    with open(os.path.join(HERE, "scene_math.bin"), "wb") as f:
        f.write(maths)
    print("sky things", 3 * len(SKYLINES) + len(things), "widest", max(t[1] for r in SKY[1] for t in r), "maths", len(maths))
    if argv[:1] == ["--preview"]:
        for k, m in enumerate(OWN):
            rows = picture(START, table(k)) + [[0] * WIDTH] * 4 + picture(START[:6] + (64, 0), table(k))
            png(os.path.join(argv[1], "scene_%s.png" % m["name"]), [[m["rgb"][c] for c in r] for r in rows])


if __name__ == "__main__":
    main(sys.argv[1:])
