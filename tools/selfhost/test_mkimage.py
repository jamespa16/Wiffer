"""Tests for mkimage.py: python3 -m unittest tools/selfhost/test_mkimage.py

Needs `limine` on PATH, not a build: the kernel and rootfs are stand-ins.
"""
import os
import subprocess
import sys
import tempfile
import unittest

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

    def test_boot_files(self):
        build = os.path.join(self.tmp.name, "build")
        os.mkdir(build)
        for name in ("kernel.elf", "rootfs.tar"):
            with open(os.path.join(build, name), "wb") as f:
                f.write(name.encode() * 1000)
        self.assertEqual(len(mkimage.sync_boot(self.img, "", build)), 6)
        self.assertEqual(mkimage.sync_boot(self.img, "", build), [])
        self.assertEqual(mkimage.sync_boot(self.img, "nodesktop", build), ["/limine/limine.conf"])
        self.assertEqual(fat32.fsck(self.img, "esp"), [])
        with fat32.Volume(self.img, readonly=True, part="esp") as v:
            conf = v.read("/limine/limine.conf").decode()
            self.assertIn("path: boot():/kernel.elf\n", conf)
            self.assertIn("cmdline: nodesktop\n", conf)
            self.assertEqual(v.read("/kernel.elf"), b"kernel.elf" * 1000)

    def test_reserve_and_patch(self):
        with fat32.Volume(self.img, part="data") as v:
            v.reserve("/big", 1 << 30)
            v.patch("/big", 123456789, b"mark")
            self.assertEqual(v.stat("/big").size, 1 << 30)
        self.assertEqual(fat32.fsck(self.img, "data"), [])
        self.assertLess(os.stat(self.img).st_blocks * 512, 64 * MiB)


if __name__ == "__main__":
    unittest.main()
