#!/usr/bin/env python3
"""Python reference of the collision step (src/collide.asm) and of update_player
(src/world.asm): same integer maths, replays joystick input tick by tick.

Usage:
  python -I tools/collide_ref.py run "U:100,UR:30,R:20" [pxH pxL pzH pzL heading]
      input groups "KEYS:ticks", KEYS from U D L R (joystick up/down/left/right),
      or "-" for no input. Start state: cell 128,128, middle, heading 0.
      Prints the position/heading after every group and a final line.
  python -I tools/collide_ref.py table      prints src/colltab.inc
  python -I tools/collide_ref.py selftest   exhaustive check of the push-out
  python -I tools/collide_ref.py walks [n_walks [ticks [seed]]]   random walks (M2.5): the smallest true
      distance to a pillar centre at the end of any tick, ticks that ended inside COLL_R - 1.5
  python -I tools/collide_ref.py stuck [n_positions [seed]]   from random free positions near pillars, up
      held 120 ticks at every heading: the walk must get away (M2.5: nobody is stuck)
  python -I tools/collide_ref.py gaps       walks through the narrowest gaps between two pillars
"""
import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import view_ref as V  # tables, pillar_at

# keep in sync with src/collide.asm / src/world.asm
PLAYER_R = 40
PILLAR_R = 40
COLL_R = PLAYER_R + PILLAR_R
COLL_R2 = COLL_R * COLL_R
COLL_PASSES = 4
FLASH_TICKS = 6
TURN_RATE = 187
MOVE_SPEED = 13
BACK_SPEED = 8
START_POS = 128 * 256 + 128
MIN_D = 32


def recip(d):
    return min(127, round(4096 / d)) if d >= MIN_D else 0


def sq(n):  # SQ table: floor(n*n/4)
    return n * n // 4


def s8(v):
    v &= 0xFF
    return v - 256 if v >= 128 else v


def isqrt_bits(d2):
    d = 0
    bit = 64
    while bit:
        t = d | bit
        if sq(2 * t) <= d2:
            d = t
        bit >>= 1
    return d


def push_axis(dxs, d, e):
    u = (dxs * recip(d)) >> 6   # arithmetic shift (floor)
    p = u * e
    if p >= 0:
        p += 63
    return p >> 6  # floor


class Player:
    def __init__(self, px=START_POS, pz=START_POS, heading=0):
        self.px = px << 8   # 24 bit, 1/256 units
        self.pz = pz << 8
        self.heading = heading
        self.head_f = 0
        self.flash = 0

    def ipos(self):
        return (self.px >> 8) & 0xFFFF, (self.pz >> 8) & 0xFFFF

    def add_int(self, ax, amount):
        v = (getattr(self, ax) + (amount << 8)) & 0xFFFFFF
        setattr(self, ax, v)

    def collide(self):
        """Returns True if the position was changed."""
        old = (self.px, self.pz)
        for pas in range(COLL_PASSES):
            hit = False
            bx, bz = (self.px >> 16) & 255, (self.pz >> 16) & 255
            ixl = (self.px >> 8) & 255
            izl = (self.pz >> 8) & 255
            okx = [ixl < COLL_R - 64, True, ixl >= 320 - COLL_R]
            okz = [izl < COLL_R - 64, True, izl >= 320 - COLL_R]
            for iz in range(3):
                if not okz[iz]:
                    continue
                for ix in range(3):
                    if not okx[ix]:
                        continue
                    cx = (bx + ix - 1) & 255
                    cz = (bz + iz - 1) & 255
                    p = V.pillar_at(cx, cz)
                    if p is None:
                        continue
                    ipx, ipz = self.ipos()
                    dx = (ipx - (cx * 256 + p[0]) + 32768) % 65536 - 32768
                    dz = (ipz - (cz * 256 + p[1]) + 32768) % 65536 - 32768
                    if not (-128 <= dx < 128) or not (-128 <= dz < 128):
                        continue
                    ax, az = abs(dx), abs(dz)
                    if ax >= COLL_R or az >= COLL_R:
                        continue
                    d2 = sq(2 * ax) + sq(2 * az)
                    if d2 >= COLL_R2:
                        continue
                    d = isqrt_bits(d2)
                    if d < MIN_D:
                        self.px, self.pz = old
                        self.flash = FLASH_TICKS
                        return True
                    e = COLL_R - d
                    self.add_int("px", push_axis(dx, d, e))
                    self.add_int("pz", push_axis(dz, d, e))
                    hit = True
                    self.flash = FLASH_TICKS
            if not hit:
                return self.px != old[0] or self.pz != old[1]
        self.px, self.pz = old
        self.flash = FLASH_TICKS
        return True

    def tick(self, joy_up, joy_down, joy_left, joy_right):
        if self.flash:
            self.flash -= 1
        if joy_left:
            self.head_f -= TURN_RATE
            if self.head_f < 0:
                self.head_f += 256
                self.heading = (self.heading - 1) & 255
        if joy_right:
            self.head_f += TURN_RATE
            if self.head_f > 255:
                self.head_f -= 256
                self.heading = (self.heading + 1) & 255
        speed = MOVE_SPEED if joy_up else (-BACK_SPEED if joy_down else 0)
        if speed:
            # M2.4g: the direction follows heading + head_f / 256 (src/world.asm up_isin / up_icos)
            h, n, f = self.heading, (self.heading + 1) & 255, self.head_f
            sn = V.SIN[h] + (((V.SIN[n] - V.SIN[h]) * f) >> 8)
            cs = V.SIN[h + 64] + (((V.SIN[n + 64] - V.SIN[h + 64]) * f) >> 8)
            self.px = (self.px + sn * speed) & 0xFFFFFF
            self.pz = (self.pz + cs * speed) & 0xFFFFFF
            self.collide()

    def __str__(self):
        px, pz = self.ipos()
        return "px=%d (%02x:%02x.%02x) pz=%d (%02x:%02x.%02x) heading=%d.%02x" % (
            px, px >> 8, px & 255, self.px & 255, pz, pz >> 8, pz & 255, self.pz & 255,
            self.heading, self.head_f)


def run(spec, start):
    pl = Player(*start)
    for g in spec.split(","):
        keys, n = g.split(":")
        n = int(n)
        for _ in range(n):
            pl.tick("U" in keys, "D" in keys, "L" in keys, "R" in keys)
        print("%-10s %s" % (g, pl))
    return pl


def selftest():
    bad = 0
    worst = 10 ** 9
    for dx in range(-COLL_R + 1, COLL_R):
        for dz in range(-COLL_R + 1, COLL_R):
            d2 = sq(2 * abs(dx)) + sq(2 * abs(dz))
            if d2 >= COLL_R2:
                continue
            d = isqrt_bits(d2)
            if d < MIN_D:
                continue
            e = COLL_R - d
            nx, nz = dx + push_axis(dx, d, e), dz + push_axis(dz, d, e)
            n2 = nx * nx + nz * nz
            worst = min(worst, n2)
            if n2 < COLL_R2:
                bad += 1
    print("push-out single pass: %d positions still inside after one push, min dist %.2f (R=%d); the passes in collide fix those"
          % (bad, worst ** 0.5, COLL_R))




# ---- M2.5 checks ----
def pillar_centres(cx0, cz0, r):
    """True centres (units) of the pillars in the cells within r of (cx0, cz0)."""
    out = []
    for cz in range(cz0 - r, cz0 + r + 1):
        for cx in range(cx0 - r, cx0 + r + 1):
            p = V.pillar_at(cx & 255, cz & 255)
            if p is not None:
                out.append((cx * 256 + p[0], cz * 256 + p[1]))
    return out


def min_dist(pl, cache):
    """Smallest true distance (float, fraction included) from the player to a pillar centre."""
    px, pz = pl.px / 256.0, pl.pz / 256.0
    key = (int(px) >> 8, int(pz) >> 8)
    if key not in cache:
        cache[key] = pillar_centres(key[0], key[1], 2)
    best = 1e9
    for (qx, qz) in cache[key]:
        best = min(best, ((px - qx) ** 2 + (pz - qz) ** 2) ** 0.5)
    return best


def free_start(rnd, cache, far=COLL_R + 4):
    while True:
        pl = Player(0, 0, rnd.randrange(256))
        pl.px = rnd.randrange(60 * 65536, 200 * 65536)
        pl.pz = rnd.randrange(60 * 65536, 200 * 65536)
        pl.head_f = rnd.randrange(256)
        if min_dist(pl, cache) >= far:
            return pl


def walk_part(args):
    n_walks, ticks, seed = args
    rnd = random.Random(seed)
    cache = {}
    worst, bad, total = 1e9, 0, 0
    keysets = ["U", "U", "UL", "UR", "D", "L", "R", "-", "UL", "UR"]
    for _ in range(n_walks):
        pl = free_start(rnd, cache)
        t = 0
        while t < ticks:
            k = rnd.choice(keysets)
            for _ in range(rnd.randint(10, 120)):
                pl.tick("U" in k, "D" in k, "L" in k, "R" in k)
                t += 1
                total += 1
                d = min_dist(pl, cache)
                worst = min(worst, d)
                if d < COLL_R - 1.5:
                    bad += 1
    return worst, bad, total


def _run_up(start, h, hf, pre, cache):
    """Player at `start` (24 bit positions), heading h: `pre` = keys held first for 8 ticks (turn away),
    then up for 120 ticks. Returns (distance moved in units, smallest distance to a pillar centre)."""
    q = Player(0, 0, h)
    q.px, q.pz = start
    q.head_f = hf
    worst = 1e9
    s0 = (q.px, q.pz)
    for k in range(8 if pre else 0):
        q.tick(False, False, pre == "L", pre == "R")
    s1 = (q.px, q.pz)
    for _ in range(120):
        q.tick(True, False, False, False)
        worst = min(worst, min_dist(q, cache))
    moved = (((q.px - s1[0]) / 256.0) ** 2 + ((q.pz - s1[1]) / 256.0) ** 2) ** 0.5
    return moved, worst


def stuck_part(args):
    """Up held 120 ticks from a free position 80..130 units from a pillar, every heading. A run that moves
    less than 300 units is a head-on stop (designed, src/collide.asm); it counts as STUCK only when turning
    left or right for 8 ticks (about 6 steps) first does not get away either."""
    n_pos, seed = args
    rnd = random.Random(seed)
    cache = {}
    headon, stuck, runs, worst = 0, 0, 0, 1e9
    first = None
    for _ in range(n_pos):
        while True:
            pl = free_start(rnd, cache)
            if min_dist(pl, cache) < 130:
                break
        start = (pl.px, pl.pz)
        for h in range(256):
            moved, w = _run_up(start, h, 0, None, cache)
            worst = min(worst, w)
            runs += 1
            if moved < 300:
                headon += 1
                esc = [_run_up(start, h, 0, k, cache) for k in ("L", "R")]
                if all(e[0] < 300 for e in esc):
                    stuck += 1
                    if first is None:
                        first = (start, h)
    return headon, stuck, runs, worst, first


def gaps():
    """The pairs of pillars closer than 2 * COLL_R + 60 (the whole 256 x 256 cell world): the player
    starts 350 units before the midpoint on the perpendicular of the line between the two (and
    20 units to either side), heading = the perpendicular rounded to a step, and walks forward."""
    cache = {}
    world = {}
    for cz in range(256):
        for cx in range(256):
            p = V.pillar_at(cx, cz)
            if p is not None:
                world[(cx, cz)] = (cx * 256 + p[0], cz * 256 + p[1])
    pairs = []
    for (cx, cz), a in world.items():
        for dz in range(0, 3):
            for dx in range(-2, 3):
                if dz == 0 and dx <= 0:
                    continue
                b = world.get(((cx + dx) & 255, (cz + dz) & 255))
                if b is None:
                    continue
                bx, bz = (b[0] - a[0] + 32768) % 65536 - 32768, (b[1] - a[1] + 32768) % 65536 - 32768
                d = (bx * bx + bz * bz) ** 0.5
                if d < 2 * COLL_R + 60:
                    pairs.append((d, a, (a[0] + bx, a[1] + bz)))
    pairs.sort()
    print("pairs closer than %d: %d, the narrowest distances: %s"
          % (2 * COLL_R + 60, len(pairs), [round(p[0], 1) for p in pairs[:8]]))
    ok = fail = 0
    for d, a, b in pairs[:40]:
        mx, mz = (a[0] + b[0]) / 2.0, (a[1] + b[1]) / 2.0
        ux, uz = (b[0] - a[0]) / d, (b[1] - a[1]) / d      # along the pair
        for sign in (1, -1):
            nx, nz = -uz * sign, ux * sign                  # the perpendicular: walking direction
            hd = (math.atan2(nx, nz) * 256 / (2 * math.pi)) % 256
            for off in (-1, 0, 1):                          # sideways start offset, 20 units each
                for hf in (0, 128):
                    pl = Player(0, 0, int(hd + 0.5) & 255)
                    pl.head_f = hf
                    sx = mx - nx * 350 + (-nz * 20 * off)
                    sz = mz - nz * 350 + (nx * 20 * off)
                    pl.px, pl.pz = int(sx * 256), int(sz * 256)
                    if min_dist(pl, cache) < COLL_R:
                        continue
                    for _ in range(140):
                        pl.tick(True, False, False, False)
                    along = (pl.px / 256.0 - mx) * nx + (pl.pz / 256.0 - mz) * nz
                    if along > 100:
                        ok += 1
                    else:
                        fail += 1
    print("walks through the narrowest gaps: %d passed (ended 100+ units beyond the pair), %d did not" % (ok, fail))


def _main2(cmd):
    from multiprocessing import Pool
    n = os.cpu_count() or 4
    if cmd == "walks":
        nw = int(sys.argv[2]) if len(sys.argv) > 2 else 64
        tk = int(sys.argv[3]) if len(sys.argv) > 3 else 6000
        sd = int(sys.argv[4]) if len(sys.argv) > 4 else 1
        per = max(1, nw // n)
        with Pool(n) as pool:
            rs = pool.map(walk_part, [(per, tk, sd * 100 + i) for i in range(n)])
        print("walks %d x %d ticks (%d ticks): smallest true distance to a pillar centre %.2f (COLL_R %d); "
              "ticks that ended inside COLL_R - 1.5: %d" % (per * n, tk, sum(r[2] for r in rs), min(r[0] for r in rs),
                                                           COLL_R, sum(r[1] for r in rs)))
    elif cmd == "stuck":
        npos = int(sys.argv[2]) if len(sys.argv) > 2 else 32
        sd = int(sys.argv[3]) if len(sys.argv) > 3 else 1
        per = max(1, npos // n)
        with Pool(n) as pool:
            rs = pool.map(stuck_part, [(per, sd * 100 + i) for i in range(n)])
        print("positions %d x 256 headings, up held 120 ticks: runs %d, head-on stops (moved < 300 units) %d, "
              "STUCK (turning away 8 ticks does not help either) %d; smallest distance %.2f; first stuck %s"
              % (per * n, sum(r[2] for r in rs), sum(r[0] for r in rs), sum(r[1] for r in rs), min(r[3] for r in rs),
                 next((r[4] for r in rs if r[4]), None)))
    elif cmd == "gaps":
        gaps()


if __name__ == "__main__":
    cmd = sys.argv[1]
    if cmd == "run":
        a = [int(v, 0) for v in sys.argv[3:8]]
        if a:
            start = ((a[0] << 8) | a[1], (a[2] << 8) | a[3], a[4])
        else:
            start = (START_POS, START_POS, 0)
        run(sys.argv[2], start)
    elif cmd == "table":
        print("; Generated by tools/collide_ref.py table - do not edit by hand.")
        print("; coll_recip[d] = min(127, round(4096 / d)) for d >= %d, else 0 (d = 0..%d)." % (MIN_D, COLL_R - 1))
        print("coll_src:")
        vals = [recip(d) for d in range(COLL_R)]
        for i in range(0, len(vals), 16):
            print("    .byte " + ", ".join("$%02x" % v for v in vals[i:i + 16]))
    elif cmd == "selftest":
        selftest()
    elif cmd in ("walks", "stuck", "gaps"):
        _main2(cmd)
