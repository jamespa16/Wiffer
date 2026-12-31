# Wiffer SDK reference

Everything needed to write a Wiffer user program or a `lib/` library without
reading the sources first. It covers the program layout and build, the
language rules, libwiffer (the system-call layer), the GUI kit, the raw
syscall ABI and a catalogue of every library in `lib/`.

Sources of truth, if this file and the code disagree: `abi/*.swift` (ABI),
`user/libwiffer/*.swift` (libwiffer), each library's file-header comments
(they are written as API docs), `lib/README.md`, `build.sh`, `run.sh`.
Update this file when you change a public surface.

---

## 1. Map

| Path | What it is |
|---|---|
| `abi/syscalls.swift`, `abi/netcalls.swift`, `abi/gpucalls.swift` | The syscall ABI: numbers, errno, flags, structs. Compiled into the kernel **and** every program. |
| `user/libwiffer/` | The user runtime: `_start`, the syscall stub, `mem*`, libm shims, heap hooks, and the Swift API (`Process`, `File`, `FS`, `Socket`, ...). Linked into every program. |
| `user/libwiffer/gui/` | `App` and `AppWindow` (the window and event loop). Only in programs that list `gui`. |
| `user/<prog>/` | One program per directory. `main.swift` is required. Ends up as `/bin/<prog>`. |
| `user/user.ld` | Link script: static ELF at `0x100_0000_0000`, W^X segments. |
| `lib/<name>/` | Pure-Swift libraries (no OS calls), host-testable. |
| `surface.swift`, `psf.swift`, `heap.swift` | Kernel files that are compiled into programs too (Surface/fonts via `lib/gui/SRCS`; the heap always). |
| `hosttest/` | Host test harness for `lib/` (`./run.sh --hosttest`). |
| `vendor/` | Pinned Swift-project sources (Apache 2.0 + Runtime Library Exception), SH0 of `SELF_HOST_ROADMAP.md`: `swift-stdlib` (the EMBEDDED stdlib, gyb expanded), `swift-syntax` (SwiftSyntax, SwiftParser and companions, 19 documented patches; built into `lib/swallow`), `swift-compiler-sources` (`SIL`, `Optimizer`, SIL and type-layout docs), `swift-tests` (`test/embedded`, `test/SILOptimizer`), `ucd` (Unicode 17 data). Each has `SOURCE`, `LICENSE.txt`, `PATCHES.md`. `swift-stdlib` is compiled into every program, from source, by our compiler; the others are parts of that compiler (`swift-tests` only of its tests). `tools/swallow/vendor.sh` reproduces it. Don't edit without logging it in `PATCHES.md`. |
| `tools/swallow/` | Swallow tooling: `compile/` (the compiler: the host's `build/tools/swallowc/swallow`, and `/bin/swallow`), `driver/` (the host `swallow`, only the parser), `parsertests/` (generates the vendored parser tests), `conditions.py` (records `swiftc`'s `#if` answers), `vendor.sh`, `patch_swift_syntax.py`, `stage0.sh` (`./run.sh --hosttest swallow-stage0`: builds vendored SwiftParser as one module and parses the tree), `inventory.sh` + `analyze.py` (write `reached.txt`, `sil-insts.txt`, `features.txt`, baseline numbers). |
| `tools/` | Generators and build helpers. `tools/gen_venus.py` + `tools/venus/` (pinned Venus/Vulkan XML, allowlist) generate `lib/venus/venus_generated.swift`. `tools/asm/wiffer_as.swift` is the host driver for `lib/asm` (`WIFFER_ASM=swallow ./build.sh`). `tools/wld/` is the host driver for lib/wld (SH3), `tools/wbuild/` for lib/build (SH12), `tools/selfhost/mkimage.py` builds the self-host disk (SH11), `tools/selfhost/rebuild.py` has Wiffer build itself on it and compares (SH13). |
| `rootfs/` | Files packed into the RAM filesystem (`/etc`, `/fonts`, `/www`, `/js`, ...). Programs are added to `/bin` at build time. |
| `tests/serial_session.py` | The QEMU end-to-end harness (`./run.sh --test`). |

---

## 2. Writing a program

### Anatomy

```
user/myprog/
  main.swift      top-level code; required (build.sh skips dirs without it)
  *.swift         any other files: same module
  LIBS            optional: libs to compile in, whitespace-separated, e.g. "gui fetch"
  SRCS            optional: extra repo files (paths from the repo root)
```

Minimal program (`user/hello/main.swift` is literally this):

```swift
print("Hello from ring 3!")
```

`main.swift` is top-level code (no `@main`; user programs are **not** built
with `-parse-as-library`). Returning from it exits with status 0; use
`Process.exit(code)` for anything else.

A command-line tool (`user/cat/main.swift`, trimmed):

```swift
let names = Array(Process.args.dropFirst())
var failed = false
for name in names {
    do throws(SysError) {
        let f = try File.open(name)
        File.stdout.writeAll(try f.readAll())
        f.close()
    } catch {
        File.stderr.write("cat: \(name): \(error.message)\n")
        failed = true
    }
}
Process.exit(failed ? 1 : 0)
```

### How a program is compiled

For each `user/<prog>/` with a `main.swift`, `build.sh` compiles **one
Embedded Swift module** (optimized, for `x86_64-unknown-none-elf`) with our own compiler,
Swallow (section 3), from:

1. `user/<prog>/*.swift`
2. `user/libwiffer/*.swift`, `abi/*.swift`, `heap.swift`
3. every lib in `LIBS` plus their `DEPS`, transitively, dependencies first
   (`lib/<l>/*.swift`, plus files named in `lib/<l>/SRCS` and `USERSRCS`)
4. files in `user/<prog>/SRCS`

and the standard library's sources (`vendor/swift-stdlib`), of which only what is used stays. A
new program must be listed in `tools/swallow/compile/PROGRAMS`. `WIFFER_COMPILER=upstream ./build.sh` takes `swiftc`
(`-wmo -Osize`, with the extra flags in its libs' `lib/<l>/FLAGS`, if any).

(No bridging header: libwiffer's assembly entry points are `@_extern(c)`
declarations in `user/libwiffer/asm.swift`.) It then links it with
`start.S` and `font.S` (`--gc-sections`). **Any undefined symbol fails
the build** (there is no libc). The module has the program's name, with `_` for `-`. The binary goes to `build/user/<prog>` and
into the rootfs as `/bin/<prog>`.

Builds are cached by content (`build/cache/`); `WIFFER_JOBS=N` sets parallel
user builds (default 4); `WIFFER_REBUILD=1 ./build.sh` forces everything.
Don't run two builds in one checkout at once. See `BUILDING.md`.

### Running it

```
./build.sh                 # kernel, programs, ISOs
./run.sh                   # QEMU with the desktop (serial on this terminal)
./run.sh --nographic       # serial only; Ctrl-A X quits
./run.sh --nodesktop       # full-screen shell instead of the desktop
./run.sh --nousb           # without the default xHCI + USB tablet and keyboard
./run.sh --usbdisk usb.img # plus a USB disk (usb-storage; made 64 MiB FAT32 if missing): sda
```

In the Wiffer shell a bare name runs `/bin/<name>`; `a | b` pipes; there is
**no quoting** (arguments are split on spaces). Default networking is QEMU
SLIRP: guest `10.0.2.15`, host/gateway `10.0.2.2`, DNS `10.0.2.3`. `/disk` is
a persistent FAT32 volume (`build/disk.img`); everything else is RAM.

Every run has a USB 3 (xHCI) controller with QEMU's tablet and keyboard
beside the PS/2 mouse and keyboard (USB_ROADMAP.md; `--nousb` leaves the
USB devices out, `--usb` is an accepted no-op). The tablet gives the
pointer the host pointer's position with no click-to-grab. The kernel shell's `usb` command shows the
controller (version, slots, ports, interrupters, context size,
scratchpads, state), its command and event rings with their counters
(commands submitted / completed / timed out; events by kind, stray and
unknown ones counted apart) and each root port's protocol and decoded
PORTSC; `usb log` dumps the driver's event log. Without a controller `usb`
says `no xHCI controller`. `lsusb` lists the devices enumerated at boot
(root port, slot, speed, vendor:product, class, product/manufacturer/
serial strings, configured or why not) with their configuration,
interfaces (class, HID report descriptor length) and endpoints (for
interrupt IN endpoints: the context interval, reports completed, errors,
TRBs in flight, recoveries and the last report in hex); `lsusb -x` adds
hex dumps of the device, configuration and HID report descriptors. There
is no user-space USB API: HID devices feed the same input path as PS/2.
The tablet (absolute, scaled to the current screen) and a USB mouse
(relative; boot protocol if its report descriptor is unusable) move the
one pointer: whichever device moved last wins, and the shell's `mouse`
command shows the position, buttons, screen size, PS/2 counters, `last
moved by PS/2 | USB slot N '<product>' | none`, and one line per USB
pointer (kind, protocol, reports, moves, wheel notches, buttons). `usb`
shows `interrupts: MSI-X vector 0x52, N taken` (or `none (event ring
polled)` without MSI-X / x2APIC). A USB keyboard (boot protocol) types
exactly like the PS/2 one (its usages become set 1 scancodes for the
same decoder, so programs get the same `Key`s), with typematic repeat
done in the kernel (500 ms, ~33/s) and the Caps/Num Lock LEDs set; `usb`
shows a line per keyboard (reports, keys, repeats, held modifiers and
locks, LEDs).

USB disks (USB8; `./run.sh --usbdisk IMG`, QEMU's `usb-storage`): a
Bulk-Only SCSI device becomes a block device named `sda`, `sdb`, ... (the
first name no disk and no mounted volume uses), beside virtio's `vda`:
`disks` lists it, `mkfs sda` formats it, and `mkdir /usb; mount sda /usb`
mounts its FAT32 (nothing is mounted automatically). Only 512-byte
blocks; READ(10)/WRITE(10), so at most 2 TiB. `lsusb` adds a `mass
storage:` line (disk, sectors read and written, INQUIRY strings, BOT
commands, failures, resets, last sense) and the bulk endpoints' counters.
Unplugged, the disk leaves `disks` and every read, write and flush on it
fails with `I/O error`; a volume still mounted on it stays mounted (the
kernel prints `sda: USB disk removed while mounted at /usb (umount it)`)
until `umount`, which works. Plugged back in it is a new disk.

Hubs (USB8; QEMU's `usb-hub`) work at any depth a route string allows (5
tiers, ports 1-15): `lsusb` prints a device's location as the root port
and the hub ports on its path (`Port 5.4.1`), and for a hub `hub: N
ports, tier T, ...` and `hub ports: 1 full-speed; 2 -; ...`. Devices
behind hubs are hot-plugged like root ones (100 ms debounce); unplugging
a hub removes everything behind it first.

Devices can be unplugged and plugged in at any time (USB6): a new
connection is enumerated after a 100 ms debounce, a removed device's
held buttons and keys are released and its memory freed, and `usb`
counts it (`hotplug: connects N, disconnects N, devices freed N (F
frames); controller resets N`). `usb reset` resets the controller and
enumerates the ports again (the path a Host System Error, Host
Controller Error or error Host Controller Event takes by itself) and
prints `usb reset: done; N device(s) configured; state: running`.

In the kernel, `XHCIController.controlTransfer(dev, setup, data:,
ticksAllowed:) throws(USBError) -> [UInt8]` runs one control transfer
synchronously on a device's EP0 (CPU 0 only, never from the event path),
and HID class drivers hook in through `usbAttachClassDrivers` and
`USBReportSink` / `usbDispatchReport` (`xhci_transfer.swift`;
USB_ROADMAP.md USB3), and let go through `usbDetachClassDrivers(dev)`
(a disconnect, a disabled device, a controller reset; called before the
device's memory is freed). USB4's pointer driver is `usb_pointer.swift`
(`.pointer(USBPointer)`), USB5's keyboard `usb_kbd.swift`
(`.keyboard(USBKeyboard)`). Teardown and controller reset are in
`xhci_hotplug.swift` (`releaseDevice`, `freeDeviceMemory`,
`resetController`): a class driver with frames of its own frees them
there (USB8: `dev.classFrames`). USB8's mass storage driver is
`usb_storage.swift`: `XHCIController.bulkTransfer(dev, ep, buffer:,
length:, ticksAllowed:) throws(USBError) -> Int` (synchronous, chained
TRBs split at 64 KiB boundaries, the endpoint recovered on an error),
`botCommand` / `scsiCommand` (CBW, data, CSW; BOT error recovery; REQUEST
SENSE on a failed command, thrown as `USBStorageError.failed(sense)`),
and `USBDisk`, the `BlockDevice`. Each `USBDevice` has an attach point
(`dev.attach`: root port, speed, route string, parent hub slot and id,
hub port, TT; `dev.location`) and a unique `dev.id`; `enumerateDevice(at)`
addresses and configures a device whose port was just reset, root or hub.
The hub driver is `usb_hub_driver.swift` (`attachHub`, `.hub(USBHub)`,
`serviceHubChanges`, `usbHubChildAttach`).

`./run.sh --selfhost` boots a bigger machine from its own GPT disk
(`build/selfhost.img`, made and kept up to date by
`tools/selfhost/mkimage.py`): the EFI System Partition is at `/boot`, the
first basic data partition at `/disk` (both found by type), and the
checkout's tracked files are in `/disk/src/wiffer`. Partitions are block
devices named after their disk (`vda1`, `vda2`; see `disks`). On the host,
`tests/fat32.py --part data ls|cat|put|fsck build/selfhost.img ...` works on
the data partition. It boots with UEFI if OVMF is found, else with BIOS
(`--bios`, `--uefi`), through Limine's menu (3 seconds; on the terminal
too): `wiffer`, the default, and `wiffer-previous`. `/bin/wbuild
install` puts a new kernel and rootfs into `/boot` ("build" in section 7), and
mkimage.py leaves them there until the host builds another kernel or rootfs.
With `WIFFER_STAGE1=1 ./run.sh --selfhost` the machine has Wiffer's own toolchain and can
build itself: `cd /disk/src/wiffer`, `wbuild hello` ("build" in section 7).

`reboot` (a shell command) syncs the disks and resets the machine through the
ACPI reset register, else the keyboard controller, else a triple fault
(`reboot kbd`, `reboot fault` start further down that list). What a program
wrote to a file it hasn't closed is lost. A reset ends QEMU, except with
`--selfhost`. The boot log's `boot:` line names the files that were booted.

A file on a disk is read as it is asked for, through a block cache of at
most 1/16 of memory (256 MiB at most), so it may be bigger than memory. A
handle opened for reading only sees later changes to the file; one opened
for writing works on the file as it was at open, and its first write that
isn't an append loads all of it (ENOMEM if it doesn't fit). An open file's
bytes stay readable after it is removed or replaced; after its volume is
unmounted, reads fail with EIO.

### Testing it

* **Library code**: put it in `lib/`, test it on the host
  (`./run.sh --hosttest <lib>`; section 8). Fast, no QEMU. Prefer this.
* **The program itself**: add `(command, expected-substring)` pairs to the
  `CHECKS` list in `tests/serial_session.py`, e.g.
  `("hello", "\r\nHello from ring 3!\r\n")`, then run `./run.sh --test`
  (headless; exit code 0 and no `FAIL` lines). `./run.sh --test --uefi`
  boots through OVMF. Full runs are slow (many QEMUs); `python3
  tests/serial_session.py --web-only` runs just the web part.

---

## 3. The language: what Swallow accepts, and our rules

Our compiler, Swallow, makes the kernel and every program. It accepts Swift 6.5's Embedded subset (the
pinned toolchain is a 6.5 snapshot), less what is listed below, and reads the standard library from
`vendor/swift-stdlib`. **Code must compile with both** Swallow and `swiftc`: the host tests and
`WIFFER_COMPILER=upstream` take `swiftc`.

**Works** (each tried with both compilers, and run, on 2026-12-29): generics, protocols and opaque
types (`some P`), class hierarchies with `as?`, closures, `any P` and `Any` with casts to concrete types,
metatypes, untyped and typed `throws`, `Result`, noncopyable types with `deinit` and `discard`,
`InlineArray` (`[4 of Int]`), `Span`, integer generic parameters, `if` and `switch` as values, key
paths to stored properties, also for writing, `lazy`, `weak`, `unowned`, `_read`/`_modify`, derived
`Equatable`, `Hashable`, `Comparable`, `CaseIterable` and raw values, Unicode strings, `@_cdecl`, `@c`, `@_extern(c)`.

**Refused by Swallow, though `swiftc` takes it.** Each is an error with its place:

* property wrappers; result builders; parameter packs, declared or in a call;
* members through `@dynamicMemberLookup`, calls through `@dynamicCallable`;
* key paths through a subscript (`\[Int].[1]`); a value of type `any Q<Int>`, wherever it is (`some Q<Int>` and `<T: Q<Int>>` work);
* casts of collections (`a as? [B]`);
* overriding a generic method of a class.

The rest of that list is in `lib/swallow/README.md` ("Not supported", "Refused though right") and
`lib/silgen/README.md` ("Known gaps"). The first also has the few programs that compile to something
else than `swiftc`'s, and wrong ones that are accepted. When a build fails and you doubt the
message, `WIFFER_COMPILER=upstream ./build.sh` says what `swiftc` thinks.

**Refused by both,** as Embedded Swift or for want of a library: `Codable`, `CodingKey`, `Mirror`, `String(describing:)`,
`String(format:)`, `async`, actors and `Task`, macros of one's own, regular expression literals, `@objc`,
`as? any P`, a generic method called on an `any P`, generic recursion that never ends in types.

**Different from what you may expect:**

* `print` takes one value, which must be `CustomStringConvertible`. An array isn't. In a string interpolation such a value
  compiles, and prints as `(cannot print value in embedded Swift)`.
* **There are no modules to import** but `Swift` and `Builtin`: any other is "no such module 'X'", also those that `swiftc`
  has beside the standard library (`Synchronization`, `_Volatile`, `_Concurrency`). `#if canImport(X)` is true of `Swift` only.
* **No subclass of a generic class** that overrides a method with the generic
  parameter in its signature (`class Bytes: Base<UInt8> { override func
  take(_ x: UInt8) }`). Swallow gets it right, but `swiftc` crashes on it or passes a
  wrong argument without an error.

These rules of ours go further, for programs and for `lib/`:

* **No `any` existentials, no `weak`,** though both compile: an `any P` puts what doesn't fit into a box on the
  heap, and calls through a table. For "a protocol value" use a base class (e.g.
  `BrowserTransport`) or generics, for a reference back `unowned(unsafe)`, and
  design ownership so it can't dangle. No Foundation, no reflection.
* **Typed throws.** `throws(SysError)`, `throws(HTTPError)` etc. Closures
  that throw must spell the type out:
  `{ (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in ... }`.
  Use `do throws(E) { ... } catch { ... }` to get a typed `error`.
* **One module per binary**, so names must be unique across libwiffer, the
  ABI, every lib and the program: prefix free functions and types by library
  (`htmlParse`, `CSSParser`, `tlsHKDF`, `pngDecode`, `JSRealm`). libwiffer
  already owns `Process`, `File`, `FS`, `Socket`, `DNS`, `IPv4`, `Random`,
  `Time`, `Memory`, `Console`, `App`, `AppWindow`, `wait`, `syscall`,
  `debugPrint`, `systemInfo`, `bootInfo`, `pmm`, `heapLock`, `frameSize`, `puts`.
* **No C libraries** (project rule): no third-party C for anything. Swift
  first; C/asm only where Swift can't express it (see `start.S`).
* **No libm.** libwiffer provides `ceil floor round trunc fmod fma` (and the
  `f` variants) as Swift shims, so `.rounded()`, `.truncatingRemainder`, `.addingProduct`,
  `Double("2.5")`, `Float("2.5")` and `stride` over a `Double` work; the last four need `fma`, which
  rounds once, as the hardware's does (`user/libwiffer/libm.swift`). A program that uses none of them
  has none of it. `sin`/`cos`/`atan2`/`acos` are **not** available: use `rasterSin`,
  `rasterCos`, `rasterAtan2`, `rasterAcos` from `lib/raster`. `sqrt` is
  `.squareRoot()` (an instruction).
* **Single-threaded processes.** No threads; one blocking multiplexer
  (`wait`). Mutable globals are OK in programs; in `lib/` avoid them unless
  documented (host tests run every case in one process).
* **Hostile input** (all of `lib/`): parse `[UInt8]` or `ByteReader`, never
  trap on bad data (no force-unwraps on data, no unchecked subscripts, no
  overflow from input values), explicit limits on sizes, depths and loop
  counts. The host fuzzer treats a crash as a failure.
* **Don't remove** `-Xfrontend -disable-swift-specific-llvm-optzns` from
  `swiftc`'s flags: Swift's LLVM ARC passes broke Array copy-on-write. (Swallow doesn't use LLVM.)
* SourceKit/IDE diagnostics are noise (whole-module build); trust
  `./build.sh` and `./run.sh --hosttest`.

Memory: the heap is the kernel's `heap.swift`, fed by `map()`/`unmap()`.
Out of memory makes allocation return nil, so the program faults (address 0
is unmapped). The user stack is 1 MiB with a guard below it, so deep
recursion faults: write parsers iteratively. A program that needs more says
so in its ELF file (`PT_GNU_STACK`'s p_memsz: section 6, Address space).

---

## 4. libwiffer API

All results follow the ABI: raw calls return `-errno` on failure; throwing
wrappers throw `SysError`.

### Errors

```swift
struct SysError: Error { let errno: Int; var message: String }  // "no such file or directory"
func errnoMessage(_ e: Int) -> String
func checked(_ r: Int) throws(SysError) -> Int   // r < 0 -> throw SysError(-r)
```

Errno constants: `Errno.ENOENT` ... (POSIX values), `NetErrno.ECONNREFUSED`
... (Linux values). See section 6.

### Process

```swift
Process.args: [String]                 // argv, argv[0] = program name
Process.pid: Int
Process.exit(_ code: Int32) -> Never
Process.yield()
Process.spawn(_ path: String, args: [String],          // args[0] first
              stdio: (Int?, Int?, Int?)? = nil)        // fds for child 0,1,2; nil entry = none;
    throws(SysError) -> Int                            // whole tuple nil = inherit 0-2. Returns pid.
Process.waitpid(_ pid: Int = -1, noHang: Bool = false)
    throws(SysError) -> (pid: Int, status: Int)        // noHang: pid 0 = none exited yet
Process.kill(_ pid: Int) -> Int
```

Wait status: exit code `0...255`; faulted `0x100 | vector << 16`
(`WaitStatus.faulted`); killed `0x200` (`WaitStatus.killed`).

Spawning a pipeline stage:

```swift
let p = try File.pipe()
let pid = try Process.spawn("/bin/wc", args: ["wc"], stdio: (p.read.fd, 1, 2))
p.read.close()
p.write.writeAll(Array("some text\n".utf8))
p.write.close()
_ = try Process.waitpid(pid)
```

### Files and stdio

```swift
struct File { let fd: Int }
File.stdin / .stdout / .stderr
File.open(_ path: String, flags: UInt64 = OpenFlags.read) throws(SysError) -> File
file.read(into: UnsafeMutableRawBufferPointer) -> Int    // 0 = EOF, <0 = -errno
file.read(max: Int) throws(SysError) -> [UInt8]          // empty = EOF
file.readAll() throws(SysError) -> [UInt8]
file.write(_: String | [UInt8] | UnsafeRawBufferPointer) -> Int   // may be short
file.writeAll(_ bytes: [UInt8]) -> Int                   // loops over short writes
file.seek(_ offset: Int, whence: UInt64 = SeekWhence.set) -> Int
file.stat() throws(SysError) -> StatInfo                 // size, kind, modified (ticks)
file.dup2(onto: Int) -> Int
file.close() -> Int
file.readDirectory() throws(SysError) -> [DirEntry]      // fd opened on a directory
File.pipe() throws(SysError) -> (read: File, write: File)
print(...)                                               // fd 1
debugPrint(_ text: String)                               // kernel serial port, not the terminal
```

`OpenFlags`: `read 1, write 2, create 4, truncate 8, append 16, exclusive 32`
(combine with `|`). Paths are relative to the process cwd.

### Filesystem

```swift
FS.stat(_ path: String) throws(SysError) -> StatInfo     // kind: StatKind.file / .directory / .device
FS.list(_ path: String) throws(SysError) -> [DirEntry]   // name, kind, size, isDirectory
FS.mkdir(_:), FS.unlink(_:) /* file or empty dir */, FS.rename(_:to:)
FS.read(_ path: String) throws(SysError) -> [UInt8]      // a whole file; EISDIR for a directory
FS.write(_ path: String, _ bytes: [UInt8]) throws(SysError)   // create or replace it
FS.sync() throws(SysError)                               // metadata out, disks flushed (every mounted volume)
FS.space(_ path: String) throws(SysError) -> FSSpace     // the volume `path` is on: total, free, clusterSize, onDisk
FS.getcwd() throws(SysError) -> String
FS.chdir(_:)
```

### Waiting (the one multiplexer)

```swift
struct WaitFD { var fd: Int32; var events: Int16; var revents: Int16 }
WaitFD(file: File, events: Int16), WaitFD(socket: Socket, events: Int16)
func wait(_ fds: inout [WaitFD], timeoutMs: Int) -> Int  // # ready; 0 timeout; <0 -errno (e.g. killed)
```

`timeoutMs`: `-1` forever, `0` poll. `WaitEvent`: `readable 1`, `writable 2`,
and in `revents` only `hangup 4`, `invalid 8`. Works on files, pipes, the
console, sockets and windows. Never busy-wait: block in `wait` (or
`Time.sleep`).

### Console

```swift
Console.setMode(_ mode: UInt64, fd: Int = 0) -> Int   // returns the old mode
```

Mode 0 is cooked (kernel line editing; `read` returns a line; Ctrl-D at
line start is EOF; Ctrl-C kills the foreground). `ConsoleMode.raw` (1): bytes
as typed, no echo, arrows as `ESC [ A..D`. `ConsoleMode.passInterrupt` (2):
Ctrl-C arrives as `0x03`. Restore the old mode before exiting.

### Memory, time, randomness

```swift
Memory.pageSize                                         // 4096
Memory.map(_ length: Int, prot: UInt64 = MapProt.read | MapProt.write, at hint: UInt = 0)
    -> UnsafeMutableRawPointer?                         // zeroed, lazily allocated
Memory.unmap(_ p:, _ length:) -> Int
Memory.protect(_ p:, _ length:, prot:) -> Int           // write+exec together is refused (W^X)
Time.now: Int                                           // ms since boot, 10 ms steps
Time.sleep(_ ms: Int) -> Int                            // rounded up to 10 ms; -EINTR if killed
Time.unixSeconds: Int                                   // UTC from the RTC
Random.bytes(_ n: Int) -> [UInt8]                       // kernel ChaCha20 DRBG
Random.uint64() -> UInt64
Random.fill(_ buffer: UnsafeMutableRawBufferPointer)
bootInfo() throws(SysError) -> BootInfo                 // size and SHA-256 of the kernel and rootfs that booted
systemInfo() -> SysInfo                                 // (gui programs) counters + RTC date/time
```

`SysInfo` (all `UInt64`): `ticks totalFrames usedFrames heapBytes heapBlocks
tasks processes windows cpuCount compositorFrames year month day hour minute
second busy0...busy7`. Programs without `gui` can call
`syscall(SyscallNumber.sysinfo, ptr)` themselves (see `user/js/host.swift`).

### GPU (virtio-gpu 3D, Venus)

The machine's 3D virtio-gpu (`./run.sh --venus` on a Venus host) as a fd
(VENUS_ROADMAP.md VK4; ABI in `abi/gpucalls.swift`). One per process;
`lib/venus` (`VenusWifferTransport`, VK6) is the usual user.

```swift
final class GPU { let fd: Int }
GPU.open() throws(SysError) -> GPU                       // ENODEV: no 3D GPU; EBUSY: already open
gpu.info() throws(SysError) -> GPUDeviceInfo             // features, hostVisibleSize/Free, capsetMask, limits
gpu.capset(id: UInt32, version: UInt32, maxBytes: Int = 4096) throws(SysError) -> [UInt8]   // ENOENT: none
gpu.createContext(capsetID: UInt32, ringCount: UInt32) throws(SysError) -> UInt32          // handle
gpu.destroyContext(_ ctx: UInt32) -> Int                 // also closes the context's blobs
gpu.submit(context: UInt32, _ bytes: [UInt8], fenceRing: UInt32? = nil) throws(SysError) -> UInt64  // fence seq or 0
gpu.createBlob(context: UInt32, memory: UInt32, flags: UInt32, size: Int,
               blobID: UInt64 = 0) throws(SysError) -> GPUBlobInfo   // handle, resourceID, size, mapInfo
gpu.mapBlob(_ handle: UInt32) throws(SysError) -> UnsafeMutableRawPointer   // RW, NX, stable
gpu.unmapBlob(_ handle: UInt32) -> Int
gpu.closeBlob(_ handle: UInt32) -> Int
gpu.waitFence(context: UInt32, ring: UInt32, seq: UInt64,
              timeoutNanoseconds: UInt64) throws(SysError) -> Bool   // false: timed out
gpu.file: File                                           // for wait(): readable when an armed fence signals
gpu.close() -> Int
Time.nanoseconds: UInt64                                 // clock_ns: monotonic, all CPUs
```

- Blobs: `memory` is `GPUBlobMemory.host3D` (the only kind accepted);
  `flags` `GPUBlobFlags.mappable` (1), `.shareable` (2), `.crossDevice` (4).
  A mappable blob is placed in the host-visible region at create; `mapBlob`
  maps it with the caching `mapInfo` names (`GPUMapInfo.cached` → write-back).
  Venus shared memory is exactly `host3D`, `mappable`, blob id 0.
- Fences: `fenceRing` fences the submit on that ring_idx of the context
  (`ringCount` of them). Ring 0 is the host's CPU timeline (signals when the
  host has consumed the submit); fence other rings only once the host has
  bound them (Venus: a VkQueue with that ring), or the fence never signals.
  `waitFence(..., timeoutNanoseconds: 0)` checks without blocking and arms
  the fence: `wait` on `gpu.file` turns readable when it signals.
- Limits per process (`GPULimit`): 4 contexts, 256 blobs, 256 MiB of
  mappable blobs, 1 GiB of blobs, 64 KiB per submit, 8 fences in flight
  (`EMFILE`, `ENOMEM`, `E2BIG`, `EAGAIN`). Closing the fd (or exiting, or
  being killed) destroys everything.

### Sockets (IPv4: TCP, UDP, ICMP echo)

Addresses are `UInt32` in host order (`10.0.2.2` = `0x0A00_0202`).

```swift
IPv4.parse("10.0.2.2") -> UInt32?;  IPv4.string(ip) -> String
Socket.tcp(nonBlocking: Bool = false) throws(SysError) -> Socket   // also .udp(), .icmp()
s.connect(ip, port) throws(SysError)                 // blocking: until connected
s.connectStart(ip, port) throws(SysError) -> Bool    // non-blocking: false = in progress;
                                                     //   wait writable, then check s.pendingError
s.bind(port:), s.listen(backlog: 8), s.accept() -> (Socket, SocketAddress)   // all throw
s.send(_ bytes: [UInt8], to: ip = 0, port: 0) -> Int // bytes sent or -errno; ip 0 = connected peer
s.sendAll(_ bytes: [UInt8]) -> Int                   // blocking sockets
s.receive(max: 65536) throws(SysError) -> [UInt8]    // empty = end of stream; EAGAIN if non-blocking + empty
s.receiveFrom(max:) throws(SysError) -> ([UInt8], SocketAddress)
s.shutdown(SocketShutdown.write)                     // half close (FIN)
s.close()
s.nonBlocking, s.noDelay                             // get/set (Bool)
s.pendingError /* positive errno, 0 none */, s.isConnected, s.available
s.localAddress, s.peerAddress                        // (ip: UInt32, port: UInt16)
s.file                                               // as a File (read/write/wait)
```

`SocketAddress { ip, port, ttl /* ICMP replies */, reserved }`. Limits: 32
sockets per process, 96 system-wide, UDP payload ≤ 1472 bytes, TCP buffers
128 KiB receive / 64 KiB send. ICMP sockets send an 8-byte echo header
(type 8, code 0; the kernel fills the checksum and identifier) plus data.

### DNS

```swift
DNS.resolve(_ name: String, server: UInt32 = 0, port: UInt16 = 53, nonBlocking: Bool = false)
    throws(SysError) -> DNSAnswer        // addresses: [UInt32], aliases: [String], cached: Bool
```

An IPv4 literal answers itself. Errors: `ENOENT` (no such name), `ENODATA`,
`ETIMEDOUT`, `EIO`, `ELOOP`, `ENETDOWN`. With `nonBlocking`, `EAGAIN` while
the query runs: call again later (the kernel keeps the answer ~10 s).

### TCP client example

```swift
let ip = try DNS.resolve("example.com").addresses[0]
let s = try Socket.tcp()
try s.connect(ip, 80)
s.sendAll(Array("GET / HTTP/1.0\r\nHost: example.com\r\n\r\n".utf8))
while true {
    let chunk = try s.receive()
    if chunk.isEmpty { break }
    File.stdout.writeAll(chunk)
}
s.close()
```

For real HTTP(S) use `lib/fetch` (section 7); `user/fetch/main.swift` is
the reference client, `user/nc` the raw-socket one.

### Assembly hooks (user/libwiffer/asm.swift)

`wiffer_syscall(n, a1...a6)`, `wiffer_rdtsc()`, `wiffer_pause()`,
`wiffer_font_data() -> UnsafePointer<UInt8>?`/`wiffer_font_size()` (Spleen 8x16 PSF, dropped by the
linker if unused), `wiffer_fault_*` (deliberate faults for `/bin/crash`).
They are `@_extern(c, ...)` Swift declarations of the functions in `start.S`/`font.S`
(build with `-enable-experimental-feature Extern`); the tree has no C header for them.
From Swift: `syscall(_ n: UInt64, _ a1: UInt64 = 0, ...) -> Int`.

---

## 5. GUI programs

List `gui` in `user/<prog>/LIBS`. That brings in `lib/gui` (widgets),
`surface.swift`/`psf.swift` (drawing, font) and libwiffer's `App`/`AppWindow`.

### The App loop

```swift
let app = App(title: "Clock", width: 256, height: 112)!   // nil if no window; hiDPI: true for full resolution
app.onPaint = { s in /* draw the background on Surface s */ }
let b = app.ui.button("Quit", frame: Rect(8, 8, 80, 24)) { app.quit() }
let field = app.ui.textField(frame: Rect(8, 40, 200, 24), text: "")
field.onSubmit = { text in ... }
app.tickInterval = 1000                // ms; nil = no ticks
app.onTick = { now in app.requestPaint() }
Process.exit(app.run())                // returns the exit code
```

`App` members:

| Member | Meaning |
|---|---|
| `window: AppWindow`, `ui: Container`, `theme: GUITheme` | |
| `onPaint: ((Surface) -> Void)?` | Custom painting before widgets, on full repaints. |
| `onEvent: ((GUIEvent) -> Bool)?` | Sees every event first; return `true` to consume. |
| `onResize: ((Int, Int) -> Void)?` | After the new buffer is adopted. |
| `onClose: (() -> Bool)?` | Return `true` to allow closing (default: quit). |
| `onTick`, `tickInterval` | Periodic callback. |
| `requestPaint()` | Full repaint at the next opportunity (otherwise only dirty widgets redraw). |
| `quit(_ code: Int32 = 0)` | Leave `run()`. |
| `watch(fd:events:_ handler: (Int16) -> Void)` | Wake for a socket/pipe beside the window. |
| `dynamicWaits`, `onDynamicReady` | Fds that change per iteration (the browser's sockets). |
| `nextTimeout: (() -> Int?)?`, `onIdle` | Extra wake-up deadline; runs after every wait. |

`run()` is one `wait` per iteration with the right timeout; nothing busy-waits.

### AppWindow (lower level)

```swift
AppWindow.create(title:width:height:hiDPI: false) -> AppWindow?   // size may be clamped: read .width/.height
w.surface: Surface      // over the window's pixel buffer (0x00RRGGBB), at w.scale
w.width, w.height       // logical; w.pixelWidth, w.pixelHeight, w.scale: the buffer in device pixels
w.setHiDPI(_ on: Bool) -> Bool                        // buffer at the display's scale / back to 1x
w.present(_ r: Rect? = nil)                           // tell the compositor what changed (logical rect)
w.presentPixels(_ r: Rect?)                           // the same in buffer (device) pixels
w.readEvents(max: 64) -> [GUIEvent]                   // never blocks; wait() on w.fd to sleep
w.adoptResize() -> Bool                               // after .resize: surface is REPLACED
w.resize(width:height:) -> Bool, w.setTitle(_:), w.close(), w.fd
GUIFont.spleen: PSFFont?                              // the 8x16 font every program carries
```

Window rules (kernel side): max 8 windows per process, max 4096 buffer px per side,
title ≤ 128 bytes. A `.close` event asks politely: close the fd to agree; a
second close request while the first is unread kills the process. Motion
events are coalesced.

### Events

```swift
enum GUIEvent { case key(GUIKeyEvent), mouse(x:y:buttons:wheel:), resize(width:height:), focus(Bool), close }
struct GUIKeyEvent { code: Int; ctrl, alt, shift, meta: Bool
                     var character: UInt32?   // printable, no shortcut modifiers
                     func isCtrl(_ letter: UInt8) -> Bool
                     static enter 0x0D, escape 0x1B, tab 0x09, backspace 0x08 }
```

Key codes: characters are their byte value (Ctrl-letters are control codes
with `ctrl` set); others are `WinKey.up/down/left/right/home/end/pageUp/
pageDown/insert/delete` (`0x100...`) and `WinKey.function + n` for F1–F12.
Mouse `buttons` are `WinButton.left 1 / right 2 / middle 4`; `wheel` is
notches, positive = scroll up.

### Display scaling (high DPI)

The screen has an integer scale (1, 2 or 3: device pixels per logical
pixel); the desktop, windows and events are laid out in logical pixels.
A program needs nothing to work at any scale: its window buffer is 1x and
the compositor enlarges it (each pixel a 2x2 block at 2x). To draw at full
resolution (TrueType text, images, Vulkan frames), ask for a buffer at the
display's scale:

```swift
let app = App(title: "Spin", width: 480, height: 360, hiDPI: true)!   // or AppWindow.create(..., hiDPI: true)
app.window.width, app.window.height     // logical, as always (480x360)
app.window.scale                        // 2 on a 2x screen (1 on a 1x one, or if refused)
app.window.pixelWidth, .pixelHeight     // 960x720: the buffer in device pixels
let s = app.window.surface              // a Surface at scale 2: its API is still logical,
                                        // s.pixels/s.stride are device pixels
```

Events, `width`/`height` and `present(_:)` stay logical (libwiffer converts:
mouse positions round down, so they lose sub-logical precision). Write
device pixels through `surface.pixels` and show them with `presentPixels`.
The scale follows the display: when it changes, a resize event arrives
(same logical size) and `adoptResize()` (App does it) maps a buffer at the
new scale; repaint everything. `Surface` and `blit` handle scale: see below.
The kernel side and the policy (how the scale is chosen, the `scale`
command) are described in `display_scale.swift`.

### Drawing: Surface, Point, Rect, PSFFont

```swift
Point(x, y), Rect(x, y, w, h)   // also labelled inits; Rect.empty
rect.isEmpty maxX maxY origin area contains(_:) intersects intersection union offsetBy(dx:dy:)

final class Surface {           // pixels 0x00RRGGBB
  init(width:height:color:scale: 1)              // owned offscreen buffer, width x height logical
  init(wrapping:width:height:stride:scale: 1)    // width/height logical, stride in device pixels
  init(wrapping:pixelWidth:pixelHeight:stride:scale:)   // logical size = device size / scale
  width height bounds           // logical
  scale pixelWidth pixelHeight stride pixels      // device pixels (scale per logical pixel)
  setScale(_ s), deviceRect(_ r) -> Rect, devicePixel(x, y) -> UInt32?
  setClip(_ r: Rect?), withClip(_ r) { ... }
  pixel(x, y) -> UInt32?, plot(x, y, c)
  fill(_ r: Rect, _ c), fill(_ c), hline(x:y:w:_:), vline(x:y:h:_:), frame(_ r, _ c)
  blit(from: Surface, src: Rect, to: Point)
  drawSprite(_ s: Sprite, at:ink:paper:), drawBits(...)
  drawGlyph(codepoint:font:at:fg:bg:)
  drawText(_ text, font:, at:, fg:, bg: UInt32?) -> Point     // returns the pen position
  line(from:to:_:), fillEllipse(_:_:), drawTextCentered(_:font:in:fg:bg:)   // lib/gui
}
struct PSFFont { height; width (8); glyph(_ cp: UInt32) -> Int; bitmap(_ g: Int) -> UnsafePointer<UInt8>
                 textWidth(_ s: String) -> Int }
```

Every coordinate a primitive takes is logical; at scale 2 a 1-px line is
2 device pixels and a glyph is pixel-doubled. `blit` between surfaces of
different scales resamples (nearest neighbour). `pixel(x, y)` reads the
top-left device pixel of a logical pixel.

The console font is monospace: one cell is `guiCellWidth` (8) px wide, 16
high. For proportional antialiased TrueType text use `lib/font`.

### Widgets (lib/gui)

```swift
final class Container {               // app.ui
  theme: GUITheme
  add<W: Widget>(_ w: W) -> W, remove(_:)
  label(_ text:, x:, y:, width: Int? = nil) -> Label
  button(_ title:, frame:, onClick:) -> Button
  textField(frame:, text: "") -> TextField
  setFocus(_:), focusNext(reverse:), handle(_ e: GUIEvent)
  render(into: Surface) -> Rect       // damage; App calls this
  invalidateAll()
}
class Widget { frame visible enabled hasFocus hover needsDraw
               var focusable: Bool { false }
               func draw(_ s: Surface, _ theme: GUITheme)
               func mouseDown(_:), mouseMove(_:buttons:), mouseUp(_:), mouseWheel(_:delta:)
               func key(_ k: GUIKeyEvent) -> Bool, focusChanged(), tick(_:), nextTick(_:) -> Int?
               func invalidate() }
Label:     text, color, background, alignment (GUIAlignment .left/.center/.right)
Button:    title, onClick, click()
TextField: text, placeholder, maxLength, readOnly, secure, onSubmit, onChange, onCancel,
           selectAll(), selectedText, setCursor(_:extend:)    // Ctrl-C/X/V via guiClipboard
ScrollView(frame:contentWidth:contentHeight:): drawContent: (Surface, Rect /*viewport*/, Point /*scroll*/) -> Void,
           onScroll, scrollTo(x:y:), scrollBy(dx:dy:), ensureVisible(_:), viewport, scrollX/scrollY
```

Custom widgets subclass `Widget`, set `needsDraw = true` (or call
`invalidate()`) when they change, and draw only inside `frame`.
`GUITheme` holds the palette (`background text accent selection
buttonFace ...`, all `0x00RRGGBB`) and `font`. Examples: `user/clock`
(custom painting + ticks), `user/wintest` (widgets), `user/sysmon`,
`user/browse` (everything).

---

## 6. Syscall ABI

`syscall` instruction: number in `rax`, arguments in `rdi rsi rdx r10 r8 r9`,
result in `rax`; `-4095...-1` is `-errno`. `rcx`, `r11` clobbered. Strings and
paths are `(pointer, length)` pairs, **not** NUL-terminated. Unimplemented
numbers return `-ENOSYS`. This is Wiffer's own table, not Linux's.

| # | Name | Arguments → result |
|---|---|---|
| 0 | exit | code → never returns |
| 1 | yield | |
| 2 | debugWrite | buf, len → len (serial port) |
| 3 | getpid | → pid |
| 4 | sleep | ms → 0 / -EINTR (10 ms tick; 0 yields) |
| 5 | now | → ms since boot |
| 6 | spawn | path, pathLen, argv (NUL-separated blob), argvLen, fds (0 = inherit, else ptr to 3×Int64, -1 = none) → pid |
| 7 | waitpid | pid (-1 any), statusOut (Int64*, 0 = don't), flags (`WaitFlag.noHang`) → pid / 0 / -ECHILD |
| 8 | kill | pid → 0 / -ESRCH |
| 10 | map | hint (0 = any), len, prot → address |
| 11 | unmap | addr, len |
| 12 | protect | addr, len, prot |
| 20 | open | path, pathLen, OpenFlags → fd |
| 21 | close | fd |
| 22 | read | fd, buf, len → bytes (0 = EOF) |
| 23 | write | fd, buf, len → bytes |
| 24 | seek | fd, offset, whence → position |
| 25 | stat | path, pathLen, StatInfo* |
| 26 | readdir | fd, buf, len → bytes of DirRecords (0 = end) |
| 27 | mkdir | path, pathLen |
| 28 | unlink | path, pathLen |
| 29 | rename | from, fromLen, to, toLen |
| 30 | getcwd | buf, len → length / -ERANGE |
| 31 | chdir | path, pathLen |
| 32 | dup2 | old, new → new |
| 33 | pipe | out (2×Int64: read, write) |
| 34 | wait | WaitFD*, count, timeoutMs → # ready |
| 35 | consoleMode | fd, mode (UInt64.max = query) → old mode |
| 36 | fstat | fd, StatInfo* |
| 37 | sync | → 0 / -EIO (every mounted disk) |
| 38 | fsSpace | path, pathLen, FSSpace* |
| 39 | bootInfo | BootInfo* → 0 / -ENODEV (the first call hashes both files: seconds without KVM) |
| 40 | winCreate | width, height, title, titleLen, WinInfo* → fd |
| 41 | winPresent | fd, x, y, w, h (w or h ≤ 0 = all) |
| 42 | winResize | fd, w, h (0,0 = adopt current), WinInfo* |
| 43 | winSetTitle | fd, title, titleLen |
| 44 | sysinfo | SysInfo* |
| 45 | winSetScale | fd, mode (`WinScaleMode` display 0 / fixed1 1), WinInfo* |
| 50 | socket | SocketKind (tcp 1, udp 2, icmp 3), SocketFlag (nonBlocking 1) → fd |
| 51 | connect | fd, ip, port |
| 52 | bind | fd, port |
| 53 | listen | fd, backlog |
| 54 | accept | fd, SocketAddress* (0 = don't) → fd |
| 55 | sendTo | fd, buf, len, ip (0 = peer), port → bytes |
| 56 | recvFrom | fd, buf, len, SocketAddress* → bytes |
| 57 | shutdown | fd, SocketShutdown (read 1, write 2, both 3) |
| 58 | socketControl | fd, op (SocketControl), value (UInt64.max = query) → old value |
| 59 | resolve | name, nameLen, out, outLen, options (server ip<<16\|port in bits 0–47; `ResolveOption.nonBlocking` = 1<<48) → bytes (ResolveRecord) |
| 60 | getrandom | buf, len (≤ 65536), flags (0) → len |
| 61 | time | → Unix seconds |
| 70 | gpuOpen | → fd / -ENODEV / -EBUSY |
| 71 | gpuInfo | fd, GPUDeviceInfo* |
| 72 | gpuCapset | fd, id, version, buf, len (≤ 64 KiB) → bytes / -ENOENT |
| 73 | gpuContextCreate | fd, capsetID (≤ 255), ringCount (1–64) → ctx handle |
| 74 | gpuContextDestroy | fd, ctx (its blobs go too) |
| 75 | gpuSubmit | fd, ctx, buf, len (×4, ≤ 64 KiB), fenceRing (`GPUFenceRing.none` = UInt64.max) → fence seq / 0 |
| 76 | gpuBlobCreate | fd, GPUBlobRequest* (in: context, memory, flags, size, blobID; out: handle, resourceID, mapInfo, blobSize) → handle |
| 77 | gpuBlobMap | fd, blob → address |
| 78 | gpuBlobUnmap | fd, blob |
| 79 | gpuBlobClose | fd, blob |
| 80 | gpuFenceWait | fd, ctx, ring, seq, timeoutNs (0 = check + arm; UInt64.max = forever) → 0 / -ETIMEDOUT / -EINTR |
| 81 | clockNanoseconds | → ns since boot (monotonic) |
| 99 | testWaitIRQs | kernel selftests only |

Non-blocking sockets return `-EAGAIN` (connect: `-EINPROGRESS`). A kill ends
any blocking call with `-EINTR`.

**Structs** (all little-endian):

* `StatInfo { size, kind, modified: UInt64 }` — `StatKind` file 1, directory 2, device 3; `modified` in 100 Hz ticks.
* `FSSpace { total, free, clusterSize, onDisk: UInt64 }`: bytes; `onDisk` 1 for a mounted disk, 0 for RAM (then the machine's memory).
* `BootInfo { kernelSize, rootfsSize: UInt64; kernelHash, rootfsHash: 32 bytes each }` (80 bytes; SHA-256).
* `DirRecord`: kind (u8), name length (u8), 6 zero bytes, size (u64), name, padded to 8 bytes. Header 16.
* `WaitFD { fd: Int32, events: Int16, revents: Int16 }` (8 bytes).
* `WinInfo { address: UInt64, width, height, stride, scale: Int32 }` — pixels XRGB8888, `stride` pixels per row; `scale` = buffer pixels per logical pixel (1 unless win_set_scale asked for the display's). Every size and position in the window ABI (WinInfo, present, resize, events) is in buffer pixels.
* `WinEvent { kind: UInt16, mods: UInt16, a, b, c: Int32 }` (16 bytes; read whole records). Kinds: key 1 (a = code, mods = `WinMod` ctrl 1/alt 2/shift 4/meta 8), mouse 2 (a, b = position; mods = buttons; c = wheel), resize 3 (a, b = new size; c = its scale), focus 4 (a = 1/0), close 5.
* `SocketAddress { ip: UInt32, port: UInt16, ttl: UInt8, reserved: UInt8 }`.
* `GPUDeviceInfo { features, hostVisibleSize, hostVisibleFree, capsetMask, maxSubmit, maxMappedBytes, interrupts: UInt64 }` (56 bytes).
* `GPUBlobRequest { context, memory, flags, reserved: UInt32; size, blobID: UInt64; handle, resourceID, mapInfo, reserved2: UInt32; blobSize: UInt64 }` (48 bytes).
* `ResolveRecord`: header (count, cached, aliasCount, 0), `count` × u32 addresses, then NUL-terminated aliases. `maxSize` 4096.

**Errno**: EPERM 1, ENOENT 2, ESRCH 3, EINTR 4, EIO 5, E2BIG 7, ENOEXEC 8,
EBADF 9, ECHILD 10, EAGAIN 11, ENOMEM 12, EACCES 13, EFAULT 14, EBUSY 16,
EEXIST 17, EXDEV 18, ENODEV 19, ENOTDIR 20, EISDIR 21, EINVAL 22, EMFILE 24,
ENOTTY 25, ENOSPC 28, ESPIPE 29, EPIPE 32, ERANGE 34, ENAMETOOLONG 36,
ENOSYS 38, ENOTEMPTY 39. Network (`NetErrno`): ELOOP 40, ENODATA 61,
ENOTSOCK 88, EDESTADDRREQ 89, EMSGSIZE 90, EPROTOTYPE 91, EOPNOTSUPP 95,
EADDRINUSE 98, EADDRNOTAVAIL 99, ENETDOWN 100, ENETUNREACH 101,
ECONNABORTED 103, ECONNRESET 104, ENOBUFS 105, EISCONN 106, ENOTCONN 107,
ETIMEDOUT 110, ECONNREFUSED 111, EHOSTUNREACH 113, EALREADY 114,
EINPROGRESS 115.

**Address space** (`UserLayout`): image at `0x100_0000_0000`; `map()` from
`0x4000_0000_0000`; stack top `0x7F80_0000_0000`, 1 MiB (`stackSize`), 64 KiB
guard below that `map()` never uses. A `PT_GNU_STACK` program header with a
bigger p_memsz gets that much stack, up to 256 MiB (`maxStackSize`); pages
are allocated as they are touched, for .bss too. (`user/user.ld` has the
header with p_memsz 0. ld.lld ignores `-z stack-size` when the linker
script lists the program headers.) Spawn args ≤ 32,768 and ≤ 2 MiB with
their NULs; they are at the top of the stack, which grows by what they take
beyond 64 KiB. The initial stack is SysV (argc, argv,
NULL, envp, NULL, auxv); `_start` calls `wiffer_init`, then `main`, then
`wiffer_exit`.

### Adding a syscall

1. Number and contract (doc comment) in `abi/syscalls.swift` or
   `abi/netcalls.swift` (both compile into kernel and programs; names must
   be unique across both).
2. Kernel handler: dispatch in `syscall.swift`; files in `sysfile.swift`,
   network in `sysnet.swift`, windows in `window_user.swift`, the GPU in
   `gpu_user.swift` (`abi/gpucalls.swift`).
3. Swift wrapper in `user/libwiffer/` (throwing via `checked`).
4. Document it here (section 4 and the table above).

---

## 7. Library catalogue (`lib/`)

Each library is a directory of Swift files with an optional `DEPS`. Add one
to a program with `LIBS`; dependencies come along. Every library is
I/O-free: the caller owns sockets, clocks (`now` as Unix seconds or ms) and
randomness (a `random: (Int) -> [UInt8]` closure; pass `{ Random.bytes($0) }`).

| Lib | Deps | Purpose |
|---|---|---|
| bytes | — | `ByteReader` (bounds-checked BE/LE reads), `fnv1a64` |
| text | — | Charset detection and decoding (UTF-8, UTF-16, windows-1252) |
| url | — | WHATWG URL parser, percent/form encoding |
| inflate | — | DEFLATE / zlib / gzip, streaming |
| xml | — | Small hostile-input XML parser |
| raster | — | Antialiased path fill, stroke, dash; `rasterSin/Cos/Atan2/Acos` |
| crypto | bytes | SHA-2, HMAC/HKDF, AES-GCM, ChaCha20-Poly1305, X25519, P-256/384, RSA verify, DRBG |
| x509 | bytes crypto | ASN.1 DER, certificates, path validation, root store |
| tls | x509 | TLS 1.3 / 1.2 client state machine |
| http | url | HTTP/1.1 response parser, request builder, cookies, cache, pool, redirects |
| fetch | tls http inflate url | One HTTP(S) exchange: request → events, TLS + decoding glued |
| dns | bytes | Host-test only (tests the kernel's `net_dns.swift`) |
| libm | — | Host-test only (tests libwiffer's `libm.swift` against the host's `fma` and `fmod`) |
| font | bytes | TrueType reader, rasterizer, glyph cache, text runs, line breaking, font registry |
| image | inflate bytes svg | PNG, GIF (first frame), JPEG, WebP (lossless, lossy, alpha; first frame), SVG → `ImageBitmap`; scaling, blending |
| svg | xml raster css | SVG DOM, CSS styling, renderer |
| css | — | Tokenizer, parser, selectors, cascade, computed style, media queries, UA sheet |
| html | — | WHATWG HTML parser, DOM with checked mutation, mutation observers, shadow DOM, serializer |
| layout | html css font image | Box tree, block/inline/flex/table layout, paint to XRGB, hit test, incremental restyle |
| gui | — (+ surface/psf) | Widget kit (section 5) |
| spirv | — | SPIR-V 1.3 module builder (Vulkan 1.1) and the demo shaders |
| js | — | ECMAScript engine: parser, bytecode VM, GC, built-ins, Intl, Temporal, modules |
| js-dom | js html css layout url | DOM bindings for a page (`JSDOMPage`) |
| js-web | js js-dom url text | URL, TextEncoder/Decoder, Blob, FormData, fetch, XHR, CORS |
| browser | url http text inflate html css font image layout tls js js-dom js-web | Page loader, HTTP transport, forms, history, scripts, built-in pages |
| venus | — | Venus (Vulkan over virtio-gpu): generated command encoders and reply decoders for the VK6/VK7 subset, and the runtime (`VenusContext`: ring, replies, object ids) over a `VenusTransport` |
| vk | venus gui | A Swift-native Vulkan subset over Venus: instance, device and queue, memory, buffers, images, descriptors, compute and graphics pipelines (dynamic rendering), command buffers, fences and semaphores; `VKWindowPresenter` (frames into a window by readback) |
| usb | — | USB host logic for the kernel's xHCI driver: descriptors, SETUP packets, HID report parser and pointer/keyboard reports, xHCI TRBs, rings and contexts, Bulk-Only/SCSI, hubs |
| asm | — | x86-64 assembler (SH2): AT&T reader for what `cpu.S`, `start.S` and `font.S` use, encoder, branch relaxation, ELF64 relocatable writer and reader |
| wld | — | Static ELF64 x86-64 linker (SELF_HOST_ROADMAP SH3): objects and ar archives, linker-script subset, `--gc-sections`, R_X86_64_* relocations, the entry-point SIMD check. Host driver `tools/wld` |
| swallow | — | Swallow, our Swift compiler, first part: source to checked trees, on the vendored swift-syntax |
| nativesil | — | SIL as Swift objects, with the API that Swift's own optimizer is written for |
| silgen | swallow nativesil | Checked trees to raw SIL |
| siltext | — | Reader and printer for SIL as text |
| silload | siltext nativesil | SIL text to `nativesil`, and its verifier |
| silopt | silload | The passes: Swift's own optimizer, vendored, and ours |
| sillower | nativesil codegen | SIL to the back end's IR: type layouts, calling convention, metadata |
| codegen | asm | Machine-code back end: SSA IR to an x86-64 object |
| build | crypto | build.sh's logic (SH12): manifests, command lines, job graph, scheduler, cache keys, `rootfs.tar`. Drivers: `/bin/wbuild`, `tools/wbuild` |

### bytes

```swift
var r = ByteReader(bytes, from: 0, count: nil)
r.u8() / u16() / u24() / u32() / u64() / u16le() / u32le()   // nil past the end
r.bytes(n) -> [UInt8]?, r.sub(n) -> ByteReader?, r.skip(n) -> Bool, r.seek(to) -> Bool
r.remaining, r.atEnd, r.ok                                   // once failed, stays failed
```

### text

```swift
charsetDetectEncoding(contentType: [UInt8]?, body: [UInt8]) -> TextDetection   // header, BOM, <meta> prescan, UTF-8
charsetDecodeDocument(contentType:body:) -> (scalars: [UInt32], detection: TextDetection)
charsetEncodingForLabel(_ label: String) -> TextEncoding?
charsetDecode(_ bytes, _ encoding) -> [UInt32]; charsetDecodeToUTF8(...) -> [UInt8]
charsetEncodeUTF8(_ scalars) -> [UInt8]; charsetAppendUTF8(cp, to: &out)
```

### url

```swift
let u = try URLRecord.parse(Array("../a?b#c".utf8), base: baseRecord)   // throws(URLError)
u.href, .origin, .protocol, .host, .pathname, .search, .hash, ...
urlPercentEncode(bytes, URLEncodeSet), urlPercentDecode(bytes)
urlFormEncode([URLFormPair]) / urlFormDecode(bytes)
```

No IDNA (non-ASCII hosts throw `.nonASCIIHost`), no setters.

### inflate

```swift
var z = Inflater(format: .auto, maxOutput: 64 << 20)   // .auto / .zlib / .gzip / .raw
try z.feed(chunk); let out = z.take(); try z.finish(); z.isDone
let all = try inflateBytes(data, format: .auto, maxOutput: n)   // throws(InflateError)
```

### xml

```swift
let doc = xmlParse(bytesOrString, limits: XMLLimits())   // never fails; doc.wellFormed
// XMLNode: kind (.element/.text), name, localName, namespace, attributes, children, parent, text ([UInt8])
```

No DTD processing, no external entities.

### raster

`RasterPath` (move/line/quad/cubic/close), `RasterTransform`,
`rasterFill(path, rule:clip:...)` (coverage per row), `rasterFillMask`,
`rasterStroke(path, RasterStrokeStyle)` → a fillable path (caps, joins,
miter), `rasterDash(path, dashes, offset:)`. Fill rules `.nonZero`/`.evenOdd`.

### crypto

```swift
SHA256.hash(bytes); var h = SHA384(); h.update(x); h.finalize()     // finalize is non-mutating
HMAC<SHA256>.mac(key:message:); HKDF<SHA256>.extract(salt:ikm:) / .expand(prk:info:length:)
AESGCM(key:)!.seal(nonce:aad:plaintext:) -> ct||tag; .open(nonce:aad:ciphertextAndTag:) -> [UInt8]?
ChaCha20Poly1305(key:)!   // same CryptoAEAD API; ChaCha20.xor, Poly1305
X25519.publicKey(privateKey:); X25519.sharedSecret(privateKey:peerPublicKey:)
P256/P384.verify(publicKey:digest:derSignature:); .sharedSecret(...); .publicKey(privateKey:)
RSAPublicKey(modulus:exponent:)?.verifyPKCS1v15(signature:digest:hash:) / .verifyPSS(...)
var rng = ChaChaDRBG(seed:); rng.generate(n); rng.fill(buf)
cryptoEqual(a, b)   // constant-time compare
```

Verification only for RSA/ECDSA (no signing). Constant-time is a goal, not a
guarantee (AES is table-based).

### x509

```swift
let roots = X509TrustStore(concatenatedDER: try File.open("/etc/roots.der").readAll())
let path = try X509Validator.validate(chain: serverCertsDER, hostname: "example.com",
                                      now: Time.unixSeconds, roots: roots)   // throws(X509Error)
let cert = try X509Certificate(der: bytes)   // subject, issuer, notBefore/After, dnsNames, publicKey, ...
var r = ASN1Reader(der); r.next() -> ASN1Element?
```

No revocation, no policy checks. Hostname matching uses SAN only (no CN).

### tls

```swift
var cfg = TLSClientConfig(serverName: "example.com", trust: .roots(roots), now: Time.unixSeconds)
let tls = TLSClient(config: cfg, random: { Random.bytes($0) })
tls.start()                                        // ClientHello queued
// loop: send tls.takeOutput(); feed received bytes with tls.feed(got)
//       (EOF: tls.transportClosed()); tls.write(appData); tls.read() -> decrypted
// tls.state: .idle/.handshaking/.connected/.closed/.failed; tls.error; tls.close()
```

TLS 1.3: AES-GCM and ChaCha20-Poly1305 suites, X25519 (P-256/384 after
HRR), ECDSA and RSA-PSS, SNI, ALPN. TLS 1.2 fallback for servers without
1.3: ECDHE (X25519, P-256, P-384) with ECDSA or RSA (PKCS#1 v1.5 or PSS)
ServerKeyExchange signatures, AES-128/256-GCM and ChaCha20-Poly1305,
extended master secret (used when the server has it), renegotiation_info
(renegotiation refused), and the RFC 8446 downgrade sentinel enforced. 1.2
is offered iff `cfg.cipherSuites` lists a 1.2 suite (the default; list only
0x13xx suites for 1.3-only). After the handshake: `tls.protocolVersion`
(`TLSConst.tls13` / `.tls12`), `tls.cipherSuite` (`TLSCipherSuite.name(_:)`),
`tls.keyExchangeGroup`, `tls.signatureScheme`, `tls.extendedMasterSecret`.
No resumption, 0-RTT, client certs, CBC or static-RSA key exchange.

### http

State machines with no I/O; callers pass `now` (Unix seconds).

```swift
var p = HTTPResponseParser(requestMethod: Array("GET".utf8))
var ev: [HTTPParseEvent] = []
p.feed(bytes, &ev); p.finish(&ev)       // .head(HTTPResponseHead), .body(raw), .trailers, .complete(keepAlive:), .error
httpBuildRequest(method:url:headers:...) -> [UInt8]
var jar = HTTPCookieJar(); jar.setCookie(sc, from: url, now: now); jar.cookieHeader(for: url, now: now)
HTTPCache, HTTPConnectionPool (acquire/release/remove), httpRedirectDecision(...), httpParseDate(_:)
```

### fetch

The easiest way to do HTTP or HTTPS from a program (see `user/fetch`):

```swift
var ex = FetchExchange(url: url, tls: tlsConfigOrNil, random: { Random.bytes($0) })
ex.start()
// loop: socket.sendAll(ex.takeOutput())
//       let wire = try socket.receive()
//       for e in (wire.isEmpty ? ex.receiveEOF() : ex.receive(wire)) {
//           .head(h) / .body(decodedBytes) / .complete(keepAlive:) / .failed(message)
//       }
fetchEndpoint(url) -> FetchEndpoint?    // host, port, TLS or not
fetchRedirect(head, method:url:redirectsSoFar:), fetchFollow(decision, headers:body:)
```

### font

```swift
let registry = FontRegistry()                       // CSS family/weight/style -> faces, synthetic bold/italic
for b in fontBundled {                              // the DejaVu files in rootfs/fonts
    let d = try File.open(b.path).readAll()
    _ = registry.add(d, family: b.family, generic: b.generic, bold: b.bold, italic: b.italic)
}
let engine = TextEngine(registry: registry)         // runs (1 glyph per scalar, kerning), fallback,
                                                    // measuring, line breaking
registry.face(family:weight:italic:) -> TextFont?; registry.chain(families:weight:italic:) -> FontChain
TTFont(bytes) -> TTFont?                            // TrueType (glyf) reader; hostile-input safe
textScalars(_ s: String) -> [UInt32]; textBreakOpportunities(_:)
FontRasterizer, GlyphCache, fontBlit(bitmap, into: pixels, stride:, ...)
```

Bundled faces are DejaVu Sans/Serif/Mono (`rootfs/fonts`). No ligatures or
complex-script shaping. `user/browse/main.swift` is the reference setup.

### image

```swift
let bmp = try imageDecode(bytes, maxBytes: 64 << 20)   // PNG/GIF/JPEG/WebP/SVG, sniffed; throws(ImageError)
// GIF and animated WebP: first frame. WebP: lossless, lossy key frames, ALPH alpha
// ImageBitmap: width, height, pixels [UInt32] 0xAARRGGBB straight alpha, opaque, svg
imageResample(bmp, width:height:maxBytes:) -> ImageBitmap?     // SVG re-renders sharp
imageBlend(into: dst, stride:, width:, height:, src:, x:, y:, alpha: 255)  // over an XRGB surface; alpha scales source alpha (opacity)
imageSniff(bytes) -> ImageFormat
```

### svg

```swift
let doc = SVGDocument(...)   // from xmlParse via svgConvert, or built with SVGNode(name:attributes:)
let r = svgRender(doc, width: w, height: h) -> SVGRaster?   // premultiplied RGBA
svgParsePath(d), svgParseTransform(s), svgParseLength(s), svgSniff(bytes)
```

Shapes, paths, gradients, clip paths, `use`, nested viewports. Not rendered:
text, image, pattern, mask, marker, filters.

### css

```swift
let sheet = cssParseStylesheet(source, resolveURL: nil)        // never fails; error recovery per spec
let decls = cssParseInlineStyle("color: red")
let sel = cssParseSelectorList("div > p.x")                    // [CSSComplexSelector]?
cssMatchComplex(sel, element, &budget)                         // element: any CSSElement conformer
cssParseColor(component), cssParseMediaQueryList(source), cssEvalMedia(cond, ctx)
CSSStyleResolver / CSSRuleSet: the cascade -> CSSComputedStyle (used by layout)
cssUserAgentStyleSheet()
```

`CSSElement` is the protocol a DOM conforms to for matching
(`LayoutElement` for HTML, `SVGElement` for SVG). An optional
`cssAncestorFilter` (a `CSSAncestorFilter` Bloom filter of the ancestors'
tags, ids and classes; default nil) lets the resolver skip descendant and
child selectors that need an ancestor feature that is absent. LayoutElement caches it
per element in `LayoutStyleState.filters`, cleared on class/id and child
list changes.

### html

```swift
let doc = htmlParse(bytes /* or String */, limits: HTMLParseLimits(), scripting: false) -> HTMLNode
let frag = htmlParseFragment(source, context: element)   // DocumentFragment, not inserted
// HTMLNode: kind, name (lowercase tag), namespace, attributes, attribute(_:), children,
//           parent, index, data (UTF-8), textContent, truncated (document)
// Checked mutation (HTMLDOM.swift): appendChild, insertBefore, removeChild, replaceChild,
//   setAttribute, removeAttribute, setData, cloneNode, innerHTML/outerHTML,
//   insertAdjacentHTML — all throws(HTMLDOMError), all notify observers
// Mutation observers: closures on the document (HTMLMutation.swift)
// Shadow DOM: attachShadow, slots, flatTreeChildren / flatTreeParent (HTMLShadow.swift)
```

Read `HTMLNode` fields freely, but change the tree only through the
`HTMLDOM.swift` API: the parser fields are `internal(set)` so observers and
indices stay consistent. Nothing recurses (deep trees are safe). `parent` is
`unowned(unsafe)`; the document owns every node through an arena.

### layout

```swift
let engine = LayoutEngine(document: doc, text: textEngine, viewportWidth: 800, viewportHeight: 600)
engine.resolveURL = { base.resolve($0) }
engine.styleSources                // <style>/<link> in order: fetch hrefs, then
engine.setStyleSheets(slot: i, [sheets...])
engine.setInlineSheet(sheet, for: styleElement, changed: delta)  // script-edited <style>; delta = rules that differ
engine.imageSize = { url in store.size(url) }        // nil = not known yet
engine.update()                                       // restyle / relayout as needed
engine.paint(into: px, stride: s, width: w, height: h, scrollX: 0, scrollY: y,
             images: { url in store.bitmap(url) })
engine.hitTest(x: Double, y: Double, scrollX: 0, scrollY: 0) -> LayoutHit   // page coordinates
// Incremental: noteAttributeChanged(node, name:), noteChildrenChanged(parent, added:removed:),
//              noteTextChanged(node), updateIfNeeded()
// Forced layout: rect(of:), computedStyle(of:), metrics(of:)
```

After the first layout, a document sheet that is added, removed or edited
(`<style>`/`<link>` inserted or changed, a `<link>` sheet arriving,
`setInlineSheet`) restyles only the elements its rules match, with their
subtrees, in place or by subtree rebuild. A rule matching the root element,
shadow-scoped selectors, more than 1,500 matched elements, or reordered
sources restyle everything.

Block (floats, margin collapsing, positioning), inline, flex (no `order`),
grid, tables, inline SVG, background images, `::before`/`::after`, lists.
`transform` renders its translation only (other functions are parsed and
ignored).

CSS Grid (`lib/layout/grid.swift`, properties in `lib/css/gridprops.swift`,
computed as `CSSComputedStyle.grid`): `grid`/`inline-grid`, track lists
(lengths, %, `fr`, `auto`, `min-content`, `max-content`, `minmax()`,
`fit-content()`, `repeat(N | auto-fill | auto-fit, ...)`, `[named lines]`),
`grid-template-areas`, `grid-auto-rows/columns/flow` (row, column, dense),
line placement (numbers, negative, `span`, names, area names) and the
`grid-row/column/area`, `grid-template`, `grid`, `place-*` shorthands; gaps;
`justify/align-content`, `justify/align-items`, `-self`. Not supported:
`subgrid`, `masonry`, `order`, baseline alignment, grid areas as the
containing block of absolutely positioned children (they use the grid
container), `display: contents` children (laid out as blocks). Tracks per
axis are capped (2000; `repeat()` expands to at most 1000).
`@supports (display: grid)` is true.

### spirv

SPIR-V 1.3 (Vulkan 1.1 environment) module builder, plus demo shaders built
in Swift. No glslang, no checked-in `.spv`. All names are `SPV`/`spv`
prefixed. Host tests validate every demo with `spirv-val --target-env
vulkan1.1` when it is on PATH.

```swift
let m = SPVModule()                       // memory model Logical/GLSL450 preset
m.addCapability(.shader)
let void = m.typeVoid(), u32 = m.typeUInt32()          // types/consts are deduplicated
let f = m.function(returnType: void, params: [], name: "main")   // f.id, f.params
_ = f.startBlock()                        // or newLabel() + beginBlock(l) for branch targets
let v = f.iAdd(u32, m.constU32(1), m.constU32(2))      // returns the result id
f.returnVoid(); f.end()                   // terminators: branch, branchConditional, returnVoid, returnValue, unreachable
m.addEntryPoint(.glCompute, f.id, "main", interface: [])   // 1.3: Input/Output variables only
m.addExecutionMode(f.id, .localSize, [64, 1, 1])
let words = try m.finish()                // [UInt32], throws(SPVError); spvBytes(words) -> [UInt8] (LE)
```

Module: `newId`, `decorate/memberDecorate` (+ `decorateBuiltIn/Location/Binding/Block`,
`memberColMajor`), `setName`, `glsl()` (GLSL.std.450 import), types
(`typeVoid/Bool/Int/UInt32/Int32/Float/Float32/Vector/Matrix/Array/RuntimeArray/
Struct/Pointer/Function/Image/Sampler/SampledImage`; structs are never deduplicated;
arrays take an optional `stride:` that decorates ArrayStride once), constants
(`constU32/I32/F32/Bool/Composite/Null`), `variable(pointerType, storage)` or
`variable(type, storage:, initializer:)`. Function: `localVariable` (hoisted to
the first block), `load/store/accessChain`, `compositeConstruct/Extract/Insert`,
`vectorShuffle`, int/float arithmetic, `matrixTimesVector`, `dot`, shifts and
bit ops, conversions, `compare(op, boolType, a, b)`, `logicalAnd/Or/Not`, `select`,
`phi` (pass a pre-allocated `id:` via `op(_:_:_:id:)` for back-edge values),
`selectionMerge`, `loopMerge`, `call`, `glsl(.normalize, type, args)`, image
sample/fetch/read/write/query, and the generic `op(_:_:_:)` for anything else.

Demo shaders (all entry point `main`; each returns `[UInt32]`, empty on
builder failure). This interface is a contract with lib/vk and the demos.

| Function | Stage | Interface |
|---|---|---|
| `spvComputeFillShader()` | GLCompute, local size 64x1x1 | set 0 binding 0: storage buffer `{ uint data[] }` (ArrayStride 4). Push constants `{ uint count @0; uint seed @4 }` (8 bytes). For `i = GlobalInvocationId.x < count`: `data[i] = i*3 + seed`. |
| `spvMandelbrotShader()` | GLCompute, 8x8x1 | set 0 binding 0: storage buffer `{ uint pixels[] }`. Push constants `{ uint width @0; uint height @4; float centerX @8; float centerY @12; float scale @16 (complex units per pixel); uint maxIter @20 }` (24 bytes). `pixels[y*width+x] = 0x00RRGGBB`, 0 inside the set; loop bounded by maxIter. |
| `spvTriangleVertexShader()` | Vertex | No inputs. Position and color from constant arrays indexed by `VertexIndex` (red, green, blue; positions (0,-0.5), (0.5,0.5), (-0.5,0.5)). Output location 0 `vec3` color, plus Position. |
| `spvTriangleFragmentShader()` | Fragment | Input location 0 `vec3`; output location 0 `vec4(color, 1)`. |
| `spvMeshVertexShader()` | Vertex | Inputs: location 0 `vec3` position, 1 `vec3` normal, 2 `vec3` color. Push constants `{ mat4 mvp @0; mat4 model @64 }` (ColMajor, MatrixStride 16; 128 bytes). Position = `mvp * vec4(pos, 1)`; output location 0 color; location 1 world normal `(model * vec4(n, 0)).xyz`. |
| `spvMeshFragmentShader()` | Fragment | Inputs: location 0 `vec3` color, 1 `vec3` normal. Output location 0 `vec4`: `color * (0.2 + 0.8 * max(dot(normalize(n), normalize(L)), 0))`, alpha 1, with `L = (0.4, 0.8, 0.5)`. |

Fragment shaders use `OriginUpperLeft`. Push-constant ranges: compute fill
8 bytes, Mandelbrot 24, mesh vertex 128 (stage flags must match the stage
that declares them).

### js

Embedding (full contract in the header of `lib/js/jsrealm.swift`,
`jsruntime.swift`, `jsheap.swift`, `jseventloop.swift`, `jsmodule.swift`,
`jshost.swift`, `jsconsole.swift`; the reference embedder is
`user/js/host.swift`):

```swift
var limits = JSLimits(); limits.heapBytes = 64 << 20
let rt = JSRuntime(limits: limits)
rt.interruptHandler = { realm in tooLong }            // true = terminate (uncatchable)
let realm = rt.makeRealm()
realm.seedRandom(Random.uint64()); realm.nowMs = { wallClockMs }
switch realm.evaluate(source: bytes, name: "x.js") {
case .normal(let v): ...                              // v unrooted: valid until the next allocation
case .exception(let e): ...                           // e.message, e.stack
case .terminated(let why): ...                        // heap cap / interrupt; realm reusable
}
let loop = JSEventLoop(realm: realm, clock: { Double(Time.now) })   // setTimeout & co., queueMicrotask
loop.runUntilIdle(sleep: { Time.sleep($0) })          // CLI style
loop.runDueTasks(); loop.nextDeadline()               // inside an App loop
jsInstallConsole(realm, now: { ms }) { level, text in ... }
realm.moduleLoader = { (realm: JSRealm, specifier: String, referrer: String) -> JSModuleLoadResult in .source(url:bytes:) }
realm.evaluateModule(source:name:)
// Async loading: answer .pending (and start the fetch); import() then waits.
realm.resumePendingImports()    // after a fetch settles: parked import()s retry as jobs
realm.pendingImportCount; realm.cancelPendingImports()   // .pending outside import() is a TypeError
```

Native functions:

```swift
realm.defineMethod(obj, "f", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
    // args.this, args.count, args[i] (undefined past the end), args.isConstruct
    throw realm.throwTypeError("bad")
}
realm.defineGlobal("name", value); realm.defineGetter(obj, "x") { ... }; realm.defineValue(obj, "k", v, [])
let cls = JSHostClass<MySwiftClass>(realm: realm, name: "Thing")   // wrap Swift objects
```

**GC rule**: a `JSValue` holding a heap handle that you keep in a Swift local
across any allocating call must be rooted (`heap.withRootScope {
heap.root(v) ... }`, or `heap.retain(v)` for long-lived ones). Arguments in
`args` are already rooted. After catching a `JSThrow` check
`realm.isTerminating` and don't loop. `JSValue ==` is bit identity, not JS
equality. Limits (`JSLimits`) turn into `RangeError`/`SyntaxError` or an
uncatchable termination; nothing traps.

Status and conformance: `JS_ROADMAP.md`; test262 with `./run.sh --test262`
(floors in `lib/js/tests/test262-floor.txt`).

### js-dom and js-web

```swift
var host = JSDOMHost()
host.now = { ms }; host.console = { level, text in ... }
host.layout = { engine }; host.navigate = { url, replace in ... }
let page = JSDOMPage(document: doc, url: "https://example.com/", host: host)
let web = JSWeb(page: page, network: net)            // net: JSWebNetwork with start/cancel/random closures
page.runScript(source, name: url, element: scriptNode)
page.finishParsing(); page.finishLoading()           // DOMContentLoaded, load
page.loop.runDueTasks(); page.dispatchMouse("click", at: node, ...)
web.tearDown(); page.tearDown()                      // on navigation
```

Bindings are generated from `lib/js-dom/idl/*.txt` by
`lib/js-dom/tools/gen_bindings.py` into `jsdom_generated.swift` (do not
edit the output). XHR is async only. `crypto.getRandomValues` and
`crypto.randomUUID` (no `subtle`) draw from `JSWebNetwork.random`; the browser
sets `BrowserScriptHooks.random = { Random.bytes($0) }`. `runScript` runs the
script's microtasks before restoring `document.currentScript`, as HTML does.
`<style>` elements have a `sheet` (`CSSStyleSheet`, with `ownerNode`;
`insertRule`/`deleteRule` restyle what the rule matches; an append
extends the parsed sheet instead of reparsing it) and `document.styleSheets` lists them (a fresh array; `<link>`
sheets are not exposed). `DOMMatrix`/`DOMMatrixReadOnly`/`WebKitCSSMatrix`
are in the JS prelude.

### browser

`BrowserLoader` (navigate, pump, takeChanges; fetches CSS, images and
scripts), `BrowserHTTPTransport` (pool, cookies, cache, redirects, gzip),
`BrowserStream`/`BrowserTLSStream`, `BrowserHistory`, forms
(`browserFormSubmission`), built-in pages (`browserHomePage`,
`browserErrorPage`, ...), `BrowserScripts` (modules: static graphs are
pre-fetched; `import()` of anything else fetches asynchronously through the
loader, with its imports, via the realm's `.pending` loader answer;
`<link rel=modulepreload>` is fetched up front). `user/browse` supplies the
window, sockets (`sockstream.swift`) and `file://` (`filetransport.swift`).
Host test with `./run.sh --hosttest browser`.

### venus

The Venus protocol (VENUS_ROADMAP.md, VK5): Vulkan commands serialized for
virglrenderer, wire format version 1 (virglrenderer 1.2.0, venus-protocol
`7157163d`, vk.xml 1.4.307). `venus_generated.swift` is generated by
`tools/gen_venus.py` from `tools/venus/` (never edit it); `venus_codec.swift`
is the encoder/decoder runtime under it. Only the commands in
`tools/venus/allowlist.txt` exist; add one there and regenerate. The Venus
runtime (VK6) is `venus_transport.swift`, `venus_ring.swift` and
`venus_context.swift`; see "Runtime" below.

```swift
// Encode commands into one buffer (a ring or a SUBMIT_3D payload).
var enc = VenusEncoder(limit: 1 << 20)
enc.vkCreateInstance(commandFlags: .generateReply,
    pCreateInfo: VkInstanceCreateInfo(              // no layers or extensions: the host refuses them
        pApplicationInfo: VkApplicationInfo(pApplicationName: "vkinfo", apiVersion: 0x40_3000)),
    pInstance: VkInstance(1))                       // object ids are chosen by the guest
enc.vkGetPhysicalDeviceProperties2(commandFlags: .generateReply, physicalDevice: VkPhysicalDevice(2),
    pProperties: VkPhysicalDeviceProperties2(pNext: [            // out struct: a template whose
        .physicalDeviceVulkan12Properties(VkPhysicalDeviceVulkan12Properties()),  // chain says what to fill
        .physicalDeviceDriverProperties(VkPhysicalDeviceDriverProperties())]))
let bytes = try enc.finish()                        // throws VenusError (bad argument, limit)

// Size of a reply buffer, from a template reply:
let size = VenusEncoder.measure { $0.vkGetPhysicalDeviceProperties2Reply(
    VkGetPhysicalDeviceProperties2Reply(pProperties: template)) }

// Decode replies in order from the reply stream (bounds-checked, typed throws).
var dec = VenusDecoder(replyBytes)                  // VenusLimits caps arrays, blobs, chains
let inst = try dec.vkCreateInstanceReply()          // VkCreateInstanceReply { result, pInstance }
let props = try dec.vkGetPhysicalDeviceProperties2Reply().pProperties
for n in props?.pNext ?? [] { if case .physicalDeviceDriverProperties(let d) = n { print(d.driverName) } }
```

Shapes: enums are `struct VkFoo { rawValue: Int32 }` with constants
(`VkFormat.r8g8b8a8Unorm`, `VkImageType.e2D`); flags are `OptionSet`s
(`VkBufferUsageFlags`, with `VkBufferUsageFlagBits` an alias); handles are
`struct VkFoo { id: UInt64 }` (`.null` is 0). Structs keep Vulkan's member
names without `sType`; arrays are `[T]` where empty means NULL, and their
count fields stay explicit (a mismatch, or NULL for a required array with a
nonzero count, sets `invalidArgument`); single pointers are `T?`; strings
`String?`; fixed arrays `[T]` (zero-filled to size) or `String`. `pNext` is
`[VkFooNext]`, an enum of the allowlisted extending structs, flat (Venus puts
the whole chain on the base struct; an element's own `pNext` is unused).
Per command: `VenusEncoder.vkFoo(commandFlags:...)` (no `pAllocator`; out
scalars are not passed; out handles/arrays carry guest ids; out structs are
templates), `VenusDecoder.vkFooReply()` returning `VkFooReply` (`result` plus
the out parameters) or `Void`, and `VenusEncoder.vkFooReply(_:)` for host-side
replies (tests, fake rings, sizing). Extension structs must be ones the host
advertises (the encoder does not check `vn_info` extension tables).

#### Runtime (VK6)

`VenusContext<T: VenusTransport>` owns one Venus context: it checks the
capset, creates the context, a command ring and a reply stream, and runs
commands through them. It is single-threaded and polls the ring head (no
fences yet).

```swift
let ctx = try VenusContext.open(transport: gpu)     // throws VenusError
ctx.trace = { debugPrint("\($0)") }                 // optional VENUS_TRACE-style log
let version = try ctx.enumerateInstanceVersion()
let instance = try ctx.createInstance(applicationName: "vkinfo")   // one per context
for pd in try ctx.enumeratePhysicalDevices() {      // ids chosen once, then reused
    let p = try ctx.physicalDeviceProperties(pd)    // p.deviceName, p.deviceType, ...
    let mem = try ctx.physicalDeviceMemoryProperties(pd)   // arrays cut to their counts
    let queues = try ctx.physicalDeviceQueueFamilyProperties(pd)
    let p2 = try ctx.physicalDeviceProperties2(pd, chain: [
        .physicalDeviceDriverProperties(VkPhysicalDeviceDriverProperties())])
}
// Any generated command: send (no reply) or call (reply, waits).
let fence = VkFence(ctx.allocateID())               // ids: 1, 2, 3, ... never reused
try ctx.send { $0.vkDestroyFence(device: dev, fence: old) }
let r = try ctx.call({ $0.vkCreateFence(commandFlags: .generateReply, device: dev,
                                        pCreateInfo: VkFenceCreateInfo(), pFence: fence) },
                     decode: { (d: inout VenusDecoder) throws(VenusError) in try d.vkCreateFenceReply() })
try ctx.waitIdle()                                  // the host has consumed everything sent
ctx.destroy()                                       // ring, blobs, context
```

- `open(transport:config:trace:)`: `VenusConfig` has the ring size (128
  KiB, a power of two 4 KiB–16 MiB), `directLimit` (batches above it, a
  quarter of the ring by default, go through an upload blob and
  `vkExecuteCommandStreamsMESA`), the reply buffer (64 KiB, grows to
  `maxReplySize` 16 MiB), `maxCommandSize` (64 MiB), `timeoutNanoseconds`
  (10 s), the host ring's idle timeout (1 ms) and `fenceRingCount` (64).
- `send(_:)` encodes into a fresh `VenusEncoder` and writes the batch to
  the ring; commands in it must not ask for replies. `call(replySize:_:decode:)`
  needs `.generateReply` on the first command, seeks the reply stream to 0
  in the same batch, waits until the ring head passes the batch, and decodes
  the reply bytes (`replySize`, from `VenusEncoder.measure` of a template
  reply, or the whole reply buffer when nil). Several reply commands in one
  call decode in order.
- Errors (`VenusError`): encoder errors (`invalidArgument`, `encoderFull`)
  leave the context usable; `vkResult(r)` from the helpers is a Vulkan error;
  `unsupportedHost(issue)` and `transport(code)` come from `open`.
  `deviceLost(reason)` (`timeout`, `ringFatal`, `malformedReply`,
  `badRingHead`, `transport(code)`, `closed`) is sticky: the context is dead,
  `lostReason` says why, and the program can `open` a new one.
- `VenusCapset.parse`/`check`: the 160-byte `virgl_renderer_capset_venus`;
  refused unless the wire format is `venusWireFormatVersion`, vk.xml is at
  least 1.1, both spec versions are nonzero and `supports_blob_id_0` is set.
  `hostSupportsExtension(number:)` reads the extension mask.
- Trace events (`VenusTraceEvent`): `ring` / `indirect` batches (first
  command type, bytes, seqno), `submit` (SUBMIT_3D: create, notify, destroy
  ring), `reply` (type, bytes decoded), `lost`.

`VenusTransport` is the seam to the kernel (VK4's GPU fd; the host tests
use a scripted fake): a class-bound protocol, used generically. In user
programs it is `VenusWifferTransport` (`lib/venus/user/venus_wiffer.swift`,
compiled in through `lib/venus/USERSRCS`, so the host tests never see
libwiffer):

```swift
let gpu = try GPU.open()                            // SysError ENODEV: no 3D virtio-gpu
let ctx = try VenusContext.open(transport: VenusWifferTransport(gpu))
// ... ctx.destroy(); gpu.close()
```

Kernel errors arrive as `VenusError.transport(errno)`; a device without the
Venus capset is `unsupportedHost(.noCapset)`. `/bin/vkinfo` (`user/vkinfo`)
is the worked example.

| Requirement | What it does |
|---|---|
| `capset(id:version:maxBytes:)` | GET_CAPSET bytes (Venus: id 4, version 0) |
| `createContext(capsetID:ringCount:)` | CTX_CREATE with `context_init = 4`, fence timelines → handle |
| `destroyContext(_:)` | unmap/unref its blobs, CTX_DESTROY |
| `submit(context:_:fenceRing:)` | SUBMIT_3D of opaque bytes (multiple of 4); optional fence on a ring_idx → fence seq |
| `createBlob(context:memory:flags:size:blobID:)` | RESOURCE_CREATE_BLOB (+ MAP_BLOB if mappable, + CTX_ATTACH) → `VenusBlob { handle, resourceID, size }` |
| `mapBlob(_:)` / `unmapBlob(_:)` / `closeBlob(_:)` | map the whole blob RW into the process / unmap / unmap + unref |
| `waitFence(context:ring:seq:timeoutNanoseconds:)` | true when signalled, false on timeout |
| `nowNanoseconds()` / `relax(_:)` | monotonic clock; called while polling the ring head |

The runtime's shared memory (ring, reply stream, uploads) is always
`memory: .host3D, flags: .mappable` (exactly), `blobID: 0`, and
`resourceID` must be the host's resource id (it goes into the stream).
VENUS_ROADMAP.md "Kernel requirements from VK6" has the full list.

### vk

A Swift-native Vulkan subset on top of `venus` (VENUS_ROADMAP.md VK7). No
C ABI, no loader, no render passes: dynamic rendering, synchronization2,
one queue, timeline semaphores when the device has them. Every class is
generic over the transport; in programs that is `VKWiffer`
(`VenusWifferTransport`), and `vkOpen` (`lib/vk/user/vk_wiffer.swift`,
through `USERSRCS`) opens the GPU fd and the instance in one call. The
Vulkan enums, flags and plain structs are `venus`'s generated ones
(`VkFormat`, `VkBufferUsageFlags`, `VkPipelineStageFlags2`,
`VkBufferCopy`, ...); handles are classes.

```swift
let inst = try vkOpen(applicationName: "demo")          // VKInstance<VKWiffer>; throws VKError
let pd = try inst.physicalDevices()[0]                   // properties, features, memoryProperties, queueFamilies
let dev = try pd.createDevice()                          // Vulkan 1.3; one graphics+compute queue
let pool = try dev.createCommandPool()

// Compute: data[i] = i*3 + seed (lib/spirv's fill shader).
let layout = try dev.createDescriptorSetLayout([VKDescriptorBinding(0, .storageBuffer, stages: .compute)])
let pl = try dev.createPipelineLayout(setLayouts: [layout],
    pushConstants: [VkPushConstantRange(stageFlags: .compute, offset: 0, size: 8)])
let shader = try dev.createShaderModule(code: spvComputeFillShader())
let pipe = try dev.createComputePipeline(layout: pl, shader: shader)
let buf = try dev.createBuffer(size: 4096, usage: .storageBuffer, memory: .readback)   // own memory, bound
let dpool = try dev.createDescriptorPool(maxSets: 1, sizes: [VkDescriptorPoolSize(type: .storageBuffer, descriptorCount: 1)])
let set = try dpool.allocate(layout)
try set.write(binding: 0, buffer: buf)
let cmd = try pool.allocate()
try cmd.begin()                                          // recording doesn't throw; end() does
cmd.bindPipeline(pipe)
cmd.bindDescriptorSets([set], for: pipe)
cmd.pushConstants(pl, stages: .compute, words: [1024, 7])
cmd.dispatch(16)
cmd.memoryBarrier(srcStages: .computeShader, srcAccess: .shaderStorageWrite, dstStages: .host, dstAccess: .hostRead)
try cmd.end()                                            // sends the recorded stream
let fence = try dev.createFence()
try dev.queue.submit(cmd, fence: fence)
_ = try fence.wait()                                     // blocks in gpu_fence_wait
let words = try buf.read(count: 4096)                    // or buf.map()

// Graphics: a triangle into an image (dynamic rendering), read back.
let img = try dev.createImage(VKImageCreateInfo(format: .r8g8b8a8Unorm, width: 64, height: 64,
                                                usage: [.colorAttachment, .transferSrc]))
let view = try img.createView()
let emptyLayout = try dev.createPipelineLayout()
let vs = try dev.createShaderModule(code: spvTriangleVertexShader())
let fs = try dev.createShaderModule(code: spvTriangleFragmentShader())
let gp = try dev.createGraphicsPipeline(VKGraphicsPipelineDesc(layout: emptyLayout, vertexShader: vs,
                                                               fragmentShader: fs, colorFormats: [.r8g8b8a8Unorm]))
try cmd.begin()
cmd.imageBarrier(img, from: .undefined, to: .colorAttachmentOptimal, srcStages: .topOfPipe, srcAccess: [],
                 dstStages: .colorAttachmentOutput, dstAccess: .colorAttachmentWrite)
cmd.beginRendering(color: [VKColorAttachment(view, clear: .float32(0, 0.2, 0.4, 1))])
cmd.setViewportAndScissor(width: 64, height: 64)
cmd.bindPipeline(gp)
cmd.draw(vertexCount: 3)
cmd.endRendering()
// ... barrier to .transferSrcOptimal, cmd.copyImageToBuffer(img, to: readbackBuffer), end, submit, wait
// Every object: destroy() (idempotent). dev.destroy() returns and logs a leak report; inst.destroy() closes the GPU fd.
```

- **Objects**: `VKInstance` (`version`, `physicalDevices`, `log` sink,
  `destroy`), `VKPhysicalDevice` (`properties`, `features: VKFeatures`
  (timelineSemaphore, synchronization2, dynamicRendering, core),
  `memoryProperties`, `queueFamilies`, `queueFamily(with:)`,
  `memoryType(for:typeBits:)`, `formatProperties`, `createDevice`),
  `VKDevice` (`queue`, `enabled`, `waitIdle`, `leaks`, `liveCount`, and the
  `create*`/`allocate*` methods), `VKQueue` (`submit`, `waitIdle`),
  `VKDeviceMemory` (`map`, `flush`, `invalidate`, `free`), `VKBuffer`
  (`bind`, `map`, `write`, `read`), `VKImage` (`bind`, `createView`,
  `fullRange`), `VKImageView`, `VKSampler`, `VKDescriptorSetLayout`,
  `VKDescriptorPool` (`allocate`, `reset`), `VKDescriptorSet` (`write`,
  `free`), `VKPipelineLayout`, `VKShaderModule`, `VKPipeline`,
  `VKCommandPool` (`allocate`, `reset`), `VKCommandBuffer`, `VKFence`
  (`wait`, `status`, `reset`), `VKSemaphore` (binary or timeline: `value`,
  `signal`, `wait`). Parents are `unowned(unsafe)`: destroy children
  first. A device destroyed with live objects logs `vk: device N destroyed
  with live objects: ...` through `instance.log` and closes leaked
  mappings; an instance destroys leftover devices.
- **Create infos** are values: `VKDeviceCreateInfo` (queue family, timeline
  semaphores), `VKBufferCreateInfo` / `createBuffer(size:usage:memory:)`,
  `VKImageCreateInfo` (format, size, usage, tiling, mips, layers, samples;
  `memory` defaults to `.deviceLocal`), `VKDescriptorBinding`,
  `VKDescriptorWrite`, `VKGraphicsPipelineDesc` (shaders, vertex
  bindings/attributes, topology, cull mode, front face, color formats,
  depth format/test/write/compare, alpha blend; viewport and scissor are
  always dynamic), `VKColorAttachment`, `VKDepthAttachment`,
  `VKImageBarrier`, `VKBufferBarrier`, `VKSubmitInfo`, `VKSemaphoreSubmit`.
- **Memory**: `VKMemoryUsage` `.deviceLocal`, `.upload` (host-visible,
  coherent, device-local preferred: ReBAR), `.readback` (host-visible,
  coherent, cached preferred). `vkSelectMemoryType` and
  `vkGuestMemoryProperties` (Mesa venus's rule: cached non-coherent types
  lose HOST_VISIBLE) are pure functions. Host-visible memory is mapped
  through a HOST3D + MAPPABLE blob whose blob id is the VkDeviceMemory's
  object id, made on the first `map()` (one per memory); sizes are rounded
  up to a page. `flush`/`invalidate` are memory fences (the kernel maps
  every blob coherently). Each mapped memory is a kernel blob: mind
  `GPULimit` (256 blobs, 256 MiB mappable per process).
- **Command buffers** record into a guest-side encoder; `end()` sends the
  stream as one ring batch (an upload blob when large). Recording calls
  don't throw: a bad call (a draw outside `beginRendering`, an odd
  `updateBuffer`, a destroyed object) makes the buffer invalid and `end()`
  throws `invalidUsage` naming it; nothing is sent. `begin` resets.
  Commands: `copyBuffer`, `fillBuffer`, `updateBuffer`, `clearColorImage`,
  `clearDepthStencilImage`, `copyImageToBuffer`, `copyBufferToImage`,
  `barrier` / `memoryBarrier` / `imageBarrier` (synchronization2),
  `bindPipeline`, `bindDescriptorSets`, `pushConstants` (bytes or words),
  `dispatch`, `beginRendering` / `endRendering`, `setViewport`,
  `setScissor`, `setViewportAndScissor`, `bindVertexBuffers`,
  `bindIndexBuffer`, `draw`, `drawIndexed`.
- **Fences block**: `queue.submit(..., fence:)` sends vkQueueSubmit2 on the
  ring, then a SUBMIT_3D of `vkWaitRingSeqnoMESA` fenced on the queue's
  ring_idx (bound with `VkDeviceQueueTimelineInfoMESA` at device
  creation), so `fence.wait()` sleeps in `gpu_fence_wait`. If the
  process's 8 kernel fences are all in flight (EAGAIN) the submit still
  happens and `wait` polls `vkGetFenceStatus`. `queue.waitIdle()` uses the
  same kernel fence. Timeline semaphore waits poll the counter (relaxing
  between polls). Submitting a fence again needs `reset()`.
- **Errors** (`VKError`): `deviceLost(reason)` (the Venus context is gone:
  sticky; open a new instance), `result(VkResult)` (the host said no:
  e.g. out of device memory, a pipeline that doesn't compile),
  `unsupportedHost`, `transport(errno)` (`vkErrnoNoDevice`: no 3D GPU),
  `unsupported(what)` (the device lacks it, e.g. Vulkan 1.3),
  `invalidUsage(what)`, `noMemoryType`. `isDeviceLost` covers both kinds
  of loss.
- **Presenting to a window** (VK9, `vk_present.swift`; the window side in
  `lib/vk/user/vk_window.swift`, which is why `vk` depends on `gui`).
  There is no swapchain: `VKWindowPresenter` is shaped like one and reads
  frames back into the window buffer.

  ```swift
  let app = App(title: "spin", width: 480, height: 360, hiDPI: true)!   // full resolution on a high-DPI screen
  let p = try VKWindowPresenter(device: dev, width: app.window.pixelWidth, height: app.window.pixelHeight,
                                config: VKPresenterConfig(depthFormat: .d32Sfloat))   // frameCount 2
  let r = VKAppRenderer(app: app, presenter: p, maxFPS: 60)
  r.render = { (f: VKPresentFrame<VKWiffer>) throws(VKError) in
      f.cmd.beginRendering(color: [VKColorAttachment(f.view!)], depth: VKDepthAttachment(f.depthView!))
      // ... draw ...
      f.cmd.endRendering()
  }                                   // the renderer presents it
  let code = app.run()                // window events, frames and resizes in one wait loop
  p.destroy()
  ```

  - `VKPresenterConfig`: `source` `.image` (a device-local color image per
    frame, `f.image`/`f.view`, in COLOR_ATTACHMENT_OPTIMAL while recording)
    or `.buffer` (a device-local storage buffer `f.storage` of `width *
    height` 0x00RRGGBB words, for compute); `format` (nil: B8G8R8A8_UNORM
    when the device renders and copies it, the window's byte order; else
    R8G8B8A8, swizzled on copy); `depthFormat` (`.undefined`: none; else
    `f.depthImage`/`f.depthView` in DEPTH_ATTACHMENT_OPTIMAL);
    `frameCount` 1...4 (2: double buffered).
  - Presenter: `acquire()` → the next frame with `f.cmd` recording (and
    the layout barriers recorded), or nil while it is still on the GPU;
    `present(f)` copies it to its `.readback` buffer, ends and submits
    with the frame's fence; `collect { img in ... }` hands finished frames
    over oldest first without blocking (`VKPresentedImage`: pixels,
    width, height, rowBytes, rgba; valid only in the callback) and arms
    the next frame's kernel fence; `waitOldest(timeoutNanoseconds:)`
    blocks; `abandon(f)` drops a recording; `resize(width:height:)` waits
    for the frames in flight (dropped: old size) and recreates the sized
    resources (`generation` counts resizes: rewrite descriptor sets naming
    `f.storage`); `canAcquire`, `inFlight`, `needsPolling` (a frame without
    a kernel fence: poll), `submitted`/`delivered`/`dropped`, `destroy()`.
    `vkCopyPixels` converts a frame into a 0x00RRGGBB buffer.
  - Window side (`T == VKWiffer`): `p.waitFD` (the GPU fd, readable when an
    armed frame fence signals), `p.show(in: window)` (collect, copy,
    `win_present`). `VKAppRenderer(app:presenter:maxFPS:)` runs it inside
    `App.run`: it takes the App's `onIdle`, `nextTimeout` and `onResize`
    and `watch`es the GPU fd; set `render`, and optionally `onResize`,
    `onSecond` (frames shown per second), `onError` (default: print and
    quit 1), `paused`; read `framesShown`, `fps`. A resize event adopts
    the new window buffer (App), then resizes the presenter. The presenter
    works in the buffer's device pixels (`pixelWidth` x `pixelHeight`; the
    renderer's `onResize` gets those too), so with `hiDPI: true` it
    renders at the display's resolution (vkspin and vkcompute do).
  - `vkTextWindow(title:lines:)` shows lines in a scrollable window until
    it is closed (nil without a desktop): for programs started from the
    launcher, which have no terminal.
  - Costs: one blob per frame (its readback memory), and the CPU copies
    every frame once. `/bin/vkspin` (graphics, depth) and `/bin/vkcompute`
    (`source: .buffer`) are the worked examples.
- Programs (VK10): `/bin/vkcompute` (the Mandelbrot shader animated in a
  window; `--check` compares two views with a CPU reference of the same
  float arithmetic, within a tolerance, and runs each twice: identical),
  `/bin/vkspin` (a lit torus with depth, indexed vertices and the mesh
  shaders), `/bin/vkinfo`. All take `--device N`; the window programs
  `--fps N`, `--frames N`, `--size WxH`; with `--launched` (the taskbar's
  launcher passes it) they report in a window instead of a terminal. Each
  says "no 3D virtio-gpu ..." and exits without Venus.
- `/bin/vktest` (`user/vktest`) runs one check per VK7 step and is the
  worked example; `./run.sh --hosttest vk` tests lib/vk against
  `venus`'s scripted fake host (`lib/vk/TESTSRCS`).

### usb

USB host-side logic for the kernel's xHCI driver (USB_ROADMAP.md): pure,
host-tested, no DEPS. The kernel compiles `lib/usb/*.swift` into its
module (the `SRCS` pattern in reverse); nothing here does I/O, MMIO or
allocation after init. Every parser takes device bytes as hostile input
and returns a typed error (`USBDescError`, `HIDReportError`,
`USBHubError`, `USBBOTError`, `SCSIError`), never traps. Fixtures for
QEMU's tablet, mouse and keyboard are in `lib/usb/fixtures/`, recorded
from the devices with `lsusb -x`.

```swift
// Descriptors (usb_desc.swift)
let mps0 = try usbDescParseDevicePrefix(first8)          // bMaxPacketSize0 from GET_DESCRIPTOR(device, 8)
let dev  = try usbDescParseDevice(bytes18)               // USBDeviceDescriptor: vendorID, productID, class, strings...
let hdr  = try usbDescParseConfigHeader(bytes9)          // .totalLength for the second GET_DESCRIPTOR
let cfg  = try usbDescParseConfiguration(all)            // USBConfiguration { descriptor, interfaces }
for i in cfg.defaultInterfaces {                         // alt setting 0; i.descriptor (class/subclass/protocol)
    i.hid?.reportDescriptorLength                        // HID class descriptor, if any
    for e in i.endpoints { e.descriptor.address / .isIn / .transferType / .maxPacketSize / .interval; e.companion }
}
try usbDescParseLanguages(string0) -> [UInt16]           // LANGIDs
try usbDescParseString(desc) -> String                   // UTF-16LE; lone surrogates → U+FFFD; bounded (126 units)
// Limits: USBDescLimits.maxInterfaces 32, .maxEndpoints 32, .maxDescriptors 1024.

// SETUP packets (usb_request.swift): USBSetupPacket { requestType, request, value, index, length,
// .bytes, .immediate (UInt64 for the Setup Stage TRB), .isIn }
usbReqGetDescriptor(type:index:language:length:)  usbReqGetHIDReportDescriptor(interface:length:)
usbReqSetAddress(_:)  usbReqSetConfiguration(_:)  usbReqSetInterface(interface:alternate:)
usbReqGetStatus(recipient:index:)  usbReqClearHalt(endpointAddress:)
usbReqHIDSetIdle(interface:duration:reportID:)  usbReqHIDSetProtocol(interface:boot:)
usbReqHIDSetReport(interface:type:reportID:length:)  usbReqHIDGetReport(...)
usbReqHubGetDescriptor(superSpeed:length:)  usbReqHubGetStatus()  usbReqHubGetPortStatus(port:)
usbReqHubSetPortFeature(port:feature:selector:)  usbReqHubClearPortFeature(port:feature:)  // USBHubFeature.*
usbReqHubClearHubFeature(feature:)  usbReqHubSetDepth(_:)
usbReqBOTReset(interface:)  usbReqBOTGetMaxLUN(interface:)

// HID (usb_hid.swift)
let d = try hidReportParse(reportDescriptor)   // HIDReportDescriptor { fields: [HIDField], usesReportIDs, applications }
d.reportLength(.input, id: 0)                  // bytes, incl. the id byte when ids are used
if let s = hidPointerSummary(d) {              // nil: no X/Y → use boot protocol
    s.primary?.absolute                        // tablet (true) or mouse (false)
    let p = hidPointerExtract(s, report)       // HIDPointerSample? { x, y, wheel, buttons, absolute, xMin...yMax }
    hidScaleAbsolute(p.x, min: p.xMin, max: p.xMax, extent: screenWidth)   // 0...width-1
}
hidBootMouseExtract(report)                    // boot mouse: buttons, int8 dx/dy, optional wheel
hidBootMouseSummary()                          // the same as a summary
hidLooksLikeBootKeyboard(d)                    // report protocol == boot layout
// Limits: HIDLimits (16 KiB descriptor, 256 fields, collection depth 16, push depth 8,
// 64 usages per item, 4 KiB reports, 16 buttons).

// Boot keyboard (usb_keyboard.swift): no allocation per report.
var kb = HIDBootKeyboard()
if let diff = kb.apply(report8) {              // HIDKeyboardDiff
    diff.down / diff.up                        // HIDKeyList (≤ 6 usages, packed): .count, [i], .contains
    diff.modifiersDown / .modifiersUp / .modifiers   // HIDModifier bits (usage 0xE0 + bit)
    diff.rollOver                              // ErrorRollOver report: keys unchanged
}
kb.reset()                                     // device gone: releases everything
// LEDs: SET_REPORT(output) with one HIDKeyboardLED byte.
```

#### xHCI ring layer

```swift
// TRBs (usb_xhci_trb.swift): XHCITRB { d0, d1, d2, d3 }, .type, .cycle, .parameter, .slotID, .endpointID
XHCITRB.normal(buffer:length:tdSize:interrupter:ioc:isp:chain:)
XHCITRB.setupStage(_:transfer:) / dataStage(buffer:length:directionIn:...) / statusStage(directionIn:ioc:)
XHCITRB.controlTransfer(setup, buffer: phys) -> [XHCITRB]   // Setup, [Data], Status+IOC (set .chain yourself if wanted)
XHCITRB.noOpCommand() / enableSlot() / disableSlot(slot:) / addressDevice(slot:inputContext:blockSetAddress:)
XHCITRB.configureEndpoint(slot:inputContext:deconfigure:) / evaluateContext(slot:inputContext:)
XHCITRB.resetEndpoint(slot:endpoint:) / stopEndpoint(slot:endpoint:) / resetDevice(slot:)
XHCITRB.setTRDequeuePointer(slot:endpoint:pointer:cycle:)    // endpoint = DCI everywhere
xhciDecodeEvent(trb) -> XHCIEvent   // .transfer(XHCITransferEvent) .commandCompletion(...) .portStatusChange(port:code:)
                                    // .hostController(code:) .other(type:)
event.error -> USBError?            // nil = Success; .shortPacket, .stall, .babble, .transaction, .trb, .contextState, ...
usbErrorHaltsEndpoint(e), usbErrorName(e)

// Memory: one ring = one segment of TRBs in contiguous memory.
let m = XHCIRingMemory(base: ptr, physical: phys, trbCount: 256)!   // 64-byte aligned, no 64 KiB crossing
var cmd = XHCIProducerRing(memory: m)          // zeroes it, writes the Link TRB (last slot)
CRCR = cmd.dequeuePointerForHardware           // phys | RCS
let p = cmd.enqueue(XHCITRB.enableSlot())      // phys of the TRB, or nil when full (255 usable)
// compiler_barrier(); doorbell 0 = 0
var ev = XHCIEventRing(memory: em)!            // 16...4096 TRBs; zeroes it
ev.writeERSTEntry(at: erstPtr)                 // ERSTSZ = 1, ERSTBA = erst phys, ERDP = ev.erdpValue(clearBusy: false)
while let e = ev.popEvent() {                  // reads while the cycle bit matches; wraps and toggles
    if case .commandCompletion(let c) = e { _ = cmd.complete(trbPhysical: c.commandPointer) }
    if case .transfer(let x) = e { _ = ring[x.slot, x.endpoint].complete(trbPhysical: x.trbPointer) }
}
// compiler_barrier(); ERDP = ev.erdpValue()      // dequeue pointer | EHB (write-1-to-clear)

var tr = XHCIProducerRing(memory: frameForEndpoint)  // transfer ring; ep context gets tr.dequeuePointerForHardware
tr.enqueue(XHCITRB.normal(buffer: reportPhys, length: 8, isp: true))   // interrupt IN, one report
tr.enqueueTD(XHCITRB.controlTransfer(setup, buffer: bufPhys))          // all or nothing; first TRB made valid last
tr.freeCount / tr.inFlight / tr.isInFlight(phys)
let (ptr, cyc) = tr.abandon()                  // after Reset Endpoint: Set TR Dequeue Pointer(ptr, cyc)
tr.reset() / ev.reset()                        // after a controller reset
```

How the kernel uses it: allocate one 4 KiB PMM frame per ring (256 TRBs;
identity-mapped, so `base` is `UnsafeMutableRawPointer(bitPattern: phys)`
and `physical` is the same address); a frame for the ERST entry (it may
share the DCBAA's frame if 64-byte aligned and not overlapping); frames
for the input and output contexts. Free space on a ring comes back only
through `complete(trbPhysical:)`, so every TD must end in a TRB with IOC
(the builders set it on Normal and Status Stage TRBs by default), and the
ring refuses (`nil`) instead of overrunning. Single-threaded: call the
ring methods from the main loop (the IRQ handler only sets a flag).

Ordering: `XHCIRingMemory.store` writes dwords 0-1 and then dwords 2-3
as one seq-cst 8-byte atomic (cycle bit last); `load` reads dwords 2-3
atomically first. The kernel's doorbell and ERDP writes are volatile
MMIO, so put a `compiler_barrier()` (or `dma_fence()`) between the ring
writes and the doorbell, and between draining events and writing ERDP.

```swift
// Contexts (usb_xhci_context.swift)
let layout = XHCIContextLayout(hccparams1: hcc1)  // contextSize 32/64; inputSlotOffset, inputEndpointOffset(dci:),
                                                  // deviceEndpointOffset(dci:), inputContextBytes (≤ 4 KiB)
var icc = XHCIInputControlContext(); icc.addSlot(); icc.addEndpoint(dci: 1)
var slot = XHCISlotContext(); slot.speed = port.speed; slot.rootHubPort = n; slot.contextEntries = 1
// hubs: .routeString (usbHubRouteString), .hub, .numberOfPorts, .ttThinkTime, .multiTT; LS/FS behind HS: .ttHubSlot, .ttPort
let ep0 = XHCIEndpointContext.control(maxPacketSize: xhciDefaultMaxPacket0(speed: s), ring: tr.dequeuePointerForHardware & ~1)
let ep  = XHCIEndpointContext.forEndpoint(desc, companion: e.companion, speed: s, ring: ...)   // type, interval, burst, ESIT
xhciWriteContext(icc.dwords, to: inputBase, offset: layout.inputControlOffset, contextSize: layout.contextSize)
XHCISlotContext(dwords: xhciReadContext(from: outBase, offset: 0)).slotState / .deviceAddress
xhciEndpointDCI(address: 0x81) == 3; xhciEndpointType(.interrupt, directionIn: true) == 7
xhciInterval(speed:type:bInterval:)   // FS/LS interrupt frames → exponent (3...10); HS/SS bInterval-1
usbEP0MaxPacket(descriptorValue:speed:)   // after GET_DESCRIPTOR(device, 8), for Evaluate Context
XHCIPortStatus(portsc).connected / .enabled / .speed / .connectChange / .resetChange ... ;
    .writeReset, .writeClearChanges, .writePower   // safe PORTSC values (RW1C bits and PED handled)
XHCISpeed.full/.low/.high/.superSpeed, XHCISpeed.name(_:)

// Mass storage (usb_bot.swift)
let cbw = USBBOTCommand(tag:, dataLength:, directionIn:, lun:, cdb: scsiRead10(lba:, blocks:)).encode()  // 31 bytes
let csw = try usbBOTDecodeStatus(bytes13, expectedTag: tag, dataLength: n)   // .passed, .residue; .phaseError thrown
scsiInquiry() scsiTestUnitReady() scsiRequestSense() scsiReadCapacity10() scsiRead10(lba:blocks:) scsiWrite10(lba:blocks:)
scsiSynchronizeCache10()                    // USB8: the flush (no data; a cacheless device may reject it)
try scsiParseInquiry(b) -> SCSIInquiry { deviceType, removable, vendor, product, revision }
try scsiParseReadCapacity10(b) -> SCSICapacity { blockCount, blockSize }
try scsiParseSense(b) -> SCSISense { key, asc, ascq }   // fixed or descriptor format

// Hubs (usb_hub.swift)
let hub = try usbHubParseDescriptor(b)    // USB 2 (0x29) or SS (0x2A): numberOfPorts, perPortPower,
                                          // powerOnToGoodMs, ttThinkTime, isRemovable(port:)
let ps = USBHubPortStatus(reply4, superSpeed: hub.superSpeed)   // connected, enabled, powered, speed, *Changed
ps?.changeFeaturesToClear                 // C_PORT_* selectors to CLEAR_FEATURE
usbHubRouteString(hubRoute:hubDepth:port:) // nil past 5 tiers or port > 15; usbHubRouteDepth, usbHubRoutePorts
```

Tests: `./run.sh --hosttest usb` (fixtures, every builder against known
bytes, a scripted fake xHCI controller in `lib/usb/tests/usb_fake_xhci.swift`
that consumes command and transfer rings and produces events with
correct cycle bits; tens of thousands of commands and transfers across
link-TRB wraps, event ring wrap and backpressure; fuzzing of every
parser).

### asm

Swallow's assembler (SELF_HOST_ROADMAP.md SH2). AT&T source in, an ELF64
x86-64 relocatable object out, byte-for-byte the same instructions,
symbols and relocations as clang's integrated assembler for the subset it
supports. No I/O: `.incbin` files come from a closure.

```swift
let obj = try asmAssemble(source, include: { path in readFile(path) })   // [UInt8] ELF; throws(AsmError) {line, message}
// Lower level:
let a = AsmAssembler(limits: AsmLimits())   // maxSourceBytes, maxStatements (after expansion), maxNesting, ...
try a.assemble(source, include: ...)        // may be called for more than one source
try a.finish()                              // layout, branch relaxation, fixups -> a.sections (data, relocs), a.symbols
let bytes = try asmWriteELF(a)
let o = asmReadELF(bytes)                   // AsmELFObject? (sections, symbols, relocs); hostile-input safe
let enc = try asmEncode(AsmInst(...))       // one instruction: .bytes(bytes, fixups) or .branch(cc:target:)
```

- **Instructions:** the integer set (mov/movabs/movzx/movsx forms, ALU,
  test, shifts incl. shld/shrd, mul/div/imul, inc/dec, xchg, bt*, bsf/bsr,
  popcnt/lzcnt/tzcnt, bswap, cmpxchg/xadd, setcc, cmovcc, push/pop, lea,
  call/jmp/jcc/ret, string ops with rep/repe/repne/lock), system
  instructions (lgdt/lidt/sgdt/sidt/ltr/lldt/invlpg, mov to/from segment,
  control and debug registers, iretq, lretq, sysretq, syscall, swapgs,
  rdmsr/wrmsr, rdtsc, cpuid, cli/sti, hlt, in/out), x87/SSE state
  (fxsave/fxrstor(64), xsave/xrstor, ldmxcsr/stmxcsr, fnstcw/fldcw,
  fninit) and common SSE/SSE2 (movaps/movups/movdqa/movdqu/movss/movsd,
  scalar and packed add/sub/mul/div/min/max/sqrt, ucomis/comis, logic ops,
  pxor/por/pand/padd/psub/pcmpeq, cvt between int and float, movd/movq).
  `lib/asm/fixtures/golden.txt` lists every form tested, with clang's bytes.
- **Directives:** `.text .data .bss .section .pushsection .popsection
  .previous .globl .weak .local .hidden .type .size .p2align .balign .align
  .byte .short .word .long .int .quad (.2/.4/.8byte) .ascii .asciz .string
  .zero .skip .space .fill .incbin .set .equ .equiv = .macro .endm .purgem
  .rept .irp .irpc .endr .if .ifdef .ifndef .ifeq .ifne .ifb .ifnb .else
  .elseif .endif .altmacro .noaltmacro .error .end`; `.file .ident .code64
  .att_syntax` are accepted and ignored. Labels: named, `.L` temporaries,
  numeric `1:` with `1f`/`1b`, and `.`.
- **Not supported:** the C preprocessor (`#include`/`#define` are errors;
  comments are `//`, `/* */` and `#`), Intel syntax, `.cfi_*`, `@GOTPCREL`
  and other relocation modifiers except `@PLT`, 32-bit addressing, AVX.
- **Matching LLVM:** reg-reg ALU uses the `r/m, reg` opcodes; imm8 forms
  when the immediate fits; short accumulator forms; jumps to labels start
  short and grow to rel32 until everything fits; alignment in code pads with
  LLVM's NOPs (at most 10 bytes each); branches to symbols use
  `R_X86_64_PLT32`, absolute disp32/imm32 in 64-bit operations `_32S`;
  relocations against local symbols use the section symbol.
- Drivers, with one command line (`tools/asm/asm_command.swift`): `/bin/wiffer-as
  [-o out.o] in.S` in Wiffer (`user/wiffer-as`; clang-style flags are ignored) and
  `tools/asm/wiffer_as.swift` on the host (`build/tools/wiffer-as`), used by
  `WIFFER_ASM=swallow ./build.sh`.

### wld

A static linker for ELF64 x86-64 (SELF_HOST_ROADMAP.md SH3), pure Swift
and I/O-free: inputs and the output are byte arrays.

```swift
var o = WLDOptions()
o.script = try wldParseScript(scriptBytes)   // nil: default layout at 0x200000, ENTRY _start
o.gcSections = true                          // --gc-sections
o.entry = "kernel_main"                      // overrides the script's ENTRY
o.maxPageSize = 0x1000                       // -z max-page-size; CONSTANT(MAXPAGESIZE)
o.stackSize = 0x10000                        // -z stack-size: PT_GNU_STACK p_memsz
o.noSIMDSymbols = ["kernel_main", "*kernelEntry*"]   // globs; SSE/VEX/MMX in them is an error
let out = try wldLink([WLDInput(name: "a.o", bytes: a), WLDInput(name: "lib.a", bytes: ar)], o)  // throws(WLDError)
out.bytes; out.entry; out.sections; out.segments; out.symbols["name"]; out.warnings
```

- **Inputs:** ET_REL objects (SHT_RELA, SHN_XINDEX, COMDAT groups,
  SHF_EXCLUDE) and System V/GNU/BSD `ar` archives; a member is pulled in
  when it defines a symbol a strong undefined reference needs.
- **Resolution:** global beats weak, two globals are a duplicate-symbol
  error, COMMON symbols take the largest size and alignment and go to
  `COMMON` in `.bss`; undefined weak is 0; any other undefined symbol
  referenced from a live section is an error. `__start_X`/`__stop_X`,
  `_GLOBAL_OFFSET_TABLE_` and script symbols are defined by the linker.
- **Scripts** (`wldParseScript`): `ENTRY`, `OUTPUT_FORMAT`/`OUTPUT_ARCH`
  (ignored), `PHDRS` with `FLAGS`, `SECTIONS` with `. =`, symbol
  assignments, `PROVIDE`, output sections with an address or `ALIGN`,
  `KEEP`, file and section globs, `:phdr`, `/DISCARD/`; expressions with
  `ALIGN`, `CONSTANT(MAXPAGESIZE)`, `MAX`, `MIN`, `SIZEOF_HEADERS`. No
  `SORT`, `AT`, `FILEHDR`, fill or memory regions (they are parse errors).
  Unmatched sections are orphans, placed after the last output section of
  the same kind, with a warning.
- **Relocations:** `64`, `PC32`, `PLT32`, `32`, `32S`, `16`, `PC16`, `8`,
  `PC8`, `PC64`, `SIZE32/64`, `GOTPC32`, `GOTOFF64`, `GOTPCREL`,
  `GOTPCRELX`, `REX_GOTPCRELX` (mov relaxed to lea, call/jmp through the
  GOT to direct ones; the rest get a `.got` slot). Overflow is an error.
  No TLS, no shared objects, no dynamic relocations.
- **Output:** ET_EXEC with the script's PT_LOADs (empty ones dropped, as
  lld does; offsets congruent to addresses modulo the page size;
  executable sections padded with int3), `.symtab`/`.strtab`.
- `wldX86Length(code, at)` / `wldFindSIMD(code)`: the x86-64 instruction-
  length decoder behind the SIMD check.
- **Drivers,** with one command line (`tools/wld/wld_command.swift`): `/bin/wld`
  in Wiffer (`user/wld`), and `build/tools/wld` on the host, which
  `tools/wld/build-wld.sh` builds. They take the ld.lld options build.sh uses plus
  `--no-simd=a,b*`: `wld -T user.ld --gc-sections hi.o -o hi`.
  `WIFFER_NOLTO=1 ./build.sh` compiles plain objects; `WIFFER_LINKER=wld
  ./build.sh` (implies NOLTO) links the kernel and every program with it.
- Not done: SHF_MERGE string deduplication (merge sections are
  concatenated, so `.rodata` is a little larger than lld's), `.debug_*`
  (non-alloc sections are dropped), ICF.

### build

What `build.sh` does, without I/O (SELF_HOST_ROADMAP.md SH12). The caller
implements `BuildHost` (files, directories, `spawn`, `waitAny`, output);
`buildMain(host, options)` is the whole `wbuild` command. Drivers:
`user/wbuild` (Wiffer; toolset `swallow`: `/bin/swallow`, `/bin/wld` and
`/bin/wiffer-as`) and `tools/wbuild/build-wbuild.sh`, which builds
`build/tools/wbuild` for the build host (toolset `upstream`: build.sh's commands
and environment variables).

```
wbuild [target...]            all, or: kernel, rootfs, a program's name
wbuild -n | --dry-run         every command of a full build, in order; runs nothing
wbuild keys                   the cache keys
wbuild manifest [file]        the products' SHA-256, in sha256sum's format (build/manifest.sha256)
wbuild verify [file [target...]]   compare the products, or these targets', with a manifest; exit 1 if any differs
wbuild tar <out> <name>=<path>...   a rootfs archive on its own
wbuild jobs <file>            run a job list: `name [after a,b] : command args`
wbuild install                put build/kernel.elf and build/rootfs.tar into /boot, keep the running pair
wbuild install --previous     exchange the installed pair and the kept one
-j <n>  -m <MiB>  -B (ignore the cache)  --times (report each job as it ends, and the compiler's times and memory)
--stage1 (the compiler itself, too)  --toolchain upstream|swallow  --asm clang|swallow  --linker lld|wld  --nolto
--compiler swallow|swallow-programs|upstream|sil-route|sil-route-verified  --silopt 0|1|all (our optimizer passes, with sil-route only)
```

```swift
let tree = BuildTree(host)                       // manifests and globs; throws(BuildError) {message}
try tree.program("js")                           // libs, sources, flags, in build.sh's order
let plan = try buildPlan(tree, .upstream, BuildModes(), upstream)   // or .swallow; jobs: steps, needs, inputs, outputs
plan.commands                                    // the dry run
BuildKeys(host, plan).key(job)
BuildRunner(host, plan, BuildRunOptions()).run() // Bool
var s = BuildScheduler(needs:memory:maxJobs:memoryLimit:); s.next(); s.finish(i, ok:)
try buildTar(host, [BuildTarPart(name: ".", path: "rootfs")])       // [UInt8], ustar
```

- **Same commands as build.sh.** `WIFFER_PRINT_COMMANDS=1 ./build.sh` prints
  every command of a full build, shell-quoted, one per line, and runs
  nothing. `--hosttest build` requires `wbuild --dry-run` to print the same,
  in every mode. **Change a command in both** `build.sh` and
  `lib/build/build_toolset.swift`. Both take files in byte order
  (build.sh sets `LC_ALL=C`), whatever your locale.
- **`--compiler`** (`WIFFER_COMPILER`): the default is `swallow`: the kernel and the programs
  are made by our compiler alone (`BuildModes()`: `ownKernel`, `ownPrograms`), and
  `tools/swallow/compile/PROGRAMS` must list every program. Only their keys cover the compiler.
  `swallow-programs`: without the kernel. `upstream`: all by swiftc (`BuildModes.upstream`).
- **`--stage1`** (`WIFFER_STAGE1=1`, `BuildModes.stage1`; with the default compiler) also makes
  `build/user/swallow`, our compiler as a program for Wiffer, by itself. On the host it is the
  **reference for Wiffer's own build**: everything is made with our assembler, our linker and
  `buildTar`, `rootfs.tar` also has `bin/swallow` and `lib/libswiftUnicodeDataTables.a`, and
  `build/reference.sha256` is the manifest of it all. `tools/selfhost/mkimage.py` puts that on
  the disk as `/disk/src/wiffer.reference`.
- **In Wiffer** (`BuildToolset.swallow`): `cd /disk/src/wiffer && wbuild hello && wbuild verify
  ../wiffer.reference hello`. The commands are the reference's with `BuildToolPaths.wiffer` in
  place of `.host` (`--hosttest build` compares them), without llvm-nm and llvm-objdump: wld makes
  those checks. The list of the standard library's files is a job of its own
  (`build/stdlib.list`). `rootfs.tar` gets the running `/bin/swallow`, or with `--stage1` the
  new one, and `/lib/libswiftUnicodeDataTables.a`, so that what is installed can build again; where
  there are none (every image but the self-host one) nothing compiles, and the archive goes
  without. `tools/selfhost/rebuild.py` runs all that in QEMU and compares.
- **Keys.** Upstream: build.sh's own, so the two share `build/cache`.
  Wiffer's: the commands, the tools' contents
  and the inputs' contents, without permission bits, so a tree has the same
  keys in Wiffer and on the host.
- **Jobs** start in order as soon as their needs are done, within `-j`
  (default 4) and `-m` (a guess at each compile's peak memory, from its
  source size; for our compiler's programs measured, `buildOwnMemoryMB`). One that needs more than
  `-m`, such as the compiler itself, runs alone. In Wiffer `-m` is 3/4 of what is free. After a failure nothing new starts and running jobs finish.
  Each job's output is printed in one piece, in job order.
- **`rootfs.tar`** (`buildTar`): entries in byte order, all times 0, owner
  root, mode 0755 for directories and `bin/`, else 0644. Same files, same
  bytes, on any machine. Names over 255 bytes (or that ustar can't split)
  are an error. build.sh uses bsdtar, but for `WIFFER_STAGE1=1`.
- **`install`** (in Wiffer only; `BuildHost.bootDirectory`, `rename`, `sync`,
  `freeSpace`, `running` are for it) first checks the files (an ELF64 x86-64
  kernel linked high, a whole ustar archive, their hashes if there is a
  `build/manifest.sha256`, the room on `/boot`, both entries in
  `limine.conf`). It copies the installed pair to `kernel.elf.prev` and
  `rootfs.tar.prev`, for `wiffer-previous`, and then replaces it. The two
  entries never change at once and an entry under change has no kernel until its
  rootfs is there, so after a power cut at any point one of them boots, and
  none boots a kernel with another build's rootfs; the states are listed in
  `build_install.swift`. Run it again after a cut.
- **What `wiffer-previous` boots.** Only a pair known to boot replaces it:
  if the installed pair isn't the running one (`bootInfo`), as after two
  installs without a reboot, that pair is replaced for good, `.prev` stays, and
  wbuild says so. `--previous` exchanges the pairs whether they booted or not.
- A manifest may not name files outside the tree, and circular `DEPS` are an
  error.

### swallow

Swallow's front end (SELF_HOST_ROADMAP.md SH4): Swift source to syntax trees
and diagnostics, on the vendored swift-syntax. I/O-free. Marked `SLOW`: its
host tests run only as `./run.sh --hosttest swallow`.

```swift
let front = SwlFrontEnd(configuration: SwlBuildConfiguration(target: .wiffer, conditions: ["DEBUG"]),  // or .linuxRaw
                        limits: SwlLimits(),          // SwlLimits(stack: 8 << 20) for a bigger stack
                        standardOperators: false)     // true: stdlib operators built in, no stdlib sources needed
front.addModule("Swift", stdlibSources)               // [SwlSource(path:, bytes:)]
let main = front.addModule("main", sources)           // sees operators of the modules before it
for f in main.files { f.tree; f.resolved }            // as written; #if removed and operators folded
for d in front.diagnostics { print(front.format(d)) }
front.hasErrors; front.files; main.operators; front.parseOnly(source)
```

- `SwlFile`: `index path source tree resolved diagnostics isOverLimit
  roundTrips treeHeight`. `range(of: node)` and `offset(of: position)` map
  `resolved` back to bytes of the file; `location(offset)` gives a 1-based
  line and byte column. `#sourceLocation` is not applied.
- `SwlDiagnostic`: `severity message id file range notes fixIts`. `file`
  indexes `front.files`, ranges are byte offsets (`SwlRange`), and nothing in
  it refers to the tree.
- `SwlLimits`: `nesting treeHeight fileSize diagnostics`. A file over a limit
  gets one error, and its `resolved` is just `tree`.
- Bad input gives diagnostics, never a trap. A module may redeclare another
  module's operators, but not its own.
- The vendored SwiftSyntax API is available in the same module. An
  `Identifier` does not keep its token's arena alive, and an `ExprSyntax`
  string literal traps if it isn't valid: use those for constants only.
- **The compiler** is `tools/swallow/compile/` ("sillower" below has its options): the host's
  `build/tools/swallowc/swallow`, and, after `WIFFER_STAGE1=1 ./build.sh`, `/bin/swallow` inside Wiffer.
  `wbuild` runs it. By hand, in `/disk/src/wiffer` after a `wbuild hello`, which makes `stdlib.list` and the two `.o` of libwiffer (`build/x.list`: your sources, a path in each line,
  `main.swift` and libwiffer's among them; the shell's lines are too short for them):

  ```
  swallow -o build/x.o --outline build/x.outline --stdlib @build/stdlib.list --module x @build/x.list
  wld -T user/user.ld --gc-sections -z max-page-size=0x1000 build/x.o build/user/start.o build/user/font.o /lib/libswiftUnicodeDataTables.a -o build/x
  swallow check build/x.outline build/x
  ```

  `wbuild -n hello` prints these for a real program. There are no search paths and no `import` of
  modules from elsewhere: every source is named, on the command line or in a list. The paths that `--stdlib` needs are relative, so run it from the tree's root. Wiffer has no
  environment: settings such as `SWALLOW_TIMES=1` go in front of the other arguments.
- **Host driver of the parser alone:** `tools/swallow/driver/build-driver.sh` builds
  `build/tools/swallow`: `parse [--dump] [--time] <files|@list>` and
  `check-syntax [--target wiffer|linux-raw] [-D name] [--resolved] [--time]
  [--module name] <files|@list>`. Exit 1 on errors, 2 on bad usage.

**Declarations (SH7).** `SwlSema` says what every declaration means. Design notes: the
top of `swl_sema.swift`.

```swift
let front = SwlFrontEnd(configuration: c)      // modules: SwiftShims (lib/swallow/shims), Swift, then yours
let sema = SwlSema(front)
sema.checkAll(sema.modules[2])                 // or ask about single declarations, on demand
sema.diagnostics
if let body = sema.checkBody(of: function) { body.nodes; body.children(body.root) }   // the typed tree
```

- Names: `lookupUnqualified(_:from:)`, `lookupMembers(_:of:from:)`. Types (interned
  numbers): `interfaceType(of:)`, `valueType(of:)`, `params(of:)`, `resultType(of:)`,
  `thrownType(of:)`, `rawType(of:)`, `text(_:)`.
- `signature(of:)`: a `SwlSignature` with `reduce`, `protocols(of:)`, `superclass(of:)`,
  `isClass`, `conforms(_:to:)`. `conformances(of:)`, `requirements(of:)`, `witness(for:in:)`.
- `storedProperties(of:)`, `enumElements(of:)`, `storage(of:)`, `isStored(_:)`, `access(of:)`,
  `overridden(by:)`, `facts(of:_:)`.
- `tools/swallow/oracle/compare.sh [stdlib|cases|kernel|swallow|<program>|all]` compares
  every fact with the pinned `swiftc`; `allow.txt` lists the accepted differences.
  It needs `build/silcorpus/cmd`; the first run takes about 4 GB. `x:<what>` compares
  the typed bodies.

**Bodies (SH8).** `checkBody(of:)`, `checkInitializer(of:)`, `checkDefaultArgument(of:_:)`,
`checkRawValues(of:)`, `checkTopLevel(_:in:)` each give a `SwlBody?`: one flat array of
`SwlNode`, described kind by kind in `swl_expr_tree.swift`. A node has its kind, flags, type,
source range and, for a reference, the declaration (`decl`, an index into `sema.decls`) and
its generic arguments. Every implicit conversion, load and default argument is a node, and
so is every component of a key path. What a node makes available to the expressions in it (an
opened existential, a collection's element) is an `openedValue` there.
Conformances aren't stored: `sema.conformance(of:to:)`. `body.closures` has the captures,
`body.loops` what a `for` calls, `body.nested` the bodies of local functions.
`expressionFacts(of:_:body:)` prints a tree. The solver's design notes and limits are at the
top of `swl_expr.swift`.

### silgen

Swallow's checked trees to raw SIL in `nativesil`, as `swiftc -emit-silgen` makes it
(SELF_HOST_ROADMAP.md SH9). DEPS `swallow nativesil`, I/O-free, marked `SLOW`. In development:
the known gaps are in `lib/silgen/README.md`, and those of the checker, some of them wrong code
without a message, in `lib/swallow/README.md`.

```swift
let e = SgnEmitter(sema, moduleName: "main")
e.stack = 8 << 20              // of the thread it runs on; 1 MiB if not set
e.emitModule(main: file)       // e.module: NsilModule; e.errors: what couldn't be made, and where
```

- `beginLibrary()` and `load(_:)` make a library's functions one by one, on demand. Nothing may
  use the module after its `SgnEmitter` is gone.
- It recurses on the depth of expressions; with half of `stack` used the program is an error
  with a place.
- Host tools: `tools/swallow/silgen/` (`build.sh`; `compare.py ours.sil theirs.sil` against
  `swiftc`; `generated.sh`, random programs compared with it), and `tools/swallow/compile/` (source to object with our own passes and back end).

### nativesil

SIL as Swift objects: the API of `swiftc`'s Swift `SIL` module (`Function`,
`BasicBlock`, `Instruction`, `Builder`, `Type`, `Cloner`, ...), compiled from
`vendor/swift-compiler-sources` over our own storage (SELF_HOST_ROADMAP.md SH5).
`lib/nativesil/README.md` is its reference: the rules for clients (the module
owns every node and must outlive all references), registering declarations,
making instructions (`Builder` or `NsilInstSpec`), verifying, known
differences. Upstream's SIL diagnostics are there by name: passes report through
`ast.diagnose`, which sets `ast.hadError` and calls `ast.diagnosticHandler`. Facts about a
declaration that text lacks and a client can set: `nsilFullName` (with argument labels),
`nsilLetLoc`, `nsilWrappedName`, `nsilSetInitAccessors`; which message needs which is in
`lib/silopt/README.md`. Two hooks for a client:
`ast.stdlibDeclProvider`, and `module.overloadChooser` for a call whose requirement SIL text
doesn't tell apart. Don't edit `nsil_*_generated.swift` (`tools/swallow/gen_nsil_*.py`).

### siltext

Reader and printer for the SIL text the pinned `swiftc` prints
(SELF_HOST_ROADMAP.md SH5). I/O-free, streaming, no deps; malformed text is an
error with a position.

```swift
let ctx = StxContext()                                     // interns names and types: equal ids, same type as written
let reader = StxReader(ctx, mode: .printed, ...)           // .source for hand-written SIL; limits:, read: (a chunk source)
while let item = try reader.next() { out(StxPrinter(ctx).print(item)) }   // throws(StxError)
ctx[t]; ctx.elems(t); ctx.text(t); ctx.functionType(t)     // structured types
```

- `StxFunction`: linkage, attributes, type, effects, optional `StxBody` (flat
  arrays `blocks`, `blockArgs`, `insts`, `args`, side tables for debug
  variables and locations). `StxUses` gives uses, predecessors, successors.
- The instruction grammar is one table, `StxGrammar` in `insts.swift`. Unknown
  opcodes and attributes are errors.
- `StxTypeTable`: the types SIL headers declare; `add(declarationText)`,
  `addShims()`, `endLibrary()`, `members(t)` (generic arguments substituted),
  `triviality(t)`. No layout.
- With `reader.recordsLines`: `StxBody.lines`, `StxFunction.line`, and
  `reader.declarationLines` (the first line of each `.declaration`).
- Tests: `./run.sh --hosttest siltext`; with `SILTEXT_CORPUS=build/silcorpus`
  also the real SIL of every binary (`tools/swallow/silcorpus/corpus.sh`).

### silload

SIL text into NativeSIL and back (SELF_HOST_ROADMAP.md SH5), between `siltext`
and `nativesil`. I/O-free. `lib/silload/README.md` is its reference, with what
doesn't load and what printing loses.

```swift
let l = SldLoader(table)                    // a StxTypeTable with the module's declarations
let errors = l.load(items)                  // [SldError]; everything else is loaded
SldPrinter(l).text(); SldPrinter(l).text(function)   // the module; one function
```

The loader owns the module and must outlive every reference into it. For one body
at a time: `declare`, `loadBody`, `module.eraseBody`.

`sldVerify(f, context, lifetimes: .complete, limit:)` returns `[SldVerifierError]`:
structure, dominance, types, flow and ownership, then upstream's Swift verifier. It
never traps on bad SIL, which upstream's does, so don't call that one directly. Use
`.incomplete` for SILGen's output. Its `.memory` step checks that memory is initialised
where it is read and destroyed once.

SIL text prints a protocol requirement without its argument labels, so `init(_:)` and
`init(truncatingIfNeeded:)` can be the same reference. A call that fits two
implementations stays as it is.

### silopt

`swiftc`'s Swift optimizer (its `Sources/Optimizer`) over `nativesil`, with what is C++
below it upstream: dominators, loops, callees, pass manager, inliner, devirtualiser,
the generic specialiser, ownership lowering, the mandatory passes, sil-combine,
simplify-cfg, SROA and ARC (SELF_HOST_ROADMAP.md SH5, SH9).
`lib/silopt/README.md` is its reference, with the differences from upstream. Function
bodies, witness tables and vtables can come in on demand (`functionLoader`,
`module.witnessTableLoader`, `module.vTableLoader`).

```swift
let manager = SoptPassManager(module, SoptOptions())
manager.run(named: ["simplification"]); manager.run(pipelines: SoptPipelines.performance())   // returns the names it doesn't have
manager.errors                                                              // with options.verifyEach
```

There is one inliner, `context.inlineFunction(apply:mandatoryInline:)`. `SoptOptions` for
Embedded without `sil-opt`'s habits: `isEmbedded`, `linkedFunctions`, `preservesDebugInfo`;
`dropsDebugInfo` erases debug variables as soon as a body is loaded, which changes no code.
`SoptPipelines.diagnostic(optimizing:)` takes raw SIL to canonical SIL and reports what is wrong with
the program through `ast.diagnose`; `ast.sourceNode` tells it what a location stands for in the
source. For -Onone also set `preservesDebugInfo`.
With `manager.watchesCalls = true`, `manager.lostCalls` lists the calls that a pass erased
without a reason.

### sillower

NativeSIL to machine code through `codegen` (SELF_HOST_ROADMAP.md SH6).
DEPS `nativesil codegen`, I/O-free. What it can't lower is an error that names the
instruction; then there is no object.

```swift
let layouts = SlwLayouts(ast)                  // set declInfo: alignment, C types
try layouts.layout(type)                       // SlwLayout: size stride align spare xiCount leaves; classInstance(type)
let m = SlwModule(silModule, layouts, SlwOptions())   // .kernel .dataAlias .noSIMD .copiesWords .separate; defined:
m.lower(roots: silModule.functions.filter { m.isRoot($0) }); m.problems; m.largestFrames
let elf = try m.finish()                       // throws(SlwError)
```

The SIL loader must outlive the `SlwModule`. Layouts are upstream's, bit for bit.
`loadBody` and `dropBody` let the caller keep one body in memory at a time.
`.separate` is for a program of several objects with Swift code: public functions are
roots, and what other objects may have a copy of is weak.
Host tools in `tools/swallow/silroute/` (`build-silroute.sh`):
- `silroute layouts|object|missing|ops|check`. `object` takes `kernel`, `--verify`
  (`sldVerify` on every body), `--optimize` (`silopt` first; build with `--silopt`) or `--silgen
  <Swift.sil>` (the -Onone passes, for `-emit-silgen` text), `--outline <file>`,
  `--no-inline` (without the back end's inliner, for a program that isn't optimized), `--separate`
  and `--decls <module.sil>`. `check <sil> <program> [entry]` looks for functions the program
  uses that aren't in it; it reads the lists `out.o.inlined` and `out.o.unreached`.
- The whole compiler is another tool, `tools/swallow/compile/` (`build.sh`, output in `$OUT`):
  `swallow [-Onone] [--kernel] [-D condition] [--verify] [--sil file [--stop raw|canonical|optimized]]
  [--outline file] -o out.o --stdlib @<$OUT/stdlib.list> --module name file...`, run from the
  repo's root. Exit status 0 only without any error. `swallow check <outline> <program>` is
  `silroute check`.
- `run/`: `slwrun [--linux] [--foreign] <program>` runs a Wiffer or static Linux program
  in the x86 interpreter; `--profile <file>` counts instructions, and `run/profile.py` compares
  the counts of two builds by function.
- `boxes.py`: what each box and closure has to release (`SILROUTE_BOXES=<file> silroute object`)
  against the code of its destroyer.
- `layout_oracle.py` (layouts against `swiftc`), `answers.sh` (programs built both ways).

`tools/swallow/embedded/run.py <workdir> [--update] [--onone] [name...]` does the same for
the programs of `vendor/swift-tests/embedded`; `floor.txt` has each one's result.

### codegen

Swallow's machine-code back end (SELF_HOST_ROADMAP.md SH6): a machine-level SSA
IR in, an ELF64 relocatable object out, through `lib/asm`. I/O-free. It knows
nothing about SIL or Swift types.

```swift
let m = CgModule(CgOptions())         // features (popcnt lzcnt bmi sse41), framePointers, separateTraps, check
let sig = try m.signature(CgSignature(.swallow, [CgParam], [CgType], canThrow: true))   // or .c (SysV); isCoroutine:
let s = m.symbol("name", .hidden)     // .external .internal .weak .weakHidden; m.setLinkage(s, ...)
try m.define(CgData(symbol:, bytes:, size:, align:, relocs:, writable:, section:, retain:))
let f = CgFunction(m)                 // reusable for every function
f.begin(symbol: s, sig: sig)          // then f.noSSE, f.section, f.align, f.retain
f.block(cold:); f.param(block, type); f.start(block); f.arg(k); f.slot(size:align:)
// ... builder calls, one terminator per block ...
try m.compile(f); let elf = try m.finish()      // m.trapSites, m.stats; throws(CgError)
```

- **Types:** `i1 i8 i16 i32 i64 f32 f64 v128`; pointers are `i64`. No
  aggregates: use scalars or slots. An `i1` is exactly 0 or 1; the bits of a
  register above any other width are unspecified, in calls too.
- **Builder:** `iconst fconst vzero symaddr symabs slotaddr`, `bin un checked conv
  icmp fcmp select funnel`, `load store ptradd`, `atomicLoad atomicStore
  atomicRMW cmpxchg fence barrier`, `alloca stacksave stackrestore`, `call`
  (`indirect:` for a pointer), `beginCoroutine endCoroutine`, `machine syscall
  trapif`. Terminators: `jump br switch_ ret yield tailcall trap`; `switch_`
  and `yield` targets take no arguments.
- **Expansions:** `divide`, `addWide subWide mulWide divWide shiftWide icmpWide
  checkedWide umulWideChecked` (128 bits), `copyMemory`, `zeroMemory`,
  `libcall`, `math`. `cgParseBuiltin(name)` and `f.builtin(b, operands)` do Swift's
  `Builtin` operations; `cgLoweringBuiltins` lists those that need type layout.
- **The `.swallow` convention:** self or a closure context in `%r13`, given back
  unchanged; at most 7 integer and 8 float results (`CgSignature.fits`); a throw
  is the carry flag, so `call; jc`. A coroutine's frame stays on the caller's
  stack: begin and end must nest.
- `cgVerify` checks IR, `cgDump` prints it, `cgClassifyC` is SysV's struct
  classification. An independent checker (`check`, on in the tests) proves each
  register allocation. No debug or unwind info.
- **Optimiser:** on by default. `CgOptions`: `optimize` (values, branches, slots, loads and
  stores), `mergeTails` (equal ends of blocks), `mergeFunctions` (equal functions share one
  address), `frameBaseUses`; `inline` with `inlineLimits`, which compiles nothing before
  `finish()`: off here, on in `SlwOptions(optimized: true)`, the default there. Checks for
  overflow and comparisons that ranges prove needless go (`ranges.swift`). `m.unreached` lists the references that were proved unreachable, and the addresses passed to inlined functions that don't use them.
- Hints for it: `f.store(..., padding: n)` may also write the `n` bytes behind (nobody may
  read them until they are written again), `f.assumeNonNegative(v)`,
  `f.slot(..., temporary: true)`.
- Each instruction owns its operands in the pool; `cgVerify` refuses shared ones.
- `lib/asm`'s `AsmEmitter` and object writer (`emit.swift`, `objwriter.swift`) are
  the binary encoder under it; `mergeTails()`, then `threadJumps()`, before its `finish()`.
- Tests: `CG_SEED CG_COUNT CG_SIZE CG_DUMP CG_TRACE CG_QEMU CG_NOQEMU CG_DAMAGE`;
  `fixtures/src/gen.sh` rebuilds the clang fixtures.

---

## 8. Writing and testing a library

```
lib/<name>/
  *.swift          the library: no imports, no libc, no Foundation, no syscalls
  DEPS             other libs it uses (optional)
  SRCS             repo files outside lib/ it compiles (optional; e.g. surface.swift)
  USERSRCS         files for user programs only (optional; lib/gui uses it for libwiffer/gui)
  TESTSRCS         extra files for the host test only (optional; lib/vk uses venus's fake host)
  tests/*.swift    host tests: exactly one `func libTests(_ t: Tests)` across them
  fixtures/        test inputs, read from the repo root
```

```
./run.sh --hosttest              # every lib with tests/
./run.sh --hosttest html css     # just these
```

Each run first compiles the lib freestanding for `x86_64-unknown-none-elf`
(so host-only constructs fail), then builds and runs the host binary.
`hosttest/guard.c` fails runaways: `WIFFER_HOSTTEST_MAX_MB` (default 1024),
`WIFFER_HOSTTEST_MAX_SECS` (240; 600 for a lib with a `SLOW` marker). `WIFFER_HOSTTEST_JOBS` sets parallelism (4).

```swift
func libTests(_ t: Tests) {
    t.section("parse")
    t.check(cond, "label", "optional detail")
    t.equal(got, want, "label")                       // Equatable, String, Int, [UInt8]
    let data = t.readFile("lib/mylib/fixtures/x.bin") // nil (and a failure) if missing
    t.fuzz("parser", seeds: [data!], iterations: 2000) { bytes in _ = myParse(bytes) }
}
// also: TestRandom (next, below), hex(_:), unhex(_:)
```

`hosttest/host.h` has loopback TCP and popen helpers for live tests
(`host_tcp_connect`, `host_popen`); tests only, never in a library.

---

## 9. Gotchas

* A new top-level name that clashes with any other file in the same binary
  is a compile error only in binaries that include both: run
  `./build.sh` (all programs), not just one lib's host test.
* `Time.now` has 10 ms resolution; `Time.sleep` rounds up to 10 ms.
* `print` goes to fd 1, which may be a pipe; `debugPrint` goes to the serial
  log (what `./run.sh` prints in your terminal), useful in GUI programs.
* Window buffers are replaced on resize: never keep a `Surface` from before
  `adoptResize()`.
* `wait()` needs the window fd too if you also wait on sockets; `App.watch`
  and `dynamicWaits` do that for you.
* A non-blocking `Socket.receive` throws `EAGAIN` instead of returning
  empty; empty means end of stream.
* Unknown symbols at link (e.g. `sin`, `malloc`, `strlen`) mean you used
  something libc would provide: find the Swift alternative (section 3).
* The shell has no quoting: `myprog "a b"` passes `"a` and `b"`.
* Builds can take very long when the machine is loaded (IDE indexing, many
  QEMUs); that's load, not a hang.
