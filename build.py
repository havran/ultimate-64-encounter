"""Assemble the game with 64tass, on Windows and Linux.

    python build.py             the game and the test builds
    python build.py --tables    make src/*.inc again first (tools/gen_tables.py, tools/gen_cullarc.py)

Writes to build/: encounter.prg and .lbl, walk1 to walk3.prg and .lbl (tools/test_walk.py).
Takes 64tass from tools/64tass on Windows, from the PATH elsewhere (Debian: apt install 64tass).
No option -a: the texts must stay plain ASCII, draw_texts (src/hud.asm) converts them.
"""
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.abspath(__file__))
TASS = os.path.join(ROOT, "tools", "64tass", "64tass.exe") if os.name == "nt" else "64tass"


def step(*command):
    subprocess.run(command, cwd=ROOT, check=True)


def assemble(source, name, *options):
    # -I .: the files in src/ name their includes from the project's root
    step(TASS, "-q", "-I", ".", *options, source, "-o", "build/%s.prg" % name, "-l", "build/%s.lbl" % name)
    print("build/%s.prg %d bytes" % (name, os.path.getsize(os.path.join(ROOT, "build", name + ".prg"))))


def main():
    os.makedirs(os.path.join(ROOT, "build"), exist_ok=True)
    if "--tables" in sys.argv[1:]:
        step(sys.executable, "tools/gen_tables.py")
        step(sys.executable, "tools/gen_cullarc.py", "src/cullarc.inc")
    assemble("build.asm", "encounter")
    for walk in (1, 2, 3):
        assemble("tools/walk.asm", "walk%d" % walk, "-D", "WALK=%d" % walk)


if __name__ == "__main__":
    try:
        main()
    except (OSError, subprocess.CalledProcessError) as error:
        sys.exit("build failed: %s" % error)
