"""Data of the 64 MHz test scene (mega/scene.asm) and a preview of its pictures.

Usage: python -I mega/gen_scene.py [--preview DIR]

Writes scene_day.bin (the colours of the moods, one for each kind of level), scene_sky.bin (hills, clouds, sun, stars) and
scene_list.bin (the draw lists of 256 headings at one spot, made with tools/view_ref.py, the reference of
the normal game) beside this file.

The display shows 160 x 144 pixels, every one in any of the 16 colours. A picture is not stored:
  * a "pattern" is one line of 160 colour numbers (0..127); all plain lines between two pillar tops are the
    same, so a picture has one pattern per pillar and an empty one, and one for each of the 34 lines
    that show something in the sky;
  * every screen line has its own table of 128 colours.
Colour number = 4 * material + dot class (0..3). Materials: 0 sky / ground, 1.. pillars (1 + fog * SHADES +
shade), then hills (lit, dark), clouds (top, bottom), sun / moon, stars.
Everything but the pillars has plain colours. A mood gives the pillar materials two colours and the share of
the second in 1/16 (4 x 4 ordered dither); the C64 makes the line tables from that. The dots of a pillar
stick to it.
A pillar must look solid: it never has a colour of the sky, ground or hills, and its dots mix only colours
that are close to each other (checked in main).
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
POS = (0xf7, 0xec, 0x89, 0x94)            # the spot: X high, X low, Z high, Z low
FOG_FROM, FOG_TO = 18.0, 125.0            # depth (16 units) of the first and the full fog
MAXN = 16
TURN, RING = 4, 1024                      # the pillars move 3.5 (middle) to 4.2 pixels a heading
# the Ultimate's default colours
PAL = [0x000000, 0xf7f7f7, 0x8d2f34, 0x6ad4cd, 0x9835a4, 0x4cb442, 0x2c29b1, 0xefef5d,
       0x984e20, 0x5b3800, 0xd1676d, 0x4a4a4a, 0x7b7b7b, 0x9fef93, 0x6d6aef, 0xb2b2b2]
RGB = [((c >> 16) & 255, (c >> 8) & 255, c & 255) for c in PAL]
BAYER = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]

# Four moods in palette numbers: sky, ground, hills (lit, dark), clouds (top, bottom), sun or moon, stars
# (0: none); a pillar's dark and light side in RGB and the colours it is made of.
MOODS = [
    dict(name="day", sky=14, ground=5, hills=(8, 9), clouds=(1, 15), sun=7, stars=0,
         pillar=(0x080808, 0xe0e0e0), use=[0, 11, 12, 15, 1]),
    dict(name="sunset", sky=10, ground=9, hills=(4, 6), clouds=(8, 2), sun=7, stars=0,
         pillar=(0x100000, 0xe8c080), use=[0, 2, 8, 7]),
    dict(name="night", sky=6, ground=0, hills=(0, 0), clouds=(14, 4), sun=1, stars=1,
         pillar=(0x404040, 0xc0c0c0), use=[11, 12, 15]),
    dict(name="dawn", sky=3, ground=13, hills=(14, 6), clouds=(1, 10), sun=7, stars=0,
         pillar=(0x101010, 0xf0e8e0), use=[0, 11, 12, 15, 1]),
]
CLOSE = 50000                             # the largest colour distance of two colours dotted on a pillar
HILL, CLOUD, SUN, STAR = (4 * (1 + FOGS * SHADES + i) for i in (0, 2, 4, 5))
FOG_MAX = .5                              # how much of the mean of sky and ground the farthest pillar takes

# the lines of the sky that have a pattern of their own
HILLS = 12                                # highest hill, lines 60..71
BAND = 16                                 # clouds and sun, from line 10
BANDTOP = 10
STARLINES = (3, 6, 31, 37, 43, 49)        # more lines with stars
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


def distance(a, b):
    return sum(k * (x - y) ** 2 for k, x, y in zip((2, 4, 3), RGB[a], RGB[b]))


def candidates():
    """(seen colour, penalty, pair, share): dots average in linear light; rough pairs cost."""
    order = sorted(range(16), key=lambda c: sum(k * x for k, x in zip((.3, .59, .11), RGB[c])))
    res = [(tuple(map(float, RGB[c])), 0.0, c * 17, 0) for c in order]
    for i, a in enumerate(order):
        for b in order[i + 1:]:
            gap = distance(a, b)
            for n in range(1, 16):
                seen = tuple(255 * c ** (1 / 2.2) for c in mix(linear(RGB[a]), linear(RGB[b]), n / 16))
                res.append((seen, gap * ROUGH * (.5 + 2 * (n / 16) * (1 - n / 16)), a + 16 * b, n))
    return res


ROUGH = .08                              # how much a pair of unlike colours costs
CAND = candidates()
_best = {}


def best(rgb, use):
    """(pair, share) that looks most like rgb, made of the palette numbers in use."""
    key = (tuple(int(c + .5) for c in rgb), use)
    if use not in _best:
        _best[use] = [c for c in CAND if c[2] & 15 in use and c[2] >> 4 in use and distance(c[2] & 15, c[2] >> 4) < CLOSE]
    if key not in _best:
        r, g, b = key[0]
        _best[key] = min((2 * (s[0] - r) ** 2 + 4 * (s[1] - g) ** 2 + 3 * (s[2] - b) ** 2 + p, pair, n)
                         for s, p, pair, n in _best[use])[1:]
    return _best[key]


def behind(m):
    """The colours of sky, ground and hills."""
    return {m["sky"], m["ground"]} | set(m["hills"])


def materials(m):
    """[(pair, share)] of the pillars in mood m."""
    back = mix(RGB[m["sky"]], RGB[m["ground"]], .5)
    dark, light = map(unpack, m["pillar"])
    use = frozenset(m["use"]) - behind(m)
    return [best(mix(mix(dark, light, s / (SHADES - 1)), back, f / (FOGS - 1) * FOG_MAX), use)
            for f in range(FOGS) for s in range(SHADES)]


def record(m):
    """Mood m for the C64, 64 bytes: pairs, shares, hills, clouds, sun, stars, sky, ground."""
    mats = materials(m)
    return bytes([p for p, _ in mats] + [n for _, n in mats] + list(m["hills"] + m["clouds"])
                 + [m["sun"], m["stars"], m["sky"], m["ground"]]).ljust(64, b"\0")


def table(k):
    """The 128 colours of every line in mood number k, as the C64 makes them (low nibbles count)."""
    m, t = MOODS[k], bytearray()
    mats = materials(m)
    for y in range(LINES):
        back = m["sky"] if y < HALF else m["ground"]
        t += bytes([back] * 4)
        for pair, share in mats:
            t += bytes((pair >> 4 if share > BAYER[y & 3][x] else pair & 15) for x in range(4))
        for c in m["hills"] + m["clouds"] + (m["sun"], m["stars"] or back):
            t += bytes([c] * 4)
    return bytes(t)


def draw_list(heading):
    """[(left, right, half, colour number of the darkest shade + first dot class, step, start)], far to near."""
    pxh, pxl, pzh, pzl = POS
    R, res = 7, []
    for rz in range(2 * R + 1):
        w = v.WIN_W[R][abs(rz - R)]
        for rx in range(R - w, R + w + 1):
            p = v.pillar_at((pxh - R + rx) & 255, (pzh - R + rz) & 255)
            if p is None:
                continue
            q = v.project(rx - R, rz - R, p[0], p[1], pxl, 0, pzl, 0, heading, 0)
            if q is None or q[1] < 0 or q[0] > WIDTH - 1:
                continue
            left, right, half, d = q[:4]
            fog = min(FOGS - 1, max(0, int((d - FOG_FROM) / (FOG_TO - FOG_FROM) * FOGS)))
            step = min(255, SHADES * 256 // (right - left + 1))
            start = max(0, -left) * step
            res.append((d, max(left, 0), min(right, WIDTH - 1), half, 4 * (1 + fog * SHADES) + (max(0, -left) & 3), step, start))
    res.sort(key=lambda e: -e[0])
    return [e[1:] for e in res[-MAXN:]]


def patterns(dl):
    """As the C64 does it: (patterns, pattern number of every line)."""
    pats = []
    for j in range(len(dl)):
        row = [x & 3 for x in range(WIDTH)]
        for left, right, half, base, step, start in dl:
            if half < dl[j][2]:
                continue
            acc = start
            for x in range(left, right + 1):
                row[x] = (base & 252) + 4 * min(SHADES - 1, acc >> 8) + (x - left + base & 3)
                acc += step
        pats.append(row)
    pats.append([x & 3 for x in range(WIDTH)])
    lev = {e[2]: j for j, e in enumerate(dl)}
    number, cur = [0] * LINES, len(dl)
    for k in range(HALF, 0, -1):
        cur = lev.get(k, cur)
        number[HALF - k] = number[HALF - 1 + k] = cur
    return pats, number


def picture(dl, tab, heading=0, drift=0):
    """The colour of every pixel; tab = table(mood)."""
    pats, number = patterns(dl)
    lines = [pats[n] for n in number]
    view = TURN * heading
    for h in range(1, HILLS + 1):
        row = lines[HALF - h][:]
        for x in range(WIDTH):
            v = SKY[0][(view + x) % RING]
            if row[x] < 4 and (v & 127) >= h:
                row[x] = HILL + (4 if v & 128 else 0)
        lines[HALF - h] = row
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
    raw = b""
    for r in rows:
        raw += (b"\0" + b"".join(bytes(RGB[c]) * sx for c in r)) * sy

    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    size = struct.pack(">IIBBBBB", len(rows[0]) * sx, len(rows) * sy, 8, 2, 0, 0, 0)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", size) + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


def main(argv):
    for m in MOODS:                        # no pillar looks transparent
        for pair, share in materials(m):
            used = {pair & 15} | ({pair >> 4} if share else set())
            assert not used & behind(m), m["name"] + ": a pillar has a colour of what is behind it"
            assert distance(pair & 15, pair >> 4) < CLOSE
    lists = [draw_list(h) for h in range(256)]
    blob, ptr = bytearray(), []
    for dl in lists:                       # count, then 7 bytes a pillar
        ptr.append(512 + len(blob))
        blob.append(len(dl))
        for left, right, half, base, step, start in dl:
            blob += bytes((left, right, half, base, step, start & 255, start >> 8))
    head = bytes(p & 255 for p in ptr) + bytes(p >> 8 for p in ptr)
    day = b"".join(map(record, MOODS))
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
        f.write(day)
    with open(os.path.join(HERE, "scene_list.bin"), "wb") as f:
        f.write(head + blob)
    inside = [e[1] - e[0] + 1 for dl in lists for e in dl if e[0] > 0 and e[1] < WIDTH - 1]
    print("day", len(day), "sky things", 3 * len(SKYLINES) + len(things), "widest", max(t[1] for r in SKY[1] for t in r), "lists", len(head) + len(blob), "most pillars", max(map(len, lists)),
          "narrowest", min(inside))
    if argv[:1] == ["--preview"]:
        for k, m in enumerate(MOODS):
            png(os.path.join(argv[1], "scene_%s.png" % m["name"]),
                picture(lists[0x65], table(k), 0x65) + [[0] * WIDTH] * 4 + picture(lists[0xe8], table(k), 0xe8))


if __name__ == "__main__":
    main(sys.argv[1:])
