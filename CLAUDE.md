# Wiffer

A hobby x86_64 OS in Embedded Swift: kernel, ring-3 user programs, a
desktop, networking, TLS, and a web browser with its own JavaScript engine.
No third-party code beyond the toolchain, Limine, fonts, and pinned
Swift-project sources under `vendor/` (Apache 2.0 with the Runtime Library
Exception; each has `SOURCE`, `LICENSE.txt`, `PATCHES.md`).

## Read first

- **`SDK.md`**: the API reference for user programs, libwiffer, the
  syscall ABI and every `lib/` library. Read it before reading sources, and
  update it in the same change when you alter a public surface (a syscall,
  libwiffer, a library's entry points).
- `BUILDING.md`: build caching and parallelism.
- `lib/README.md`: library layout and rules.
- `ROADMAP.md` / `JS_ROADMAP.md` / `VENUS_ROADMAP.md` / `USB_ROADMAP.md` /
  `SELF_HOST_ROADMAP.md`: what is done, what is open, and design decisions.
  Check them before starting a feature.
  VENUS_ROADMAP.md is the plan for Vulkan via virtio-gpu Venus (VK0–VK10).
  USB_ROADMAP.md is the plan for xHCI and USB HID (USB0–USB8).
  SELF_HOST_ROADMAP.md is the plan for Swallow, our own Swift toolchain, and self-hosting (SH0–SH14).
- `BUGS.md`: past review findings and what is still open.

## Commands

```
./build.sh                       # kernel, /bin programs, ISOs, by our own compiler, Swallow (SH10; cached; WIFFER_REBUILD=1 forces). Makes the compiler first, with swiftc: ~9 min, 6.3 GB, again after changes to it, build.sh or the toolchain
./run.sh                         # boot in QEMU (desktop); --nographic, --nodesktop, --uefi, --smp N, --usbdisk IMG, --nousb
./run.sh --hosttest [lib...]     # lib/ host tests: fast, no QEMU. Run these first.
./run.sh --hosttest swallow      # slow (~10 min, 8 GB): lib/swallow, the vendored parser tests, fuzzer, whole-tree parse (SH4). Only runs when named
./run.sh --hosttest swallow-stage0  # slow (~5 min, 6 GB): vendored SwiftParser, one module, parses the tree (SH0)
./run.sh --test                  # full headless QEMU harness (slow); also --test --uefi
python3 tests/serial_session.py --web-only   # just the web part of the harness
python3 tests/live_sites.py [url...]          # browse live sites, report errors + screenshots (manual; needs internet)
./run.sh --selfhost              # boot the GPT disk with the checkout on it (8G RAM; UEFI if OVMF is found, or --bios); --test --selfhost adds its harness sections
WIFFER_STAGE1=1 ./build.sh       # also /bin/swallow and build/reference.sha256: what a --selfhost machine needs to build Wiffer (~13 min more, 6 GB)
WIFFER_STAGE1=1 ./run.sh --test --selfhost  # Wiffer also builds hello (with KVM fetch, too), compared with the host's
tools/selfhost/rebuild.py hello  # Wiffer builds it in QEMU, compared with the host's bytes; also kernel, all, swallow, --install, --edit hello, --harness (slow: `all swallow` 15 min with WIFFER_KVM=1, 4 h without KVM)
WIFFER_COMPILER=upstream ./build.sh  # all by swiftc: is a failure our compiler's? The same variable works with ./run.sh --test; swallow-programs: only the kernel by swiftc. A new program must be listed in tools/swallow/compile/PROGRAMS
WIFFER_COMPILER=sil-route ./build.sh  # swiftc's SIL through our back end (SH6; needs zstd); the same variable works with ./run.sh --test; WIFFER_SILOPT=all: with our optimizer passes (SH5)
WIFFER_PRINT_COMMANDS=1 ./build.sh  # print every build command, run nothing; `--hosttest build` compares it with wbuild
./run.sh --test262               # host test262 for lib/js (floors: lib/js/tests/test262-floor.txt)
./run.sh --gpu / --venus         # virtio-gpu 2D (virtio-vga) / 3D+Venus (virtio-vga-gl; Linux host, or macOS after tools/build-qemu-venus-mac.sh: VENUS_ROADMAP.md VK0)
./run.sh --test --gpu            # harness plus the `gpu` section; --test --venus adds `venus` (SKIP without host support)
python3 tests/serial_session.py --venus-only   # just the venus sections (WIFFER_KVM=1; WIFFER_VENUS_ICD=all: real GPUs, not lavapipe)
```

A change is verified when the relevant `--hosttest` libs pass and, for
kernel or program changes, `./run.sh --test` exits 0 with no `FAIL` lines.
Say which of these you ran and which you didn't. For changes to our compiler,
`./run.sh --hosttest swallow silgen silopt sillower codegen` as well.

## Rules

- **Embedded Swift everywhere.** Swift over C/asm in the kernel too; C or
  assembly only where Swift can't express it (`cpu.S`, `start.S`).
- **No C libraries**, for any subsystem (TLS, JS, codecs, fonts): write it
  in Swift.
- **Embedded subset**: no `any`, no reflection, no Foundation, no `weak`
  (`unowned(unsafe)` instead), typed throws. Details in `SDK.md` section 3.
- **One module per binary**: prefix library names (`htmlParse`,
  `CSSToken`, `tlsHKDF`) so nothing clashes across libs and programs.
- **Hostile input** in `lib/`: never trap on bad data; explicit limits;
  no recursion on input depth.
- Don't remove `-Xfrontend -disable-swift-specific-llvm-optzns` from
  `swiftc`'s flags (Swift's LLVM ARC passes broke Array copy-on-write). It
  only concerns `swiftc` builds: Swallow doesn't use LLVM.
- Don't edit generated files: `lib/nativesil/nsil_*_generated.swift` (from
  `tools/swallow/gen_nsil_*.py`), `lib/js-dom/jsdom_generated.swift` (from
  `lib/js-dom/idl/` via `tools/gen_bindings.py`), `lib/html/HTMLEntities.swift`
  and `HTMLNames.swift` (from `lib/html/tools/`).

## Gotchas

- IDE / SourceKit diagnostics are noise (whole-module builds): trust
  `./build.sh` and `./run.sh --hosttest`.
- Don't run two builds in one checkout at once (shared output paths).
- Builds and QEMU tests get very slow when the machine is loaded (indexing,
  many QEMUs). That is load, not a hang.
- QEMU's monitor socket takes one client: harness code shares a connection.
- Frequent merge hot spots: `selftest.swift` call list, `kernel.swift` init
  order, `build.sh`, the shell command table, `tests/serial_session.py`,
  `JSRealm.installBuiltins` / `JSIntrinsic`, and `test262-floor.txt`
  (resolve by union, the higher value per floor line).
- A build command lives in two places, `build.sh` and
  `lib/build/build_toolset.swift` (wbuild): change both.
- The harness's file counts (e.g. `df`) are deliberately loose; don't
  re-hard-code them.
