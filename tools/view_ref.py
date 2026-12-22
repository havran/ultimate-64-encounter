#!/usr/bin/env python3
"""Python reference of build_view (src/project.asm): prints the draw list.

Same integer maths as the 6502 code, tables read from src/*.inc.
Usage: python -I tools/view_ref.py PX_H PX_L PZ_H PZ_L HEADING [PX_F PZ_F [BUF [HEAD_F [BASE]]]]   (decimal or 0x..)
M2.4h: BASE = the base heading b of the cached terms (bv_head, zero page $d0; docs/MEMORY.md), default = HEADING.
The view is then b turned by the signed offset s = (heading - b) * 256 + HEAD_F (o = heading - b must be 0 or -1,
see rot_g()). Round 2 (draw): the bottom half is the top half's codes mirrored; the C64 now writes the
rows below the top row of plain pillars into both halves column by column, the bytes are the same as render().
M2.4g: HEAD_F (default 0) is the heading fraction ($e6): the view turns by HEAD_F/256 of a heading
step, see project_dl(). VIEWREF_OLD=1 in the environment gives the maths of M2.4f (integer heading
only, 8 bit sine in the tables): the "old" side of tools/jitter_check.py.
Output: count, then per entry (far to near) l r half color depth, in the order of
the C64 arrays DL_L/DL_R/DL_HALF/DL_COLOR/DL_DEPTH at $ba20/$ba30/$ba40/$ba50/$ba60
(count at $ba10; M2.4e: the tables moved down by $0c00, VIC data is in bank 3); then the screen reference: the 9 x 40 screen codes of the top
half (view rows 2..10), one row per line, hex.
M2.3: x in multicolour pixels (0..159), half height in pixel rows (1..72), DL_COLOR
is the shade base (1 near, 57 mid, 113 far; character code layout below).
M2.4c: the same precision, but depth and lateral are a pillar term (cell offset and the pillar
centre, cached per pillar by the 6502) minus a player term (position inside the cell and
fraction, once per pass), see pillar_terms() / player_terms(); the lateral cull is tighter.
M2.4b: depth and lateral at 1/16 world unit (S16 = units * 16, 16 bit), the player's
position fraction included; screen x, width and height from a 16 bit reciprocal of the
normalised depth (see project() below and src/project.asm). Optional 6th/7th argument:
the position fraction bytes PXF PZF (default 0); 8th: buffer 0 = VIEW_A, 1 = VIEW_B (M2.4d: the
spare codes of the combined characters differ, see render()).
"""
import os
import re
import sys

# keep in sync with src/project.asm / src/world.asm
# M2.7: the view radius is 4 cells (stock) or 7 cells (turbo); the environment variable VIEWREF_R (or the
# argument radius of build_view) chooses it, default 4. The window is the full square for 4 and the
# circle a*a + b*b < 64 for 7 (WIN_W: per row |b| the largest |a|, src/project.asm win_w): the cell part
# of depth and lateral then stays below 2048 units, so the 16 bit sums cannot wrap in the cell part.
VIEW_RADIUS = int(os.environ.get("VIEWREF_R", "4"))
WIN_W = {4: [4, 4, 4, 4, 4], 7: [7, 7, 7, 7, 6, 6, 5, 3]}
MAX_DRAW = 16
NEAR_D = 2              # M2.5: 32 units (was 5 = 80); depth 32..63.99 is normalisation n = 4
COLOR_NEAR_D, COLOR_MID_D = 25, 50
COL_NEAR, COL_MID, COL_FAR = 1, 57, 113  # shade base codes (src/project.asm, view charset)
HORIZON_ROW = 11
# Character code = shade base + RUN_OFF[a*4+b] + rows - 1, rows = filled pixel rows from
# the cell bottom (1..8), run = pixels a..b of the 4 (RUN_OFF = run index * 8, runs
# ordered (0,0) (0,1) (0,2) (0,3) (1,3) (2,3) (3,3)). Code 0 = empty.
# M2.8: only the 7 runs that touch a cell border; (1,1) (1,2) (2,2) need a pillar of 1-2 pixels, and the
# narrowest one (about 2080 units away) is 5 wide.
RUNS = [(0, 0), (0, 1), (0, 2), (0, 3), (1, 3), (2, 3), (3, 3)]
RUN_OFF = [0] * 16
for _i, (_a, _b) in enumerate(RUNS):
    RUN_OFF[_a * 4 + _b] = _i * 8
SHADE_BYTE = {COL_NEAR: 0xFF, COL_MID: 0x55, COL_FAR: 0xAA}


def charset():
    """The 169 view characters (8 bytes each) as the C64 generates them."""
    chars = [[0] * 8]
    for base in (COL_NEAR, COL_MID, COL_FAR):
        for (a, b) in RUNS:
            mask = 0
            for p in range(a, b + 1):
                mask |= 3 << (6 - 2 * p)
            for rows in range(1, 9):
                chars.append([0] * (8 - rows) + [mask & SHADE_BYTE[base]] * rows)
    return chars
START_CELL = 128
PILLAR_DENSITY = 104

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.environ.get("VIEWREF_SRC", os.path.join(root, "src"))  # tables folder (default src)


def table(fname, label, n):
    text = open(os.path.join(SRC, fname)).read()
    part = text.split("\n" + label + ":\n")[1]
    vals = [int(v, 16) for v in re.findall(r"\$([0-9a-fA-F]{2})", part)][:n]
    assert len(vals) == n
    return vals


def s8(v):
    v &= 0xFF
    return v - 256 if v >= 128 else v


H = table("hashtab.inc", "hash_src", 256)
SIN = [s8(v) for v in table("sintab.inc", "sin_src", 320)]
OLD_MODEL = os.environ.get("VIEWREF_OLD") == "1"   # M2.4f maths: no heading fraction, 8 bit tables
# M2.4g: the per-heading product tables are made from a 16 bit sine, 127 * sin * 256 rounded
# (src/sintab.inc sin16_src, little endian words); SIN (8 bit, as before) stays for movement and
# the player term. In the old model the 16 bit value is 256 * SIN (the 8 bit tables).
def _sin16():
    """The 320 words of src/sin16tab.inc (tools/gen_tables.py: sin16_lo, sin16_hi); computed with
    the same formula when the file is not there (not yet saved by the IDE)."""
    if os.path.exists(os.path.join(SRC, "sin16tab.inc")):
        lo, hi = table("sin16tab.inc", "sin16_lo", 320), table("sin16tab.inc", "sin16_hi", 320)
        return [(lo[i] | (hi[i] << 8)) - (65536 if hi[i] >= 128 else 0) for i in range(320)]
    import math
    return [round(127 * 256 * math.sin(2 * math.pi * (i % 256) / 256)) for i in range(320)]


SIN16 = [256 * v for v in SIN] if (OLD_MODEL or os.environ.get("VIEWREF_SIN8") == "1") else _sin16()
# reciprocal table, generated at start by rcp_init in src/project.asm (no data in the PRG):
# R[i] = round(2^19 * 140 / (8208 + 32 i)), round half up
RCP = [((140 << 20) + (8208 + 32 * i)) // (2 * (8208 + 32 * i)) for i in range(256)]


def pillar_at(cx, cz):
    cx &= 255
    cz &= 255
    if (cx ^ cz) & 1:  # checkerboard: only cells with cx + cz even (M2.1)
        return None
    if abs(cx - START_CELL) <= 1 and abs(cz - START_CELL) <= 1:
        return None
    b = H[(H[cx] + cz) & 255]
    if b >= PILLAR_DENSITY:
        return None
    d = H[(b + cx) & 255]
    e = H[(d + cz) & 255]
    return 64 + (d & 0x7F), 64 + (e & 0x7F)


def s16(v):
    v &= 0xFFFF
    return v - 65536 if v >= 32768 else v


def pillar_terms(rx, rz, ppx, ppz, h):
    """M2.4c pillar term of depth and lateral (S16 = units * 16), relative to the origin
    of the player's cell: rx, rz = cell offset (-4..4), ppx, ppz = centre in its cell
    (64..191), h = integer heading. Constant while the heading and the player's cell do not
    change (the 6502 caches them per pillar). With s, c = SIN16[h], SIN16[h + 64] (127 * sin *
    256 since M2.4g; 256 * the 8 bit sine in the old model) the tables are RS = (32*j*s) >> 8,
    AS = (2*k*s) >> 8, LS = (l * (s >> 3)) >> 8, k = position >> 4, l = position and 15; every
    product is floored on its own (tables, tb_init)."""
    s16, c16 = SIN16[h], SIN16[h + 64]
    def part(r, p, k):
        return ((32 * r * k) >> 8) + ((2 * (p >> 4) * k) >> 8) + (((p & 15) * (k >> 3)) >> 8)
    pd = part(rx, ppx, s16) + part(rz, ppz, c16)
    pl = part(rx, ppx, c16) - part(rz, ppz, s16)
    return pd, pl


def player_terms(pxl, pxf, pzl, pzf, h):
    """M2.4c player term, once per pass. The position inside the cell is split like the
    pillar's: 16 unit steps (AS[pxl >> 4], from the heading tables)
    and the rest, u = (pxl and 15) * 16 + (pxf >> 4) in 1/16 unit (8 bit, the fraction cut
    to 1/16 unit), whose products with the 8 bit sin / cos are floored once (+ 16 rounds a little
    and gives the best tools/jitter_check numbers of the variants tried):
      wd = AS[pxl>>4] + AC[pzl>>4] + ((u*sin + v*cos + 16) >> 7)
      wl = AC[pxl>>4] - AS[pzl>>4] + ((u*cos - v*sin + 16) >> 7)
    depth = pillar term - wd, lateral = pillar term - wl."""
    sin, cos = SIN[h], SIN[h + 64]
    s16, c16 = SIN16[h], SIN16[h + 64]
    u = (pxl & 15) * 16 + (pxf >> 4)
    v = (pzl & 15) * 16 + (pzf >> 4)
    asx, acx = (2 * (pxl >> 4) * s16) >> 8, (2 * (pxl >> 4) * c16) >> 8
    asz, acz = (2 * (pzl >> 4) * s16) >> 8, (2 * (pzl >> 4) * c16) >> 8
    wd = asx + acz + ((u * sin + v * cos + 16) >> 7)
    wl = acx - asz + ((u * cos - v * sin + 16) >> 7)
    return wd, wl


def rot_g(hf):
    """M2.4h: hf is the SIGNED offset s of the view from the base heading b of the cached pillar terms,
    s = (heading - b) * 256 + HEAD_F in -256..255 (the 6502 keeps b while heading + HEAD_F / 256 stays in
    [b - 1, b + 1) and then moves it by 2 steps in the turning direction, see build_view). G is odd in s.
    M2.4g turn angle of the heading fraction: d = G / 2048 rad with G = round(hf * pi / 16) =
    (((hf * 201) >> 8) + 2) >> 2 (0..50); the exact angle is hf * 2 pi / 65536 = hf * 0.0000959,
    G / 2048 is within 0.5 / 2048 of it (0.034 px at the edge of the view). G = 0 for hf <= 2."""
    if OLD_MODEL:
        return 0
    g = (((abs(hf) * 201) >> 8) + 2) >> 2
    return -g if hf < 0 else g


def _f(n):
    return (n * n) >> 2          # the quarter-square table of src/math.asm


def rq(n):
    """RQ_LO/RQ_HI of src/project.asm (rot_init): floor(n*n/4) >> 4, n = 0..255."""
    return _f(n) >> 4


def rd(x):
    """RD_LO/RD_HI: floor(x*x/4) >> 3 for a signed byte x (-128..127), indexed by the byte."""
    return _f(abs(x)) >> 3


def project(rx, rz, ppx, ppz, pxl, pxf, pzl, pzf, h, hf=0, cull=True):
    """One pillar: rx, rz = cell offset from the player's cell (-4..4), ppx, ppz = pillar
    centre in its cell (64..191), pxl/pzl/pxf/pzf = player's integer low byte and fraction
    byte, h = integer heading, hf = heading fraction. Returns None (culled) or (left, right,
    half, d, c8, w8, h8) UNclipped, w8 = 2 hw, h8 = 4 hw (left and
    right may be outside 0..159; half is not capped yet)."""
    pd, pl = pillar_terms(rx, rz, ppx, ppz, h)
    wd, wl = player_terms(pxl, pxf, pzl, pzf, h)
    return project_dl(s16(pd - wd), s16(pl - wl), hf, cull)


def project_dl(depth, lat, hf=0, cull=True):
    """depth, lateral (S16, integer heading h) -> as project(), or None when culled.
    M2.4g: after the shift into the 8192..16383 window the view is turned by the heading
    fraction, d = G / 2048 rad (see rot_g): depth' = depth + lat * d, lat' = lat - depth * d, with
    the products from the top bits by quarter squares (a*b = f(a+b) - f(a-b), tables rq, rd that
    include the scaling, every table value floored on its own):
      m = depth >> 7 (64..127):  TL = rq(m + G) - rq(m - G)      (= depth * d)
      lh = lat >> 8 (signed byte, -72..72): TD = rd(lh + G) - rd(lh - G)   (= lat * d)
    then the window is restored (one shift either way). Culls, colour and the depth key use the
    depth of the integer heading."""
    if depth < 0:
        return None
    d = depth >> 8
    if d < NEAR_D:
        return None
    lh = lat >> 8
    # the 6502 uses eor #$ff for a negative high byte; M2.4c: the cut is tighter,
    # (d >> 1) + (d >> 3) + 5 instead of d + 4 (only pillars that the clip below removes anyway)
    if cull and (lh if lh >= 0 else ~lh) > (d >> 1) + (d >> 3) + 5:
        return None
    # normalise depth into 8192..16383 (n shifts left, -1 = one right)
    dn, ln, n = depth, lat, 0
    if d >= 64:
        dn, ln, n = depth >> 1, lat >> 1, -1
    else:
        while (dn >> 8) < 32:
            dn, ln, n = dn << 1, ln << 1, n + 1
    g = rot_g(hf)
    if g:
        m, lh8 = dn >> 7, ln >> 8
        assert 64 <= m <= 127, m
        # M2.5: n = 4 lets a visible pillar have |lh8| up to 78 (tests with 77 + 50 = 127 as the
        # largest index of the signed byte table RD): clamp, the error is below 0.1 px at the edge
        lh8 = max(-77, min(77, lh8))
        tl = rq(m + g) - rq(m - g)
        td = rd(lh8 + g) - rd(lh8 - g)
        dn += td
        ln -= tl
        if dn >= 16384:
            dn, ln, n = dn >> 1, ln >> 1, n - 1
        elif dn < 8192:
            if n == 4:
                return None      # M2.5: would need n = 5 (depth below 32 units): never visible
            dn, ln, n = dn << 1, ln << 1, n + 1
        assert -2 <= n <= 4 and 8192 <= dn < 16384, (depth, lat, hf, dn, n)   # M2.7: n = -2 (D >= 2000 units)
    r = RCP[((dn >> 8) & 31) * 8 + ((dn & 255) >> 5)]
    mag = abs(ln)
    lh, ll = mag >> 8, mag & 255
    rh, rl = r >> 8, r & 255
    c8 = lh * rh + ((lh * rl + ll * rh + 128) >> 8)
    if ln < 0:
        c8 = -c8
    hw = (r * 5) >> (9 - n)                    # half the width in 1/8 pixel (table in the C64)
    left8 = 644 + c8 - hw
    right8 = 644 + c8 + hw
    left = left8 >> 3
    right = (right8 >> 3) - 1
    half = min(72, (hw + 1) >> 1)             # = (h8 + 4) >> 3 with h8 = 4 * hw + (0..3)
    return left, right, half, d, c8, 2 * hw, 4 * hw


def build_view(pxh, pxl, pzh, pzl, heading, pxf=0, pzf=0, hf=0, base=None, radius=None):
    """base (M2.4h): the base heading of the cached terms (bv_head on the C64); the view is then
    that of the heading `heading` + hf / 256, computed as base + the signed offset s."""
    if base is not None:
        o = s8(heading - base)
        assert o in (0, -1), (heading, base)
        heading, hf = base, o * 256 + hf
    dl = []  # entries: [col, wid, half, color, depth]
    R = radius or VIEW_RADIUS
    for rz in range(2 * R + 1):
        cz = (pzh - R + rz) & 255
        w = WIN_W[R][abs(rz - R)]
        for rx in range(R - w, R + w + 1):
            cx = (pxh - R + rx) & 255
            p = pillar_at(cx, cz)
            if p is None:
                continue
            # A pillar more than 2048 units behind the player wraps to a large positive 16 bit depth in
            # project(); on the C64 the arc cull (src/cullarc.inc) has dropped it before that.
            if pillar_terms(rx - R, rz - R, p[0], p[1], heading)[0] < player_terms(pxl, pxf, pzl, pzf, heading)[0]:
                continue
            res = project(rx - R, rz - R, p[0], p[1], pxl, pxf, pzl, pzf, heading, hf)
            if res is None:
                continue
            left, right, half, d = res[:4]
            if right < 0 or left > 159:
                continue
            left = max(left, 0)
            right = min(right, 159)
            color = COL_NEAR if d < COLOR_NEAR_D else COL_MID if d < COLOR_MID_D else COL_FAR
            entry = [left, right, half, color, d]
            if len(dl) >= MAX_DRAW:
                if d >= dl[0][4]:
                    continue
                dl.pop(0)
            pos = len(dl)
            while pos > 0 and dl[pos - 1][4] < d:
                pos -= 1
            dl.insert(pos, entry)
    return dl


RUN_MASK = [0xC0, 0xF0, 0xFC, 0xFF, 0x3F, 0x0F, 0x03]  # per run index
SPARE = {0: (192, 224), 1: (224, 255)}   # buffer 0 = VIEW_A, 1 = VIEW_B: first spare code, end
CACHE_MAX = 64                           # pair cache entries of the 6502 (CT_MAX)


def render(dl, buf=0, spare_cap=None):
    """M2.4d: the top half screen codes (view rows 2..10, 9 x 40) as the 6502 writes them into
    buffer `buf` (0 = VIEW_A, 1 = VIEW_B), far to near, and the combined characters.
    A cell of a nearer pillar that is not a full-run full-height cell and lands on a non-empty
    cell becomes old pixels AND NOT mask OR shade AND mask (cmb in src/view.asm): cached per
    (old code, new code) (64 entries), plain new code when the old character is hidden
    completely, plain new code when the spare codes run out (the old rule).
    Draw order and so the allocation order: pillar by pillar, row by row from the top,
    inside a row the right cell, the body cells right to left, the left cell.
    Returns (scr, comb, stats): comb = {code: 8 bytes}, stats = dict(need = spare codes a
    cap-free run would take, overflow = fallbacks taken)."""
    first, end = SPARE[buf]
    if spare_cap is not None:
        end = first + spare_cap
    chars = charset()
    comb = {}
    cache = {}
    nxt = first
    need = 0
    overflow = 0
    scr = [[0] * 40 for _ in range(9)]
    for left, right, half, base, _d in dl:
        lc, rc, a, b = left >> 2, right >> 2, left & 3, right & 3
        sbyte = SHADE_BYTE[base]
        top = (half - 1) & 7            # rows - 1 of the top cell
        nrows = ((half - 1) >> 3) + 1
        for k in range(nrows):          # k = 0 is the top row
            rows = top + 1 if k == 0 else 8
            for c in range(rc, lc - 1, -1):
                ra = a if c == lc else 0
                rb = b if c == rc else 3
                run = RUNS.index((ra, rb))
                mask = RUN_MASK[run]
                new = base + run * 8 + rows - 1
                r = 9 - nrows + k
                old = scr[r][c]
                if old == 0 or (mask == 0xFF and rows == 8):
                    scr[r][c] = new
                    continue
                key = (old, new)
                if key in cache:
                    scr[r][c] = cache[key]
                    continue
                first_row = 8 - rows
                oc = chars[old] if old < len(chars) else comb[old]
                out, rest = [], 0
                for y in range(8):
                    if y >= first_row:
                        left_over = oc[y] & ~mask & 0xFF
                        out.append(left_over | (sbyte & mask))
                    else:
                        left_over = oc[y]
                        out.append(oc[y])
                    rest |= left_over
                if rest == 0:
                    res = new
                else:
                    need += 1
                    if nxt < end:
                        res = nxt
                        comb[res] = out
                        nxt += 1
                    else:
                        res = new
                        overflow += 1
                if len(cache) < CACHE_MAX:
                    cache[key] = res
                scr[r][c] = res
    return scr, comb, {"need": need, "overflow": overflow, "cache": len(cache)}


def screen(dl, buf=0):
    """Top half screen codes as the 6502 writes them (see render())."""
    return render(dl, buf)[0]


def combined_chars(dl, buf=0):
    """{code: 8 bytes} of the combined characters (codes 192..223 / 224..254) of the draw."""
    return render(dl, buf)[1]


def pixels(scr, comb=None):
    """72 x 160 pixel values (0 background, 1..3 = the %01 / %10 / %11 pair) of a screen of
    codes: the top half, row 0 = view row 2, as the VIC shows it."""
    chars = charset()
    px = [[0] * 160 for _ in range(72)]
    for r in range(9):
        for c in range(40):
            code = scr[r][c]
            ch = chars[code] if code < len(chars) else comb[code]
            for y in range(8):
                v = ch[y]
                for p in range(4):
                    px[r * 8 + y][c * 4 + p] = (v >> (6 - 2 * p)) & 3
    return px


def ideal_pixels(dl):
    """Exact per pixel picture of the draw list, far to near: a pillar is the rectangle of
    pixels left..right x its half height rows above the horizon (row 72 of the top half)."""
    px = [[0] * 160 for _ in range(72)]
    for left, right, half, base, _d in dl:
        v = SHADE_BYTE[base] & 3
        for y in range(72 - half, 72):
            for x in range(left, right + 1):
                px[y][x] = v
    return px


if __name__ == "__main__":
    a = [int(v, 0) for v in sys.argv[1:8]]
    hfr = int(sys.argv[9], 0) if len(sys.argv) > 9 else 0
    basearg = int(sys.argv[10], 0) if len(sys.argv) > 10 else None   # M2.4h: base heading (bv_head)
    dl = build_view(*a, hf=hfr, base=basearg)   # radius from VIEWREF_R (default 4)
    print("count", len(dl))
    for n, name in enumerate(("l", "r", "half", "color", "depth")):
        print("%-5s" % name, " ".join("%02x" % e[n] for e in dl))
    # the buffer the next draw goes into decides the spare codes (view_ref.py ... BUF as 8th argument)
    buf = int(sys.argv[8], 0) if len(sys.argv) > 8 else 0
    scr, comb, st = render(dl, buf)
    for r, row in enumerate(scr):
        print("row%02d" % (r + 2), "".join("%02x" % v for v in row))
    for code in sorted(comb):
        print("comb %02x" % code, "".join("%02x" % v for v in comb[code]))
    print("combined need", st["need"], "overflow", st["overflow"])
