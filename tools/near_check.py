#!/usr/bin/env python3
"""M2.5: does a pillar vanish while a part of it is still on screen? Exact geometry against
tools/view_ref.py (project() plus the arc cull of src/cullarc.inc).

One state = one pillar and one player position: the player-to-pillar vector has a length r (units,
mostly 76..140: the collision keeps the player at least COLL_R = 80 from a pillar centre, see
"near_min" below) and a random direction, the true view heading is b + s / 256 (b = base heading of
the cached terms, s = o * 256 + hf, o = 0 or -1, hf = 0..255: both base offsets of M2.4h), the player
position has a random fraction (24 bit, 1/256 unit). Exact picture (billboard, as the code draws it:
a pillar is a rectangle 80 units wide, focal length 140 px, 160 px wide view, x = 80 + 140 * lat / depth):
left = 80 + 140 (lat - 40) / depth, right = 80 + 140 (lat + 40) / depth, depth > 0. The visible part is
min(160, right) - max(0, left) px. The C64 side: V.project() (all culls, n = -1..4) and the arc table.

Counts per run: states, pillars with a visible part >= 1 px that the C64 does not draw ("missing",
the figure that must be 0), with a part of 0.5..1 px, with a part below 0.5 px (rounding at the screen
edge), and which stage dropped them (near limit / lateral cull / arc cull / clip). Edge error: for states
drawn by both, the largest difference of the left / right pixel column against the ideal columns of the
exact geometry (ceil(left - 0.5), floor(right - 0.5)), also against the same geometry scaled by 127 / 128
(the amplitude of the sine tables: the quantisation only).

Usage: python -I tools/near_check.py STATES [new|old] [seed] [near_min] [arcfile]
  "old" = NEAR_D 5, the arc file of the old limit (arcfile argument), for the comparison.
The work is split over all processors.
"""
import math
import os
import random
import re
import sys
from multiprocessing import Pool

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import view_ref as V


def load_arc(path):
    text = open(path).read()
    def part(label):
        p = text.split(label + ":\n")[1]
        return [int(v, 16) for v in re.findall(r"\$([0-9a-fA-F]{2})", p)][:225]
    return part("arc_start"), part("arc_len")


def run(args):
    n, mode, seed, near_min, arcfile = args
    if mode == "old":
        V.NEAR_D = 5
    st, ln = load_arc(arcfile)
    rnd = random.Random(seed)
    cnt = dict(states=0, vis1=0, vis05=0, vis0=0, miss1=0, miss05=0, miss0=0, drawn=0,
               by_near=0, by_lat=0, by_arc=0, by_clip=0, by_other=0, asserts=0,
               edge_max=0.0, edge_max_scaled=0.0, edge_gt1=0, edge_gt2=0, n_hist={}, min_vis_depth=1e9,
               min_vis_depth_c64=1e9)
    worst = {}
    sin, cos, hypot = math.sin, math.cos, math.hypot
    k = 2 * math.pi / 256
    for _ in range(n):
        cnt["states"] += 1
        b = rnd.randrange(256)
        o = rnd.choice((0, -1))
        hf = rnd.randrange(256)
        s_off = o * 256 + hf
        theta = b + s_off / 256.0
        u = rnd.random()
        r = rnd.uniform(near_min - 3, 140) if u < 0.7 else rnd.uniform(140, 320) if u < 0.92 else rnd.uniform(320, 700)
        if rnd.random() < 0.85:
            ang = (theta * k) + math.radians(rnd.uniform(-100, 100))
        else:
            ang = rnd.uniform(0, 2 * math.pi)
        ppx, ppz = rnd.randint(64, 191), rnd.randint(64, 191)
        cx0 = cz0 = 1000 + rnd.randrange(100)
        # the player-to-pillar vector (vx, vz): heading 0 looks along +Z, 64 along +X
        vx, vz = r * sin(ang), r * cos(ang)
        qx = (cx0 * 256 + ppx) - vx     # player position (units, float)
        qz = (cz0 * 256 + ppz) - vz
        p24x, p24z = int(math.floor(qx * 256)), int(math.floor(qz * 256))
        pxh, pxl, pxf = (p24x >> 16) & 255, (p24x >> 8) & 255, p24x & 255
        pzh, pzl, pzf = (p24z >> 16) & 255, (p24z >> 8) & 255, p24z & 255
        rx, rz = cx0 - (p24x >> 16), cz0 - (p24z >> 16)
        if abs(rx) > 4 or abs(rz) > 4:
            continue
        # exact geometry of the quantised position
        dx = (cx0 * 256 + ppx) - p24x / 256.0
        dz = (cz0 * 256 + ppz) - p24z / 256.0
        a = theta * k
        sa, ca = sin(a), cos(a)
        depth = dx * sa + dz * ca
        lat = dx * ca - dz * sa
        if depth <= 0:
            continue
        left = 80 + 140 * (lat - 40) / depth
        right = 80 + 140 * (lat + 40) / depth
        ov = min(160.0, right) - max(0.0, left)
        # C64 side
        try:
            res = V.project(rx, rz, ppx, ppz, pxl, pxf, pzl, pzf, b, s_off)
        except AssertionError:
            cnt["asserts"] += 1
            worst["assert"] = (rx, rz, ppx, ppz, pxl, pxf, pzl, pzf, b, s_off)
            continue
        ci = (rz + 7) * 15 + rx + 7   # M2.7: 15 x 15 table
        arc_ok = ((b - st[ci]) & 255) <= ln[ci]
        drawn = False
        if res is not None and arc_ok:
            l64, r64 = res[0], res[1]
            if not (r64 < 0 or l64 > 159):
                drawn = True
        if ov >= 1.0:
            cnt["vis1"] += 1
        elif ov >= 0.5:
            cnt["vis05"] += 1
        elif ov > 0.0:
            cnt["vis0"] += 1
        if ov > 0.0 and depth < cnt["min_vis_depth"]:
            cnt["min_vis_depth"] = depth
        if drawn:
            cnt["drawn"] += 1
            dcl = int(min(depth, 200) // 16)
            cnt["n_hist"][dcl] = cnt["n_hist"].get(dcl, 0) + 1
            if depth < cnt["min_vis_depth_c64"]:
                cnt["min_vis_depth_c64"] = depth
            if -8 <= left <= 167 and -8 <= right <= 167:
                fl, fr = math.ceil(left - 0.5), math.floor(right - 0.5)
                e = max(abs(res[0] - fl), abs(res[1] - fr))
                if e > cnt["edge_max"]:
                    cnt["edge_max"] = e
                    worst["edge"] = (e, depth, lat, rx, rz, ppx, ppz, pxl, pxf, pzl, pzf, b, s_off)
                if e > 1:
                    cnt["edge_gt1"] += 1
                if e > 2:
                    cnt["edge_gt2"] += 1
                sc = 127 / 128.0
                dd, ll = depth * sc, lat * sc
                fl2 = math.ceil(80 + 140 * (ll - 40) / dd - 0.5)
                fr2 = math.floor(80 + 140 * (ll + 40) / dd - 0.5)
                e2 = max(abs(res[0] - fl2), abs(res[1] - fr2))
                if e2 > cnt["edge_max_scaled"]:
                    cnt["edge_max_scaled"] = e2
                    worst["edge_scaled"] = (e2, depth, lat, rx, rz, ppx, ppz, pxl, pxf, pzl, pzf, b, s_off)
        elif ov > 0.0:
            kind = "miss1" if ov >= 1.0 else "miss05" if ov >= 0.5 else "miss0"
            cnt[kind] += 1
            if ov >= 1.0:
                if not arc_ok:
                    cnt["by_arc"] += 1
                elif res is None:
                    if depth * 127 / 128 < V.NEAR_D * 16 + 2:
                        cnt["by_near"] += 1
                    else:
                        cnt["by_lat"] += 1
                else:
                    cnt["by_clip"] += 1
                worst["miss"] = (ov, depth, lat, rx, rz, ppx, ppz, pxl, pxf, pzl, pzf, b, s_off, arc_ok, res is None)
    return cnt, worst


def merge(rs):
    tot = None
    worst = {}
    for c, w in rs:
        if tot is None:
            tot = c
            worst = dict(w)
            continue
        for key, v in c.items():
            if key == "n_hist":
                for kk, vv in v.items():
                    tot[key][kk] = tot[key].get(kk, 0) + vv
            elif key in ("edge_max", "edge_max_scaled"):
                tot[key] = max(tot[key], v)
            elif key in ("min_vis_depth", "min_vis_depth_c64"):
                tot[key] = min(tot[key], v)
            else:
                tot[key] += v
        for key, v in w.items():
            if key not in worst or (key.startswith("edge") and v[0] > worst[key][0]):
                worst[key] = v
    return tot, worst


if __name__ == "__main__":
    total = int(sys.argv[1])
    mode = sys.argv[2] if len(sys.argv) > 2 else "new"
    seed = int(sys.argv[3]) if len(sys.argv) > 3 else 1
    near_min = float(sys.argv[4]) if len(sys.argv) > 4 else 79.0
    arcfile = sys.argv[5] if len(sys.argv) > 5 else os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "src", "cullarc.inc")
    nproc = os.cpu_count() or 4
    per = total // nproc
    with Pool(nproc) as pool:
        rs = pool.map(run, [(per, mode, seed * 1000 + i, near_min, arcfile) for i in range(nproc)])
    tot, worst = merge(rs)
    print("mode", mode, "near_min", near_min, "arc", os.path.basename(arcfile))
    print("states %d (valid %d), asserts %d" % (per * nproc, tot["states"], tot["asserts"]))
    print("visible part >= 1 px: %d, 0.5..1 px: %d, below 0.5 px: %d; drawn by the C64: %d"
          % (tot["vis1"], tot["vis05"], tot["vis0"], tot["drawn"]))
    print("MISSING: >= 1 px %d (arc %d, near-limit %d, lateral/other %d, clip %d), 0.5..1 px %d, < 0.5 px %d"
          % (tot["miss1"], tot["by_arc"], tot["by_near"], tot["by_lat"], tot["by_clip"], tot["miss05"], tot["miss0"]))
    print("smallest visible depth (exact): %.2f units; smallest drawn depth: %.2f" % (tot["min_vis_depth"], tot["min_vis_depth_c64"]))
    print("edge error vs exact: max %.0f px (> 1 px: %d, > 2 px: %d); vs the 127/128 scaled geometry: max %.0f px"
          % (tot["edge_max"], tot["edge_gt1"], tot["edge_gt2"], tot["edge_max_scaled"]))
    for k2, v in sorted(worst.items()):
        print(" worst", k2, v)
