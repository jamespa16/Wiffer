#!/usr/bin/env python3
"""Write the tarball `/bin/js test262` runs in QEMU (JS_ROADMAP T13).

    tests/test262_tar.py OUT.tar [--stride N] [--test262 build/test262]

It holds harness/ (every file), a sample of the gated tests and every
fixture or data file of the gated tree (module imports, JSON/text/bytes
modules), with paths relative to the test262 checkout (test/..., harness/...).
The sample is the host runner's: the tests of each results directory
(test/<a>/<b>, annexB one level deeper, harness as one) sorted by path in
byte order, every Nth one (default 16: the same tests as `./run.sh
--hosttest js`). Gated means test/built-ins, test/annexB, test/language and
test/harness; intl402 and staging are not included.
Prints `<tests> tests, <files> files, <bytes> bytes`.
"""
import argparse, io, os, sys, tarfile

GATED = ("built-ins", "annexB", "language", "harness")


def dir_key(rel):
    """jsTest262DirKey(relative:) of a path below test/."""
    c = rel.split("/")
    if c[0] == "harness":
        return "harness"
    key = c[0] + "/" + c[1]
    if c[0] == "annexB" and len(c) > 3:
        key += "/" + c[2]
    return key


def select(root, stride):
    """(sample of test paths, fixture/data paths), relative to root."""
    tests, extra = [], []
    for top in GATED:
        for d, _, names in os.walk(os.path.join(root, "test", top)):
            for n in names:
                rel = os.path.relpath(os.path.join(d, n), root).replace(os.sep, "/")
                if n.endswith(".js") and "_FIXTURE" not in rel:
                    tests.append(rel)
                else:
                    extra.append(rel)
    tests.sort(key=lambda p: p.encode())
    seen, sample = {}, []
    for p in tests:
        k = dir_key(p[len("test/"):])
        i = seen.get(k, 0)
        seen[k] = i + 1
        if i % stride == 0:
            sample.append(p)
    return sample, sorted(extra)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("out")
    ap.add_argument("--stride", type=int, default=16)
    ap.add_argument("--test262", default=os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "build", "test262"))
    opts = ap.parse_args()
    root = opts.test262
    if not os.path.isfile(os.path.join(root, "harness", "assert.js")):
        sys.exit(f"test262_tar: no test262 checkout in {root} (lib/js/tools/fetch_test262.sh)")
    sample, extra = select(root, max(1, opts.stride))
    harness = []
    for d, _, names in os.walk(os.path.join(root, "harness")):
        for n in names:
            harness.append(os.path.relpath(os.path.join(d, n), root).replace(os.sep, "/"))
    files = sorted(harness) + extra + sample
    with tarfile.open(opts.out, "w", format=tarfile.PAX_FORMAT) as tar:
        for rel in files:
            data = open(os.path.join(root, rel), "rb").read()
            info = tarfile.TarInfo(rel)
            info.size = len(data)
            info.mode = 0o644
            info.mtime = 0
            tar.addfile(info, io.BytesIO(data))
    print(f"{len(sample)} tests, {len(files)} files, {os.path.getsize(opts.out)} bytes")


if __name__ == "__main__":
    main()
