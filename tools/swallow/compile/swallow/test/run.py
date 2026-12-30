#!/usr/bin/env python3
"""run.py <run.sh's folder> <image.iso>: main.swift as a program of Wiffer in QEMU, with its part
about the stack, against what it said on the host. The image is any build's without a desktop."""
import os
import sys
import tempfile

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), *[".."] * 5))
sys.path.insert(0, os.path.join(ROOT, "tests"))
import fat32  # noqa: E402
import serial_session as ss  # noqa: E402

folder, iso = (os.path.abspath(a) for a in sys.argv[1:3])
os.chdir(ROOT)


def read(path):
    with open(path, "rb") as f:
        return f.read()


with tempfile.TemporaryDirectory() as tmp:
    img = os.path.join(tmp, "disk.img")
    fat32.mkfs(img, 64 << 20, "WIFFER")
    fat32.write_file(img, "/platform", read(os.path.join(folder, "wiffer")))
    fat32.write_file(img, "/SDK.md", read("SDK.md"))
    s = ss.Session(iso=iso, extra_args=ss.disk_args(img))
    try:
        s.read_prompt(ss.boot_timeout(60))
        got = s.command("/disk/platform /disk /disk/SDK.md", 60.0)
    finally:
        s.close()
got = [line.strip() for line in got.removeprefix("\x1b[0m").removesuffix("\x1b[0m").strip().splitlines()]
# Between the echo of the command and the next prompt.
got = [line for line in got if not line.startswith("/disk/platform ") and line != "\x1b[1;32m>"]
want = read(os.path.join(folder, "all.txt")).decode().splitlines()
print("OK: the same in QEMU" if got == want else f"FAIL: on the host {want}\n  in QEMU {got}")
sys.exit(got != want)
