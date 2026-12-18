"""Send commands to a ue2emu control port and print the answers.

Usage: python -I tools/ue2ctl.py [--port 6411] "wait 2000" "c64screen" "png C:/tmp/a.png"

One command per argument. The control protocol is one line per command; each
answer ends with a line "ok" or "error ...". Lines between "--- c64 ---" or
"--- screen ---" markers are screen text and are printed as they are.
The port must be on 127.0.0.1 (the protocol has no password).
"""
import socket
import sys


def main(argv):
    port = 6411
    if len(argv) >= 2 and argv[0] == "--port":
        port = int(argv[1])
        argv = argv[2:]
    if not argv:
        print(__doc__)
        return 2
    failed = False
    with socket.create_connection(("127.0.0.1", port), timeout=120) as sock:
        stream = sock.makefile("rw", newline="\n")
        for cmd in argv:
            stream.write(cmd + "\n")
            stream.flush()
            print(">", cmd)
            in_screen = False
            while True:
                line = stream.readline()
                if not line:
                    print("(connection closed)")
                    return 1
                line = line.rstrip("\n")
                print(line)
                if line.startswith("--- ") and line.endswith(" ---"):
                    in_screen = not in_screen
                    continue
                if in_screen:
                    continue
                if line == "ok":
                    break
                if line.startswith("error"):
                    failed = True
                    break
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
