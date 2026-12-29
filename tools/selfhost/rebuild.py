#!/usr/bin/env python3
"""rebuild.py [options] [target...]: Wiffer builds Wiffer (SELF_HOST_ROADMAP.md SH13).

Boots the self-host image in QEMU, has /bin/wbuild there make the targets from
/disk/src/wiffer with Wiffer's own compiler, assembler and linker, and compares
each product with the host's build of the same tree (WIFFER_STAGE1=1 ./build.sh,
which this runs first): in Wiffer with `wbuild verify`, and again on the host,
byte for byte, with what is on the disk.

Targets: kernel, libwiffer, rootfs, a program's name, `swallow` (the compiler
itself), `all` (everything but swallow). rootfs needs every program: with
--carry the kernel and the programs that aren't targets are the host's.

    tools/selfhost/rebuild.py hello
    tools/selfhost/rebuild.py --carry hello wc kernel libwiffer rootfs
    tools/selfhost/rebuild.py all                          the whole tree
    tools/selfhost/rebuild.py all swallow                  and the compiler, alone in memory;
                                                           if 8 GiB are too few: --mem 12G
    tools/selfhost/rebuild.py --install --carry hello kernel rootfs
                                                           install it, reboot, and again
    tools/selfhost/rebuild.py --edit hello                 change it in Wiffer, and back
    tools/selfhost/rebuild.py --harness                    run the harness on what Wiffer made

--install starts from an older system: the host's kernel and rootfs with one text
changed in each. Wiffer's own build replaces it (`wbuild install`), `reboot`
starts that, which makes the targets once more, with the same result.

--edit hello (or kernel): types some words into a text of its source, in Wiffer's
editor, on the desktop. `wbuild` for the whole tree must make that product and
what is made of it again, and nothing else; installed and rebooted, the text is
there. Then the words are deleted in the editor, and the next build must be the
reference again. What isn't a target is the host's, and without targets that is
all but the rootfs: two compiles.

--harness: ./run.sh --test --selfhost for the system that Wiffer made. Its bytes
are the host's, so it is the host's build that runs; but every file that the
harness boots or starts, the two in the ISOs too, must have the hash of what
Wiffer wrote to its disk (RECORD, from the last run that made kernel and rootfs).

A PASS or FAIL line for each product, and what it took. A product that differs
is kept in build/rebuild/. The exit status is 0 only without a FAIL.
"""
import argparse
import hashlib
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path[:0] = [os.path.join(ROOT, "tests"), os.path.join(ROOT, "tools", "selfhost")]
TREE = "/disk/src/wiffer"
REFERENCE = "/disk/src/wiffer.reference"
KEPT = "build/rebuild"
RECORD = "build/rebuild.sha256"  # what Wiffer made, hashed from its disk; in the manifests' format
ISOS = ("build/wiffer.iso", "build/wiffer-nodesktop.iso")
# --edit: a text that is there once, in the file; and what a build makes again when it changes.
WORDS = " edited in wiffer"
EDITS = {"hello": ("user/hello/main.swift", "Hello from ring 3!", {"user/hello", "build/rootfs.tar"}),
         "kernel": ("kernel.swift", "Hello from Embedded Swift!", {"build/kernel.elf"})}
DONE = re.compile(r"wbuild: (\d+) ms: (\S+) (took|failed after) (\d+) ms")
END = re.compile(r"wbuild: (ok|failed): .*? at most (\d+) at once, (\d+) ms")
failures = 0


def check(ok, label, detail=""):
    global failures
    failures += not ok
    print(f"{'PASS' if ok else 'FAIL'} {label}" + (f"\n  {str(detail)[-3000:]}" if detail and not ok else ""), flush=True)
    return ok


def read(path):
    with open(path, "rb") as f:
        return f.read()


def programs():
    return read("tools/swallow/compile/PROGRAMS").decode().split()


def products(target):
    """What `wbuild <target>` makes, as lib/build has it."""
    return {"kernel": ["build/kernel.elf"], "rootfs": ["build/rootfs.tar"],
            "libwiffer": ["build/user/start.o", "build/user/font.o"]}.get(target, [f"build/user/{target}"])


def duration(ms):
    s, tenths, minutes = round(ms / 1000), round(ms / 6000), round(ms / 60000)
    if s < 600:
        return f"{s} s"
    return f"{tenths / 10:.1f} min" if tenths < 600 else f"{minutes // 60} h {minutes % 60:02d} min"


class Machine:
    """QEMU on the image; what its serial port says goes to a log as it comes."""

    def __init__(self, ss, image, a):
        self.ss, self.image, self.a = ss, image, a
        self.log = open(a.log, "wb") if a.log else None
        self.s = None
        self.said = self.last_boot = ""  # by the last `wbuild`, by the last boot

    def on(self):
        machine, ss = self, self.ss

        class Session(ss.Session):
            def _read(self, remaining):
                chunk = super()._read(remaining)
                if chunk and machine.log:
                    machine.log.write(chunk)
                    machine.log.flush()
                self.log = b""  # (only the screen tests look at it, and this may take days)
                return chunk
        self.s = Session(iso=None, extra_args=ss.disk_args(self.image), mem=self.a.mem, reboots=True, monitor=bool(self.a.edit))
        return self.booted()

    def booted(self):
        """Up to the prompt: the boot messages."""
        got = self.s.read_prompt(self.ss.boot_timeout(300)).decode(errors="replace")
        self.last_boot = got
        self.s.command(f"cd {TREE}", 60)
        return got

    def run(self, command, timeout=600.0):
        got = self.s.command(command, timeout).replace("\r\n", "\n")
        return got.partition("\n")[2].rpartition("\n")[0] + "\n"

    def reboot(self):
        self.s.send("reboot")
        self.s.read_until(b"ACPI reset register", 300)
        return self.booted()

    def off(self):
        if self.s:
            if self.s.p.poll() is None:
                self.s.command("sync", 300)
            self.s.close()
            self.s = None


def carry(m, targets):
    """The host's kernel and programs for those that aren't built here, with the keys that Wiffer's
    wbuild gives them: then they count as built."""
    import fat32
    import mkimage
    stamps = {f"user-{n}": f"build/user/{n}" for n in programs() if n not in targets}
    if "kernel" not in targets:
        stamps["kernel"] = "build/kernel.elf"
    with fat32.Volume(m.image, part="data") as v:
        mkimage.mkdirs(v, "/src/wiffer/build/user")
        for path in stamps.values():
            v.write(f"/src/wiffer/{path}", read(path))
    m.on()
    keys = dict((stamp, key) for key, stamp in re.findall(r"^([0-9a-f]{64})  (\S+)$", m.run("wbuild keys"), re.M))
    m.run("mkdir -p build/cache")
    for stamp in stamps:
        if stamp not in keys:
            sys.exit(f"rebuild.py: `wbuild keys` has none for {stamp}")
        m.run(f"write build/cache/{stamp} {keys[stamp]}")
    print(f"carried from the host: {len(stamps) - ('kernel' in stamps)} programs{', the kernel' if 'kernel' in stamps else ''}", flush=True)


def build(m, targets, a, label):
    """`wbuild` for them. {label of the job: (ms, MiB or None)}; None if it failed."""
    whole = "all" in targets
    words = ["wbuild", "--times"]
    if a.jobs:
        words.append(f"-j{a.jobs}")
    if a.memory:
        words += ["-m", str(a.memory)]
    if "swallow" in targets:
        words.append("--stage1")
    if not whole:
        words += targets
    print(f"{label}: {' '.join(words)}", flush=True)
    started = time.time()
    m.said = got = m.run(" ".join(words), a.timeout)
    took = {name: [int(ms), None] for _, name, how, ms in DONE.findall(got)}
    # The jobs' own output comes in order, each ending in OK or FAILED: the compiler's says how much
    # more memory the whole machine used than at its start.
    peak = 0
    for line in got.splitlines():
        mib = re.search(r" ms, (\d+) MB$", line)
        if mib:
            peak = max(peak, int(mib[1]))
        ended = re.match(r"(OK|FAILED|CACHED): (\S+?)(:|$)", line)
        if ended:
            if ended[2] in took and peak:
                took[ended[2]][1] = peak
            peak = 0
    end = END.search(got)
    ok = check(bool(end) and end[1] == "ok", f"{label}: wbuild", "\n".join(got.splitlines()[-40:]) or "no answer")
    if end:
        print(f"  {duration(int(end[3]))} by Wiffer's clock, {duration((time.time() - started) * 1000)} by the host's, "
              f"at most {end[2]} jobs at once", flush=True)
    return took if ok else None


def verify(m, targets, label):
    whole = "all" in targets
    words = ["wbuild", "verify"]
    if "swallow" in targets:
        words.insert(1, "--stage1")
    words.append(REFERENCE)
    if not whole:
        words += targets
    got = m.run(" ".join(words))
    n = re.search(r"verify: (\d+) files are identical", got)
    check(bool(n), f"{label}: wbuild verify" + (f", {n[1]} files" if n else ""), got)


def compare(m, targets, took, label, carried=()):
    """The products on the disk against the host's, on the host. The machine is off. If all are the
    same, and a system is among them, RECORD says what was made; not the carried ones."""
    import fat32
    if "all" in targets:
        targets = ["kernel", "libwiffer", *programs(), "rootfs"] + (["swallow"] if "swallow" in targets else [])
    labels = {"kernel": "build/kernel.elf", "rootfs": "build/rootfs.tar"}
    problems = fat32.fsck(m.image, "data")
    check(not problems, f"{label}: fsck of the disk", problems[:10])
    before, made = failures, []
    with fat32.Volume(m.image, readonly=True, part="data") as v:
        for t in targets:
            for path in products(t):
                want, at = read(path), f"/src/wiffer/{path}"
                got = v.read(at) if v.exists(at) else b""
                ms, mib = (took or {}).get(labels.get(t, f"user/{t}"), (None, None))
                note = (f", {duration(ms)}" if ms is not None else "") + (f", {mib} MiB" if mib else "")
                if got == want:
                    if t not in carried:
                        made.append(f"{hashlib.sha256(got).hexdigest()}  {path}\n")
                    check(True, f"{label}: {path}: identical, {len(want)} bytes, sha256 {hashlib.sha256(want).hexdigest()[:16]}{note}")
                    continue
                first = next((i for i, (x, y) in enumerate(zip(got, want)) if x != y), min(len(got), len(want)))
                check(False, f"{label}: {path}: {len(got)} bytes, the host's has {len(want)}; the first difference is at {first}{note}")
                if got:
                    os.makedirs(KEPT, exist_ok=True)
                    with open(os.path.join(KEPT, path.replace("/", "_")), "wb") as f:
                        f.write(got)
    if failures == before and {"kernel", "rootfs"} <= set(targets) - set(carried):
        with open(RECORD, "w") as f:
            f.write("".join(made))


def type_words(m, target, there):
    """Put WORDS into the text of EDITS (there=False) or delete them (True), in a window of the editor
    on Wiffer's desktop, with the keyboard. Checks the whole file."""
    path, text, _ = EDITS[target]
    old = read(path).decode()
    if old.count(text) != 1:
        sys.exit(f"rebuild.py: {text!r} is not once in {path}")
    at = old.index(text) + len(text)
    new = old[:at] + WORDS + old[at:]
    if there:
        old, new, at = new, old, at + len(WORDS)
    down, left = old.count("\n", 0, at), old.index("\n", at) - at
    m.s.command("desktop", 60)
    got = m.s.command(f"edit {TREE}/{path}", 60)
    window = re.search(r"wm: focus #(\d+)", got)
    if not check(bool(window), f"`edit {path}` opens a window", got):
        return False
    m.s.sendkeys(["down"] * down + ["end"] + ["left"] * left)
    m.s.sendkeys(["backspace"] * len(WORDS) if there else m.ss.key_names(WORDS))
    m.s.sendkeys(["ctrl-s", "ctrl-q"])
    closed = f"wm: close #{window[1]}".encode()
    ok = closed in m.s.read_until(closed, 120)
    m.s.command("", 60)
    got = m.run(f"cat {TREE}/{path}")
    return check(ok and got == new, f"{path}: {'the words are deleted' if there else 'edited'} in Wiffer's editor, line {down + 1}",
                 f"closed: {ok}\n{got[-1500:]}")


def edited(m, a):
    """--edit: the change is made, built, installed and seen; and then it is undone."""
    target = a.edit
    path, text, again = EDITS[target]

    def rebuilt(label):
        if build(m, ["all"], a, label) is None:
            return False
        made = set(re.findall(r"^OK: (\S+)$", m.said, re.M))
        cached = len(re.findall(r"^CACHED: ", m.said, re.M))
        return check(made == again and cached > 0, f"{label}: only {' and '.join(sorted(again))} made again, {cached} cached", f"made: {sorted(made)}")

    def text_there():
        return m.run("hello") if target == "hello" else m.last_boot

    if not type_words(m, target, False) or not rebuilt("edited"):
        return
    got = m.run("wbuild install")
    if not check("install: installed kernel" in got and "wbuild:" not in got, "edited: wbuild install", got):
        return
    before = text_there()
    check(text in before and WORDS not in before, f"before the reboot: {text}", before)
    m.reboot()
    now = text_there()
    check(text + WORDS in now, f"after the reboot: {text}{WORDS}", now)
    if type_words(m, target, True) and rebuilt("undone"):
        verify(m, ["all"], "undone")
        m.off()
        compare(m, ["all"], None, "undone", carried=["kernel", *programs()])
        import fat32
        with fat32.Volume(m.image, readonly=True, part="data") as v:
            check(v.read(f"/src/wiffer/{path}") == read(path), f"undone: {path} is the checkout's")


def harness(a):
    """The harness on the host's build, if that has the bytes that Wiffer made."""
    if not os.path.exists(RECORD):
        return check(False, f"no {RECORD}: a run that makes kernel and rootfs, all bytes the host's, writes it")
    made = {p: h for h, _, p in (line.partition("  ") for line in read(RECORD).decode().splitlines())}

    def sha(data):
        return hashlib.sha256(data).hexdigest()

    def same(when):
        ok = check(all(os.path.exists(p) and sha(read(p)) == h for p, h in made.items()), f"{when}: build/ has the {len(made)} files that Wiffer made")
        for iso in ISOS:
            for path in ("build/kernel.elf", "build/rootfs.tar"):
                name = os.path.basename(path)
                data = subprocess.run(["bsdtar", "-xOf", iso, f"boot/{name}"], capture_output=True).stdout
                ok &= check(sha(data) == made.get(path), f"{when}: so has {iso}: {name}, sha256 {sha(data)[:16]}")
        return ok
    env = dict(os.environ, WIFFER_STAGE1="1", WIFFER_SMP=str(a.cpus))
    subprocess.run(["./build.sh"], env=env, check=True, stdout=subprocess.DEVNULL)  # (before the check: nothing may change after it)
    if not same("before"):
        return
    hosts = [n for n in programs() if f"build/user/{n}" not in made]
    print(f"the host's own in rootfs.tar: {' '.join(hosts) or 'no program'}", flush=True)
    ran = subprocess.run(["./run.sh", "--test", "--selfhost"] + ["--uefi"] * a.uefi, env=env)
    check(ran.returncode == 0, "./run.sh --test --selfhost", f"exit status {ran.returncode}")
    same("after")


def older(image):
    """An older system in both boot entries. Returns what its boot says, and the new one's."""
    import fat32
    import install_checks
    with fat32.Volume(image, part="esp") as v:
        for name, (new, _, old) in zip(install_checks.PAIR, install_checks.MARKS):
            data = install_checks.marked(read(f"build/{name}"), new, old)
            v.write(f"/{name}", data)
            v.write(f"/{name}.prev", data)
    return [m[2].decode() for m in install_checks.MARKS], [m[0].decode() for m in install_checks.MARKS]


def install(m, targets, new):
    """What was just built becomes the running system."""
    got = m.run("wbuild install")
    if not check("install: installed kernel" in got and "wbuild:" not in got, "wbuild install", got):
        return False
    got = m.reboot()
    check(all(t in got for t in new) and "boot: /kernel.elf (" in got, "reboot: Wiffer runs what it built", got)
    got = m.run("wbuild install")
    check("is installed already" in got, "and that is what is installed", got)
    for t in targets if "all" not in targets else ["kernel", "libwiffer", *programs(), "rootfs"] + [t for t in targets if t != "all"]:
        for path in products(t):
            m.run(f"rm {path}")
    return True


def main():
    ap = argparse.ArgumentParser(description="Wiffer builds Wiffer, and the host compares.")
    ap.add_argument("targets", nargs="*", metavar="target")
    ap.add_argument("--mem", default="8G", help="the guest's memory (default 8G; the compiler itself has only run with 12G)")
    ap.add_argument("--cpus", type=int, default=4)
    ap.add_argument("--jobs", type=int, help="wbuild's -j (default: its own, one for each CPU, at most 4)")
    ap.add_argument("--memory", type=int, help="wbuild's -m, in MiB (default: 3/4 of what is free)")
    ap.add_argument("--carry", action="store_true", help="kernel and programs that aren't targets are the host's")
    ap.add_argument("--install", action="store_true", help="then install, reboot, and build again")
    ap.add_argument("--edit", choices=sorted(EDITS), help="then change its source in Wiffer's editor, build, install, reboot, and back")
    ap.add_argument("--harness", action="store_true", help="run.sh --test --selfhost, at the end, on what Wiffer made (without targets: in the last run)")
    ap.add_argument("--uefi", action="store_true")
    ap.add_argument("--no-build", action="store_true", help="the host's build is up to date")
    ap.add_argument("--image", help="the disk image to make and keep (default: a temporary one)")
    ap.add_argument("--log", default="build/rebuild.log", help="the serial port's output, as it comes")
    ap.add_argument("--timeout", type=float, default=48 * 3600.0, help="seconds for one run of wbuild")
    a = ap.parse_args()
    os.chdir(ROOT)
    known = {"all", "kernel", "libwiffer", "rootfs", "swallow", *programs()}
    unknown = [t for t in a.targets if t not in known]
    if unknown:
        ap.error(f"no such target: {' '.join(unknown)}")
    if a.install and "all" not in a.targets and not {"kernel", "rootfs"} <= set(a.targets):
        ap.error("--install needs kernel and rootfs, or all")
    if a.edit and a.install:
        ap.error("--edit installs by itself")
    if a.edit:
        a.targets = a.targets or ["rootfs"]
        a.carry = a.carry or "all" not in a.targets
    if not a.targets and not a.harness:
        ap.error("which target?")
    if a.carry and "all" in a.targets:
        ap.error("--carry goes with single targets")
    if not a.targets:
        harness(a)
        print(f"{failures} failure(s)")
        sys.exit(failures > 0)
    os.environ["WIFFER_SMP"] = str(a.cpus)  # before serial_session reads them
    if a.uefi:
        os.environ["WIFFER_UEFI"] = "1"
    import mkimage
    import serial_session as ss
    if not a.no_build:
        subprocess.run(["./build.sh"], env=dict(os.environ, WIFFER_STAGE1="1"), check=True)
    if mkimage.reference("build") is None:
        sys.exit("rebuild.py: no reference in build/ (WIFFER_STAGE1=1 ./build.sh makes it)")
    shutil.rmtree(KEPT, ignore_errors=True)
    tmp = None if a.image else tempfile.mkdtemp(prefix="wiffer-rebuild-")
    image = a.image or os.path.join(tmp, "disk.img")
    m = Machine(ss, image, a)
    try:
        mkimage.make(image, "8G", cmdline="nodesktop", fresh=True)
        new = None
        if a.install:
            _, new = older(image)
        if a.carry:
            carry(m, a.targets)
        else:
            m.on()
        took = build(m, a.targets, a, "first build")
        verify(m, a.targets, "first build")
        m.off()
        compare(m, a.targets, took, "first build")
        if a.install and not failures:
            m.on()
            if install(m, a.targets, new):
                took = build(m, a.targets, a, "second build")
                verify(m, a.targets, "second build")
                m.off()
                compare(m, a.targets, took, "second build")
        if a.edit and not failures:
            m.on()
            edited(m, a)
    finally:
        if m.s:
            m.s.close()
        if tmp:
            shutil.rmtree(tmp, ignore_errors=True)
    if a.harness and not failures:
        harness(a)
    print(f"{failures} failure(s)")
    sys.exit(failures > 0)


if __name__ == "__main__":
    main()
