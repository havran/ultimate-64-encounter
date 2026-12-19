#!/usr/bin/env python3
"""Python reference of build_view (src/project.asm): prints the draw list.

Same integer maths as the 6502 code, tables read from src/*.inc.
Usage: python -I tools/view_ref.py PX_H PX_L PZ_H PZ_L HEADING [PX_F PZ_F]   (decimal or 0x..)
The heading fraction is not used by the view.
Output: count, then per entry (far to near) l r half color depth, in the order of
the C64 arrays DL_L/DL_R/DL_HALF/DL_COLOR/DL_DEPTH at $ba20/$ba30/$ba40/$ba50/$ba60
(count at $ba10; M2.4e: the tables moved down by $0c00, VIC data is in bank 3); then the screen reference: the 9 x 40 screen codes of the top
half (view rows 2..10), one row per line, hex.
M2.3: x in multicolour pixels (0..159), half height in pixel rows (1..72), DL_COLOR
is the shade base (1 near, 81 mid, 161 far; character code layout below).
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
VIEW_RADIUS = 4
MAX_DRAW = 16
NEAR_D = 5
COLOR_NEAR_D, COLOR_MID_D = 25, 50
COL_NEAR, COL_MID, COL_FAR = 1, 81, 161  # shade base codes (src/project.asm, view charset)
HORIZON_ROW = 11
# Character code = shade base + RUN_OFF[a*4+b] + rows - 1, rows = filled pixel rows from
# the cell bottom (1..8), run = pixels a..b of the 4 (RUN_OFF = run index * 8, runs
# ordered (0,0) (0,1) (0,2) (0,3) (1,1) (1,2) (1,3) (2,2) (2,3) (3,3)). Code 0 = empty.
RUNS = [(0, 0), (0, 1), (0, 2), (0, 3), (1, 1), (1, 2), (1, 3), (2, 2), (2, 3), (3, 3)]
RUN_OFF = [0] * 16
for _i, (_a, _b) in enumerate(RUNS):
    RUN_OFF[_a * 4 + _b] = _i * 8
SHADE_BYTE = {COL_NEAR: 0xFF, COL_MID: 0x55, COL_FAR: 0xAA}


def charset():
    """The 241 view characters (8 bytes each) as the C64 generates them."""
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


def pillar_terms(rx, rz, ppx, ppz, sin, cos):
    """M2.4c pillar term of depth and lateral (S16 = units * 16), relative to the origin
    of the player's cell: rx, rz = cell offset (-4..4), ppx, ppz = centre in its cell
    (64..191). Constant while the heading and the player's cell do not change (the 6502
    caches them per pillar). RS = 32*k*s, AS = 2*k*s, LS = floor(l*s/8), k = position >> 4,
    l = position and 15; every sine product is floored on its own (tables)."""
    ls = lambda l, k: (l * k) >> 3
    def part(r, p, k):
        return 32 * r * k + 2 * (p >> 4) * k + ls(p & 15, k)
    pd = part(rx, ppx, sin) + part(rz, ppz, cos)
    pl = part(rx, ppx, cos) - part(rz, ppz, sin)
    return pd, pl


def player_terms(pxl, pxf, pzl, pzf, sin, cos):
    """M2.4c player term, once per pass. The position inside the cell is split like the
    pillar's: 16 unit steps (AS[pxl >> 4] = 2 * (pxl >> 4) * sin, from the heading tables)
    and the rest, u = (pxl and 15) * 16 + (pxf >> 4) in 1/16 unit (8 bit, the fraction cut
    to 1/16 unit), whose products with sin / cos are floored once (+ 16 rounds a little
    and gives the best tools/jitter_check numbers of the variants tried):
      wd = AS[pxl>>4] + AC[pzl>>4] + ((u*sin + v*cos + 16) >> 7)
      wl = AC[pxl>>4] - AS[pzl>>4] + ((u*cos - v*sin + 16) >> 7)
    depth = pillar term - wd, lateral = pillar term - wl."""
    u = (pxl & 15) * 16 + (pxf >> 4)
    v = (pzl & 15) * 16 + (pzf >> 4)
    wd = 2 * (pxl >> 4) * sin + 2 * (pzl >> 4) * cos + ((u * sin + v * cos + 16) >> 7)
    wl = 2 * (pxl >> 4) * cos - 2 * (pzl >> 4) * sin + ((u * cos - v * sin + 16) >> 7)
    return wd, wl


def project(rx, rz, ppx, ppz, pxl, pxf, pzl, pzf, sin, cos):
    """One pillar: rx, rz = cell offset from the player's cell (-4..4), ppx, ppz = pillar
    centre in its cell (64..191), pxl/pzl/pxf/pzf = player's integer low byte and fraction
    byte. Returns None (culled) or (left, right, half, d, c8, w8, h8) UNclipped, w8 = 2 hw, h8 = 4 hw (left and
    right may be outside 0..159; half is not capped yet)."""
    pd, pl = pillar_terms(rx, rz, ppx, ppz, sin, cos)
    wd, wl = player_terms(pxl, pxf, pzl, pzf, sin, cos)
    return project_dl(s16(pd - wd), s16(pl - wl))


def project_dl(depth, lat):
    """depth, lateral (S16) -> as project(), or None when culled."""
    if depth < 0:
        return None
    d = depth >> 8
    if d < NEAR_D:
        return None
    lh = lat >> 8
    # the 6502 uses eor #$ff for a negative high byte; M2.4c: the cut is tighter,
    # (d >> 1) + (d >> 3) + 5 instead of d + 4 (only pillars that the clip below removes anyway)
    if (lh if lh >= 0 else ~lh) > (d >> 1) + (d >> 3) + 5:
        return None
    # normalise depth into 8192..16383 (n shifts left, -1 = one right)
    dn, ln, n = depth, lat, 0
    if d >= 64:
        dn, ln, n = depth >> 1, lat >> 1, -1
    else:
        while (dn >> 8) < 32:
            dn, ln, n = dn << 1, ln << 1, n + 1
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


def build_view(pxh, pxl, pzh, pzl, heading, pxf=0, pzf=0):
    sin, cos = SIN[heading], SIN[heading + 64]
    dl = []  # entries: [col, wid, half, color, depth]
    for rz in range(2 * VIEW_RADIUS + 1):
        cz = (pzh - VIEW_RADIUS + rz) & 255
        for rx in range(2 * VIEW_RADIUS + 1):
            cx = (pxh - VIEW_RADIUS + rx) & 255
            p = pillar_at(cx, cz)
            if p is None:
                continue
            res = project(rx - VIEW_RADIUS, rz - VIEW_RADIUS, p[0], p[1], pxl, pxf, pzl, pzf, sin, cos)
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


RUN_MASK = [0xC0, 0xF0, 0xFC, 0xFF, 0x30, 0x3C, 0x3F, 0x0C, 0x0F, 0x03]  # per run index
SPARE = {0: (241, 248), 1: (248, 255)}   # buffer 0 = VIEW_A, 1 = VIEW_B: first spare code, end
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
    """{code: 8 bytes} of the combined characters (codes 241..247 / 248..254) of the draw."""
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
    dl = build_view(*a)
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
