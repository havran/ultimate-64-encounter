"""Frame rate on three scripted 60 s walks (tools/walk.asm): the heavy scenes, PAL and NTSC.

    python build.py
    python tools/test_walk.py [--turbo]

Runs build/walk1 to walk3.prg in VICE at 1 MHz (10 seconds); with --turbo in ue2emu at 6 MHz
instead (over a minute). Prints the passes a second (min, mean, all 60 windows) and how many
passes took 1, 2, 3 ... frames. At 1 MHz a pass has 2 frames: fails when more passes than in
SLOW, plus SPARE, take longer. With turbo every second must have its 50 passes.
"""
import concurrent.futures
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import emu

WINDOWS = 60
HIST = 0xba80           # low bytes, high bytes 32 further; bins 0-7 of class "idle"
# Passes of 3 frames and more in walk 1, 2, 3 (measured in VICE 3.10, build of 10765 bytes, docs/PERFORMANCE.md).
# A change of the code's speed changes the way walked too, so a few more or less mean nothing.
SLOW = {False: (0, 4, 16), True: (26, 14, 45)}      # PAL, NTSC
SPARE = 10


def walk(number, ntsc, turbo):
    name = "walk%d" % number
    lab = emu.labels(name)
    if turbo:
        with emu.Ultimate(ntsc, True) as m:
            m.run(name)
            m.cmd("wait 60000")
            for _ in range(60):
                if m.read(lab["walk_w"])[0] == WINDOWS:
                    break
                m.cmd("wait 1000")
            else:
                raise RuntimeError("the walk does not end")
            log, hist = m.read(lab["walk_log"], WINDOWS), m.read(HIST, 64)
    else:
        with emu.Vice(os.path.join(emu.ROOT, "build", name + ".prg"), ntsc) as m:
            m.run_to(lab["walk_done"])
            log, hist = m.read(lab["walk_log"], WINDOWS), m.read(HIST, 64)
    return list(log), [hist[n] + 256 * hist[n + 32] for n in range(8)]


def main():
    turbo = "--turbo" in sys.argv[1:]
    failed = False
    with concurrent.futures.ThreadPoolExecutor(6) as pool:
        jobs = [(n, ntsc, pool.submit(walk, n, ntsc, turbo)) for ntsc in (False, True) for n in (1, 2, 3)]
        for n, ntsc, job in jobs:
            log, hist = job.result()
            ok = min(log) >= 50 if turbo else sum(hist[3:]) <= SLOW[ntsc][n - 1] + SPARE
            failed |= not ok
            print("walk %d %-4s %s %s  passes a second: min %d, mean %.2f; frames a pass: %s" % (
                n, "NTSC" if ntsc else "PAL", "6 MHz ue2emu" if turbo else "1 MHz VICE", "ok" if ok else "TOO SLOW",
                min(log), sum(log) / WINDOWS, ", ".join("%d: %d" % (bin, v) for bin, v in enumerate(hist) if v)))
            print("     " + " ".join(map(str, log)))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
