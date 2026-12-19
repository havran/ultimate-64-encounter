"""Load the scene into a ue2emu that is already running (REST 8091, control 6411) and check it.

Usage: python -I mega/emu.py load [PRG]          turbo registers on, send the program
       python -I mega/emu.py shot OUT.png        screenshot and the program's counters
       python -I mega/emu.py check OUT.png       stop turning and the clouds, compare every pixel with gen_scene.py

Only for the emulator on this PC: the addresses are fixed to 127.0.0.1.
"""
import os
import re
import socket
import sys
import time
import urllib.parse
import urllib.request
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import gen_scene as g  # noqa: E402

REST, CONTROL = "http://127.0.0.1:8091", ("127.0.0.1", 6411)


def rest(method, path, data=None):
    q = urllib.request.Request(REST + path, data=data, method=method,
                               headers={"Content-Type": "application/octet-stream"})
    with urllib.request.urlopen(q, timeout=30) as r:
        return r.read()


def control(*cmds):
    out = []
    with socket.create_connection(CONTROL, timeout=100) as s:
        f = s.makefile("rw", newline="\n")
        for c in cmds:
            f.write(c + "\n")
            f.flush()
            while True:
                line = f.readline()
                if not line or line.startswith(("ok", "error")):
                    break
                out.append(line.rstrip())
            if not line.startswith("ok"):
                raise SystemExit("%s: %s" % (c, line.strip()))
    return out


def mem(addr, length):
    return rest("GET", "/v1/machine:readmem?address=%04X&length=%d" % (addr, length))


def labels():
    text = open(os.path.join(os.path.dirname(HERE), "build", "scene.lbl")).read()
    return {m[0]: int(m[1], 16) for m in re.findall(r"^(\w+)\s*=\s*\$(\w+)", text, re.M)}


def counters():
    z = mem(0x10, 0x40)
    return dict(head=z[8], mood=z[3], phase=z[5], ntsc=z[0x1a], frames=z[0x1b] + 256 * z[0x1c],
                ready=(z[0x1e], z[0x1d]), late=z[0x1f], drift=z[0x33] + 256 * z[0x34])


def unpng(path):
    b = open(path, "rb").read()
    pos, data = 8, b""
    while pos < len(b):
        size, kind = int.from_bytes(b[pos:pos + 4], "big"), b[pos + 4:pos + 8]
        body = b[pos + 8:pos + 8 + size]
        if kind == b"IHDR":
            w, h, depth, ctype = int.from_bytes(body[:4], "big"), int.from_bytes(body[4:8], "big"), body[8], body[9]
        elif kind == b"PLTE":
            pal = [tuple(body[i:i + 3]) for i in range(0, size, 3)]
        elif kind == b"IDAT":
            data += body
        pos += 12 + size
    assert depth == 8, "PNG depth %d" % depth
    n = {2: 3, 3: 1, 6: 4}[ctype]
    raw, rows, prev = zlib.decompress(data), [], bytearray(w * n)
    for y in range(h):
        f, r = raw[y * (w * n + 1)], bytearray(raw[y * (w * n + 1) + 1:(y + 1) * (w * n + 1)])
        for i in range(w * n):
            a, u, c = (r[i - n] if i >= n else 0), prev[i], (prev[i - n] if i >= n else 0)
            if f == 4:
                p = a + u - c
                d = (abs(p - a), abs(p - u), abs(p - c))
                k = (a, u, c)[d.index(min(d))]
            else:
                k = (0, a, u, (a + u) // 2)[f]
            r[i] = (r[i] + k) & 255
        rows.append([pal[v] if ctype == 3 else tuple(r[x * n:x * n + 3]) for x, v in zip(range(w), r[::n])])
        prev = r
    return rows


def nearest(rgb, cache={}):
    if rgb not in cache:
        cache[rgb] = min(range(16), key=lambda c: sum((a - b) ** 2 for a, b in zip(g.RGB[c], rgb)))
    return cache[rgb]


def compare(path, head, mood, ntsc=0, drift=0):
    """Sample the middle of every pixel (the emulator scales the picture: 10/3 x 3.6, NTSC x 4) and count the
    wrong ones. The place is searched a few screen dots around the expected one."""
    shot = unpng(path)
    want = g.picture(g.draw_list(head), g.table(mood), head, drift)
    sx, sy, top = 20 / 3, (4 if ntsc else 3.6), (188 if ntsc else 238)

    def wrong(ox, oy, step):
        return [(x, y) for y in range(0, g.LINES, step) for x in range(0, g.WIDTH, step)
                if nearest(shot[int(oy + (y + .5) * sy)][int(ox + (x + .5) * sx)]) != want[y][x]]
    place = min(((len(wrong(ox, oy, 5)), ox, oy) for ox in range(94, 115) for oy in range(top - 4, top + 5)))
    bad = wrong(place[1], place[2], 1)
    print("picture at", place[1:], "wrong pixels", len(bad), "of", g.WIDTH * g.LINES, bad[:6])


def main(argv):
    if argv[0] == "load":
        for item, value in (("Turbo Control", "U64 Turbo Registers"),):
            rest("PUT", "/v1/configs/%s/%s?value=%s" % tuple(map(urllib.parse.quote, ("U64 Specific Settings", item, value))))
        prg = argv[1] if len(argv) > 1 else os.path.join(os.path.dirname(HERE), "build", "scene.prg")
        rest("POST", "/v1/runners:run_prg", open(prg, "rb").read())
        print("sent", os.path.basename(prg))
    elif argv[0] == "shot":
        control("png " + os.path.abspath(argv[1]).replace("\\", "/"))
        print(counters())
    elif argv[0] == "check":
        control("joy 2 down 100", "wait 400", "png " + os.path.abspath(argv[1]).replace("\\", "/"))
        c = counters()
        print(c)
        compare(argv[1], c["head"], c["mood"], c["ntsc"], c["drift"])


if __name__ == "__main__":
    main(sys.argv[1:])
