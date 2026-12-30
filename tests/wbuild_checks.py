"""SH12: /bin/wbuild inside Wiffer, for tests/serial_session.py.

Only the self-host machine has a compiler, so the tree on the disk is lib/build's
fixture (lib/build/tests/fixture.sh), built on the host by the host wbuild
with stand-in tools. In Wiffer, wbuild must print build.sh's commands for it,
find every job cached (so its keys are the host's), pack the same rootfs.tar,
and run, order and fail jobs made of ordinary programs. tools/selfhost/rebuild.py
is about real builds.

/bin/wiffer-as and /bin/wld, which every image has, make a small program here.
"""
import os
import re
import shutil
import subprocess
import tempfile

import fat32

JOBS = {
    "parallel": "a : sleep 1500\nb : sleep 1500\nc : sleep 1500\nd : echo from d\ne after a,b,c : echo the last\n",
    "failing": "a : sleep 700\nb : crash exit\nc after b : echo never\nd : echo never\n",
    "faulting": "a : echo fine\nb after a : crash null\n",
}
# A program of one file, as Wiffer's own assembler and linker make it.
HELLO_S = b"""// write(1, text, size), exit(0)
    .text
    .globl _start
_start:
    movl $23, %eax
    movl $1, %edi
    leaq text(%rip), %rsi
    movl $size, %edx
    syscall
    xorl %eax, %eax
    xorl %edi, %edi
    syscall
    ud2
    .section .rodata,"a"
text:
    .ascii "made in Wiffer\\n"
    .set size, . - text
"""
MODES = [("", ""), ("WIFFER_ASM=swallow", " --asm swallow"), ("WIFFER_NOLTO=1", " --nolto"), ("WIFFER_LINKER=wld", " --linker wld"),
         ("WIFFER_COMPILER=upstream", " --compiler upstream"),
         ("WIFFER_COMPILER=upstream WIFFER_NOLTO=1", " --compiler upstream --nolto"),
         ("WIFFER_COMPILER=upstream WIFFER_LINKER=wld", " --compiler upstream --linker wld"),
         ("WIFFER_COMPILER=sil-route", " --compiler sil-route"),
         ("WIFFER_COMPILER=sil-route-verified", " --compiler sil-route-verified"),
         ("WIFFER_COMPILER=sil-route WIFFER_SILOPT=all", " --compiler sil-route --silopt all"),
         ("WIFFER_COMPILER=swallow", " --compiler swallow"),
         ("WIFFER_STAGE1=1", " --stage1"),
         ("WIFFER_COMPILER=swallow-programs", " --compiler swallow-programs")]


class Fixture:
    """The tree on the host, built, and a disk image with a copy."""

    def __init__(self, root):
        self.root = root
        self.dir = tempfile.mkdtemp(prefix="wiffer-wbuild-")
        self.tree = os.path.join(self.dir, "tree")
        self.image = os.path.join(self.dir, "disk.img")
        self.wbuild = os.path.join(self.dir, "wbuild")

    def host(self, command, **variables):
        env = {k: v for k, v in os.environ.items() if not k.startswith("WIFFER_")}
        # The stand-in tools only print FIXTURE here, so it needn't be a real
        # path; short ones, for the shell's line length.
        env.update(PATH=f"{self.tree}/bin:{env['PATH']}", FIXTURE="", LIMINE_SHARE="/s", **variables)
        return subprocess.run(command, shell=True, cwd=self.tree, env=env, check=True, capture_output=True, text=True).stdout

    def make(self):
        subprocess.run(["bash", "lib/build/tests/fixture.sh", self.tree], cwd=self.root, check=True)
        subprocess.run(["tools/wbuild/build-wbuild.sh", self.wbuild], cwd=self.root, check=True)
        os.unlink(f"{self.tree}/fonts/link")  # no links on FAT32
        self.commands = [self.host(f"{mode} WIFFER_PRINT_COMMANDS=1 bash build.sh") for mode, _ in MODES]
        self.swallow = self.host(f"{self.wbuild} --toolchain swallow --dry-run")
        self.host(f"{self.wbuild} --toolchain swallow && {self.wbuild} manifest")
        self.keys = self.host(f"{self.wbuild} --toolchain swallow keys")
        self.real = subprocess.run([self.wbuild, "tar", f"{self.dir}/real.tar", "fonts=rootfs/fonts", "etc=rootfs/etc",
                                    "bin/hello=build/user/hello"], cwd=self.root)
        fat32.mkfs(self.image, 64 << 20, "WIFFER")
        with fat32.Volume(self.image) as v:
            v.write("/hi.S", HELLO_S)
            v.write("/bad.S", b"    movl %eax\n")
            with open(os.path.join(self.root, "user/user.ld"), "rb") as f:
                v.write("/user.ld", f.read())
            for name, text in JOBS.items():
                v.write(f"/{name}.txt", text.encode())
            for base, dirs, files in os.walk(self.tree):
                here = base[len(self.dir):]
                if here == "/tree":
                    dirs.remove("bin")
                v.mkdir(here)
                for f in files:
                    with open(os.path.join(base, f), "rb") as src:
                        v.write(f"{here}/{f}", src.read())

    def remove(self):
        shutil.rmtree(self.dir, ignore_errors=True)


def wbuild_checks(s, fixture, timeout, check):
    """`s`: a session at its prompt with fixture.image as the disk. The last
    checks kill it and read the image."""
    timeout = max(timeout, 60)

    def run(command):
        got = s.command(command, timeout).replace("\r\n", "\n")
        # Between the echoed command line and the next prompt.
        return got.partition("\n")[2].rpartition("\n")[0] + "\n"

    def same(got, want, label):
        g, w = got.split("\n"), want.split("\n")
        at = next((i for i, (a, b) in enumerate(zip(g, w)) if a != b), min(len(g), len(w)))
        check(got == want, label, f"line {at + 1}: got {g[at:at + 1]!r}, wanted {w[at:at + 1]!r}")

    s.command("cd /disk")
    got = run("wiffer-as -c hi.S -o hi.o") + run("wld -T user.ld --gc-sections hi.o -o hi") + run("/disk/hi")
    check(got.count("made in Wiffer") == 1 and "error" not in got, "wiffer-as and wld make a program that runs", repr(got))
    got = run("wiffer-as bad.S -o bad.o")
    check("bad.S:1: error: " in got, "wiffer-as: an error has its place", repr(got))
    got = run("wld -T user.ld bad.o -o bad")
    check("wld: error: cannot open bad.o\n" in got, "wld: a missing file", repr(got))
    # The keys cover the tools, and the stand-in tree was built where /bin has none. (The last two are
    # only there after WIFFER_STAGE1=1.)
    for tool in ("/bin/wld", "/bin/wiffer-as", "/bin/swallow", "/lib/libswiftUnicodeDataTables.a"):
        s.command(f"rm {tool}")
    s.command("cd /disk/tree")
    for (mode, option), want in zip(MODES, fixture.commands):
        if "--asm" in option or "--stage1" in option:
            option += " --host-embedded /resources/embedded/x86_64-unknown-linux-gnu"
        got = run("wbuild -n --toolchain upstream --swift-resources /resources --limine-share /s" + option)
        check(want.count("\n") > 50, f"build.sh prints commands {mode}")
        same(got, want, f"--dry-run prints build.sh's commands {mode}")
    same(run("wbuild --dry-run"), fixture.swallow, "--dry-run with Swallow: as on the host")
    same(run("wbuild keys"), fixture.keys, "keys: as on the host")

    got = run("wbuild")
    check("wbuild: ok: 9 jobs, 9 cached" in got, "the host's build is cached here", repr(got))
    s.command("rm build/rootfs.tar")
    got = run("wbuild")
    check("\nOK: build/rootfs.tar\nwbuild: ok: 9 jobs, 8 cached" in got, "a missing rootfs.tar is packed again", repr(got))
    got = run("wbuild verify")
    check(got == "verify: 9 files are identical\n", "verify: every product, rootfs.tar too, is the host's", repr(got))
    s.command("write build/user/plain changed")
    got = run("wbuild verify")
    check("DIFFERS: build/user/plain\nverify: 1 of 9 files are not the same\n" in got, "verify: finds a change", repr(got))
    s.command("write lib/a_c/a_c.swift changed")
    got = run("wbuild")
    # user/plain is after user/p_y, and nothing starts after a failure.
    check("CACHED: build/kernel.elf\n" in got and "CACHED: user/p\n" in got and "FAILED: user/p_y: can't run swallow\n" in got
          and "wbuild: failed: user/p_y" in got and "user/plain" not in got,
          "an edit rebuilds its user, which needs a compiler", repr(got))
    got = run("wbuild install")
    # (tests/install_checks.py installs real ones.)
    check("wbuild: build/kernel.elf: not an ELF file\n" in got, "install refuses the stand-in kernel", repr(got))

    s.command("cd /")
    summary = re.compile(r"wbuild: ok: 5 jobs, 0 cached, at most (\d) at once, (\d+) ms")
    order = "OK: a\nOK: b\nOK: c\nfrom d\nOK: d\nthe last\nOK: e\n"
    got = run("wbuild jobs -j 4 /disk/parallel.txt")
    four = summary.search(got)
    check(got.startswith(order) and four and four[1] == "4", "four jobs at once, output in order", repr(got))
    got = run("wbuild jobs -j 1 /disk/parallel.txt")
    one = summary.search(got)
    check(got.startswith(order) and one and one[1] == "1", "one at a time", repr(got))
    if four and one:
        check(int(one[2]) >= 4500 and int(four[2]) < int(one[2]) - 1500, f"parallel is faster ({four[2]} ms, {one[2]} ms)")
    got = run("wbuild jobs -j 2 /disk/failing.txt")
    check("OK: a\n" in got and "in: crash exit\nFAILED: b: exit status 3\nwbuild: failed: b, at most 2 at once" in got
          and "never" not in got, "a failure stops the build and is reported", repr(got))
    got = run("wbuild jobs /disk/faulting.txt")
    check("OK: a\n" in got and "FAILED: b: crashed (exception 14)\n" in got, "a crash is a failure", repr(got))

    got = run("wbuild tar /disk/real.tar fonts=/fonts etc=/etc bin/hello=/bin/hello")
    s.command("sync", timeout)
    s.p.kill()
    s.p.wait()
    problems = fat32.fsck(fixture.image)
    check(not problems, "host: fat32.fsck clean", str(problems))
    if fixture.real.returncode == 0:
        with open(f"{fixture.dir}/real.tar", "rb") as f:
            want = f.read()
        here = fat32.read_file(fixture.image, "/real.tar")
        check(here == want and len(want) > 100_000, f"fonts, /etc and a program: the host's archive ({len(want)} bytes)",
              f"got {len(here)} bytes; wbuild said {got!r}")
    else:
        check(False, "host: packs fonts, etc and hello")
