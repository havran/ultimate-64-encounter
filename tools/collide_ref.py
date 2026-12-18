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
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import view_ref as V  # tables, pillar_at

# keep in sync with src/collide.asm / src/world.asm
PLAYER_R = 56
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
            self.px = (self.px + V.SIN[self.heading] * speed) & 0xFFFFFF
            self.pz = (self.pz + V.SIN[self.heading + 64] * speed) & 0xFFFFFF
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
        print("coll_recip:")
        vals = [recip(d) for d in range(COLL_R)]
        for i in range(0, len(vals), 16):
            print("    .byte " + ", ".join("$%02x" % v for v in vals[i:i + 16]))
    elif cmd == "selftest":
        selftest()
