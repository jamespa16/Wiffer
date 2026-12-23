#!/usr/bin/env python3
"""programs.py <folder of programs.sh> <image.iso>: hello, cat, wc, ls and nc in QEMU, built
by our compiler alone and by swiftc, and what they say compared. The image is any build's
without a desktop; the programs come on a disk, /disk/up.<name> and /disk/our.<name>."""
import os, socket, sys, tempfile, threading, time

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
sys.path.insert(0, os.path.join(ROOT, "tests"))
import fat32  # noqa: E402
import serial_session as ss  # noqa: E402

folder, iso = (os.path.abspath(a) for a in sys.argv[1:3])
os.chdir(ROOT)
NAMES = ["hello", "cat", "wc", "ls", "nc"]
RUNS = ["hello", "cat /disk/short.txt", "cat /disk/text.txt /disk/missing /disk/short.txt", "cat /etc/passwd /disk/empty.txt",
        "wc /disk/text.txt", "wc /disk/text.txt /disk/short.txt /disk/empty.txt", "wc /disk/missing", "wc /bin/js",
        "ls", "ls /bin", "ls /disk/text.txt", "ls /disk /js /disk/missing", "nc", "nc -v 10.0.2.2 99999", "nc -v 10.0.2.2 1"]
bad = 0


def check(ok, what, detail=""):
    global bad
    bad += not ok
    print(("same " if ok else "BAD  ") + what + ("" if ok else "\n     " + detail[:1200]), flush=True)


def trimmed(b, reset):
    """Without the end of the prompt's colour, which arrives with the prompt or after it, and so
    at the end of one command's output or in front of the next one's."""
    return b.removeprefix(reset).removesuffix(reset)


def nc_talk(s, path):
    """The guest's nc against a listener of ours, both directions."""
    listener = socket.socket()
    listener.bind(("127.0.0.1", 0))
    listener.listen(1)
    listener.settimeout(30)
    received = []

    def serve():
        try:
            c, _ = listener.accept()
            with c:
                c.settimeout(30)
                c.sendall(b"hello guest\n" + b"x" * 40000 + b"\nend\n")
                data = b""
                while chunk := c.recv(4096):
                    data += chunk
                received.append(data)
        except OSError as e:
            received.append(repr(e).encode())
    t = threading.Thread(target=serve, daemon=True)
    t.start()
    s.send(f"{path} -v 10.0.2.2 {listener.getsockname()[1]}")
    out = s.read_until(b"\nend", 30.0)
    s.send("hello host")
    time.sleep(0.5)
    s.p.stdin.write(b"\x04")
    s.p.stdin.flush()
    out += s.read_prompt(30.0)
    t.join(5)
    port = str(listener.getsockname()[1]).encode()
    listener.close()
    return trimmed(out.replace(port, b"PORT"), b"\x1b[0m"), received


with tempfile.TemporaryDirectory() as tmp:
    img = os.path.join(tmp, "disk.img")
    fat32.mkfs(img, 64 << 20, "WIFFER")
    for f in ["text.txt", "short.txt", "empty.txt"]:
        fat32.write_file(img, "/" + f, open(os.path.join(folder, f), "rb").read())
    for k in ["up", "our"]:
        for n in NAMES:
            fat32.write_file(img, f"/{k}.{n}", open(os.path.join(folder, n, k + ".elf"), "rb").read())
    s = ss.Session(iso=iso, extra_args=ss.disk_args(img))
    try:
        s.read_prompt(ss.boot_timeout(60))
        for r in RUNS:
            name, _, args = r.partition(" ")
            got = []
            for k in ["up", "our"]:
                path = f"/disk/{k}.{name}"
                got.append(s.command((path + " " + args).strip(), 60.0).replace(path, "PROGRAM"))
                got[-1] = trimmed(got[-1], "\x1b[0m")
            check(got[0] == got[1], f"{r} ({len(got[1])} characters)", f"swiftc {got[0]!r}\n     ours   {got[1]!r}")
        a, b = nc_talk(s, "/disk/up.nc"), nc_talk(s, "/disk/our.nc")
        check(a[1] == b[1] == [b"hello host\n"] and a[0].replace(b"up.nc", b"nc") == b[0].replace(b"our.nc", b"nc"),
              f"nc with a peer ({len(b[0])} characters)", f"swiftc {a[0][-300:]!r} {a[1]!r}\n     ours   {b[0][-300:]!r} {b[1]!r}")
    finally:
        s.close()
print("programs in QEMU: " + ("all the same" if not bad else f"{bad} differ"))
sys.exit(bad > 0)
