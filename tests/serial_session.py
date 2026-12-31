#!/usr/bin/env python3
"""Boot the ISO headless, type commands over COM1, and check the output.

Usage:
    tests/serial_session.py                 run shell checks, then `selftest`
    tests/serial_session.py -c 'help' -c 'mem'   just print a transcript

    tests/serial_session.py -c 'help' --screendump build/screen.ppm

Each command is sent after the previous prompt ("> ") appears. Each
`fault <kind>` check boots its own QEMU (a fault halts the machine); those
boot in parallel with the main session. The main session also has a QEMU
monitor socket: the framebuffer console is checked pixel-for-pixel with
`screendump` against the serial transcript replayed through a tiny terminal
emulator and the same PSF font (only the console's viewport: the status bar
and window frame around it are checked separately). One more QEMU, without
isa-debug-exit, stays up after `fault ud` so the on-screen report can be
dumped. Exits non-zero if any expectation fails.
Assumes ./build.sh has already been run.
"""
import argparse, json, os, re, select, socket, struct, subprocess, sys, tempfile, time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(1, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "tools", "selfhost"))
import mkimage  # SH11: the self-host disk image
import fat32  # Phase Z: the host-side FAT32 tool (formats and checks images)
import wbuild_checks  # SH12: the `wbuild` section
import install_checks  # SH12: wbuild install, reboot, wiffer-previous

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ISO = os.path.join(ROOT, "build", "wiffer.iso")  # boots into the desktop
NODESKTOP_ISO = os.path.join(ROOT, "build", "wiffer-nodesktop.iso")  # cmdline `nodesktop`
# WIFFER_UEFI=1 boots through OVMF instead of SeaBIOS: WIFFER_OVMF (run.sh sets
# it), else Homebrew qemu's edk2, or without brew the ovmf package's (as run.sh).
def ovmf_path() -> str:
    if os.environ.get("WIFFER_OVMF"):
        return os.environ["WIFFER_OVMF"]
    try:
        prefix = subprocess.run(["brew", "--prefix", "qemu"], capture_output=True, text=True).stdout.strip()
    except OSError:
        found = ("/usr/share/OVMF/OVMF_CODE_4M.fd", "/usr/share/OVMF/OVMF_CODE.fd", "/usr/share/ovmf/OVMF.fd")
        return next((f for f in found if os.path.isfile(f)), "")
    return f"{prefix}/share/qemu/edk2-x86_64-code.fd"

def firmware_args(uefi: bool) -> list:
    return ["-drive", f"if=pflash,format=raw,readonly=on,file={ovmf_path()}"] if uefi else []

FIRMWARE = firmware_args(bool(os.environ.get("WIFFER_UEFI")))

# Virtual CPU count for every QEMU (run.sh --smp N sets WIFFER_SMP).
SMP = os.environ.get("WIFFER_SMP", "4")
ACCEL = ["-accel", "kvm"] if os.environ.get("WIFFER_KVM") == "1" else []

# Part 7: every QEMU gets a virtio-net NIC on QEMU's user-mode (SLIRP)
# network, unless run.sh --nonet (WIFFER_NONET=1) or Session(net=False).
# VK1: virtio 1.x only (disable-legacy=on), like the disk.
NONET = bool(os.environ.get("WIFFER_NONET"))
NET_ARGS = ["-netdev", "user,id=n0",
            "-device", "virtio-net-pci,netdev=n0,disable-legacy=on"]

# Phase V: the main session gets a fresh 64 MiB scratch disk (never
# build/disk.img) as a virtio-blk device, unless run.sh --nodisk
# (WIFFER_NODISK=1) or --nodisk here. Phase Y: it's FAT32 (made by
# fat32.mkfs, with a host-written /hello.txt), so the kernel mounts it at
# /disk.
DISK_MIB = 64
HOST_HELLO = b"hello from the host\n"
def disk_args(path):
    return ["-drive", f"file={path},if=none,id=vd0,format=raw",
            "-device", "virtio-blk-pci,drive=vd0,disable-legacy=on"]

def scratch_disk(mib=DISK_MIB, fat=True):
    """A raw image in a new temp dir: (path, dir to remove). FAT32 with
    /hello.txt, or with fat=False all zeros."""
    d = tempfile.mkdtemp(prefix="wifferdisk")
    path = os.path.join(d, "scratch.img")
    if fat:
        fat32.mkfs(path, mib << 20, "WIFFER")
        fat32.write_file(path, "/hello.txt", HOST_HELLO)
    else:
        with open(path, "wb") as f:
            f.truncate(mib << 20)
    return path, d

def usb_storage_args(path, n=0):
    """USB8: a raw image as a usb-storage device on the harness's xHCI
    (Session(usb_devices=...)): drive usbdisk<n>, device usbstorage<n>."""
    return ["-drive", f"file={path},if=none,id=usbdisk{n},format=raw",
            "-device", f"usb-storage,bus=xhci.0,drive=usbdisk{n},id=usbstorage{n}"]

def remove_disk(path, d):
    if os.path.exists(path):
        os.unlink(path)
    os.rmdir(d)

# Phase V: PCI and the disk, when the main session has one. Phase Y: /disk
# is the FAT32 scratch image (write, mkdir, mv, rm, df, fsck, disks).
DISK_CHECKS = [
    ("lspci", "1af4:1042 01.00"),
    ("lspci", "00:00.0 8086:29c0 06.00 host bridge"),
    ("disks", "vda   64 MiB    131072"),
    ("help", "disks           list block devices"),
    ("disks", "  /disk\r\n"),
    ("mount", "vda on /disk: FAT32 'WIFFER'"),
    ("cat /disk/hello.txt", "hello from the host"),
    ("cat /disk/HELLO.TXT", "hello from the host"),
    ("write /disk/w.txt written here", "> "),
    ("cat /disk/w.txt", "\r\nwritten here\r\n"),
    ("mkdir /disk/dir", "> "),
    ("mv /disk/w.txt /disk/dir", "> "),
    ("cat /disk/dir/w.txt", "\r\nwritten here\r\n"),
    ("cat /disk/w.txt", "cat: /disk/w.txt: no such file or directory"),
    ("mv /disk/dir/w.txt /", "mv: /disk/dir/w.txt: can't move across filesystems"),
    ("rm /disk/dir", "rm: /disk/dir: directory not empty"),
    ("rm /disk", "rm: /disk: mount point busy"),
    ("rm -r /disk/dir", "> "),
    ("ls /disk/dir", "ls: /disk/dir: no such file or directory"),
    ("write /disk/kept.txt kept for the host", "> "),
    ("mkdir /disk/Sub", "> "),
    ("mkdir /disk/sub", "mkdir: /disk/sub: already exists"),
    ("df", "/disk: vda 'WIFFER', 0.0 of 63.0 MiB used, 129008 clusters of 512 bytes"),
    ("sync", "> "),
    ("fsck /disk", "fsck: /disk: clean"),
    ("help", "umount <dir>    sync and unmount a disk"),
]
NODISK_CHECKS = [
    ("disks", "no disks"),
    ("lspci", "00:00.0 8086:29c0 06.00 host bridge"),
    ("ls /disk", "ls: /disk: no such file or directory"),
    ("mount", "> "),
]

# VK0: GPU sections. run.sh --gpu (WIFFER_GPU=1) adds a session with a
# virtio-vga (2D virtio-gpu) in place of the default VGA; run.sh --venus
# (WIFFER_VENUS=1) one with virtio-vga-gl (3D, blob, Venus) on shareable
# RAM (memfd; POSIX shm on macOS) with an EGL headless display (GL refuses
# `-display none`). The venus section reports SKIP, not FAIL, when the host
# can't run it.
GPU = bool(os.environ.get("WIFFER_GPU"))
VENUS = bool(os.environ.get("WIFFER_VENUS"))
SELFHOST = bool(os.environ.get("WIFFER_SELFHOST"))  # SH11: run.sh --test --selfhost
GPU_ARGS = ["-vga", "none", "-device", "virtio-vga"]
# The QEMU binary (WIFFER_QEMU, else PATH's), and the one the venus
# sections use: WIFFER_VENUS_QEMU, else the same. run.sh sets
# WIFFER_VENUS_QEMU on macOS to tools/build-qemu-venus-mac.sh's build.
QEMU = os.environ.get("WIFFER_QEMU") or "qemu-system-x86_64"
VENUS_QEMU = os.environ.get("WIFFER_VENUS_QEMU") or QEMU
MACOS = sys.platform == "darwin"
if MACOS:
    # VENUS_ROADMAP.md "VK0 macOS host recipe": no memfd; ANGLE is GL ES only.
    VENUS_ARGS = ["-object", "memory-backend-shm,id=mem,size=1G,share=on", "-machine", "memory-backend=mem",
                  "-vga", "none", "-device", "virtio-vga-gl,hostmem=1G,blob=true,venus=true"]
    VENUS_DISPLAY = "egl-headless,gl=es"
else:
    VENUS_ARGS = ["-object", "memory-backend-memfd,id=mem,size=1G,share=on", "-machine", "memory-backend=mem",
                  "-vga", "none", "-device", "virtio-vga-gl,hostmem=1G,blob=true,venus=true"]
    VENUS_DISPLAY = "egl-headless,gl=on"

# USB0/USB7: every machine has a qemu-xhci with a usb-tablet and a usb-kbd,
# and the `usb` section runs (the default since USB7; WIFFER_USB=0, from
# run.sh --nousb, leaves them out). QEMU routes input
# that names no console (HMP sendkey / mouse_move / mouse_button, QMP
# input-send-event without `device`) to the first *unbound* handler that
# takes it, and a usb-kbd activates itself at realize, so it would take
# every sendkey from the PS/2 keyboard (and a tablet the guest polls takes
# mouse_button, USB4). So the harness binds both USB devices to the display
# (`display=<id>`): console-less input keeps going to PS/2, as every
# existing check expects, and input meant for USB names that display
# (Session.input_send(..., usb=True)). Findings: USB_ROADMAP.md, USB0.
USB = os.environ.get("WIFFER_USB", "1") != "0"
USB_DISPLAY_ID = "wifferdisplay"
USB_TABLET_ID = "usbtablet"
USB_KBD_ID = "usbkbd"

def usb_args(extra_args, root_devices=True) -> tuple:
    """(`extra_args` plus an xHCI with a tablet and keyboard bound to the
    display device, that display's id): the -device that follows `-vga
    none` gets an id, or a plain VGA (the q35 default) is added with one.
    root_devices=False: the xHCI alone (USB8's hub section adds its own)."""
    args = list(extra_args)
    if "-vga" in args and args[args.index("-vga") + 1] == "none":
        i = args.index("-device", args.index("-vga"))
        if ",id=" not in args[i + 1]:
            args[i + 1] += f",id={USB_DISPLAY_ID}"
        display = re.search(r",id=([^,]+)", args[i + 1]).group(1)
    else:
        args = ["-vga", "none", "-device", f"VGA,id={USB_DISPLAY_ID}"] + args
        display = USB_DISPLAY_ID
    args += ["-device", "qemu-xhci,id=xhci"]
    if root_devices:
        args += ["-device", f"usb-tablet,bus=xhci.0,id={USB_TABLET_ID},display={display}",
                 "-device", f"usb-kbd,bus=xhci.0,id={USB_KBD_ID},display={display}"]
    return args, display

def qemu_has_device(name: str, qemu: str = QEMU) -> bool:
    """True if this QEMU lists the device in `-device help`."""
    try:
        out = subprocess.run([qemu, "-device", "help"], capture_output=True, text=True,
                             timeout=30).stdout
    except (OSError, subprocess.TimeoutExpired):
        return False
    return f'name "{name}"' in out

PROMPT = b"> "


def boot_timeout(timeout: float) -> float:
    """The wait for the first prompt. Up to a dozen QEMUs boot at once (fault
    checks, desktop/editor/terminal sessions, Phase Y's disk boots), and
    under OVMF with -smp 4 that load pushed boots past 10 s. A pass returns
    as soon as the prompt shows, so the long ceiling costs nothing."""
    return max(timeout, 60.0)
# The prompt is coloured (Phase G): "> " wrapped in SGR escapes.
SGR = rb"(?:\x1b\[[0-9;]*m)*"
PROMPT_RE = re.compile(rb"(?:\n|\x1b\[H)" + SGR + rb"> " + SGR)

def _readme_wc():
    data = open(os.path.join(ROOT, "rootfs", "README"), "rb").read()
    lines, words = data.count(b"\n"), len(data.split())
    return f"{lines} {words} {len(data)}"

README_WC = _readme_wc()  # what /bin/wc prints for /README

# (input, substring expected in the output that follows it)
CHECKS = [
    ("help", "echo <text>"),
    ("echo hello world", "hello world"),
    ("echo  spaced   out ", "spaced   out"),
    ("ehco\x7f\x7f\x7fcho fixed", "fixed"),
    ("bogus", "unknown command: bogus"),
    ("fb", "framebuffer: "),
    ("mem", "frames: "),
    ("mem", "heap: "),
    ("peek 0", "peek: address must be non-null"),
    ("peek zz", "usage: peek"),
    ("clear", "\x1b[2J"),
    ("fault", "usage: fault"),
    ("help", "uptime"),
    ("help", "count primes below n"),
    # Phase D: [String: Int] shell variables.
    ("help", "set <name> <n>"),
    ("set answer 42", "> "),
    ("set neg -7", "> "),
    ("set answer 43", "> "),
    ("get answer", "43"),
    ("get neg", "-7"),
    ("get missing", "get: not set: missing"),
    ("set bad x1", "usage: set"),
    ("vars", "answer = 43\r\nneg = -7\r\n(2 variables)"),
    ("help", "mouse           PS/2 mouse"),
    # Phase J: compositor stats.
    ("gfx", " layers, last frame "),
    # Display scaling: QEMU's EDID is 100 DPI, so auto is 1x; changing it
    # needs the desktop.
    ("scale", "scale: 1x (auto), screen "),
    ("scale 2", "scale: the desktop isn't running"),
    ("scale 9", "usage: scale [1|2|3|auto]"),
    # Phase G: line editing over serial with terminal escape sequences.
    # ecXX, Left x2, "ho", End, Backspace x2, " hi" -> "echo hi".
    ("ecXX\x1b[D\x1b[Dho\x1b[F\x7f\x7f hi", "\r\nhi\r\n"),
    ("cho home\x1b[He\x1b[4~!", "\r\nhome!\r\n"),           # Home = ESC[H, End = ESC[4~
    ("cho tilde\x1b[1~e", "\r\ntilde\r\n"),                  # Home = ESC[1~
    ("echo abXc\x1b[D\x1b[D\x1b[3~", "\r\nabc\r\n"),         # Delete = ESC[3~
    ("echo aXbc\x1bOD\x1bOD\x7f", "\r\nabc\r\n"),            # Left = ESC O D, backspace mid-line
    ("cho ctrl\x01e\x05!", "\r\nctrl!\r\n"),                 # Ctrl-A, Ctrl-E
    ("echo gone\x15echo kept", "\r\nkept\r\n"),              # Ctrl-U
    ("echo first", "first"),
    ("echo second", "second"),
    ("\x1b[A\x1b[A", "\r\nfirst\r\n"),                       # history: Up x2
    ("\x1b[A\x1b[A\x1b[B", "\r\nfirst\r\n"),                 # Up x2 (first, second), Down
    ("typed\x1b[A\x1b[B", "unknown command: typed"),         # Down restores the typed line
    ("upt\t", "uptime: "),                                   # tab completion, unique
    ("h\t", "halt  help  history"),                          # ambiguous: candidates listed
    ("history", "  echo first\r\n"),
    ("help", "history         list the command history"),
    ("color", "color: white (7) on black (0)"),
    ("color pink 0", "color: unknown colour: pink"),
    ("color 1", "usage: color <fg> <bg>"),
    # Phase M: RAM filesystem seeded from the rootfs.tar Limine module.
    ("cat /README", "Wiffer RAM filesystem\r\n\r\nThese files were packed into rootfs.tar"),
    ("ls /", "  README\r\n"),
    ("ls /src", "  hello.swift\r\n"),
    ("cat /src/hello.swift", "struct Greeter {"),
    ("mkdir /tmp", "> "),
    ("cd /tmp", "> "),
    ("write note hello  file", "> "),
    ("pwd", "\r\n/tmp\r\n"),
    ("cat note", "\r\nhello  file\r\n"),
    ("mv note ../moved", "> "),
    ("cd ..", "> "),
    ("cat moved", "\r\nhello  file\r\n"),
    ("rm moved tmp", "> "),
    ("cat /moved", "cat: /moved: no such file or directory"),
    # README, motd, src/hello.swift, 13 files in /fonts (Part 8), and
    # Part 8 /etc files and the /bin programs; the counts change with rootfs.
    ("df", " files, "),
    # Phase 6C: programs from /bin run in ring 3; crashes are reported and
    # the shell carries on.
    ("ls /bin", "  hello\r\n"),
    ("hello", "\r\nHello from ring 3!\r\n"),
    ("bigtest floats", "floats: 30 + 24 numbers from text, 10 strided ok"),
    ("args one two", "argc=3\r\nargv[0]=args\r\nargv[1]=one\r\nargv[2]=two\r\n"),
    # The text line: "\u00e9" and "e" with a combining accent are equal and one key.
    ("alloc", "alloc: text true false 2 27 27 2 true\r\nalloc: checksum 67415360436\r\n"),
    ("crash null", "(crash): page fault at 0x8, rip 0x100_0000_"),
    ("crash ud", "(crash): invalid opcode, rip 0x100_0000_"),
    ("crash hlt", "(crash): general protection fault, rip 0x100_0000_"),
    ("crash stack", "(crash): page fault at 0x7f7f_ffef_f"),
    ("crash exit", "crash: exit status 3"),
    ("echo still here", "\r\nstill here\r\n"),
    ("/bin/hello", "Hello from ring 3!"),
    ("nosuchprog", "unknown command: nosuchprog"),
    ("help", "ps              list processes"),
    ("kill 9999", "kill: no such process: 9999"),
    # Phase 6E: the ported commands give the built-ins' output.
    ("/bin/ls /src", "  hello.swift\r\n"),
    ("/bin/ls /", "  README\r\n"),
    ("/bin/ls /nosuch", "ls: /nosuch: no such file or directory"),
    ("/bin/cat /src/hello.swift", "struct Greeter {"),
    ("/bin/cat /moved", "cat: /moved: no such file or directory"),
    ("/bin/echo hello world", "hello world"),
    ("/bin/wc /README", f"{README_WC} /README"),
    ("/bin/hexdump /motd", "00000000  57 65 6c 63 6f 6d 65 20  74 6f 20 57 69 66 66 65  |Welcome to Wiffe|"),
    # Pipelines: every stage is a program (a bare name is /bin/<name>).
    ("/bin/cat /README | /bin/wc", f"\r\n{README_WC}\r\n"),
    ("cat /README | wc", f"\r\n{README_WC}\r\n"),
    ("cat /README | cat | cat | wc", f"\r\n{README_WC}\r\n"),
    ("cat /README | hexdump", "|Wiffer RAM files|"),
    ("cat /README | nosuchprog", "nosuchprog: command not found"),
    ("cat /README |", "syntax error: empty command in pipeline"),
    ("/bin/iotest", " 0 failed"),
    ("/bin/iotest /disk", " 0 failed"),
    ("echo after the programs", "\r\nafter the programs\r\n"),
]
# USB1: without USB (--nousb) there is no controller, and the driver does nothing.
if not USB:
    CHECKS += [("usb", "\r\nno xHCI controller\r\n"), ("usb log", "usb log: empty"),
               ("lsusb", "lsusb: no xHCI controller")]

MOUSE_RE = re.compile(r"mouse: x=(\d+) y=(\d+) buttons=(\d+)")

# Typed on the PS/2 keyboard through the QEMU monitor (`sendkey`), so these
# exercise IRQ1 + the scancode decoder end to end: (keys, expected output).
# The shell echoes keystrokes over serial, then runs the line.
KEYBOARD_CHECKS = [
    (["e", "c", "h", "o", "spc", "h", "i", "ret"], "echo hi\r\nhi\r\n"),
    (["e", "c", "h", "o", "spc", "shift-h", "i", "shift-1", "spc", "x", "backspace", "y", "ret"],
     "\r\nHi! y\r\n"),
    # Phase G: PS/2 arrows, End, Up (history), Tab.
    (["e", "c", "h", "o", "spc", "b", "left", "a", "end", "c", "ret"], "\r\nabc\r\n"),
    (["up", "ret"], "\r\nabc\r\n"),
    (["u", "p", "t", "tab", "ret"], "uptime: "),
]

# Phase K: `windows` output and the WM's decoration colours (window.swift).
# The taskbar's "+ Apps" menu (window_user.swift guiApps), top to bottom.
LAUNCHER_APPS = ["clock", "sysmon", "browse", "vkinfo", "vkcompute", "vkspin"]
WINDOW_RE = re.compile(r"window #(\d+) x=(-?\d+) y=(-?\d+) w=(\d+) h=(\d+)( focused)? '([^']*)'")
BUTTON_RE = re.compile(r"button x=(\d+) y=(\d+) w=(\d+) h=(\d+) '([^']*)'")
TITLE_FOCUSED, TITLE_UNFOCUSED = bytes.fromhex("1E5AA8"), bytes.fromhex("3C3C3C")
TASKBAR_BG = bytes.fromhex("202830")
# Phase N: EditorColors (editor_window.swift).
EDITOR_GUTTER_BG, EDITOR_STATUS_BG = bytes.fromhex("2B303B"), bytes.fromhex("2E7D32")

UPTIME_RE = re.compile(r"uptime: (\d+\.\d\d) s \((\d+) ticks\)")

# fault <kind> -> strings the exception report must contain. After the report
# the kernel writes 2 to isa-debug-exit, so QEMU exits with (2 << 1) | 1.
EXCEPTION_STATUS = 5
FAULT_CHECKS = [
    ("ud", ["*** EXCEPTION 6: #UD invalid opcode", "rip    0xffffffff8"]),
    ("de", ["*** EXCEPTION 0: #DE divide error", "rip    0xffffffff8"]),
    ("pf", ["*** EXCEPTION 14: #PF page fault", "error  0x0000000000000002",
            "cr2    0x0000700000000000"]),
    ("gp", ["*** EXCEPTION 13: #GP general protection fault", "rip    0xffffffff8"]),
    ("df", ["*** EXCEPTION 8: #DF double fault", "rsp    0x0000700000000000"]),
    # BUGS.md #2: a kernel allocation the heap can't satisfy is reported and
    # halts (it used to trap as #UD, or hand a raw allocate() address 0).
    ("oom", ["*** KERNEL OUT OF MEMORY ***", "size   1099511627776", "*** System halted. ***"]),
]
# Phase S: a fault on an AP (CPU 1) stops the others and reports its CPU.
if int(SMP) >= 2:
    FAULT_CHECKS.append(("ap", ["*** EXCEPTION 6: #UD invalid opcode", "cpu    1", "rip    0xffffffff8"]))


class Session:
    def __init__(self, extra_args=(), monitor=False, exit_device=True, iso=ISO, net=True, hostfwd=None,
                 display="none", qemu=None, mem="1G", firmware=None, reboots=False,
                 usb=None, usb_devices=(), usb_root=True):
        """`firmware`: QEMU arguments (default: BIOS, or OVMF with
        WIFFER_UEFI). `reboots`: a reset starts the machine again instead of
        ending QEMU."""
        self.monitor_path = None
        self.mon = None  # connected monitor socket, opened on first use
        self.qmp_path = None  # USB0: the QMP socket beside it
        self.qmp_sock = None
        self.qmp_events = []  # asynchronous QMP events seen so far
        self.cursor = None  # mouse sprite (x, y) on screen, if known
        self.usb_display = None  # USB0: the display the USB devices are bound to
        if usb is None:
            usb = USB
        if usb:
            extra_args, self.usb_display = usb_args(extra_args, root_devices=usb_root)
            # USB8: more devices on the xHCI (after it: QEMU creates devices
            # in command-line order), e.g. usb_storage_args(...).
            extra_args = list(extra_args) + list(usb_devices)
        mon = "none"
        if monitor:  # a short path: unix socket paths are limited to ~104 bytes
            self.mondir = tempfile.mkdtemp(prefix="wiffer")
            self.monitor_path = os.path.join(self.mondir, "mon.sock")
            mon = f"unix:{self.monitor_path},server,nowait"
            self.qmp_path = os.path.join(self.mondir, "qmp.sock")
            extra_args = list(extra_args) + ["-qmp", f"unix:{self.qmp_path},server,nowait"]
        args = [qemu or QEMU, "-M", "q35", "-m", mem, "-cpu", "max", "-smp", SMP,
                *(["-cdrom", iso, "-boot", "d"] if iso else []), *([] if reboots else ["-no-reboot"]), "-display", display,
                "-serial", "stdio", "-monitor", mon, *ACCEL, *(FIRMWARE if firmware is None else firmware), *extra_args]
        if net and not NONET:
            args += NET_ARGS
            if hostfwd:  # Part 7D: (host port, guest port) for `tcplisten`
                i = args.index("user,id=n0")
                args[i] += f",hostfwd=tcp:127.0.0.1:{hostfwd[0]}-:{hostfwd[1]}"
        if exit_device:  # without it, a fault or selftest leaves QEMU running
            args += ["-device", "isa-debug-exit,iobase=0xf4,iosize=0x04"]
        self.p = subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  stderr=subprocess.STDOUT)
        self.out = b""
        self.log = b""  # everything received, for the screen emulator

    def _read(self, remaining):
        """Next chunk of output: None on timeout, b"" at EOF."""
        r, _, _ = select.select([self.p.stdout], [], [], remaining)
        if not r:
            return None
        chunk = os.read(self.p.stdout.fileno(), 4096)
        self.log += chunk
        return chunk

    def read_until(self, needle: bytes, timeout=10.0) -> bytes:
        if needle == PROMPT:
            return self.read_prompt(timeout)
        deadline = time.time() + timeout
        while needle not in self.out:
            remaining = deadline - time.time()
            if remaining <= 0 or self.p.poll() is not None:
                break
            chunk = self._read(remaining)
            if chunk == b"":
                break
            if chunk:
                self.out += chunk
        idx = self.out.find(needle)
        if idx < 0:
            got, self.out = self.out, b""
            return got
        got, self.out = self.out[: idx + len(needle)], self.out[idx + len(needle):]
        return got

    def read_prompt(self, timeout=10.0) -> bytes:
        """Read up to a shell prompt: "> " at line start or right after a clear."""
        deadline = time.time() + timeout
        while True:
            m = PROMPT_RE.search(self.out)
            if m:
                got, self.out = self.out[: m.end()], self.out[m.end():]
                return got
            remaining = deadline - time.time()
            if remaining <= 0 or self.p.poll() is not None:
                got, self.out = self.out, b""
                return got
            chunk = self._read(remaining)
            if chunk == b"":
                got, self.out = self.out, b""
                return got
            if chunk:
                self.out += chunk

    def send(self, text: str):
        for ch in text.encode() + b"\r":
            self.p.stdin.write(bytes([ch]))
            self.p.stdin.flush()
            time.sleep(0.005)  # don't overrun the 16-byte UART FIFO

    def monitor(self, cmd: str, timeout=10.0) -> str:
        """Run a QEMU monitor (HMP) command and return its output. QEMU's
        monitor socket takes one client, so every command shares a connection."""
        if self.mon is None:
            deadline = time.time() + timeout
            while True:
                try:
                    self.mon = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
                    self.mon.connect(self.monitor_path)
                    break
                except OSError:
                    self.mon.close()
                    self.mon = None
                    if time.time() > deadline:
                        raise
                    time.sleep(0.05)
            self._monitor_read(timeout)  # banner + first prompt
        self.mon.sendall(cmd.encode() + b"\n")
        return self._monitor_read(timeout)

    def _monitor_read(self, timeout) -> str:
        buf = b""
        deadline = time.time() + timeout
        while not buf.endswith(b"(qemu) "):
            remaining = deadline - time.time()
            if remaining <= 0:
                break
            r, _, _ = select.select([self.mon], [], [], remaining)
            if not r:
                break
            chunk = self.mon.recv(4096)
            if not chunk:
                break
            buf += chunk
        return buf.decode(errors="replace")

    # ---- USB0: QMP (input-send-event, device_del / device_add) ----

    def qmp(self, execute: str, arguments=None, timeout=10.0):
        """Run a QMP command; returns its "return" value, or raises
        RuntimeError with QMP's error. Events that arrive meanwhile go to
        self.qmp_events. Like the monitor, one shared connection."""
        if self.qmp_sock is None:
            deadline = time.time() + timeout
            while True:
                try:
                    self.qmp_sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
                    self.qmp_sock.connect(self.qmp_path)
                    break
                except OSError:
                    self.qmp_sock.close()
                    self.qmp_sock = None
                    if time.time() > deadline:
                        raise
                    time.sleep(0.05)
            self._qmp_buf = b""
            self._qmp_message(timeout)  # the greeting
            self._qmp_send("qmp_capabilities", None, timeout)
        return self._qmp_send(execute, arguments, timeout)

    def _qmp_send(self, execute, arguments, timeout):
        msg = {"execute": execute}
        if arguments is not None:
            msg["arguments"] = arguments
        self.qmp_sock.sendall(json.dumps(msg).encode() + b"\n")
        while True:
            reply = self._qmp_message(timeout)
            if reply is None:
                raise RuntimeError(f"QMP {execute}: no reply")
            if "event" in reply:
                self.qmp_events.append(reply)
                continue
            if "error" in reply:
                raise RuntimeError(f"QMP {execute}: {reply['error'].get('desc', reply['error'])}")
            return reply.get("return")

    def _qmp_message(self, timeout):
        """The next JSON line from QMP, or None on timeout/EOF."""
        deadline = time.time() + timeout
        while b"\n" not in self._qmp_buf:
            remaining = deadline - time.time()
            if remaining <= 0:
                return None
            r, _, _ = select.select([self.qmp_sock], [], [], remaining)
            if not r:
                return None
            chunk = self.qmp_sock.recv(4096)
            if not chunk:
                return None
            self._qmp_buf += chunk
        line, self._qmp_buf = self._qmp_buf.split(b"\n", 1)
        return json.loads(line)

    def qmp_wait_event(self, name: str, timeout=10.0):
        """Wait for (and consume) a QMP event by name; None on timeout."""
        deadline = time.time() + timeout
        while True:
            for i, e in enumerate(self.qmp_events):
                if e.get("event") == name:
                    return self.qmp_events.pop(i)
            remaining = deadline - time.time()
            if remaining <= 0:
                return None
            if self.qmp_sock is None:
                self.qmp("query-status")
                continue
            m = self._qmp_message(remaining)
            if m is not None and "event" in m:
                self.qmp_events.append(m)

    def input_send(self, events, usb=False):
        """QMP input-send-event. `events` are QMP InputEvent dicts; helpers:
        abs_event / rel_event / btn_event / key_event. usb=True sends them to
        the display the USB devices are bound to (so they reach the tablet /
        usb-kbd); otherwise QEMU routes them like HMP input (PS/2). Note:
        QMP's `device` names a *display*, not an input device: naming any
        other device aborts QEMU 10.2 under -display none."""
        args = {"events": events}
        if usb:
            assert self.usb_display, "no USB devices on this machine"
            args["device"] = self.usb_display
        return self.qmp("input-send-event", args)

    def device_del(self, dev_id: str, timeout=10.0) -> bool:
        """device_del, then wait for DEVICE_DELETED (USB unplug completes
        asynchronously). True once it is gone."""
        self.qmp("device_del", {"id": dev_id})
        # A device with children (a usb-storage's SCSI disk, a hub's
        # devices) sends one event each: wait for this device's own.
        deadline = time.time() + timeout
        while True:
            e = self.qmp_wait_event("DEVICE_DELETED", max(0.05, deadline - time.time()))
            if e is None:
                return False
            if e.get("data", {}).get("device") == dev_id:
                return True

    def device_add(self, driver: str, **props):
        """device_add driver with properties (id=..., bus=..., display=...)."""
        self.qmp("device_add", {"driver": driver, **props})

    def sendkeys(self, keys):
        for k in keys:
            self.monitor(f"sendkey {k}")
            time.sleep(0.02)

    def screendump(self, path: str, timeout=10.0):
        """Write the display to `path` (PPM); the prompt returns once written."""
        if os.path.exists(path):
            os.unlink(path)
        self.monitor(f"screendump {path}", timeout)

    # ---- Phase K: driving the desktop ----

    def command(self, cmd: str, timeout=10.0) -> str:
        """Type a shell command over serial; its output up to the next prompt."""
        self.send(cmd)
        return self.read_prompt(timeout).decode(errors="replace")

    def warp(self, x: int, y: int):
        """Put the kernel's pointer at (x, y) (the `warp` command): QEMU's
        mouse_move is relative and may be scaled, so absolute positions come
        from the kernel."""
        got = self.command(f"warp {x} {y}")
        assert f"warp: x={x} y={y}" in got, got

    def pointer(self):
        """The kernel's idea of the pointer: (x, y, buttons)."""
        m = MOUSE_RE.search(self.command("mouse"))
        return tuple(int(g) for g in m.groups()) if m else None

    def click(self, x: int, y: int):
        """Left click at (x, y): warp there, then press and release through
        the monitor (mouse_button sends a packet without movement)."""
        self.warp(x, y)
        self.monitor("mouse_button 1")
        time.sleep(0.15)
        self.monitor("mouse_button 0")
        time.sleep(0.15)

    def drag(self, frm, by):
        """Press at `frm`, move by `by` with mouse_move (relative, maybe
        scaled), release. Returns where the kernel says the pointer ended."""
        self.warp(*frm)
        self.monitor("mouse_button 1")
        time.sleep(0.15)
        self.monitor(f"mouse_move {by[0]} {by[1]}")
        time.sleep(0.2)
        end = self.pointer()
        self.monitor("mouse_button 0")
        time.sleep(0.15)
        return end[:2] if end else None

    def windows(self):
        """`windows`: ({id: (x, y, w, h, focused, title)}, [(x, y, w, h, label)])."""
        out = self.command("windows")
        wins = {int(m[0]): (int(m[1]), int(m[2]), int(m[3]), int(m[4]), bool(m[5]), m[6])
                for m in WINDOW_RE.findall(out)}
        buttons = [(int(m[0]), int(m[1]), int(m[2]), int(m[3]), m[4]) for m in BUTTON_RE.findall(out)]
        return wins, buttons

    def pixel_at(self, x: int, y: int, path: str):
        """The pixel at (x, y) of a fresh screendump (RGB bytes)."""
        self.screendump(path)
        w, h, pix = read_ppm(path)
        return pixel(w, pix, x, y)

    def wait_pixel(self, x: int, y: int, want, path: str, timeout=3.0, equal=True):
        """Poll screendumps until the pixel at (x, y) is (or, with
        equal=False, isn't) `want`; returns the last pixel seen."""
        deadline = time.time() + timeout
        while True:
            px = self.pixel_at(x, y, path)
            if (px == want) == equal or time.time() > deadline:
                return px
            time.sleep(0.2)

    def close(self):
        if self.mon is not None:
            self.mon.close()
        if self.qmp_sock is not None:
            self.qmp_sock.close()
        self.p.kill()
        self.p.wait()
        if self.monitor_path:
            for path in (self.monitor_path, self.qmp_path):
                if os.path.exists(path):
                    os.unlink(path)
            os.rmdir(self.mondir)


# ---- Screen check: replay the serial log, render it, compare pixels ----------

FONT = os.path.join(ROOT, "fonts", "spleen-8x16.psfu")
# The kernel's 16-colour palette (console.swift ansiColor). Console defaults:
# ANSI 7 on 0. The status bar is black on cyan; an alert is white on red.
PALETTE = [bytes(((c >> 16) & 255, (c >> 8) & 255, c & 255)) for c in [
    0x000000, 0xAA0000, 0x00AA00, 0xAA5500, 0x0000AA, 0xAA00AA, 0x00AAAA, 0xAAAAAA,
    0x555555, 0xFF5555, 0x55FF55, 0xFFFF55, 0x5555FF, 0xFF55FF, 0x55FFFF, 0xFFFFFF]]
STATUS_BG, ALERT_BG = PALETTE[6], PALETTE[1]
# Boot line giving the console's place on screen (inside the window frame,
# under the status bar).
LAYOUT_RE = re.compile(rb"console: (\d+)x(\d+) cells at row (\d+) col (\d+) of (\d+)x(\d+)")


def load_psf1(path):
    """(glyph bitmaps, height, codepoint -> glyph, fallback glyph), like PSFFont."""
    d = open(path, "rb").read()
    assert d[:2] == b"\x36\x04", "not a PSF1 font"
    count, h = (512 if d[2] & 1 else 256), d[3]
    glyphs = [d[4 + g * h: 4 + (g + 1) * h] for g in range(count)]
    cmap, i, g, seq = {}, 4 + count * h, 0, False
    while d[2] & 2 and g < count and i + 1 < len(d):
        v = struct.unpack_from("<H", d, i)[0]
        i += 2
        if v == 0xFFFF:
            g, seq = g + 1, False
        elif v == 0xFFFE:
            seq = True
        elif not seq:
            cmap.setdefault(v, g)
    return glyphs, h, cmap, cmap.get(0xFFFD, cmap.get(0x3F, 0))


def emulate(log: bytes, cols: int, rows: int):
    """The subset of the kernel Console that the shell uses: text, CR, LF,
    BS, tab, deferred wrap, ESC[J/H/K/A/B/C/D and SGR colours. Returns
    (grid of (char, fg, bg), row, col)."""
    fg, bg, bold = 7, 0, False

    def blank():
        return (" ", fg + 8 if bold and fg < 8 else fg, bg)

    grid = [[blank()] * cols for _ in range(rows)]
    r = c = 0

    def line_feed():
        nonlocal grid, r
        if r + 1 < rows:
            r += 1
        else:
            grid = grid[1:] + [[blank()] * cols]

    def clear(start, end):  # cell indices, end exclusive
        for i in range(start, end):
            grid[i // cols][i % cols] = blank()

    def sgr(p):
        nonlocal fg, bg, bold
        if not p:
            p = [0]
        i = 0
        while i < len(p):
            v = p[i]
            if v == 0:
                fg, bg, bold = 7, 0, False
            elif v == 1:
                bold = True
            elif v == 22:
                bold = False
            elif 30 <= v <= 37:
                fg = v - 30
            elif v == 39:
                fg = 7
            elif 40 <= v <= 47:
                bg = v - 40
            elif v == 49:
                bg = 0
            elif 90 <= v <= 97:
                fg = v - 90 + 8
            elif 100 <= v <= 107:
                bg = v - 100 + 8
            i += 1

    text = log.decode("utf-8", errors="replace")
    i = 0
    while i < len(text):
        ch = text[i]
        i += 1
        if ch == "\x1b":
            m = re.match(r"\[([0-9;?]*)([@-~])", text[i:])
            if not m:
                continue
            i += m.end()
            args, op = m.group(1).replace("?", ""), m.group(2)
            p = [int(x) if x else 0 for x in args.split(";")] if args else []
            n = (p[0] if p else 0) or 1
            here = r * cols + min(c, cols - 1)
            if op == "m":
                sgr(p)
            elif op == "J":
                mode = p[0] if p else 0
                clear(*{0: (here, rows * cols), 1: (0, here + 1)}.get(mode, (0, rows * cols)))
            elif op in "Hf":
                p += [0, 0]
                r, c = min(p[0] or 1, rows) - 1, min(p[1] or 1, cols) - 1
            elif op == "K":
                mode, start = (p[0] if p else 0), r * cols
                clear(*{0: (here, start + cols), 1: (start, here + 1)}.get(mode, (start, start + cols)))
            elif op == "A":
                r, c = max(r - n, 0), min(c, cols - 1)
            elif op == "B":
                r, c = min(r + n, rows - 1), min(c, cols - 1)
            elif op == "C":
                c = min(c + n, cols - 1)
            elif op == "D":
                c = max(min(c, cols - 1) - n, 0)
        elif ch == "\r":
            c = 0
        elif ch == "\n":
            c = 0
            line_feed()
        elif ch == "\b":
            c = max(c - 1, 0)
        elif ch == "\t":
            c = min((c // 8 + 1) * 8, cols - 1)
        elif ch >= " " and ch != "\x7f":
            if c >= cols:
                c = 0
                line_feed()
            grid[r][c] = (ch, fg + 8 if bold and fg < 8 else fg, bg)
            c += 1
    return grid, r, min(c, cols - 1)


def read_ppm(path):
    data = open(path, "rb").read()
    fields, pos = [], 0
    while len(fields) < 4:  # magic, width, height, maxval
        m = re.compile(rb"\s*(\S+)").match(data, pos)
        fields.append(m.group(1))
        pos = m.end()
    assert fields[0] == b"P6" and fields[3] == b"255", fields
    return int(fields[1]), int(fields[2]), data[pos + 1:]


def pixel(w, pix, x, y):
    o = (y * w + x) * 3
    return pix[o:o + 3]


def layout(s: Session):
    """(console cols, rows, origin row, origin col, screen cols, rows) from the boot log."""
    m = LAYOUT_RE.search(s.log)
    assert m, "no console layout line in the boot log"
    return tuple(int(g) for g in m.groups())


def check_screen(s: Session, path: str, timeout=5.0, grab=None):
    """Compare the console viewport with the emulated transcript; None if it
    matches, else the first wrong cell. The status bar and window frame
    around it aren't in the transcript and are checked separately. Retries
    for a while: the kernel flushes only once it waits for input, which is
    after it has sent the prompt. `grab` (else a screendump to `path`)
    returns the screen as (w, h, RGB bytes)."""
    glyphs, gh, cmap, fallback = load_psf1(FONT)
    cols, rows, top, left, _, _ = layout(s)
    skip = set()  # cells under the mouse sprite (11x17 px) aren't text
    if s.cursor:
        x, y = s.cursor
        skip = {(r - top, c - left) for r in range(y // gh, (y + 16) // gh + 1)
                for c in range(x // 8, (x + 10) // 8 + 1)}
    deadline = time.time() + timeout
    while True:
        while True:  # take in output still in flight (e.g. the prompt's SGR)
            chunk = s._read(0.05)
            if not chunk:
                break
            s.out += chunk
        if grab:
            w, h, pix = grab()
        else:
            s.screendump(path)
            w, h, pix = read_ppm(path)
        grid, cr, cc = emulate(s.log, cols, rows)
        bad = None
        for r in range(rows):
            for c in range(cols):
                ch, fgi, bgi = grid[r][c]
                bits = glyphs[cmap.get(ord(ch), fallback)]
                if (r, c) in skip:
                    continue
                fg, bg = PALETTE[fgi], PALETTE[bgi]
                if (r, c) == (cr, cc):  # the cursor is drawn inverted
                    fg, bg = bg, fg
                for y in range(gh):
                    off = (((top + r) * gh + y) * w + (left + c) * 8) * 3
                    want = b"".join(fg if (bits[y] >> (7 - x)) & 1 else bg for x in range(8))
                    if pix[off: off + 24] != want:
                        bad = (r, c, ch)
                        break
                if bad:
                    break
            if bad:
                break
        if not bad or time.time() > deadline:
            return bad
        time.sleep(0.25)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("-c", "--command", action="append", help="command to send (repeatable)")
    ap.add_argument("--timeout", type=float, default=10.0)
    ap.add_argument("--screendump", metavar="PPM", help="with -c: dump the display at the end")
    ap.add_argument("--nodesktop", action="store_true", help="with -c: boot the full-screen shell")
    ap.add_argument("--web-only", action="store_true", help="run only the Phase 8I web checks (one QEMU)")
    ap.add_argument("--js-only", action="store_true", help="run only the Phase 9F /bin/js checks (one QEMU)")
    ap.add_argument("--test262", action="store_true", help="T13: run a test262 sample with /bin/js test262 in QEMU (one QEMU)")
    ap.add_argument("--test262-stride", type=int, default=int(os.environ.get("WIFFER_TEST262_QEMU_STRIDE", "16")),
                    help="with --test262: every Nth test of each directory (default 16, the hosttest sample)")
    ap.add_argument("--nodisk", action="store_true", default=bool(os.environ.get("WIFFER_NODISK")),
                    help="no scratch virtio disk on the main session")
    ap.add_argument("--gpu-only", action="store_true", help="run only the VK `gpu` section (virtio-vga)")
    ap.add_argument("--venus-only", action="store_true", help="run only the VK `venus` section (virtio-vga-gl)")
    ap.add_argument("--usb-only", action="store_true", help="run only the USB sections (qemu-xhci; usb, usb-storage, usb-hub)")
    ap.add_argument("--usb-storage-only", action="store_true", help="run only the USB8 usb-storage sections")
    ap.add_argument("--usb-hub-only", action="store_true", help="run only the USB8 usb-hub section")
    ap.add_argument("--wbuild-only", action="store_true", help="run only the SH12 `wbuild` section (one QEMU)")
    ap.add_argument("--selfhost-only", action="store_true", help="run only the SH11 `selfhost` section and SH14's `selfhost-build` (their own disk images)")
    ap.add_argument("--install-only", action="store_true", help="run only the SH12 `selfhost-install` sections (BIOS and UEFI)")
    opts = ap.parse_args()
    if opts.wbuild_only:  # development: just /bin/wbuild
        n = wbuild_section(opts.timeout)
        print(f"{n} wbuild check failure(s)")
        return 1 if n else 0
    if opts.selfhost_only:
        n = selfhost_section(opts.timeout) + selfhost_build_section()
        print(f"{n} selfhost check failure(s)")
        return 1 if n else 0
    if opts.install_only:
        n = install_section(opts.timeout)
        print(f"{n} selfhost-install check failure(s)")
        return 1 if n else 0
    if opts.web_only:  # development: just the 8I browser session
        w = Session(monitor=True)
        try:
            n = web_checks(w, opts.timeout)
            print(f"{n} web check failure(s)")
            return 1 if n else 0
        finally:
            w.close()
    if opts.usb_hub_only:
        n = usb_hub_section(opts.timeout)
        print(f"{n} usb-hub check failure(s)")
        return 1 if n else 0
    if opts.usb_storage_only:
        n = usb_storage_section(opts.timeout)
        print(f"{n} usb-storage check failure(s)")
        return 1 if n else 0
    if opts.usb_only:  # development: just the USB sections
        n = usb_section(opts.timeout)
        print(f"{n} usb check failure(s)")
        return 1 if n else 0
    if opts.gpu_only or opts.venus_only:  # development: just the VK sections
        n = 0
        if opts.gpu_only:
            n += gpu_section(opts.timeout)
        if opts.venus_only:
            n += venus_section(opts.timeout)
        print(f"{n} gpu/venus check failure(s)")
        return 1 if n else 0
    if opts.test262:  # T13: the test262 sample inside the OS
        return test262_qemu(opts.timeout, opts.test262_stride)
    if opts.js_only:  # development: just the 9F session
        j = Session(monitor=True)
        try:
            n = js_checks(j, opts.timeout)
            print(f"{n} js check failure(s)")
            return 1 if n else 0
        finally:
            j.close()
    print(f"harness: -smp {SMP}" + (", no disk" if opts.nodisk else f", {DISK_MIB} MiB scratch disk"))
    disk, disk_dir = (None, None) if opts.nodisk else scratch_disk()
    # USB8: with a disk, the main session also gets a blank USB disk, so
    # the selftest's mass storage checks (raw block I/O, BOT recovery) run.
    usb_disk = None if opts.nodisk or not USB or opts.command else scratch_disk(mib=8, fat=False)

    # Each fault halts its machine, so every kind gets its own QEMU, booted now
    # so they run alongside the main session.
    faults = [] if opts.command else [(kind, want, Session()) for kind, want in FAULT_CHECKS]
    # (Faults and the fault screen boot the default ISO: the desktop, with
    # the shell in a terminal window; the report bypasses the compositor.)
    fault_screen = None if opts.command else Session(monitor=True, exit_device=False)
    # The Part 2 checks (full-screen shell, screen vs serial, selftest) boot
    # the `nodesktop` entry (Phase L).
    s = Session(monitor=True, iso=NODESKTOP_ISO if opts.nodesktop or not opts.command else ISO,
                extra_args=disk_args(disk) if disk else (), hostfwd=(TCP_FWD_HOST, TCP_FWD_GUEST),
                usb_devices=usb_storage_args(usb_disk[0]) if usb_disk else ())
    # Phase K runs on its own machine: `desktop` switches the full-screen
    # shell to the WM (the console becomes window #1).
    desk = None if opts.command else Session(monitor=True, iso=NODESKTOP_ISO)
    ed = None if opts.command else Session(monitor=True)  # Phase N, in the boot desktop
    term = None if opts.command else Session(monitor=True)  # Phase L, in the boot desktop
    pre = None if opts.command else Session(monitor=True)  # Phase 6D, in the boot desktop
    gui = None if opts.command else Session(monitor=True)  # Phase 6F, in the boot desktop
    web = None if opts.command else Session(monitor=True)  # Phase 8H, the browser, in the boot desktop
    web8i = None if opts.command else Session(monitor=True)  # Phase 8I, the browser against tests/web_server.py
    jsx = None if opts.command else Session(monitor=True)  # Phase 9F, /bin/js, in the boot desktop
    # Phase Y: persistence (boot 1 of 2, in the desktop, on its own FAT32
    # image) and mkfs on a blank image. Not with --nodisk.
    persist = blank = None
    if not opts.command and not opts.nodisk:
        persist_img = scratch_disk()
        persist = Session(monitor=True, extra_args=disk_args(persist_img[0]))
        blank_img = scratch_disk(fat=False)
        blank = Session(iso=NODESKTOP_ISO, extra_args=disk_args(blank_img[0]))
    try:
        boot = s.read_prompt(boot_timeout(opts.timeout))
        if not PROMPT_RE.search(boot):
            print(boot.decode(errors="replace"))
            print("FAIL: no prompt after boot")
            return 1
        if opts.command:
            sys.stdout.write(boot.decode(errors="replace"))
            for cmd in opts.command:
                s.send(cmd)
                sys.stdout.write(s.read_prompt(opts.timeout).decode(errors="replace"))
            print()
            if opts.screendump:
                time.sleep(0.5)  # let the console flush
                s.screendump(os.path.abspath(opts.screendump))
            return 0
        failures = 0
        for cmd, want in CHECKS:
            s.send(cmd)
            got = s.read_prompt(opts.timeout).decode(errors="replace")
            ok = want in got
            failures += not ok
            print(f"{'PASS' if ok else 'FAIL'}: {cmd!r}" + ("" if ok else f"\n  wanted {want!r}\n  got {got!r}"))
        print(f"{len(CHECKS) - failures}/{len(CHECKS)} shell checks passed")

        disk_failures = 0
        for cmd, want in (NODISK_CHECKS if opts.nodisk else DISK_CHECKS):
            s.send(cmd)
            got = s.read_prompt(opts.timeout).decode(errors="replace")
            ok = want in got
            disk_failures += not ok
            print(f"{'PASS' if ok else 'FAIL'}: {cmd!r} (disk)" + ("" if ok else f"\n  wanted {want!r}\n  got {got!r}"))
        failures += disk_failures

        # uptime: the tick count must grow between two calls.
        samples = []
        for _ in range(2):
            s.send("uptime")
            m = UPTIME_RE.search(s.read_prompt(opts.timeout).decode(errors="replace"))
            samples.append(int(m.group(2)) if m else None)
            time.sleep(0.3)
        ok = None not in samples and samples[1] > samples[0]
        failures += not ok
        print(f"{'PASS' if ok else 'FAIL'}: uptime advances (ticks {samples})")

        failures += smp_checks(s, opts.timeout)
        failures += memory_checks(s, opts.timeout)
        failures += process_checks(s, opts.timeout)
        failures += program_io_checks(s, opts.timeout, "6E")
        failures += net_checks(s, opts.timeout)

        # fault <kind>: a report, then QEMU exits via isa-debug-exit.
        for kind, want, fs in faults:
            got = fs.read_prompt(opts.timeout)
            fs.send(f"fault {kind}")
            status, rest = wait_exit(fs, opts.timeout)
            got = (got + rest).decode(errors="replace")
            missing = [w for w in want if w not in got]
            ok = status == EXCEPTION_STATUS and not missing
            failures += not ok
            print(f"{'PASS' if ok else 'FAIL'}: fault {kind}" + ("" if ok else
                  f"\n  exit status {status} (want {EXCEPTION_STATUS}), missing {missing}\n  got {got!r}"))

        # The fault report on screen: QEMU stays up (no isa-debug-exit), so
        # the display can be dumped. A white-on-red header and footer in the
        # console, and the status bar turned red.
        if fault_screen:
            fs = fault_screen
            fs.read_prompt(opts.timeout)
            fs.send("fault ud")
            got = fs.read_until(b"System halted", opts.timeout).decode(errors="replace")
            dump = os.path.join(ROOT, "build", "fault.ppm")
            time.sleep(0.3)
            fs.screendump(dump)
            w, h, pix = read_ppm(dump)
            cols, rows, top, left, _, _ = layout(fs)
            red_rows = set()
            for y in range(top * 16, (top + rows) * 16, 4):
                if pixel(w, pix, left * 8 + 1, y) == ALERT_BG:
                    red_rows.add(y // 16)
            ok = ("System halted" in got and pixel(w, pix, w - 4, 8) == ALERT_BG
                  and len(red_rows) == 2)
            failures += not ok
            print(f"{'PASS' if ok else 'FAIL'}: fault report on screen (red rows {sorted(red_rows)}), see {dump}")

        # PS/2 keyboard: keys typed through the monitor reach the shell.
        for keys, want in KEYBOARD_CHECKS:
            s.sendkeys(keys)
            got = s.read_prompt(opts.timeout).decode(errors="replace")
            ok = want in got
            failures += not ok
            print(f"{'PASS' if ok else 'FAIL'}: keyboard {' '.join(keys)}" + ("" if ok else
                  f"\n  wanted {want!r}\n  got {got!r}"))

        # PS/2 mouse: relative moves and a button press through the monitor.
        def mouse_state():
            s.send("mouse")
            m = MOUSE_RE.search(s.read_prompt(opts.timeout).decode(errors="replace"))
            return tuple(int(g) for g in m.groups()) if m else None
        before = mouse_state()
        s.monitor("mouse_move 40 30")
        s.monitor("mouse_button 1")
        time.sleep(0.2)
        after = mouse_state()
        s.monitor("mouse_button 0")
        ok = (before is not None and after is not None and after[0] > before[0]
              and after[1] > before[1] and after[2] == 1)
        failures += not ok
        print(f"{'PASS' if ok else 'FAIL'}: mouse moves right/down, left button ({before} -> {after})")
        if after:
            s.cursor = after[:2]

        # Mouse sprite: drawn over the console, in front of the text.
        if s.cursor:
            dump = os.path.join(ROOT, "build", "cursor.ppm")
            time.sleep(0.3)
            s.screendump(dump)
            w, h, pix = read_ppm(dump)
            x, y = s.cursor
            def px(px_x, px_y):
                o = (px_y * w + px_x) * 3
                return pix[o:o + 3]
            # Art row 4 is "XoooX": outline at col 0, fill at cols 1-3.
            ok = px(x, y + 4) == b"\0\0\0" and px(x + 2, y + 4) == b"\xff\xff\xff"
            failures += not ok
            print(f"{'PASS' if ok else 'FAIL'}: mouse sprite drawn at {s.cursor}")

        # Phase G: `color` changes the console's default colours on screen.
        cols, rows, top, left, scols, srows = layout(s)
        dump = os.path.join(ROOT, "build", "color.ppm")
        # The bottom-right console cell: blank (prompt lines are short).
        bx, by = (left + cols - 1) * 8 + 4, (top + rows - 1) * 16 + 8
        for cmd, want, colour in [("color yellow blue", "color: yellow on blue", 4),
                                  ("color white black", "color: white on black", 0)]:
            s.send(cmd)
            got = s.read_prompt(opts.timeout).decode(errors="replace")
            deadline, px = time.time() + 5, None
            while time.time() < deadline:
                s.screendump(dump)
                w, h, pix = read_ppm(dump)
                px = pixel(w, pix, bx, by)
                if px == PALETTE[colour]:
                    break
                time.sleep(0.25)
            ok = want in got and px == PALETTE[colour]
            failures += not ok
            print(f"{'PASS' if ok else 'FAIL'}: {cmd} (background pixel {px.hex() if px else None})"
                  + ("" if ok else f"\n  got {got!r}"))

        # Phase G4: status bar on the top row (black on cyan, the clock
        # ticking) and a window frame around the console.
        dump = os.path.join(ROOT, "build", "status.ppm")
        s.screendump(dump)
        w, h, before = read_ppm(dump)
        time.sleep(1.2)
        s.screendump(dump)
        w, h, after = read_ppm(dump)
        band = slice(0, w * 16 * 3)
        corner = [pixel(w, after, x, (top - 1) * 16 + y) for x in range(8) for y in range(16)]
        border = [pixel(w, after, x, (top + 3) * 16 + y) for x in range(8) for y in range(16)]
        ok = (pixel(w, after, w - 4, 8) == STATUS_BG and before[band] != after[band]
              and PALETTE[6] in corner and PALETTE[6] in border
              and top == 2 and left == 1 and cols == scols - 2 and rows == srows - 3)
        failures += not ok
        print(f"{'PASS' if ok else 'FAIL'}: status bar updates, window frame drawn"
              f" (console {cols}x{rows} at row {top} col {left} of {scols}x{srows})")

        # Framebuffer console: the screen must show exactly what serial got,
        # first after a clear, then after line editing (cursor moves, erases,
        # completion lists, colours), then after scrolling well past the bottom.
        dump = os.path.join(ROOT, "build", "screen.ppm")
        for label, cmds in [("after clear", ["clear", "echo screen check"]),
                            ("after editing", ["ecXX\x1b[D\x1b[Dho\x1b[F\x7f\x7f hi", "h\t",
                                               "\x1b[A", "abc\x1b[D\x1b[D\x1b[3~\x01x"]),
                            ("after scrolling", ["help"] * 5 + ["echo bottom line"])]:
            for cmd in cmds:
                s.send(cmd)
                s.read_prompt(opts.timeout)
            bad = check_screen(s, dump)
            failures += bad is not None
            print(f"{'PASS' if not bad else 'FAIL'}: screen matches serial {label}" + ("" if not bad else
                  f"\n  first mismatch at row {bad[0]} col {bad[1]} (want {bad[2]!r}), see {dump}"))

        if desk:
            failures += desktop_checks(desk, opts.timeout)
        if ed:
            failures += editor_checks(ed, opts.timeout)
        if term:
            failures += terminal_checks(term, opts.timeout)
        if pre:
            failures += preempt_desktop_checks(pre, opts.timeout)
        if gui:
            failures += gui_checks(gui, opts.timeout)
        if web:
            failures += browse_checks(web, opts.timeout)
        if web8i:
            failures += web_checks(web8i, opts.timeout)
        if jsx:
            failures += js_checks(jsx, opts.timeout)
        if blank:
            failures += mkfs_checks(blank, blank_img[0], opts.timeout)
        if persist:
            failures += persistence_checks(persist, persist_img[0], opts.timeout)
        if not opts.nodisk:
            failures += wbuild_section(opts.timeout)
        # VK0: the GPU sections (each boots its own QEMU; only when asked).
        if GPU:
            failures += gpu_section(opts.timeout)
        if VENUS:
            failures += venus_section(opts.timeout)
        if USB:  # USB0: the xHCI section (its own QEMU); on by default (USB7)
            failures += usb_section(opts.timeout)
        if SELFHOST:
            failures += selfhost_section(opts.timeout)
            failures += selfhost_build_section()
            failures += install_section(opts.timeout)

        failures += desktop_selftests(opts.timeout)

        # The boot mounted the scratch image (or, with --nodisk, there was none).
        mounted = b"vda: FAT32 'WIFFER' mounted at /disk" in s.log
        ok = mounted != opts.nodisk
        failures += not ok
        print(f"{'PASS' if ok else 'FAIL'}: boot " + ("left /disk out (no disk)" if opts.nodisk else
              "mounted vda at /disk"))

        # In-kernel self-tests: QEMU exits with (code << 1) | 1.
        # All of it (over 900 checks, some of which wait on programs) has to
        # end in this time: 10 s was too short on a loaded machine.
        s.send("selftest")
        started, limit = time.monotonic(), max(opts.timeout, 60.0)
        status, rest = wait_exit(s, limit)
        sys.stdout.write(rest.decode(errors="replace"))
        print(f"selftest: {time.monotonic() - started:.1f} s (limit {limit:.0f} s)")
        if status != 1:
            print(f"FAIL: selftest exit status {status} (want 1)")
            return 1
        if USB:  # USB1: the selftest ran the xHCI checks (a No-Op command)
            ok = b"ok   USB1: a No-Op command completes with Success" in rest
            failures += not ok
            print(f"{'PASS' if ok else 'FAIL'}: usb: the selftest runs a No-Op command on the xHCI")
        if usb_disk:  # USB8: and the mass storage checks on the blank USB disk
            ok = (b"ok   USB8: write/read/flush round trip on the USB disk's last sector" in rest
                  and b"ok   USB8: a forced Bulk-Only reset recovery" in rest)
            failures += not ok
            print(f"{'PASS' if ok else 'FAIL'}: usb: the selftest runs the USB disk checks (block I/O, BOT recovery)")
        # Phase Y: the scratch image, written by the kernel, read on the host.
        if disk:
            problems = fat32.fsck(disk)
            kept = fat32.read_file(disk, "/kept.txt")
            # (OVMF keeps its emulated variable store in NvVars on any FAT
            # volume it finds, so a UEFI boot adds that file.)
            names = sorted(e.name for e in fat32.list_dir(disk) if e.name != "NvVars")
            ok = not problems and kept == b"kept for the host\n" and names == ["Sub", "hello.txt", "kept.txt"]
            failures += not ok
            print(f"{'PASS' if ok else 'FAIL'}: host reads the main session's /disk (fsck clean, kept.txt)"
                  + ("" if ok else f"\n  problems {problems}, kept {kept!r}, names {names}"))
        return 1 if failures else 0
    finally:
        s.close()
        if disk_dir:
            remove_disk(disk, disk_dir)
        if usb_disk:
            remove_disk(*usb_disk)
        for sess, img in ((persist, persist_img if persist else None), (blank, blank_img if blank else None)):
            if sess:
                sess.close()
                remove_disk(*img)
        for _, _, fs in faults:
            fs.close()
        if fault_screen:
            fault_screen.close()
        if desk:
            desk.close()
        if ed:
            ed.close()
        if term:
            term.close()
        if pre:
            pre.close()
        if gui:
            gui.close()
        if web:
            web.close()
        if web8i:
            web8i.close()
        if jsx:
            jsx.close()


def fake_dns_server():
    """Part 7C: a UDP DNS responder on the host (127.0.0.1, ephemeral port).
    The guest reaches it at 10.0.2.2:<port> (SLIRP maps the gateway address to
    the host), so `host <name> 10.0.2.2:<port>` works without touching
    SLIRP's own DNS forwarder. Returns (port, stop). Besides good answers it
    serves hostile ones: a self-referencing compression pointer, a truncated
    reply and an oversize rdlength, which the guest must reject cleanly."""
    import threading
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.bind(("127.0.0.1", 0))
    sock.settimeout(0.2)
    port = sock.getsockname()[1]
    stopping = threading.Event()

    def labels(name):
        return b"".join(bytes([len(p)]) + p.encode() for p in name.split(".")) + b"\0"

    def reply(query, answers, rcode=0):
        qend = 12
        while query[qend] != 0:
            qend += query[qend] + 1
        question = query[12:qend + 5]
        head = query[:2] + bytes([0x81, 0x80 | rcode]) + b"\0\1" + len(answers).to_bytes(2, "big") + b"\0\0\0\0"
        return head + question + b"".join(answers)

    def a_rr(owner, ip, ttl=60):
        return owner + b"\0\1\0\1" + ttl.to_bytes(4, "big") + b"\0\4" + bytes(map(int, ip.split(".")))

    def serve():
        while not stopping.is_set():
            try:
                data, addr = sock.recvfrom(512)
            except socket.timeout:
                continue
            except OSError:
                return
            if len(data) < 17:
                continue
            i, parts = 12, []
            while data[i]:
                parts.append(data[i + 1:i + 1 + data[i]].decode())
                i += data[i] + 1
            name = ".".join(parts).lower()
            me = b"\xc0\x0c"
            if name == "test.wiffer.example":
                out = reply(data, [a_rr(me, "192.0.2.77")])
            elif name in ("www.wiffer.example", "www2.wiffer.example"):  # (two: the cache keeps no aliases)
                target = labels("test.wiffer.example")
                cname = me + b"\0\5\0\1" + (60).to_bytes(4, "big") + len(target).to_bytes(2, "big") + target
                out = reply(data, [cname, a_rr(labels("test.wiffer.example"), "192.0.2.77")])
            elif name == "nx.wiffer.example":
                out = reply(data, [], rcode=3)
            elif name == "loop.wiffer.example":
                # The answer's owner name is a pointer to itself.
                pos = len(reply(data, []))
                out = reply(data, [bytes([0xC0 | pos >> 8, pos & 255]) + b"\0\1\0\1\0\0\0\x3c\0\4\1\2\3\4"])
            elif name == "trunc.wiffer.example":
                out = reply(data, [a_rr(me, "192.0.2.78")])[:-3]
            elif name == "huge.wiffer.example":
                out = reply(data, [me + b"\0\1\0\1\0\0\0\x3c\xff\xff\1\2\3\4"])
            else:
                continue
            sock.sendto(out, addr)

    thread = threading.Thread(target=serve, daemon=True)
    thread.start()

    def stop():
        stopping.set()
        thread.join(1.0)
        sock.close()
    return port, stop


def free_port():
    """An unused 127.0.0.1 TCP port (bound, then released)."""
    with socket.socket() as so:
        so.bind(("127.0.0.1", 0))
        return so.getsockname()[1]

# Part 7D: `tcplisten` in the main session is reached through SLIRP hostfwd.
TCP_FWD_HOST = free_port()
TCP_FWD_GUEST = 7777

def fnv1a64(data: bytes, h=0xcbf29ce484222325) -> int:
    for b in data:
        h = ((h ^ b) * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF
    return h

def http_server(body: bytes):
    """Part 7D: a Python HTTP server on 127.0.0.1 (ephemeral port) serving
    `body` at /data (the guest reaches it at 10.0.2.2). Returns (port, stop)."""
    import http.server, threading
    class Handler(http.server.BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.0"
        def do_GET(self):
            if self.path != "/data":
                self.send_error(404)
                return
            self.send_response(200)
            self.send_header("Content-Type", "application/octet-stream")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        def log_message(self, *args):
            pass
    srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    def stop():
        srv.shutdown()
        srv.server_close()
    return srv.server_address[1], stop

def tcp_checks(s: Session, timeout: float, check):
    """Part 7D on the machine: download 1 MiB from the host over SLIRP and
    compare hashes; a closed port is refused; the host connects in through
    hostfwd to `tcplisten`, which echoes 256 KiB back."""
    import random
    body = random.Random(7).randbytes(1 << 20)
    want = f"{fnv1a64(body):016x}"
    port, stop = http_server(body)
    try:
        got = s.command(f"tcpget 10.0.2.2 {port} /data", 60.0)
        m = re.search(r"tcpget: (\d+) body bytes .*fnv1a ([0-9a-f]{16}), (\d+) ms, (\d+) KiB/s", got)
        ok = check(m is not None and m.group(1) == str(len(body)) and m.group(2) == want and "200 OK" in got,
                   "net: tcpget downloads 1 MiB from the host, hash matches", repr(got))
        if ok:
            print(f"harness: 1 MiB over SLIRP in {m.group(3)} ms ({m.group(4)} KiB/s)")
        got = s.command(f"tcpget 10.0.2.2 {port} /nothing", 30.0)
        check("404" in got and "tcpget: " in got, "net: tcpget gets a 404 for a missing path", repr(got))
    finally:
        stop()
    got = s.command(f"tcpget 10.0.2.2 {free_port()} /", 40.0)
    check("connection refused" in got or "connection reset" in got, "net: tcpget to a closed host port fails (RST)", repr(got))
    data = random.Random(8).randbytes(256 * 1024)
    s.send(f"tcplisten {TCP_FWD_GUEST}")
    s.read_until(b"listening on port", 20.0)
    echoed = b""
    err = None
    try:
        with socket.create_connection(("127.0.0.1", TCP_FWD_HOST), timeout=30) as so:
            import threading
            def feed():  # send while reading, so neither side's buffers deadlock
                try:
                    so.sendall(data)
                    so.shutdown(socket.SHUT_WR)
                except OSError:
                    pass
            sender = threading.Thread(target=feed, daemon=True)
            sender.start()
            while True:
                chunk = so.recv(65536)
                if not chunk:
                    break
                echoed += chunk
    except OSError as e:
        err = e
    got = s.read_prompt(30.0).decode(errors="replace")
    check(err is None and echoed == data and f"echoed {len(data)} bytes, fnv1a {fnv1a64(data):016x}" in got
          and "connection from 10.0.2.2:" in got,
          "net: the host connects in through hostfwd; tcplisten echoes 256 KiB", f"{err!r} {len(echoed)} bytes {got!r}")
    got = s.command("netstat", timeout)
    check("segments in" in got, "net: netstat lists TCP state", repr(got))

def fetch_server(files, tls=None):
    """Part 7F: an HTTP (or, with tls=(chain, key), HTTPS) server on
    127.0.0.1 for /bin/fetch. `files` maps a path to (body, headers) or to
    ("redirect", status, location). HTTP/1.1 with Connection: close. Returns
    (port, stop)."""
    import http.server, ssl, threading
    class Handler(http.server.BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"
        def do_GET(self):
            f = files.get(self.path)
            if f is None:
                self.send_error(404)
                return
            if f[0] == "redirect":
                self.send_response(f[1])
                self.send_header("Location", f[2])
                self.send_header("Content-Length", "0")
                self.send_header("Connection", "close")
                self.end_headers()
                return
            body, headers = f
            self.send_response(200)
            for k, v in headers:
                self.send_header(k, v)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Connection", "close")
            self.end_headers()
            self.wfile.write(body)
        def log_message(self, *args):
            pass
    srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    if tls:
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        ctx.minimum_version = ssl.TLSVersion.TLSv1_3
        ctx.load_cert_chain(tls[0], tls[1])
        srv.socket = ctx.wrap_socket(srv.socket, server_side=True)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    def stop():
        srv.shutdown()
        srv.server_close()
    return srv.server_address[1], stop

FETCH_RE = re.compile(r"fetch: (\d+) [^,]*, (\d+) bytes, fnv1a ([0-9a-f]{16}), (\d+) ms, (\d+) KiB/s")

def fetch_checks(s: Session, timeout: float, check):
    """Part 7F: /bin/fetch over HTTP (1 MiB with a hash, gzip, a redirect
    chain, a 404, 10 MiB for throughput) and HTTPS (a local Python ssl server
    with the test PKI from tests/certs/: trusted via --ca, refused without
    it); /bin/nc both ways; /bin/ping."""
    import gzip, random, threading
    body = random.Random(9).randbytes(1 << 20)
    big = random.Random(10).randbytes(10 << 20)
    text = b"".join(b"line %d of a compressible page\n" % i for i in range(20000))
    certs = os.path.join(ROOT, "tests", "certs")
    with open(os.path.join(certs, "roots.der"), "rb") as f:
        ca = f.read()
    files = {
        "/data": (body, [("Content-Type", "application/octet-stream")]),
        "/big": (big, []),
        "/page": (gzip.compress(text), [("Content-Type", "text/plain"), ("Content-Encoding", "gzip")]),
        "/hop1": ("redirect", 301, "/hop2"),
        "/hop2": ("redirect", 302, "/data"),
        "/testca.der": (ca, []),
    }
    port, stop = fetch_server(files)
    tport, tstop = fetch_server({"/data": (body, []), "/": (b"hello over TLS\n", [])},
                                tls=(os.path.join(certs, "leaf-ec.chain.pem"), os.path.join(certs, "leaf-ec.key.pem")))
    want = f"{fnv1a64(body):016x}"
    try:
        url = f"http://10.0.2.2:{port}"
        got = s.command(f"fetch -v -q {url}/data", 60.0)
        m = FETCH_RE.search(got)
        check(m is not None and m.group(1) == "200" and m.group(2) == str(len(body)) and m.group(3) == want,
              "fetch: 1 MiB over HTTP, hash matches", repr(got[-600:]))
        got = s.command(f"fetch -v -q {url}/big", 90.0)
        m = FETCH_RE.search(got)
        ok = check(m is not None and m.group(2) == str(len(big)) and m.group(3) == f"{fnv1a64(big):016x}",
                   "fetch: 10 MiB over HTTP, hash matches", repr(got[-600:]))
        if ok:
            ms = int(m.group(4))
            print(f"harness: 10 MiB through SLIRP (MSI-X) in {ms} ms ({len(big) / 1e6 / (ms / 1000):.1f} MB/s)")
        got = s.command(f"fetch -v -q {url}/page", 60.0)
        m = FETCH_RE.search(got)
        check("Content-Encoding: gzip" in got and m is not None and m.group(2) == str(len(text))
              and m.group(3) == f"{fnv1a64(text):016x}", "fetch: a gzip response is decoded", repr(got[-600:]))
        got = s.command(f"fetch -v -q {url}/hop1", 60.0)
        m = FETCH_RE.search(got)
        check("301 redirect to" in got and "302 redirect to" in got and m is not None and m.group(3) == want,
              "fetch: follows a 301 and a 302 to the data", repr(got[-600:]))
        got = s.command(f"fetch {url}/nothing", 30.0)
        check("exit status 3" in got, "fetch: a 404 exits with status 3", repr(got))
        got = s.command(f"fetch -o /testca.der {url}/testca.der", 30.0)
        got += s.command("/bin/wc /testca.der", timeout)
        check(f" {len(ca)} /testca.der" in got, "fetch -o writes the test CA to a file", repr(got))
        turl = f"https://localhost:{tport}"
        got = s.command(f"fetch -v -q --ca /testca.der --resolve localhost:10.0.2.2 {turl}/data", 60.0)
        m = FETCH_RE.search(got)
        check(m is not None and m.group(1) == "200" and m.group(3) == want,
              "fetch: 1 MiB over HTTPS (TLS 1.3, test CA via --ca), hash matches", repr(got[-600:]))
        got = s.command(f"fetch --resolve localhost:10.0.2.2 {turl}/", 60.0)
        check("TLS:" in got and "exit status 1" in got, "fetch: the test server's certificate is refused with /etc/roots.der",
              repr(got[-400:]))
        got = s.command(f"fetch --ca /testca.der https://10.0.2.2:{tport}/", 60.0)
        check("TLS:" in got and "exit status 1" in got, "fetch: a name the certificate doesn't cover is refused",
              repr(got[-400:]))
        got = s.command(f"fetch -k https://10.0.2.2:{tport}/", 60.0)
        check("hello over TLS" in got, "fetch -k skips the certificate check", repr(got[-400:]))
        got = s.command(f"fetch http://10.0.2.2:{free_port()}/", 30.0)
        check("connection refused" in got, "fetch: a closed port is refused", repr(got))
    finally:
        stop()
        tstop()

    # nc -l in the guest, reached from the host through hostfwd.
    s.send(f"nc -l {TCP_FWD_GUEST}")
    time.sleep(1.0)
    got_host = b""
    err = None
    try:
        with socket.create_connection(("127.0.0.1", TCP_FWD_HOST), timeout=20) as so:
            so.sendall(b"from the host\n")
            s.read_until(b"from the host", 20.0)
            s.send("from the guest")
            time.sleep(0.5)
            s.p.stdin.write(b"\x04")  # Ctrl-D: end of input, nc half-closes
            s.p.stdin.flush()
            while True:
                chunk = so.recv(4096)
                if not chunk:
                    break
                got_host += chunk
    except OSError as e:
        err = e
    got = s.read_prompt(20.0).decode(errors="replace")
    check(err is None and got_host == b"from the guest\n", "nc -l: host to guest and guest to host through hostfwd",
          f"{err!r} {got_host!r} {got!r}")

    # nc in the guest connecting out to a host listener.
    lsock = socket.socket()
    lsock.bind(("127.0.0.1", 0))
    lsock.listen(1)
    lsock.settimeout(20)
    received = []
    def serve():
        try:
            c, _ = lsock.accept()
            with c:
                c.sendall(b"hello guest\n")
                data = b""
                while True:
                    chunk = c.recv(4096)
                    if not chunk:
                        break
                    data += chunk
                received.append(data)
        except OSError:
            pass
    th = threading.Thread(target=serve, daemon=True)
    th.start()
    s.send(f"nc 10.0.2.2 {lsock.getsockname()[1]}")
    out = s.read_until(b"hello guest", 20.0).decode(errors="replace")
    s.send("hello host")
    time.sleep(0.5)
    s.p.stdin.write(b"\x04")
    s.p.stdin.flush()
    out += s.read_prompt(20.0).decode(errors="replace")
    th.join(5)
    lsock.close()
    check("hello guest" in out and received == [b"hello host\n"], "nc: connects out, both directions, Ctrl-D closes",
          f"{received!r} {out!r}")

    got = s.command("/bin/ping -c 3 10.0.2.2", 20.0)
    check("3 packets transmitted, 3 received, 0% packet loss" in got and "icmp_seq=3" in got,
          "net: /bin/ping -c 3 10.0.2.2 (ICMP socket)", repr(got))
    got = s.command("ifconfig", timeout)
    check("irq: msi-x vector 0x50 on cpu 0" in got, "net: virtio-net interrupts through MSI-X", repr(got))

def net_checks(s: Session, timeout: float) -> int:
    """Part 7 (7A-7C) on the machine: virtio-net comes up, DHCP gives
    10.0.2.15, the gateway answers ping, and the resolver talks to a fake DNS
    server on the host (and survives hostile replies)."""
    if NONET:
        print("harness: --nonet, network checks skipped")
        return 0
    failures = 0
    def check(ok, label, detail=""):
        nonlocal failures
        failures += not ok
        print(f"{'PASS' if ok else 'FAIL'}: {label}" + ("" if ok else f"\n  {detail}"))
        return ok
    got = s.command("lspci", timeout)
    check("1af4:1041" in got and "network" in got, "net: lspci shows the virtio-net function (1af4:1041, virtio 1.x)", repr(got))
    deadline = time.time() + 20
    got = ""
    while time.time() < deadline:
        got = s.command("ifconfig", timeout)
        if "dhcp: lease from" in got:
            break
        time.sleep(0.5)
    check("inet 10.0.2.15" in got and "gateway 10.0.2.2" in got and "dhcp: lease from 10.0.2.2" in got
          and "52:54:00:12:34:56" in got, "net: ifconfig shows the DHCP lease (10.0.2.15) and the MAC", repr(got))
    check(re.search(r"rx [1-9]\d* frames", got) is not None, "net: eth0 received frames", repr(got))
    got = s.command("ping -c 3 10.0.2.2", 20.0)
    check("3 packets transmitted, 3 received, 0% packet loss" in got and "icmp_seq=3" in got,
          "net: ping -c 3 10.0.2.2", repr(got))
    got = s.command("arp", timeout)
    check("10.0.2.2 at " in got, "net: the gateway is in the ARP cache", repr(got))
    port, stop = fake_dns_server()
    try:
        srv = f"10.0.2.2:{port}"
        # Phase 7F: the built-in `host` and /bin/host (the resolve call) give the same answers.
        for host in ("host", "/bin/host"):
            got = s.command(f"{host} test.wiffer.example {srv}", 20.0)
            check("test.wiffer.example has address 192.0.2.77" in got, f"net: {host} resolves through the fake DNS server", repr(got))
            www = "www.wiffer.example" if host == "host" else "www2.wiffer.example"
            got = s.command(f"{host} {www} {srv}", 20.0)
            check(f"{www} is an alias for test.wiffer.example." in got
                  and "test.wiffer.example has address 192.0.2.77" in got, f"net: {host} follows a CNAME", repr(got))
            got = s.command(f"{host} nx.wiffer.example {srv}", 20.0)
            check("not found: NXDOMAIN" in got, f"net: {host} reports NXDOMAIN", repr(got))
            for name in ("loop", "trunc", "huge"):
                # Hostile replies are ignored; the query times out (3 x 2 s) and the kernel lives on.
                got = s.command(f"{host} {name}.wiffer.example {srv}", 30.0)
                check("not found" in got and "timed out" in got, f"net: {host}: a hostile '{name}' reply fails cleanly", repr(got))
        got = s.command("ping -c 1 10.0.2.2", 20.0)
        check("1 packets transmitted, 1 received" in got, "net: the stack still answers after hostile DNS replies", repr(got))
    finally:
        stop()
    tcp_checks(s, timeout, check)
    fetch_checks(s, timeout, check)
    return failures


def memory_checks(s: Session, timeout: float) -> int:
    """BUGS.md #2: a program touching page after page of a huge mapping is
    killed for want of memory (its own limit, or the kernel's reserve), and
    the kernel carries on with every frame back; two at once too."""
    failures = 0
    def check(ok, label, detail=""):
        nonlocal failures
        failures += not ok
        print(f"{'PASS' if ok else 'FAIL'}: {label}" + ("" if ok else f"\n  {detail}"))
        return ok
    def used():
        m = re.search(r"(\d+) used", s.command("mem", timeout))
        return int(m.group(1)) if m else None
    s.command("crash exit", timeout)  # warm up: first spawns allocate tables
    before = used()
    t0 = time.time()
    got = s.command("crash oom", max(timeout, 180.0))
    check("(crash): out of memory at 0x" in got, f"oom: a program exhausting memory is killed ({time.time() - t0:.1f} s)",
          repr(got[-300:]))
    t0 = time.time()
    got = s.command("crash oom | crash oom", max(timeout, 360.0))
    check(got.count("out of memory at 0x") == 2, f"oom: two at once are both killed ({time.time() - t0:.1f} s)",
          repr(got[-500:]))
    got = s.command("echo still here", timeout)
    check("\r\nstill here\r\n" in got, "oom: the shell carries on", repr(got))
    after = used()
    check(before is not None and after is not None and after <= before + 64,
          f"oom: the frames came back (used {before} -> {after})")
    return failures


def process_checks(s: Session, timeout: float) -> int:
    """Phase 6C: a background `spin` shows in `ps` and `kill` stops it.
    Phase 6D (any -smp count, 1 included): with a spin per CPU the shell
    still runs commands and programs; `sleep 500` takes about 500 ms; Ctrl-C
    kills a foreground spin (on CPU 0 with -smp 1)."""
    failures = 0
    def check(ok, label, detail=""):
        nonlocal failures
        failures += not ok
        print(f"{'PASS' if ok else 'FAIL'}: {label}" + ("" if ok else f"\n  {detail}"))
        return ok
    failures += preempt_checks(s, timeout)
    got = s.command("spin &", timeout)
    m = re.search(r"\[(\d+)\]", got)
    if not check(m is not None, "6C: spin & prints its pid", repr(got)):
        return failures
    pid = m.group(1)
    time.sleep(0.3)
    got = s.command("ps", timeout)
    check(re.search(rf"^\s*{pid}\s+0\s+running\s+\d+\s+spin\r?$", got, re.M) is not None,
          "6C: ps lists the running spin", repr(got))
    s.command(f"kill {pid}", timeout)
    gone = False
    for _ in range(20):
        got = s.command("ps", timeout)
        if not re.search(rf"^\s*{pid}\s", got, re.M):
            gone = True
            break
        time.sleep(0.1)
    check(gone, "6C: kill stops it (gone from ps)", repr(got))
    got = s.command("hello", timeout)
    check("Hello from ring 3!" in got, "6C: the shell still runs programs after kill", repr(got))
    return failures


def preempt_checks(s: Session, timeout: float) -> int:
    """Phase 6D on the serial shell (see process_checks)."""
    failures = 0
    def check(ok, label, detail=""):
        nonlocal failures
        failures += not ok
        print(f"{'PASS' if ok else 'FAIL'}: {label}" + ("" if ok else f"\n  {detail}"))
        return ok
    n = int(SMP)
    pids = []
    for _ in range(n):
        m = re.search(r"\[(\d+)\]", s.command("spin &", timeout))
        if m:
            pids.append(m.group(1))
    check(len(pids) == n, f"6D: {n} background spin(s) started", repr(pids))
    time.sleep(0.5)
    got = s.command("echo preempted", timeout)
    check("\r\npreempted\r\n" in got, f"6D: the shell runs beside {n} spin(s)", repr(got))
    got = s.command("hello", timeout)
    check("Hello from ring 3!" in got, f"6D: programs run beside {n} spin(s)", repr(got))
    got = s.command("ps", timeout)
    running = [p for p in pids if re.search(rf"^\s*{p}\s+0\s+running\s", got, re.M)]
    check(len(running) == n, "6D: ps lists every spin running", repr(got))
    for p in pids:
        s.command(f"kill {p}", timeout)
    gone = False
    for _ in range(20):
        got = s.command("ps", timeout)
        if not any(re.search(rf"^\s*{p}\s", got, re.M) for p in pids):
            gone = True
            break
        time.sleep(0.1)
    check(gone, "6D: kill stops every spin", repr(got))
    # sleep: the shell waits about 500 ms (host time is loose under load).
    t0 = time.time()
    got = s.command("sleep -v 500", timeout)
    took = time.time() - t0
    m = re.search(r"slept (\d+) ms", got)
    check(m is not None and 490 <= int(m.group(1)) <= 510 and took >= 0.45,
          f"6D: sleep -v 500 sleeps 500 ms ({m.group(1) if m else None} ms, {took:.2f} s on the host)", repr(got))
    # Ctrl-C kills a foreground spin (on CPU 0 when it's the only CPU).
    s.send("spin")
    time.sleep(0.5)
    s.p.stdin.write(b"\x03")
    s.p.stdin.flush()
    got = s.read_prompt(timeout).decode(errors="replace")
    check("(spin): killed" in got, "6D: Ctrl-C kills a foreground spin", repr(got))
    got = s.command("echo after", timeout)
    check("\r\nafter\r\n" in got, "6D: the shell carries on after Ctrl-C", repr(got))
    return failures


def preempt_desktop_checks(s: Session, timeout: float) -> int:
    """Phase 6D on the desktop: with a spin per CPU, keys typed on the PS/2
    keyboard still echo in the terminal window, on screen."""
    failures = 0
    dump = os.path.join(ROOT, "build", "preempt.ppm")
    def check(ok, label, detail=""):
        nonlocal failures
        failures += not ok
        print(f"{'PASS' if ok else 'FAIL'}: 6D desktop: {label}" + ("" if ok or not detail else f"\n  {detail}"))
        return ok
    boot = s.read_prompt(boot_timeout(timeout))
    if not check(PROMPT_RE.search(boot) and b"desktop: on" in s.log, "boots into the desktop", repr(boot[-200:])):
        return failures
    n = int(SMP)
    pids = []
    for _ in range(n):
        m = re.search(r"\[(\d+)\]", s.command("spin &", timeout))
        if m:
            pids.append(m.group(1))
    check(len(pids) == n, f"{n} spin(s) in the background", repr(pids))
    time.sleep(0.5)
    s.sendkeys(key_names("echo typed\n"))
    got = s.read_prompt(timeout).decode(errors="replace")
    check("\r\ntyped\r\n" in got, "keys reach the shell beside the spins", repr(got))
    wins, _ = s.windows()
    w1 = wins.get(1)
    s.warp(640, 600)
    time.sleep(0.5)
    s.screendump(dump)
    lines = ocr_window(dump, w1) if w1 else []
    check(any("> echo typed" in l for l in lines) and any(l.strip() == "typed" for l in lines),
          "the terminal redraws the typed line", "\n  ".join(lines))
    for p in pids:
        s.command(f"kill {p}", timeout)
    got = s.command("ps", timeout)
    check(not any(re.search(rf"^\s*{p}\s+\d+\s+running", got, re.M) for p in pids), "spins killed", repr(got))
    return failures


def js_checks(s: Session, timeout: float) -> int:
    """Phase 9F: /bin/js on the scripts in /js. A computation with a known
    answer, a timer sequence, the REPL (line editing, multi-line input,
    Ctrl-C), an infinite loop the time budget terminates and a heap bomb the
    heap cap terminates; the desktop (pointer, shell) keeps answering while
    a script spins."""
    failures = 0
    def check(ok, label, detail=""):
        nonlocal failures
        failures += not ok
        print(f"{'PASS' if ok else 'FAIL'}: 9F js: {label}" + ("" if ok or not detail else f"\n  {detail}"))
        return ok
    boot = s.read_prompt(boot_timeout(timeout))
    if not check(PROMPT_RE.search(boot) and b"desktop: on" in s.log, "boots into the desktop", repr(boot[-200:])):
        return failures
    got = s.command("js /js/fib.js", 60.0)
    check("fib(20) = 6765\r\n" in got, "fib(20) = 6765", repr(got))
    check('json = {"a":[1,2,{"b":"x"}],"c":null} true' in got, "JSON round trip", repr(got))
    check("[ 1, 4, 9 ] { n: 1, s: 'two', nested: { deep: [ 1, 2 ] } }" in got, "console.log formats objects", repr(got))
    check("answer is 42.5 years and 99% done [ 1 ]" in got, "console.log %s %d %i %% %o", repr(got))
    got = s.command("js -e console.log(typeof setTimeout, [1,2,3].length, 'ok')", 30.0)
    check("function 3 ok\r\n" in got, "js -e", repr(got))
    got = s.command("js /js/timers.js", 30.0)
    order = re.findall(r"^(sync|micro|t0-first|t0-second|t50|t200|tick\d|done)\r?$", got, re.M)
    check(order == ["sync", "micro", "t0-first", "t0-second", "t50", "tick1", "t200", "tick2", "tick3", "done"]
          and "never" not in got, "timer sequence runs in due order", repr(got))
    got = s.command("js /js/mod.mjs", 30.0)
    check("module dep 144\r\nawaited\r\n" in got and "Uncaught (in promise) Error: unhandled on purpose" in got,
          "an ES module with an import, top-level await and an unhandled rejection", repr(got))
    got = s.command("js -e Promise.resolve(5).then(v=>console.log('p'+v));console.log('s')", 30.0)
    check("s\r\np5\r\n" in got, "promise jobs run after the script", repr(got))
    got = s.command("js /js/nosuch.js", 30.0)
    check("js: /js/nosuch.js: no such file" in got, "a missing file is reported", repr(got))
    got = s.command("js -e throw new TypeError('bad')", 30.0)
    check("Uncaught TypeError: bad" in got, "an uncaught exception is reported", repr(got))

    # The REPL: raw terminal, line editing, multi-line input, Ctrl-C, Ctrl-D.
    s.send("js")
    got = s.read_until(b"\r> ", 30.0).decode(errors="replace")
    check("Wiffer JavaScript" in got, "the REPL starts", repr(got))
    s.send("6 * 7")
    got = s.read_until(b"42\r\n", 30.0).decode(errors="replace")
    check(got.endswith("42\r\n"), "REPL evaluates 6 * 7", repr(got))
    s.send("function f(n) {")
    s.read_until(b"... ", 10.0)
    s.send("  return n + 1")
    s.read_until(b"... ", 10.0)
    s.send("}")
    s.read_until(b"undefined\r\n", 10.0)
    s.send("f(41)")
    got = s.read_until(b"42\r\n", 30.0).decode(errors="replace")
    check(got.endswith("42\r\n"), "REPL multi-line input (unexpected end of input continues)", repr(got))
    s.send("var o = {a: [1, 'x'], f}; o")
    got = s.read_until(b"}\r\n", 30.0).decode(errors="replace")
    check("{ a: [ 1, 'x' ], f: [Function: f] }" in got, "REPL inspects results", repr(got))
    s.send("let q = 1; q +")
    s.read_until(b"... ", 10.0)
    s.send("1")
    got = s.read_until(b"2\r\n", 30.0).decode(errors="replace")
    check(got.endswith("2\r\n"), "REPL continues an incomplete expression", repr(got))
    s.send("nosuchvar")
    got = s.read_until(b"not defined\r\n", 30.0).decode(errors="replace")
    check("Uncaught ReferenceError: nosuchvar is not defined" in got, "REPL reports errors", repr(got))
    s.send("setTimeout(() => console.log('late'), 300)")
    s.read_until(b"1\r\n", 10.0)
    got = s.read_until(b"late\r\n", 10.0).decode(errors="replace")
    check("late\r\n" in got, "REPL timers fire while it waits for input", repr(got))
    s.send("while (true) {}")
    time.sleep(1.0)
    s.p.stdin.write(b"\x03")
    s.p.stdin.flush()
    got = s.read_until(b"interrupted", 30.0).decode(errors="replace")
    check("script terminated: interrupted" in got, "Ctrl-C terminates a running REPL script", repr(got))
    s.send("q")
    got = s.read_until(b"1\r\n", 30.0).decode(errors="replace")
    check(got.endswith("1\r\n"), "the REPL survives, its globals intact", repr(got))
    s.p.stdin.write(b"\x04")
    s.p.stdin.flush()
    got = s.read_prompt(timeout).decode(errors="replace")
    check(PROMPT_RE.search(got.encode()) is not None, "Ctrl-D leaves the REPL for the shell", repr(got))
    got = s.command("echo shell back", timeout)
    check("shell back" in got, "the shell works after the REPL", repr(got))

    # An infinite loop: the 5 s default budget terminates it; the desktop and
    # the shell keep answering meanwhile.
    t0 = time.time()
    got = s.command("js /js/loop.js &", timeout)
    check("[" in got, "loop.js starts in the background", repr(got))
    time.sleep(0.5)
    t1 = time.time()
    got = s.command("echo alive", timeout)
    check("alive" in got and time.time() - t1 < 3.0, "the shell answers while a script spins", repr(got))
    s.warp(333, 222)
    check(s.pointer() == (333, 222, 0), "the pointer still moves while a script spins", repr(s.pointer()))
    wins, _ = s.windows()
    check(bool(wins), "the window manager answers while a script spins", repr(wins))
    got = s.read_until(b"time budget exceeded", 30.0).decode(errors="replace")
    took = time.time() - t0
    check("script terminated: time budget exceeded" in got and 4.0 <= took < 25.0,
          f"the default budget terminates an infinite loop ({took:.1f} s)", repr(got))
    s.read_prompt(timeout)
    got = s.command("js --budget 1000 /js/loop.js", 30.0)
    check("script terminated: time budget exceeded (1000 ms)" in got, "--budget sets the budget", repr(got))

    # A heap bomb: the heap cap terminates it, memory comes back.
    before = re.search(r"(\d+) used", s.command("mem"))
    got = s.command("js /js/bomb.js", 120.0)
    check("script terminated: heap limit exceeded (64 MiB)" in got, "the heap cap terminates a heap bomb", repr(got[-300:]))
    after = re.search(r"(\d+) used", s.command("mem"))
    check(before and after and int(after.group(1)) <= int(before.group(1)) + 64,
          "the heap bomb's memory is returned", f"{before and before.group(0)} -> {after and after.group(0)}")
    got = s.command("echo done", timeout)
    check("done" in got, "the shell works after the bomb", repr(got))
    return failures


TEST262_SUMMARY_RE = re.compile(r"test262: (\d+) passed, (\d+) failed, (\d+) skipped, (\d+) host-only, (\d+) ms")


def test262_qemu(timeout: float, stride: int) -> int:
    """JS_ROADMAP T13: the gated test262 sample run by /bin/js inside the OS
    (Embedded Swift, -Osize, the user stack, the kernel's clocks).
    tests/test262_tar.py writes the tarball (every `stride`th test of each
    directory, the hosttest sample at 16) onto a fresh FAT32 disk, the
    full-screen shell boots with it at /disk, and `js test262 /disk/t262.tar`
    runs it. Pass: every test that ran passed, none skipped, and the count
    is the sample's less the host-only agent-thread tests (T9 decision).
    The transcript goes to build/test262-qemu.txt. Returns the failure count."""
    d = tempfile.mkdtemp(prefix="wiffer262")
    tar = os.path.join(d, "t262.tar")
    made = subprocess.run([sys.executable, os.path.join(ROOT, "tests", "test262_tar.py"), tar, "--stride", str(stride)],
                          capture_output=True, text=True)
    if made.returncode != 0:
        print(made.stdout + made.stderr)
        print("FAIL: T13 test262 qemu: no tarball")
        return 1
    m = re.match(r"(\d+) tests", made.stdout)
    sample = int(m.group(1)) if m else -1
    print(f"test262 qemu: {made.stdout.strip()} (stride {stride})")
    img = os.path.join(d, "disk.img")
    # 64 MiB holds the default sample; a whole-suite tarball (--stride 1,
    # about 108 MiB) gets a disk to fit.
    mib = max(DISK_MIB, (os.path.getsize(tar) >> 20) * 5 // 4 + 32)
    fat32.mkfs(img, mib << 20, "WIFFER")
    with open(tar, "rb") as f:
        fat32.write_file(img, "/t262.tar", f.read())
    os.unlink(tar)
    s = Session(iso=NODESKTOP_ISO, extra_args=disk_args(img), net=False)
    log = open(os.path.join(ROOT, "build", "test262-qemu.txt"), "w")
    failures = 0
    try:
        boot = s.read_prompt(boot_timeout(timeout))
        if not PROMPT_RE.search(boot):
            print(boot.decode(errors="replace"))
            print("FAIL: T13 test262 qemu: no prompt after boot")
            return 1
        t0 = time.time()
        s.send("js test262 /disk/t262.tar")
        summary = None
        deadline = time.time() + 6 * 3600
        while summary is None and time.time() < deadline and s.p.poll() is None:
            line = s.read_until(b"\n", 1800.0).decode(errors="replace")
            if not line:
                break
            log.write(line.replace("\r", ""))
            log.flush()
            text = line.strip()
            if text.startswith("FAIL ") or text.startswith("SKIP ") or text.startswith("test262: ") or "Uncaught" in text \
                    or "fault" in text.lower():
                print(text)
            summary = TEST262_SUMMARY_RE.search(line)
        took = time.time() - t0
        if summary is None:
            print("FAIL: T13 test262 qemu: no summary line (see build/test262-qemu.txt)")
            return 1
        passed, failed, skipped, host_only = (int(summary.group(i)) for i in range(1, 5))
        ok = failed == 0 and skipped == 0 and passed + host_only == sample
        failures += not ok
        print(f"{'PASS' if ok else 'FAIL'}: T13 test262 in QEMU: {passed} passed, {failed} failed, {skipped} skipped, "
              f"{host_only} host-only of {sample} ({took:.0f} s)")
        got = s.read_prompt(60.0).decode(errors="replace")
        log.write(got.replace("\r", ""))
        got = s.command("echo alive", timeout)
        ok = "alive" in got
        failures += not ok
        print(f"{'PASS' if ok else 'FAIL'}: T13 test262 qemu: the shell answers afterwards")
        return failures
    finally:
        log.close()
        s.close()
        remove_disk(img, d)


def gui_checks(s: Session, timeout: float) -> int:
    """Phase 6F on the desktop: ring-3 windows. wintest paints a marker
    rectangle (0x2040C0) that the screendump must show; a drag and a resize
    follow; keys and clicks reach the program; the taskbar's + Apps menu
    launches clock (redrawn every second) and sysmon; killing the focused
    program removes its window, moves focus and returns its memory; an
    event flood at a program that never reads changes nothing."""
    failures = 0
    dump = os.path.join(ROOT, "build", "gui.ppm")
    MARKER = bytes.fromhex("2040C0")

    def check(ok, label, detail=""):
        nonlocal failures
        failures += not ok
        print(f"{'PASS' if ok else 'FAIL'}: 6F gui: {label}" + ("" if ok or not detail else f"\n  {detail}"))
        return ok

    def find(title):
        wins, _ = s.windows()
        for i, w in wins.items():
            if w[5] == title:
                return i, w
        return None, None

    def used_frames():
        m = re.search(r"(\d+) used", s.command("mem"))
        return int(m.group(1)) if m else -1

    boot = s.read_prompt(boot_timeout(timeout))
    if not check(PROMPT_RE.search(boot) and b"desktop: on" in s.log, "boots into the desktop", repr(boot[-200:])):
        return failures
    # Warm up (first spawn allocates tables), then take the baseline.
    s.command("wintest &", timeout)
    time.sleep(0.8)
    _, w = find("wintest")
    pid = re.search(r"^\s*(\d+)\s+\d+\s+running\s+\d+\s+wintest", s.command("ps"), re.M)
    if pid:
        s.command(f"kill {pid.group(1)}", timeout)
    time.sleep(0.8)
    base_frames = used_frames()

    got = s.command("wintest &", timeout)
    check("[" in got, "wintest & starts", repr(got))
    time.sleep(0.8)
    wid, w = find("wintest")
    if not check(w is not None and w[4], "a window titled wintest opens, focused", str(s.windows())):
        return failures
    cx, cy = w[0] + 2, w[1] + 22
    px = s.wait_pixel(cx + 10, cy + 70, MARKER, dump)
    check(px == MARKER, "the program's pixels are on screen (marker rectangle)", px.hex())
    check(w[2] == 224 and w[3] == 164, "window is content size + decorations", str(w))

    # Keys and a click reach it.
    s.sendkeys(["a"])
    check(b"ev key 97" in s.read_until(b"ev key 97", timeout), "a key typed on the keyboard reaches the program")
    s.click(cx + 20, cy + 20)
    check(b"ev click 1" in s.read_until(b"ev click 1", timeout), "a click on its button runs the button's handler")

    # Drag.
    start = (w[0] + 60, w[1] + 10)
    end = s.drag(start, (120, 90))
    s.read_until(b"wm: move", timeout)
    _, n = find("wintest")
    check(n and end and (n[0], n[1]) == (w[0] + end[0] - start[0], w[1] + end[1] - start[1]), "drag moves the window",
          f"{w} -> {n}")
    cx, cy = n[0] + 2, n[1] + 22
    px = s.wait_pixel(cx + 10, cy + 70, MARKER, dump)
    check(px == MARKER, "its pixels moved with it", px.hex())

    # Resize with the grip.
    grip = (n[0] + n[2] - 3, n[1] + n[3] - 3)
    end = s.drag(grip, (60, 40))
    s.read_until(b"wm: resize", timeout)
    _, r = find("wintest")
    check(r and end and (r[2], r[3]) == (n[2] + end[0] - grip[0], n[3] + end[1] - grip[1]), "grip drag resizes", f"{n} -> {r}")
    check(b"ev adopted" in s.read_until(b"ev adopted", timeout) + s.log, "the program adopted the new buffer")
    time.sleep(0.5)
    px = s.pixel_at(r[0] + r[2] - 8, r[1] + 22 + 70, dump)
    check(px == MARKER, "the marker rectangle follows the new width", px.hex())

    # Killing the focused program.
    pid = re.search(r"^\s*(\d+)\s+\d+\s+running\s+\d+\s+wintest", s.command("ps"), re.M)
    s.command(f"kill {pid.group(1)}" if pid else "ps", timeout)
    time.sleep(0.8)
    wins, _ = s.windows()
    gone = find("wintest")[0] is None
    check(gone and any(w[4] for w in wins.values()), "kill removes the window and focus moves on", str(wins))
    used = used_frames()
    check(abs(used - base_frames) <= 8, "memory is back to baseline", f"{base_frames} -> {used}")
    px = s.pixel_at(r[0] + r[2] - 8, r[1] + 22 + 70, dump)
    check(px != MARKER, "its pixels left the screen", px.hex())

    # BUGS #1: a window fd passed to a child (on another CPU with -smp > 1):
    # the child can't present, retitle or resize it, and its last close
    # leaves the owner's buffer intact; nothing is left behind.
    got = s.command("wintest share", timeout)
    check("share: 0 failed" in got or b"share: 0 failed" in s.log, "a child given a window fd can't use it on the buffer",
          repr(got[-300:]))
    check(find("share")[0] is None, "and the shared window is gone", str(s.windows()))
    used = used_frames()
    check(abs(used - base_frames) <= 8, "memory is back to baseline after the shared window", f"{base_frames} -> {used}")

    # The launcher menu.
    _, buttons = s.windows()
    apps = [b for b in buttons if b[4] == "+ Apps"]
    if check(bool(apps), "taskbar has an Apps launcher", str(buttons)):
        a = apps[0]
        s.click(a[0] + a[2] // 2, a[1] + a[3] // 2)
        # Rows of 20 px, newest app last (Phase 8H added browse, VK10 the
        # Vulkan demos): clock, sysmon, browse, vkinfo, vkcompute, vkspin;
        # the menu sits right above the taskbar.
        rows = len(LAUNCHER_APPS)
        def row_y(i):
            return a[1] - 2 - (rows * 20 + 4) + 2 + 10 + 20 * i
        px = s.pixel_at(a[0] + 20, a[1] - 2 - (rows * 20 + 4), dump)  # the menu's top border
        check(px == bytes.fromhex("55FFFF"), "the menu opens above the button", px.hex())
        s.click(a[0] + 20, row_y(0))  # first row: clock
        check(b"launch: clock" in s.read_until(b"launch: clock", timeout), "choosing clock launches /bin/clock")
        time.sleep(0.8)
        cid, c = find("Clock")
        if check(c is not None, "the Clock window opens", str(s.windows())):
            box = (c[0] + 8, c[1] + 22 + 8, c[2] - 16, 60)
            def band():
                s.screendump(dump)
                w_, h_, pix = read_ppm(dump)
                return b"".join(pix[((box[1] + y) * w_ + box[0]) * 3:((box[1] + y) * w_ + box[0] + box[2]) * 3]
                                for y in range(box[3]))
            a1 = band()
            time.sleep(1.6)
            a2 = band()
            check(a1 != a2, "the clock redraws as time passes")
        s.click(a[0] + a[2] // 2, a[1] + a[3] // 2)
        s.click(a[0] + 20, row_y(1))  # second row: sysmon
        check(b"launch: sysmon" in s.read_until(b"launch: sysmon", timeout), "choosing sysmon launches /bin/sysmon")
        time.sleep(0.8)
        check(find("System monitor")[0] is not None, "the sysmon window opens")
        s.click(a[0] + a[2] // 2, a[1] + a[3] // 2)
        s.click(a[0] + 20, row_y(2))  # third row: browse (Phase 8H)
        check(b"launch: browse" in s.read_until(b"launch: browse", timeout), "choosing browse launches /bin/browse")
        s.read_until(b"browse: title 'Home'", 30)
        time.sleep(0.5)
        check(find("Home")[0] is not None, "the browser opens about:home", str(s.windows()))
    got = s.command("ps")
    for name in ("clock", "sysmon", "browse"):
        m = re.search(rf"^\s*(\d+)\s+\d+\s+running\s+\d+\s+{name}", got, re.M)
        if m:
            s.command(f"kill {m.group(1)}", timeout)
    time.sleep(0.5)

    # A flood of mouse events at a program that never reads them.
    s.command("wintest noread &", timeout)
    time.sleep(0.8)
    _, f = find("wintest")
    if check(f is not None, "wintest noread opens a window"):
        s.warp(f[0] + 100, f[1] + 60)
        for i in range(40):
            s.monitor(f"mouse_move {(-1) ** i * 30} {(-1) ** i * 10}")
        got = s.command("ps", timeout)
        check("wintest" in got, "the flood didn't hurt the system", repr(got[-200:]))
        pid = re.search(r"^\s*(\d+)\s+\d+\s+running\s+\d+\s+wintest", got, re.M)
        if pid:
            s.command(f"kill {pid.group(1)}", timeout)
        time.sleep(0.5)
    check(find("wintest")[0] is None, "and the window goes with the process")
    return failures


def program_io_checks(s: Session, timeout: float, where: str) -> int:
    """Phase 6E: programs reading the terminal (cooked lines, Ctrl-D), a
    pipeline waiting on it, and Ctrl-C killing a `spin` (6D preempts it), typed over serial."""
    failures = 0
    def check(ok, label, detail=""):
        nonlocal failures
        failures += not ok
        print(f"{'PASS' if ok else 'FAIL'}: {where}: {label}" + ("" if ok else f"\n  {detail}"))
        return ok
    def ctrl(ch: int):
        s.p.stdin.write(bytes([ch]))
        s.p.stdin.flush()
    # /bin/cat reads the terminal: the line is echoed, then cat prints it.
    s.send("/bin/cat")
    time.sleep(0.3)
    s.send("typed line")
    time.sleep(0.3)
    ctrl(0x04)  # Ctrl-D on an empty line: end of file
    got = s.read_prompt(timeout).decode(errors="replace")
    check("typed line\r\ntyped line\r\n" in got, "cat reads a cooked line from the terminal", repr(got))
    # Backspace edits the line.
    s.send("/bin/cat")
    time.sleep(0.3)
    s.p.stdin.write(b"abx\x7fc\r")
    s.p.stdin.flush()
    time.sleep(0.3)
    ctrl(0x04)
    got = s.read_prompt(timeout).decode(errors="replace")
    check("abc\r\n" in got.replace("abx\x08 \x08c", "abc"), "Backspace edits the line before cat sees it", repr(got))
    # A pipeline whose first stage reads the terminal.
    s.send("/bin/cat | /bin/wc")
    time.sleep(0.3)
    s.send("one two")
    time.sleep(0.3)
    ctrl(0x04)
    got = s.read_prompt(timeout).decode(errors="replace")
    check("\r\n1 2 8\r\n" in got, "cat | wc ends on Ctrl-D and counts the line", repr(got))
    if True:
        s.send("spin")
        time.sleep(0.5)
        ctrl(0x03)
        got = s.read_prompt(timeout).decode(errors="replace")
        check("^C" in got and "(spin): killed" in got, "Ctrl-C kills a running spin", repr(got))
        s.send("/bin/cat | /bin/spin")
        time.sleep(0.5)
        ctrl(0x03)
        got = s.read_prompt(timeout).decode(errors="replace")
        check("^C" in got and "(spin): killed" in got, "Ctrl-C kills a whole pipeline", repr(got))
    got = s.command("echo shell is back", timeout)
    check("\r\nshell is back\r\n" in got, "the shell carries on", repr(got))
    got = s.command("ps", timeout)
    check(len(re.findall(r"^\s*\d+\s+\d+\s", got, re.M)) == 0, "no processes left", repr(got))
    return failures


def smp_checks(s: Session, timeout: float) -> int:
    """Phase T: `cpus` and `par` agree with the -smp count; `par` finds the
    right number of primes, spread over more than one CPU when there is one."""
    failures = 0
    def check(ok, label, detail=""):
        nonlocal failures
        failures += not ok
        print(f"{'PASS' if ok else 'FAIL'}: {label}" + ("" if ok else f"\n  {detail}"))
        return ok
    n_cpus = int(SMP)
    got = s.command("cpus", timeout)
    rows = re.findall(r"^(\d+)  \d+  yes  ", got, re.M)
    check(len(rows) == n_cpus, f"smp: `cpus` lists {n_cpus} online CPU(s)", repr(got))
    got = s.command("par 1000000", 60.0)
    # Each worker lists every CPU it ran on (it yields per chunk, so it may
    # migrate); the union is what shows the work spread.
    workers = [(int(w), {int(x) for x in c.split(",")}, int(p)) for w, c, p in
               re.findall(r"worker (\d+)  cpus ([\d,]+)  primes (\d+)", got)]
    total = re.search(r"parallel: (\d+) primes in (\d+) ticks", got)
    single = re.search(r"single:\s+(\d+) primes in (\d+) ticks", got)
    # pi(1000000) = 78498
    check(total and single and int(total.group(1)) == 78498 and int(single.group(1)) == 78498
          and sum(p for _, _, p in workers) == 78498 and "ERROR" not in got,
          "smp: par 1000000 finds 78498 primes in parallel and single", repr(got))
    check(len(workers) == n_cpus, f"smp: par runs {n_cpus} worker(s)", repr(got))
    cpus_used = set().union(*(c for _, c, _ in workers))
    if n_cpus >= 2:
        check(len(cpus_used) > 1, f"smp: par workers ran on several CPUs ({sorted(cpus_used)})", repr(got))
    check(re.search(r"speedup: \d+\.\d\d", got) is not None,
          "smp: par prints a speedup line", repr(got))
    got = s.command("par 200000", 60.0)
    check("parallel: 17984 primes" in got and "single:   17984 primes" in got, "smp: par 200000 finds 17984 primes", repr(got))
    got = s.command("par x", timeout)
    check("usage: par" in got, "smp: par rejects a bad count", repr(got))
    return failures


def desktop_checks(s: Session, timeout: float, name="desktop") -> int:
    """Phase K end to end: switch to the desktop, open two windows (Ctrl-Alt-T
    and the taskbar's + Terminal), drag one by its title bar, click to swap
    focus, resize, close one with its close box and one with Alt-F4, Alt-Tab
    in between, checking each step with `windows`, the WM's serial log and
    screendumps."""
    failures = 0
    dump = os.path.join(ROOT, "build", f"{name.replace(' ', '-')}.ppm")

    def check(ok, label, detail=""):
        nonlocal failures
        failures += not ok
        print(f"{'PASS' if ok else 'FAIL'}: {name}: {label}" + ("" if ok or not detail else f"\n  {detail}"))
        return ok

    def title_px(win):  # inside the title bar, left of the title text
        return win[0] + 4, win[1] + 12

    def title_px_right(win):  # inside the title bar, just left of the close box
        return win[0] + win[2] - 24, win[1] + 12

    boot = s.read_prompt(boot_timeout(timeout))
    got = s.command("desktop")
    if not check("desktop: on" in got and PROMPT_RE.search(boot), "desktop command", repr(got)):
        return failures
    wins, buttons = s.windows()
    check(list(wins) == [1] and wins[1][4] and wins[1][5] == "Wiffer shell"
          and [b[4] for b in buttons] == ["+ Terminal", "+ Editor", "+ Apps", "#1"],
          "console is window #1, taskbar buttons", f"{wins} {buttons}")
    tx, ty = buttons[0][0] + buttons[0][2] // 2, buttons[0][1] + buttons[0][3] // 2
    check(s.wait_pixel(*title_px(wins[1]), TITLE_FOCUSED, dump) == TITLE_FOCUSED
          and s.pixel_at(tx, ty, dump) != TASKBAR_BG and s.pixel_at(tx, buttons[0][1] - 1, dump) == TASKBAR_BG,
          "console window decorated, taskbar drawn")

    # Two windows: Ctrl-Alt-T on the PS/2 keyboard, then the + Terminal button.
    s.sendkeys(["ctrl-alt-t"])
    check(b"wm: open #2" in s.read_until(b"wm: focus #2", timeout), "Ctrl-Alt-T opens window #2")
    s.click(tx, ty)
    check(b"wm: open #3" in s.read_until(b"wm: focus #3", timeout), "+ Terminal opens window #3")
    wins, _ = s.windows()
    w2, w3 = wins.get(2), wins.get(3)
    if not check(w2 and w3 and w3[4] and not w2[4], "two windows, the newer focused", str(wins)):
        return failures
    p2 = s.wait_pixel(*title_px(w2), TITLE_UNFOCUSED, dump)
    p3 = s.pixel_at(*title_px(w3), dump)
    check(p2 == TITLE_UNFOCUSED and p3 == TITLE_FOCUSED, "title bars: #3 focused, #2 not",
          f"#2 {p2.hex()} #3 {p3.hex()}")

    # Drag #3 by its title bar (mouse_move is relative: the kernel reports
    # where the pointer really went).
    start = (w3[0] + 150, w3[1] + 10)
    end = s.drag(start, (200, 150))
    moved = s.read_until(b"wm: move #3", timeout)
    wins, _ = s.windows()
    n3 = wins.get(3)
    want = (w3[0] + end[0] - start[0], w3[1] + end[1] - start[1]) if end else None
    check(b"wm: move #3" in moved and end and end != start and n3 and (n3[0], n3[1]) == want,
          f"drag moves #3 by the pointer's travel ({start} -> {end})", f"{w3} -> {n3}, want {want}")
    old = (w3[0] + w3[2] - 60, w3[1] + 5)  # #3's old title bar, now uncovered
    pn = s.wait_pixel(*title_px(n3), TITLE_FOCUSED, dump)
    po = s.pixel_at(*old, dump)
    check(pn == TITLE_FOCUSED and po not in (TITLE_FOCUSED, TITLE_UNFOCUSED),
          "screen: #3's title bar moved", f"new {pn.hex()} old {po.hex()}")

    # Click #2's title bar: focus swaps.
    s.click(w2[0] + 40, w2[1] + 10)
    check(b"wm: focus #2" in s.read_until(b"wm: focus #2", timeout), "click focuses #2")
    p2 = s.wait_pixel(*title_px(w2), TITLE_FOCUSED, dump)
    p3 = s.pixel_at(*title_px_right(n3), dump)  # the part #2 doesn't cover
    wins, _ = s.windows()
    check(p2 == TITLE_FOCUSED and p3 == TITLE_UNFOCUSED and wins[2][4] and list(wins)[-1] == 2,
          "focus colours swapped, #2 on top", f"#2 {p2.hex()} #3 {p3.hex()}")

    # Resize #3 from its bottom-right grip.
    grip = (n3[0] + n3[2] - 3, n3[1] + n3[3] - 3)
    end = s.drag(grip, (60, 40))
    s.read_until(b"wm: resize #3", timeout)
    wins, _ = s.windows()
    r3 = wins.get(3)
    want = (n3[2] + end[0] - grip[0], n3[3] + end[1] - grip[1]) if end else None
    check(r3 and (r3[2], r3[3]) == want and (r3[0], r3[1]) == (n3[0], n3[1]),
          "grip drag resizes #3", f"{n3} -> {r3}, want size {want}")

    # Close #2 with its close box.
    s.click(w2[0] + w2[2] - 12, w2[1] + 12)
    check(b"wm: close #2" in s.read_until(b"wm: close #2", timeout), "close box closes #2")
    wins, _ = s.windows()
    gone = s.wait_pixel(*title_px(w2), TITLE_FOCUSED, dump, equal=False)
    check(2 not in wins and wins.get(3, (0,) * 5)[4] and gone not in (TITLE_FOCUSED, TITLE_UNFOCUSED),
          "#2 gone from the screen, focus back to #3", f"{wins} pixel {gone.hex()}")

    # Alt-Tab twice: the console, then #3 again. Alt-F4 closes #3.
    s.sendkeys(["alt-tab"])
    check(b"wm: focus #1" in s.read_until(b"wm: focus #1", timeout), "Alt-Tab focuses the console")
    s.sendkeys(["alt-tab"])
    check(b"wm: focus #3" in s.read_until(b"wm: focus #3", timeout), "Alt-Tab again focuses #3")
    s.sendkeys(["alt-f4"])
    check(b"wm: close #3" in s.read_until(b"wm: close #3", timeout), "Alt-F4 closes #3")
    wins, _ = s.windows()
    check(list(wins) == [1] and wins[1][4], "only the console is left, focused", str(wins))
    s.sendkeys(["meta_l-ret"])
    check(b"wm: open #4" in s.read_until(b"wm: focus #4", timeout), "Super+Enter opens a window")

    # The taskbar clock ticks.
    s.screendump(dump)
    w, h, before = read_ppm(dump)
    time.sleep(1.2)
    s.screendump(dump)
    w, h, after = read_ppm(dump)
    band = slice((h - 20) * w * 3, h * w * 3)
    check(before[band] != after[band], "taskbar clock updates")

    # Display scaling on the real screen: `scale 2` lays the desktop out at
    # half the size in logical pixels and draws it twice as big (`windows`
    # stays logical), `scale auto` goes back to 1x (QEMU's EDID: 100 DPI).
    info = s.command("scale")
    m = re.search(r"on (\d+)x(\d+) device pixels", info)
    if check(m and "scale: 1x (auto)" in info, "scale shows 1x on the device size", repr(info)):
        dw, dh = int(m[1]), int(m[2])
        want = 2 if dw // 2 >= 640 and dh // 2 >= 400 else 1
        got = s.command("scale 2")
        check(f"scale: now {want}x" in got if want == 2 else "scale: 1x" in got,
              f"scale 2 on {dw}x{dh}: {want}x", repr(got))
        if want == 2:
            wins, _ = s.windows()
            top = [v for v in wins.values() if v[4]]
            if check(top and all(v[0] + v[2] <= dw // 2 and v[1] + v[3] <= dh // 2 for v in wins.values()),
                     "windows fit the logical screen", str(wins)):
                fx, fy = title_px(top[0])
                px = s.wait_pixel(2 * fx, 2 * fy, TITLE_FOCUSED, dump)
                px2 = s.pixel_at(2 * fx + 1, 2 * fy + 1, dump)
                check(px == TITLE_FOCUSED and px2 == TITLE_FOCUSED,
                      "at 2x the focused title bar is drawn at twice its logical position", f"{px.hex()} {px2.hex()}")
        got = s.command("scale auto")
        check("scale: now 1x (auto)" in got or ("scale: 1x (auto)" in got and want == 1),
              "scale auto goes back to 1x", repr(got))
        wins, _ = s.windows()
        top = [v for v in wins.values() if v[4]]
        check(top and s.wait_pixel(*title_px(top[0]), TITLE_FOCUSED, dump) == TITLE_FOCUSED,
              "and the desktop is drawn at 1x again", str(wins))
    return failures


def enter_desktop(s: Session, timeout: float):
    """Boot to the shell and switch to the desktop; the `desktop` output (or
    None if that failed). If boot goes straight into the desktop (Phase L),
    only the wait for the first prompt is needed."""
    boot = s.read_prompt(boot_timeout(timeout))
    if not PROMPT_RE.search(boot):
        return None
    if b"desktop: on" in s.log:  # booted into it: serial is terminal #1's
        return boot.decode(errors="replace")
    got = s.command("desktop")
    return got if "desktop: on" in got else None


def key_names(text: str):
    """`sendkey` names for plain text (lower case, digits, space, newline)."""
    names = {" ": "spc", "\n": "ret", ".": "dot", "/": "slash", "-": "minus"}
    return [names.get(c, c) for c in text]


def editor_checks(s: Session, timeout: float) -> int:
    """Phase N end to end: `edit /notes.txt` over serial opens a focused
    editor window; text typed on the PS/2 keyboard (sendkey) goes into it,
    a typo is fixed with arrows and Backspace, Ctrl-S saves (`cat` over
    serial, which still reaches terminal #1's shell, shows the file), the
    window is checked in a screendump, a dirty close is refused until "n",
    and Ctrl-Q closes."""
    failures = 0
    dump = os.path.join(ROOT, "build", "editor.ppm")

    def check(ok, label, detail=""):
        nonlocal failures
        failures += not ok
        print(f"{'PASS' if ok else 'FAIL'}: editor: {label}" + ("" if ok or not detail else f"\n  {detail}"))
        return ok

    if not check(enter_desktop(s, timeout) is not None, "desktop is on"):
        return failures
    got = s.command("edit /notes.txt")
    if not check("edit: window #2: /notes.txt: new file" in got and "wm: focus #2" in got,
                 "edit /notes.txt opens a focused window", repr(got)):
        return failures
    wins, _ = s.windows()
    ew = wins.get(2)
    check(ew and ew[4] and ew[5] == "/notes.txt", "window #2 titled /notes.txt", str(wins))

    # Type two lines with a typo, then fix it: Up, End, 4 x Backspace, retype.
    s.sendkeys(key_names("hello wrold\nsecond line") + ["up", "end"] + ["backspace"] * 4 + key_names("orld"))
    s.sendkeys(["ctrl-s"])
    time.sleep(0.3)
    got = s.command("cat /notes.txt")
    check("hello world\r\nsecond line\r\n" in got, "Ctrl-S saved the typed text", repr(got))
    wins, _ = s.windows()
    check(wins.get(2, (0,) * 6)[5] == "/notes.txt" and wins[2][4], "title clean after save, editor still focused",
          str(wins))

    # The window on screen: gutter at the content's top-left, status line
    # along its bottom.
    x, y, w, h = ew[:4]
    gutter = s.wait_pixel(x + 3, y + 23, EDITOR_GUTTER_BG, dump)
    status = s.pixel_at(x + 2 + 200, y + h - 2 - 4, dump)
    check(gutter == EDITOR_GUTTER_BG and status == EDITOR_STATUS_BG, "screen: gutter and status line drawn",
          f"gutter {gutter.hex()} status {status.hex()}")

    # A dirty close (Alt-F4) is refused and asks; "n" discards and closes.
    s.sendkeys(key_names("x") + ["alt-f4"])
    time.sleep(0.3)
    wins, _ = s.windows()
    check(2 in wins and wins[2][5] == "/notes.txt [+]", "dirty Alt-F4 keeps the window", str(wins))
    s.sendkeys(["n"])
    check(b"wm: close #2" in s.read_until(b"wm: close #2", timeout), "n discards and closes")
    got = s.command("cat /notes.txt")
    check("hello world\r\nsecond line\r\n" in got and "linex" not in got, "the file kept the saved text",
          repr(got))

    # `open editor` (the taskbar's + Editor hook): an untitled editor; Ctrl-Q
    # closes it.
    s.command("open editor")
    wins, _ = s.windows()
    new = [i for i, v in wins.items() if v[5] == "untitled"]
    check(len(new) == 1 and wins[new[0]][4], "open editor: an untitled, focused editor", str(wins))
    if new:
        s.sendkeys(["ctrl-q"])
        want = f"wm: close #{new[0]}".encode()
        check(want in s.read_until(want, timeout), "Ctrl-Q closes a clean editor")
    return failures


def mkfs_checks(s: Session, img: str, timeout: float) -> int:
    """Phase Y on a blank (all-zero) image: the boot says there's no FAT32,
    `mkfs vda` formats it, `mount vda /disk` mounts it, and what's written
    there is on the image (read on the host after QEMU is killed)."""
    failures = 0

    def check(ok, label, detail=""):
        nonlocal failures
        failures += not ok
        print(f"{'PASS' if ok else 'FAIL'}: blank disk: {label}" + ("" if ok or not detail else f"\n  {detail}"))

    boot = s.read_prompt(boot_timeout(timeout))
    check(b"vda: no FAT32 filesystem (mkfs vda)" in s.log, "boot says 'no FAT32 filesystem (mkfs vda)'",
          repr(boot[-300:]))
    got = s.command("mount") + s.command("ls /disk")  # /disk is made anyway, empty
    check("on /disk" not in got and "ls: " not in got, "nothing mounted at /disk", repr(got))
    got = s.command("mkfs vda", 20)
    check("mkfs: vda: FAT32 'WIFFER', 0.0 of 63.0 MiB used, 129008 clusters of 512 bytes" in got, "mkfs vda", repr(got))
    got = s.command("mount vda /disk")
    check("vda: FAT32 'WIFFER' mounted at /disk" in got, "mount vda /disk", repr(got))
    got = s.command("mkfs vda")
    check("mkfs: vda: mounted at /disk (umount first)" in got, "mkfs refuses a mounted disk", repr(got))
    s.command("write /disk/made.txt made after mkfs")
    got = s.command("umount /disk")
    got += s.command("ls /disk") + s.command("mount vda /disk") + s.command("cat /disk/made.txt")
    check("made after mkfs" in got and "mounted at /disk" in got, "umount, mount again, file still there", repr(got))
    s.p.kill()
    s.p.wait()
    problems = fat32.fsck(img)
    made = fat32.read_file(img, "/made.txt") if not problems else None
    check(not problems and made == b"made after mkfs\n", "host: fsck clean, made.txt readable",
          f"problems {problems}, made {made!r}")
    return failures


PERSIST_NOTE = "kept on disk\nacross a reboot"


def persistence_checks(s: Session, img: str, timeout: float) -> int:
    """Phase Y's "done when": in the desktop, edit /disk/notes.txt with the
    PS/2 keyboard and Ctrl-S, write and mkdir from the terminal, `sync`,
    then kill QEMU. A second QEMU on the same image finds every file, and
    so does the host (fat32.fsck clean, read_file)."""
    failures = 0

    def check(ok, label, detail=""):
        nonlocal failures
        failures += not ok
        print(f"{'PASS' if ok else 'FAIL'}: persistence: {label}" + ("" if ok or not detail else f"\n  {detail}"))
        return ok

    if not check(enter_desktop(s, timeout) is not None, "desktop is on (boot 1)"):
        return failures
    got = s.command("edit /disk/notes.txt")
    if not check("/disk/notes.txt: new file" in got, "edit /disk/notes.txt opens a new file", repr(got)):
        return failures
    s.sendkeys(key_names(PERSIST_NOTE) + ["ctrl-s"])
    time.sleep(0.3)
    got = s.command("cat /disk/notes.txt")
    check(PERSIST_NOTE.replace("\n", "\r\n") + "\r\n" in got, "Ctrl-S saved the note under /disk", repr(got))
    s.sendkeys(["ctrl-q"])
    check(b"wm: close #2" in s.read_until(b"wm: close #2", timeout), "Ctrl-Q closes the editor")
    for cmd in ["write /disk/log.txt from the terminal", "mkdir /disk/saved", "write /disk/saved/deep.txt nested",
                "write /disk/hello.txt replaced", "sync"]:
        got = s.command(cmd)
        check(f"{cmd.split()[0]}: " not in got, cmd, repr(got))
    s.p.kill()  # no shutdown: everything must already be on the image
    s.p.wait()

    second = Session(iso=NODESKTOP_ISO, extra_args=disk_args(img))
    try:
        boot = second.read_prompt(boot_timeout(timeout))
        check(b"vda: FAT32 'WIFFER' mounted at /disk" in second.log, "boot 2 mounts the same image", repr(boot[-300:]))
        for path, want in [("/disk/notes.txt", PERSIST_NOTE), ("/disk/log.txt", "from the terminal"),
                           ("/disk/saved/deep.txt", "nested"), ("/disk/hello.txt", "replaced")]:
            got = second.command(f"cat {path}")
            check("\r\n" + want.replace("\n", "\r\n") + "\r\n" in got, f"boot 2: cat {path}", repr(got))
        got = second.command("fsck /disk")
        check("fsck: /disk: clean" in got, "boot 2: fsck /disk clean", repr(got))
    finally:
        second.close()
    problems = fat32.fsck(img)
    check(not problems, "host: fat32.fsck clean", str(problems))
    if not problems:
        files = {p: fat32.read_file(img, p) for p in ["/notes.txt", "/log.txt", "/saved/deep.txt", "/hello.txt"]}
        check(files == {"/notes.txt": PERSIST_NOTE.encode() + b"\n", "/log.txt": b"from the terminal\n",
                        "/saved/deep.txt": b"nested\n", "/hello.txt": b"replaced\n"},
              "host: read_file gets every file", str(files))
    return failures


def ocr_window(path: str, win):
    """The text in terminal window `win` = (x, y, w, h, ...) of a screendump,
    read cell by cell: each 8x16 cell's pixels that differ from its most
    common colour are matched against the PSF font's ASCII glyphs (so
    colours and the inverted cursor don't matter). Rows, right-stripped."""
    glyphs, gh, cmap, _ = load_psf1(FONT)
    lookup = {}
    for c in range(0x7E, 0x1F, -1):
        if c in cmap:
            lookup[glyphs[cmap[c]]] = chr(c)
    w, h, pix = read_ppm(path)
    x0, y0 = win[0] + 2, win[1] + 2 + 20
    cols, rows = (win[2] - 4) // 8, (win[3] - 24) // gh
    lines = []
    for r in range(rows):
        line = ""
        for c in range(cols):
            px = [[pixel(w, pix, x0 + c * 8 + x, y0 + r * gh + y) for x in range(8)] for y in range(gh)]
            flat = [p for row in px for p in row]
            bg = max(set(flat), key=flat.count)
            bits = bytes(sum(0x80 >> x for x in range(8) if row[x] != bg) for row in px)
            line += lookup.get(bits, " " if not any(bits) else "?")
        lines.append(line.rstrip())
    return lines


def terminal_checks(s: Session, timeout: float) -> int:
    """Phase L end to end, on the default boot (straight into the desktop
    with terminal #1): a second terminal (Ctrl-Alt-T) opens beside the
    first; each has its own variables and history; keys typed with sendkey
    reach only the focused one (read back from screendumps by matching the
    font's glyphs); serial follows the focused terminal; resize; and every
    way to close one (exit, close <n>, the close box, Alt-F4), then a serial
    key with no terminal left opens a new one."""
    failures = 0
    dump = os.path.join(ROOT, "build", "terminals.ppm")

    def check(ok, label, detail=""):
        nonlocal failures
        failures += not ok
        print(f"{'PASS' if ok else 'FAIL'}: terminal: {label}" + ("" if ok or not detail else f"\n  {detail}"))
        return ok

    def wait_for(text: str):
        return text.encode() in s.read_until(text.encode(), timeout)

    def has(lines, text):
        return any(text in l for l in lines)

    boot = s.read_prompt(boot_timeout(timeout))
    if not check(PROMPT_RE.search(boot) and b"desktop: on" in s.log and b"cmdline: ''" in s.log,
                 "boots into the desktop with a prompt", repr(boot[-200:])):
        return failures
    wins, _ = s.windows()
    w1 = wins.get(1)
    if not check(list(wins) == [1] and w1[4] and w1[5] == "Terminal 1", "one focused terminal", str(wins)):
        return failures
    s.command("set a 1")
    check("\r\n1\r\n" in s.command("get a"), "set/get in terminal #1")

    # A second terminal, beside the first; serial follows it.
    s.sendkeys(["ctrl-alt-t"])
    check(wait_for("wm: focus #2"), "Ctrl-Alt-T opens terminal #2")
    s.read_prompt(timeout)  # #2's first prompt, now on serial
    wins, _ = s.windows()
    w1, w2 = wins.get(1), wins.get(2)
    if not check(w1 and w2 and w2[4] and w2[5] == "Terminal 2" and w2[0] >= w1[0] + w1[2] and w2[1] == w1[1],
                 "#2 focused, side by side with #1", str(wins)):
        return failures
    check("get: not set: a" in s.command("get a"), "#2 has its own variables")
    s.command("set a 2")
    check("\r\n2\r\n" in s.command("get a"), "set/get in #2")
    s.sendkeys(key_names("echo two\n"))
    check("\r\ntwo\r\n" in s.read_prompt(timeout).decode(errors="replace"), "keyboard types into #2")

    # Click #1: focus and serial move to it.
    s.click(w1[0] + w1[2] // 2, w1[1] + w1[3] // 2)
    check(wait_for("wm: focus #1"), "click focuses #1")
    check("\r\n1\r\n" in s.command("get a"), "#1 kept its variable")
    got = s.command("history")
    check("set a 1" in got and "set a 2" not in got and "echo two" not in got, "#1's history is its own", repr(got))
    s.sendkeys(key_names("echo one\n"))
    check("\r\none\r\n" in s.read_prompt(timeout).decode(errors="replace"), "keyboard types into #1")

    # The screen: each window shows only its own typing.
    s.warp(640, 600)  # pointer off the text
    time.sleep(0.3)
    s.screendump(dump)
    t1, t2 = ocr_window(dump, w1), ocr_window(dump, w2)
    check(has(t1, "> echo one") and has(t1, "> get a") and not has(t1, "echo two"),
          "screen: #1 shows its session only", "\n  ".join(t1))
    check(has(t2, "> echo two") and has(t2, "get: not set: a") and not has(t2, "echo one"),
          "screen: #2 shows its session only", "\n  ".join(t2))
    w, h, pix = read_ppm(dump)
    check(pixel(w, pix, w1[0] + 4, w1[1] + 12) == TITLE_FOCUSED and pixel(w, pix, w2[0] + 4, w2[1] + 12) == TITLE_UNFOCUSED,
          "screen: #1's title bar focused, #2's not")

    # Resize #2 smaller from its grip (focuses it); the shell carries on.
    grip = (w2[0] + w2[2] - 3, w2[1] + w2[3] - 3)
    s.drag(grip, (-160, -120))
    check(wait_for("wm: resize #2"), "grip drag resizes #2")
    wins, _ = s.windows()
    r2 = wins.get(2)
    check(r2 and r2[2] < w2[2] and r2[3] < w2[3] and r2[4], "#2 smaller and focused", str(wins))
    check("\r\nsmall\r\n" in s.command("echo small"), "#2's shell works after the resize")
    s.warp(640, 600)
    time.sleep(0.3)
    s.screendump(dump)
    t2 = ocr_window(dump, r2)
    check(has(t2, "> echo small") and has(t2, "warp: x=640 y=600"),
          "screen: #2 redrawn at its new size", "\n  ".join(t2))

    # Closing: exit, close <n> on itself, the close box, Alt-F4.
    s.send("exit")
    check(wait_for("wm: close #2"), "exit closes #2")
    check(wait_for("wm: focus #1"), "focus back to #1")
    wins, _ = s.windows()
    check(list(wins) == [1] and wins[1][4], "only #1 left", str(wins))
    s.send("open terminal")
    check(wait_for("wm: focus #3"), "open terminal opens #3")
    s.read_prompt(timeout)  # #1's prompt
    s.read_prompt(timeout)  # #3's first prompt
    s.send("close 3")
    check(wait_for("wm: close #3"), "close 3 from #3 closes it")
    _, buttons = s.windows()
    plus = buttons[0]
    s.click(plus[0] + plus[2] // 2, plus[1] + plus[3] // 2)
    check(wait_for("wm: focus #4"), "+ Terminal opens #4")
    s.read_prompt(timeout)
    wins, _ = s.windows()
    w4 = wins.get(4)
    if w4:
        s.click(w4[0] + w4[2] - 12, w4[1] + 12)
        check(wait_for("wm: close #4"), "the close box closes #4")
    s.sendkeys(["alt-f4"])
    check(wait_for("wm: close #1"), "Alt-F4 closes #1, the last terminal")
    s.send("")
    check(wait_for("wm: focus #5"), "a serial key with no terminal opens one")
    s.read_prompt(timeout)
    wins, _ = s.windows()
    check(list(wins) == [5] and wins[5][4], "terminal #5 is the only window", str(wins))
    got = s.command("open log")
    wins, _ = s.windows()
    check("open log: #6" in got and wins.get(6, (0,) * 6)[5] == "Log", "open log shows the kernel log", repr(got))
    # Phase 6E: programs and pipelines in a terminal window (serial follows #5).
    got = s.command("/bin/cat /README | /bin/wc")
    check(f"\r\n{README_WC}\r\n" in got, "/bin/cat /README | /bin/wc works in a terminal window", repr(got))
    failures += program_io_checks(s, timeout, "terminal window")
    return failures


# ---- Phase 8H: the browser -------------------------------------------------

BROWSE_TITLE_RE = re.compile(rb"browse: title '([^']*)'")
BROWSE_SCROLL_RE = re.compile(rb"browse: scroll y=(\d+)")


def browse_checks(s: Session, timeout: float) -> int:
    """Phase 8H on the desktop: /bin/browse on rootfs /www (file://). The
    browser writes "browse: ..." lines to serial on navigation, title
    changes, scrolling, submits, errors and when a load is done; the checks
    wait for those, then look at `windows` and screendumps. Page pixels:
    the window's content starts 2 px right and 22 px down from its frame,
    and the page 30 px below that (the toolbar)."""
    failures = 0
    dump = os.path.join(ROOT, "build", "browse.ppm")

    def check(ok, label, detail=""):
        nonlocal failures
        failures += not ok
        print(f"{'PASS' if ok else 'FAIL'}: 8H browse: {label}" + ("" if ok or not detail else f"\n  {detail}"))
        return ok

    def find(title):
        wins, _ = s.windows()
        for i, w in wins.items():
            if w[5] == title:
                return i, w
        return None, None

    def wait_title(title, t=60.0):
        got = s.read_until(f"browse: title '{title}'".encode(), t)
        return f"browse: title '{title}'".encode() in got

    def kill_all(name="browse"):
        for m in re.finditer(rf"^\s*(\d+)\s+\d+\s+running\s+\d+\s+{name}", s.command("ps"), re.M):
            s.command(f"kill {m.group(1)}", timeout)
        time.sleep(0.5)

    boot = s.read_prompt(boot_timeout(timeout))
    if not check(PROMPT_RE.search(boot) and b"desktop: on" in s.log, "boots into the desktop", repr(boot[-200:])):
        return failures
    check(b"mouse with wheel" in s.log, "the PS/2 mouse is in IntelliMouse mode (wheel)")

    t0 = time.time()
    s.command("browse file:///www/index.html &", timeout)
    got = s.read_until(b"browse: done file:///www/index.html", 120)
    check(b"browse: done file:///www/index.html" in got, "loads file:///www/index.html", repr(got[-300:]))
    m = re.search(rb"browse: done file:///www/index.html in (\d+) ms", got)
    print(f"harness: browse started and loaded the test page in {time.time() - t0:.1f} s"
          + (f" (load {int(m.group(1))} ms)" if m else ""))
    time.sleep(0.8)
    wid, w = find("Wiffer test page")
    if not check(w is not None and w[4], "the window title is the page <title>", str(s.windows())):
        return failures
    px0, py0 = w[0] + 2, w[1] + 22 + 30  # page origin on screen

    def page_pixel(x, y, want, t=5.0):
        return s.wait_pixel(px0 + x, py0 + y, bytes.fromhex(want), dump, timeout=t)

    px = page_pixel(100, 40, "C02080")
    check(px == bytes.fromhex("C02080"), "the page's coloured box is on screen", px.hex())
    px = page_pixel(300, 90, "E0A020")
    check(px == bytes.fromhex("E0A020"), "a linked stylesheet applies", px.hex())

    # A link click, back and forward.
    s.click(px0 + 150, py0 + 120)
    check(wait_title("Second page"), "clicking a link navigates (title changes)")
    time.sleep(0.5)
    check(find("Second page")[0] is not None, "the window title follows")
    px = page_pixel(100, 40, "20A0C0")
    check(px == bytes.fromhex("20A0C0"), "the second page is drawn", px.hex())
    s.sendkeys(["alt-left"])
    check(wait_title("Wiffer test page"), "Alt-Left goes back")
    s.sendkeys(["alt-right"])
    check(wait_title("Second page"), "Alt-Right goes forward")
    s.sendkeys(["alt-left"])
    wait_title("Wiffer test page")
    s.read_until(b"browse: done file:///www/index.html", 30)
    time.sleep(0.5)

    # Scrolling: End, Home, the wheel.
    s.sendkeys(["end"])
    got = s.read_until(b"browse: scroll y=", 10) + s.read_until(b"\n", 2)
    m = BROWSE_SCROLL_RE.search(got)
    check(m is not None and int(m.group(1)) > 2500, "End scrolls to the bottom", repr(got[-200:]))
    vh = w[3] - 22 - 2 - 30 - 20
    px = page_pixel(100, vh - 40, "2060E0")
    check(px == bytes.fromhex("2060E0"), "the last block is on screen", px.hex())
    s.sendkeys(["home"])
    got = s.read_until(b"browse: scroll y=0", 10)
    check(b"browse: scroll y=0" in got, "Home scrolls to the top", repr(got[-200:]))
    s.warp(px0 + 600, py0 + 300)
    s.monitor("mouse_move 0 0 -1")
    got = s.read_until(b"browse: scroll y=60", 10)
    check(b"browse: scroll y=60" in got, "the wheel scrolls down 60 px a notch", repr(got[-200:]))
    s.monitor("mouse_move 0 0 1")
    got = s.read_until(b"browse: scroll y=0", 10)
    check(b"browse: scroll y=0" in got, "and back up", repr(got[-200:]))
    s.sendkeys(["pgdn"])
    got = s.read_until(b"browse: scroll y=", 10) + s.read_until(b"\n", 2)
    m = BROWSE_SCROLL_RE.search(got)
    check(m is not None and int(m.group(1)) > 300, "PgDn pages down", repr(got[-200:]))
    s.sendkeys(["home"])
    s.read_until(b"browse: scroll y=0", 10)

    # A form: type into the text field, submit with Enter.
    s.click(px0 + 440, py0 + 20)
    time.sleep(0.3)
    s.sendkeys(["a", "b", "c", "ret"])
    got = s.read_until(b"browse: title 'Second page'", 30)
    check(b"submit GET file:///www/page2.html?q=wifferabc&c=on&s=one" in got, "a form submits by GET with the typed text",
          repr(got[-300:]))

    # Errors and hostile pages, each in its own browser.
    s.command("browse file:///www/missing.html &", timeout)
    got = s.read_until(b"browse: title 'File not found'", 60)
    check(b"browse: error file:///www/missing.html: File not found" in got, "a missing file is an error page", repr(got[-300:]))
    for name in ("deep", "junk"):
        s.command(f"browse file:///www/{name}.html &", timeout)
        got = s.read_until(f"browse: done file:///www/{name}.html".encode(), 120)
        check(f"browse: done file:///www/{name}.html".encode() in got, f"loads the hostile page {name}.html", repr(got[-300:]))
    time.sleep(1.0)
    got = s.command("ps", timeout)
    n = len(re.findall(r"running\s+\d+\s+browse", got))
    check(n == 4, "all four browsers still run after the hostile pages", repr(got))
    m = re.search(r"(\d+) used \((\d+) MiB\)", s.command("mem", timeout))
    if m:
        print(f"harness: memory in use with four browsers open: {m.group(2)} MiB")
    kill_all()
    check(find("Wiffer test page")[0] is None, "killing the browser closes its window")

    # Over the network: the harness's HTTP server, HTTPS with the test CA
    # (fetched with /bin/fetch), and a refused connection.
    certs = os.path.join(ROOT, "tests", "certs")
    with open(os.path.join(certs, "roots.der"), "rb") as f:
        ca = f.read()
    page = (b"<!DOCTYPE html><title>Over HTTP</title><link rel=stylesheet href=/s.css>"
            b"<div id=b style='width:200px;height:80px;background:#30A050'></div><img src=/g.png>")
    with open(os.path.join(ROOT, "rootfs", "www", "green.png"), "rb") as f:
        png = f.read()
    files = {"/": (page, [("Content-Type", "text/html")]), "/s.css": (b"body{margin:0}", [("Content-Type", "text/css")]),
             "/g.png": (png, [("Content-Type", "image/png")]), "/testca.der": (ca, []),
             "/moved": ("redirect", 302, "/")}
    port, stop = fetch_server(files)
    tport, tstop = fetch_server({"/": (b"<title>Over HTTPS</title><p>secure", [("Content-Type", "text/html")])},
                                tls=(os.path.join(certs, "leaf-ec.chain.pem"), os.path.join(certs, "leaf-ec.key.pem")))
    try:
        s.command(f"browse http://10.0.2.2:{port}/moved &", timeout)
        got = s.read_until(b"browse: title 'Over HTTP'", 90)
        got += s.read_until(b"browse: done http://10.0.2.2", 60)
        got += s.read_until(b"bytes)", 5)
        check(b"browse: title 'Over HTTP'" in got and b"2/2 resources" in got,
              "http://: a redirect, then the page with its stylesheet and image", repr(got[-400:]))
        time.sleep(0.8)
        _, w = find("Over HTTP")
        if check(w is not None, "the HTTP page's window", str(s.windows())):
            px = s.wait_pixel(w[0] + 2 + 100, w[1] + 22 + 30 + 40, bytes.fromhex("30A050"), dump)
            check(px == bytes.fromhex("30A050"), "the HTTP page is drawn", px.hex())
        # (Command lines stay short: the terminal window is 76 columns wide.)
        s.command(f"fetch -o /ca.der http://10.0.2.2:{port}/testca.der", 30.0)
        s.command(f"browse --ca /ca.der -r localhost:10.0.2.2 https://localhost:{tport}/ &", timeout)
        got = s.read_until(b"browse: title 'Over HTTPS'", 90)
        check(b"browse: title 'Over HTTPS'" in got, "https:// with the test CA (TLS 1.3)", repr(got[-400:]))
        s.command(f"browse -r localhost:10.0.2.2 https://localhost:{tport}/ &", timeout)
        got = s.read_until(b"browse: title 'Secure connection failed'", 90)
        check(b"Secure connection failed: TLS:" in got,
              "an untrusted certificate is a TLS error page", repr(got[-400:]))
        s.command(f"browse http://10.0.2.2:{free_port()}/ &", timeout)
        got = s.read_until(b"browse: title 'Connection refused'", 60)
        check(b"browse: title 'Connection refused'" in got, "a closed port is a connection-refused page", repr(got[-400:]))
        s.command("browse http://no-such-host.invalid/ &", timeout)
        got = s.read_until(b"browse: title 'Server not found'", 60)
        check(b"browse: title 'Server not found'" in got, "an unknown host is a DNS error page", repr(got[-400:]))
    finally:
        stop()
        tstop()
    got = s.command("ps", timeout)
    check(len(re.findall(r"running\s+\d+\s+browse", got)) == 5, "every browser survived", repr(got))
    kill_all()
    return failures


def web_checks(s: Session, timeout: float) -> int:
    """Phase 8I on the desktop: /bin/browse against tests/web_server.py (HTTP
    and, with the test CA, HTTPS) serving tests/web/. Layout, image, form,
    cookie, redirect, chunked and compressed fixtures, then hostile servers
    (stalls, truncation, reset, garbage, huge headers, an endless stream, a
    decompression bomb, a PNG with lying dimensions): after each the browser
    must still be alive. Waits are on the browser's "browse: " serial lines
    with generous timeouts, never on sleeps alone. Page pixels: the window's
    content starts 2 px right and 22 px down of its frame, and the page 30 px
    below that (the toolbar)."""
    import web_server
    failures = 0
    dump = os.path.join(ROOT, "build", "web.ppm")

    def check(ok, label, detail=""):
        nonlocal failures
        failures += not ok
        print(f"{'PASS' if ok else 'FAIL'}: 8I web: {label}" + ("" if ok or not detail else f"\n  {detail}"))
        return ok

    def find(title):
        wins, _ = s.windows()
        for i, w in wins.items():
            if w[5] == title:
                return i, w
        return None, None

    def browsers():
        return re.findall(r"^\s*(\d+)\s+\d+\s+running\s+\d+\s+browse", s.command("ps", timeout), re.M)

    def kill_all():
        # `ps` says "killing" once a kill has arrived, so one that says "running"
        # was missed: kill it, too. A line of a browser's log in the middle of its
        # row hides it from us, so only two empty lists in a row count.
        empty = 0
        for _ in range(20):
            left = browsers()
            empty = 0 if left else empty + 1
            if empty == 2:
                break
            for pid in left:
                s.command(f"kill {pid}", timeout)
            time.sleep(0.25)

    boot = s.read_prompt(boot_timeout(timeout))
    if not check(PROMPT_RE.search(boot) and b"desktop: on" in s.log, "boots into the desktop", repr(boot[-200:])):
        return failures

    srv = web_server.WebServer()
    tsrv = web_server.WebServer(tls=True)
    base = f"http://10.0.2.2:{srv.port}"
    sbase = f"https://localhost:{tsrv.port}"
    TLSARGS = "--ca /ca.der -r localhost:10.0.2.2"  # (the terminal is 76 columns wide: keep lines short)
    try:
        web_checks_run(s, timeout, check, find, browsers, kill_all, srv, tsrv, base, sbase, TLSARGS, dump)
    finally:
        srv.stop()
        tsrv.stop()
    return failures


def web_checks_run(s, timeout, check, find, browsers, kill_all, srv, tsrv, base, sbase, TLSARGS, dump) -> int:
    """The body of web_checks (split so the servers are always stopped). Returns
    0: failures are counted by `check`."""
    def launch(url, flags=""):
        s.command(f"browse {flags} {url} &".replace("  ", " "), timeout)

    def load(url, flags="", t=120.0):
        """Open `url` in a new browser: (text up to the end of its "done"
        line, or what arrived by the deadline; whether it finished)."""
        launch(url, flags)
        got = s.read_until(f"browse: done {url}".encode(), t)
        found = f"browse: done {url}".encode() in got
        if found:
            got += s.read_until(b"\n", 10)
        return got.decode(errors="replace"), found

    def resources(text):
        m = re.search(r"(\d+)/(\d+) resources", text)
        return (int(m.group(1)), int(m.group(2))) if m else None

    def origin(title):
        _, w = find(title)
        return (w[0] + 2, w[1] + 22 + 30) if w else None

    def pixel_in_page(title, x, y, want=None, t=6.0):
        o = origin(title)
        if o is None:
            return None
        if want is None:
            return s.pixel_at(o[0] + x, o[1] + y, dump)
        return s.wait_pixel(o[0] + x, o[1] + y, bytes.fromhex(want), dump, timeout=t)

    def read_title(title, t=60.0):
        got = s.read_until(f"browse: title '{title}'".encode(), t)
        return f"browse: title '{title}'".encode() in got, got.decode(errors="replace")

    # The test CA, with /bin/fetch, as in browse_checks.
    s.command(f"fetch -o /ca.der {base}/testca.der", 30.0)
    if os.environ.get("WIFFER_WEB_JS_ONLY"):  # development: only the scripted pages
        web_js_checks(s, timeout, check, find, browsers, kill_all, launch, load, pixel_in_page, origin, read_title, srv, base)
        return 0

    # ---- Layout fixtures: each loads cleanly (title, no error, every
    # subresource); a few have pixels at known places.
    pages = [("layout/block.html", "Layout: block"), ("layout/inline.html", "Layout: inline"),
             ("layout/float.html", "Layout: float"), ("layout/position.html", "Layout: position"),
             ("layout/table.html", "Layout: table"), ("layout/flex.html", "Layout: flex"),
             ("layout/lists.html", "Layout: lists"), ("layout/fonts.html", "Layout: fonts"),
             ("layout/colors.html", "Layout: colors"), ("big.html", "Tall page")]
    pixels = {"layout/colors.html": [(10, 25, "FF0000"), (10, 75, "00FF00"), (10, 125, "0000FF"), (10, 175, "FF8000")],
              "layout/float.html": [(50, 50, "E04040")],
              "layout/position.html": [(340, 130, "8040C0"), (110, 45, "C0A020")]}
    t0 = time.time()
    for path, title in pages:
        got, found = load(f"{base}/{path}")
        ok = found and f"title '{title}'" in got and "browse: error" not in got and "subresource failed" not in got
        if not check(ok, f"{path} loads with title '{title}'", got[-300:]):
            kill_all()
            continue
        time.sleep(0.5)
        for x, y, want in pixels.get(path, []):
            px = pixel_in_page(title, x, y, want)
            check(px == bytes.fromhex(want), f"{path}: pixel ({x},{y}) is #{want}", px.hex() if px else "no window")
        kill_all()
    print(f"harness: {len(pages)} layout pages in {time.time() - t0:.0f} s")

    # ---- Declarative shadow DOM (Phase 9I), with no script engine: the page
    # renders pixel for pixel like its light-DOM equivalent.
    def page_region(path, title, want_pixels, w=360, h=200):
        got, found = load(f"{base}/{path}")
        ok = found and f"title '{title}'" in got and "browse: error" not in got
        if not check(ok, f"{path} loads with title '{title}'", got[-300:]):
            kill_all()
            return None
        time.sleep(0.8)
        for x, y, want in want_pixels:
            px = pixel_in_page(title, x, y, want)
            check(px == bytes.fromhex(want), f"{path}: pixel ({x},{y}) is #{want}", px.hex() if px else "no window")
        o = origin(title)
        region = None
        if o:
            s.screendump(dump)
            pw, ph, pix = read_ppm(dump)
            region = [pixel(pw, pix, o[0] + x, o[1] + y) for y in range(0, h, 2) for x in range(0, w, 2)]
        kill_all()
        return region
    dsd_pixels = [(12, 12, "802040"), (300, 25, "2060E0"), (32, 57, "E0A020")]
    shadow = page_region("layout/shadow.html", "Layout: shadow", dsd_pixels)
    light = page_region("layout/shadow-light.html", "Layout: shadow light", dsd_pixels)
    if shadow is not None and light is not None:
        diff = sum(1 for a, b in zip(shadow, light) if a != b)
        check(diff == 0, "declarative shadow DOM page renders like its light-DOM twin (JS off)", f"{diff} of {len(shadow)} sampled pixels differ")

    # ---- Images: PNG with alpha, JPEG baseline and progressive, GIF.
    got, found = load(f"{base}/images.html")
    check(found and resources(got) == (4, 4) and "can't decode" not in got, "images.html: all four images fetched and decoded", got[-300:])
    time.sleep(0.8)
    px = pixel_in_page("Images", 20, 30, "20A040")
    check(px == bytes.fromhex("20A040"), "an opaque PNG pixel is exact", px.hex() if px else "no window")
    px = pixel_in_page("Images", 60, 30)
    check(px is not None and px[0] >= 250 and 110 <= px[1] <= 145 and abs(px[1] - px[2]) <= 3,
          "a half-transparent PNG pixel blends with the page", px.hex() if px else "no window")
    for name, x in (("baseline JPEG", 150), ("progressive JPEG", 254)):
        px = pixel_in_page("Images", x, 37)
        check(px is not None and px != b"\xff\xff\xff", f"the {name} is drawn", px.hex() if px else "no window")
    kill_all()

    # ---- SVG icons (Phase 8J): <img>, inline <svg> styled by page CSS,
    # an external <use> sprite and a mask-image icon.
    got, found = load(f"{base}/icons.html")
    check(found and resources(got) == (3, 3) and "can't decode" not in got, "icons.html: the three SVG files fetched and decoded", got[-300:])
    time.sleep(0.8)
    for x, y, want, what in ((20, 20, "802040", "<img> SVG: the circle"), (3, 3, "E0A020", "<img> SVG: the square"),
                             (95, 35, "2060E0", "inline svg: fill=currentColor from page CSS"), (72, 12, "FFFFFF", "inline svg: a path"),
                             (155, 35, "30A050", "use of an external sprite"), (125, 5, "A02020", "sprite: currentColor from the page"),
                             (200, 20, "C02080", "mask-image icon: inside the mask"), (182, 2, "FFFFFF", "mask-image icon: masked out")):
        px = pixel_in_page("Icons", x, y, want)
        check(px == bytes.fromhex(want), f"icons.html: {what} (#{want})", px.hex() if px else "no window")
    kill_all()

    # ---- Navigation in one browser: the index, a link click, back and forward.
    got, found = load(f"{base}/")
    check(found and "title 'Web fixtures'" in got, "the index loads", got[-300:])
    time.sleep(0.5)
    px = pixel_in_page("Web fixtures", 40, 30, "D02080")
    check(px == bytes.fromhex("D02080"), "the index's coloured box", px.hex() if px else "no window")
    o = origin("Web fixtures")
    if o:
        s.click(o[0] + 100, o[1] + 80)
        ok, got = read_title("Layout: block")
        check(ok and "click link" in got, "clicking the first link opens the block page", got[-200:])
        s.sendkeys(["alt-left"])
        ok, got = read_title("Web fixtures")
        check(ok, "Alt-Left returns to the index", got[-200:])
        s.sendkeys(["alt-right"])
        ok, got = read_title("Layout: block")
        check(ok, "Alt-Right goes forward again", got[-200:])
    kill_all()

    # ---- Redirects.
    for code in (301, 302, 303, 307):
        launch(f"{base}/redir/{code}")
        ok, got = read_title("Redirect target", 90)
        check(ok and srv.last("/redir/ok") is not None, f"a {code} redirect is followed", got[-300:])
        kill_all()
    launch(f"{base}/redir/chain")
    ok, got = read_title("Redirect target", 90)
    check(ok and srv.count("/redir/c4") == 1, "a 301, 302, 303 and 307 chain ends at the target", got[-300:])
    kill_all()
    launch(f"{base}/redir/loop")
    ok, got = read_title("Redirect loop", 90)
    check(ok, "a redirect loop is an error page", got[-300:])
    check(len(browsers()) == 1, "the browser survives the loop")
    kill_all()

    # ---- Chunked and compressed responses.
    for path, title in (("chunked", "Chunked page"), ("gzip", "Gzip page"), ("deflate", "Deflate page")):
        got, found = load(f"{base}/{path}")
        check(found and f"title '{title}'" in got and "browse: error" not in got, f"/{path} is decoded", got[-300:])
        kill_all()

    # ---- Cookies: Set-Cookie on a redirecting response, then a page echoing what came back.
    launch(f"{base}/cookie/set")
    got = s.read_until(b"browse: title 'Cookie ", 60).decode(errors="replace") + s.read_until(b"\n", 5).decode(errors="replace")
    last = srv.last("/cookie/echo")
    ck = last["headers"].get("cookie", "") if last else ""
    check("sid=wiffer42" in got and "theme=dark" in got and "sid=wiffer42" in ck and "theme=dark" in ck,
          "cookies set by a redirect come back on the next request", f"{got[-200:]!r} {ck!r}")
    kill_all()

    # ---- Forms: type into the field, Enter. The server echoes the fields in the title.
    got, found = load(f"{base}/form.html")
    check(found, "form.html loads", got[-200:])
    time.sleep(0.5)
    o = origin("Form page")
    if o:
        s.click(o[0] + 40, o[1] + 30)
        time.sleep(0.3)
        s.sendkeys(["a", "b", "c", "ret"])
        got = s.read_until(b"browse: title 'Echo GET", 60).decode(errors="replace") + s.read_until(b"\n", 5).decode(errors="replace")
        check("submit GET" in got and "q=abc&h=hid&c=on" in got, "a GET form is echoed by the server", got[-300:])
        time.sleep(1.0)
        px = pixel_in_page("Echo GET q=abc&h=hid&c=on", 60, 30, "FFFFFF")
        check(px == b"\xff\xff\xff", "the page after a submit has no leftover text field where the input was",
              px.hex() if px else "no window")
        req = srv.last("/echo")
        check(req is not None and req["path"] == "/echo?q=abc&h=hid&c=on", "the GET query string the server saw",
              str(req and req["path"]))
        s.sendkeys(["alt-left"])
        ok, got = read_title("Form page", 30)
        check(ok, "Alt-Left goes back to the form", got[-200:])
        time.sleep(0.8)
        o = origin("Form page")
        if o:
            s.click(o[0] + 40, o[1] + 90)
            time.sleep(0.3)
            s.sendkeys(["x", "y", "z", "ret"])
            got = s.read_until(b"browse: title 'Echo POST", 60).decode(errors="replace") + s.read_until(b"\n", 5).decode(errors="replace")
            check("submit POST" in got and "p=xyz&h=post" in got, "a POST form is echoed by the server", got[-300:])
            post = None
            with srv.lock:
                for r in srv.requests:
                    if r["method"] == "POST":
                        post = r
            check(post is not None and post["body"] == b"p=xyz&h=post"
                  and post["headers"].get("content-type", "").startswith("application/x-www-form-urlencoded"),
                  "the POST body and content type the server saw", repr(post and (post["body"], post["headers"])))
    kill_all()

    # ---- Errors: an HTTP 404 with a body, a refused port.
    got, found = load(f"{base}/no/such/page")
    check("title 'Not found'" in got, "an HTTP 404 shows the server's page", got[-300:])
    kill_all()
    launch(f"http://10.0.2.2:{free_port()}/")
    ok, got = read_title("Connection refused", 60)
    time.sleep(0.5)
    check(ok and find("Connection refused")[0] is not None, "a refused connection is an error page (and the window title)", got[-300:])
    kill_all()

    # ---- HTTPS with the test CA.
    got, found = load(f"{sbase}/", TLSARGS)
    check(found and "title 'Web fixtures'" in got, "https:// index through TLS 1.3", got[-300:])
    time.sleep(0.5)
    px = pixel_in_page("Web fixtures", 40, 30, "D02080")
    check(px == bytes.fromhex("D02080"), "the https page is drawn", px.hex() if px else "no window")
    kill_all()
    got, found = load(f"{sbase}/gzip", TLSARGS)
    check(found and "title 'Gzip page'" in got, "a gzip response over TLS", got[-300:])
    kill_all()

    # ---- Hostile servers. Each in its own browser; afterwards it must be alive.
    def hostile(name, expect=None, stop=False, settle=10.0, b=base, flags="", path=None):
        """Open /hostile/<name>. Without `stop`, the load must end (a "done" or
        "error" line) and the line must match the regex `expect`. With stop=True
        the load never ends by itself: after `settle` seconds it is still
        pending, Escape (Stop) must log "browse: stopped". Either way the
        browser must still be running."""
        url = f"{b}{path or '/hostile/' + name}"
        launch(url, flags)
        pat = re.compile(rb"browse: (done|error) " + re.escape(url.encode()) + rb"[^\n]*")
        got = b""
        deadline = time.time() + (settle if stop else 120)
        while time.time() < deadline and not pat.search(got):
            got += s.read_until(b"\n", min(5.0, max(0.1, deadline - time.time())))
        m = pat.search(got)
        text = got.decode(errors="replace")
        if stop:
            check(m is None, f"hostile {name}: the load is still pending after {settle:.0f} s", text[-300:])
            s.sendkeys(["esc"])
            more = s.read_until(b"browse: stopped", 20)
            check(b"browse: stopped" in more, f"hostile {name}: Escape stops the load", more.decode(errors="replace")[-300:])
        else:
            line = m.group(0).decode(errors="replace") if m else ""
            check(m is not None and re.search(expect, line) is not None, f"hostile {name}: the load ends ({expect})", text[-400:])
        n = len(browsers())
        check(n == 1, f"hostile {name}: the browser is still running", f"{n} browsers")
        return text

    hostile("stall-headers", stop=True)
    kill_all()
    hostile("stall-body", stop=True)
    kill_all()
    hostile("truncated", r"")
    kill_all()
    hostile("reset", r"error \S+: (Connection failed|Bad response|Connection refused)")
    kill_all()
    hostile("garbage", r"error \S+: Bad response")
    kill_all()
    hostile("hugeheaders", r"")
    kill_all()
    hostile("bomb", r"error \S+: (Too large|Content encoding error)")
    kill_all()
    got = hostile("pngdims", r"done ")
    check("title 'Lying PNG'" in got, "the lying PNG page itself still loads", got[-300:])
    kill_all()
    hostile("truncated over TLS", r"", b=sbase, flags=TLSARGS, path="/ht")  # (short: the command line must fit the terminal)
    kill_all()
    # An endless chunked stream is cut off by a size limit, or stopped by hand.
    url = f"{base}/hostile/endless"
    launch(url)
    pat = re.compile(rb"browse: (done|error) " + re.escape(url.encode()) + rb"[^\n]*")
    got, deadline = b"", time.time() + 15
    while time.time() < deadline and not pat.search(got):
        got += s.read_until(b"\n", 5)
    m = pat.search(got)
    if m is None:
        s.sendkeys(["esc"])
        more = s.read_until(b"browse: stopped", 30)
        check(b"browse: stopped" in more, "hostile endless: still streaming after 15 s, Escape stops it",
              more.decode(errors="replace")[-300:])
    else:
        check(b"error" in m.group(0), "hostile endless: cut off by a limit", m.group(0).decode(errors="replace"))
    check(len(browsers()) == 1, "hostile endless: the browser is still running")
    kill_all()

    # ---- Phase 9H: scripts in the browser.
    web_js_checks(s, timeout, check, find, browsers, kill_all, launch, load, pixel_in_page, origin, read_title, srv, base)

    # The system is still sound afterwards: a fresh browser loads a page.
    got, found = load(f"{base}/layout/lists.html")
    check(found and "title 'Layout: lists'" in got, "a fresh browser still loads a page after all the hostile servers", got[-300:])
    m = re.search(r"(\d+) used \((\d+) MiB\)", s.command("mem", timeout))
    if m:
        print(f"harness: memory in use at the end of the web checks: {m.group(2)} MiB")
    kill_all()
    return 0


def web_js_checks(s, timeout, check, find, browsers, kill_all, launch, load, pixel_in_page, origin, read_title, srv, base):
    """Phase 9H: tests/web/js/ pages with scripts (title, a click handler with a
    pixel check, fetch of /json rendered into the page, a cross-origin fetch
    that must fail, timer ordering, an endless loop stopped by the time
    budget, jQuery, the console panel) and --nojs. Timings go to stdout."""
    def line_ms(text, pat):
        m = re.search(pat, text)
        return int(m.group(1)) if m else None

    if os.environ.get("WIFFER_WEB_JS_ONLY") == "9j":  # development: only Phase 9J's pages
        web_js9j_checks(s, timeout, check, find, browsers, kill_all, launch, load, pixel_in_page, origin, read_title, srv, base)
        return

    # A script sets the title and a style; <noscript> is not rendered.
    got, found = load(f"{base}/js/title.html")
    if found and "title 'JS title ok'" not in got:
        got += read_title("JS title ok", 20)[1]
    check(found and "title 'JS title ok'" in got, "js/title.html: document.title set by a script", got[-400:])
    check(f"browse: script {base}/js/title.js " in got and "console log external script ran, body present" in got,
          "js/title.html: the external script ran after the parse", got[-400:])
    check("event DOMContentLoaded" in got and "event load" in got, "js/title.html: DOMContentLoaded and load", got[-400:])
    time.sleep(0.8)
    px = pixel_in_page("JS title ok", 10, 10, "30A060")
    check(px == bytes.fromhex("30A060"), "js/title.html: the script's style is painted", px.hex() if px else "no window")
    px = pixel_in_page("JS title ok", 150, 130, "FFFFFF")
    check(px == b"\xff\xff\xff", "js/title.html: <noscript> content is not rendered", px.hex() if px else "no window")
    kill_all()
    got, found = load(f"{base}/js/title.html", "--nojs")
    check(found and "title 'JS title ok'" not in got and "browse: script" not in got, "--nojs: no script runs", got[-300:])
    time.sleep(0.8)
    px = pixel_in_page("JS title start", 150, 130, "FF0000")
    check(px == bytes.fromhex("FF0000"), "--nojs: <noscript> content is rendered", px.hex() if px else "no window")
    kill_all()

    # A click handler toggles a class: the restyle is painted.
    got, found = load(f"{base}/js/toggle.html")
    check(found, "js/toggle.html loads", got[-300:])
    time.sleep(0.8)
    px = pixel_in_page("JS toggle", 100, 40, "2040C0")
    check(px == bytes.fromhex("2040C0"), "js/toggle.html: the box before a click", px.hex() if px else "no window")
    o = origin("JS toggle")
    restyles = []
    if o:
        for n, state, want in ((1, "on", "C04020"), (2, "off", "2040C0")):
            s.click(o[0] + 100, o[1] + 40)
            ok, got = read_title(f"JS toggle {n} {state}", 30)
            got += s.read_until(b"browse: restyle", 10).decode(errors="replace") + s.read_until(b"\n", 5).decode(errors="replace")
            check(ok and "console log clicked at 100,40" in got, f"js/toggle.html: click {n} runs the handler", got[-300:])
            ms = line_ms(got, r"browse: restyle \d+ nodes (\d+) ms")
            s.warp(4, 4)  # the pointer sprite would cover the pixel
            if ms is not None:
                restyles.append(ms)
            px = pixel_in_page(f"JS toggle {n} {state}", 100, 40, want)
            check(px == bytes.fromhex(want), f"js/toggle.html: after click {n} the box is #{want}", px.hex() if px else "no window")
        print(f"harness: restyle per class toggle (TCG): {restyles} ms")
        # The console panel evaluates in the page's realm.
        s.sendkeys(["ctrl-shift-j"])
        got = s.read_until(b"browse: console open", 10).decode(errors="replace")
        check("browse: console open" in got, "Ctrl-Shift-J opens the console", got[-200:])
        time.sleep(0.3)
        s.sendkeys(list("document") + ["dot"] + list("title") + ["ret"])
        got = s.read_until(b"browse: console eval", 20).decode(errors="replace") + s.read_until(b"\n", 5).decode(errors="replace")
        check("browse: console eval 'JS toggle 2 off'" in got, "the console evaluates an expression in the page", got[-200:])
    kill_all()

    # fetch() of JSON, rendered into the page.
    s.warp(4, 4)
    launch(f"{base}/js/fetch.html")
    ok, got = read_title("JS fetch GET x=42 y=wiffer", 60)
    check(ok, "js/fetch.html: fetch('/json') resolved and rendered", got[-300:])
    req = srv.last("/json?x=42")
    check(req is not None and req["headers"].get("accept") == "application/json" and req["headers"].get("origin") is None,
          "js/fetch.html: the request the server saw (author Accept header, same-origin: no Origin)", str(req and req["headers"]))
    time.sleep(0.8)
    px = pixel_in_page("JS fetch GET x=42 y=wiffer", 150, 60, "20C040")
    check(px == bytes.fromhex("20C040"), "js/fetch.html: the fetched result is painted", px.hex() if px else "no window")
    kill_all()

    # Cross-origin: o.t is the same server under another origin.
    launch(f"{base}/js/cors.html", "-r o.t:10.0.2.2")
    ok, got = read_title("JS cors blocked-TypeError allowed-2 xhr-error", 60)
    check(ok, "js/cors.html: a cross-origin fetch without CORS fails, one with ACAO works, XHR errors", got[-400:])
    check("browse: console error Access to fetch at" in got, "js/cors.html: the CORS block is logged", got[-400:])
    req = srv.last("/json?x=1")
    check(req is not None and req["headers"].get("origin", "").startswith("http://10.0.2.2:") and "cookie" not in req["headers"],
          "js/cors.html: Origin sent, no cookies cross-origin", str(req and req["headers"]))
    kill_all()

    # Timers and microtasks in order.
    launch(f"{base}/js/timers.html")
    got = s.read_until(b"browse: title 'JS timers sync", 60).decode(errors="replace") + s.read_until(b"\n", 5).decode(errors="replace")
    m = re.search(r"title 'JS timers ([a-z0-9,]+)'", got)
    order = m.group(1).split(",") if m else []
    check(order[:5] == ["sync", "m1", "q1", "t0", "m2"] and "raf" in order and order.index("t10") < order.index("t50") == len(order) - 1,
          "js/timers.html: microtasks, then timers by delay, rAF", got[-300:])
    kill_all()

    # while (true) {}: the budget stops it; Escape chooses "Stop script".
    launch(f"{base}/js/loop.html")
    got = s.read_until(b"browse: js budget exceeded", 90).decode(errors="replace") + s.read_until(b"\n", 5).decode(errors="replace")
    check(f"browse: js budget exceeded {base}/js/loop.html" in got and "console log about to loop forever" in got,
          "js/loop.html: the endless loop runs past its budget", got[-300:])
    got += s.read_until(b"script not responding", 10).decode(errors="replace")
    time.sleep(0.5)
    s.sendkeys(["esc"])
    more = s.read_until(f"browse: done {base}/js/loop.html".encode(), 60).decode(errors="replace")
    check("browse: script stopped" in more and f"browse: done {base}/js/loop.html" in more and "JS loop survived" not in more,
          "js/loop.html: Stop terminates the script, the page finishes loading", more[-300:])
    check(len(browsers()) == 1, "js/loop.html: the browser is still running")
    time.sleep(0.8)
    px = pixel_in_page("JS loop", 10, 10, "6040A0")
    check(px == bytes.fromhex("6040A0"), "js/loop.html: the page is painted after the stop", px.hex() if px else "no window")
    kill_all()

    # jQuery 3.7.1 (a 285 KB bundle): load time under TCG.
    got, found = load(f"{base}/js/jquery.html", t=180.0)
    if found and "title 'JS jquery 3.7.1 10'" not in got:
        got += read_title("JS jquery 3.7.1 10", 30)[1]
    check(found and "title 'JS jquery 3.7.1 10'" in got, "js/jquery.html: jQuery runs and builds the list", got[-400:])
    ms = line_ms(got, r"browse: script \S+/js/jquery.js (\d+) ms")
    print(f"harness: jQuery 3.7.1 script time (TCG): {ms} ms")
    kill_all()
    web_js9j_checks(s, timeout, check, find, browsers, kill_all, launch, load, pixel_in_page, origin, read_title, srv, base)


def url_keys(text: str):
    """`sendkey` names for a URL typed into the address bar."""
    names = {":": "shift-semicolon", ".": "dot", "/": "slash", "-": "minus", "?": "shift-slash", "=": "equal", "_": "shift-minus"}
    return [names.get(c, c) for c in text]


def web_js9j_checks(s, timeout, check, find, browsers, kill_all, launch, load, pixel_in_page, origin, read_title, srv, base):
    """Phase 9J: more tests/web/js/ pages (a menu, a cookie banner, form
    validation, pushState and Alt-Left, innerHTML scripts, a Lit component,
    declarative shadow DOM with custom elements) and hostile scripts (a heap
    bomb, deep recursion, a catastrophic regex, a 100 MB string, a million
    nodes). After each hostile page the browser must still be running and
    must load a fresh page typed into its address bar."""
    # Shell commands (warp, windows, ps) read the serial port up to their
    # prompt, so a "browse: title" line can arrive inside one of them: titles
    # are looked for in the whole session log since the last action.
    mark = [len(s.log)]

    def act():
        mark[0] = len(s.log)

    def title_seen(t, wait=30):
        needle = f"browse: title '{t}'".encode()
        deadline = time.time() + wait
        while needle not in s.log[mark[0]:] and time.time() < deadline:
            s.read_until(needle, min(2.0, max(0.1, deadline - time.time())))
        return needle in s.log[mark[0]:], s.log[mark[0]:].decode(errors="replace")

    def keys(k):
        act()
        s.sendkeys(k)

    def go(url, flags=""):
        act()
        launch(url, flags)

    def click_page(title, x, y):
        o = origin(title)
        if o is None:
            return False
        act()
        s.click(o[0] + x, o[1] + y)
        s.warp(4, 4)  # the pointer sprite would cover the pixels
        return True

    # A dropdown menu: opened by a click, an item handled by script (the
    # link is not followed), dismissed by a click elsewhere.
    act()
    got, found = load(f"{base}/js/menu.html")
    check(found, "js/menu.html loads", got[-300:])
    time.sleep(0.8)
    px = pixel_in_page("JS menu", 50, 45, "FFFFFF")
    check(px == b"\xff\xff\xff", "js/menu.html: the menu starts closed", px.hex() if px else "no window")
    click_page("JS menu", 50, 15)
    ok, got = title_seen("JS menu open")
    px = pixel_in_page("JS menu open", 120, 45, "E0A000")
    check(ok and px == bytes.fromhex("E0A000"), "js/menu.html: a click opens the menu (painted)", (px.hex() if px else "no window") + got[-200:])
    click_page("JS menu open", 30, 45)
    ok, got = title_seen("JS menu picked One")
    check(ok and "fragment #one" not in got and "navigate" not in got, "js/menu.html: an item click is handled, the link not followed", got[-300:])
    px = pixel_in_page("JS menu picked One", 120, 45, "FFFFFF")
    check(px == b"\xff\xff\xff", "js/menu.html: the menu closes after the pick", px.hex() if px else "no window")
    click_page("JS menu picked One", 50, 15)
    title_seen("JS menu open")
    click_page("JS menu open", 300, 200)
    ok, got = title_seen("JS menu dismissed")
    check(ok, "js/menu.html: a click elsewhere dismisses the menu", got[-200:])
    kill_all()

    # A cookie consent banner: Accept sets document.cookie, removes the
    # banner, the server sees the cookie, and the next page has no banner.
    act()
    got, found = load(f"{base}/js/cookie.html")
    if found and "title 'JS cookie banner shown'" not in got:
        got += title_seen("JS cookie banner shown", 10)[1]
    check("title 'JS cookie banner shown'" in got, "js/cookie.html: the banner is shown", got[-300:])
    time.sleep(0.8)
    px = pixel_in_page("JS cookie banner shown", 100, 130, "203080")
    check(px == bytes.fromhex("203080"), "js/cookie.html: the banner is painted", px.hex() if px else "no window")
    click_page("JS cookie banner shown", 330, 130)
    ok, got = title_seen("JS cookie accepted consent=yes")
    check(ok, "js/cookie.html: Accept sets the cookie; the next fetch sends it", got[-300:])
    req = srv.last("/json?after=consent")
    check(req is not None and "consent=yes" in req["headers"].get("cookie", ""), "js/cookie.html: the server saw Cookie: consent=yes",
          str(req and req["headers"]))
    ok, got = title_seen("JS cookie no banner (consent=yes)")
    check(ok, "js/cookie.html: after a navigation the banner stays away", got[-300:])
    time.sleep(0.8)
    px = pixel_in_page("JS cookie no banner (consent=yes)", 100, 130, "FFFFFF")
    check(px == b"\xff\xff\xff", "js/cookie.html: no banner painted", px.hex() if px else "no window")
    kill_all()

    # Form validation in the submit event: cancelled while invalid, then sent.
    act()
    got, found = load(f"{base}/js/formval.html")
    check(found, "js/formval.html loads", got[-300:])
    time.sleep(0.8)
    before = srv.count("/echo?code=")
    if click_page("JS form start", 40, 30):
        time.sleep(0.3)
        keys(["a", "b", "ret"])
        ok, got = title_seen("JS form invalid 1 ab")
        time.sleep(0.5)
        check(ok and srv.count("/echo?code=") == before and "submit GET" not in got,
              "js/formval.html: an invalid value: preventDefault, nothing submitted", got[-300:])
        px = pixel_in_page("JS form invalid 1 ab", 60, 75, "E02020")
        check(px == bytes.fromhex("E02020"), "js/formval.html: the error is painted", px.hex() if px else "no window")
        keys(["minus", "c", "d", "ret"])
        got = s.read_until(b"browse: title 'Echo GET", 60).decode(errors="replace") + s.read_until(b"\n", 5).decode(errors="replace")
        check("title 'JS form valid ab-cd'" in got and "code=ab-cd" in got, "js/formval.html: a valid value is submitted", got[-300:])
        req = srv.last("/echo?code=")
        check(req is not None and req["path"] == "/echo?code=ab-cd", "js/formval.html: the query the server saw", str(req and req["path"]))
    kill_all()

    # history.pushState, then Alt-Left: popstate, no reload.
    act()
    got, found = load(f"{base}/js/history.html")
    check(found, "js/history.html loads", got[-300:])
    time.sleep(0.8)
    click_page("JS history start", 100, 40)
    title_seen("JS history push 1 ?page=1")
    click_page("JS history push 1 ?page=1", 100, 40)
    ok, got = title_seen("JS history push 2 ?page=2")
    check(ok, "js/history.html: two clicks push two entries", got[-300:])
    px = pixel_in_page("JS history push 2 ?page=2", 100, 40, "2080A0")
    check(px == bytes.fromhex("2080A0"), "js/history.html: state 2 is painted", px.hex() if px else "no window")
    keys(["alt-left"])
    ok, got = title_seen("JS history pop 1 ?page=1")
    check(ok and f"browse: popstate {base}/js/history.html?page=1" in got, "js/history.html: Alt-Left fires popstate with state 1", got[-300:])
    px = pixel_in_page("JS history pop 1 ?page=1", 100, 40, "A02080")
    check(px == bytes.fromhex("A02080"), "js/history.html: state 1 is painted", px.hex() if px else "no window")
    keys(["alt-left"])
    ok, got = title_seen("JS history pop 0 -")
    check(ok and srv.count("/js/history.html?page") == 0, "js/history.html: back to the first entry, the page never reloaded", got[-300:])
    keys(["alt-right"])
    ok, got = title_seen("JS history pop 1 ?page=1")
    check(ok, "js/history.html: Alt-Right goes forward again", got[-300:])
    kill_all()

    # innerHTML / insertAdjacentHTML scripts never run; createElement ones do.
    go(f"{base}/js/inner.html")
    ok, got = title_seen("JS inner notrun created inserted 2", 60)
    check(ok and "JS inner BAD" not in got, "js/inner.html: innerHTML scripts do not run, a created script does", got[-300:])
    time.sleep(0.5)
    px = pixel_in_page("JS inner notrun created inserted 2", 100, 20, "40A040")
    check(px == bytes.fromhex("40A040"), "js/inner.html: the inserted markup is painted", px.hex() if px else "no window")
    kill_all()

    # A Lit component (lit-core 3.2.1 as an ES module): renders its shadow
    # tree with adopted styles and re-renders on a click.
    go(f"{base}/js/lit.html")
    ok, got = title_seen("JS lit 0 Count: 0", 120)
    check(ok and "js error" not in got, "js/lit.html: the LitElement renders", got[-400:])
    ms = re.search(r"browse: script \S+/js/lit.html\S* (\d+) ms", got)
    print(f"harness: Lit page module script time (TCG): {ms.group(1) if ms else None} ms")
    time.sleep(0.8)
    px = pixel_in_page("JS lit 0 Count: 0", 100, 40, "2080C0")
    check(px == bytes.fromhex("2080C0"), "js/lit.html: the shadow tree is painted with its adopted style", px.hex() if px else "no window")
    click_page("JS lit 0 Count: 0", 100, 40)
    ok, got = title_seen("JS lit 1 Count: 1")
    check(ok, "js/lit.html: a click re-renders the component", got[-300:])
    px = pixel_in_page("JS lit 1 Count: 1", 100, 40, "C08020")
    check(px == bytes.fromhex("C08020"), "js/lit.html: the re-render is painted", px.hex() if px else "no window")
    kill_all()

    # Declarative shadow DOM plus custom elements; and the same page with
    # scripts off still renders the server-rendered card.
    go(f"{base}/js/ce.html")
    ok, got = title_seen("JS ce dsd true 1 true", 60)
    check(ok, "js/ce.html: the element upgrades over its declarative shadow root", got[-300:])
    time.sleep(0.8)
    px = pixel_in_page("JS ce dsd true 1 true", 100, 30, "30A050")
    check(px == bytes.fromhex("30A050"), "js/ce.html: :host([ready]) restyles the shadow tree", px.hex() if px else "no window")
    px = pixel_in_page("JS ce dsd true 1 true", 60, 80, "C03060")
    check(px == bytes.fromhex("C03060"), "js/ce.html: the script-built shadow tree is painted", px.hex() if px else "no window")
    kill_all()
    act()
    got, found = load(f"{base}/js/ce.html", "--nojs")
    time.sleep(0.8)
    px = pixel_in_page("JS ce start", 100, 30, "3060C0")
    check(found and px == bytes.fromhex("3060C0"), "js/ce.html --nojs: the declarative shadow tree renders", px.hex() if px else "no window")
    px = pixel_in_page("JS ce start", 60, 80, "FFFFFF")
    check(px == b"\xff\xff\xff", "js/ce.html --nojs: the undefined element stays hidden", px.hex() if px else "no window")
    kill_all()

    # TodoMVC (tests/web/todomvc, vanilla JS): add two items with Enter (the
    # field keeps the focus), complete one, filter by URL hash.
    act()
    got, found = load(f"{base}/todomvc/index.html")
    if found and "title 'TodoMVC 0 0 all'" not in got:
        got += title_seen("TodoMVC 0 0 all", 10)[1]
    check("title 'TodoMVC 0 0 all'" in got, "todomvc: the app starts empty", got[-300:])
    time.sleep(0.8)
    if click_page("TodoMVC 0 0 all", 406, 99):
        time.sleep(0.3)
        keys(["m", "i", "l", "k", "ret"])
        title_seen("TodoMVC 1 1 all")
        keys(["e", "g", "g", "s", "ret"])
        ok, got = title_seen("TodoMVC 2 2 all")
        check(ok, "todomvc: two items added with Enter", got[-300:])
        time.sleep(0.8)
        click_page("TodoMVC 2 2 all", 238, 164)
        ok, got = title_seen("TodoMVC 2 1 all")
        check(ok, "todomvc: an item completed by its checkbox", got[-300:])
    kill_all()

    # Hostile scripts. Each must cost the page at most its script, never
    # the browser: the next script still runs (where the engine can go on),
    # the page is painted, and the browser loads a page typed into its
    # address bar afterwards.
    def hostile_js(name, want, t=240.0):
        url = f"{base}/js/h-{name}.html"
        t0 = time.time()
        launch(url)
        pat = re.compile((f"browse: done {url}").encode())
        got = b""
        stopped = False
        deadline = time.time() + t
        while time.time() < deadline and not pat.search(got):
            got += s.read_until(b"\n", 5)
            if not stopped and b"script not responding" in got:
                stopped = True
                time.sleep(0.3)
                s.sendkeys(["esc"])
        if pat.search(got):
            got += s.read_until(b"\n", 5)
        text = got.decode(errors="replace")
        secs = time.time() - t0
        print(f"harness: hostile {name}: {secs:.1f} s" + (" (stopped from the hang bar)" if stopped else ""))
        check(bool(pat.search(got)), f"hostile js {name}: the page finishes loading", text[-400:])
        for w in want:
            check(re.search(w, text) is not None, f"hostile js {name}: {w}", text[-400:])
        n = len(browsers())
        check(n == 1, f"hostile js {name}: the browser is still running", f"{n} browsers")
        title = f"JS hostile {name} survived" if f"title 'JS hostile {name} survived'" in text else f"JS hostile {name}"
        time.sleep(0.8)
        px = pixel_in_page(title, 100, 40, "6040A0", t=20.0)
        check(px == bytes.fromhex("6040A0"), f"hostile js {name}: the page is painted", px.hex() if px else "no window")
        # A fresh navigation in the same browser.
        s.sendkeys(["ctrl-l"])
        time.sleep(0.3)
        s.sendkeys(url_keys(f"{base}/js/toggle.html") + ["ret"])
        more = s.read_until(f"browse: done {base}/js/toggle.html".encode(), 120).decode(errors="replace")
        time.sleep(0.8)
        px = pixel_in_page("JS toggle", 100, 40, "2040C0", t=20.0)
        check(f"browse: done {base}/js/toggle.html" in more and px == bytes.fromhex("2040C0"),
              f"hostile js {name}: the browser then loads and paints a new page", (px.hex() if px else "no window") + more[-300:])
        kill_all()
        return text

    # (Under TCG the heap cap or the 5 s budget may come first: both cost the page only.)
    hostile_js("bomb", [r"js error \S+: out of memory \(heap limit\)|browse: script stopped"])
    hostile_js("recurse", [r"console log caught RangeError", r"js error \S+: RangeError", r"console log next script ran"])
    hostile_js("regex", [r"console log regex start", r"js error \S+: terminated \(regular expression step limit\)", r"console log next script ran"])
    hostile_js("string", [r"console log string length 104857600", r"console log caught RangeError", r"console log next script ran"])
    hostile_js("nodes", [r"js error \S+: terminated \(more than \d+ document nodes\)|browse: script stopped"])
    m = re.search(r"(\d+) used \((\d+) MiB\)", s.command("mem", timeout))
    if m:
        print(f"harness: memory in use after the hostile scripts: {m.group(2)} MiB")


# ---- VK2: a minimal VNC (RFB 3.8) client -------------------------------------
# QEMU's monitor can't resize a display, but its VNC server forwards a
# client's SetDesktopSize (ExtendedDesktopSize) to the device as a new
# preferred mode (virtio-gpu raises a display-change event). It can also
# read the screen when screendump can't: with a GL scanout (--venus,
# egl-headless) QEMU's screendump says "no surface", but egl-headless reads
# the scanout back for VNC.

class VNC:
    def __init__(self, path: str, timeout=10.0):
        deadline = time.time() + timeout
        while True:
            try:
                self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
                self.sock.settimeout(timeout)
                self.sock.connect(path)
                break
            except OSError:
                self.sock.close()
                if time.time() > deadline:
                    raise
                time.sleep(0.1)
        version = self._recv(12)
        assert version.startswith(b"RFB "), version
        self.sock.sendall(b"RFB 003.008\n")
        n = self._recv(1)[0]
        types = self._recv(n)
        assert 1 in types, f"VNC security types {list(types)} (want None)"
        self.sock.sendall(b"\x01")
        assert struct.unpack(">I", self._recv(4))[0] == 0, "VNC security handshake failed"
        self.sock.sendall(b"\x01")  # ClientInit: shared
        self.w, self.h = struct.unpack(">HH", self._recv(4))
        self._recv(16)  # the server's pixel format: we set our own
        self._recv(struct.unpack(">I", self._recv(4))[0])  # name
        # 32 bpp, depth 24, little-endian, true colour, R at 16, G at 8, B at 0.
        self.sock.sendall(struct.pack(">B3xBBBBHHHBBB3x", 0, 32, 24, 0, 1, 255, 255, 255, 16, 8, 0))
        # Raw, DesktopSize (-223), ExtendedDesktopSize (-308).
        self.sock.sendall(struct.pack(">BxHiii", 2, 3, 0, -223, -308))

    def _recv(self, n: int) -> bytes:
        buf = b""
        while len(buf) < n:
            chunk = self.sock.recv(n - len(buf))
            if not chunk:
                raise EOFError("VNC connection closed")
            buf += chunk
        return buf

    def set_desktop_size(self, w: int, h: int):
        """SetDesktopSize: one screen of w x h."""
        self.sock.sendall(struct.pack(">BxHHBx", 251, w, h, 1) + struct.pack(">IHHHHI", 0, 0, 0, w, h, 0))

    def frame(self, timeout=10.0):
        """A full framebuffer update: (w, h, RGB bytes like read_ppm's).
        Size changes announced on the way are applied first."""
        self.sock.sendall(struct.pack(">BBHHHH", 3, 0, 0, 0, self.w, self.h))
        deadline = time.time() + timeout
        pix = None
        while time.time() < deadline:
            kind = self._recv(1)[0]
            if kind == 0:  # FramebufferUpdate
                self._recv(1)
                (n,) = struct.unpack(">H", self._recv(2))
                for _ in range(n):
                    x, y, w, h, enc = struct.unpack(">HHHHi", self._recv(12))
                    if enc == 0:
                        data = self._recv(w * h * 4)
                        if pix is None or len(pix) != self.w * self.h * 3:
                            pix = bytearray(self.w * self.h * 3)
                        for row in range(h):
                            src = data[row * w * 4:(row + 1) * w * 4]
                            o = ((y + row) * self.w + x) * 3
                            rgb = bytearray(w * 3)
                            rgb[0::3], rgb[1::3], rgb[2::3] = src[2::4], src[1::4], src[0::4]
                            pix[o:o + w * 3] = rgb
                    elif enc == -223:  # DesktopSize
                        self.w, self.h, pix = w, h, None
                    elif enc == -308:  # ExtendedDesktopSize: screens follow
                        screens = self._recv(4)[0]
                        self._recv(16 * screens)
                        self.w, self.h, pix = w, h, None
                    else:
                        raise ValueError(f"VNC: unexpected encoding {enc}")
                if pix is not None and len(pix) == self.w * self.h * 3:
                    return self.w, self.h, bytes(pix)
                # The size changed: ask again at the new size.
                self.sock.sendall(struct.pack(">BBHHHH", 3, 0, 0, 0, self.w, self.h))
            elif kind == 1:  # SetColourMapEntries
                self._recv(3)
                (n,) = struct.unpack(">H", self._recv(2))
                self._recv(6 * n)
            elif kind == 2:  # Bell
                pass
            elif kind == 3:  # ServerCutText
                self._recv(3)
                self._recv(struct.unpack(">I", self._recv(4))[0])
            else:
                raise ValueError(f"VNC: unexpected message {kind}")
        raise TimeoutError("VNC: no full frame")

    def close(self):
        self.sock.close()


def vnc_args(path: str):
    return ["-vnc", f"unix:{path}"]


# ---- VK: virtio-gpu sections ---------------------------------------------------
# Each section boots its own machine and runs a list of steps; a step is a
# function (session, timeout, check). Later VK phases append steps.

def run_section(name: str, session_args: dict, steps, timeout: float, boot=True) -> int:
    """Boot a Session(**session_args) with a VNC socket (s.vnc_path), wait
    for the prompt (unless boot=False: the first step does), run `steps`.
    Returns the failure count. A boot without a prompt is one FAIL."""
    failures = 0
    def check(ok, label, detail=""):
        nonlocal failures
        failures += not ok
        print(f"{'PASS' if ok else 'FAIL'}: {name}: {label}" + ("" if ok else f"\n  {detail}"))
        return ok
    vncdir = tempfile.mkdtemp(prefix="wiffer-vnc-")
    vnc_path = os.path.join(vncdir, "vnc.sock")
    args = dict(session_args)
    args["extra_args"] = list(args.get("extra_args", ())) + vnc_args(vnc_path)
    s = Session(**args)
    s.vnc_path = vnc_path
    try:
        if boot:
            got = s.read_prompt(boot_timeout(timeout))
            if not check(PROMPT_RE.search(got) is not None, "boots to a prompt", got.decode(errors="replace")[-2000:]):
                return failures
        for step in steps:
            step(s, timeout, check)
    except SkipSection as e:
        print(f"SKIP {name}: no host support ({e})")
    finally:
        s.close()
        if os.path.exists(vnc_path):
            os.unlink(vnc_path)
        os.rmdir(vncdir)
    return failures

def gpu_lspci(s, timeout, check):
    got = s.command("lspci", timeout)
    check("1af4:1050 03.00 display" in got, "lspci shows the virtio-gpu (1af4:1050, VGA class)", repr(got))

def gpu_scanout_screen(s, timeout, check):
    """VK2b: the console is on the virtio-gpu scanout (`gpu0: desktop on
    virtio-gpu scanout`), and the screen shows exactly what serial got,
    pixel for pixel (QEMU shows the scanout, not the VGA side, once the
    guest has set one). The VNC view is the same picture."""
    log = s.log.decode(errors="replace")
    m = re.search(r"gpu0: desktop on virtio-gpu scanout 0 resource \d+ (\d+)x(\d+)", log)
    if not check(m is not None and "gpu0: hardware cursor ready on resource" in log,
                 "boot moves the console to a scanout, hardware cursor ready",
                 "\n".join(l for l in log.splitlines() if "gpu0" in l)):
        return
    dump = os.path.join(ROOT, "build", "gpu.ppm")
    p = s.pointer()  # the composited sprite covers a few cells there
    if p:
        s.cursor = p[:2]
    for cmd in ["clear", "echo scanout check"]:
        s.send(cmd)
        s.read_prompt(timeout)
    bad = check_screen(s, dump)
    check(bad is None, f"screen matches serial on the scanout, see {dump}",
          f"first mismatch at row {bad[0]} col {bad[1]} (want {bad[2]!r})" if bad else "")
    w, h, pix = read_ppm(dump)
    check((w, h) == (int(m.group(1)), int(m.group(2))) and pixel(w, pix, 4, 4) == STATUS_BG,
          f"screendump is the scanout's size ({w}x{h}), status bar drawn")
    try:
        v = VNC(s.vnc_path)
        vw, vh, vpix = v.frame()
        v.close()
    except (OSError, EOFError, ValueError, AssertionError) as e:
        check(False, "VNC view", repr(e))
        return
    # Below the status bar (its clock may tick in between).
    below = 16 * w * 3
    check((vw, vh) == (w, h) and vpix[below:] == pix[below:], "the VNC view is the same picture")

def gpu_command(s, timeout, check):
    """VK1/VK2: `gpu` shows the device at DRIVER_OK on the 1.x transport,
    the scanout in use without errors, and the composited pointer with the
    hardware cursor ready."""
    got = s.command("gpu", timeout)
    for line in got.replace("\r", "").splitlines()[1:-1]:
        print(f"harness: {line}")
    check("DRIVER_OK" in got and "negotiated: " in got and "VERSION_1" in got.split("negotiated: ", 1)[-1]
          and "scanouts 1, capsets " in got, "DRIVER_OK, VERSION_1 negotiated, scanouts 1", repr(got))
    check(re.search(r"scanout: virtio-gpu scanout 0 .* 0 errors", got) is not None
          and re.search(r"control: \d+ slots, (\d+) submitted, \1 completed, 0 errors, 0 timeouts, 0 strays", got)
          and "cursor: software (composited); hardware cursor ready" in got,
          "scanout and control queue error-free, composited pointer, hardware cursor ready", repr(got))

def gpu_selftest(s, timeout, check):
    """The in-kernel selftest on this machine (it has a virtio-gpu, so the
    VK1/VK2 gpu tests run; no disk, so the disk ones are skipped). Last step:
    QEMU exits."""
    s.send("selftest")
    status, rest = wait_exit(s, max(timeout, 300.0))
    text = rest.decode(errors="replace")
    bad = [l for l in text.splitlines() if "FAIL" in l]
    check(status == 1 and "VK1: virtio-gpu reached DRIVER_OK" in text and "VK2: the desktop runs on a virtio-gpu scanout" in text,
          "selftest passes (with the VK1/VK2 gpu tests)", f"exit {status}, {bad[:10]}\n" + text[-3000:])

def gpu_resize(s, timeout, check):
    """VK2b: a display change from the host (a VNC client's SetDesktopSize:
    QEMU's monitor has no command for it) resizes the screen: the guest
    sees the event, re-reads the display info and moves to a new resource
    of that size; the VNC view, `gpu`, and (on the desktop) the taskbar and
    windows follow. Ends back at the boot size (the selftest compares the
    compositor with the boot framebuffer)."""
    m = re.search(rb"gpu0: desktop on virtio-gpu scanout 0 resource \d+ (\d+)x(\d+)", s.log)
    if not check(m is not None, "the boot size is known"):
        return
    sizes = [(1280, 720), (800, 600), (int(m.group(1)), int(m.group(2)))]
    try:
        v = VNC(s.vnc_path)
    except (OSError, EOFError, AssertionError) as e:
        check(False, "VNC connects", repr(e))
        return
    try:
        for w, h in sizes:
            v.set_desktop_size(w, h)
            got = s.read_until(f"gpu: display resized to {w}x{h}".encode(), timeout)
            if not check(f"display resized to {w}x{h}".encode() in got, f"resize to {w}x{h}: the guest follows",
                         got.decode(errors="replace")[-600:]):
                return
            s.read_prompt(1.0)
            deadline = time.time() + timeout
            while True:
                vw, vh, pix = v.frame()
                if (vw, vh) == (w, h) or time.time() > deadline:
                    break
                time.sleep(0.2)
            info = s.command("gpu", timeout)
            ok = (vw, vh) == (w, h) and f"display 0: {w}x{h}" in info \
                and re.search(rf"scanout: virtio-gpu scanout 0 resource \d+ {w}x{h} .* 0 errors", info) is not None
            check(ok, f"resize to {w}x{h}: VNC view and `gpu` agree", f"VNC {vw}x{vh}\n{info}")
            if b"desktop: on" in s.log:
                wins, buttons = s.windows()
                tb_y = h - 20 + 2  # Taskbar.height 20, buttons inset 2
                # The WM keeps every title bar reachable: 48 px of it across,
                # all of it above the taskbar.
                inside = all(y >= 0 and y < h - 20 and x + 48 <= w and x + ww >= 48
                             for x, y, ww, hh, *_ in wins.values())
                above = pixel(vw, pix, buttons[0][0] + buttons[0][2] // 2, tb_y - 1) if buttons else b""
                check(buttons and all(b[1] == tb_y for b in buttons) and above == TASKBAR_BG and inside,
                      f"resize to {w}x{h}: taskbar at the new bottom, title bars on screen",
                      f"{wins} {buttons} {above.hex()}")
            mouse = s.command("mouse", timeout)
            mm = MOUSE_RE.search(mouse)
            check(mm and int(mm.group(1)) < w and int(mm.group(2)) < h and f"screen {w}x{h}" in mouse,
                  f"resize to {w}x{h}: the pointer stays on screen", mouse)
            if s.usb_display:  # USB4 (--usb): the tablet scales to the new size with nothing more
                usb_check_tablet_position(s, timeout, check, f"USB4 after the resize to {w}x{h}")
    finally:
        v.close()

def gpu_hardware_cursor(s, timeout, check):
    """VK2c: by default the pointer is the composited sprite (QEMU's gtk/sdl
    windows hide the device cursor while they grab the mouse), so it shows
    in the screendump. `gpu cursor hardware` moves it to the device's
    cursor: the screen under the pointer is then the same wherever it is,
    while `gpu` reports the cursor following it (moves through the
    monitor's PS/2 mouse included). `gpu cursor software` brings the
    sprite back."""
    dump = os.path.join(ROOT, "build", "gpu-cursor.ppm")
    wins, _ = s.windows()
    s.screendump(dump)
    w, h, _ = read_ppm(dump)
    def free(x, y):  # bare desktop: no window, not the taskbar
        return y + 40 < h - 20 and not any(wx - 4 <= x + 30 and x - 4 <= wx + ww and wy - 4 <= y + 30 and y - 4 <= wy + wh
                                           for wx, wy, ww, wh, *_ in wins.values())
    spots = [(x, y) for y in range(8, h - 80, 40) for x in range(8, w - 40, 40) if free(x, y)]
    if len(spots) < 2 and wins:  # else the top window's blank lower right
        wx, wy, ww, wh, *_ = list(wins.values())[-1]
        spots = [(wx + ww - 120, wy + wh - 40), (wx + ww - 60, wy + wh - 40)]
    if not check(len(spots) >= 2, "two quiet spots for the pointer", str(wins)):
        return
    (x, y), (x2, y2) = spots[0], spots[-1]
    def block(pix):
        return b"".join(pix[((y + r) * w + x) * 3:((y + r) * w + x + 12) * 3] for r in range(18))
    def under_pointer():  # the block at (x, y): with the pointer away, then on it
        s.warp(x2, y2)
        time.sleep(0.3)
        s.screendump(dump)
        _, _, away = read_ppm(dump)
        s.warp(x, y)
        time.sleep(0.3)
        s.screendump(dump)
        _, _, here = read_ppm(dump)
        return block(away), block(here)
    away, sprite = under_pointer()
    got = s.command("gpu", timeout)
    check(sprite != away and "cursor: software (composited)" in got,
          f"default pointer at {x},{y}: the composited sprite, in the screendump", got)
    got = s.command("gpu cursor hardware", timeout)
    check("gpu: cursor hardware (resource " in got, "`gpu cursor hardware` switches", got)
    away, here = under_pointer()
    got = s.command("gpu", timeout)
    check(here == away and f"cursor: hardware, resource" in got and f"at {x},{y}," in got,
          f"pointer at {x},{y}: nothing composited under it, `gpu` has the cursor there", got)
    s.monitor("mouse_move 20 10")
    time.sleep(0.3)
    p = s.pointer()
    got = s.command("gpu", timeout)
    check(p and (p[0], p[1]) != (x, y) and f"at {p[0]},{p[1]}," in got, "a PS/2 move (monitor) moves the hardware cursor",
          f"{p}\n{got}")
    got = s.command("gpu cursor software", timeout)
    check("gpu: cursor software (composited)" in got, "`gpu cursor software` switches back", got)
    _, back = under_pointer()
    got = s.command("gpu", timeout)
    check(back == sprite and "cursor: software (composited); hardware cursor ready" in got,
          "the composited sprite is back under the pointer", got)

def gpu_desktop(s, timeout, check):
    """The desktop section's checks, on virtio-gpu scanout (boots itself)."""
    failures = desktop_checks(s, timeout, name="gpu desktop")
    check(failures == 0, "the desktop checks pass on the scanout", f"{failures} failed (see gpu desktop: above)")

def gpu_vkinfo_absent(s, timeout, check):
    """VK6/VK7: on a 2D-only virtio-gpu, vkinfo and vktest say there's no
    3D GPU and fail."""
    got = s.command("vkinfo", timeout)
    check("vkinfo: no 3D virtio-gpu" in got, "vkinfo without Venus: a clear message", got)
    got = s.command("vktest", timeout)
    check("vktest: no 3D virtio-gpu" in got, "vktest without Venus: a clear message", got)
    # VK10: the demos too (vkspin and vkcompute fail before opening a window).
    for prog in ("vkcompute --check", "vkcompute", "vkspin"):
        got = s.command(prog, timeout)
        name = prog.split()[0]
        check(f"{name}: no 3D virtio-gpu" in got, f"{prog} without Venus: a clear message", got)

GPU_STEPS = [gpu_lspci, gpu_scanout_screen, gpu_command, gpu_vkinfo_absent, gpu_resize, gpu_selftest]
GPU_DESKTOP_STEPS = [gpu_desktop, gpu_hardware_cursor, gpu_resize, gpu_command]

def gpu_section(timeout: float) -> int:
    """VK0c/VK2: the `gpu` sections, under run.sh --gpu (virtio-vga, stock
    QEMU): the full-screen console, then the desktop."""
    if not qemu_has_device("virtio-vga"):
        print("FAIL: gpu: this QEMU has no virtio-vga device")
        return 1
    return run_section("gpu", dict(monitor=True, extra_args=GPU_ARGS, iso=NODESKTOP_ISO), GPU_STEPS, timeout) \
        + run_section("gpu-desktop", dict(monitor=True, extra_args=GPU_ARGS, iso=NODESKTOP_ISO), GPU_DESKTOP_STEPS,
                      timeout, boot=False)

class SkipSection(Exception):
    """Raised by a step: the host can't run the rest (reported as SKIP)."""

def venus_capsets(s, timeout, check):
    """VK1: the 3D virtio-gpu reaches DRIVER_OK with VIRGL, RESOURCE_BLOB and
    CONTEXT_INIT, at least one capset and a host-visible region. No capset
    means the host has no Venus: SKIP."""
    got = s.command("gpu", timeout)
    for line in got.replace("\r", "").splitlines()[1:-1]:
        print(f"harness: {line}")
    m = re.search(r"capsets (\d+)", got)
    if m and int(m.group(1)) == 0:
        raise SkipSection("the device offers no capsets")
    neg = got.split("negotiated: ", 1)[-1].split("\n", 1)[0]
    check("DRIVER_OK" in got and all(f in neg for f in ("VIRGL", "RESOURCE_BLOB", "CONTEXT_INIT", "VERSION_1"))
          and "shared memory 1: 1024 MiB" in got, "DRIVER_OK, 3D features, capsets, 1 GiB host-visible region",
          repr(got))

def venus_scanout(s, timeout, check):
    """VK2 on the 3D device: the console is on a scanout (QEMU runs the 2D
    commands through virglrenderer, so it's a GL texture). QEMU's
    screendump refuses GL scanouts ("no surface"), so the picture is read
    through VNC (egl-headless reads it back): the status bar and the
    console text are there."""
    log = s.log.decode(errors="replace")
    m = re.search(r"gpu0: desktop on virtio-gpu scanout 0 resource \d+ (\d+)x(\d+)", log)
    check(m is not None and "gpu0: hardware cursor ready on resource" in log,
          "boot moves the console to a scanout, hardware cursor ready",
          "\n".join(l for l in log.splitlines() if "gpu0" in l))
    try:
        v = VNC(s.vnc_path)
        w, h, pix = v.frame()
        v.close()
    except (OSError, EOFError, ValueError, AssertionError) as e:
        check(False, "VNC view", repr(e))
        return
    check(m is not None and (w, h) == (int(m.group(1)), int(m.group(2))) and pixel(w, pix, 4, 4) == STATUS_BG,
          f"the VNC view is the scanout's size ({w}x{h}), status bar drawn")
    p = s.pointer()  # the composited sprite covers a few cells there
    if p:
        s.cursor = p[:2]
    for cmd in ["clear", "echo scanout check"]:
        s.send(cmd)
        s.read_prompt(timeout)
    v = VNC(s.vnc_path)
    try:
        bad = check_screen(s, "", grab=v.frame)
    finally:
        v.close()
    check(bad is None, "screen (VNC) matches serial on the GL scanout",
          f"first mismatch at row {bad[0]} col {bad[1]} (want {bad[2]!r})" if bad else "")

MEM_RE = re.compile(r"frames: \d+ total .*?, (\d+) used .*heap: (\d+) bytes in \d+ blocks, (\d+) chunk frames", re.S)

def venus_mem(s, timeout):
    """(frames used minus the heap's kept chunk frames, heap bytes) from `mem`."""
    m = MEM_RE.search(s.command("mem", timeout))
    return (int(m.group(1)) - int(m.group(3)), int(m.group(2))) if m else None

def venus_vkinfo(s, timeout, check):
    """VK6: /bin/vkinfo talks Venus to the host through the GPU fd: an
    instance version, at least one physical device with a name, a memory
    type and a graphics or compute queue family. Run twice (the first
    warms caches); after the second, frames and heap are where they were
    before it and `gpu` shows no context or blob left."""
    out = s.command("vkinfo", max(timeout, 60))
    for line in out.replace("\r", "").splitlines()[1:-1]:
        print(f"harness: {line}")
    devices = re.search(r"Physical devices: (\d+)", out)
    check(re.search(r"Instance version: 1\.\d+\.\d+", out) is not None and devices and int(devices.group(1)) >= 1
          and re.search(r"GPU 0: \S", out) is not None and re.search(r"type 0: heap \d+", out) is not None
          and re.search(r"family \d+: \d+ queue\(s\) .*(GRAPHICS|COMPUTE)", out) is not None
          and "vkinfo:" not in out,
          "vkinfo: instance version, a device, a memory type, a graphics/compute queue family", out[-3000:])
    before = venus_mem(s, timeout)
    again = s.command("vkinfo", max(timeout, 60))
    after = None
    for _ in range(20):  # gpud / the reaper may still be finishing
        after = venus_mem(s, timeout)
        if before and after and after[0] == before[0] and after[1] <= before[1] + 4096:
            break
        time.sleep(0.25)
    gpu = s.command("gpu", timeout)
    check("Physical devices:" in again and before is not None and after is not None and after[0] == before[0]
          and after[1] <= before[1] + 4096 and re.search(r"3d: 0 contexts .* 0 blobs .* 0 out", gpu) is not None,
          "after vkinfo: frames and heap at baseline, no context or blob left",
          f"before {before} after {after}\n{gpu}")

VKTEST_STEPS = ["instance", "device", "memory", "resources", "commands", "descriptors", "compute", "mandelbrot",
                "triangle", "sync"]

def venus_vktest(s, timeout, check):
    """VK7: /bin/vktest runs lib/vk on the host GPU, one check per VK7 step:
    instance, device + fenced submits, memory (blob = VkDeviceMemory id),
    buffers/images/views/samplers, copies/fills/clears read back,
    descriptors, the compute fill shader read back and verified
    (data[i] == i*3 + seed), Mandelbrot, a triangle drawn with dynamic
    rendering read back and compared with the interpolated vertex colors,
    timeline/binary semaphores and fences. Then compute, mandelbrot and
    triangle again: the same Mandelbrot checksum, and frames, heap and the
    GPU's contexts/blobs/fences back at baseline."""
    out = s.command("vktest", max(timeout, 180))
    for line in out.replace("\r", "").splitlines()[1:-1]:
        print(f"harness: {line}")
    missing = [st for st in VKTEST_STEPS if f"vktest: {st}: ok" not in out]
    check(not missing and "vktest: 10 passed, 0 failed" in out and "FAIL" not in out,
          "vktest: every VK7 step passes", f"missing: {missing}\n{out[-3000:]}")
    check("vktest: compute: ok" in out and "sentinels intact" in out,
          "compute fill shader: buffer read back correctly (Done when, part 1)")
    check("vktest: triangle: ok" in out and "corners clear" in out,
          "graphics pipeline: triangle cleared, drawn and read back (Done when, part 2)")
    # Every other host device too (WIFFER_VENUS_ICD=all: real GPUs have
    # device-local-only and uncached host-visible memory types lavapipe hides).
    m = re.search(r"vktest: device 0 of (\d+)", out)
    for i in range(1, int(m.group(1)) if m else 1):
        more = s.command(f"vktest --device {i}", max(timeout, 180))
        for line in more.replace("\r", "").splitlines()[1:-1]:
            print(f"harness: {line}")
        check("vktest: 10 passed, 0 failed" in more and "FAIL" not in more, f"vktest on host device {i}", more[-3000:])
    sums = re.findall(r"vktest: mandelbrot: ok .*checksum (0x[0-9a-f]+)", out)
    before = venus_mem(s, timeout)
    again = s.command("vktest compute mandelbrot triangle", max(timeout, 120))
    sums2 = re.findall(r"vktest: mandelbrot: ok .*checksum (0x[0-9a-f]+)", again)
    check("vktest: 3 passed, 0 failed" in again and sums and sums == sums2,
          "vktest again: passes, same Mandelbrot checksum", f"{sums} {sums2}\n{again[-2000:]}")
    after = None
    for _ in range(20):  # gpud / the reaper may still be finishing
        after = venus_mem(s, timeout)
        if before and after and after[0] == before[0] and after[1] <= before[1] + 4096:
            break
        time.sleep(0.25)
    gpu = s.command("gpu", timeout)
    check(before is not None and after is not None and after[0] == before[0] and after[1] <= before[1] + 4096
          and re.search(r"3d: 0 contexts .* 0 blobs .* 0 out", gpu) is not None,
          "after vktest: frames and heap at baseline, no context, blob or fence left",
          f"before {before} after {after}\n{gpu}")

def venus_baseline(s, timeout, before, check, label, frames=0, heap=4096):
    """frames and heap back at `before` (within `frames` and `heap` bytes:
    on the desktop the console's scrollback grows with every command), the
    GPU with no context, blob or fence left (gpud and the reaper may still
    be finishing: retried)."""
    after = None
    def ok():
        return before and after and abs(after[0] - before[0]) <= frames and after[1] <= before[1] + heap
    for _ in range(40):
        after = venus_mem(s, timeout)
        if ok():
            break
        time.sleep(0.25)
    gpu = s.command("gpu", timeout)
    check(ok() and re.search(r"3d: 0 contexts .* 0 blobs .* 0 out", gpu) is not None,
          f"{label}: frames and heap at baseline, no context, blob or fence left",
          f"before {before} after {after}\n{gpu}")

def venus_device_count(s, timeout):
    """Host Vulkan devices Venus offers (from vkinfo)."""
    m = re.search(r"Physical devices: (\d+)", s.command("vkinfo", max(timeout, 60)))
    return int(m.group(1)) if m else 1

def venus_vkcompute(s, timeout, check):
    """VK10: `vkcompute --check`: the Mandelbrot compute shader on two
    views, each run twice (identical) and compared with a CPU reference of
    the same float arithmetic (a few boundary pixels may differ: drivers
    round differently). On every host device; frames, heap and the GPU
    back at baseline after."""
    before = venus_mem(s, timeout)
    for i in range(venus_device_count(s, timeout)):
        out = s.command(f"vkcompute --check --device {i}", max(timeout, 180))
        for line in out.replace("\r", "").splitlines()[1:-1]:
            print(f"harness: {line}")
        check("vkcompute: check: passed" in out and out.count(": ok (") == 2 and "FAIL" not in out,
              f"vkcompute --check on host device {i}: GPU matches the CPU reference, runs identical", out[-2000:])
    venus_baseline(s, timeout, before, check, "after vkcompute --check")

VENUS_STEPS = [gpu_lspci, venus_capsets, venus_vkinfo, venus_vktest, venus_vkcompute, venus_scanout, gpu_command,
               gpu_resize, gpu_selftest]

# VK10 on the desktop: the demos in windows, read through VNC (screendump
# refuses the GL scanout). Content of a window: inside the 2 px border and
# the 22 px title bar (wintest's marker sits there).
VKSPIN_CLEAR = (18, 20, 31)   # vkspin's clear color (0.07, 0.08, 0.12) in UNORM8

def vnc_grab(s):
    v = VNC(s.vnc_path)
    try:
        return v.frame()
    finally:
        v.close()

def content_rect(win, inset=4):
    x, y, w, h = win[:4]
    return x + 2 + inset, y + 22 + inset, w - 4 - 2 * inset, h - 24 - 2 * inset

def region_stats(frame, rect, bg):
    """(pixels, pixels far from bg, distinct colors, bytes) of a rectangle."""
    fw, fh, pix = frame
    x0, y0, w, h = rect
    rows = []
    for y in range(max(y0, 0), min(y0 + h, fh)):
        o = (y * fw + max(x0, 0)) * 3
        rows.append(pix[o:o + (min(x0 + w, fw) - max(x0, 0)) * 3])
    data = b"".join(rows)
    n = len(data) // 3
    far = sum(1 for i in range(0, len(data), 3)
              if abs(data[i] - bg[0]) + abs(data[i + 1] - bg[1]) + abs(data[i + 2] - bg[2]) > 24)
    colors = len({data[i:i + 3] for i in range(0, len(data), 3)})
    return n, far, colors, data

def save_ppm(frame, path):
    fw, fh, pix = frame
    with open(path, "wb") as f:
        f.write(b"P6\n%d %d\n255\n" % (fw, fh) + pix)

def find_window(s, title):
    wins, _ = s.windows()
    for i, w in wins.items():
        if w[5] == title:
            return i, w
    return None, None

def wait_window(s, title, t=30.0):
    deadline = time.time() + t
    while time.time() < deadline:
        i, w = find_window(s, title)
        if w:
            return i, w
        time.sleep(0.3)
    return None, None

def pid_of(s, name, timeout):
    m = re.search(rf"^\s*(\d+)\s+\d+\s+(?:running|killing)\s+\S+\s+{name}\b", s.command("ps", timeout), re.M)
    return int(m.group(1)) if m else None

def report_fps(s, name):
    """The last "<name>: N frames, F fps" status line on serial."""
    got = re.findall(rf"{name}: (\d+) frames, (\d+) fps, (\d+)x(\d+)".encode(), s.log)
    return tuple(int(g) for g in got[-1]) if got else None

def venus_desktop_on(s, timeout, check):
    """The desktop on the 3D device (skips like `venus` without Venus)."""
    got = enter_desktop(s, timeout)
    if not check(got is not None, "desktop command", repr(got)):
        raise SkipSection("no desktop")
    gpu = s.command("gpu", timeout)
    m = re.search(r"capsets (\d+)", gpu)
    if m and int(m.group(1)) == 0:
        raise SkipSection("the device offers no capsets")
    s.venus_before = venus_mem(s, timeout)

def vkspin_frames_check(s, win, check, label, dump=None):
    """Two VNC grabs of a vkspin window: shaded (many colors, lots of
    non-background pixels, the clear color at the corners), and different
    (it spins). Returns the second grab."""
    rect = content_rect(win)
    f1 = vnc_grab(s)
    time.sleep(0.6)
    f2 = vnc_grab(s)
    if dump:
        save_ppm(f2, dump)
    n, far, colors, d1 = region_stats(f1, rect, VKSPIN_CLEAR)
    _, far2, colors2, d2 = region_stats(f2, rect, VKSPIN_CLEAR)
    fw = f2[0]
    corner = pixel(fw, f2[2], rect[0] + 1, rect[1] + 1)
    corner2 = pixel(fw, f2[2], rect[0] + rect[2] - 2, rect[1] + rect[3] - 2)
    def near(px, want):
        return all(abs(a - b) <= 2 for a, b in zip(px, want))
    check(n > 0 and 0.05 * n < far < 0.9 * n and colors > 40 and near(corner, VKSPIN_CLEAR)
          and near(corner2, VKSPIN_CLEAR),
          f"{label}: the window shows a shaded mesh on the clear color ({far} of {n} px shaded, {colors} colors)"
          + (f", see {dump}" if dump else ""),
          f"corners {corner.hex()} {corner2.hex()}")
    changed = sum(1 for i in range(0, min(len(d1), len(d2)), 3) if d1[i:i + 3] != d2[i:i + 3])
    check(d1 != d2 and changed > n // 50, f"{label}: it moves ({changed} px changed in 0.6 s)")
    return f2

def venus_vkspin(s, timeout, check):
    """VK9/VK10: vkspin in a window: a lit torus with a depth buffer, read
    back by VKWindowPresenter and shown; it spins at a steady rate next to
    vkcompute (a second Vulkan program in its own window) and the console;
    it survives a resize; vkcompute closes with its close box; vkspin is
    killed with frames in flight; frames, heap and the GPU are back at
    baseline."""
    dumpdir = os.path.join(ROOT, "build")
    s.send("vkspin --size 360x270 &")
    got = s.read_until(b"vkspin: ", max(timeout, 60))
    s.read_prompt(2.0)
    _, w = wait_window(s, "vkspin")
    if not check(w is not None, "vkspin opens a window", got.decode(errors="replace")[-1000:]):
        return
    got = s.read_until(b" fps, ", max(timeout, 60))
    check(b" fps, " in got and b"vkspin: " in s.log, "vkspin renders frames (status on serial)",
          s.log.decode(errors="replace")[-1500:])
    vkspin_frames_check(s, w, check, "vkspin", os.path.join(dumpdir, "vkspin.ppm"))

    # A second Vulkan program beside it, moved clear of it.
    s.send("vkcompute --size 320x240 &")
    s.read_until(b"vkcompute: ", max(timeout, 60))
    s.read_prompt(2.0)
    _, c = wait_window(s, "vkcompute")
    if check(c is not None, "vkcompute opens a window"):
        _, w = find_window(s, "vkspin")
        if c[0] < w[0] + w[2] and w[0] < c[0] + c[2] and c[1] < w[1] + w[3] and w[1] < c[1] + c[3]:
            s.drag((c[0] + 60, c[1] + 10), (w[0] + w[2] + 20 - c[0], w[1] - c[1]))
            s.read_until(b"wm: move", timeout)
            _, c = find_window(s, "vkcompute")
            _, w = find_window(s, "vkspin")
        rect = content_rect(c)
        f1 = vnc_grab(s)
        time.sleep(0.8)
        f2 = vnc_grab(s)
        save_ppm(f2, os.path.join(dumpdir, "vkcompute.ppm"))
        n, far, colors, d1 = region_stats(f1, rect, (0, 0, 0))
        _, _, _, d2 = region_stats(f2, rect, (0, 0, 0))
        check(n > 0 and colors > 40 and far > n // 10 and d1 != d2,
              f"vkcompute: the Mandelbrot set in its window, zooming ({colors} colors), see build/vkcompute.ppm")
        vkspin_frames_check(s, w, check, "vkspin beside vkcompute")
        # A steady rate alongside: two status reports 2 s apart.
        time.sleep(4.5)
        r = report_fps(s, "vkspin")
        rc = report_fps(s, "vkcompute")
        print(f"harness: vkspin {r}, vkcompute {rc} (frames, fps, size)")
        floor = 10 if ACCEL else 2
        check(r is not None and r[1] >= floor and rc is not None and rc[1] >= floor,
              f"both render steadily (>= {floor} fps each): vkspin {r and r[1]} fps, vkcompute {rc and rc[1]} fps")

    # Resize vkspin with its grip: the presenter follows the window.
    _, w = find_window(s, "vkspin")
    grip = (w[0] + w[2] - 3, w[1] + w[3] - 3)
    end = s.drag(grip, (90, 60))
    got = s.read_until(b"vkspin: resized to ", timeout) + s.read_until(b"\n", 2.0)
    _, r = find_window(s, "vkspin")
    m = re.search(rb"vkspin: resized to (\d+)x(\d+)", s.log)
    check(m is not None and r is not None and (int(m.group(1)), int(m.group(2))) == (r[2] - 4, r[3] - 24),
          "vkspin follows a resize (the presenter takes the window's new size)", f"{got!r} {r}")
    if r:
        time.sleep(1.0)
        vkspin_frames_check(s, r, check, "vkspin after the resize", os.path.join(dumpdir, "vkspin-resized.ppm"))

    # Close vkcompute with its close box: it exits cleanly.
    if c is not None:
        _, c = find_window(s, "vkcompute")
        if c:
            s.click(c[0] + c[2] - 12, c[1] + 12)
            got = s.read_until(b"vkcompute: done", max(timeout, 30))
            time.sleep(0.5)
            check(b"vkcompute: done" in got and find_window(s, "vkcompute")[1] is None
                  and pid_of(s, "vkcompute", timeout) is None and b"destroyed with live objects" not in s.log,
                  "vkcompute closes with its close box (no leaks)", got.decode(errors="replace")[-600:])
    # Kill vkspin mid-frame.
    pid = pid_of(s, "vkspin", timeout)
    if check(pid is not None, "vkspin still running"):
        s.command(f"kill {pid}", timeout)
        time.sleep(1.0)
        check(find_window(s, "vkspin")[1] is None and pid_of(s, "vkspin", timeout) is None,
              "kill ends vkspin and its window")
    # A window's buffer alone is ~95 frames: 8 frames of slack is the
    # console's scrollback (as in the desktop section), not a leak.
    venus_baseline(s, timeout, getattr(s, "venus_before", None), check, "after vkspin/vkcompute (exit and kill)",
                   frames=8, heap=65536)

def venus_vkspin_devices(s, timeout, check):
    """With WIFFER_VENUS_ICD=all: vkspin on every other host device (the
    real GPUs), captured through VNC."""
    n = venus_device_count(s, timeout)
    if n <= 1:
        return
    before = venus_mem(s, timeout)
    for i in range(1, n):
        s.send(f"vkspin --device {i} --size 320x240 &")
        s.read_prompt(5.0)
        _, w = wait_window(s, "vkspin")
        if not check(w is not None, f"vkspin on host device {i} opens a window"):
            continue
        time.sleep(1.5)
        vkspin_frames_check(s, w, check, f"vkspin on host device {i}", os.path.join(ROOT, "build", f"vkspin-device{i}.ppm"))
        pid = pid_of(s, "vkspin", timeout)
        if pid:
            s.command(f"kill {pid}", timeout)
        time.sleep(1.0)
    venus_baseline(s, timeout, before, check, "after vkspin on every device", frames=8, heap=65536)

def venus_launcher(s, timeout, check):
    """VK10: the taskbar's "+ Apps" menu lists the Vulkan programs; vkinfo
    chosen there (it gets --launched: no terminal) shows its report in a
    window, which its close box closes."""
    _, buttons = s.windows()
    apps = [b for b in buttons if b[4] == "+ Apps"]
    if not check(bool(apps), "launcher: the taskbar has + Apps", str(buttons)):
        return
    a = apps[0]
    s.click(a[0] + a[2] // 2, a[1] + a[3] // 2)
    rows = len(LAUNCHER_APPS)
    s.click(a[0] + 20, a[1] - 2 - (rows * 20 + 4) + 12 + 20 * LAUNCHER_APPS.index("vkinfo"))
    got = s.read_until(b"launch: vkinfo", timeout)
    _, w = wait_window(s, "vkinfo")
    shown = False
    if w:
        time.sleep(0.5)
        n, far, colors, _ = region_stats(vnc_grab(s), content_rect(w), (255, 255, 255))
        shown = n > 0 and 0 < far < n // 2 and colors >= 2   # dark text on the white field
    check(b"launch: vkinfo" in got and w is not None and shown and b"Physical devices:" in s.log,
          "launcher: vkinfo opens a window with its report", f"{got[-300:]!r} {w}")
    if w:
        s.click(w[0] + w[2] - 12, w[1] + 12)
        time.sleep(1.0)
        check(find_window(s, "vkinfo")[1] is None and pid_of(s, "vkinfo", timeout) is None,
              "launcher: vkinfo's window closes and the program exits")

def venus_usb_tablet(s, timeout, check):
    """USB7: on the GL display (virtio-vga-gl, egl-headless,gl=on) the
    tablet's absolute moves land exactly where sent, as on VGA. This is
    QEMU's console-to-device path only: no host window maps a host pointer
    here (QEMU issues #761 / #2447 are about that mapping)."""
    if s.usb_display:
        usb_check_tablet_position(s, timeout, check, "USB7 on virtio-vga-gl (GL display)")

VENUS_DESKTOP_STEPS = [venus_desktop_on, venus_usb_tablet, venus_vkspin, venus_vkspin_devices, venus_launcher]

def venus_section(timeout: float) -> int:
    """VK0c: the `venus` section, under run.sh --venus. SKIP (not FAIL) when
    the host can't run it: no virtio-vga-gl in this QEMU, or QEMU refuses
    the device line (no virglrenderer Venus, no GL display, no render node)."""
    if not qemu_has_device("virtio-vga-gl", VENUS_QEMU):
        print(f"SKIP venus: no host support ({VENUS_QEMU} has no virtio-vga-gl)")
        return 0
    if MACOS:
        # virgl_render_server dlopens libMoltenVK.dylib by bare name.
        brew_lib = "/opt/homebrew/lib" if os.path.isdir("/opt/homebrew/lib") else "/usr/local/lib"
        old = os.environ.get("DYLD_FALLBACK_LIBRARY_PATH")
        os.environ["DYLD_FALLBACK_LIBRARY_PATH"] = brew_lib + (":" + old if old else "")
    # `-S` leaves the machine stopped: still running after 10 s means QEMU
    # accepted the device line.
    try:
        probe = subprocess.run([VENUS_QEMU, "-M", "q35", "-m", "1G", *VENUS_ARGS, "-display", VENUS_DISPLAY,
                                "-S", "-monitor", "none", "-serial", "none"],
                               capture_output=True, text=True, timeout=10)
        why = (probe.stderr.strip().splitlines() or [f"qemu exited {probe.returncode}"])[-1]
        print(f"SKIP venus: no host support ({why})")
        return 0
    except subprocess.TimeoutExpired:
        pass
    # Pin the host's Vulkan driver to lavapipe (software, on every Linux
    # Venus host) for repeatable output; WIFFER_VENUS_ICD=all keeps every
    # host device, or names another ICD json. Only virglrenderer reads it.
    icd = os.environ.get("WIFFER_VENUS_ICD", "/usr/share/vulkan/icd.d/lvp_icd.json")
    if icd != "all" and os.path.exists(icd):
        os.environ["VK_DRIVER_FILES"] = icd
        print(f"venus: host Vulkan driver pinned: VK_DRIVER_FILES={icd}")
    args = dict(monitor=True, extra_args=VENUS_ARGS, display=VENUS_DISPLAY, iso=NODESKTOP_ISO, qemu=VENUS_QEMU)
    return run_section("venus", args, VENUS_STEPS, timeout) \
        + run_section("venus-desktop", args, VENUS_DESKTOP_STEPS, timeout, boot=False)


# ---- USB: xHCI sections (USB_ROADMAP.md) -------------------------------------
# By default (WIFFER_USB unset or 1): every machine has the xHCI, tablet and
# keyboard (bound to the display, see usb_args), and this section boots
# one more (the desktop) for the USB checks. Stock QEMU has qemu-xhci, so
# it never SKIPs. Later phases append steps.

def abs_event(axis: str, value: int):
    """QMP InputEvent: an absolute axis ("x"/"y"), 0..0x7FFF."""
    return {"type": "abs", "data": {"axis": axis, "value": value}}

def rel_event(axis: str, value: int):
    return {"type": "rel", "data": {"axis": axis, "value": value}}

def btn_event(button: str, down: bool):
    """button: left, middle, right, wheel-up, wheel-down, ..."""
    return {"type": "btn", "data": {"button": button, "down": down}}

def key_event(qcode: str, down: bool):
    return {"type": "key", "data": {"down": down, "key": {"type": "qcode", "data": qcode}}}

USB_INFO_RE = re.compile(r"Device (\d+)\.(\d+), Port (\S+), Speed ([\d.]+) Mb/s, Product ([^,\r\n]+)(?:, ID: (\S+))?")

def usb_info(s: Session):
    """HMP `info usb`: [(port, speed Mb/s, product, id)]."""
    return [(m[2], m[3], m[4].strip(), m[5]) for m in USB_INFO_RE.findall(s.monitor("info usb"))]

def usb_lspci(s, timeout, check):
    got = s.command("lspci", timeout)
    check("1b36:000d 0c.03 USB" in got, "lspci shows the xHCI controller (1b36:000d, class 0c.03)", repr(got))

def usb_input_routing(s, timeout, check):
    """USB0: with the USB devices bound to the display, console-less input
    (HMP mouse_move / mouse_button / sendkey) still reaches PS/2, and QMP
    input sent to the USB display is accepted (it reaches the tablet and
    usb-kbd: USB4/USB5 check what the guest does with it)."""
    devs = usb_info(s)
    check(any(d[2] == "QEMU USB Tablet" and d[3] == USB_TABLET_ID for d in devs)
          and any(d[2] == "QEMU USB Keyboard" and d[3] == USB_KBD_ID for d in devs),
          "info usb lists the tablet and the keyboard", repr(devs))
    before = s.pointer()
    s.monitor("mouse_move 20 10")
    s.monitor("mouse_button 1")
    time.sleep(0.3)
    after = s.pointer()
    s.monitor("mouse_button 0")
    check(before is not None and after is not None and after[0] == before[0] + 20 and after[1] == before[1] + 10
          and after[2] == 1, "HMP mouse_move/mouse_button still drive the PS/2 mouse", f"{before} -> {after}")
    s.sendkeys(key_names("echo ps2 keys") + ["ret"])
    got = s.read_prompt(timeout).decode(errors="replace")
    check("\r\nps2 keys\r\n" in got, "HMP sendkey still types on the PS/2 keyboard", repr(got))
    try:
        s.input_send([abs_event("x", 0x4000), abs_event("y", 0x4000)], usb=True)
        s.input_send([key_event("shift", True), key_event("shift", False)], usb=True)
        ok, why = s.p.poll() is None, ""
    except (RuntimeError, OSError) as e:
        ok, why = False, repr(e)
    check(ok, "QMP input-send-event to the USB display is accepted", why)

def usb_hotplug_plumbing(s, timeout, check):
    """USB0: QMP device_del / device_add of the tablet (for USB6): the
    DEVICE_DELETED event arrives and `info usb` follows; the guest is
    unaffected (still at a prompt)."""
    try:
        gone = s.device_del(USB_TABLET_ID, timeout)
        after_del = usb_info(s)
        s.device_add("usb-tablet", bus="xhci.0", id=USB_TABLET_ID, display=s.usb_display)
        time.sleep(0.5)
        after_add = usb_info(s)
    except (RuntimeError, OSError) as e:
        check(False, "device_del / device_add the tablet", repr(e))
        return
    check(gone and not any(d[3] == USB_TABLET_ID for d in after_del)
          and any(d[3] == USB_TABLET_ID for d in after_add),
          "device_del / device_add the tablet over QMP", f"deleted {gone}, {after_del} then {after_add}")
    got = s.command("echo still here", timeout)
    check("still here" in got, "the guest carries on after the unplug and replug", repr(got))

def usb_hotplug_ports(s, timeout, check):
    """USB1: PORTSC is read live: unplugging the tablet empties its port
    in `usb` (one connected), replugging fills it again (two)."""
    def connected():
        return len(re.findall(r"port \d+ USB\d: connected", s.command("usb", timeout)))
    try:
        gone = s.device_del(USB_TABLET_ID, timeout)
        time.sleep(0.3)
        during = connected()
        s.device_add("usb-tablet", bus="xhci.0", id=USB_TABLET_ID, display=s.usb_display)
        time.sleep(0.5)
        after = connected()
    except (RuntimeError, OSError) as e:
        check(False, "usb follows an unplug and replug", repr(e))
        return
    check(gone and during == 1 and after == 2, "usb follows an unplug and replug (PORTSC connected 1, then 2)",
          f"deleted {gone}, connected {during} then {after}")

def usb_command(s, timeout, check):
    """USB1: `usb` shows the controller (xHCI 1.x, running, no error, the
    command and event counters) with QEMU's USB 2 and USB 3 port ranges, and the
    tablet's and keyboard's ports connected and powered (as many as `info
    usb` lists); `usb log` has the bring-up. Runs before the hotplug step,
    and the port count is re-read after it."""
    got = s.command("usb", timeout)
    for line in got.replace("\r", "").splitlines()[1:-1]:
        print(f"harness: {line}")
    check(re.search(r"usb: xHCI 1\.\d\d at \S+ \(1b36:000d\)", got) is not None
          and re.search(r"slots \d+ \(enabled \d+\), ports \d+, interrupters \d+, context (32|64) bytes", got) is not None,
          "usb shows the controller: version, slots, ports, interrupters, context size", repr(got))
    check("state: running" in got and "HSE" not in got and "HCE" not in got and "halted" not in got,
          "the controller is running, with no error", repr(got))
    m = re.search(r"commands (\d+) \(completed (\d+), timeouts (\d+)\); events (\d+) \(transfer \d+, port \d+, "
                  r"controller (\d+), stray (\d+), unknown (\d+)\)", got)
    check(m is not None and int(m[1]) >= 1 and m[1] == m[2] and m[3] == "0" and int(m[4]) >= 1
          and m[5] == m[6] == m[7] == "0",
          "USB1: commands all completed, events counted, none stray or unknown", repr(m and m[0]))
    check("protocol USB 2.0: ports " in got and "protocol USB 3.0: ports " in got,
          "Supported Protocol capabilities: USB 2 and USB 3 port ranges", repr(got))
    connected = re.findall(r"port (\d+) USB(\d): connected enabled power", got)
    devs = usb_info(s)
    check(len(connected) == len(devs) == 2 and all(v == "2" for _, v in connected),
          "the tablet's and keyboard's ports are connected, enabled (reset) and powered (USB 2 ports)",
          f"usb: {connected}, info usb: {devs}")
    log = s.command("usb log", timeout)
    check("ready: running; connected ports " in log and "timeout" not in log,
          "usb log records the bring-up, no timeouts", repr(log))
    check("No-Op command: completed (Success)" in log and "rings: command 0x" in log,
          "USB1: command and event rings set up, the No-Op command completes", repr(log))

def usb_lsusb(s, timeout, check):
    """USB2: both devices enumerated and configured: `lsusb` shows QEMU's
    tablet and keyboard (vendor 0627) with their product strings, a HID
    interface each and its interrupt IN endpoint; `lsusb -x` dumps the
    descriptors; the log has no failures."""
    got = s.command("lsusb", timeout)
    for line in got.replace("\r", "").splitlines()[1:-1]:
        print(f"harness: {line}")
    devs = re.findall(r"Bus 001 Port (\d+): slot (\d+), (\S+), ID (\w{4}):(\w{4}), class [\w/]+, '([^']*)'[^\r\n]*, configured", got)
    names = sorted(d[5] for d in devs)
    check(names == ["QEMU USB Keyboard", "QEMU USB Tablet"] and all(d[3] == "0627" for d in devs),
          "USB2: lsusb shows the tablet and keyboard (vendor 0627) with product strings, configured", repr(got))
    check(len(re.findall(r"interface 0: class 03/\d\d/\d\d \(HID\), 1 endpoint\(s\), HID [\d.]+ report descriptor \d+ bytes", got)) == 2
          and len(re.findall(r"endpoint 0x81 IN interrupt, max packet \d+, interval \d+", got)) == 2,
          "USB2: each has a HID interface with its interrupt IN endpoint", repr(got))
    hexed = s.command("lsusb -x", timeout)
    check(hexed.count("device descriptor (18 bytes):") == 2 and hexed.count("HID report descriptor (") == 2,
          "USB2: lsusb -x dumps the device, configuration and report descriptors", repr(hexed[-600:]))
    log = s.command("usb log", timeout)
    check(log.count("' configured") == 2 and "unconfigured" not in log and "failed" not in log and "timeout" not in log
          and "stray" not in log, "USB2: usb log: both devices addressed and configured, no failures", repr(log))

USB_TABLET_EP_RE = re.compile(r"'QEMU USB Tablet'.*?endpoint 0x81 IN interrupt[^\r\n]*?: reports (\d+)[^\r\n]*?, "
                              r"errors (\d+), in flight (\d+)([^\r\n]*)", re.S)

def usb_mem(s, timeout):
    """(frames used, heap bytes in use) from `mem`."""
    got = s.command("mem", timeout)
    f, h = re.search(r"(\d+) used \(", got), re.search(r"heap: (\d+) bytes", got)
    return (int(f[1]), int(h[1])) if f and h else None

def usb_reports(s, timeout, check):
    """USB3: the tablet's interrupt IN endpoint has reports in flight; a
    QMP absolute move completes a report with that position; thousands of
    moves complete thousands of reports (the 255-TRB transfer ring and the
    event ring wrap many times) with no errors, no frames or heap leaked,
    and no stray or unknown events."""
    def tablet():
        m = USB_TABLET_EP_RE.search(s.command("lsusb", timeout))
        return (int(m[1]), int(m[2]), int(m[3]), m[4]) if m else None
    before = tablet()
    s.input_send([abs_event("x", 0x1234), abs_event("y", 0x2345)], usb=True)
    time.sleep(0.5)
    after = tablet()
    check(before is not None and after is not None and after[0] > before[0] and after[1] == 0
          and after[2] == before[2] > 0 and "last 00 34 12 45 23 00" in after[3],
          "USB3: a QMP move completes a tablet report (X 0x1234, Y 0x2345), reports stay queued",
          f"{before} -> {after}")
    s.command("mem", timeout)  # warm up the command's own allocations
    mem_before = usb_mem(s, timeout)
    n = 3000
    try:
        # Paced: until USB4's MSI-X the guest drains the event ring from
        # its main loop, about once per 10 ms tick, and QEMU merges moves
        # that queue up behind the 8 reports in flight.
        for i in range(n):
            s.input_send([abs_event("x", (i * 37) % 0x8000), abs_event("y", (i * 91) % 0x8000)], usb=True)
            if i % 4 == 3:
                time.sleep(0.01)
    except (RuntimeError, OSError) as e:
        check(False, "USB3: QMP report storm", repr(e))
        return
    time.sleep(1.0)
    storm = tablet()
    mem_after = usb_mem(s, timeout)
    print(f"harness: usb: {n} moves -> {storm and after and storm[0] - after[0]} tablet reports; mem {mem_before} -> {mem_after}")
    check(storm is not None and after is not None and storm[0] - after[0] >= 1000 and storm[1] == 0
          and storm[2] == after[2], f"USB3: {n} QMP moves complete thousands of reports, no errors, still queued",
          f"{after} -> {storm}")
    check(mem_before is not None and mem_after is not None and mem_after[0] == mem_before[0]
          and abs(mem_after[1] - mem_before[1]) < 16384,
          "USB3: no frames or heap leaked by the report stream (mem before and after)", f"{mem_before} -> {mem_after}")
    # USB4: unpaced. QEMU merges moves that wait behind the reports in
    # flight, so how many arrive measures how fast the guest takes them:
    # about 560 of 3000 while polled once per 10 ms tick (USB3), more
    # with MSI-X waking the main loop for each batch.
    t0 = time.time()
    for i in range(n):
        s.input_send([abs_event("x", (i * 53) % 0x8000), abs_event("y", (i * 29) % 0x8000)], usb=True)
    elapsed = time.time() - t0
    time.sleep(1.0)
    burst = tablet()
    got = burst and storm and burst[0] - storm[0]
    print(f"harness: usb: {n} unpaced moves in {elapsed:.2f} s -> {got} tablet reports")
    check(got is not None and got > 0 and burst[1] == 0 and burst[2] == storm[2],
          f"USB4: {n} unpaced QMP moves: reports keep completing, no errors ({got} reports)", f"{storm} -> {burst}")
    got = s.command("usb", timeout)
    m = re.search(r"commands (\d+) \(completed (\d+), timeouts (\d+)\); events \d+ \(transfer (\d+), port \d+, "
                  r"controller (\d+), stray (\d+), unknown (\d+)\)", got)
    check(m is not None and m[1] == m[2] and m[3] == "0" and int(m[4]) >= 1000 and m[5] == m[6] == m[7] == "0"
          and re.search(r"interrupt reports \d+, errors 0, recoveries 0", got) is not None,
          "USB3: usb: transfer events counted, no stray, unknown or controller events, no errors", repr(got))
    log = s.command("usb log", timeout)
    check(not any(w in log for w in ("stray", "unhandled", "failed", "disabled", "timeout", "recovering")),
          "USB3: usb log has no stray events, errors or recoveries", repr(log))

USB_MOUSE_RE = re.compile(r"mouse: x=(\d+) y=(\d+) buttons=(\d+) packets=\d+ \(screen (\d+)x(\d+)[^)]*\); "
                          r"last moved by ([^\r\n]+)")

def usb_mouse(s, timeout):
    """`mouse`: (x, y, buttons, screen w, screen h, last mover) or None."""
    m = USB_MOUSE_RE.search(s.command("mouse", timeout))
    return (int(m[1]), int(m[2]), int(m[3]), int(m[4]), int(m[5]), m[6].strip()) if m else None

def tablet_scale(raw: int, extent: int) -> int:
    """The kernel's scaling of a tablet axis (0..0x7FFF) to a screen extent."""
    return raw * (extent - 1) // 0x7FFF

def tablet_raw(px: int, extent: int) -> int:
    """The smallest tablet value that lands on pixel `px`."""
    return min(0x7FFF, -(-px * 0x7FFF // (extent - 1)))

def usb_tablet_move(s, x_raw: int, y_raw: int, wait=0.3):
    s.input_send([abs_event("x", x_raw), abs_event("y", y_raw)], usb=True)
    time.sleep(wait)

def usb_click(s, button="left"):
    s.input_send([btn_event(button, True)], usb=True)
    time.sleep(0.15)
    s.input_send([btn_event(button, False)], usb=True)
    time.sleep(0.15)

def usb_check_tablet_position(s, timeout, check, label):
    """Absolute moves land exactly where sent (scaled to the screen as it is
    now), corners included, and `mouse` names the tablet as the last mover."""
    m = usb_mouse(s, timeout)
    if not check(m is not None and m[3] > 1 and m[4] > 1, f"{label}: mouse shows the screen size", repr(m)):
        return None
    w, h = m[3], m[4]
    bad = []
    for xr, yr in [(0x1234, 0x2345), (0, 0), (0x7FFF, 0x7FFF), (0x4000, 0x0100), (0x0777, 0x6666)]:
        usb_tablet_move(s, xr, yr)
        got = usb_mouse(s, timeout)
        want = (tablet_scale(xr, w), tablet_scale(yr, h))
        if got is None or (got[0], got[1]) != want or "QEMU USB Tablet" not in got[5]:
            bad.append(f"({xr:#x},{yr:#x}) -> {got}, want {want}")
    check(not bad, f"{label}: QMP absolute moves put the pointer exactly where sent on {w}x{h} (scaled), "
          "last moved by the tablet", "; ".join(bad))
    return w, h

def usb_pointer(s, timeout, check):
    """USB4: the tablet drives the pointer. On the desktop: QMP absolute
    moves land exactly where sent, scaled to the screen, and again after a
    display-scale change (`scale 2`: a new logical size); a PS/2 move
    takes over (last mover) and a tablet button without movement doesn't
    pull the pointer back; a tablet click reaches a program's button and
    its wheel reaches the window, both ways. `usb` shows MSI-X."""
    got = s.command("desktop", timeout)
    if not check("desktop: on" in got, "USB4: the desktop starts", repr(got)):
        return
    log = s.command("usb log", timeout)
    check(log.count("HID absolute pointer (X 0..32767, Y 0..32767), 5 buttons, wheel, report protocol") >= 1,
          "USB4: usb log: the tablet is claimed as an absolute pointer (report protocol)", repr(log[-800:]))
    info = s.command("usb", timeout)
    msix = re.search(r"interrupts: MSI-X vector 0x52, (\d+) taken", info)
    check(msix is not None, "USB4: the xHCI interrupts through MSI-X on vector 0x52", repr(info))
    size = usb_check_tablet_position(s, timeout, check, "USB4")
    if size is None:
        return
    w, h = size

    # PS/2 takes over; a tablet button that doesn't move leaves it there.
    usb_tablet_move(s, tablet_raw(w // 2, w), tablet_raw(h // 2, h))
    s.monitor("mouse_move 7 5")
    time.sleep(0.3)
    ps2 = usb_mouse(s, timeout)
    check(ps2 is not None and (ps2[0], ps2[1]) == (w // 2 + 7, h // 2 + 5) and ps2[5] == "PS/2",
          "USB4: a PS/2 move takes over from the tablet (mouse: last moved by PS/2)", repr(ps2))
    s.input_send([btn_event("right", True)], usb=True)
    time.sleep(0.3)
    held = usb_mouse(s, timeout)
    s.input_send([btn_event("right", False)], usb=True)
    time.sleep(0.3)
    up = usb_mouse(s, timeout)
    check(held is not None and up is not None and (held[0], held[1]) == (up[0], up[1]) == (w // 2 + 7, h // 2 + 5)
          and held[2] == 2 and up[2] == 0 and held[5] == "PS/2",
          "USB4: a tablet button press and release (no movement) keep the PS/2 position", f"{held} {up}")

    # A program's button and the wheel, through the tablet.
    s.command("wintest &", timeout)
    s.read_until(b"wintest: window", timeout)
    time.sleep(0.5)
    wins, _ = s.windows()
    win = next((v for v in wins.values() if v[5] == "wintest"), None)
    if check(win is not None and win[4], "USB4: wintest opens, focused", str(wins)):
        cx, cy = win[0] + 2, win[1] + 22  # the content's top left (title bar 22, border 2)
        usb_tablet_move(s, tablet_raw(cx + 20, w), tablet_raw(cy + 20, h))
        usb_click(s)
        check(b"ev click 1" in s.read_until(b"ev click 1", timeout), "USB4: a tablet click runs the program's button")
        usb_sendkeys(s, ["a", "shift-b"])  # USB5: the usb-kbd types into the focused window
        got = s.read_until(b"ev key 66", timeout)
        check(b"ev key 97" in got and b"ev key 66" in got, "USB5: usb-kbd keys reach the focused program's window",
              repr(got[-300:]))
        usb_tablet_move(s, tablet_raw(cx + 100, w), tablet_raw(cy + 120, h))
        usb_click(s, "wheel-up")
        got = s.read_until(b"ev wheel", timeout) + s.read_until(b"\n", 2)
        up_m = re.search(rb"ev wheel (-?\d+) at (\d+) (\d+)", got)
        usb_click(s, "wheel-down")
        got = s.read_until(b"ev wheel -", timeout) + s.read_until(b"\n", 2)
        down_m = re.search(rb"ev wheel (-\d+) at", got)
        check(up_m is not None and int(up_m[1]) > 0 and (int(up_m[2]), int(up_m[3])) == (100, 120)
              and down_m is not None, "USB4: the tablet's wheel reaches the window under the pointer (up +, down -)",
              repr(got[-300:]))
        pid = re.search(r"^\s*(\d+)\s+\d+\s+running\s+\d+\s+wintest", s.command("ps", timeout), re.M)
        if pid:
            s.command(f"kill {pid[1]}", timeout)
            time.sleep(0.5)

    # A resize: display scaling halves the logical screen; the tablet
    # follows with nothing more (it scales at report time).
    got = s.command("scale 2", timeout)
    if "scale: now 2x" in got:
        size2 = usb_check_tablet_position(s, timeout, check, "USB4 at scale 2")
        check(size2 == (w // 2, h // 2), "USB4: scale 2 halves the pointer's screen", f"{size} -> {size2}")
        got = s.command("scale auto", timeout)
        check("scale: now 1x" in got, "USB4: scale auto goes back", repr(got))
        usb_check_tablet_position(s, timeout, check, "USB4 back at 1x")
    else:
        print(f"harness: usb: scale 2 not available here ({got.strip()!r}); resize step skipped")

# USB5: the same keys typed on the PS/2 keyboard (HMP sendkey) and on the
# usb-kbd (QMP key events to the USB display) must give the same
# transcript. (keys in sendkey's names, expected output fragment.)
USB_KEYBOARD_CHECKS = KEYBOARD_CHECKS + [
    # Shift with symbols, Caps Lock (toggled back), keypad operators.
    (["e", "c", "h", "o", "spc", "shift-a", "shift-minus", "shift-2", "b", "shift-slash", "ret"], "\r\nA_@b?\r\n"),
    (["e", "c", "h", "o", "spc", "caps_lock", "a", "b", "caps_lock", "c", "ret"], "\r\nABc\r\n"),
    (["e", "c", "h", "o", "spc", "kp_multiply", "kp_subtract", "kp_add", "kp_divide", "kp_enter"], "\r\n*-+/\r\n"),
    # Ctrl: Ctrl-A goes to the start of the line, Ctrl-C abandons it; Delete.
    (["c", "h", "o", "spc", "h", "m", "ctrl-a", "e", "ret"], "\r\nhm\r\n"),
    (["e", "c", "h", "o", "spc", "n", "o", "ctrl-c"], "^C"),
    (["e", "c", "h", "o", "spc", "a", "x", "b", "left", "left", "delete", "ret"], "\r\nab\r\n"),
]

def usb_sendkeys(s, keys, pause=0.03):
    """Type `keys` (sendkey names, "shift-a" style combos) on the usb-kbd:
    each modifier down, the key down and up, the modifiers up, one QMP
    event at a time and paced (the keyboard's endpoint is polled every
    8 ms; QEMU reports one change per poll)."""
    for k in keys:
        *mods, key = k.split("-")
        for m in mods:
            s.input_send([key_event(m, True)], usb=True)
            time.sleep(pause)
        s.input_send([key_event(key, True)], usb=True)
        time.sleep(pause)
        s.input_send([key_event(key, False)], usb=True)
        time.sleep(pause)
        for m in reversed(mods):
            s.input_send([key_event(m, False)], usb=True)
            time.sleep(pause)

def usb_keyboard(s, timeout, check):
    """USB5: keys typed on the usb-kbd give exactly the transcript the same
    keys give on the PS/2 keyboard (modifiers, Caps Lock, arrows, Delete,
    Tab completion, history, keypad, Ctrl-A / Ctrl-C); a held key repeats
    in software (500 ms delay, about 33/s) and stops on release."""
    log = s.command("usb log", timeout)
    check("HID keyboard, boot protocol" in log, "USB5: usb log: the keyboard is claimed (boot protocol)", repr(log[-600:]))
    def norm(t):  # colour resets fall either side of a read; uptime's numbers differ
        return re.sub(r"\d+", "#", re.sub(r"\x1b\[[0-9;]*m", "", t))
    for keys, want in USB_KEYBOARD_CHECKS:
        s.sendkeys(keys)
        ps2 = s.read_prompt(timeout).decode(errors="replace")
        usb_sendkeys(s, keys)
        usb = s.read_prompt(timeout).decode(errors="replace")
        check(want in ps2 and norm(usb) == norm(ps2), f"USB5: usb-kbd types like PS/2: {' '.join(keys)}",
              f"PS/2 {ps2!r}\n  USB  {usb!r}")
    # Caps Lock's LED: SET_REPORT(output) from the main loop.
    usb_sendkeys(s, ["caps_lock"])
    time.sleep(0.3)
    on = re.search(r"keyboard slot \d+ interface 0: [^\r\n]*LEDs 0x(\w\w)", s.command("usb", timeout))
    usb_sendkeys(s, ["caps_lock"])
    time.sleep(0.3)
    off = re.search(r"keyboard slot \d+ interface 0: [^\r\n]*LEDs 0x(\w\w)", s.command("usb", timeout))
    check(on is not None and off is not None and on[1] == "02" and off[1] == "00",
          "USB5: Caps Lock's LED is set and cleared with SET_REPORT", f"{on and on[0]} / {off and off[0]}")
    # Typematic repeat: hold x for a second.
    usb_sendkeys(s, ["e", "c", "h", "o", "spc"])
    s.input_send([key_event("x", True)], usb=True)
    time.sleep(1.0)
    s.input_send([key_event("x", False)], usb=True)
    time.sleep(0.6)  # a repeat that didn't stop would type more x's here
    usb_sendkeys(s, ["ret"])
    got = s.read_prompt(timeout).decode(errors="replace")
    m = re.search(r"\r\n(x+)\r\n", got)
    n = len(m[1]) if m else 0
    print(f"harness: usb: a 1 s hold of x typed {n} x's")
    check(m is not None and 8 <= n <= 45, "USB5: a held key repeats (500 ms delay, about 30/s)", repr(got))
    info = s.command("usb", timeout)
    check(re.search(r"keyboard slot \d+ interface 0: reports \d+, keys \d+, repeats [1-9]\d*", info) is not None
          and "repeating" not in info, "USB5: usb shows the keyboard's repeats, and no key still repeating", repr(info))

# USB6: hotplug, teardown and controller reset.
USB_COUNTS_RE = re.compile(r"devices (\d+) \(configured (\d+)\)")
USB_HOTPLUG_RE = re.compile(r"hotplug: connects (\d+), disconnects (\d+), devices freed (\d+) \((\d+) frames\); "
                            r"controller resets (\d+)")

def usb_wait_lsusb(s, timeout, present=None, absent=None, limit=8.0):
    """Poll `lsusb` until the product `present` is listed configured and
    `absent` isn't listed at all. (ok, last lsusb output)."""
    deadline = time.time() + limit
    while True:
        got = s.command("lsusb", timeout)
        ok = ((present is None or re.search(rf"'{re.escape(present)}'[^\r\n]*, configured", got) is not None)
              and (absent is None or f"'{absent}'" not in got))
        if ok or time.time() > deadline:
            return ok, got
        time.sleep(0.2)

def usb_mem_split(s, timeout):
    """(frames used, frames the heap holds, heap bytes in use) from `mem`:
    the heap keeps the chunk frames it grows into."""
    got = s.command("mem", timeout)
    f, h = re.search(r"(\d+) used \(", got), re.search(r"heap: (\d+) bytes in \d+ blocks, (\d+) chunk frames", got)
    l = re.search(r"large:\d+ \((\d+) frames\)", got)
    return (int(f[1]), int(h[2]) + int(l[1]), int(h[1])) if f and h and l else None

def usb_counts(s, timeout):
    """(devices, configured, connects, disconnects, freed, frames freed, resets) from `usb`."""
    got = s.command("usb", timeout)
    a, b = USB_COUNTS_RE.search(got), USB_HOTPLUG_RE.search(got)
    return tuple(int(x) for x in a.groups() + b.groups()) if a and b else None

def usb_replug(s, timeout, dev_id, driver, product):
    """Unplug and replug one USB device; (unplugged and gone from lsusb,
    back and configured, detail)."""
    gone = s.device_del(dev_id, timeout)
    out, got = usb_wait_lsusb(s, timeout, absent=product)
    s.device_add(driver, bus="xhci.0", id=dev_id, display=s.usb_display)
    back, got2 = usb_wait_lsusb(s, timeout, present=product)
    return gone and out, back, f"deleted {gone}, gone {out}, back {back}: {got[-300:]!r} / {got2[-300:]!r}"

def usb_hotplug_keyboard(s, timeout, check):
    """USB6: the usb-kbd unplugged (torn down: no keyboard in `usb`) and
    plugged back in (enumerated again on whatever port QEMU picks) types
    in the shell."""
    out, back, why = usb_replug(s, timeout, USB_KBD_ID, "usb-kbd", "QEMU USB Keyboard")
    check(out and back, "USB6: the keyboard unplugged and replugged is torn down and enumerated again", why)
    usb_sendkeys(s, key_names("echo replugged") + ["ret"])
    got = s.read_prompt(timeout).decode(errors="replace")
    check("\r\nreplugged\r\n" in got, "USB6: the replugged usb-kbd types", repr(got))

def usb_reset_step(s, timeout, check):
    """USB6: `usb reset` forces the controller-error path (reset, free,
    re-enumerate): both devices come back configured, the keyboard types
    and the tablet's moves land exactly."""
    got = s.command("usb reset", timeout)
    check("usb reset: done; 2 device(s) configured; state: running" in got, "USB6: usb reset re-enumerates both devices",
          repr(got))
    log = s.command("usb log", timeout)
    check("controller reset: requested (usb reset)" in log and "controller reset done: running, 2 device(s) configured" in log,
          "USB6: usb log records the reset", repr(log[-800:]))
    usb_sendkeys(s, key_names("echo after reset") + ["ret"])
    got = s.read_prompt(timeout).decode(errors="replace")
    check("\r\nafter reset\r\n" in got, "USB6: the keyboard types after the controller reset", repr(got))
    usb_check_tablet_position(s, timeout, check, "USB6 after usb reset")
    info = s.command("usb", timeout)
    check("state: running" in info and "HSE" not in info and "HCE" not in info and "halted" not in info
          and "interrupts: MSI-X vector 0x52" in info, "USB6: after the reset: running, no error, MSI-X on", repr(info))

def usb_hotplug_cycles(s, timeout, check):
    """USB6: ten unplug/replug cycles of the tablet. Unplugged, the pointer
    falls back to PS/2 (an HMP move moves it and `mouse` says PS/2 moved
    it last); replugged, a tablet move lands exactly where sent. Frames
    are where they started, the heap within a little (the bounded log), the
    `usb` device count the same. Then an unplug in the middle of the
    replug's enumeration leaves things clean too."""
    m = usb_mouse(s, timeout)
    if not check(m is not None, "USB6: mouse shows the screen", repr(m)):
        return
    w, h = m[3], m[4]
    cx, cy = w // 2, h // 2
    def cycle():
        usb_tablet_move(s, tablet_raw(cx, w), tablet_raw(cy, h))
        gone = s.device_del(USB_TABLET_ID, timeout)
        out, got = usb_wait_lsusb(s, timeout, absent="QEMU USB Tablet")
        s.monitor("mouse_move 5 3")
        time.sleep(0.3)
        ps2 = usb_mouse(s, timeout)
        fell_back = ps2 is not None and (ps2[0], ps2[1]) == (cx + 5, cy + 3) and ps2[5] == "PS/2"
        s.device_add("usb-tablet", bus="xhci.0", id=USB_TABLET_ID, display=s.usb_display)
        back, got2 = usb_wait_lsusb(s, timeout, present="QEMU USB Tablet")
        xr, yr = tablet_raw(cx // 2, w), tablet_raw(cy // 2, h)
        usb_tablet_move(s, xr, yr)
        tab = usb_mouse(s, timeout)
        works = tab is not None and (tab[0], tab[1]) == (cx // 2, cy // 2) and "QEMU USB Tablet" in tab[5]
        ok_out = gone and out and fell_back
        return ok_out, back and works, f"deleted {gone}, gone {out}, PS/2 {ps2}, back {back}, tablet {tab}"
    # Warm-up: the first teardown's own allocations, and the driver's log
    # (a 128-line ring) filled, so its lines are replaced, not added.
    for _ in range(12):
        cycle()
        if "older lines dropped" in s.command("usb log", timeout):
            break
    s.command("mem", timeout)
    mem0, counts0 = usb_mem_split(s, timeout), usb_counts(s, timeout)
    bad = []
    t0 = time.time()
    for i in range(10):
        out, back, why = cycle()
        if not (out and back):
            bad.append(f"cycle {i + 1}: {why}")
    elapsed = time.time() - t0
    s.command("mem", timeout)
    mem1, counts1 = usb_mem_split(s, timeout), usb_counts(s, timeout)
    print(f"harness: usb: 10 tablet unplug/replug cycles in {elapsed:.1f} s; mem (frames used, of them heap, "
          f"heap bytes) {mem0} -> {mem1}; "
          f"usb (devices, configured, connects, disconnects, freed, frames freed, resets) {counts0} -> {counts1}")
    check(not bad, "USB6: 10 tablet cycles: unplugged, the PS/2 mouse moves the pointer (last moved by PS/2); "
          "replugged, tablet moves land exactly", "; ".join(bad))
    check(mem0 is not None and mem1 is not None and mem1[0] - mem1[1] == mem0[0] - mem0[1]
          and abs(mem1[2] - mem0[2]) < 16384,
          "USB6: frames used outside the heap unchanged, heap steady over 10 unplug/replug cycles", f"{mem0} -> {mem1}")
    check(counts0 is not None and counts1 is not None and counts1[:2] == counts0[:2] == (2, 2)
          and counts1[2] - counts0[2] == 10 and counts1[3] - counts0[3] == 10 and counts1[4] - counts0[4] == 10,
          "USB6: usb: 2 devices before and after; 10 connects, disconnects and devices freed", f"{counts0} -> {counts1}")
    log = s.command("usb log", timeout)
    check(not any(w in log for w in ("stray", "unhandled", "failed", "timeout", "controller error", "recovering")),
          "USB6: usb log: no stray events, failures, timeouts or controller errors over the cycles", repr(log[-1500:]))
    # Unplugged again while the replug is being debounced or enumerated:
    # torn down, nothing hangs, and a clean replug works.
    try:
        s.device_del(USB_TABLET_ID, timeout)
        usb_wait_lsusb(s, timeout, absent="QEMU USB Tablet")
        for delay in (0.05, 0.12, 0.2):
            s.device_add("usb-tablet", bus="xhci.0", id=USB_TABLET_ID, display=s.usb_display)
            time.sleep(delay)
            s.device_del(USB_TABLET_ID, timeout)
        out, got = usb_wait_lsusb(s, timeout, absent="QEMU USB Tablet")
        s.device_add("usb-tablet", bus="xhci.0", id=USB_TABLET_ID, display=s.usb_display)
        back, got2 = usb_wait_lsusb(s, timeout, present="QEMU USB Tablet")
    except (RuntimeError, OSError) as e:
        check(False, "USB6: unplug during enumeration", repr(e))
        return
    counts = usb_counts(s, timeout)
    log = s.command("usb log", timeout).replace("\r", "")
    for line in log.splitlines()[-60:]:
        if any(w in line for w in ("gone", "unconfigured", "timeout", "failed", "freed")):
            print(f"harness: usb log: {line}")
    check(out and back and counts is not None and counts[:2] == (2, 2),
          "USB6: unplugged during the replug's debounce or enumeration (3 times): torn down, then a replug works",
          f"{out} {back} {counts} {got2[-400:]!r}")
    usb_check_tablet_position(s, timeout, check, "USB6 after the quick replugs")

USB_STEPS = [usb_lspci, usb_input_routing, usb_command, usb_lsusb, usb_reports, usb_keyboard, usb_hotplug_keyboard,
             usb_reset_step, usb_pointer, usb_hotplug_cycles, usb_hotplug_plumbing, usb_hotplug_ports]

def usb_section(timeout: float) -> int:
    return run_section("usb", dict(monitor=True, usb=True, iso=NODESKTOP_ISO), USB_STEPS, timeout) \
        + usb_storage_section(timeout) + usb_hub_section(timeout)


# ---- USB8: mass storage -----------------------------------------------------
# Its own machine (the full-screen shell) with a 64 MiB FAT32 image (made by
# tests/fat32.py, like the virtio disks) as a usb-storage device beside the
# tablet and keyboard; then a second boot on the same image.

USB_STORAGE_HELLO = b"hello from the host, over USB\n"
USB_STORAGE_BIG = bytes((i * 131 + (i >> 9)) & 0xFF for i in range(3 << 20))  # 3 MiB, multi-command reads
USB_STORAGE_PRODUCT = "QEMU USB HARDDRIVE"

def usb_storage_image():
    d = tempfile.mkdtemp(prefix="wifferusb")
    path = os.path.join(d, "usb.img")
    fat32.mkfs(path, 64 << 20, "USBDISK")
    fat32.write_file(path, "/hello.txt", USB_STORAGE_HELLO)
    fat32.write_file(path, "/big.bin", USB_STORAGE_BIG)
    return path, d

def usb_storage_wait_line(s, needle: bytes, timeout):
    """The kernel's own line for an attach or detach (printed to the console)."""
    got = s.read_until(needle, timeout)
    return needle in got

def usb_storage_attach(s, timeout, check):
    """USB8: the usb-storage device enumerates as mass storage (class
    08/06/50, bulk IN and OUT) and becomes sda, 64 MiB."""
    check(b"sda: USB mass storage at port " in s.log, "boot: the kernel reports sda (USB mass storage)",
          repr(s.log[-1500:]))
    got = s.command("lsusb", timeout)
    for line in got.replace("\r", "").splitlines()[1:-1]:
        if "HARDDRIVE" in line or "mass storage" in line or "bulk" in line:
            print(f"harness: {line}")
    check(re.search(rf"Bus 001 Port \d+: slot \d+, (super|high)-speed, ID 46f4:0001, [^\r\n]*'{USB_STORAGE_PRODUCT}'"
                    r"[^\r\n]*, configured", got) is not None
          and "interface 0: class 08/06/50 (mass storage), 2 endpoint(s)" in got
          and re.search(r"endpoint 0x81 IN bulk, max packet (512|1024)", got) is not None
          and re.search(r"endpoint 0x02 OUT bulk, max packet (512|1024)", got) is not None
          and "mass storage: sda, 131072 sectors of 512" in got,
          "USB8: lsusb shows the storage device (08/06/50, bulk IN and OUT) as sda", repr(got))
    got = s.command("disks", timeout)
    check("sda   64 MiB    131072" in got, "USB8: disks lists sda, 64 MiB", repr(got))

def usb_storage_readwrite(s, timeout, check):
    """USB8: FAT32 on the USB disk mounts read/write: the host's files read
    back (one of 3 MiB: many READ(10)s), files and directories are written,
    /bin/iotest runs on it from ring 3, fsck is clean."""
    s.command("mkdir /usb", timeout)
    got = s.command("mount sda /usb", timeout)
    check("sda: FAT32 'USBDISK' mounted at /usb" in got, "USB8: mount sda /usb", repr(got))
    got = s.command("cat /usb/hello.txt", timeout)
    check(USB_STORAGE_HELLO.decode().strip() in got, "USB8: cat a file the host wrote", repr(got))
    got = s.command("/bin/wc /usb/big.bin", timeout * 3)
    check(f" {len(USB_STORAGE_BIG)} /usb/big.bin" in got, "USB8: /bin/wc reads the host's 3 MiB file", repr(got))
    for cmd in ["write /usb/usb.txt written over USB", "mkdir /usb/dir", "write /usb/dir/deep.txt nested on USB"]:
        s.command(cmd, timeout)
    got = s.command("cat /usb/usb.txt", timeout) + s.command("cat /usb/dir/deep.txt", timeout)
    check("written over USB" in got and "nested on USB" in got, "USB8: write files and a directory", repr(got))
    got = s.command("/bin/iotest /usb", timeout * 6)
    check(" 0 failed" in got, "USB8: /bin/iotest /usb (ring-3 file I/O on the USB disk)", repr(got[-600:]))
    got = s.command("fsck /usb", timeout * 3)
    check("fsck: /usb: clean" in got, "USB8: fsck /usb clean", repr(got))
    got = s.command("df", timeout)
    check(re.search(r"/usb: sda 'USBDISK'", got) is not None, "USB8: df lists /usb on sda", repr(got))
    got = s.command("usb log", timeout)
    check(not any(w in got for w in ("stray", "failed", "timeout", "reset recovery")),
          "USB8: usb log: no stray events, failures, timeouts or BOT resets", repr(got[-1500:]))

def usb_storage_plug(s, img, timeout):
    """Plug the disk (back) in: QEMU dropped the drive with the device at
    the unplug, so it is added again first. True once the kernel reports it."""
    s.monitor(f"drive_add 0 if=none,id=usbdisk0,file={img},format=raw")
    s.device_add("usb-storage", bus="xhci.0", drive="usbdisk0", id="usbstorage0")
    return usb_storage_wait_line(s, b"USB mass storage at port ", timeout)

def usb_storage_hotplug(s, timeout, check, img):
    """USB8: unplugged while mounted, the disk's I/O fails (no crash),
    `disks` drops it, umount works; plugged back in it is sda again and the
    files written are there. Unplugged during a long read: the read ends
    (data or an I/O error), the shell carries on. Then unplug/replug cycles
    while unmounted, with frames and the heap steady."""
    s.command("sync", timeout)
    gone = s.device_del("usbstorage0", timeout)
    msg = usb_storage_wait_line(s, b"sda: USB disk removed while mounted at /usb", timeout)
    check(gone and msg, "USB8: unplugged while mounted: the kernel says so", f"deleted {gone}, message {msg}")
    got = s.command("write /usb/after.txt too late", timeout)
    got += s.command("/bin/wc /usb/big.bin", timeout * 3)
    check("I/O error" in got or "error" in got.lower(), "USB8: I/O on the unplugged disk fails (no crash)", repr(got))
    got = s.command("disks", timeout)
    check("sda" not in got, "USB8: disks no longer lists sda", repr(got))
    got = s.command("umount /usb", timeout)
    mounts = s.command("mount", timeout)
    check("umount:" not in got and "on /usb" not in mounts, "USB8: umount /usb after the unplug", repr(got + mounts))
    got = s.command("echo alive", timeout)
    check("alive" in got, "USB8: the shell carries on", repr(got))

    back = usb_storage_plug(s, img, timeout)
    got = s.command("disks", timeout) + s.command("mount sda /usb", timeout) + s.command("cat /usb/usb.txt", timeout)
    check(back and "sda   64 MiB" in got and "mounted at /usb" in got and "written over USB" in got,
          "USB8: plugged back in: sda again, mounts, the file written before the unplug is there", repr(got))

    # A long read cut off by the unplug.
    s.send("/bin/wc /usb/big.bin")
    time.sleep(0.15)
    gone = s.device_del("usbstorage0", timeout)
    got = s.read_prompt(timeout * 3).decode(errors="replace")
    got += s.command("echo still alive", timeout)
    check(gone and "still alive" in got, "USB8: unplugged during a 3 MiB read: the read ends, the shell carries on",
          repr(got[-600:]))
    s.command("umount /usb", timeout)

    # Cycles while unmounted (it is unplugged now): memory steady.
    def cycle():
        ok = usb_storage_plug(s, img, timeout)
        got = s.command("disks", timeout)
        gone = s.device_del("usbstorage0", timeout)
        out = usb_storage_wait_line(s, b"sda: USB disk removed", timeout)
        return ok and "sda   64 MiB" in got and gone and out
    cycle()  # warm-up
    for _ in range(3):
        cycle()
    s.command("mem", timeout)
    mem0 = usb_mem_split(s, timeout)
    bad = [i for i in range(5) if not cycle()]
    s.command("mem", timeout)
    mem1 = usb_mem_split(s, timeout)
    print(f"harness: usb-storage: 5 unplug/replug cycles; mem (frames used, of them heap, heap bytes) {mem0} -> {mem1}")
    check(not bad and mem0 is not None and mem1 is not None and mem1[0] - mem1[1] == mem0[0] - mem0[1]
          and abs(mem1[2] - mem0[2]) < 16384,
          "USB8: 5 storage unplug/replug cycles: each attaches and detaches, frames outside the heap and the heap steady",
          f"bad {bad}, {mem0} -> {mem1}")
    # Plugged in for the reboot step.
    back = usb_storage_plug(s, img, timeout)
    got = s.command("mount sda /usb", timeout)
    check(back and "mounted at /usb" in got, "USB8: plugged in again and mounted", repr(got))
    for cmd in ["write /usb/reboot.txt kept across a reboot", "sync"]:
        s.command(cmd, timeout)
    log = s.command("usb log", timeout)
    check(not any(w in log for w in ("stray", "timeout", "controller error")),
          "USB8: usb log: no stray events, timeouts or controller errors over the hotplug", repr(log[-1500:]))

def usb_storage_section(timeout: float) -> int:
    """USB8's "done when": a FAT32 image on usb-storage mounts read/write
    and survives a reboot (a second QEMU on the same image); the host reads
    the image too (fat32.fsck, the files)."""
    img, d = usb_storage_image()
    failures = 0
    try:
        args = dict(monitor=True, usb=True, iso=NODESKTOP_ISO, usb_devices=usb_storage_args(img))
        steps = [usb_storage_attach, usb_storage_readwrite,
                 lambda s, t, check: usb_storage_hotplug(s, t, check, img)]
        failures += run_section("usb-storage", args, steps, timeout)
        def check(ok, label, detail=""):
            nonlocal failures
            failures += not ok
            print(f"{'PASS' if ok else 'FAIL'}: usb-storage: {label}" + ("" if ok else f"\n  {detail}"))
            return ok
        problems = fat32.fsck(img)
        files = {p: fat32.read_file(img, p) for p in ["/usb.txt", "/dir/deep.txt", "/reboot.txt", "/big.bin"]}
        check(not problems and files["/usb.txt"] == b"written over USB\n" and files["/dir/deep.txt"] == b"nested on USB\n"
              and files["/reboot.txt"] == b"kept across a reboot\n" and files["/big.bin"] == USB_STORAGE_BIG,
              "USB8: the host reads the USB image (fsck clean, the files the guest wrote)",
              f"problems {problems}, {[(k, (v or b'')[:40]) for k, v in files.items()]}")
        def reboot_steps(s, t, check):
            got = s.command("mkdir /usb", t) + s.command("mount sda /usb", t)
            check("sda: FAT32 'USBDISK' mounted at /usb" in got, "USB8 boot 2: the same image mounts", repr(got))
            got = s.command("cat /usb/reboot.txt", t) + s.command("cat /usb/dir/deep.txt", t)
            check("kept across a reboot" in got and "nested on USB" in got,
                  "USB8 boot 2: files written before the reboot read back", repr(got))
            got = s.command("fsck /usb", t * 3)
            check("fsck: /usb: clean" in got, "USB8 boot 2: fsck /usb clean", repr(got))
        failures += run_section("usb-storage-reboot", args, [reboot_steps], timeout)
    finally:
        remove_disk(img, d)
    return failures


# ---- USB8: hubs ---------------------------------------------------------------
# Its own machine: QEMU's usb-hub on root port 1 with the tablet, keyboard
# and a usb-storage disk behind it (ports 1.1-1.3; the tablet and keyboard
# bound to the display like the others), and nothing else on the xHCI.

USB_HUB_ID = "usbhub0"
USB_HUB_PRODUCT = "QEMU USB Hub"

def usb_hub_children(s, display):
    """device_add the tablet and keyboard behind the hub (after the hub)."""
    s.device_add("usb-tablet", bus="xhci.0", port="1.1", id=USB_TABLET_ID, display=display)
    s.device_add("usb-kbd", bus="xhci.0", port="1.2", id=USB_KBD_ID, display=display)

def usb_hub_lsusb(s, timeout, want, limit=10.0):
    """Poll lsusb until every product in `want` is listed configured."""
    deadline = time.time() + limit
    while True:
        got = s.command("lsusb", timeout)
        if all(re.search(rf"'{re.escape(p)}'[^\r\n]*, configured", got) for p in want) or time.time() > deadline:
            return got
        time.sleep(0.3)

USB_HUB_DEV_RE = re.compile(r"Bus 001 Port ([\d.]+): slot (\d+), (\S+), ID (\w{4}):(\w{4}), class ([\w/]+), '([^']*)'")

def usb_hub_tree(got):
    """{product: (location, speed, class)} from lsusb."""
    return {m[7]: (m[1], m[3], m[6]) for m in USB_HUB_DEV_RE.finditer(got)}

def usb_hub_enumerate(s, timeout, check):
    """USB8: the hub (class 09) on a root port, its descriptor read, the
    slot context made a hub's; the tablet, keyboard and disk behind it
    enumerated through its ports (route string, full speed behind QEMU's
    full-speed hub), all configured; lsusb shows the hierarchy."""
    got = usb_hub_lsusb(s, timeout, [USB_HUB_PRODUCT, "QEMU USB Tablet", "QEMU USB Keyboard", USB_STORAGE_PRODUCT])
    for line in got.replace("\r", "").splitlines()[1:-1]:
        if line.startswith("Bus") or "hub" in line:
            print(f"harness: {line}")
    tree = usb_hub_tree(got)
    hub = tree.get(USB_HUB_PRODUCT)
    ok = hub is not None and hub[2] == "09/00/00" and "." not in hub[0]
    kids = [tree.get(p) for p in ("QEMU USB Tablet", "QEMU USB Keyboard", USB_STORAGE_PRODUCT)]
    check(ok and all(k is not None and k[0].startswith(hub[0] + ".") for k in kids)
          and sorted(k[0] for k in kids) == [hub[0] + ".1", hub[0] + ".2", hub[0] + ".3"],
          "USB8: lsusb shows the hub (class 09) on a root port and the tablet, keyboard and disk on its ports 1-3",
          repr(got))
    check(re.search(r"  hub: 8 ports, tier 1, [^\r\n]*connects 3", got) is not None
          and len(re.findall(r"'[^']*'[^\r\n]*, configured", got)) == 4,
          "USB8: the hub's 8 ports, 3 connects; all four devices configured", repr(got))
    log = s.command("usb log", timeout)
    check(re.search(r"hub at port \d+, 8 ports, ganged power|hub at port \d+, 8 ports, [^\r\n]*tier 1", log) is not None,
          "USB8: usb log: the hub descriptor read (8 ports, tier 1)", repr(log[-2000:]))
    check(not any(w in log for w in ("stray", "failed", "timeout", "unconfigured")),
          "USB8: usb log: the hub and its devices enumerate with no failures, timeouts or stray events", repr(log[-2000:]))

def usb_hub_keyboard(s, timeout, check):
    """USB8: the keyboard behind the hub types."""
    usb_sendkeys(s, key_names("echo through the hub") + ["ret"])
    got = s.read_prompt(timeout).decode(errors="replace")
    check("\r\nthrough the hub\r\n" in got, "USB8: the usb-kbd behind the hub types", repr(got))

def usb_hub_storage(s, timeout, check):
    """USB8: a usb-storage disk behind the hub (full speed: 64-byte bulk
    packets) mounts, reads the host's file, writes one, fsck clean."""
    got = s.command("disks", timeout)
    check("sda   64 MiB" in got, "USB8: the disk behind the hub is sda", repr(got))
    got = s.command("mkdir /usb", timeout) + s.command("mount sda /usb", timeout)
    got += s.command("cat /usb/hello.txt", timeout) + s.command("/bin/wc /usb/big.bin", timeout * 6)
    s.command("write /usb/hub.txt written through the hub", timeout)
    got += s.command("cat /usb/hub.txt", timeout) + s.command("fsck /usb", timeout * 3)
    check("mounted at /usb" in got and USB_STORAGE_HELLO.decode().strip() in got
          and f" {len(USB_STORAGE_BIG)} /usb/big.bin" in got and "written through the hub" in got
          and "fsck: /usb: clean" in got,
          "USB8: the disk behind the hub (full-speed bulk) mounts, reads 3 MiB, writes, fsck clean", repr(got[-1500:]))
    s.command("umount /usb", timeout)

def usb_hub_tablet(s, timeout, check):
    """USB8: on the desktop, the tablet behind the hub puts the pointer
    exactly where sent; unplugged from the hub port and plugged back in,
    it works again (the hub's port change path)."""
    got = s.command("desktop", timeout)
    if not check("desktop: on" in got, "USB8: the desktop starts", repr(got)):
        return
    usb_check_tablet_position(s, timeout, check, "USB8 tablet behind the hub")
    gone = s.device_del(USB_TABLET_ID, timeout)
    out, got = usb_wait_lsusb(s, timeout, absent="QEMU USB Tablet")
    hub_left = USB_HUB_PRODUCT in got
    s.device_add("usb-tablet", bus="xhci.0", port="1.1", id=USB_TABLET_ID, display=s.usb_display)
    back, got2 = usb_wait_lsusb(s, timeout, present="QEMU USB Tablet", limit=10.0)
    check(gone and out and hub_left and back,
          "USB8: the tablet unplugged from the hub port is removed (the hub stays), plugged back in it enumerates",
          f"{gone} {out} {hub_left} {back}: {got[-400:]!r} / {got2[-400:]!r}")
    usb_check_tablet_position(s, timeout, check, "USB8 tablet replugged behind the hub")

def usb_hub_nested(s, timeout, check):
    """USB8: a second hub on the first hub's port 4 (tier 2) with a USB
    mouse behind it (route string two tiers deep: location N.4.1); removing
    the inner hub removes the mouse first, the outer hub's devices stay;
    `usb reset` brings back the whole tree and the tablet works."""
    s.device_add("usb-hub", bus="xhci.0", port="1.4", id="usbhub1")
    s.device_add("usb-mouse", bus="xhci.0", port="1.4.1", id="usbmouse0")  # (usb-mouse has no display property)
    got = usb_hub_lsusb(s, timeout, ["QEMU USB Mouse"], limit=12.0)
    tree = usb_hub_tree(got)
    hubs = [m[1] for m in USB_HUB_DEV_RE.finditer(got) if m[7] == USB_HUB_PRODUCT and "." not in m[1]]
    outer = (hubs[0],) if hubs else None
    mouse = tree.get("QEMU USB Mouse")
    check(outer is not None and mouse is not None and mouse[0] == outer[0] + ".4.1"
          and re.search(rf"Port {re.escape(outer[0])}\.4: slot \d+, full-speed, ID 0409:55aa, class 09", got) is not None
          and "hub: 8 ports, tier 2" in got,
          "USB8: a hub behind the hub (tier 2) and a mouse behind it, at port N.4.1", repr(got))
    gone = s.device_del("usbhub1", timeout)
    out, got = usb_wait_lsusb(s, timeout, absent="QEMU USB Mouse")
    counts = usb_counts(s, timeout)
    log = s.command("usb log", timeout).replace("\r", "")
    order = [l for l in log.splitlines() if "freed" in l][-2:]
    check(gone and out and counts is not None and counts[:2] == (4, 4) and len(order) == 2
          and "QEMU USB Mouse" in order[0] and "behind a removed hub" in order[0] and USB_HUB_PRODUCT in order[1],
          "USB8: removing the inner hub removes its mouse first, then the hub; the outer hub and its 3 devices stay",
          f"{gone} {out} {counts} {order}")
    got = s.command("usb reset", timeout * 2)
    back = usb_hub_lsusb(s, timeout, [USB_HUB_PRODUCT, "QEMU USB Tablet", "QEMU USB Keyboard", USB_STORAGE_PRODUCT],
                         limit=12.0)
    check("usb reset: done" in got and len(usb_hub_tree(back)) == 4
          and len(re.findall(r"'[^']*'[^\r\n]*, configured", back)) == 4,
          "USB8: usb reset: the hub comes back and its devices are enumerated again", repr(got) + repr(back[-800:]))
    usb_check_tablet_position(s, timeout, check, "USB8 tablet behind the hub after usb reset")

def usb_hub_unplug(s, timeout, check, img):
    """USB8: unplugging the hub removes its devices first (lsusb empty,
    `usb` 0 devices); plugged back in with its tablet and keyboard, all
    enumerate again and the tablet works. Cycles with frames and the heap
    steady."""
    def cycle():
        gone = s.device_del(USB_HUB_ID, timeout)
        out, got = usb_wait_lsusb(s, timeout, absent=USB_HUB_PRODUCT)
        empty = "lsusb: no devices" in got
        s.device_add("usb-hub", bus="xhci.0", port="1", id=USB_HUB_ID)
        usb_hub_children(s, s.usb_display)
        got2 = usb_hub_lsusb(s, timeout, [USB_HUB_PRODUCT, "QEMU USB Tablet", "QEMU USB Keyboard"], limit=12.0)
        tree = usb_hub_tree(got2)
        back = all(re.search(rf"'{re.escape(p)}'[^\r\n]*, configured", got2)
                   for p in (USB_HUB_PRODUCT, "QEMU USB Tablet", "QEMU USB Keyboard")) and len(tree) == 3
        return gone and out and empty, back, f"{gone} {out} {empty} {back}: {got[-300:]!r} / {got2[-600:]!r}"
    out, back, why = cycle()  # the first one: the disk goes with the hub and isn't added back
    check(out and back, "USB8: unplugging the hub removes it and every device behind it; plugged back in, all enumerate",
          why)
    counts = usb_counts(s, timeout)
    log = s.command("usb log", timeout)
    check(counts is not None and counts[:2] == (3, 3) and "sda: removed" in log,
          "USB8: after the hub unplug: the disk behind it was removed with it; 3 devices back", f"{counts} {log[-1200:]!r}")
    usb_check_tablet_position(s, timeout, check, "USB8 tablet after replugging the hub")
    for _ in range(2):  # warm-up (and the log ring filled)
        cycle()
    s.command("mem", timeout)
    mem0, c0 = usb_mem_split(s, timeout), usb_counts(s, timeout)
    bad = []
    for i in range(4):
        o, b, why = cycle()
        if not (o and b):
            bad.append(f"cycle {i + 1}: {why}")
    s.command("mem", timeout)
    mem1, c1 = usb_mem_split(s, timeout), usb_counts(s, timeout)
    print(f"harness: usb-hub: 4 hub unplug/replug cycles; mem {mem0} -> {mem1}; usb {c0} -> {c1}")
    check(not bad and mem0 is not None and mem1 is not None and mem1[0] - mem1[1] == mem0[0] - mem0[1]
          and abs(mem1[2] - mem0[2]) < 16384 and c0 is not None and c1 is not None and c1[:2] == c0[:2] == (3, 3)
          and c1[4] - c0[4] == 12,
          "USB8: 4 hub unplug/replug cycles: 3 devices freed and back each time, frames and heap steady",
          f"{bad} {mem0} -> {mem1}; {c0} -> {c1}")
    usb_check_tablet_position(s, timeout, check, "USB8 tablet after the hub cycles")
    log = s.command("usb log", timeout)
    check(not any(w in log for w in ("stray", "timeout", "controller error")),
          "USB8: usb log: no stray events, timeouts or controller errors over the hub cycles", repr(log[-1500:]))

def usb_hub_section(timeout: float) -> int:
    img, d = usb_storage_image()
    try:
        extra = ["-device", f"usb-hub,bus=xhci.0,port=1,id={USB_HUB_ID}",
                 "-device", f"usb-tablet,bus=xhci.0,port=1.1,id={USB_TABLET_ID},display={USB_DISPLAY_ID}",
                 "-device", f"usb-kbd,bus=xhci.0,port=1.2,id={USB_KBD_ID},display={USB_DISPLAY_ID}",
                 "-drive", f"file={img},if=none,id=usbdisk0,format=raw",
                 "-device", "usb-storage,bus=xhci.0,port=1.3,drive=usbdisk0,id=usbstorage0"]
        args = dict(monitor=True, usb=True, usb_root=False, iso=NODESKTOP_ISO, usb_devices=extra)
        steps = [usb_hub_enumerate, usb_hub_keyboard, usb_hub_storage, usb_hub_tablet, usb_hub_nested,
                 lambda s, t, check: usb_hub_unplug(s, t, check, img)]
        return run_section("usb-hub", args, steps, timeout)
    finally:
        remove_disk(img, d)


def wbuild_section(timeout: float) -> int:
    """SH12: /bin/wbuild on its own disk (tests/wbuild_checks.py)."""
    fixture = wbuild_checks.Fixture(ROOT)
    try:
        fixture.make()
        return run_section("wbuild", dict(iso=NODESKTOP_ISO, extra_args=disk_args(fixture.image)),
                           [lambda s, t, check: wbuild_checks.wbuild_checks(s, fixture, t, check)], timeout)
    finally:
        fixture.remove()


# ---- SH11: the self-host machine ----------------------------------------------
# run.sh --test --selfhost, or --selfhost-only. Not part of the default --test:
# it wants 6 GiB of guest RAM. Two boots from one GPT image made here.

BIG_SIZE = 1 << 30
BIG_MARKS = {0: 1, 8: 2, 4096: 3, 65528: 4, 65536: 5, 123456784: 6, 1 << 29: 7, BIG_SIZE - 8: 8}
SELFHOST_STACK = 40 << 20

def with_stack_size(elf: bytes, size: int) -> bytes:
    """`elf` with this p_memsz in its PT_GNU_STACK header."""
    out = bytearray(elf)
    phoff, = struct.unpack_from("<Q", elf, 32)
    count, = struct.unpack_from("<H", elf, 56)
    for h in range(phoff, phoff + 56 * count, 56):
        if struct.unpack_from("<I", elf, h)[0] == 0x6474E551:
            struct.pack_into("<Q", out, h + 40, size)
            return bytes(out)
    raise ValueError("no PT_GNU_STACK header")

def big_file_line() -> str:
    """What `bigtest read` prints for the big file, up to the time."""
    h = 0
    for at, word in sorted(BIG_MARKS.items()):
        h = (h ^ word ^ at) * 0x100000001B3 & (1 << 64) - 1
    return f"read: {BIG_SIZE} bytes, {len(BIG_MARKS)} marks, hash {h}, "

def selfhost_image(path: str):
    mkimage.make(path, "8G", cmdline="nodesktop highmem")
    with open(os.path.join(ROOT, "build", "user", "bigtest"), "rb") as f:
        elf = f.read()
    with fat32.Volume(path, part="data") as v:
        v.write("/bigtest", with_stack_size(elf, SELFHOST_STACK))
        v.reserve("/big.bin", BIG_SIZE)
        for at, word in BIG_MARKS.items():
            v.patch("/big.bin", at, struct.pack("<Q", word))

def selfhost_used(s, timeout):
    m = re.search(r"(\d+) used", s.command("mem", timeout))
    return int(m.group(1)) if m else 0

def selfhost_mounts(s, timeout, check):
    log = s.log.decode(errors="replace")
    check("vda1: FAT32 'BOOT' mounted at /boot" in log and "vda2: FAT32 'WIFFER' mounted at /disk" in log,
          "boots from the GPT disk; /boot and /disk found by partition type", log[-3000:])
    got = s.command("ls /boot", timeout)
    check("kernel.elf" in got and "limine" in got, "/boot holds the kernel and Limine", repr(got))
    with open(os.path.join(ROOT, "lib", "README.md"), "rb") as f:
        data = f.read()
    got = s.command("wc /disk/src/wiffer/lib/README.md", timeout)
    check(re.search(rf"\b{data.count(bytes([10]))} +\d+ +{len(data)}\b", got) is not None,
          "the checkout is in /disk/src/wiffer", repr(got))
    got = s.command("mkfs vda", timeout)
    check("mkfs: vda" in got, "mkfs refuses the partitioned disk", repr(got))

def selfhost_highmem(s, timeout, check):
    check(b"pmm: highmem: allocating from 4 GiB up" in s.log, "memory above 4 GiB is used first (rings, tables, heap)",
          s.log[:3000].decode(errors="replace"))
    m = re.search(r"\((\d+) MiB\), \d+ used", s.command("mem", timeout))
    check(m is not None and int(m.group(1)) > 5 * 1024, "all 6 GiB are managed", m and m.group(0))

def selfhost_big_processes(s, timeout, check):
    before = selfhost_used(s, timeout)
    for cmd, want, label in (
            ("bigtest bss", "bss: 128 MiB, sum 125829136 ok", "a program with a 128 MiB .bss"),
            ("/disk/bigtest stack 32", " MiB deep, 32768 levels ok", "32 MiB of recursion with a 40 MiB PT_GNU_STACK, run from /disk"),
            ("bigtest stack 32", "page fault at 0x7f7f_ff", "the same without the header hits the guard below 1 MiB"),
            ("bigtest args 5000", "args: 5000 arguments, ", "spawn with 5,000 arguments"),
            ("bigtest args 30000", "args: 30000 arguments, ", "spawn with 30,000 arguments"),
            ("bigtest args 40000", "bigtest: args: ", "too many arguments are refused")):
        t0 = time.time()
        got = s.command(cmd, max(timeout, 120.0))
        check(want in got, f"{label} ({time.time() - t0:.1f} s)", repr(got[-500:]))
    after = selfhost_used(s, timeout)
    check(after <= before + 1024, f"their memory came back (frames used {before} -> {after})")

def selfhost_big_file(s, timeout, check):
    before = selfhost_used(s, timeout)
    t0 = time.time()
    got = s.command("bigtest read /disk/big.bin", max(timeout, 300.0))
    after = selfhost_used(s, timeout)
    check(big_file_line() in got, f"a 1 GiB file on the 8 GiB volume is read whole ({time.time() - t0:.1f} s)", repr(got[-500:]))
    check(0 < before and after - before <= (256 << 20) / 4096 + 1024,
          f"with at most the 256 MiB block cache in memory (frames used {before} -> {after})")

def selfhost_write(s, timeout, check):
    s.command("write /disk/result.txt from the self-host machine", timeout)
    s.command("write /boot/note.txt on the boot partition", timeout)
    for at in ("/boot", "/disk"):
        got = s.command(f"fsck {at}", max(timeout, 120.0))
        check(f"fsck: {at}: clean" in got, f"fsck {at}", repr(got))
    s.command("sync", timeout)

def selfhost_persisted(s, timeout, check):
    got = s.command("cat /disk/result.txt /boot/note.txt", timeout)
    check("from the self-host machine" in got and "on the boot partition" in got, "a reboot finds what was written", repr(got))

def selfhost_section(timeout: float) -> int:
    """SH11: `selfhost`: boot from the GPT disk with 6 GiB, everything
    allocated above 4 GiB, and run what a compiler needs; `selfhost-1g`: the
    same disk with 1 GiB of RAM, then the image read on the host."""
    started = time.time()
    failures = 0
    def check(ok, label, detail=""):
        nonlocal failures
        failures += not ok
        print(f"{'PASS' if ok else 'FAIL'}: selfhost: {label}" + ("" if ok else f"\n  {detail}"))
        return ok
    d = tempfile.mkdtemp(prefix="wifferselfhost")
    img = os.path.join(d, "selfhost.img")
    try:
        selfhost_image(img)
        args = dict(monitor=True, iso=None, extra_args=disk_args(img))
        failures += run_section("selfhost", dict(args, mem="6G"), [
            selfhost_mounts, selfhost_highmem, selfhost_big_processes, selfhost_big_file, selfhost_write], timeout)
        failures += run_section("selfhost-1g", dict(args, mem="1G"), [selfhost_persisted, selfhost_big_file], timeout)
        for part in ("esp", "data"):
            problems = fat32.fsck(img, part)
            check(not problems, f"host fsck of the {part} partition", problems[:10])
        with fat32.Volume(img, readonly=True, part="data") as v:
            got = v.read("/result.txt")
        check(got == b"from the self-host machine\n", "the host reads a result from the data partition", got)
        check(mkimage.sync_src(img) == (0, 0), "nothing to copy when the checkout hasn't changed")
        print(f"selfhost: {time.time() - started:.0f} s, image {os.stat(img).st_blocks * 512 >> 20} MiB on the host")
    finally:
        if os.path.exists(img):
            os.unlink(img)
        os.rmdir(d)
    return failures


def selfhost_build_section() -> int:
    """SH14: `selfhost-build`: Wiffer's own toolchain makes user/hello from the
    checkout on the disk, with the host's bytes; with KVM user/fetch, too
    (without, hello alone takes a minute). tools/selfhost/rebuild.py does it,
    which is also the whole round trip. Needs a WIFFER_STAGE1=1 build."""
    if mkimage.reference(os.path.join(ROOT, "build")) is None:
        print("SKIP selfhost-build: build/ isn't a WIFFER_STAGE1=1 build: the image has no compiler")
        return 0
    if not ACCEL:
        print("SKIP selfhost-build: fetch: no KVM")
    started = time.time()
    r = subprocess.run([sys.executable, os.path.join(ROOT, "tools", "selfhost", "rebuild.py"), "--no-build", "--mem", "4G", "--cpus", SMP,
                        "--timeout", "1800", "--log", "build/selfhost-build.log", "hello", *(["fetch"] if ACCEL else [])],
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
    print(re.sub(r"^(PASS|FAIL) ", r"\1: selfhost-build: ", r.stdout, flags=re.M), end="")
    failures = len(re.findall(r"^FAIL ", r.stdout, re.M))
    if r.returncode and not failures:
        failures = 1
        print(f"FAIL: selfhost-build: rebuild.py: exit status {r.returncode}")
    print(f"selfhost-build: {time.time() - started:.0f} s")
    return failures


def install_section(timeout: float) -> int:
    """SH12: `selfhost-install`: another kernel installed inside Wiffer boots
    after `reboot`, and `wiffer-previous` boots the old one, with BIOS (and
    power cuts) and with UEFI, whatever the rest of the run uses."""
    failures = 0
    for name, uefi in (("selfhost-install", False), ("selfhost-install-uefi", True)):
        if uefi and not os.path.isfile(ovmf_path()):
            print(f"SKIP {name}: no UEFI firmware (OVMF; set WIFFER_OVMF)")
            continue
        def check(ok, label, detail=""):
            nonlocal failures
            failures += not ok
            print(f"{'PASS' if ok else 'FAIL'}: {name}: {label}" + ("" if ok else f"\n  {detail}"))
            return ok
        d = tempfile.mkdtemp(prefix="wifferinstall")
        img = os.path.join(d, "install.img")
        started = time.time()
        try:
            start = lambda: Session(monitor=True, iso=None, extra_args=disk_args(img), exit_device=False,
                                    firmware=firmware_args(uefi), reboots=True)
            install_checks.install_checks(start, img, ROOT, uefi, timeout, check)
        finally:
            if os.path.exists(img):
                os.unlink(img)
            os.rmdir(d)
        print(f"{name}: {time.time() - started:.0f} s")
    return failures


def desktop_selftests(timeout: float) -> int:
    """`selftest` with a window manager: in the desktop that boots, and after
    `desktop` in the full-screen shell, whose console is then a window."""
    failures = 0
    for name, iso, first in [("the boot desktop", ISO, []), ("the `desktop` command's", NODESKTOP_ISO, ["desktop"])]:
        s = Session(iso=iso)
        try:
            ready = PROMPT_RE.search(s.read_prompt(boot_timeout(timeout)))
            for cmd in first:
                s.send(cmd)
                s.read_prompt(timeout)
            on = b"desktop: on" in s.log
            s.send("selftest")
            status, rest = wait_exit(s, max(timeout, 60.0))
        finally:
            if s.p.poll() is None:
                s.p.kill()
        ok = bool(ready) and on and status == 1
        failures += not ok
        text = rest.decode(errors="replace")
        print(f"{'PASS' if ok else 'FAIL'}: selftest in {name}" + ("" if ok else
              f"\n  exit {status} (want 1), desktop on: {on}, {[l for l in text.splitlines() if '  FAIL' in l][:10]}\n" + text[-1500:]))
    return failures


def wait_exit(s: Session, timeout: float):
    """Wait for QEMU to exit, returning (status or None, remaining output)."""
    try:
        status = s.p.wait(timeout=timeout)
    except subprocess.TimeoutExpired:
        status = None
        s.p.kill()
    s.out += s.p.stdout.read() or b""
    out, s.out = s.out, b""
    return status, out


if __name__ == "__main__":
    sys.exit(main())
