#!/usr/bin/env python3
"""Walk past one pillar at every heading, or turn on the spot, and measure how smoothly its
edges move (M2.4b walking, M2.4g turning).

Walking: for each heading (0..255 or a subset), each lateral offset of the pillar (view frame,
world units) and each direction (forward = joystick up, 6.4 units a tick; backward = down, 4 units
a tick), the player is moved tick by tick EXACTLY as the C64 does it (src/world.asm: 24 bit
position, += sin * speed, the 8 bit table sin/cos), forward from far to the near limit and
backward from near to far. Per tick the pillar's projected left edge, right edge, width and
half height are compared with the CONTINUOUS values (float maths on the exact 24 bit position,
no rounding at all):

  step error  = | change of the integer value - change of the continuous value |, px per tick
  reversal    = the integer value moves AGAINST the (monotone) direction of the continuous one
                (the continuous edge of a pillar approached on a straight line is monotone),
                reported as the number of such ticks and the largest backward move in px

The left/right edges are NOT clipped to the screen here; ticks where an edge is outside
-8..167 (off screen) are skipped for the edge numbers. A reversal counts only when the
continuous value itself moved by REV_MIN (0.5 px) or more that tick. The half height is compared only
while it is below the 72 row cap.

Usage:
  python -I tools/jitter_check.py [old|head|new] [heading_step] [walk|turn|nturn] [turn states]
JITTER_BAND="lo,hi" limits the turn mode to ticks of that true depth (units).
"nturn" (M2.5) = turn mode with the pillar 78..140 units away, counting only ticks with a true depth of
45..100 units (the near view). In walk mode the ticks are split by true depth: far (>= 80, as before
M2.5), near (45..80) and n100 (45..100).
"old" = the maths before M2.4b (dx, dz cut to 16 unit steps, tables by depth step, position
fraction ignored), "head" = the maths of M2.4f (integer heading only, 8 bit sine tables: runs
tools/view_ref.py with VIEWREF_OLD=1), "new" = tools/view_ref.py as it is now (M2.4g: heading
fraction, 16 bit sine tables; needs the tables in src/ or in the folder VIEWREF_SRC). The work is
split over all processors.

Mode "walk" (default). Reference "tab": the continuous values use the 8 bit sine table at the
integer heading, heading fraction 0 (the numbers of M2.4b..f). "new" is also run with reference
"true": the continuous values use 127 * sin of the exact angle (heading + fraction / 256) for
several heading fractions; the walk goes along the same angle (src/world.asm interpolates the
direction since M2.4g).

Mode "turn" (M2.4g): the player stands and turns at TURN_RATE a tick (src/world.asm: 8.8 heading,
187/256 a tick) to the right and to the left, one pillar at a random place (distance 120..1100
units, any angle, random position fraction, random start heading and fraction). Per tick both edges
(not clipped) are compared with the CONTINUOUS edge (float maths, sine amplitude 127 like the tables,
angle = heading + fraction / 256, no rounding), in "head" and "new" alike:
  step error = | change of the integer edge - change of the continuous edge |, px per tick
  reversal   = the integer edge moves against the continuous one (continuous step >= 0.5 px)
  stall      = the edge is within 40 px of the centre (x = 80), the continuous edge moves at least
               1 px and the integer edge does not move at all (the picture stands still)
  evenness   = the largest change of the integer step between two consecutive ticks whose
               continuous steps are equal within 0.3 px (a perfectly even turn: 0 or 1 px)
"""
import math
import os
import random
import sys

# the model must be chosen before view_ref is imported ("head" = M2.4f maths)
if len(sys.argv) > 1 and sys.argv[1] == "head":
    os.environ["VIEWREF_OLD"] = "1"
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import view_ref as V

SIN = V.SIN
MOVE_SPEED, BACK_SPEED = 13, 8
TURN_RATE = 187    # src/world.asm, 8.8 heading steps a tick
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


# M2.4h round 2: JITTER_OFFSET=-1 projects with the cached-terms base b = h + 1 and the signed view offset
# s = -256 + hf (the second case of the base policy, o = -1), 0 (default) with b = h and s = hf.
OFFS = int(os.environ.get("JITTER_OFFSET", "0"))


def project_new(pos, h, hf=0):
    pxh, pxl, pxf, pzh, pzl, pzf = pos
    if OFFS == -1:
        h, hf = (h + 1) & 255, hf - 256
    rx, rz = CX - pxh, CZ - pzh
    if abs(rx) > 4 or abs(rz) > 4:
        return None
    r = V.project(rx, rz, PPX, PPZ, pxl, pxf, pzl, pzf, h, hf)
    if r is None:
        return None
    return r[0], r[1], r[2]


def edges(depth, lat):
    """continuous left, right edge, width, half height (px / rows) of a pillar at (depth, lat),
    both in world units (the 127/128 scale of the tables is inside depth and lat)."""
    if depth <= 0:
        return None
    c = 140.0 * lat / depth
    w = 11200.0 / depth                       # 2 * 40 units * 140
    hh = 22400.0 / depth                      # 160 units * 140
    return 80 + c - w / 2, 80 + c + w / 2, w, hh


def true_values(px, pz, hx, hz, theta, ref):
    """continuous values; positions in units, theta = heading in steps (float). ref "tab": sine
    from the 8 bit table at the integer heading theta (the reference of M2.4b..f), "true":
    127 * sin of the exact angle (the tables' amplitude, no rounding)."""
    if ref == "tab":
        sin, cos = SIN[int(theta)], SIN[int(theta) + 64]
    else:
        a = 2 * math.pi * theta / 256
        sin, cos = 127 * math.sin(a), 127 * math.cos(a)
    dx, dz = hx - px, hz - pz
    return edges((dx * sin + dz * cos) / 128.0, (dx * cos - dz * sin) / 128.0)


def move_dir(h, hf, which):
    """sin, cos the walk uses: the integer heading (M2.4f) or, since M2.4g, interpolated with the
    heading fraction (src/world.asm: s + ((s[(h+1) and 255] - s[h]) * f >> 8), floor)."""
    if which == "newx":                 # test only: the exact sine (16 bit), no table rounding
        a = 2 * math.pi * (h + hf / 256.0) / 256
        return 127 * math.sin(a), 127 * math.cos(a)
    if which != "new":
        return SIN[h], SIN[h + 64]
    n = (h + 1) & 255
    ip = lambda a, b: SIN[a] + (((SIN[b] - SIN[a]) * hf) >> 8)
    return ip(h, n), ip(h + 64, n + 64)


def walk(which, heading, lat, direction, hf=0, ref="tab"):
    """List of (int_left, int_right, int_half, true_left, true_right, true_w, true_h)."""
    sin, cos = move_dir(heading, hf, which)
    hx, hz = CX * 256 + PPX, CZ * 256 + PPZ
    # start: depth 900 units (forward walk) / 100 units (backward walk) in front, lateral lat
    depth0 = 900.0 if direction > 0 else 100.0
    px = hx - (lat * cos + depth0 * sin) / 128.0
    pz = hz - (-lat * sin + depth0 * cos) / 128.0
    p24x, p24z = int(px * 256), int(pz * 256)           # 24 bit positions, 1/256 unit
    speed = MOVE_SPEED if direction > 0 else -BACK_SPEED
    theta = heading + (hf / 256.0 if (which in ("new", "newx") and ref == "true") else 0)
    out = []
    for _ in range(400):
        pxh, pxl, pxf = (p24x >> 16) & 255, (p24x >> 8) & 255, p24x & 255
        pzh, pzl, pzf = (p24z >> 16) & 255, (p24z >> 8) & 255, p24z & 255
        t = true_values(p24x / 256.0, p24z / 256.0, hx, hz, theta, ref)
        if t is None:
            break
        if which == "old":
            dx = (CX * 256 + PPX) - (pxh * 256 + pxl)
            dz = (CZ * 256 + PPZ) - (pzh * 256 + pzl)
            r = project_old(dx, dz, SIN[heading], SIN[heading + 64])
        else:
            r = project_new((pxh, pxl, pxf, pzh, pzl, pzf), heading, hf if which in ("new", "newx") else 0)
        if r is not None and -200 < r[0] < 360 and -200 < r[1] < 360:
            out.append((r[0], r[1], r[2], t[0], t[1], t[2], t[3]))
        elif out:
            break                                      # left the measured range
        p24x += int(sin * speed)
        p24z += int(cos * speed)
    return out


def _new_w():
    return {"edge_rev": 0, "edge_rev_n": 0, "edge_step": 0.0, "w_step": 0.0, "h_step": 0.0,
            "w_rev": 0, "ticks": 0}


# M2.5: the ticks are split by the TRUE depth (units, continuous value 11200 / width) of both
# samples: "far" = both >= 80 (the range of M2.4, comparable with the earlier numbers), "near" =
# both in 45..80 (new in M2.5), "n100" = both in 45..100 (the band the task names).
CLASSES = ("far", "near", "n100")


def _classes(da, db):
    lo, hi = min(da, db), max(da, db)
    out = []
    if lo >= 80:
        out.append("far")
    if lo >= 45 and hi < 80:
        out.append("near")
    if lo >= 45 and hi < 100:
        out.append("n100")
    return out


def analyse(which, step, hfs, ref, part, parts):
    ws = {c: _new_w() for c in CLASSES}
    wheres = {c: {} for c in CLASSES}
    for h in range(part * step, 256, step * parts):
        for hf in hfs:
            for lat in LATS:
                for direction in (1, -1):
                    seq = walk(which, h, lat, direction, hf, ref)
                    for i in range(1, len(seq)):
                        a, b = seq[i - 1], seq[i]
                        for cl in _classes(11200.0 / a[5], 11200.0 / b[5]):
                            _tick(ws[cl], wheres[cl], a, b, h, hf, lat, direction, i)
    return ws, wheres


def _tick(w, where, a, b, h, hf, lat, direction, i):
    if True:
        if True:
            if True:
                if True:
                    if True:
                        w["ticks"] += 1
                        for e, ia, ib, ta, tb in (("L", a[0], b[0], a[3], b[3]),
                                                  ("R", a[1], b[1], a[4], b[4])):
                            if not (-8 <= ia <= 167 and -8 <= ib <= 167):
                                continue              # edge off screen: nobody sees it
                            di, dt = ib - ia, tb - ta
                            err = abs(di - dt)
                            if err > w["edge_step"]:
                                w["edge_step"] = err
                                where["edge_step"] = (h, hf, lat, direction, i, e, di, round(dt, 2))
                            if di * dt < 0 and abs(dt) >= REV_MIN:
                                w["edge_rev_n"] += 1
                                if abs(di) > w["edge_rev"]:
                                    w["edge_rev"] = abs(di)
                                    where["edge_rev"] = (h, hf, lat, direction, i, e, di, round(dt, 2))
                        dwi = (b[1] - b[0]) - (a[1] - a[0])
                        dwt = b[5] - a[5]
                        if abs(dwi - dwt) > w["w_step"]:
                            w["w_step"] = abs(dwi - dwt)
                            where["w_step"] = (h, hf, lat, direction, i, dwi, round(dwt, 2))
                        if dwi * dwt < 0 and abs(dwt) >= REV_MIN:
                            w["w_rev"] += 1
                        if a[6] < 72 and b[6] < 72:
                            dhi, dht = b[2] - a[2], b[6] - a[6]
                            if abs(dhi - dht) > w["h_step"]:
                                w["h_step"] = abs(dhi - dht)
                                where["h_step"] = (h, hf, lat, direction, i, dhi, round(dht, 2))
    return w, where


def merge_walk(rs):
    w = {"edge_rev": 0, "edge_rev_n": 0, "edge_step": 0.0, "w_step": 0.0, "h_step": 0.0,
         "w_rev": 0, "ticks": 0}
    where = {}
    for pw, pwhere in rs:
        for k in ("edge_rev_n", "w_rev", "ticks"):
            w[k] += pw[k]
        for k in ("edge_rev", "edge_step", "w_step", "h_step"):
            if pw[k] > w[k] or (k not in where and pwhere.get(k)):
                w[k] = max(w[k], pw[k])
                where[k] = pwhere.get(k)
    return w, where


# ---- turning ----
def turn_run(which, seed, n_states, ticks=130, dist_lo=120.0, dist_hi=1100.0, band=None):
    """Stand and turn right and left; per state one pillar at a random place."""
    rnd = random.Random(seed)
    st = {"ticks": 0, "err_max": 0.0, "err_sum": 0.0, "rev_n": 0, "rev_max": 0, "stall_n": 0,
          "stall_den": 0, "spread_max": 0.0, "steps_n": 0, "w_err": 0.0}
    where = {}
    for _ in range(n_states):
        px = rnd.randrange(0x80 * 256, 0x81 * 256) * 256 + rnd.randrange(256)   # 24 bit, cell 128
        pz = rnd.randrange(0x80 * 256, 0x81 * 256) * 256 + rnd.randrange(256)
        dist, ang = rnd.uniform(dist_lo, dist_hi), rnd.uniform(0, 2 * math.pi)
        cxx = int(px / 256.0 + dist * math.sin(ang)) >> 8
        czz = int(pz / 256.0 + dist * math.cos(ang)) >> 8
        hx, hz = cxx * 256 + PPX, czz * 256 + PPZ    # view_ref puts the pillar at (PPX, PPZ)
        pxh, pxl, pxf = (px >> 16) & 255, (px >> 8) & 255, px & 255
        pzh, pzl, pzf = (pz >> 16) & 255, (pz >> 8) & 255, pz & 255
        rx, rz = cxx - pxh, czz - pzh
        if abs(rx) > 4 or abs(rz) > 4:
            continue
        phi = math.atan2(hx - px / 256.0, hz - pz / 256.0) * 256 / (2 * math.pi)
        for direction in (1, -1):
            h = int(phi - direction * rnd.uniform(0, 50)) & 255   # the pillar enters from the far side
            f = rnd.randrange(256)
            b = h
            prev = None
            prev_di = {}
            for t in range(ticks):
                # M2.4h: tables and player term use the base heading b, the view is rotated by o*256+f (signed)

                o = ((h - b + 128) & 255) - 128

                if o not in (0, -1):

                    b = (b + 2) & 255 if o in (1, 2) else (b - 2) & 255 if o in (-2, -3) else h

                    o = ((h - b + 128) & 255) - 128

                r = V.project(rx, rz, PPX, PPZ, pxl, pxf, pzl, pzf, b, o * 256 + f) if which == "new" else V.project(rx, rz, PPX, PPZ, pxl, pxf, pzl, pzf, h, 0)
                ang2 = 2 * math.pi * (h + f / 256.0) / 256    # continuous angle, in both models
                sin, cos = 127 * math.sin(ang2), 127 * math.cos(ang2)
                dx, dz = hx - px / 256.0, hz - pz / 256.0
                tv = edges((dx * sin + dz * cos) / 128.0, (dx * cos - dz * sin) / 128.0)
                cur = (r[0], r[1], tv[0], tv[1]) if (r is not None and tv is not None) else None
                if cur is not None and prev is not None:
                    for e in range(2):
                        ia, ib, ta, tb = prev[e], cur[e], prev[2 + e], cur[2 + e]
                        if not (-8 <= ia <= 167 and -8 <= ib <= 167):
                            prev_di.pop(e, None)
                            continue
                        if band is not None:
                            # true depth of the pillar from its continuous width (both samples)
                            wa, wb = prev[3] - prev[2], cur[3] - cur[2]
                            if wa <= 0 or wb <= 0 or not (band[0] <= 11200.0 / wa < band[1]
                                                          and band[0] <= 11200.0 / wb < band[1]):
                                prev_di.pop(e, None)
                                continue
                        di, dt = ib - ia, tb - ta
                        st["ticks"] += 1
                        err = abs(di - dt)
                        st["err_sum"] += err
                        if err > st["err_max"]:
                            st["err_max"] = err
                            where["err"] = (seed, direction, h, f, t, e, di, round(dt, 2))
                        if di * dt < 0 and abs(dt) >= REV_MIN:
                            st["rev_n"] += 1
                            st["rev_max"] = max(st["rev_max"], abs(di))
                        if abs(tb - 80) <= 40 and abs(dt) >= 1.0:
                            st["stall_den"] += 1
                            if di == 0:
                                st["stall_n"] += 1
                        pd = prev_di.get(e)
                        if pd is not None and abs(dt - pd[1]) <= 0.3:
                            st["steps_n"] += 1
                            st["spread_max"] = max(st["spread_max"], abs(di - pd[0]))
                        prev_di[e] = (di, dt)
                    dw = abs((cur[1] - cur[0]) - (prev[1] - prev[0]) - ((cur[3] - cur[2]) - (prev[3] - prev[2])))
                    st["w_err"] = max(st["w_err"], dw)
                else:
                    prev_di = {}
                prev = cur
                if direction > 0:
                    f += TURN_RATE
                    if f > 255:
                        f -= 256
                        h = (h + 1) & 255
                else:
                    f -= TURN_RATE
                    if f < 0:
                        f += 256
                        h = (h - 1) & 255
    return st, where


def merge_turn(rs):
    out = {"ticks": 0, "err_max": 0.0, "err_sum": 0.0, "rev_n": 0, "rev_max": 0, "stall_n": 0,
           "stall_den": 0, "spread_max": 0.0, "steps_n": 0, "w_err": 0.0}
    where = {}
    for st, wh in rs:
        for k in ("ticks", "err_sum", "rev_n", "stall_n", "stall_den", "steps_n"):
            out[k] += st[k]
        for k in ("err_max", "rev_max", "spread_max", "w_err"):
            if st[k] > out[k]:
                out[k] = st[k]
                if k == "err_max":
                    where["err"] = wh.get("err")
    return out, where


def _walk_part(args):
    return analyse(*args)


def _turn_part(args):
    return turn_run(*args)


if __name__ == "__main__":
    from multiprocessing import Pool
    which = sys.argv[1] if len(sys.argv) > 1 else "new"
    step = int(sys.argv[2]) if len(sys.argv) > 2 else 1
    mode = sys.argv[3] if len(sys.argv) > 3 else "walk"
    nstate = int(sys.argv[4]) if len(sys.argv) > 4 else 4000
    nproc = os.cpu_count() or 4
    if mode in ("turn", "nturn"):
        per = nstate // nproc
        # nturn (M2.5): the pillar 78..140 units away, only ticks with a true depth of 45..100 units
        extra = (130, 78.0, 140.0, (45.0, 100.0)) if mode == "nturn" else ()
        if mode == "turn" and os.environ.get("JITTER_BAND"):    # e.g. "80,1e9": only ticks of that true depth
            lo, hi = os.environ["JITTER_BAND"].split(",")
            dlo, dhi = os.environ.get("JITTER_DIST", "120,1100").split(",")    # M2.7: far pillars, e.g. "1000,1900"
            extra = (130, float(dlo), float(dhi), (float(lo), float(hi)))
        with Pool(nproc) as pool:
            rs = pool.map(_turn_part, [(which, 1000 + i, per) + extra for i in range(nproc)])
        st, wh = merge_turn(rs)
        print("model", which, "turn, states", per * nproc, "x 2 directions, edge steps measured", st["ticks"])
        print("  edge step error vs continuous (px/tick): max %.2f at %s, mean %.3f"
              % (st["err_max"], wh.get("err"), st["err_sum"] / max(1, st["ticks"])))
        print("  edge reversals: %d steps, largest backward move %d px" % (st["rev_n"], st["rev_max"]))
        print("  stall (edge within 40 px of the centre, continuous step >= 1 px, integer edge does not move): "
              "%d of %d = %.1f %%" % (st["stall_n"], st["stall_den"], 100.0 * st["stall_n"] / max(1, st["stall_den"])))
        print("  evenness: largest change of the step between two ticks of equal continuous speed: %.0f px (%d pairs)"
              % (st["spread_max"], st["steps_n"]))
        print("  width step error max %.2f px" % st["w_err"])
    else:
        if which == "new":
            runs = (("tab", (0,)), ("true", (0, 37, 90, 140, 200, 255)))
        else:
            runs = (("tab", (0,)),)
            if which == "head":
                runs += (("true", (0,)),)
        for ref, hfs in runs:
            with Pool(nproc) as pool:
                rs = pool.map(_walk_part, [(which, step, hfs, ref, i, nproc) for i in range(nproc)])
            for cl in CLASSES:
                w, where = merge_walk([(pw[cl], pwh[cl]) for pw, pwh in rs])
                print("model", which, "reference", ref, "heading fractions", hfs, "heading step", step,
                      "depth class", cl, "ticks measured", w["ticks"])
                print("  edge step error (px/tick, integer change vs continuous change): max %.2f at %s"
                      % (w["edge_step"], where.get("edge_step")))
                print("  edge reversals: %d ticks, largest backward move %d px at %s"
                      % (w["edge_rev_n"], w["edge_rev"], where.get("edge_rev")))
                print("  width step error max %.2f at %s, width reversals %d"
                      % (w["w_step"], where.get("w_step"), w["w_rev"]))
                print("  half height step error max %.2f at %s" % (w["h_step"], where.get("h_step")))
