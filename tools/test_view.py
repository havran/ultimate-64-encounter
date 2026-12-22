"""Compare the picture of the game with the Python reference, byte for byte, in ue2emu.

    python build.py
    python tools/test_view.py [--pictures <folder>]

Four machines at once (PAL and NTSC, 1 MHz and 6 MHz turbo): walks about with the joystick, stops,
reads the player's place and both view screens, and draws the same place with tools/view_ref.py.
Checked in each state: number of pillars, the 9 x 40 characters of the top half in both buffers,
the bottom half (the same characters mirrored) and the combined characters, plain and flipped.
"""
import argparse
import concurrent.futures
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import emu

MOVES = (None, ("up", 700), ("up+left", 900), ("right", 400), ("up+right", 1300), ("down", 500),
         ("up+left", 1700), ("left", 300), ("up", 1500), ("up+right", 800), ("left", 200), ("up", 400),
         ("right", 700), ("up+left", 600), ("up", 900), ("right", 250), ("up+right", 500), ("left", 900),
         ("up", 600), ("down+left", 700), ("right", 350), ("up", 1100), ("left", 150), ("up+left", 400))
CHARSET, FLIPPED = 0xe800, 0xe000


def reference(place, buffer, radius):
    out = subprocess.run([sys.executable, "-I", os.path.join(emu.ROOT, "tools", "view_ref.py")]
                         + [str(v) for v in place[:7] + [buffer] + place[7:]], check=True, capture_output=True,
                         text=True, env=dict(os.environ, VIEWREF_R=str(radius))).stdout
    rows = [bytes.fromhex(r) for r in re.findall(r"^row\d+ (\w+)", out, re.M)]
    combined = {int(c, 16): bytes.fromhex(b) for c, b in re.findall(r"^comb (\w+) (\w+)", out, re.M)}
    return int(re.search(r"^count (\d+)", out, re.M)[1]), rows, combined


def differ(a, b):
    return sum(x != y for x, y in zip(a, b)) + abs(len(a) - len(b))


def play(ntsc, turbo, pictures):
    name = "%s %d MHz" % ("NTSC" if ntsc else "PAL", 6 if turbo else 1)
    lab = emu.labels("encounter")
    lines, bad, most, combined_seen = [], 0, 0, 0
    with emu.Ultimate(ntsc, turbo) as m:
        m.run("encounter")
        m.cmd("wait 9000")
        radius, mhz, is_ntsc = (m.read(lab[n])[0] for n in ("view_r", "cpu_mhz", "video_ntsc"))
        if (radius, bool(is_ntsc)) != (7 if turbo else 4, ntsc) or (mhz > 1) != turbo:
            return name, 1, ["wrong machine: view radius %d, %d MHz, ntsc %d" % (radius, mhz, is_ntsc)]
        for n, move in enumerate(MOVES):
            if move:
                m.cmd("joy 2 %s %d" % move)
            m.cmd("wait 300")
            p = m.read(0xe0, 7)     # PX_F PX_L PX_H PZ_F PZ_L PZ_H HEAD_F
            place = [p[2], p[1], p[5], p[4], m.read(lab["heading"])[0], p[0], p[3], p[6], m.read(lab["bv_head"])[0]]
            shown = m.read(lab["DL_COUNT"])[0]
            wrong = []
            for buffer, screen in ((0, 0xc000), (1, 0xc400)):
                count, rows, combined = reference(place, buffer, radius)
                wrong.append(int(count != shown))
                wrong.append(differ(b"".join(rows), m.read(screen + 2 * 40, 360)))
                wrong.append(differ(b"".join(reversed(rows)), m.read(screen + 11 * 40, 360)))
                for code, shape in combined.items():
                    wrong.append(differ(shape, m.read(CHARSET + 8 * code, 8)))
                    wrong.append(differ(shape[::-1], m.read(FLIPPED + 8 * code, 8)))
                combined_seen += len(combined)
            most = max(most, shown)
            bad += sum(wrong)
            if sum(wrong):
                lines.append("state %d %s: %d differences, place %s" % (n, move, sum(wrong), place))
            if pictures:
                m.cmd("png %s" % os.path.join(pictures, "%s_%d.png" % (name.replace(" ", "_"), n)).replace("\\", "/"))
    lines.append("%d states, up to %d pillars, %d combined characters" % (len(MOVES), most, combined_seen))
    return name, bad, lines


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--pictures")
    args = p.parse_args()
    if args.pictures:
        args.pictures = os.path.abspath(args.pictures)
        os.makedirs(args.pictures, exist_ok=True)
    failed = False
    with concurrent.futures.ThreadPoolExecutor(4) as pool:
        jobs = [pool.submit(play, ntsc, turbo, args.pictures) for ntsc in (False, True) for turbo in (False, True)]
        for job in jobs:
            name, bad, lines = job.result()
            print("%-11s %s  %s" % (name, "FAILED" if bad else "ok", "; ".join(lines)))
            failed |= bool(bad)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
