"""SH12: `wbuild install`, `reboot` and Limine's `wiffer-previous`, for
tests/serial_session.py (part of --test --selfhost; alone: --install-only).

A small self-host image (tools/selfhost/mkimage.py) also carries another
"build" in /next/build: the same kernel and rootfs with one text changed in
each, so that a boot shows which of the two it is, and that they match. With
BIOS the installation is also cut short by killing QEMU, and the machine must
come up again through one of the menu's entries.
"""
import os
import re
import time

import fat32
import mkimage

PAIR = ("kernel.elf", "rootfs.tar")
# A text of each file as it is, and in two builds that differ in nothing else
# (so the texts are equally long, and are there once).
MARKS = [(b"Hello from Embedded Swift!", b"Hello from a newer Wiffer!", b"Hello from an older Wiffer"),
         (b"Welcome to Wiffer.", b"Welcome to Wiffe2.", b"Welcome to Wiffe0.")]
MENU = b"wiffer-previous"


def marked(data: bytes, old: bytes, new: bytes) -> bytes:
    if data.count(old) != 1 or len(old) != len(new):
        raise ValueError(f"{old!r} is there {data.count(old)} times")
    return data.replace(old, new)


class Image:
    """The disk: `old` in /boot, `older` as its .prev, `new` in /next/build."""

    def __init__(self, path, root):
        self.path = path
        self.old, self.new, self.older = [], [], []
        for name, (a, b, c) in zip(PAIR, MARKS):
            with open(os.path.join(root, "build", name), "rb") as f:
                data = f.read()
            self.old.append(data)
            self.new.append(marked(data, a, b))
            self.older.append(marked(data, a, c))
        mkimage.make(path, "1G", cmdline="nodesktop", src=False)
        with fat32.Volume(path, part="data") as v:
            v.mkdir("/next")
            v.mkdir("/next/build")
            for name, data in zip(PAIR, self.new):
                v.write(f"/next/build/{name}", data)
        with fat32.Volume(path, part="esp") as v:
            for name, data in zip(PAIR, self.older):
                v.write(f"/{name}.prev", data)

    def entry(self, suffix=""):
        """What a menu entry has: "old", "new", "older", "none" (no kernel or no
        rootfs, or an empty kernel) or "mixed"."""
        with fat32.Volume(self.path, readonly=True, part="esp") as v:
            files = [v.read(f"/{n}{suffix}") if v.exists(f"/{n}{suffix}") else None for n in PAIR]
        if None in files or not files[0]:
            return "none"
        return next((name for name in ("old", "new", "older") if files == getattr(self, name)), "mixed")

    def names(self):
        with fat32.Volume(self.path, readonly=True, part="esp") as v:
            return {e.name for e in v.list("/")}


def plain(text: bytes) -> bytes:
    """Without escape sequences: UEFI's console moves the cursor before every
    character it writes to COM1."""
    return re.sub(rb"\x1b\[[0-9;=?]*[A-Za-z]", b"", text)


def leaks_only(problem: str) -> bool:
    """A cut may leave clusters that nothing uses, and between the writes of
    the two FATs, a second FAT that doesn't know of them yet."""
    return "lost clusters" in problem or "FSInfo free count" in problem or problem.startswith("FAT copies differ")


class Machine:
    """QEMU on the image, through resets and power cuts."""

    def __init__(self, start, image, check, uefi, timeout):
        self.start, self.image, self.check, self.uefi = start, image, check, uefi
        self.timeout = max(timeout, 180.0)
        self.s = None

    def on(self):
        self.s = self.start()

    def off(self):
        """Pull the plug."""
        if self.s:
            self.s.close()
            self.s = None

    def choose_previous(self):
        """In Limine's menu, which COM1 shows too. Returns what came before it."""
        got, deadline = b"", time.time() + self.timeout
        while MENU not in plain(got) and time.time() < deadline and self.s.p.poll() is None:
            got += self.s.read_until(b"\0", 0.3)  # (never there: whatever comes in 0.3 s)
        self.check(MENU in plain(got), "Limine's menu has wiffer-previous", repr(plain(got)[-1000:]))
        time.sleep(0.3)  # (drawn, and reading keys)
        self.s.sendkeys(["down", "ret"])
        return plain(got).decode(errors="replace")

    def booted(self):
        """(old or new kernel, its path, old or new rootfs), at the prompt."""
        got = self.s.read_prompt(self.timeout).decode(errors="replace")
        path = re.search(r"boot: (\S+) \(\d+ bytes\), (\S+) \(\d+ bytes\)", got)
        texts = [["old", "new"][b.decode() in got] if (a.decode() in got) != (b.decode() in got) else "?" for a, b, _ in MARKS]
        self.last = got
        return (*texts, path[1] if path else "?", path[2] if path else "?")

    def expect(self, which, previous, label):
        got = self.booted()
        suffix = ".prev" if previous else ""
        want = (which, which, "/kernel.elf" + suffix, "/rootfs.tar" + suffix)
        return self.check(got == want, label, f"got {got}, wanted {want}\n{self.last[-1500:]}")

    def run(self, command):
        return self.s.command(command, self.timeout).replace("\r\n", "\n")

    def throttle(self, writes):
        """At most so many writes a second to the disk, until QEMU ends."""
        self.s.monitor(f"block_set_io_throttle vd0 0 0 0 0 0 {writes}")

    def cut(self, line, wait=0.0, slow=False):
        """Start an install, and pull the plug `wait` seconds after it says
        `line`. The disk takes 200 writes a second, or with KVM the whole
        install is over in one, and the cut comes after it. `slow`: 10 a
        second from the copy of the old kernel on, to hit a short step."""
        self.throttle(200)
        self.s.send("wbuild install")
        if slow:
            self.s.read_until(b"install: write kernel.elf.prev", self.timeout)
            self.s.read_until(b"\n", self.timeout)
            # (That file is about 40 requests, so the next steps are 4 s away.)
            self.throttle(10)
        got = self.s.read_until(line.encode(), self.timeout)
        ok = line.encode() in got
        time.sleep(wait)
        self.off()
        self.check(ok, f"the power goes at \"{line}\"", got.decode(errors="replace")[-1000:])
        for part in ("esp", "data"):
            problems = [p for p in fat32.fsck(self.image.path, part) if not leaks_only(p)]
            self.check(not problems, f"  after it, {part} has at most lost clusters", problems[:10])


def power_cuts(m, image, check):
    """`old` is installed and running."""
    for line, wait in (("install: write rootfs.new", 0.3), ("install: write rootfs.tar.prev", 0.3)):
        m.run("cd /disk/next")
        m.cut(line, wait)
        check(image.entry() == "old", "  `wiffer` is whole", image.entry())
        m.on()
        m.expect("old", False, "  and boots")
    m.run("cd /disk/next")
    m.cut("install: remove rootfs.tar", slow=True)
    got = (image.entry(), image.entry(".prev"))
    check(got == ("none", "old"), "  `wiffer` has no kernel, `wiffer-previous` is whole", got)
    m.on()
    # The default entry first: Limine says what is missing and goes back to its menu.
    got = m.s.read_until(b"kernel.elf", m.timeout)
    got += m.s.read_until(b"menu", m.timeout)
    check(b"menu" in got, "  Limine reports the missing kernel", got.decode(errors="replace")[-1500:])
    time.sleep(0.5)
    m.s.sendkeys(["spc"])
    m.choose_previous()
    m.expect("old", True, "  and `wiffer-previous` boots")


def install_checks(start, path, root, uefi, timeout, check):
    image = Image(path, root)
    m = Machine(start, image, check, uefi, timeout)
    try:
        m.on()
        if not m.expect("old", False, "boots the default entry"):
            return
        got = m.run("/bin/iotest boot")
        check("iotest: 3 checks, 0 failed" in got, "boot_info", got)
        if not uefi:
            power_cuts(m, image, check)
        m.run("cd /disk/next")
        t0 = time.time()
        got = m.run("wbuild install")
        check("install: installed kernel" in got and "wbuild:" not in got, f"wbuild install ({time.time() - t0:.1f} s)", got)
        got = m.run("wbuild install")
        check("is installed already" in got and "write" not in got, "again: nothing to do", got)

        m.s.send("reboot")
        got = m.s.read_until(b"ACPI reset register", m.timeout)
        check(b"reboot: disks synced" in got and b"ACPI reset register" in got, "reboot syncs, then uses the ACPI reset register", got)
        m.expect("new", False, "after `reboot` the new kernel runs, with its rootfs")
        check("reboot: keyboard" not in m.last, "the first way to reset worked", m.last[:500])

        m.s.send("reboot kbd")
        got = m.choose_previous()
        check("reboot: keyboard controller" in got and "reboot: triple" not in got, "`reboot kbd` resets with the keyboard controller", got[:500])
        m.expect("old", True, "`wiffer-previous` boots the old kernel, with its rootfs")

        # The installed kernel isn't the running one, so it isn't kept.
        m.run("cd /disk/next")
        got = m.run("wbuild install --previous")
        check("install: `wiffer-previous` boots kernel" in got and "isn't known to boot" in got, "wbuild install --previous", got)
        m.s.send("reboot fault")
        m.expect("old", False, "the old kernel is the default again")
        check("reboot: triple fault" in m.last, "`reboot fault` resets with a triple fault", m.last[:500])
        got = m.run("fsck /boot")
        check("fsck: /boot: clean" in got or not uefi and "fsck: lost clusters" in got, "fsck /boot in Wiffer", got)
        m.run("sync")
        m.off()

        got = (image.entry(), image.entry(".prev"))
        check(got == ("old", "new"), "the host finds both pairs, exchanged", got)
        left = image.names() & {"kernel.new", "rootfs.new", "kernel.old", "rootfs.old"}
        check(not left, "no temporary files are left", left)
        for part in ("esp", "data"):
            problems = [p for p in fat32.fsck(path, part) if uefi or not leaks_only(p)]
            check(not problems, f"host fsck of the {part} partition", problems[:10])
        # What is installed in Wiffer stays until the host has another build.
        with fat32.Volume(path, part="esp") as v:
            for name, data in zip(PAIR, image.new):
                v.write(f"/{name}", data)
        got = mkimage.sync_boot(path, "nodesktop")
        check(got == [] and image.entry() == "new", "mkimage.py keeps what was installed", (got, image.entry()))
    finally:
        m.off()
