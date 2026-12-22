"""Run the game on the real Ultimate 64 over its REST API. Changes no settings.

    python tools/upload.py [--ip 192.168.1.228] [prg]

The network password is ULTIMATE_PASSWORD in the environment or in a file .env in one of the
folders above the project (a git worktree is deeper); it is never printed.
"""
import argparse
import os
import sys
import urllib.error
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def password():
    value = os.environ.get("ULTIMATE_PASSWORD")
    folder = os.path.dirname(ROOT)
    while not os.path.exists(os.path.join(folder, ".env")) and folder != os.path.dirname(folder):
        folder = os.path.dirname(folder)
    path = os.path.join(folder, ".env")
    if not value and os.path.exists(path):
        with open(path, encoding="utf-8-sig") as f:
            for line in f:
                key, _, rest = line.partition("=")
                if key.strip() == "ULTIMATE_PASSWORD":
                    value = rest.strip().strip("\"'")
    return value


def main():
    p = argparse.ArgumentParser()
    p.add_argument("prg", nargs="?", default=os.path.join(ROOT, "build", "encounter.prg"))
    p.add_argument("--ip", default="192.168.1.228")
    args = p.parse_args()
    headers = {"Content-Type": "application/octet-stream"}
    if password():
        headers["X-Password"] = password()
    # straight to the machine on the LAN, never through a proxy
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    base = "http://%s/v1/" % args.ip
    with open(args.prg, "rb") as f:
        prg = f.read()
    try:
        print(opener.open(urllib.request.Request(base + "info", headers=headers), timeout=10)
              .read().decode())
        reply = opener.open(urllib.request.Request(base + "runners:run_prg", data=prg,
                                                   headers=headers, method="POST"), timeout=30)
        print("run_prg:", reply.status, reply.read().decode())
    except urllib.error.HTTPError as e:
        print("refused: HTTP %d %s" % (e.code, e.reason))
        return 1
    except OSError as e:
        print("no connection to %s: %s" % (args.ip, e))
        return 1
    print("sent %s, %d bytes" % (os.path.basename(args.prg), len(prg)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
