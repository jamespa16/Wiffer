#!/usr/bin/env python3
"""SH11: build and update the self-host disk image.

    tools/selfhost/mkimage.py [IMG] [--size 8G] [--cmdline "..."] [--fresh]
                              [--no-src]

A GPT disk (sparse on the host):

  partition 1  EFI System Partition, FAT32, 512 MiB, at /boot in Wiffer:
                 /EFI/BOOT/BOOTX64.EFI          Limine, for UEFI
                 /limine/limine-bios.sys        Limine, for BIOS
                 /limine/limine.conf            made from the repo's: `wiffer`
                                                and `wiffer-previous`
                 /kernel.elf /rootfs.tar /fat32-lfn.sparse
                                                of a WIFFER_STAGE1=1 build.sh,
                                                which puts into the rootfs what
                                                Wiffer needs to build itself
                 /kernel.elf.prev /rootfs.tar.prev   for `wiffer-previous`;
                                                `wbuild install` keeps them
                 /boot.manifest                 what was copied, below
  partition 2  Microsoft basic data, FAT32, the rest, at /disk in Wiffer:
                 /src/wiffer/...                the checkout's `git ls-files`
                 /src/wiffer.manifest           what was copied, below
                 /src/wiffer.reference          build/reference.sha256, if the
                                                build above has one: what
                                                `wbuild verify` compares with
  partition 3  BIOS boot, 1 MiB (physically first): Limine's second stage,
               which `limine bios-install` puts nowhere else on a GPT disk

Run on an existing image it brings it up to date: a file is copied when the
host's copy changed since the last run (the manifests have "sha256 size path"
per file) or is missing; files gone from the checkout are removed. Everything
else stays, including what the guest made or edited: sources in /disk, and a
kernel put into /boot by `wbuild install`, until the host builds another. The
kernel and its rootfs count as one file. --fresh starts over. Nothing may have the image open meanwhile.

Read results back with the same tool the harness uses:

    tests/fat32.py --part data cat build/selfhost.img /some/file
"""
import argparse
import hashlib
import os
import re
import struct
import subprocess
import sys
import time
import uuid
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "tests"))
import fat32  # noqa: E402
from fat32 import MiB, SECTOR  # noqa: E402

DEFAULT_IMAGE = os.path.join(ROOT, "build", "selfhost.img")
ESP_SIZE = 512 * MiB
ALIGN = MiB
BIOS_BOOT_TYPE = uuid.UUID("21686148-6449-6E6F-744E-656564454649")
SRC = "/src/wiffer"
MANIFEST = "/src/wiffer.manifest"
REFERENCE = "/src/wiffer.reference"
MAX_MANIFEST = 16 * MiB
BOOT_MANIFEST = "/boot.manifest"
PAIR = ("/kernel.elf", "/rootfs.tar")
MENU_SECONDS = 3


def gpt_header(at, other, table, first, last, disk, count, esize, crc):
    h = bytearray(struct.pack("<8sIIIIQQQQ16sQIII", b"EFI PART", 0x10000, 92, 0, 0, at, other, first, last,
                              disk.bytes_le, table, count, esize, crc))
    struct.pack_into("<I", h, 16, zlib.crc32(h))
    return bytes(h).ljust(SECTOR, b"\0")


def write_gpt(path, size, parts):
    """Make `path` a zeroed, sparse disk of `size` bytes with `parts`, a list
    of (type UUID, first byte, byte count, name)."""
    total, count, esize = size // SECTOR, 128, 128
    entries = bytearray(count * esize)
    for i, (kind, offset, length, name) in enumerate(parts):
        struct.pack_into("<16s16sQQQ72s", entries, i * esize, kind.bytes_le, uuid.uuid4().bytes_le,
                         offset // SECTOR, (offset + length) // SECTOR - 1, 0, name.encode("utf-16-le"))
    crc, n = zlib.crc32(entries), len(entries) // SECTOR
    disk = uuid.uuid4()
    first, last = 2 + n, total - 2 - n
    mbr = bytearray(SECTOR)
    struct.pack_into("<B3sB3sII", mbr, 446, 0, b"\x00\x02\x00", 0xEE, b"\xff\xff\xff", 1, min(total - 1, 0xFFFFFFFF))
    mbr[510:] = b"\x55\xAA"
    with open(path, "wb") as f:
        f.truncate(size)
        f.write(mbr)
        f.write(gpt_header(1, total - 1, 2, first, last, disk, count, esize, crc))
        f.write(entries)
        f.seek((total - 1 - n) * SECTOR)
        f.write(entries)
        f.write(gpt_header(total - 1, 1, total - 1 - n, first, last, disk, count, esize, crc))


def create(path, size):
    """A new image, both volumes formatted, with Limine's BIOS stages."""
    size -= size % ALIGN
    esp_at = 2 * ALIGN                       # after the BIOS boot partition
    data_at = esp_at + ESP_SIZE
    data_size = size - ALIGN - data_at       # (the backup table is in the last MiB)
    if data_size < 64 * MiB:
        raise ValueError(f"the image must be at least {(data_at + 65 * MiB) // MiB} MiB")
    write_gpt(path, size, [(fat32.ESP_TYPE, esp_at, ESP_SIZE, "Wiffer boot"),
                           (fat32.DATA_TYPE, data_at, data_size, "Wiffer data"),
                           (BIOS_BOOT_TYPE, ALIGN, ALIGN, "Limine BIOS")])
    fat32.mkfs(path, ESP_SIZE, "BOOT", offset=esp_at)
    fat32.mkfs(path, data_size, "WIFFER", offset=data_at, appends=True)
    subprocess.run(["limine", "bios-install", path, "3"], check=True, capture_output=True)


def limine_share():
    """As build.sh finds it."""
    if os.environ.get("LIMINE_SHARE"):
        return os.environ["LIMINE_SHARE"]
    where = subprocess.run(["limine", "--print-datadir"], capture_output=True, text=True)
    if where.returncode == 0 and where.stdout.strip():
        return where.stdout.strip()
    exe = subprocess.run(["which", "limine"], capture_output=True, text=True, check=True).stdout.strip()
    return os.path.join(os.path.dirname(os.path.dirname(os.path.realpath(exe))), "share", "limine")


def limine_conf(cmdline):
    """The ESP's limine.conf: the first entry of the repo's as `wiffer` (the
    default), booting the kernel at the root of the partition with this
    command line, and as `wiffer-previous` with the .prev pair that `wbuild
    install` keeps. The menu shows for a moment, on COM1 too."""
    with open(os.path.join(ROOT, "limine.conf")) as f:
        _, *entries = re.split(r"(?m)^(?=/)", f.read())
    entry = re.sub(r"(?m)^#.*\n", "", entries[0]).replace("boot():/boot/", "boot():/").rstrip() + "\n"
    entry = re.sub(r"(?m)^ *cmdline:.*\n", "", entry)
    entry = re.sub(r"\A/.*\n", "", entry)
    if cmdline:
        entry += f"    cmdline: {cmdline}\n"
    previous = entry
    for name in PAIR:
        if entry.count(f"boot():{name}\n") != 1:
            raise ValueError(f"limine.conf: the first entry doesn't boot {name}")
        previous = previous.replace(f"boot():{name}\n", f"boot():{name}.prev\n")
    return (f"timeout: {MENU_SECONDS}\nserial: yes\ndefault_entry: 1\n\n"
            f"/wiffer\n{entry}\n/wiffer-previous\n{previous}").encode()


def read(path):
    with open(path, "rb") as f:
        return f.read()


def mkdirs(v, path):
    parts = path.strip("/").split("/")
    for i in range(1, len(parts) + 1):
        if not v.exists(parts[:i]):
            v.mkdir(parts[:i])


def reference(build):
    """build/reference.sha256 if it is about the kernel and rootfs that are there, else None: a
    build without WIFFER_STAGE1=1 leaves an older one behind."""
    path = os.path.join(build, "reference.sha256")
    if not os.path.exists(path):
        return None
    data = read(path)
    hashes = {p: h for h, _, p in (line.partition("  ") for line in data.decode().splitlines())}
    for name in ("kernel.elf", "rootfs.tar"):
        if hashes.get("build/" + name) != hashlib.sha256(read(os.path.join(build, name))).hexdigest():
            return None
    return data


def sync_reference(img, kernel_dir=None):
    """Bring REFERENCE up to date, or remove it. True if it changed."""
    data = reference(kernel_dir or os.path.join(ROOT, "build"))
    with fat32.Volume(img, part="data") as v:
        old = v.read(REFERENCE) if v.exists(REFERENCE) else None
        if old == data:
            return False
        if data is None:
            v.remove(REFERENCE)
        else:
            mkdirs(v, os.path.dirname(REFERENCE))
            v.write(REFERENCE, data)
    return True


def sync_boot(img, cmdline, kernel_dir=None):
    """Bring the ESP's files up to date. Returns the names replaced."""
    share, build = limine_share(), kernel_dir or os.path.join(ROOT, "build")
    kernel, rootfs = PAIR
    groups = [  # copied together or not at all
        {"/EFI/BOOT/BOOTX64.EFI": read(os.path.join(share, "BOOTX64.EFI"))},
        {"/limine/limine-bios.sys": read(os.path.join(share, "limine-bios.sys"))},
        {"/limine/limine.conf": limine_conf(cmdline)},
        {kernel: read(os.path.join(build, "kernel.elf")), rootfs: read(os.path.join(build, "rootfs.tar"))},
        {"/fat32-lfn.sparse": read(os.path.join(ROOT, "tests", "fixtures", "fat32-lfn.sparse"))},
    ]
    changed = []
    with fat32.Volume(img, part="esp") as v:
        def same(path, data):
            return v.exists(path) and v.stat(path).size == len(data) and v.read(path) == data

        old = parse_manifest(v.read(BOOT_MANIFEST)) if v.exists(BOOT_MANIFEST) else {}
        new = {p[1:]: (hashlib.sha256(data).hexdigest(), len(data)) for g in groups for p, data in g.items()}
        stale = [g for g in groups if any(old.get(p[1:]) != new[p[1:]] or not v.exists(p) for p in g)]
        if stale:
            # What is being replaced counts as unknown until it's there.
            v.write(BOOT_MANIFEST, format_manifest({p: e for p, e in old.items()
                                                    if p in new and not any("/" + p in g for g in stale)}))
        for g in stale:
            if kernel in g and all(p[1:] in old for p in PAIR):
                if not all(v.exists(p) for p in PAIR):
                    print(f"{img}: /boot: half an installed pair (an install cut short?), replaced by the host's build")
                elif any(hashlib.sha256(v.read(p)).hexdigest() != old[p[1:]][0] for p in PAIR):
                    print(f"{img}: /boot: the host's new build replaces the pair installed in Wiffer")
            for path, data in g.items():
                if not same(path, data):
                    mkdirs(v, os.path.dirname(path))
                    v.write(path, data)
                    changed.append(path)
        # `wiffer-previous` boots from the start. Later it's `wbuild install`'s.
        if not all(v.exists(p + ".prev") for p in PAIR):
            for p in PAIR:
                v.write(p + ".prev", v.read(p))
                changed.append(p + ".prev")
        if new != old:
            v.write(BOOT_MANIFEST, format_manifest(new))
    return changed


def checkout_files(root):
    """{path: host path} of the tracked files that exist in the checkout."""
    out = subprocess.run(["git", "-C", root, "ls-files", "-z"], capture_output=True, check=True).stdout
    files, folded = {}, {}
    for name in out.decode().split("\0"):
        host = os.path.join(root, name)
        if not name or not os.path.isfile(host):
            continue
        # FAT names ignore case, for directories too.
        parts = name.split("/")
        for i in range(1, len(parts) + 1):
            p = "/".join(parts[:i])
            if folded.setdefault(p.upper(), p) != p:
                raise ValueError(f"{p} and {folded[p.upper()]} are one name on FAT")
        files[name] = host
    return files


def parse_manifest(data):
    """{path: (sha256, size)}; lines that make no sense are ignored (their
    files count as unknown, so they are copied again)."""
    out = {}
    for line in data[:MAX_MANIFEST].decode("utf-8", "replace").splitlines():
        m = re.fullmatch(r"([0-9a-f]{64}) (\d{1,12}) (.+)", line)
        if m and not any(c in ("", ".", "..") for c in m[3].split("/")):
            out[m[3]] = (m[1], int(m[2]))
    return out


def format_manifest(entries):
    return "".join(f"{h} {n} {p}\n" for p, (h, n) in sorted(entries.items())).encode()


def sync_src(img, root=ROOT):
    """Copy the checkout's changes to the data partition. Returns (files
    written, files removed)."""
    files = checkout_files(root)
    written = removed = 0
    with fat32.Volume(img, part="data") as v:
        mkdirs(v, SRC)
        old = parse_manifest(v.read(MANIFEST)) if v.exists(MANIFEST) else {}
        new = {}
        # Without a manifest while files change: an interrupted run copies
        # everything again instead of trusting it.
        def begin():
            if v.exists(MANIFEST):
                v.remove(MANIFEST)
        for path in sorted(old.keys() - files.keys(), reverse=True):
            begin()
            at = f"{SRC}/{path}"
            if v.exists(at) and not v.stat(at).is_dir:
                v.remove(at)
                removed += 1
            parent = os.path.dirname(at)
            while parent != SRC and v.exists(parent) and v.stat(parent).is_dir and not v.list(parent):
                v.remove(parent)
                parent = os.path.dirname(parent)
        for path, host in sorted(files.items()):
            data = read(host)
            new[path] = (hashlib.sha256(data).hexdigest(), len(data))
            at = f"{SRC}/{path}"
            if old.get(path) == new[path] and v.exists(at):
                continue
            begin()
            mkdirs(v, os.path.dirname(at))
            if v.exists(at) and v.stat(at).is_dir:  # was a directory in the checkout
                v.remove(at, recursive=True)
            v.write(at, data)
            written += 1
        if new != old or not v.exists(MANIFEST):
            v.write(MANIFEST, format_manifest(new))
    return written, removed


def make(img, size="8G", cmdline="", fresh=False, src=True):
    size = fat32.parse_size(size) if isinstance(size, str) else size
    if fresh or not os.path.exists(img):
        os.makedirs(os.path.dirname(os.path.abspath(img)), exist_ok=True)
        tmp = img + ".new"
        try:
            create(tmp, size)
            os.replace(tmp, img)
        finally:
            if os.path.exists(tmp):
                os.unlink(tmp)
        print(f"{img}: created, {size // MiB} MiB")
    boot = sync_boot(img, cmdline)
    if boot:
        print(f"{img}: /boot: {', '.join(p[1:] for p in boot)}")
    if sync_reference(img):
        print(f"{img}: /disk{REFERENCE}: {'the hashes of this build' if reference(os.path.join(ROOT, 'build')) else 'removed'}")
    if src:
        started = time.monotonic()
        written, removed = sync_src(img)
        if written or removed:
            print(f"{img}: /disk{SRC}: {written} files copied, {removed} removed "
                  f"({time.monotonic() - started:.1f} s)")


def main(argv=None):
    ap = argparse.ArgumentParser(description="Build or update the self-host disk image.")
    ap.add_argument("img", nargs="?", default=DEFAULT_IMAGE)
    ap.add_argument("--size", default="8G", help="of a new image (default 8G; sparse)")
    ap.add_argument("--cmdline", default="", help="the kernel command line")
    ap.add_argument("--fresh", action="store_true", help="start over, losing what is on the image")
    ap.add_argument("--no-src", action="store_true", help="leave /disk/src/wiffer alone")
    a = ap.parse_args(argv)
    try:
        make(a.img, a.size, a.cmdline, a.fresh, not a.no_src)
    except subprocess.CalledProcessError as e:
        err = e.stderr.decode(errors="replace") if isinstance(e.stderr, bytes) else e.stderr or ""
        print(f"mkimage.py: {' '.join(e.cmd)} failed: {err.strip()}", file=sys.stderr)
        return 1
    except (fat32.FATError, ValueError, OSError) as e:
        print(f"mkimage.py: {e}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
