#!/usr/bin/env python3
"""M2.7: far pillars at view radius 7 (about 1800 units). Does a pillar vanish while a part of it is
still on screen, does the C64 draw one that is not there (wrapped 16 bit sums), how large is the edge
error? Exact geometry against tools/view_ref.py (project() plus the arc cull of src/cullarc.inc and the
window of the radius, WIN_W). Same method and counters as tools/near_check.py, other distances.

One state = one pillar and one player position: the player-to-pillar vector has length r (units) and a
random direction (85 % within 45 degrees of the view direction, 15 % anywhere), the view heading is
b + s / 256 (b the base heading of the cached terms, s = o * 256 + hf, o = 0 or -1: both offsets of M2.4h),
the player position has a random fraction (24 bit). Exact picture: left = 80 + 140 (lat - 40) / depth,
right = 80 + 140 (lat + 40) / depth, visible part = min(160, right) - max(0, left) px.

r mix: 20 % 78..400, 60 % 400..CHOSEN (1792 = 7 cells), 20 % CHOSEN..2400 (beyond the chosen distance,
where the window ends and 16 bit sums wrap: only "ghost" counts matter there).
Counters: missing = visible part >= 1 px, r <= CHOSEN, not drawn (split: window = the cell is outside the
radius 7 window, arc, lateral/near, clip); ghost = drawn although the exact geometry has the pillar behind
the player or more than 3 px off the screen (a wrapped value); edge error as in near_check.py.

Usage: python -I tools/far_check.py STATES [seed] [chosen] [radius] [arcfile]   (all processors)
"""
import math
import os
import random
import re
import sys
from multiprocessing import Pool

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
os.environ.setdefault("VIEWREF_R", "7")
import view_ref as V

ARCFILE = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "src", "cullarc.inc")


def load_arc(path):
    text = open(path).read()
    def part(label):
        p = text.split(label + ":\n")[1]
        return [int(v, 16) for v in re.findall(r"\$([0-9a-fA-F]{2})", p)][:225]
    return part("arc_start"), part("arc_len")


def in_window(rx, rz, radius):
    if abs(rx) > radius or abs(rz) > radius:
        return False
    return abs(rx) <= V.WIN_W[radius][abs(rz)]


def run(args):
    n, seed, chosen, radius, arcfile = args
    st, ln = load_arc(arcfile)
    rnd = random.Random(seed)
    cnt = dict(states=0, vis1=0, drawn=0, miss1=0, miss_win=0, miss_arc=0, miss_lat=0, miss_clip=0, miss_near=0,
               ghost=0, ghost_far=0, asserts=0, edge_max=0.0, edge_gt1=0, edge_gt2=0, vis_far=0, miss_far=0,
               n_hist={}, max_depth_drawn=0.0)
    worst = {}
    sin, cos = math.sin, math.cos
    k = 2 * math.pi / 256
    for _ in range(n):
        cnt["states"] += 1
        b = rnd.randrange(256)
        o = rnd.choice((0, -1))
        hf = rnd.randrange(256)
        s_off = o * 256 + hf
        theta = b + s_off / 256.0
        u = rnd.random()
        if u < 0.2:
            r = rnd.uniform(78, 400)
        elif u < 0.8:
            r = rnd.uniform(400, chosen)
        else:
            r = rnd.uniform(chosen, 2400)
        if rnd.random() < 0.85:
            ang = theta * k + math.radians(rnd.uniform(-45, 45))
        else:
            ang = rnd.uniform(0, 2 * math.pi)
        ppx, ppz = rnd.randint(64, 191), rnd.randint(64, 191)
        cx0 = cz0 = 1000 + rnd.randrange(100)
        vx, vz = r * sin(ang), r * cos(ang)
        qx = (cx0 * 256 + ppx) - vx
        qz = (cz0 * 256 + ppz) - vz
        p24x, p24z = int(math.floor(qx * 256)), int(math.floor(qz * 256))
        pxh, pxl, pxf = (p24x >> 16) & 255, (p24x >> 8) & 255, p24x & 255
        pzh, pzl, pzf = (p24z >> 16) & 255, (p24z >> 8) & 255, p24z & 255
        rx, rz = cx0 - (p24x >> 16), cz0 - (p24z >> 16)
        if abs(rx) > 7 or abs(rz) > 7:
            continue                       # more than 7 cells away: beyond every window
        dx = (cx0 * 256 + ppx) - p24x / 256.0
        dz = (cz0 * 256 + ppz) - p24z / 256.0
        rr = math.hypot(dx, dz)
        a = theta * k
        sa, ca = sin(a), cos(a)
        depth = dx * sa + dz * ca
        lat = dx * ca - dz * sa
        far = rr > chosen
        if depth > 0:
            left = 80 + 140 * (lat - 40) / depth
            right = 80 + 140 * (lat + 40) / depth
            ov = min(160.0, right) - max(0.0, left)
        else:
            left = right = 0.0
            ov = -1e9
        drawn = False
        res = None
        arc_ok = False
        win_ok = in_window(rx, rz, radius)
        if win_ok:
            try:
                res = V.project(rx, rz, ppx, ppz, pxl, pxf, pzl, pzf, b, s_off)
            except AssertionError:
                cnt["asserts"] += 1
                worst["assert"] = (rx, rz, ppx, ppz, pxl, pxf, pzl, pzf, b, s_off)
                continue
            ci = (rz + 7) * 15 + rx + 7
            arc_ok = ((b - st[ci]) & 255) <= ln[ci]
            if res is not None and arc_ok and not (res[1] < 0 or res[0] > 159):
                drawn = True
        if ov >= 1.0:
            if far:
                cnt["vis_far"] += 1
            else:
                cnt["vis1"] += 1
        if drawn:
            cnt["drawn"] += 1
            if depth > cnt["max_depth_drawn"]:
                cnt["max_depth_drawn"] = depth
            if depth <= 0 or ov < -3.0:
                kind = "ghost_far" if far else "ghost"
                cnt[kind] += 1
                worst[kind] = (depth, lat, ov, rx, rz, ppx, ppz, pxl, pxf, pzl, pzf, b, s_off, res)
            dcl = int(min(depth, 2400) // 100)
            cnt["n_hist"][dcl] = cnt["n_hist"].get(dcl, 0) + 1
            if depth > 0 and -8 <= left <= 167 and -8 <= right <= 167:
                fl, fr = math.ceil(left - 0.5), math.floor(right - 0.5)
                e = max(abs(res[0] - fl), abs(res[1] - fr))
                if e > cnt["edge_max"]:
                    cnt["edge_max"] = e
                    worst["edge"] = (e, depth, lat, rx, rz, ppx, ppz, pxl, pxf, pzl, pzf, b, s_off)
                if e > 1:
                    cnt["edge_gt1"] += 1
                if e > 2:
                    cnt["edge_gt2"] += 1
        elif ov >= 1.0:
            if far:
                cnt["miss_far"] += 1
                continue
            cnt["miss1"] += 1
            if not win_ok:
                cnt["miss_win"] += 1
                kind = "miss_win"
            elif not arc_ok:
                cnt["miss_arc"] += 1
                kind = "miss_arc"
            elif res is None:
                if depth * 127 / 128 < V.NEAR_D * 16 + 2:
                    cnt["miss_near"] += 1
                    kind = "miss_near"
                else:
                    cnt["miss_lat"] += 1
                    kind = "miss_lat"
            else:
                cnt["miss_clip"] += 1
                kind = "miss_clip"
            worst[kind] = (ov, depth, lat, rr, rx, rz, ppx, ppz, pxl, pxf, pzl, pzf, b, s_off)
    return cnt, worst


def merge(rs):
    tot, worst = None, {}
    for c, w in rs:
        if tot is None:
            tot, worst = c, dict(w)
            continue
        for key, v in c.items():
            if key == "n_hist":
                for kk, vv in v.items():
                    tot[key][kk] = tot[key].get(kk, 0) + vv
            elif key in ("edge_max", "max_depth_drawn"):
                tot[key] = max(tot[key], v)
            else:
                tot[key] += v
        for key, v in w.items():
            if key not in worst or (key == "edge" and v[0] > worst[key][0]):
                worst[key] = v
    return tot, worst


if __name__ == "__main__":
    total = int(sys.argv[1])
    seed = int(sys.argv[2]) if len(sys.argv) > 2 else 1
    chosen = float(sys.argv[3]) if len(sys.argv) > 3 else 1792.0
    radius = int(sys.argv[4]) if len(sys.argv) > 4 else 7
    arcfile = sys.argv[5] if len(sys.argv) > 5 else ARCFILE
    nproc = os.cpu_count() or 4
    per = total // nproc
    with Pool(nproc) as pool:
        rs = pool.map(run, [(per, seed * 1000 + i, chosen, radius, arcfile) for i in range(nproc)])
    tot, worst = merge(rs)
    print("radius", radius, "chosen distance", chosen, "arc", os.path.basename(arcfile))
    print("states %d (valid %d), asserts %d" % (per * nproc, tot["states"], tot["asserts"]))
    print("visible >= 1 px within the chosen distance: %d, beyond: %d; drawn by the C64: %d (deepest %.0f units)"
          % (tot["vis1"], tot["vis_far"], tot["drawn"], tot["max_depth_drawn"]))
    print("MISSING within the chosen distance: %d (window %d, arc %d, near %d, lateral %d, clip %d); beyond it (not required): %d"
          % (tot["miss1"], tot["miss_win"], tot["miss_arc"], tot["miss_near"], tot["miss_lat"], tot["miss_clip"], tot["miss_far"]))
    print("GHOSTS (drawn, but behind the player or > 3 px off the screen): within %d, beyond %d" % (tot["ghost"], tot["ghost_far"]))
    print("edge error vs exact: max %.0f px (> 1 px: %d, > 2 px: %d)" % (tot["edge_max"], tot["edge_gt1"], tot["edge_gt2"]))
    for k2, v in sorted(worst.items()):
        print(" worst", k2, v)
