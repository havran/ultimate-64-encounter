#!/usr/bin/env python3
"""Python reference of pillar_at (src/world.asm): prints a pillar map.

Reads the hash table from src/hashtab.inc so it uses exactly the data the
6502 code uses. Usage: python -I tools/pillar_map.py [cx0 cz0 [size]]
Default: the 16x16 area 120..135 around the start cell (128,128), which is
what the SELFTEST hash test writes to $c410 (PX) and $c510 (PZ): one byte per
cell, index = (cz - 120) * 16 + (cx - 120), 0 = empty.
"""
import os
import re
import sys

START_CELL = 128
PILLAR_DENSITY = 104  # keep in sync with src/world.asm

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
text = open(os.path.join(root, "src", "hashtab.inc")).read()
H = [int(v, 16) for v in re.findall(r"\$([0-9a-fA-F]{2})", text)]
assert len(H) == 256


def pillar_at(cx, cz):
    """Returns (px, pz) offsets inside the cell, or None for an empty cell."""
    if (cx ^ cz) & 1:  # checkerboard: only cells with cx + cz even (M2.1)
        return None
    if abs(cx - START_CELL) <= 1 and abs(cz - START_CELL) <= 1:
        return None
    b = H[(H[cx & 255] + cz) & 255]
    if b >= PILLAR_DENSITY:
        return None
    d = H[(b + cx) & 255]
    e = H[(d + cz) & 255]
    return 64 + (d & 0x7F), 64 + (e & 0x7F)


if __name__ == "__main__":
    a = [int(v) for v in sys.argv[1:]]
    cx0, cz0, n = (a + [120, 120, 16])[:3] if len(a) != 3 else a
    count = 0
    px_bytes, pz_bytes = [], []
    print("      " + "".join("%4d" % (cx0 + i) for i in range(n)))
    for j in range(n):
        row = []
        for i in range(n):
            p = pillar_at(cx0 + i, cz0 + j)
            px_bytes.append(p[0] if p else 0)
            pz_bytes.append(p[1] if p else 0)
            row.append("   #" if p else "   .")
            count += 1 if p else 0
        print("z%4d " % (cz0 + j) + "".join(row))
    print("%d pillars in %d cells (%.1f%%)" % (count, n * n, 100.0 * count / (n * n)))
    print("PX bytes:", " ".join("%02x" % v for v in px_bytes))
    print("PZ bytes:", " ".join("%02x" % v for v in pz_bytes))
    # whole-world density
    tot = sum(1 for x in range(256) for z in range(256) if pillar_at(x, z))
    print("whole world: %d of 65536 cells (%.1f%%, 1 per %.2f cells)" % (tot, tot / 655.36, 65536 / tot))
