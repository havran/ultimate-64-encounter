#!/usr/bin/env python3
"""Walk past one pillar at every heading and measure how smoothly its edges move (M2.4b).

For each heading (0..255 or a subset), each lateral offset of the pillar (view frame, world
units) and each direction (forward = joystick up, 6.4 units a tick; backward = down, 4 units
a tick), the player is moved tick by tick EXACTLY as the C64 does it (src/world.asm: 24 bit
position, += sin * speed, the 8 bit table sin/cos), forward from far to the near limit and
backward from near to far. Per tick the pillar's projected left edge, right edge, width and
half height are compared with the CONTINUOUS values (float maths on the exact 24 bit position
and the same sin/cos table, no rounding at all):

  step error  = | change of the integer value - change of the continuous value |, px per tick
  reversal    = the integer value moves AGAINST the (monotone) direction of the continuous one
                (the continuous edge of a pillar approached on a straight line is monotone),
                reported as the number of such ticks and the largest backward move in px

The left/right edges are NOT clipped to the screen here; ticks where an edge is outside
-8..167 (off screen) are skipped for the edge numbers. A reversal counts only when the
continuous value itself moved by REV_MIN (0.5 px) or more that tick. The half height is compared only
while it is below the 72 row cap. Usage:
  python -I tools/jitter_check.py [old|new] [heading_step]
"old" = the maths before M2.4b (dx, dz cut to 16 unit steps, tables by depth step, position
fraction ignored), "new" = tools/view_ref.py project() (needs the tables in src/ or in the
folder VIEWREF_SRC).
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import view_ref as V

SIN = V.SIN
MOVE_SPEED, BACK_SPEED = 13, 8
REV_MIN = 0.5      # a reversal counts when the continuous value moved at least this much (px)
LATS = (0, 40, 120, 250)          # lateral offset of the pillar centre, view frame, units
CX, CZ, PPX, PPZ = 128, 128, 128, 128   # the pillar: centre of cell (128, 128)


# ---- the old (M2.4) maths: dx, dz truncated to 16 unit steps, tables by depth step d ----
def _old_tables():
    near_d, focal, half_w, half_h = 5, 35, 40, 160
    rnd = lambda x: int(x + 0.5)
    rcp, lbase, wm1, half = [], [], [], []
    for d in range(128):
        dd = max(d, near_d)
        rcp.append(min(255, rnd(focal * 4 * 8 / dd)))
        w = max(1, rnd(2 * half_w * focal * 4 / (16.0 * dd)))
        wm1.append(w - 1)
        lbase.append(80 - (w >> 1))
        half.append(min(72, max(1, rnd(half_h * focal * 8 / (16.0 * dd)))))
    return rcp, lbase, wm1, half


OLD = _old_tables()


def project_old(dx, dz, sin, cos):
    """dx, dz = pillar - player integer position (units). Returns (left, right, half) or None."""
    rcp, lbase, wm1, half = OLD
    dx8, dz8 = dx >> 4, dz >> 4
    depth = dx8 * sin + dz8 * cos
    if not 0 <= depth <= 16383:
        return None
    d = depth >> 7
    if d < 5:
        return None
    lateral = dx8 * cos - dz8 * sin
    if not -16384 <= lateral <= 16383:
        return None
    lat = lateral >> 7
    off = (lat * rcp[d]) >> 3
    left = off + lbase[d]
    return left, left + wm1[d], half[d]


def project_new(pos, sin, cos):
    pxh, pxl, pxf, pzh, pzl, pzf = pos
    rx, rz = CX - pxh, CZ - pzh
    if abs(rx) > 4 or abs(rz) > 4:
        return None
    r = V.project(rx, rz, PPX, PPZ, pxl, pxf, pzl, pzf, sin, cos)
    if r is None:
        return None
    return r[0], r[1], r[2]


def true_values(px, pz, hx, hz, h):
    """continuous left, right edge, width, half height (px / rows); positions in units."""
    sin, cos = SIN[h], SIN[h + 64]
    dx, dz = hx - px, hz - pz
    depth = (dx * sin + dz * cos) / 128.0     # units, same scale as the tables (/128)
    lat = (dx * cos - dz * sin) / 128.0
    if depth <= 0:
        return None
    c = 140.0 * lat / depth
    w = 11200.0 / depth                       # 2 * 40 units * 140
    hh = 22400.0 / depth                      # 160 units * 140
    return 80 + c - w / 2, 80 + c + w / 2, w, hh


def walk(which, heading, lat, direction):
    """List of (int_left, int_right, int_half, true_left, true_right, true_w, true_h)."""
    sin, cos = SIN[heading], SIN[heading + 64]
    hx, hz = CX * 256 + PPX, CZ * 256 + PPZ
    # start: depth 900 units (forward walk) / 100 units (backward walk) in front, lateral lat
    depth0 = 900.0 if direction > 0 else 100.0
    px = hx - (lat * cos + depth0 * sin) / 128.0
    pz = hz - (-lat * sin + depth0 * cos) / 128.0
    p24x, p24z = int(px * 256), int(pz * 256)           # 24 bit positions, 1/256 unit
    speed = MOVE_SPEED if direction > 0 else -BACK_SPEED
    out = []
    for _ in range(400):
        pxh, pxl, pxf = (p24x >> 16) & 255, (p24x >> 8) & 255, p24x & 255
        pzh, pzl, pzf = (p24z >> 16) & 255, (p24z >> 8) & 255, p24z & 255
        t = true_values(p24x / 256.0, p24z / 256.0, hx, hz, heading)
        if t is None:
            break
        if which == "old":
            dx = (CX * 256 + PPX) - (pxh * 256 + pxl)
            dz = (CZ * 256 + PPZ) - (pzh * 256 + pzl)
            r = project_old(dx, dz, sin, cos)
        else:
            r = project_new((pxh, pxl, pxf, pzh, pzl, pzf), sin, cos)
        if r is not None and -200 < r[0] < 360 and -200 < r[1] < 360:
            out.append((r[0], r[1], r[2], t[0], t[1], t[2], t[3]))
        elif out:
            break                                      # left the measured range
        p24x += sin * speed
        p24z += cos * speed
    return out


def analyse(which, step):
    w = {"edge_rev": 0, "edge_rev_n": 0, "edge_step": 0.0, "w_step": 0.0, "h_step": 0.0,
         "w_rev": 0, "ticks": 0}
    where = {}
    for h in range(0, 256, step):
        for lat in LATS:
            for direction in (1, -1):
                seq = walk(which, h, lat, direction)
                for i in range(1, len(seq)):
                    a, b = seq[i - 1], seq[i]
                    w["ticks"] += 1
                    for e, ia, ib, ta, tb in (("L", a[0], b[0], a[3], b[3]),
                                              ("R", a[1], b[1], a[4], b[4])):
                        if not (-8 <= ia <= 167 and -8 <= ib <= 167):
                            continue              # edge off screen: nobody sees it
                        di, dt = ib - ia, tb - ta
                        err = abs(di - dt)
                        if err > w["edge_step"]:
                            w["edge_step"] = err
                            where["edge_step"] = (h, lat, direction, i, e, di, round(dt, 2))
                        if di * dt < 0 and abs(dt) >= REV_MIN:
                            w["edge_rev_n"] += 1
                            if abs(di) > w["edge_rev"]:
                                w["edge_rev"] = abs(di)
                                where["edge_rev"] = (h, lat, direction, i, e, di, round(dt, 2))
                    dwi = (b[1] - b[0]) - (a[1] - a[0])
                    dwt = b[5] - a[5]
                    if abs(dwi - dwt) > w["w_step"]:
                        w["w_step"] = abs(dwi - dwt)
                        where["w_step"] = (h, lat, direction, i, dwi, round(dwt, 2))
                    if dwi * dwt < 0 and abs(dwt) >= REV_MIN:
                        w["w_rev"] += 1
                    if a[6] < 72 and b[6] < 72:
                        dhi, dht = b[2] - a[2], b[6] - a[6]
                        if abs(dhi - dht) > w["h_step"]:
                            w["h_step"] = abs(dhi - dht)
                            where["h_step"] = (h, lat, direction, i, dhi, round(dht, 2))
    return w, where


if __name__ == "__main__":
    which = sys.argv[1] if len(sys.argv) > 1 else "new"
    step = int(sys.argv[2]) if len(sys.argv) > 2 else 1
    w, where = analyse(which, step)
    print("model", which, "heading step", step, "ticks measured", w["ticks"])
    print("  edge step error (px/tick, integer change vs continuous change): max %.2f at %s"
          % (w["edge_step"], where.get("edge_step")))
    print("  edge reversals: %d ticks, largest backward move %d px at %s"
          % (w["edge_rev_n"], w["edge_rev"], where.get("edge_rev")))
    print("  width step error max %.2f at %s, width reversals %d"
          % (w["w_step"], where.get("w_step"), w["w_rev"]))
    print("  half height step error max %.2f at %s" % (w["h_step"], where.get("h_step")))
