"""Load the scene into a ue2emu that is already running (REST 8091, control 6411) and check it.

Usage: python -I mega/emu.py load [old] [PRG]    turbo registers and command interface on (old: off, so the normal
                                                 palette), send the program, start it
       python -I mega/emu.py shot OUT.png        screenshot and the program's counters
       python -I mega/emu.py check OUT.png       stop the clouds, compare every pixel with gen_scene.py
       python -I mega/emu.py lists COUNT         put the player at random places, compare the draw lists

Only for the emulator on this PC: the addresses are fixed to 127.0.0.1.
"""
import os
import random
import re
import socket
import sys
import time
import urllib.error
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
    for again in range(4):                  # (ue2emu sometimes leaves a read without an answer)
        try:
            with urllib.request.urlopen(q, timeout=30 if method != "GET" else 4) as r:
                return r.read()
        except (socket.timeout, urllib.error.URLError):
            if method != "GET" or again == 3:
                raise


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
    """RAM through the emulator's monitor: unlike the REST API it does not stop the C64."""
    data, first = bytearray(), None
    for line in control("monitor m ram %04x %04x" % (addr, addr + length - 1)):
        at, row = re.match(r">\w+:(\w+)  ((?:[0-9a-f]{2} )+)", line).groups()
        first = int(at, 16) if first is None else first
        data += bytes.fromhex(row)
    return bytes(data[addr - first:addr - first + length])


def labels():
    text = open(os.path.join(os.path.dirname(HERE), "build", "scene.lbl")).read()
    return {k: int(h, 16) if h else int(d) for k, h, d in re.findall(r"^(\w+)\s*=\s*(?:\$(\w+)|(\d+)$)", text, re.M)}


def counters():
    z, at = mem(0, 256), labels()

    def word(name):
        return z[at[name]] + 256 * z[at[name] + 1]
    return dict(state=tuple(z[i] for i in (0xe2, 0xe1, 0xe0, 0xe5, 0xe4, 0xe3, at["heading"], 0xe6)), mood=z[at["mood"]], own=z[at["haspal"]],
                ntsc=z[at["ntsc"]], frames=word("frames"), ready=(z[at["work"] + 1], z[at["work"]]), late=z[at["late"]],
                stopped=z[at["stopped"]], drift=word("drift"), pillars=z[at["found"]], patterns=z[at["page"]] + 1)


def objects():
    """(objects as place() of gen_scene.py wants them, the message, is it the title?) from the C64's memory."""
    at = labels()
    n = at["MSLOTS"]
    o = mem(at["OKIND"], 8 * n)
    things = [(o[i] - 1, o[n + i], o[3 * n + i] + 256 * o[4 * n + i], o[6 * n + i] + 256 * o[7 * n + i]) if o[i] else None for i in range(n)]
    length = mem(at["textlen"], 1)[0]
    text = "".join(g.CHARS[c] for c in mem(at["TEXTBUF"], length)) if length else ""
    return things, text, mem(at["gstate"], 1)[0] == at["G_TITLE"]


def lists(count):
    """The player at random places: the draw list of the C64 against the one of gen_scene.py."""
    rnd, bad, most, rereads, at = random.Random(count), 0, 0, 0, labels()
    for i in range(count):
        st = tuple(rnd.randrange(256) for _ in range(8))
        if i % 3 == 0:                      # beside a pillar, where it is wide
            while True:
                p = g.v.pillar_at(st[0], st[3])
                if p:
                    break
                st = (rnd.randrange(256), st[1], st[2], rnd.randrange(256)) + st[4:]
            x, z = (256 * st[0] + p[0] + rnd.choice((-90, -60, 60, 90))) & 65535, (256 * st[3] + p[1] + rnd.randint(-90, 90)) & 65535
            st = (x >> 8, x & 255, st[2], z >> 8, z & 255, st[5], st[6], st[7])
        rest("POST", "/v1/machine:writemem?address=00E0", bytes((st[2], st[1], st[0], st[5], st[4], st[3], st[7])))
        rest("POST", "/v1/machine:writemem?address=%04X" % at["heading"], bytes(st[6:7]))
        control("wait 60")
        want = g.draw_list(st)
        for again in range(6):              # (it may be read while the C64 is making it; a real error stays)
            got, m = mem(0xc900, 13 * 48), counters()
            have = []
            for j in got[12 * 48:12 * 48 + m["pillars"]]:
                l, r, half, extra, base, step, ul, uh, wl, wh, kl, kh = got[j:12 * 48:48]
                have.append((kl + 256 * kh, ul + 256 * uh - (65536 if uh > 127 else 0), wl + 256 * wh, half, extra, base, step))
            if have == want:
                break
        rereads += again
        most = max(most, len(want))
        if have != want or m["state"] != st:
            bad += 1
            print("at", st, m["state"], "C64", have, "Python", want)
            if bad > 2:
                break
    print("draw lists", i + 1, "wrong", bad, "read again", rereads, "most pillars", most, counters())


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


def nearest(rgb, palette, cache={}):
    if (rgb, palette) not in cache:
        cache[rgb, palette] = min(palette, key=lambda c: sum((a - b) ** 2 for a, b in zip(c, rgb)))
    return cache[rgb, palette]


def colours(mood, own):
    """(palette, line tables) as they are now: colour 10 is that of the ball to collect."""
    palette, tab, prize = list(g.rgb_of(g.looks(own)[mood])), bytearray(g.table(mood, own)), mem(labels()["pcolour"], 1)[0]
    if prize < 3 and own:
        palette[10] = g.PRIZES[prize]
    elif prize < 3:
        tab[g.DIRECT + 10::128] = bytes([g.OLDPRIZES[prize]]) * g.LINES
    return tuple(palette), bytes(tab)


def compare(path, state, mood, own, ntsc=0, drift=0, objects=((), "", False)):
    """Sample the middle of every pixel (the emulator scales the picture: 10/3 x 3.6, NTSC x 4) and count the
    wrong ones. The place is searched a few screen dots around the expected one."""
    shot = unpng(path)
    palette, tab = colours(mood, own)
    want = [[palette[c] for c in r] for r in g.picture(state, tab, drift, *objects, space=mood == 4)]
    sx, sy, top = 20 / 3, (4 if ntsc else 3.6), (188 if ntsc else 238)

    def wrong(ox, oy, step):
        return [(x, y) for y in range(0, g.LINES, step) for x in range(0, g.WIDTH, step)
                if nearest(shot[int(oy + (y + .5) * sy)][int(ox + (x + .5) * sx)], palette) != want[y][x]]
    place = min(((len(wrong(ox, oy, 5)), ox, oy) for ox in range(94, 115) for oy in range(top - 4, top + 5)))
    bad = wrong(place[1], place[2], 1)
    print("picture at", place[1:], "wrong pixels", len(bad), "of", g.WIDTH * g.LINES, bad[:6])


def main(argv):
    if argv[0] == "load":
        for item in (("U64 Specific Settings", "Turbo Control", "U64 Turbo Registers"),
                     ("C64 and Cartridge Settings", "Command Interface", "Disabled" if "old" in argv else "Enabled")):
            rest("PUT", "/v1/configs/%s/%s?value=%s" % tuple(map(urllib.parse.quote, item)))
        files = [a for a in argv[1:] if a not in ("old", "title")]
        prg = files[0] if files else os.path.join(os.path.dirname(HERE), "build", "scene.prg")
        rest("POST", "/v1/runners:run_prg", open(prg, "rb").read())
        for k in range(60):                 # the start screen, until the turbo is on
            control("wait 200")
            if 0 < counters()["frames"] < 1000:  # (more: BASIC's own bytes there)
                break
        at = labels()
        for i in range(20):                 # the title; SPACE starts the game
            control("wait 200")
            title = mem(at["gstate"], 1)[0] == at["G_TITLE"]
            if title and "title" not in argv:
                control("key space 60")
            elif title or i:
                break
        print("started" if k < 59 else "did not start", os.path.basename(prg))
    elif argv[0] == "shot":
        control("png " + os.path.abspath(argv[1]).replace("\\", "/"))
        print(counters())
    elif argv[0] == "check":
        if not counters()["stopped"]:
            at = labels()
            if mem(at["gstate"], 1)[0] == at["G_TITLE"]:    # the title: SPACE would start the game
                control("monitor wr ram %04x 01" % at["stopped"])
            else:
                control("key space 80")
        control("wait 200", "png " + os.path.abspath(argv[1]).replace("\\", "/"))
        c = counters()
        print(c)
        compare(argv[1], c["state"], c["mood"], c["own"], c["ntsc"], c["drift"], objects())
    elif argv[0] == "lists":
        lists(int(argv[1]))


if __name__ == "__main__":
    main(sys.argv[1:])
