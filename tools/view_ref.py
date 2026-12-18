#!/usr/bin/env python3
"""Python reference of build_view (src/project.asm): prints the draw list.

Same integer maths as the 6502 code, tables read from src/*.inc.
Usage: python -I tools/view_ref.py PX_H PX_L PZ_H PZ_L HEADING   (decimal or 0x..)
The player's fraction bytes and the heading fraction are not used by the view.
Output: count, then per entry (far to near) col wid half color depth, in the
order of the C64 arrays DL_COL/DL_WID/DL_HALF/DL_COLOR/DL_DEPTH at
$c620/$c630/$c640/$c650/$c660 (count at $c610).
"""
import os
import re
import sys

# keep in sync with src/project.asm / src/world.asm
VIEW_RADIUS = 4
MAX_DRAW = 16
NEAR_D = 5
COLOR_NEAR_D, COLOR_MID_D = 25, 50
COL_NEAR, COL_MID, COL_FAR = 0xE0, 0xE1, 0xE2  # character codes CH_NEAR/CH_MID/CH_FAR (main.asm)
START_CELL = 128
PILLAR_DENSITY = 73

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def table(fname, label, n):
    text = open(os.path.join(root, "src", fname)).read()
    part = text.split("\n" + label + ":\n")[1]
    vals = [int(v, 16) for v in re.findall(r"\$([0-9a-fA-F]{2})", part)][:n]
    assert len(vals) == n
    return vals


def s8(v):
    v &= 0xFF
    return v - 256 if v >= 128 else v


H = table("hashtab.inc", "hash_table", 256)
SIN = [s8(v) for v in table("sintab.inc", "sin_table", 320)]
RCP = table("viewtab.inc", "rcp_table", 128)
LBASE = table("viewtab.inc", "lbase_table", 128)
WM1 = table("viewtab.inc", "wm1_table", 128)
HALF = table("viewtab.inc", "half_table", 128)


def pillar_at(cx, cz):
    cx &= 255
    cz &= 255
    if abs(cx - START_CELL) <= 1 and abs(cz - START_CELL) <= 1:
        return None
    b = H[(H[cx] + cz) & 255]
    if b >= PILLAR_DENSITY:
        return None
    d = H[(b + cx) & 255]
    e = H[(d + cz) & 255]
    return 64 + (d & 0x7F), 64 + (e & 0x7F)


def build_view(pxh, pxl, pzh, pzl, heading):
    sin, cos = SIN[heading], SIN[heading + 64]
    dl = []  # entries: [col, wid, half, color, depth]
    for rz in range(2 * VIEW_RADIUS + 1):
        cz = (pzh - VIEW_RADIUS + rz) & 255
        for rx in range(2 * VIEW_RADIUS + 1):
            cx = (pxh - VIEW_RADIUS + rx) & 255
            p = pillar_at(cx, cz)
            if p is None:
                continue
            dx = ((cx * 256 + p[0]) - (pxh * 256 + pxl) + 32768) % 65536 - 32768
            dz = ((cz * 256 + p[1]) - (pzh * 256 + pzl) + 32768) % 65536 - 32768
            dx8, dz8 = dx >> 4, dz >> 4
            depth = dx8 * sin + dz8 * cos
            if not 0 <= depth <= 16383:
                continue
            d = depth >> 7
            if d < NEAR_D:
                continue
            lateral = dx8 * cos - dz8 * sin
            if not -16384 <= lateral <= 16383:
                continue
            lat = lateral >> 7
            off = (lat * RCP[d]) >> 4
            left = off + LBASE[d]
            right = left + WM1[d]
            if right < 0 or left > 39:
                continue
            left = max(left, 0)
            right = min(right, 39)
            wid = right - left + 1
            color = COL_NEAR if d < COLOR_NEAR_D else COL_MID if d < COLOR_MID_D else COL_FAR
            entry = [left, wid, HALF[d], color, d]
            if len(dl) >= MAX_DRAW:
                if d >= dl[0][4]:
                    continue
                dl.pop(0)
            pos = len(dl)
            while pos > 0 and dl[pos - 1][4] < d:
                pos -= 1
            dl.insert(pos, entry)
    return dl


if __name__ == "__main__":
    a = [int(v, 0) for v in sys.argv[1:6]]
    dl = build_view(*a)
    print("count", len(dl))
    for n, name in enumerate(("col", "wid", "half", "color", "depth")):
        print("%-5s" % name, " ".join("%02x" % e[n] for e in dl))
