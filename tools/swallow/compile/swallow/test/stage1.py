#!/usr/bin/env python3
"""stage1.py [--mem 6G] [--timeout 3600] [--sample s] program...: stage 1 (/bin/swallow in Wiffer) compiles
/bin's programs, and each object must be, byte for byte, the one that stage 0 (the host tool) makes
with the same arguments. `swallow` is the compiler itself: that is stage 2, and must be stage 1.

After WIFFER_STAGE1=1 WIFFER_COMPILER=swallow ./build.sh. The image is a small one of its own, with
the kernel, the rootfs with /bin/swallow, and the sources that the compiles read.

--sample: every s seconds, where the guest is, through QEMU's monitor (sample.py)."""
import argparse
import os
import re
import subprocess
import sys
import tempfile
import time

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), *[".."] * 5))
sys.path[:0] = [os.path.join(ROOT, "tests"), os.path.join(ROOT, "tools", "selfhost")]
import fat32  # noqa: E402
import mkimage  # noqa: E402
import sample  # noqa: E402
import serial_session as ss  # noqa: E402

TOOL = "build/tools/swallowc/swallow"
STDLIB = "build/tools/swallowc/stdlib.list"
SHIMS = ["lib/swallow/shims/SwiftShims.swift"]


def read(path):
    with open(path, "rb") as f:
        return f.read()


def compiles(names):
    """{program: (options, sources)} as build.sh has them."""
    env = dict(os.environ, WIFFER_PRINT_COMMANDS="1", WIFFER_COMPILER="swallow", WIFFER_STAGE1="1")
    out = {}
    for line in subprocess.run(["./build.sh"], env=env, check=True, capture_output=True, text=True).stdout.splitlines():
        m = re.fullmatch(rf"{TOOL} (.*?)-o build/user/(\S+)\.o --outline \S+ --stdlib @\S+ --module (\S+) (.*)", line)
        if m and m[2] in names:
            out[m[2]] = (m[1].split(), m[4].split())
    for n in names:
        if n not in out:
            sys.exit(f"stage1.py: build.sh doesn't make {n} with our compiler")
    return out


def main():
    ap = argparse.ArgumentParser(description="Stage 1 in Wiffer against stage 0 on the host.")
    ap.add_argument("programs", nargs="+")
    ap.add_argument("--mem", default="6G")
    ap.add_argument("--timeout", type=float, default=3600)
    ap.add_argument("--sample", type=float)
    a = ap.parse_args()
    os.chdir(ROOT)
    os.environ["WIFFER_STAGE1"] = "1"  # for mkimage: with /bin/swallow
    jobs, failures = compiles(a.programs), 0
    with tempfile.TemporaryDirectory() as tmp:
        img, want = os.path.join(tmp, "disk.img"), {}
        mkimage.create(img, 3 << 30)
        mkimage.sync_boot(img, "nodesktop highmem")
        sources = set(read(STDLIB).decode().split()) | set(SHIMS)
        with fat32.Volume(img, part="data") as v:
            for name, (options, files) in jobs.items():
                sources |= set(files)
                out = os.path.join(tmp, name + ".o")
                lists = os.path.join(tmp, name + ".list")
                with open(lists, "w") as f:
                    f.write("".join(p + "\n" for p in files))
                subprocess.run([TOOL, *options, "-o", out, "--stdlib", "@" + STDLIB, "--module", name, "@" + lists], check=True)
                want[name] = read(out)
                v.write(f"/{name}.list", read(lists))
            v.write("/stdlib.list", read(STDLIB))
            for path in sorted(sources):
                mkimage.mkdirs(v, os.path.dirname("/src/" + path))
                v.write("/src/" + path, read(path))
        s = ss.Session(monitor=True, iso=None, extra_args=ss.disk_args(img), mem=a.mem)
        try:
            s.read_prompt(ss.boot_timeout(120))
            s.command("cd /disk/src", 60.0)
            print("no file, no object: " + repr(s.command("swallow -o /disk/none.o --module none none.swift", 120.0)))
            for name, (options, _) in jobs.items():
                sampler = sample.Sampler(s, a.sample) if a.sample else None
                t0 = time.time()
                got = s.command(" ".join(["swallow", "SWALLOW_TIMES=1", *options, f"-o /disk/{name}.o --stdlib @/disk/stdlib.list",
                                          f"--module {name} @/disk/{name}.list"]), a.timeout)
                lines = [x for x in got.splitlines() if re.match(r"(parsed|checked|SILGen|canonical|optimized|object|stack|read|.*error)", x)]
                print(f"{name}: {time.time() - t0:.0f} s in Wiffer\n  " + "\n  ".join(lines or [got[-2000:]]), flush=True)
                if sampler:
                    sampler.stop()
                    sampler.report(lines, ["build/kernel.elf", "build/user/swallow"], f"build/{name}.samples")
            s.command("sync", 120.0)
        finally:
            s.close()
        with fat32.Volume(img, readonly=True, part="data") as v:
            for name, data in want.items():
                got = v.read(f"/{name}.o") if v.exists(f"/{name}.o") else b""
                if got == data:
                    print(f"PASS {name}: stage 1's object is stage 0's, {len(data)} bytes")
                    continue
                failures += 1
                at = next((i for i, (x, y) in enumerate(zip(got, data)) if x != y), min(len(got), len(data)))
                print(f"FAIL {name}: stage 1's object has {len(got)} bytes, stage 0's {len(data)}; the first difference is at {at}")
                with open(f"build/{name}.stage1.o", "wb") as f:
                    f.write(got)
    sys.exit(failures > 0)


main()
