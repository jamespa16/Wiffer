"""Tests for mkimage.py: python3 -m unittest tools/selfhost/test_mkimage.py

Needs `limine` on PATH, not a build: the kernel and rootfs are stand-ins.
"""
import io
import os
import subprocess
import sys
import tarfile
import tempfile
import unittest
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import mkimage  # noqa: E402
import fat32  # noqa: E402  (mkimage put tests/ on the path)
from fat32 import MiB, SECTOR  # noqa: E402


class TestImage(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.img = os.path.join(self.tmp.name, "disk.img")
        self.root = os.path.join(self.tmp.name, "checkout")
        os.mkdir(self.root)
        subprocess.run(["git", "init", "-q", self.root], check=True)
        for path, data in (("a.txt", b"one"), ("d/e/b.txt", b"two" * 5000), ("d/c.txt", b""), (".hidden", b"h")):
            self.put(path, data)
        mkimage.create(self.img, 2 << 30)

    def tearDown(self):
        self.tmp.cleanup()

    def put(self, path, data):
        host = os.path.join(self.root, path)
        os.makedirs(os.path.dirname(host), exist_ok=True)
        with open(host, "wb") as f:
            f.write(data)
        subprocess.run(["git", "-C", self.root, "add", path], check=True)

    def drop(self, path):
        subprocess.run(["git", "-C", self.root, "rm", "-qf", path], check=True)

    def sync(self):
        got = mkimage.sync_src(self.img, self.root)
        self.assertEqual(fat32.fsck(self.img, "data"), [])
        return got

    def tree(self):
        with fat32.Volume(self.img, readonly=True, part="data") as v:
            return {p[len("/src/wiffer/"):]: v.read(p) for p, e in v.walk("/src/wiffer") if not e.is_dir}

    def test_layout(self):
        parts = fat32.partitions(self.img)
        self.assertEqual([p.type for p in parts], [fat32.ESP_TYPE, fat32.DATA_TYPE, mkimage.BIOS_BOOT_TYPE])
        ends = sorted((p.offset, p.offset + p.size) for p in parts)
        self.assertTrue(all(a[1] <= b[0] for a, b in zip(ends, ends[1:])))
        self.assertTrue(all(p.offset % MiB == 0 for p in parts))
        self.assertLessEqual(ends[-1][1], (2 << 30) - 33 * SECTOR)
        for part in ("esp", "data"):
            self.assertEqual(fat32.fsck(self.img, part), [])
        self.assertLess(os.stat(self.img).st_blocks * 512, 32 * MiB)
        # The backup header is the primary's mirror, also after Limine.
        with open(self.img, "rb") as f:
            f.seek(-SECTOR, 2)
            self.assertEqual(f.read(8), b"EFI PART")

    def test_damaged_table(self):
        with open(self.img, "r+b") as f:
            f.seek(SECTOR + 40)
            f.write(b"\xff")
        with self.assertRaises(ValueError):
            fat32.partitions(self.img)

    def test_sync(self):
        want = {"a.txt": b"one", "d/e/b.txt": b"two" * 5000, "d/c.txt": b"", ".hidden": b"h"}
        self.assertEqual(self.sync(), (4, 0))
        self.assertEqual(self.tree(), want)
        self.assertEqual(self.sync(), (0, 0))
        # The guest makes and edits files; only checkout changes are copied.
        with fat32.Volume(self.img, part="data") as v:
            v.write("/src/wiffer/built.o", b"guest")
            v.write("/src/wiffer/d/c.txt", b"edited")
        self.put("a.txt", b"one more")
        self.drop("d/e/b.txt")
        self.put("new", b"n")
        self.assertEqual(self.sync(), (2, 1))
        self.assertEqual(self.tree(), {"a.txt": b"one more", "d/c.txt": b"edited", ".hidden": b"h", "new": b"n",
                                       "built.o": b"guest"})
        with fat32.Volume(self.img, part="data") as v:
            self.assertFalse(v.exists("/src/wiffer/d/e"))  # emptied, so gone

    def test_file_and_directory_swap(self):
        self.sync()
        self.drop("a.txt")
        self.put("a.txt/x", b"now below")
        self.drop("d/e/b.txt")
        self.drop("d/c.txt")
        self.put("d", b"now a file")
        self.sync()
        self.assertEqual(self.tree(), {"a.txt/x": b"now below", "d": b"now a file", ".hidden": b"h"})

    def test_names_that_clash_on_fat(self):
        blob = subprocess.run(["git", "-C", self.root, "hash-object", "-w", "--stdin"], input=b"x",
                              capture_output=True, check=True).stdout.decode().strip()
        subprocess.run(["git", "-C", self.root, "update-index", "--add", "--cacheinfo", f"100644,{blob},A.TXT"], check=True)
        if not os.path.exists(os.path.join(self.root, "A.TXT")):  # a case-sensitive host
            with open(os.path.join(self.root, "A.TXT"), "wb") as f:
                f.write(b"x")
        with self.assertRaises(ValueError):
            self.sync()

    def test_hostile_manifest(self):
        h = "0" * 64
        got = mkimage.parse_manifest(f"{h} 3 ok\n{h} 3 ../up\n{h} 3 a//b\nzz 3 x\n{h} -1 y\n{h} 3 /abs\n\xff\n".encode())
        self.assertEqual(got, {"ok": (h, 3)})
        self.sync()
        with fat32.Volume(self.img, part="data") as v:
            v.write(mkimage.MANIFEST, b"\xff\0garbage" * 1000)
        self.assertEqual(self.sync(), (4, 0))

    def build(self, mark):
        """A stand-in for build/, whose files say `mark`."""
        build = os.path.join(self.tmp.name, "build")
        os.makedirs(build, exist_ok=True)
        for name in ("kernel.elf", "rootfs.tar"):
            with open(os.path.join(build, name), "wb") as f:
                f.write(f"{name} {mark} ".encode() * 1000)
        return build

    def boot(self, build, cmdline=""):
        got = mkimage.sync_boot(self.img, cmdline, build)
        self.assertEqual(fat32.fsck(self.img, "esp"), [])
        return got

    def marks(self):
        """What /boot's pairs say: kernel, rootfs, previous kernel, previous rootfs."""
        with fat32.Volume(self.img, readonly=True, part="esp") as v:
            return [v.read(p).split()[1].decode() if v.exists(p) else None
                    for p in ("/kernel.elf", "/rootfs.tar", "/kernel.elf.prev", "/rootfs.tar.prev")]

    def test_boot_files(self):
        build = self.build("one")
        self.assertEqual(len(self.boot(build)), 8)
        self.assertEqual(self.marks(), ["one"] * 4)
        self.assertEqual(self.boot(build), [])
        self.assertEqual(self.boot(build, "nodesktop"), ["/limine/limine.conf"])
        with fat32.Volume(self.img, readonly=True, part="esp") as v:
            conf = v.read("/limine/limine.conf").decode()
        head, first, second = conf.split("\n/")
        self.assertIn("timeout: 3\n", head)
        self.assertIn("default_entry: 1\n", head)
        for entry, name, suffix in ((first, "wiffer", ""), (second, "wiffer-previous", ".prev")):
            lines = [line.strip() for line in entry.strip().splitlines()]
            self.assertEqual(lines, [name, "protocol: limine", f"path: boot():/kernel.elf{suffix}",
                                     f"module_path: boot():/rootfs.tar{suffix}", "module_string: rootfs",
                                     "module_path: boot():/fat32-lfn.sparse", "module_string: fat32-lfn",
                                     "cmdline: nodesktop"])

    def install(self, mark):
        """What `wbuild install` leaves: the pair there becomes .prev."""
        with fat32.Volume(self.img, part="esp") as v:
            for p in mkimage.PAIR:
                v.write(p + ".prev", v.read(p))
                v.write(p, f"{p[1:]} {mark} ".encode() * 900)

    def test_an_installed_pair_stays(self):
        build = self.build("one")
        self.boot(build)
        self.install("guest")
        self.assertEqual(self.boot(build), [])
        self.assertEqual(self.boot(build, "nodesktop"), ["/limine/limine.conf"])
        self.assertEqual(self.marks(), ["guest", "guest", "one", "one"])
        # Another build on the host replaces it, both files even if only one changed.
        with open(os.path.join(build, "rootfs.tar"), "ab") as f:
            f.write(b"more")
        self.assertEqual(self.boot(build, "nodesktop"), ["/kernel.elf", "/rootfs.tar"])
        self.assertEqual(self.marks(), ["one"] * 4)
        self.assertEqual(self.boot(build, "nodesktop"), [])
        # And from then on it is the host's again; .prev stays the guest's.
        self.install("guest")
        self.assertEqual(self.boot(self.build("two"), "nodesktop"), ["/kernel.elf", "/rootfs.tar"])
        self.assertEqual(self.marks(), ["two", "two", "one", "one"])

    def test_an_install_cut_short(self):
        build = self.build("one")
        self.boot(build)
        self.install("guest")
        with fat32.Volume(self.img, part="esp") as v:
            v.remove("/kernel.elf")
        self.assertEqual(self.boot(build), ["/kernel.elf", "/rootfs.tar"])
        self.assertEqual(self.marks(), ["one"] * 4)
        with fat32.Volume(self.img, part="esp") as v:
            v.remove("/rootfs.tar.prev")
        self.assertEqual(self.boot(build), ["/kernel.elf.prev", "/rootfs.tar.prev"])

    def test_boot_manifest(self):
        build = self.build("one")
        self.boot(build)
        for bad in (None, b"\xff\0garbage" * 1000):  # an image from before there was one, a damaged one
            self.install("guest")
            with fat32.Volume(self.img, part="esp") as v:
                v.remove(mkimage.BOOT_MANIFEST)
                if bad:
                    v.write(mkimage.BOOT_MANIFEST, bad)
            self.assertEqual(self.boot(build), ["/kernel.elf", "/rootfs.tar"])
            self.assertEqual(self.boot(build), [])

    def test_our_compiler_is_only_in_a_stage_1_build(self):
        build, tar = self.build("one"), io.BytesIO()
        with tarfile.open(fileobj=tar, mode="w", format=tarfile.USTAR_FORMAT) as t:
            info = tarfile.TarInfo("./motd")
            info.size = 5
            t.addfile(info, io.BytesIO(b"hello"))
        os.makedirs(os.path.join(build, "user"))
        for name, data in (("rootfs.tar", tar.getvalue()), ("user/swallow", b"program" * 1000)):
            with open(os.path.join(build, name), "wb") as f:
                f.write(data)

        def names():
            with fat32.Volume(self.img, readonly=True, part="esp") as v:
                with tarfile.open(fileobj=io.BytesIO(v.read("/rootfs.tar"))) as t:
                    return {m.name: (m.mode, t.extractfile(m).read()) for m in t}
        self.boot(build)
        self.assertEqual(set(names()), {"./motd"})
        with mock.patch.dict(os.environ, WIFFER_STAGE1="1"):
            self.assertEqual(self.boot(build), ["/rootfs.tar"])
            self.assertEqual(names(), {"./motd": (0o644, b"hello"), "./bin/swallow": (0o755, b"program" * 1000)})
            self.assertEqual(self.boot(build), [])
            os.unlink(os.path.join(build, "user", "swallow"))
            with self.assertRaises(OSError):
                self.boot(build)

    def test_reserve_and_patch(self):
        with fat32.Volume(self.img, part="data") as v:
            v.reserve("/big", 1 << 30)
            v.patch("/big", 123456789, b"mark")
            self.assertEqual(v.stat("/big").size, 1 << 30)
        self.assertEqual(fat32.fsck(self.img, "data"), [])
        self.assertLess(os.stat(self.img).st_blocks * 512, 64 * MiB)


if __name__ == "__main__":
    unittest.main()
