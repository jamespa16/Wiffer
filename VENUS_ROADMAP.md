# Venus Roadmap: Vulkan through virtio-gpu

**Venus** is the virtio-gpu protocol for running Vulkan in a guest: the guest
serializes Vulkan commands into a shared-memory ring, and the host
(virglrenderer inside QEMU) replays them on the host's real Vulkan driver. On
Linux guests the guest side is Mesa's `venus` driver. This document plans the
Wiffer equivalent: a pure-Swift virtio-gpu driver in the kernel, plus a
pure-Swift Venus encoder and a Vulkan-shaped API in `lib/` for ring-3
programs.

It sits beside ROADMAP.md and JS_ROADMAP.md and uses the same rules: phases
land one at a time, each has a "Done when", and SDK.md is updated in the
same change as any public surface.

Phases are named **VK0–VK10** (ROADMAP.md already has a Phase V and G4).

**Status (2026-12-05): VK0–VK10 are done.** The Goal below holds on the
Linux host (lavapipe, an RTX 5090 and RADV, all through Venus):
`./run.sh --test --venus` runs vkinfo, vktest, `vkcompute --check` and
vkspin in a window. Each phase's "As built" note records what was built
and verified; what is left is under "After VK10".

---

# Goal

A ring-3 program opens a window, creates a Vulkan instance and device
through Venus, renders a spinning shaded mesh with a graphics pipeline, and
shows it in its window. A second program runs a compute shader and checks the
result. The harness runs both whenever the host offers Venus, and skips them
cleanly when it doesn't.

Not goals: a Vulkan ICD/loader with a C ABI, a GLSL compiler, OpenGL (virgl),
WebGL, or running unmodified third-party Vulkan programs.

---

# The host problem (read this first)

Venus has to be supported on the **host** side too, and the current dev
machine can't run it yet.

- **This Mac's QEMU** (Homebrew 11.1.3) has `virtio-gpu-pci` and `virtio-vga`
  with `blob`/`hostmem`, but **no `virtio-gpu-gl-pci`**. It was built without
  virglrenderer, so it can't run 3D or Venus. Checked with
  `qemu-system-x86_64 -device help`.
- **QEMU's documented Venus setup** is
  `-device virtio-gpu-gl,hostmem=8G,blob=true,venus=true`. Blob resources need
  a shareable memory backend
  (`-object memory-backend-memfd,... -machine memory-backend=...`), and it
  needs virglrenderer ≥ 1.0 built with Venus enabled. Mesa's Venus docs list
  Linux as a host requirement.
- **macOS hosts** aren't supported upstream as of this writing. QEMU ties
  virtio-gpu-gl to OpenGL, and macOS has no GL display backend. A March 2026
  QEMU series decouples Venus from `CONFIG_OPENGL` (MoltenVK is its example
  host). A December 2025 RFC from the UTM project adds Venus on macOS hosts,
  with most of the work going to virglrenderer. I didn't confirm whether
  either has merged. memfd and udmabuf, which the blob path uses on Linux,
  don't exist on macOS.

**Plan:** split the work so most of it runs on stock QEMU:

| Work | Stock QEMU (this Mac) | Venus host (Linux, or patched QEMU) |
|---|---|---|
| VK1 modern virtio transport | yes | yes |
| VK2 virtio-gpu 2D display, cursor | yes | yes |
| VK3 blobs, host-visible BAR | partly (`blob=true`, guest blobs only) | yes |
| VK3 3D contexts, capsets, fences | no | yes |
| VK5 protocol codegen, host tests | yes (no QEMU at all) | yes |
| VK6–VK10 Venus runtime, Vulkan, demos | no | yes |

**Decided (2026-12-04): both hosts, Linux first.** Development moves to a
Linux machine.

1. **Linux (primary):** QEMU + virglrenderer with Venus. This is the
   documented path and the one most likely to just work. Lavapipe
   (software Vulkan) lets a machine without a suitable GPU, or CI, run the
   `venus` tests.
2. **macOS (secondary, tracked):** a locally built QEMU with the no-GL
   series + virglrenderer + MoltenVK, once those patches merge or are stable
   enough to carry. Until then, the Mac runs everything in the "stock QEMU"
   column, and `--venus` reports that the host lacks support.
3. **UTM's fork:** only for trying things by hand. It doesn't fit `run.sh`
   or the harness.

---

# Where we are

All phases are done (see the status line at the top). The list below is
the starting point as it was before VK1, kept for the record.

What this builds on (from the code, 2026-12-04):

- **PCI** (`pci.swift`): config-space enumeration via I/O ports, BAR
  sizing including 64-bit and prefetchable BARs, `lspci`. **No capability-list
  walker** beyond what MSI-X needs (`pciEnableMSIX` in virtio_net.swift).
- **virtio**: (before VK1) `virtio_blk.swift` and `virtio_net.swift` used only the
  **legacy 0.9.5 I/O-port transport** (`disable-modern=on` in run.sh).
  virtio-gpu has **no legacy interface** (modern ID 1af4:1050), so it needs
  the virtio 1.x PCI transport: capability structures, `common_cfg`,
  `notify`, ISR, device config, and the shared-memory capability.
- **Memory**: physical memory is identity-mapped, so a pointer is its DMA
  address. `mapMMIO` (vmm.swift) maps device memory **uncached only**, from a
  bump allocator in a 512 GiB window that **never unmaps**. `PTE` knows
  the PAT bit positions, but nothing programs `IA32_PAT`, so there is no
  write-back or write-combining mapping for device memory.
- **Display**: Limine hands over a linear framebuffer. The compositor
  (`compositor.swift`) draws into a RAM back buffer and copies damaged rects
  to the framebuffer ("never read the framebuffer"). The mouse cursor is
  composited in software. QEMU runs with its default VGA and `-m 1G`.
- **Windows for processes** (Phase 6F): `win_create` maps a contiguous
  0x00RRGGBB buffer into the process. `win_present(fd, rect)` damages it, and
  the compositor reads it through the identity map. Events come in on the fd,
  which works with `wait`.
- **Syscalls** are numbered up to 61 (`getrandom`, `time`); 99 is for
  selftests.
- **Codegen precedent**: `tools/gen_bindings.py` generates
  `lib/js-dom/jsdom_generated.swift` from IDL. Generated files are never
  edited by hand.

---

# Design decisions

- **Kernel thin, user space thick (as in Linux).** The kernel owns the
  device: queues, resources, contexts, fences, BAR mappings, and per-process
  accounting. Venus encoding, object IDs, the command ring and the Vulkan
  API all live in user-space libraries. The kernel never parses Venus
  streams; it passes opaque `SUBMIT_3D` buffers through, checking only their
  sizes.
- **No Mesa, no C.** The Venus encoder/decoder is Swift, generated by our own
  tool from the Khronos registry (`vk.xml`) plus the Venus protocol's extra
  definitions (`VK_EXT_command_serialization`, `VK_MESA_venus_protocol`).
  The registry XML is pinned input data, like WebIDL and test262, not
  linked code. **Decided (2026-12-04): vendor them** under `tools/venus/`
  ("spec is spec"), pinned, with their source and version recorded next to
  them. No third-party *code* is vendored: Mesa's and venus-protocol's
  Python generators are not used; `tools/gen_venus.py` is ours.
- **A Swift-native API, not a C ABI.** `lib/vk` offers Swift types
  (`VKInstance`, `VKDevice`, `VKBuffer`, ...) with typed throws and
  value-type create-infos. There is no `vkGetInstanceProcAddr`, no loader,
  and no `pNext` chains except the few structs we need, which are modeled
  as enums. The generated layer underneath is close to the wire format.
- **Subset first.** Only what the demos need: instance and physical device,
  device and one queue, memory, buffers, images, image views, samplers,
  descriptor sets, compute and graphics pipelines (dynamic rendering, no
  render-pass objects at first), command buffers, fences, and timeline
  semaphores. Everything else is generated but unused, or left out of
  generation.
- **Shaders are SPIR-V, built without glslang.** Venus passes SPIR-V
  through to the host driver, so we only need to *produce* SPIR-V. A small
  `lib/spirv` module builder (types, constants, functions, a handful of
  instructions) is enough for the demos. **Decided (2026-12-04): shaders
  are built in Swift with `lib/spirv`.** No glslang and no checked-in
  `.spv` blobs. `spirv-val` is an optional host-test check when installed.
- **Presentation by readback first.** VK9 renders to an image, copies it
  into a host-visible buffer, and copies that into the window buffer. That
  is slow but simple and keeps the compositor unchanged. Zero-copy scanout
  (blob scanout, GPU compositor) comes later, in "After VK10".
- **The host is trusted, its data isn't.** Replies, capsets and EDID from
  the device are bounds-checked like any `lib/` input. The rule "never trap
  on bad data" applies to the decoder. A Venus `VK_ERROR_DEVICE_LOST` turns
  into a typed error, not a panic.
- **Device presence is optional.** No virtio-gpu means the Limine
  framebuffer path exactly as today. virtio-gpu without the 3D features means
  2D only. Programs ask the kernel what's available (capset query) and fail
  with a clear message.

---

# Dependency graph

```
VK0 host + run.sh ─┬──────────────────────────────────────────────┐
                   │                                              │
VK1 virtio 1.x ─→ VK2 2D display ─→ VK3 3D, blobs, fences ─→ VK4 GPU syscalls ─┐
                                                                               ├─→ VK6 Venus runtime ─→ VK7 lib/vk ─→ VK9 present ─→ VK10 demos, tests
VK5 protocol codegen (host-only, no QEMU) ─────────────────────────────────────┘              ↑
VK8 lib/spirv (host-only) ────────────────────────────────────────────────────────────────────┘
```

VK1, VK5 and VK8 don't depend on each other and can be built in parallel.
VK1, VK2, VK5 and VK8 need no Venus host.

---

## Phase VK0: host setup and harness plumbing

**VK0a. A working Venus host.** Write down an exact recipe (package or
build versions, configure flags) for the Linux host in this file. Verify it
by booting a Linux guest with Mesa's venus driver and running `vulkaninfo`.
That separates host problems from Wiffer bugs for the rest of the project.
Also note the lavapipe variant (for a machine without a suitable GPU).
Record the macOS status (which patches, merged or not) and add its recipe
when one works; it isn't on the critical path.

**VK0b. run.sh.** `--gpu` (2D: `-device virtio-vga` in place of the default
VGA, so Limine still gets a boot framebuffer) and `--venus` (the 3D device
line, memory backend and `hostmem`). Each fails with a clear message when
the host QEMU lacks the device (`-device help` check). Defaults stay
unchanged.

**VK0c. Harness.** `tests/serial_session.py` gets a `gpu` section that runs
under `--gpu`, and a `venus` section that reports `SKIP venus: no host
support` (not a FAIL) when the device or capset is missing.

**Done when:** `./run.sh --gpu` boots the current OS unchanged (the guest
just ignores the new device), and the Linux Venus host recipe is checked in.

### VK0 as built (2026-12-04)

**Linux host recipe (verified).** Stock distribution packages, nothing
built from source:

| Piece | Version (Ubuntu 26.04.1 LTS, kernel 7.0.0-44) |
|---|---|
| QEMU | `qemu-system-x86` 1:10.2.1+ds-1ubuntu3.3 |
| QEMU GL module | `qemu-system-modules-opengl` (same version): provides `virtio-gpu-gl-pci` and `virtio-vga-gl` |
| virglrenderer | `libvirglrenderer1` 1.2.0-2ubuntu2 (Venus enabled; render server at `/usr/libexec/virgl_render_server`, package `virgl-server`) |
| Host Vulkan | `mesa-vulkan-drivers` 26.0.8 (lavapipe `lvp_icd.json`, RADV `radeon_icd.json`), plus the NVIDIA driver (`nvidia_icd.json`); `vulkan-tools` for `vulkaninfo` |

```
sudo apt install qemu-system-x86 qemu-system-modules-opengl libvirglrenderer1 \
    virgl-server mesa-vulkan-drivers vulkan-tools
```

The QEMU line (what `./run.sh --venus` adds):

```
qemu-system-x86_64 -M q35 -m 1G \
  -object memory-backend-memfd,id=mem,size=1G,share=on -machine memory-backend=mem \
  -vga none -device virtio-vga-gl,hostmem=1G,blob=true,venus=true \
  -display egl-headless,gl=on        # or gtk,gl=on for a window
```

- `virtio-vga-gl` rather than `virtio-gpu-gl-pci`: the same 3D device with
  a VGA front, so SeaBIOS/Limine still get a boot framebuffer. Both take
  `blob`, `hostmem` and `venus`.
- Blob resources need guest RAM that QEMU can share: the memfd backend
  with `share=on`, wired in with `-machine memory-backend=`.
- `hostmem` is the size of the host-visible shared-memory BAR (VK3's
  region). 1G is enough for the demos; the Linux check used 4G.
- The display must be GL-capable. `-display none` (and so `-nographic`)
  fails with "OpenGL is not supported by display backend 'none'"; use
  `egl-headless,gl=on` headless, `gtk,gl=on` (or `sdl,gl=on`) with a window.
- virglrenderer needs a DRM render node (`/dev/dri/renderD128`): the user
  running QEMU must be able to open it (seat ACL or the `render` group).
  Venus runs in a separate process: virglrenderer starts
  `virgl_render_server` from its built-in path; set
  `RENDER_SERVER_EXEC_PATH=/path/to/virgl_render_server` when using a
  locally built virglrenderer whose server lives elsewhere.
- **Choosing the host Vulkan driver:** Venus exposes every host Vulkan
  device to the guest by default (here: the RTX 5090, RADV on the iGPU and
  lavapipe). Restrict it with the Vulkan loader's variables on the QEMU
  process, e.g. `VK_DRIVER_FILES=/usr/share/vulkan/icd.d/lvp_icd.json`
  (lavapipe, software: what CI or a GPU-less machine uses) or
  `.../nvidia_icd.json` / `.../radeon_icd.json`. (`VK_ICD_FILENAMES` is the
  older name for the same thing.)

**Verified with a Linux guest:** Ubuntu 24.04 cloud image
(`noble-server-cloudimg-amd64.img`, kernel 6.8.0-147, Mesa
25.2.8-0ubuntu0.24.04.5), booted with KVM, 4 GiB memfd RAM, the line above
(`hostmem=4G`), and a cloud-init seed that installs `mesa-vulkan-drivers`
and `vulkan-tools` and runs `vulkaninfo --summary` to the serial port. The
guest's `virtio_gpu` driver created `/dev/dri/renderD128`, and `vulkaninfo`
listed `Virtio-GPU Venus (NVIDIA GeForce RTX 5090)`, `Virtio-GPU Venus
(AMD Ryzen 9 9950X ... (RADV RAPHAEL_MENDOCINO))` and `Virtio-GPU Venus
(llvmpipe (LLVM 21.1.8, 256 bits))`, all `driverName = venus`, API 1.4.307.
With `VK_DRIVER_FILES=.../lvp_icd.json` on QEMU only the llvmpipe Venus
device appeared. So the host stack works; anything that fails under
`--venus` from here on is a Wiffer bug.

**macOS host recipe (verified 2026-12-09, Apple M3, macOS 27.0.1).**
Upstream QEMU and virglrenderer still lack macOS Venus (the no-GL QEMU
series stalled at v5, April 2026). The working stack is the
[milesbuckton/qemu-virgl](https://github.com/milesbuckton/homebrew-qemu-virgl)
Homebrew tap: a virglrenderer fork (Venus on MoltenVK, KosmicKrisp optional),
ANGLE (GL ES over Metal) and libepoxy-angle, all keg-only, so the core `qemu`
stays as it is. The tap only builds `qemu-system-aarch64`, so
`tools/build-qemu-venus-mac.sh` builds its QEMU fork (pinned commit) for
`x86_64-softmmu` into `~/.local/opt/qemu-venus`:

```
brew tap milesbuckton/qemu-virgl
brew trust --formula milesbuckton/qemu-virgl/{libangle,libepoxy-angle,kosmickrisp,gn}
brew install milesbuckton/qemu-virgl/virglrenderer
tools/build-qemu-venus-mac.sh
./run.sh --venus
```

- `run.sh --venus` on macOS uses that QEMU when `WIFFER_VENUS_QEMU` is unset
  and PATH's QEMU has no `virtio-vga-gl`. It swaps `memory-backend-memfd` for
  `memory-backend-shm` (no memfd on macOS) and uses `-display cocoa,gl=es`
  (ANGLE is GL ES only).
- virgl_render_server `dlopen`s `libMoltenVK.dylib` by bare name, so
  run.sh sets `DYLD_FALLBACK_LIBRARY_PATH=$(brew --prefix)/lib`.
- The guest sees `Apple M3`, driver MoltenVK 1.4.2, API 1.3, Venus wire
  format 1 (vk.xml 1.4.357). `vkinfo` and `vkcompute --check` pass under TCG.
- **Headless (`egl-headless`) needs our patch**
  (`tools/qemu-venus-mac/0001-...patch`, applied by the build script).
  Unpatched, the fork crashes with a SIGSEGV in ANGLE's `eglMakeCurrent`:
  on macOS `qemu_init` (and so egl-headless's EGL setup) runs on the main
  thread, the main loop on `qemu_main`, and ANGLE needs a single thread.
  The patch still registers the displays at init (VNC checks the console's
  GL context then), but makes every EGL/GL call from a bottom half on the
  main loop, as the fork's Cocoa display does.
- **Harness:** `--test --venus` and `--venus-only` run on macOS.
  serial_session.py uses `WIFFER_VENUS_QEMU` for the venus sections (run.sh
  sets it to the build above), `memory-backend-shm` and
  `egl-headless,gl=es`, and points dyld at Homebrew's lib. The lavapipe pin
  is skipped (no lavapipe on macOS), so the guest sees MoltenVK. All
  `venus` and `venus-desktop` checks pass under TCG in about a minute.
  `--venus --nographic` uses egl-headless too.
- **Blob alignment:** the fork offers `VIRTIO_GPU_F_BLOB_ALIGNMENT` (bit 5,
  `blob_alignment` at config offset 16: 16 KiB on Apple Silicon). QEMU only
  enforces it under HVF, and an x86_64 guest on Apple Silicon runs under
  TCG, so Wiffer works without negotiating it. `GPURangeAllocator` still
  assumes 4 KiB.

**run.sh:** `--gpu` adds `-vga none -device virtio-vga` (2D virtio-gpu
with a VGA front, stock QEMU). `--venus` adds the line above, with
`sdl,gl=on` (`WIFFER_GL_DISPLAY` picks another GL display; it was
`gtk,gl=on` until 2026-12-05, whose window passed no mouse motion to the
guest on a Wayland host) or
`egl-headless,gl=on` with `--nographic` (serial on `mon:stdio`, so Ctrl-A X
still quits). They are exclusive, except with `--test` (separate
sections). Each checks `-device help` and stops with
a clear message if the device is missing (`--venus --test` leaves that to
the harness, which skips). Defaults are unchanged.

**Harness:** `./run.sh --test --gpu` (env `WIFFER_GPU=1`) and `--test
--venus` (`WIFFER_VENUS=1`) each add a section that boots its own machine
(the `nodesktop` ISO). Sections are lists of step functions
(`GPU_STEPS`, `VENUS_STEPS` in `tests/serial_session.py`) run by
`run_section`; later phases append steps. The `venus` section prints
`SKIP venus: no host support (...)` and passes when QEMU lacks
`virtio-vga-gl` or refuses the device line (a 10 s `-S` probe). For
development, `python3 tests/serial_session.py --gpu-only` / `--venus-only`
run just those sections.

## Phase VK1: the virtio 1.x PCI transport

**VK1a. Capability walker** (`pci.swift`): iterate the capability list,
with a length and loop limit (it's device data). Return vendor capabilities
(`cfg_type` common/notify/ISR/device/PCI-cfg/shared-memory, BAR, offset,
length, and 64-bit offset/length for shared memory).

**VK1b. `VirtioModern`** (`virtio_pci.swift`): map the BARs that the
capabilities point into (uncached), run the 1.x init sequence (reset,
ACKNOWLEDGE, DRIVER, 64-bit feature negotiation including
`VIRTIO_F_VERSION_1`, FEATURES_OK and re-read it, queue setup through
`common_cfg` with separate desc/driver/device addresses, `queue_enable`,
DRIVER_OK). Notify through `notify_off_multiplier`. MSI-X through the
existing `pciEnableMSIX`, with vectors set in `common_cfg`.

**VK1c. Share the virtqueue.** Pull `VirtQueue` out of virtio_net.swift so
every driver uses one ring implementation (and its own file,
`virtqueue.swift`). Only the address setup differs between transports.

**VK1d. Move virtio-net and virtio-blk to the modern transport** (decided
2026-12-04). This proves VK1b on devices the harness already tests hard,
before virtio-gpu depends on it. Do virtio-net first (MSI-X, two queues),
then virtio-blk. Modern virtio-blk can use MSI-X too, which removes the
"polled, CPU 0 only" limit if we want that (a separate change). run.sh
and the harness drop `disable-legacy=off,disable-modern=on`. Keep the
legacy path only as long as the migration needs it, then delete it. Update
ROADMAP.md's notes on Parts 5 and 7, and BUILDING.md/CLAUDE.md if any QEMU
lines appear there.

**Tests:** the full existing harness (disk and network sections) passes on
the modern transport, with `disable-legacy=on`. Selftests read virtio-gpu's
config space (`num_scanouts`, `num_capsets`). Bad capabilities (offset past
the BAR, looping list) are rejected.

**Done when:** virtio-net and virtio-blk run on the modern transport with
`./run.sh --test` green, virtio-gpu reaches DRIVER_OK on stock QEMU, and
`lspci`/a new `gpu` shell command shows its negotiated features.

### VK1 as built (2026-12-04)

Files: `pci.swift` (capability walker, `pciEnableMSIX` moved here),
`virtio_pci.swift` (new: `VirtioModern`, capability parsing, selftests),
`virtqueue.swift` (new: `VirtQueue`), `virtio_net.swift`,
`virtio_blk.swift`, `virtio_gpu.swift` (new), `bridge.h`
(`mmio_read8/16/32`, `mmio_write8/16/32`: single volatile accesses).

- **VK1a.** `pciWalkCapabilities(read32)` walks the list through an
  injectable dword reader. A pointer below 0x40 or one already seen (a
  loop, tracked in a 48-bit set, so the walk is bounded) makes the whole
  list nil; reserved low bits are masked. `PCIDevice.capabilities` wraps
  it. `virtioParseCaps` keeps a vendor capability only if `cap_len` covers
  its fields (16, 20 for notify, 24 for shared memory) inside config
  space, the BAR exists and is memory, the length is nonzero (common at
  least 0x38), and offset + length lies inside the BAR without overflow;
  anything else is dropped and counted. PCI-cfg and unknown types are
  ignored. `VirtioLayout.select` takes the first usable common/notify/ISR
  (required) and device (optional) block and every shared-memory region.
- **VK1b. `VirtioModern`** maps common (0x38 bytes), ISR (1) and device
  config (up to a page) uncached, enables memory decoding and bus
  mastering, resets (waits, bounded, for status 0), sets ACKNOWLEDGE and
  DRIVER and reads the 64-bit device features. `negotiate` accepts
  `wanted & offered` plus VERSION_1 (required), sets FEATURES_OK and
  checks it stuck. `enableMSIX(vector:)` (x2APIC only) runs
  `pciEnableMSIX` and sets `config_msix_vector` to NO_VECTOR. `setupQueue`
  caps the size (power of two), checks `queue_notify_off *
  notify_off_multiplier` against the notify block, allocates a
  `VirtQueue`, maps its 2-byte notify register, writes the three ring
  addresses, binds MSI-X entry 0 and reads it back (`vectorBound`), and
  enables it; queues start with interrupts suppressed. Config reads
  (`config8/16/32/64`) are bounded by the device block and return nil past
  it; `config64` retries on `config_generation`.
- **VK1c. `VirtQueue`** (one split-ring implementation, legacy-style
  layout: descriptors + avail, used ring at the next page) with
  `allocate`, `free`, `setDescriptor(next:)`, `publish`, `commit`,
  `notify`, `hasUsed`, `popUsed`, `suppressInterrupts`. Used-ring ids and
  lengths stay device data: callers bounds-check them (net checks ids
  against its buffer counts and ignores duplicates on tx).
- **VK1d.** virtio-net first, then virtio-blk, both modern-only;
  `disable-legacy=on` in run.sh and the harness (lspci now shows 1af4:1041
  and 1af4:1042; transitional 1000/1001 functions are driven through
  their modern capabilities). The legacy register code is deleted.
  virtio-net's header is 12 bytes with VERSION_1. **Decision:** modern
  virtio-blk stays on INTx (PIC, parks the waiting task, ISR read through
  MMIO), no MSI-X in this change.
- **virtio-gpu** (`virtio_gpu.swift`, `gpuInit()` after `diskInit()`):
  negotiates VERSION_1 plus EDID, VIRGL, RESOURCE_BLOB and CONTEXT_INIT
  when offered (VK2 may narrow this for 2D), reads `num_scanouts` (1–16,
  else FAILED) and `num_capsets` (≤ 64), sets up the control (64) and
  cursor (16) queues polled, disables INTx (no handler yet, possibly a
  shared line), and sets DRIVER_OK. No commands are sent, so QEMU keeps
  showing virtio-vga's VGA side and the Limine framebuffer is untouched.
  Shell `gpu`: status, offered/negotiated features by name, scanouts,
  capsets, queue sizes, shared memory regions. Under `--venus` here:
  `VIRGL EDID RESOURCE_BLOB CONTEXT_INIT VERSION_1` negotiated, 3 capsets,
  shared memory 1 = 1024 MiB in BAR 4 (above 4 GiB, e.g. 0xfff80000000).
- **Tests:** `virtioPCITests` (fake config spaces: two-entry list,
  0x40→0x50→0x40 loop, self loop, pointer below 0x40, no list, a 48-entry
  ring; virtio caps past the BAR, overflowing, running off the end, BAR 7,
  I/O BAR, short notify cap, off config space; the 64-bit shared-memory
  cap and one past its BAR; queue layout and non-power-of-two sizes).
  `gpuTests` (DRIVER_OK, config values, only offered features, queues,
  bounded config reads; capsets and the host-visible region when VIRGL).
  `virtioTests` checks vda is on VERSION_1. The harness `gpu` section runs
  `lspci`, a screendump, `gpu` and the full `selftest` on a virtio-vga
  machine; `venus` runs `lspci`, `gpu` (SKIP if no capsets) and `selftest`.
- **Verified:** `./run.sh --test` (TCG) exit 0, 587 PASS, selftest 896/0;
  `./run.sh --test --kvm --gpu --venus` exit 0, 596 PASS (both sections);
  `./run.sh --test --kvm --uefi --gpu` exit 0, 592 PASS. The 10 MiB fetch
  through SLIRP took 260–280 ms standalone under TCG (better than the
  legacy driver's recorded 440 ms) and 70 ms under KVM; one loaded full
  TCG run measured 6.2 s (a dozen QEMUs plus other builds on the host).
- **For VK2:** find the device with `virtioGPU` (or
  `virtioFind([VirtioPCIID.gpu])`); `VirtioModern.open` → `negotiate` →
  optional `enableMSIX(vector:)` (needs a new `Vector` entry and dispatch
  case; today only `Vector.net` exists, and `pciEnableMSIX` aims every
  queue at table entry 0) → `setupQueue(i, maxSize:)` per queue →
  `driverOK()`; `queue.notify()` after `commit()`; `isrStatus()` for INTx;
  `sharedMemory` lists cfg_type 8 regions (id, BAR, physical address,
  64-bit length), unmapped.

## Phase VK2: virtio-gpu 2D (display, cursor)

Runs on stock QEMU and is worth having on its own.

**VK2a. Control queue.** Request/response helpers over queue 0 with the
`virtio_gpu_ctrl_hdr`, including fence flags. Implement `GET_DISPLAY_INFO`,
`GET_EDID` (when negotiated), `RESOURCE_CREATE_2D`,
`RESOURCE_ATTACH_BACKING` (scatter list of frame runs),
`SET_SCANOUT`, `TRANSFER_TO_HOST_2D`, `RESOURCE_FLUSH`, `RESOURCE_UNREF`.
Every response type is checked; `ERR_*` responses become typed errors.

**VK2b. Compositor backend.** Give the compositor a `DisplayBackend`
seam: `LimineFramebuffer` (today's path) and `VirtioGPUScanout`. The back
buffer becomes the resource's backing, so presenting is transfer + flush of
the damage rects, with no copy. Display-change events (config
`events_read`) re-query display info and resize the desktop, which the WM
already handles for windows.

**VK2c. Hardware cursor** on the cursor queue (`UPDATE_CURSOR`,
`MOVE_CURSOR`), replacing the composited cursor when available.

**Tests:** selftests create/attach/scanout/flush a resource and check the
responses. The harness screendumps under `--gpu` and compares against the
same checks as today's `desktop` section, and resizes the display through
the QEMU monitor.

**Done when:** the desktop runs on virtio-gpu scanout with a hardware
cursor under `./run.sh --gpu`, and falls back to Limine without it.

### VK2 as built (2026-12-04)

Files: `virtio_gpu_ctrl.swift` (new: protocol constants, `GPUError`,
`GPUFence`, `GPUControlQueue`), `virtio_gpu.swift` (2D commands,
`GPUCursorQueue`, `gpu` lines), `virtio_gpu_display.swift` (new:
`VirtioGPUScanout`, `HardwareCursor`, switching, resize, events),
`virtio_gpu_selftest.swift` (new), `compositor.swift` (`DisplayBackend`,
`LimineFramebuffer`, `setBackend`), `wm.swift` (`setScreen`), `mouse.swift`
(cursor hooks), `events.swift` (`gpuPollEvents` in `refreshStep`),
`virtio_pci.swift` (`setConfig32`).

- **VK2a. Control queue.** The 64-entry queue is cut into 21 slots of three
  descriptors (request, optional extra out buffer, response) and one frame
  each: request bytes in [0, 1024), response in [1024, 4096). Commands go
  `reserve` → `header(slot, type:, fence:)` → fill `request(slot)` →
  `submit(slot, length:, extra:)` (never waits) → `complete(slot, expect:,
  minLength:) { response, length in }` (polled wait, ~2 s bound, or a spin
  bound with IRQs off; check; free). `call(...)` does all four for one
  command. Every response is checked: ERR_UNSPEC / OUT_OF_MEMORY /
  INVALID_SCANOUT_ID / INVALID_RESOURCE_ID / INVALID_CONTEXT_ID /
  INVALID_PARAMETER map to their own `GPUError` case, other 0x12xx to
  `.deviceError`, any other type to `.unexpectedResponse`, a response
  shorter than its type to `.shortResponse`, a fenced command whose
  response lacks FLAG_FENCE or its fence_id to `.fenceMismatch`; no
  response gives `.timeout` (the slot is abandoned and freed when the
  response finally comes). Used-ring ids must name an in-flight slot's
  head (else counted as strays), lengths are capped. `gpuControlLock`
  (taken with IRQs off) covers only reserve/submit/reap/free, never the
  wait. Nothing allocates after init (slot state is fixed storage), so
  the compositor's present path can use it. 2D commands on `VirtioGPU`:
  `displayInfo`, `getEDID`, `createResource2D`, `attachBacking` (a scatter
  list of (phys, length) runs: up to 62 inline, more, up to 16384, in an
  extra frame buffer), `detachBacking`, `setScanout`, `transferToHost2D`,
  `flush`, `unref`, and `newResourceID()`.
- **VK2b. Display backend.** `Compositor.backend` is a `DisplayBackend`:
  `LimineFramebuffer` (copy rects into the framebuffer, as before) or
  `VirtioGPUScanout`, whose contiguous frames are both the compositor's
  back buffer and the resource's backing. A frame submits one
  TRANSFER_TO_HOST_2D per damaged rect plus one RESOURCE_FLUSH of their
  bounding box, all in flight together, and completes them in `endFrame`.
  `gpuInit` → `gpuDisplayInit`: GET_DISPLAY_INFO, GET_EDID, then a resource
  of the Limine framebuffer's size and format (B8G8R8X8, or R8G8B8X8;
  anything else stays on Limine), a full frame painted into it, then
  SET_SCANOUT (so no black frame), then the hardware cursor. The boot keeps
  Limine's size (1024x768 here, while the device prefers 1280x800): only
  a display-change event resizes. `gpuPollEvents` (main loop, 10 Hz; the
  config interrupt isn't wired) sees `VIRTIO_GPU_EVENT_DISPLAY` in
  events_read, clears it, re-reads the display info and, if the scanout's
  size changed (320x200 up to 64 MiB of pixels), creates a new resource,
  moves the compositor onto it (old pixels kept at the top left), fits
  the desktop layer, the WM (`setScreen`: taskbar to the new bottom,
  windows re-clamped) and the pointer's limits, sets the scanout, and
  frees the old resource. The full-screen console (nodesktop) keeps its
  grid. `gpu mode <w> <h>` resizes from the guest side. Without a
  virtio-gpu nothing changes (the default run is untouched).
- **VK2c. Hardware cursor.** The cursor sprite as a 64x64 B8G8R8A8
  resource; UPDATE_CURSOR to show (and with resource 0 to hide),
  MOVE_CURSOR to move (QEMU needs the resource id in moves too, or it
  hides the pointer). The cursor queue has a 64-byte buffer per
  descriptor, reaps before each send and drops a command only if the
  queue stays full for the whole wait. Boot makes the resource but keeps
  the composited sprite: QEMU's gtk/sdl windows show the device cursor as
  the host pointer and hide that while they hold the PS/2 (relative)
  mouse grab, so a hardware cursor vanished as soon as the window was
  clicked (VNC/SPICE clients do draw it). `gpu cursor hardware|software`
  switches; in hardware mode `cursorDraw`/`cursorErase` use it and no
  sprite layer is composited.
- **Features:** unchanged (VERSION_1, EDID, VIRGL, RESOURCE_BLOB,
  CONTEXT_INIT when offered). With VIRGL negotiated QEMU runs the 2D
  commands through virglrenderer (the scanout is a GL texture) and they
  work the same, except that its virgl path doesn't report an unknown
  resource in FLUSH/TRANSFER, a transfer past the edge, or an unknown
  format (the selftests check those only without VIRGL).
- **QEMU limits found:** the monitor has no display-resize command; the
  harness resizes through QEMU's VNC server instead (a small RFB client
  sends SetDesktopSize, which QEMU forwards to the device as a new
  preferred mode). `screendump` refuses a GL scanout ("Error: no surface"),
  so under `--venus` the harness reads the screen through VNC
  (egl-headless reads the texture back). A screendump never shows the
  hardware cursor (the UI draws it).
- **Tests.** Selftests (`gpuErrorTests`, `gpu2DTests`): the ERR_* mapping,
  unexpected types, rect and format checks, EDID parsing; on the device:
  display info, EDID, the desktop on the scanout (backend, back buffer =
  backing), present = 2 transfers + 1 flush for 2 rects, compositing
  without allocation, a test resource with a two-run scatter list,
  transfers, a fenced flush (fence echoed), SET_SCANOUT to it and back,
  typed errors (unknown resource, id 0 / in use, scanout 16, transfer past
  the edge, unknown format, unknown command → ERR_UNSPEC, guest-side bad
  requests), detach/unref/double unref, a 64-entry scatter list via the
  extra descriptor, cursor moves on the cursor queue, every slot free and
  no timeouts/strays at the end. Harness `gpu` (nodesktop): the boot log,
  the screen pixel-for-pixel against the serial transcript on the scanout,
  the VNC view identical to the screendump, `gpu` error-free with the
  composited pointer and the hardware cursor ready, resizes to 1280x720, 800x600 and back via VNC (guest
  follows, VNC and `gpu` agree, pointer clamped), selftest.
  `gpu-desktop`: all of today's `desktop` checks on the scanout, the
  pointer (the sprite in the screendump by default; after `gpu cursor
  hardware` the screen under the pointer is identical to when it's
  elsewhere, `gpu` tracks warps and a monitor `mouse_move`; `gpu cursor
  software` brings the sprite back), the resizes
  again with the taskbar and windows checked, `gpu`. `venus`: the same
  boot and pixel-exact console check read through VNC, `gpu`, the resizes,
  selftest.
- **Verified:** `./run.sh --test --kvm --gpu --venus` exit 0, 664 PASS,
  no FAIL (gpu, gpu-desktop and venus sections all pass; selftest 901/0
  in the main session); `./run.sh --test --kvm --uefi --gpu` exit 0, 645
  PASS; `./run.sh --test --kvm` exit 0, 587 PASS; `./run.sh --test` (TCG)
  exit 0, 587 PASS. A `fault ud` under `--gpu` shows the red alert bar on
  the scanout (the exception path presents through the GPU).
- **For VK3:** a new command is `gpu.control.call(GPUCmd.x, fence:, extra:,
  expect:, minLength:, build: { req in ...; return length }) { resp, len in
  ... }` (or reserve/header/submit now and `complete` later). Fences:
  `GPUFence(fenced: true, ctxID:, ringIdx:)` sets FLAG_FENCE (and
  FLAG_INFO_RING_IDX) and the next fence_id from `nextFence`; `complete`
  checks the echo. A SUBMIT_3D stream or a large capset goes in an `extra`
  out buffer (responses over 3 KiB would need an extra in descriptor: not
  there yet). Interrupts: `GPUControlQueue.reap()` is the completion path;
  an MSI-X handler (a new `Vector` entry and dispatch case, `enableMSIX`
  before the queues, plus the config vector for display events) can call
  it and wake waiters instead of the polling loop in `complete`. Fenced
  commands under virgl complete when the fence retires, not immediately:
  `complete`'s 2 s bound may need to become a per-fence wait.

## Phase VK3: 3D features, blobs, the host-visible region, fences

Needs a Venus host for the 3D parts. Guest blobs can be tested on stock
QEMU with `blob=true`.

**VK3a. Features.** Negotiate `VIRGL`, `RESOURCE_BLOB` and `CONTEXT_INIT`
when offered. `GET_CAPSET_INFO` / `GET_CAPSET` for the Venus capset; the
kernel stores the raw bytes (bounded) and hands them to user space.

**VK3b. Contexts.** `CTX_CREATE` with the Venus capset in the context-init
flags, `CTX_DESTROY`, `CTX_ATTACH/DETACH_RESOURCE`, `SUBMIT_3D` (an opaque
byte buffer, copied in from user space, size-capped).

**VK3c. Fences.** Fenced commands with per-context `ring_idx`. The used-ring
interrupt completes fences and wakes waiters. A fence is a kernel object
that user space can wait on (VK4).

**VK3d. Blobs.** `RESOURCE_CREATE_BLOB` (host3d with blob id 0 for Venus
shared memory, host3d with a VkDeviceMemory id for device memory; guest
blobs only for stock-QEMU tests, see "Kernel requirements from VK6"),
`RESOURCE_MAP_BLOB` / `UNMAP_BLOB` into the host-visible shared-memory
region (shmid 1, from VK1a's capability).
The region is one large 64-bit prefetchable BAR: map it once in the kernel
and hand out sub-ranges.

**VK3e. Caching.** Program `IA32_PAT` on every CPU (BSP and APs, same value)
so there are write-back and write-combining encodings, and add
`PageFlags.writeCombining` / `.writeBack` for MMIO. The host-visible region
is mapped write-back, as Linux's virtio-gpu driver does. Uncached would be
correct but far too slow for Vulkan memory. Check that the framebuffer and
other MMIO still get uncached.

**VK3f. Unmapping MMIO.** `mapMMIO` is a bump allocator that never frees.
Blob maps come and go, so the host-visible region needs its own range
allocator (map the whole BAR once; allocate offsets inside it). The MMIO
window doesn't need a general free path.

**Tests:** create/map/write/read back a guest blob (stock QEMU). Under
`--venus`: capset present and well-formed, context create/destroy, a fenced
no-op submit completes, and all resources are freed after context destroy
(host-side counts via debug output, guest-side via heap and frame counters).

**Done when:** the kernel can create a Venus context, map a host3d blob
into kernel memory, and wait on a fence.

### VK3 as built (2026-12-04)

Files: `virtio_gpu_3d.swift` (new: `GPU3D`, `GPUContext3D`, `GPUBlob3D`,
`GPURangeAllocator`, the MSI-X handler and `gpud`),
`virtio_gpu_3d_selftest.swift` (new), `virtio_gpu_ctrl.swift` (detached
slots, caller response buffers), `virtio_gpu.swift` (MSI-X at probe,
`gpu3DInit`, `gpu` lines), `vmm.swift` (IA32_PAT, `PageFlags.writeBack` /
`.writeCombining`, `mapMMIOLarge`, `AddressSpace.whenReleased`),
`apic.swift` / `interrupts.swift` (`Vector.gpu` 0x51), `bridge.h` (`wbinvd`).
The roadmap text above is corrected by "Kernel requirements from VK6": no
GUEST blobs, Venus shmem is HOST3D + MAPPABLE + blob id 0.

- **VK3a. Capsets.** `gpu3D` exists only with VIRGL + RESOURCE_BLOB +
  CONTEXT_INIT negotiated and a host-visible region (shmid 1); otherwise nil
  and nothing here runs. GET_CAPSET_INFO for every index at init (this
  host: 1/v1/308 B, 2/v2/1408 B, 4/v0/160 B); `capset(id:version:)` runs
  GET_CAPSET on demand, returns the raw bytes (never more than the device
  wrote or advertised, at most 64 KiB), caches them; nil for an unknown id
  or a version past the maximum. A response bigger than the slot's 3 KiB
  goes to its own frame buffer (`submit(..., response:)`, the response
  descriptor points there; a selftest forces that path).
- **VK3b. Contexts and SUBMIT_3D.** CTX_CREATE with kernel ids (1, 2, ...,
  never reused), `context_init` = the capset id, a debug name; 1–64 fence
  rings (guest-side, like Linux's NUM_RINGS). QEMU reports no error for
  CTX_CREATE or SUBMIT_3D content (a bad Venus stream makes the host
  context fatal, nothing more). SUBMIT_3D copies the bytes (multiple of 4,
  ≤ 64 KiB): ≤ 992 B inline in the request, larger in contiguous frames
  chained as the extra out descriptor. Unfenced submits wait for the
  device's answer, so a context's submits and blob commands reach the
  device in call order (QEMU runs the control queue in order). Destroy
  waits ≤ 1 s for the context's fences, then CTX_DESTROY.
- **VK3c. Fences.** A fenced submit (FLAG_FENCE | INFO_RING_IDX, global
  fence_id, per-(context, ring) seq 1, 2, ...) is *detached*: its slot
  stays in flight until QEMU answers, which under virgl is when the fence
  retires (`virgl_write_context_fence`). `collectDetached` (task context)
  checks the answer, moves the ring's signalled seq up, frees the copy and
  wakes `GPU3D.waits`. **Completion is MSI-X** (decided: the device and the
  x2APIC allow it on this host): with the 3D features the gpu gets
  `Vector.gpu` (0x51, CPU 0) before its queues and control-queue
  interrupts are on; the handler (no allocation) reaps the used ring and
  unparks `gpud`, which collects and wakes waiters. The fallback (no
  MSI-X, refused vector) is polled: `gpud` and fence waiters poll once a
  tick while fences are out. 2D completion is unchanged (polled in
  `complete`; the interrupt just reaps early). Detached slots are capped at
  slots − 6 (15 of 21), so 2D and synchronous commands always find one.
  Measured: an empty fenced submit on ring 0 signals within the same tick.
  **Caveat:** QEMU keeps a ring-indexed fenced command until that ring's
  fence retires, and virglrenderer's Venus fails `submit_fence` for a
  ring_idx no VkQueue is bound to (ring 0, the CPU timeline, always
  works): such a fence never answers and its slot is lost for good (it
  is counted as abandoned when its context is destroyed). Callers must
  fence only rings they bound (VK7).
- **VK3d. Blobs.** RESOURCE_CREATE_BLOB (HOST3D only: `blob_mem` GUEST /
  HOST3D_GUEST are refused, Venus doesn't use them), kernel resource id,
  the caller's flags (MAPPABLE / SHAREABLE / CROSS_DEVICE) and blob id,
  size rounded up to a page, no entries; then CTX_ATTACH_RESOURCE; a
  MAPPABLE blob is mapped at once with RESOURCE_MAP_BLOB at a region offset
  and its `map_info` kept (Venus shmem: CACHED). Close: UNMAP_BLOB (QEMU
  completes it asynchronously, after an RCU grace period; we wait for the
  answer before reusing the range), DETACH while the context lives, UNREF.
  A blob closed after its context works (the kill path).
- **VK3e. Caching.** Limine already programs IA32_PAT as WB, WT, UC-, UC,
  WP, WC (entries 6–7 left 0 = UC; checked at boot: `0x0000010500070406`).
  `patInit` (in `cpuProtectionInit`, so the BSP and every AP) writes
  `0x0007010500070406`: Limine's six entries unchanged (so its framebuffer
  mapping, WC, keeps its type: a selftest checks it means the same under
  the boot PAT and ours), plus 6 = UC-, 7 = UC. A changed value is written
  with wbinvd and a TLB flush around it. `PageFlags.writeBack` (no bits),
  `.uncached` (PCD|PWT = UC, as before: mapMMIO stays UC) and
  `.writeCombining` (PAT|PWT = WC, 4 KiB entries). `translate` reports a
  huge page's PAT bit in bit 7, like a 4 KiB entry.
- **VK3f. The region.** The whole host-visible BAR is mapped once,
  write-back, with 2 MiB pages (`mapMMIOLarge`: one page table for 1 GiB)
  at `GPU3D.hostVisible`, so the kernel reads any mapped blob.
  `GPURangeAllocator` hands out page-aligned offsets (first fit, sorted
  free list, merged on release, double or stray releases refused). The
  MMIO bump allocator itself still never frees.
- **`gpu`** adds three lines: capsets, the region (size, free, completion
  mode), and counters (contexts, blobs, submits, fenced, signalled, out,
  errors, abandoned); `irq: msi-x vector 0x51 ..., N interrupts`.
- **Tests** (`gpu3DTests`, after `gpuTests`): on every machine IA32_PAT is
  the same on every CPU (read by a task pinned to each), the page flags
  select WB/UC/WC, the framebuffer's memory type is unchanged, mapMMIO is
  UC, map_info → caching, and the range allocator (rounding, first fit,
  reuse, merge, refusals, exhaustion). Under `--venus`: the region is
  mapped WB at the right address; the Venus capset is 160 bytes, wire
  format 1, vk.xml ≥ 1.1, blob id 0 supported, and the same through its own
  response buffer; unknown id/version → none; bad context arguments; a
  Venus context with 64 rings; an empty unfenced SUBMIT_3D; two fenced
  ones get seqs 1, 2 and signal; an unsubmitted seq and an unused ring
  don't; size/ring refusals; bad blob arguments; a 69632-byte shmem blob
  (65537 asked) created, mapped CACHED, written and read through the WB
  view and checked through a UC view of the same pages, closed with the
  range back; a 4 KiB fenced submit through the extra buffer on a
  throwaway context; a blob closed after CTX_DESTROY; then contexts, blobs,
  region, outstanding fences, frames and heap back at baseline, and no
  control-queue timeouts or strays. Without a 3D GPU the device part
  prints a note and is skipped.

## Phase VK4: GPU syscalls (the user ABI)

A GPU device fd, in the spirit of the window fd. Proposed (numbers after
61, ABI in `abi/syscalls.swift`, documented in SDK.md §6):

| Call | Arguments → result |
|---|---|
| `gpu_open` | → fd (one virtio-gpu per machine; ENODEV if none) |
| `gpu_info` | fd, `GPUInfo*` → features, capset ids, host-visible size |
| `gpu_capset` | fd, id, version, buf, len → bytes |
| `gpu_ctx_create` | fd, capset id, ring count → ctx handle |
| `gpu_submit` | fd, ctx, ring idx, buf, len, flags (fence) → fence seq |
| `gpu_blob_create` | fd, ctx, mem kind, flags, size, blob id → resource handle **and the host resource id** (Venus streams carry it; see "Kernel requirements from VK6") |
| `gpu_blob_map` | fd, resource → user address (host-visible range mapped into the process, RW+NX) |
| `gpu_blob_unmap` / `gpu_close_resource` | fd, handle |
| `gpu_fence_wait` | fd, ctx, ring, seq, timeout → 0 / ETIMEDOUT |

Fences also work with `wait`: the fd becomes readable when any of this
process's waited-on fences signal, so `App` can run a render loop next to
window events without busy-waiting.

**Rules** (the 6G rules: copyIn/copyOut only, trust nothing): per-process
caps on contexts, resources, mapped bytes and submit size. Handles are
per-fd, never host resource IDs. On the fd's last close or on exit: unmap,
detach, unref and destroy the context, even with work in flight (wait for
or abandon fences, then destroy). A killed process returns frames, heap
and host resources to baseline.

**Tests:** in-kernel selftests from ring 3 with bad arguments (unknown
handles, huge sizes, unmapped buffers), exhaustion of each cap, kill with
blobs mapped and a submit in flight.

**Done when:** a user program can create a Venus context, submit bytes, map
a blob and wait on a fence. libwiffer gets a thin `GPU` wrapper, and SDK.md
§4/§6 describe it.

### VK4 as built (2026-12-04)

Files: `abi/gpucalls.swift` (new: numbers 70–81, `GPUDeviceInfo`,
`GPUBlobRequest`, `GPULimit`, ...), `gpu_user.swift` (new: `GPUFile`, the
handlers, the monotonic clock), `gpu_user_selftest.swift` (new),
`user/libwiffer/gpu.swift` (new: `GPU`, `Time.nanoseconds`),
`user/gputest` (new: the ring-3 test program), `syscall.swift`
(dispatch), `interrupts.swift` (`clockTick`).

| # | Call | Arguments → result |
|---|---|---|
| 70 | `gpu_open` | → fd; ENODEV without `gpu3D`; EBUSY for a second one in the process |
| 71 | `gpu_info` | fd, `GPUDeviceInfo*` (features, host-visible size/free, capset mask, limits, interrupts) |
| 72 | `gpu_capset` | fd, id, version, buf, len → bytes (cut to len); ENOENT |
| 73 | `gpu_context_create` | fd, capset id, ring count → ctx handle |
| 74 | `gpu_context_destroy` | fd, ctx (CTX_DESTROY, then its blobs) |
| 75 | `gpu_submit` | fd, ctx, buf, len, fence ring (UInt64.max: none) → seq / 0 |
| 76 | `gpu_blob_create` | fd, `GPUBlobRequest*` in/out → handle; out: handle, host resource id, map_info, size |
| 77 | `gpu_blob_map` | fd, blob → address (stable, same on repeat) |
| 78 | `gpu_blob_unmap` / 79 `gpu_blob_close` | fd, blob |
| 80 | `gpu_fence_wait` | fd, ctx, ring, seq, timeout ns (0: check + arm, max: forever) → 0 / ETIMEDOUT / EINTR |
| 81 | `clock_ns` | → monotonic ns |

- **Shape.** Exactly what `VenusTransport` needs: blob create does
  CREATE_BLOB + ATTACH + MAP_BLOB (mappable) in one call and returns the
  handle, the host resource id and the rounded size; `gpu_blob_map` maps
  the region range into the process. Handles are per fd (one counter for
  contexts and blobs, never reused on the fd); resource ids are reported
  but never accepted as arguments.
- **Ownership.** One GPU fd per process (so per-fd limits are per-process
  limits). Only the opener uses it (EPERM for a child it was passed to);
  any holder may close it.
- **Limits** (`GPULimit`): 4 contexts, 256 blobs (EMFILE), 256 MiB of
  mappable blobs (the host-visible bytes they hold) and 1 GiB of blobs in
  all (ENOMEM), 64 KiB per submit (E2BIG; also not a multiple of 4:
  EINVAL), 8 fences in flight per fd and the device-wide detached-slot cap
  (EAGAIN), 16 armed fences, 64 KiB capsets. Arguments only through
  copyIn/copyOut and `userRangeReady` (the blob request is checked
  writable before anything is created).
- **Mappings.** A region of the process (so `map` avoids it) whose pages
  are the BAR's: present, user, RW, NX, not owned, caching from map_info
  (CACHED → WB: the runtime's `lock cmpxchg` works). Unmap removes only
  pages that still point at the blob. The range is reused at once when
  the owner's own thread unmapped it; otherwise (exit, kill, a child
  closing the last reference) the GPU file keeps the address space alive
  and gives the range back from `AddressSpace.whenReleased`, after the
  space's tables are gone.
- **Teardown** (last close, exit, kill): every context destroyed first
  (fences in flight get up to 1 s, then CTX_DESTROY), then every blob
  closed (UNMAP_BLOB, UNREF; DETACH skipped for dead contexts), armed
  fences dropped, the address space reference let go.
- **Fences and `wait`.** `gpu_fence_wait` blocks in `GPU3D.waitFence`
  (woken by `gpud` after the MSI-X interrupt; a kill ends it with EINTR).
  Timeout 0 only checks; if the fence hasn't signalled it is armed, and the
  fd's `ready()` (which collects first) is readable once any armed fence
  has signalled; a later successful wait disarms it. The fd's wait list is
  the device's, so any fence wakes `wait`ers (spurious wakeups are allowed).
- **Clock.** `clock_ns`: the 100 Hz tick plus the TSC's progress into the
  current tick (TSC per tick measured on CPU 0 every 100 ticks), clamped
  to the tick and made monotonic across CPUs with an atomic max. `yield`
  (1) already existed for the runtime's `relax`.
- **libwiffer `GPU`**: see SDK.md §4 ("GPU").
- **Tests** (`gpuUserTests`, after the window tests; `/bin/gputest`):
  `bad` (EBUSY second open, EBADF/EFAULT/ENOENT/EINVAL/E2BIG on every call:
  bad fds, kernel and null pointers, unknown handles and capsets, versions,
  ring counts, sizes, flags, blob kinds, a non-mappable blob id 0 (EIO from the host), double close
  and destroy, use after close), `basic` (info, capset and a cut one, an
  unfenced and fenced submits with seqs, a blocking wait, a poll that arms
  and `wait` readiness, a 4 KiB submit through the extra buffer, a blob
  mapped CACHED, written, read, mapped again at the same address, unmapped
  and remapped with the data intact, a context destroyed with a mapped blob
  taking it along), `caps` (5th context EMFILE, 64 KiB submit OK and over
  E2BIG, 32 × 8 MiB mappable blobs all mapped then ENOMEM, 256 4 KiB mappable blobs then
  EMFILE, closed with everything open), and a process killed with a
  context, two mapped blobs and fenced submits in flight. After each:
  contexts, blobs, host-visible bytes, frames and heap back at baseline,
  no GPU fd left, no fences out. Without a 3D GPU, `gputest nodev`:
  ENODEV, EBADF, and the clock runs forward. Not tested: the fence cap
  (ring 0 fences retire too fast to hold 8 out, and fences on unbound
  rings would leak slots for good).

## Phase VK5: Venus protocol codegen (`tools/gen_venus.py`, `lib/venus`)

Host-only; needs no QEMU.

**VK5a. Inputs.** The pinned `vk.xml` and the Venus protocol XML, vendored
in `tools/venus/` with a README giving source URL, commit and license, plus a checked-in **allowlist** of commands
and structs to generate (VK7's subset plus the `MESA` ring/reply commands).

**VK5b. Generator.** It emits `lib/venus/venus_generated.swift`, which is
never edited by hand:
- the `VkCommandTypeEXT` values and command flags;
- an encoder per command (header, then arguments in wire order: handles as
  64-bit object IDs, pointers as a presence marker plus contents, arrays as
  a count plus elements, `pNext` chains as typed records);
- a decoder per reply (return value, out-parameters), written as
  bounds-checked reads that return `nil` or throw on truncation and never
  trap;
- struct sizes and alignments where the wire format depends on them.

**VK5c. `VenusEncoder` / `VenusDecoder`** in `lib/venus`: growable
little-endian buffers with explicit size limits, and helpers the generated
code calls.

**Tests** (`./run.sh --hosttest venus`): golden byte vectors for a handful
of commands, worked out by hand from the protocol definition and checked
in; encode→decode round trips; fuzzed and truncated reply buffers (no
traps, bounded allocation). Ideally the first goldens are cross-checked
once against Mesa's encoder output captured on the VK0 Linux host.

**Done when:** the allowlisted commands encode and decode, and the host
tests pass.

**As built (2026-12-04): done.**

- **Pinned protocol:** the host's virglrenderer 1.2.0 was generated from
  venus-protocol `7157163d` (2025-03-26): wire format version **1**, vk.xml
  **1.4.307**, `VK_EXT_command_serialization` spec **1**,
  `VK_MESA_venus_protocol` spec **3**. Mesa 25.1.0's guest headers come from
  the same commit. `tools/venus/` holds that commit's `vk.xml` and the two
  Venus XML files (sources, hashes and licenses in `tools/venus/README.md`).
  The generated file exports the four versions (`venusWireFormatVersion`,
  `venusVkXmlVersion`, ...) for VK6's capset check.
- **Allowlist:** `tools/venus/allowlist.txt`: 116 commands (all the MESA
  ring/reply/stream/seqno/resource commands at spec 3 except the host-copy
  pair, plus instance, physical-device queries, device and queues, fences,
  timeline semaphores, memory, buffers, images, views, samplers, descriptors,
  pipeline layouts, shader modules, compute and graphics pipelines, command
  pools/buffers and the `vkCmd*` list from VK7), 32 pNext structs (Vulkan
  1.1–1.3 properties/features, timeline semaphores, synchronization2,
  dynamic rendering, `VkImportMemoryResourceInfoMESA`, export/external
  memory, dedicated allocation, `VkPipelineRenderingCreateInfo`,
  `VkDeviceQueueTimelineInfoMESA`, ...). 136 structs are generated in all.
- **Regenerate:** `python3 tools/gen_venus.py` (stdlib Python, our own);
  `--check` runs in `./run.sh --hosttest venus`.
- **Runtime** (`lib/venus/venus_codec.swift`): `VenusEncoder` (sticky error,
  size limit, `measure` for reply sizes), `VenusDecoder` (typed throws,
  `VenusLimits` on array counts, blobs and chain length; counts are also
  capped by the bytes left), the pNext chain helpers, and hand-written
  `VkClearColorValue`/`VkClearValue` (sent with Mesa's default union tags).
- **Verification:** golden bytes from Mesa 25.1's encoder for 24 commands
  (byte-exact); every corpus command (117 cases) fed to virglrenderer
  1.2.0's own `vn_dispatch_command` in a scratch harness with no CS error
  and exact consumption; the 104 replies virglrenderer encoded for them
  decode to the end and re-encode byte-identically (some with real values:
  device name, chain structs, memory types); round trips; every truncated
  prefix of every reply throws; fuzzing. The bytes are fixtures in
  `lib/venus/fixtures/`.
- **Deviations / notes:**
  - `vkGetVenusExperimentalFeatureData100000MESA` no longer exists at wire
    format 1 (features moved into the capset); not generated.
  - `vkCopyImageToMemoryMESA` / `vkCopyMemoryToImageMESA` (spec 3,
    host-image-copy) are left out.
  - Arrays use "empty = NULL"; count fields stay explicit and are checked.
    The encoder also refuses NULL for a required array with a nonzero count,
    which virglrenderer would turn into a fatal stream.
  - `pQueueFamilyIndices` in image/buffer create infos is sent only for
    `VK_SHARING_MODE_CONCURRENT`, as Mesa does.
  - The encoder does not drop pNext structs the host lacks (Mesa checks
    `vn_info` extension/API tables); VK6/VK7 must only chain structs the
    capset/host advertises.
  - Chain enums are `indirect`: a constant struct whose chain held a
    non-empty array crashed swift-frontend IRGen (6.5-dev snapshot
    2026-11-01). Watch for the same crash in VK7 code that builds large
    constant create-infos.

## Phase VK6: Venus runtime (`lib/venus`)

**VK6a. Bootstrap.** Parse the capset (wire-format version, `vk.xml`
version, extension spec versions, blob/sync capabilities) and refuse
versions we don't speak. Create the context, then a **ring**: a guest blob
holding the head, tail, status, command buffer and extra areas, created with
`vkCreateRingMESA` submitted through `gpu_submit` (the only commands that
go through SUBMIT_3D before the ring exists).

**VK6b. Ring submission.** Write commands into the ring buffer, publish the
tail, and kick the host via `vkNotifyRingMESA` when the ring status says it
is idle. Wrap-around and backpressure (wait on the head with a timeout).

**VK6c. Replies.** A reply-stream blob (`vkSetReplyCommandStreamMESA`) and
`vkSeekReplyCommandStreamMESA`. Synchronous commands wait for the ring head
to pass them, then decode.

**VK6d. Object IDs.** Guest-allocated 64-bit IDs for dispatchable and
non-dispatchable handles, never reused within a context.

**VK6e. Errors.** Malformed reply, ring status fatal, fence timeout →
`VenusError.deviceLost`. The context is dead from then on; the process can
open a new one.

**Tests:** host tests with a fake ring (a scripted "host" that consumes
commands and writes replies), covering wrap-around and the fatal paths.
Under `--venus`: `vkEnumerateInstanceVersion` and
`vkEnumeratePhysicalDevices` succeed, and the device name prints.

**Done when:** a ring-3 `/bin/vkinfo` prints the host GPU's properties, its
memory types and its queue families.

### VK6 as built (part 1, host side, 2026-12-04)

The runtime is written and host-tested against a scripted fake host; it
has not run on a real Venus host yet (that needs VK3/VK4). Files:
`lib/venus/venus_transport.swift` (`VenusTransport`, blob kinds,
`VenusCapset`), `venus_ring.swift` (layout, atomics, `VenusRing`),
`venus_context.swift` (`VenusContext`, `VenusConfig`, trace, the vkinfo
helpers), new `VenusError` cases in `venus_codec.swift`
(`deviceLost(VenusLostReason)`, `unsupportedHost(VenusHostIssue)`,
`transport(code)`, `vkResult(code)`). API in SDK.md (`venus`, "Runtime").

What Mesa 25.1 (`vn_renderer_virtgpu.c`, `vn_ring.c`, `vn_instance.c`) and
virglrenderer 1.2.0 (`vkr_transport.c`, `vkr_ring.c`, `vkr_context.c`,
`vkr_cs.c`) actually do, which the runtime follows:

- **Shared memory is not a guest blob.** Every shmem (ring, reply stream,
  command uploads) is `RESOURCE_CREATE_BLOB` with `blob_mem = HOST3D (2)`,
  `blob_flags = USE_MAPPABLE (1)` exactly, `blob_id = 0`, on the Venus
  context; virglrenderer turns exactly that combination into a host shm
  (`vkr_context_create_resource`, gated by the capset's
  `supports_blob_id_0`) and the guest maps it through the host-visible
  region with MAP_BLOB. vkCreateRingMESA, vkSetReplyCommandStreamMESA and
  vkExecuteCommandStreamsMESA reject any resource that isn't such an shm
  (`fd_type != VIRGL_RESOURCE_FD_SHM`): a GUEST blob would make the context
  fatal. GUEST blobs aren't used by Venus at all.
- **Bootstrap:** GET_CAPSET(4, 0); CTX_CREATE with `context_init = 4`; create
  and map the ring shmem; zero it (the host refuses a nonzero head or
  status); `vkCreateRingMESA(ring id, VkRingCreateInfoMESA{resourceId =
  host res id, offset 0, size, idleTimeout 1 ms, head 0, tail 64, status
  128, buffer 192, bufferSize, extra 192 + bufferSize, extraSize 4})` by
  SUBMIT_3D (no fence); create and map the reply shmem; then
  `vkSetReplyCommandStreamMESA({res id, 0, size})` as the ring's first
  command (the reply stream belongs to the ring's own encoder, so it must go
  through the ring, not SUBMIT_3D).
- **Ring:** Mesa's layout (head/tail/status each on its own 64-byte line,
  buffer a power of two, default 128 KiB, at most 16 MiB). Free-running
  32-bit byte positions; a command's seqno is the tail after it; the host
  bumps head after each command and reads `tail - head` bytes as one stream,
  so commands may wrap. Space: `bufferSize - (cur - head)`, waited for with
  a timeout. After publishing the tail the runtime reads status: FATAL →
  lost; IDLE → `vkNotifyRingMESA(ring, seqno, 0)` by SUBMIT_3D.
- **Replies:** one reply shmem, set once; each `call` puts
  `vkSeekReplyCommandStreamMESA(0)` and its commands in one ring batch, polls
  head ≥ seqno, then decodes the reply bytes with the generated decoders.
  Bigger replies get a bigger shmem (set, wait, then close the old one: the
  host makes the context fatal if a live reply stream's resource goes away).
- **Large batches** (over a quarter of the ring) are copied into an upload
  shmem and the ring carries `vkExecuteCommandStreamsMESA` for it; the
  upload blob is reused only after the head passes its last use.
- **Instance:** the host allows one VkInstance per context and refuses any
  enabled layer or extension (`VK_ERROR_EXTENSION_NOT_PRESENT`; the VK5 SDK
  example enabled `VK_EXT_command_serialization` and is fixed). Physical
  device ids are chosen by the guest in the second
  vkEnumeratePhysicalDevices and must be the same on every later call (the
  host sets the context fatal otherwise), so the runtime caches them.

Differences from Mesa, on purpose:

- No `VkRingMonitorInfoMESA` (no watchdog thread, no ALIVE bit) and no
  priority info.
- The tail store is a sequentially consistent read-modify-write (`lock
  cmpxchg`) rather than a release store followed by a seq-cst load, which
  on x86 doesn't order the store before the load. With a full barrier the
  IDLE handshake can't miss a wakeup. Head and status loads are seq-cst
  too. Embedded Swift freestanding only offers the stdlib's pointer-sized
  compare-exchange, so the 32-bit fields are accessed through the 8-byte
  word they start (the other 4 bytes are layout padding).
- Notify on every IDLE seen after publishing (Mesa rate-limits to one per
  idle timeout).
- One reply stream with seek-to-0 (Mesa allocates a reply range per call
  from a pool and sets the stream every time).
- No virtqueue/ring roundtrip (`vkSubmitVirtqueueSeqnoMESA` /
  `vkWaitVirtqueueSeqnoMESA`) yet: nothing in VK6 orders a ring command
  after a SUBMIT_3D. CREATE_BLOB is synchronous on the host, so a fresh
  shmem is usable from the ring at once. VK7 needs it for guest-VRAM hosts.

**Tests** (`./run.sh --hosttest venus`, in `lib/venus/tests/
venus_runtime_tests.swift`): `VenusFakeHost` keeps blobs in memory, checks
vkCreateRingMESA's layout like `vkr_ring_layout_init`, runs the ring when
the runtime relaxes (or the test steps it), handles the transport commands
itself and matches every other command byte-for-byte against a script built
with the generated encoders, writing scripted replies (`VenusEncoder.vk*Reply`)
into the reply stream; anything unexpected sets FATAL. Covered: capset parse
and refusal (wire format 0/2, Vulkan 1.0, spec 0, no blob id 0, truncated,
short and long capsets, fuzz), the ring layout and atomics, bootstrap (blob
kinds, ring create, set reply, trace, cleanup on each failure point), the
vkinfo flow (version, instance, physical devices with stable ids,
properties, properties2 chain, memory types cut to count, queue families),
400 commands through a 4 KiB ring (commands straddle the wrap, byte-exact),
seqno math across 2^32, backpressure, idle notify (once, only when idle),
timeouts (stalled host, full ring), FATAL (unexpected command, already
set), an impossible head, malformed replies (stale bytes, wrong command,
truncated, huge array, missing out value, too many devices), sticky loss
and cleanup after it, large commands through the upload blob (and its
growth), reply-buffer growth, id monotonicity, VkResult errors and encoder
errors that keep the context, a fuzz of random replies and of a host
scribbling on head/status, and the SDK example. Mutations (breaking the wrap
copy or the notify) fail the suite.

The trace logs one record per batch (its first command), not per command.

### VK6 as built (part 2, on the Venus host, 2026-12-04)

Files: `lib/venus/user/venus_wiffer.swift` (new, listed in
`lib/venus/USERSRCS`: compiled into user programs only, so lib/venus stays
host-testable without libwiffer), `user/vkinfo` (new, `LIBS: venus`),
`lib/venus/venus_codec.swift` (`VenusHostIssue.noCapset`),
`tests/serial_session.py` (`venus_vkinfo`).

- **`VenusWifferTransport`** implements `VenusTransport` over libwiffer's
  `GPU` (VK4) one to one: `capset` → `gpu_capset` (ENOENT becomes
  `unsupportedHost(.noCapset)`), `createContext` / `destroyContext`,
  `submit` (fenceRing → the syscall's ring), `createBlob` (create + attach
  + MAP_BLOB in the kernel; returns handle, host resource id, rounded
  size), `mapBlob` / `unmapBlob` / `closeBlob`, `waitFence`,
  `nowNanoseconds` = `clock_ns`, `relax` = `pause` for 64 polls, then
  `yield`. Other kernel errors are `VenusError.transport(errno)`.
- **`/bin/vkinfo`** (`--trace` logs every batch to the serial port):
  the capset's versions, the instance version, then per physical device
  its name, type, vendor/device ids, API and driver version, the driver
  name and info (`VkPhysicalDeviceDriverProperties` through
  `vkGetPhysicalDeviceProperties2`, for API ≥ 1.2), memory heaps (size,
  flags) and types (heap, flags), and queue families (count, flags).
  Without a 3D GPU: "vkinfo: no 3D virtio-gpu ..." and exit 1; a GPU
  without the Venus capset: "vkinfo: the GPU has no Venus capset" and
  exit 1. The runtime worked against the real host the first time: no
  change to lib/venus's ring, reply or bootstrap code was needed. On this
  host a run is 2 SUBMIT_3Ds (vkCreateRingMESA, vkDestroyRingMESA): the
  host ring thread never went idle between calls, so no notify was sent.
- **Harness** (`venus` section, after the capset check): `vkinfo` must
  show an instance version, ≥ 1 physical device with a name, a memory type
  and a graphics or compute queue family, and no error line; a second run
  leaves frames (minus the heap's kept chunk frames) and heap (± 4 KiB)
  where they were and `gpu` showing 0 contexts, 0 blobs, 0 fences out. The
  section skips as before without host support (no virtio-vga-gl, QEMU
  refuses the device line, or no capsets). **Decided:** the harness pins
  the host's Vulkan driver to lavapipe (`VK_DRIVER_FILES=.../lvp_icd.json`
  on QEMU's environment, when the file exists) so the output is the same
  on any Linux Venus host and in CI; `WIFFER_VENUS_ICD=all` keeps every host
  device, or names another ICD json. `./run.sh --venus` by hand is not
  pinned. The 2D `gpu` section checks that `vkinfo` says "no 3D
  virtio-gpu" there.
- **Output on this host** (unpinned: RTX 5090, RADV, lavapipe; pinned only
  the llvmpipe device appears):

```
Venus: wire format 1, vk.xml 1.4.307, protocol spec 3
Instance version: 1.4.341
Physical devices: 3
GPU 0: NVIDIA GeForce RTX 5090
  type: discrete GPU, vendor 0x10de, device 0x2b85
  apiVersion: 1.4.357, driverVersion: 0x9b124100
  driver: NVIDIA (620.73.04), id 4
  memory heaps: 2
    heap 0: 32607 MiB DEVICE_LOCAL
    heap 1: 93091 MiB -
  memory types: 5
    type 0: heap 1 -
    type 1: heap 0 DEVICE_LOCAL
    type 2: heap 1 HOST_VISIBLE HOST_COHERENT
    type 3: heap 1 HOST_VISIBLE HOST_COHERENT HOST_CACHED
    type 4: heap 0 DEVICE_LOCAL HOST_VISIBLE HOST_COHERENT
  queue families: 6
    family 0: 16 queue(s) GRAPHICS COMPUTE TRANSFER SPARSE_BINDING
    ...
GPU 1: AMD Ryzen 9 9950X 16-Core Processor (RADV RAPHAEL_MENDOCINO)
  ...
GPU 2: llvmpipe (LLVM 21.1.8, 256 bits)
  type: CPU, vendor 0x10005, device 0x0
  apiVersion: 1.4.335, driverVersion: 0x6800008
  driver: llvmpipe (Mesa 26.0.8-1ubuntu0.3 (LLVM 21.1.8)), id 13
  memory heaps: 1
    heap 0: 124122 MiB DEVICE_LOCAL
  memory types: 1
    type 0: heap 0 DEVICE_LOCAL HOST_VISIBLE HOST_COHERENT HOST_CACHED
  queue families: 1
    family 0: 1 queue(s) GRAPHICS COMPUTE TRANSFER SPARSE_BINDING
```

**For VK7.** Device memory: HOST3D blobs with `blob_id` = the
VkDeviceMemory's object id (vkAllocateMemory on the ring first, then
CREATE_BLOB with that id, as Mesa's `vn_renderer_bo_create_from_device_memory`
does), MAPPABLE for host-visible types; a
non-mappable HOST3D blob with an id the host doesn't know fails with EIO
(seen with blob id 0). `GPULimit` gives 256 blobs, 256 MiB mappable and
1 GiB in all per process; raise them if the demos need more. Fences:
`submit(fenceRing:)` only on rings bound to a VkQueue
(`VkDeviceQueueTimelineInfoMESA.ringIdx`); ring 0 always works. At most 8
fences in flight per process (EAGAIN: wait on the oldest) and 15
device-wide. `waitFence` blocks without spinning (MSI-X); `wait` on the GPU
fd works for a render loop (arm with a timeout-0 wait first). The
virtqueue/ring roundtrip (`vkSubmitVirtqueueSeqnoMESA`) is still not
needed by anything.

### Kernel requirements from VK6

What VK3/VK4 must provide for this runtime (and VK7 after it). virtio-gpu
names are from the virtio spec; values are the wire values.

1. **Features:** `VIRTIO_GPU_F_VIRGL`, `F_RESOURCE_BLOB`, `F_CONTEXT_INIT`
   negotiated (VK1 does), and the host-visible shared memory region
   (`shmid` 1, VIRTIO_GPU_SHM_ID_HOST_VISIBLE; 1 GiB under `run.sh
   --venus`) mapped once and sub-allocated (VK3f).
2. **Capset:** find capset id **4** (VIRTIO_GPU_CAPSET_VENUS) with
   GET_CAPSET_INFO, fetch it with GET_CAPSET(id 4, version **0**), and hand
   the raw bytes to user space (`capset(id:version:maxBytes:)`, at most
   4096; virglrenderer 1.2.0 sends 160). No parsing in the kernel; a
   missing capset is ENODEV/ENOENT.
3. **Context:** CTX_CREATE with a kernel-chosen nonzero `ctx_id`,
   `context_init = 4` (capset id in the low 8 bits,
   VIRTIO_GPU_CONTEXT_INIT_CAPSET_ID_MASK), optional debug name. Fence
   timelines: ring_idx 0 ..< 64 (Linux's NUM_RINGS = 64 is a guest-side
   limit). CTX_DESTROY on `destroyContext` and on the fd's last close.
4. **SUBMIT_3D:** `hdr.ctx_id`, the user's bytes copied in verbatim, length
   a multiple of 4 (QEMU passes `size / 4` dwords to virglrenderer), capped
   (VK6 sends at most a few hundred bytes: vkCreateRingMESA 124,
   vkNotifyRingMESA 24, vkDestroyRingMESA 16; 64 KiB is plenty). The
   runtime doesn't wait for the host to run a submit, but submits and blob
   commands of one context must reach the device **in call order** (the
   ring's resource must exist before vkCreateRingMESA, which must come
   before vkNotifyRingMESA). Optional fence (for VK7, not used by VK6):
   `VIRTIO_GPU_FLAG_FENCE | VIRTIO_GPU_FLAG_INFO_RING_IDX` (flags 1 | 2)
   with `hdr.ring_idx`, returning a per-(context, ring) sequence number;
   ring_idx 0 is the host's CPU timeline (signalled when the host consumes
   the submit).
5. **Blobs:** RESOURCE_CREATE_BLOB with `hdr.ctx_id` = the context, a
   kernel-allocated unique nonzero `resource_id`, `blob_mem`, `blob_flags`,
   `blob_id` (64-bit) from user space, `size` rounded up to 4 KiB,
   `nr_entries = 0`.
   - VK6 creates only **`blob_mem = 2` (HOST3D), `blob_flags = 1`
     (USE_MAPPABLE) exactly, `blob_id = 0`** (shmem: ring 132 KiB by
     default, reply 64 KiB growing to 16 MiB, uploads 64 KiB up to 64 MiB).
     The kernel must not add USE_SHAREABLE to these.
   - VK7 adds HOST3D blobs with `blob_id` = a VkDeviceMemory object id,
     `blob_flags` USE_MAPPABLE for host-visible memory (+ USE_SHAREABLE only
     if exported).
   - GUEST (1) and HOST3D_GUEST (3) are not needed by Venus.
   - Return **both** the per-fd handle and the **host `resource_id`**: the
     runtime writes the resource id into Venus commands
     (VkRingCreateInfoMESA.resourceId, VkCommandStreamDescriptionMESA,
     VkImportMemoryResourceInfoMESA). The host only resolves resource ids
     inside the context's own table, so this exposes nothing of other
     processes.
   - CTX_ATTACH_RESOURCE(ctx, resource) after creating it, as Linux does
     (virglrenderer 1.2.0 already adds HOST3D blobs to their context, so
     this is for correctness with other hosts); CTX_DETACH_RESOURCE before
     unref.
6. **Mapping:** for USE_MAPPABLE blobs, RESOURCE_MAP_BLOB(`resource_id`,
   `offset` = a page-aligned offset the kernel picks inside the host-visible
   region), check the OK_MAP_INFO response, and map the whole blob into the
   process read/write, no-execute, page aligned, at a stable address until
   unmap/close. Caching from `map_info`: CACHED (1) → write-back (all
   shmem blobs are CACHED), UNCACHED (2) → UC, WC (3) → write-combining.
   **Shmem must be write-back**: the runtime does `lock cmpxchg` on the ring
   head/tail/status and reads replies while the host writes them; no cache
   maintenance is done or needed on x86. Unmap (`unmapBlob`) removes the
   process mapping only.
7. **Close / cleanup:** `closeBlob`: unmap from the process,
   RESOURCE_UNMAP_BLOB (wait for its response before reusing the region
   range), CTX_DETACH_RESOURCE, RESOURCE_UNREF. The runtime closes the ring
   and reply blobs only after vkDestroyRingMESA (the host makes the context
   fatal if a live ring's or reply stream's resource goes away). On the
   fd's last close or a kill, with rings possibly live: CTX_DESTROY (stops
   the host's ring threads), then unmap/unref every blob; the host tolerates
   either order once the process is gone.
8. **Fence wait** (VK7): `waitFence(context, ring, seq, timeout)` → done /
   timed out; the fd readable in `wait` when a waited fence signals.
9. **Time and polling:** a monotonic nanosecond clock and a cheap
   "relax" for the head-polling loop (spin a few iterations, then yield;
   a 10 ms `Time.sleep` per poll would make every synchronous call take
   10 ms, so a yield syscall or a sub-tick sleep is wanted).
10. **Per-process caps** (VK4 rules) sized for this: at least ~4 shmem
    blobs plus VK7's device memory, mapped bytes ≥ 128 MiB (64 MiB upload
    worst case + 16 MiB reply + ring), SUBMIT_3D ≤ 64 KiB.

## Phase VK7: `lib/vk`, the Vulkan subset

A Swift API on top of `lib/venus`, in this order (each step has a
`--venus` smoke test):

1. Instance, physical devices, properties, features, memory properties.
2. Device and queue; `vkQueueSubmit2` with fences; `vkQueueWaitIdle`.
3. Memory: `allocate`, `free`, `map`. Host-visible memory is a host3d blob
   mapped through `gpu_blob_map`, and its address is the mapping. Track
   coherency: flush and invalidate for non-coherent types.
4. Buffers, images, image views, samplers; memory requirements and binding.
5. Command pools and buffers: copies, barriers (`vkCmdPipelineBarrier2`),
   clears. Command buffers are recorded guest-side into the encoder and
   sent on `end`, like Mesa's venus driver does.
6. Descriptor set layouts, pools, sets, updates; pipeline layouts.
7. Shader modules (SPIR-V bytes from VK8), compute pipelines, dispatch.
8. Graphics pipelines with dynamic rendering, vertex/index buffers, draw.
9. Timeline semaphores (if the capset allows), and fences tied to
   `gpu_fence_wait` so waits block instead of spin.

**Rules:** every handle is a class with explicit `destroy()` and a
debug-only leak report at device destroy. No `weak`; parents are
`unowned(unsafe)`. Typed throws (`VKError`).

**Done when:** a compute shader fills a buffer that the CPU reads back
correctly, and a graphics pipeline clears and draws a triangle into an
image that is read back.

### VK7 as built (2026-12-05)

Files: `lib/vk/` (new; `DEPS` venus): `vk_core.swift` (`VKError`, helpers,
object kinds), `vk_instance.swift` (`VKInstance`, `VKPhysicalDevice`, memory
type selection), `vk_device.swift` (`VKDevice`, `VKQueue`, `VKFence`,
`VKSemaphore`, submission), `vk_memory.swift` (`VKDeviceMemory`, `VKBuffer`,
`VKImage`, `VKImageView`, `VKSampler`), `vk_pipeline.swift` (descriptors,
pipeline layouts, shader modules, compute and graphics pipelines),
`vk_command.swift` (`VKCommandPool`, `VKCommandBuffer`), `user/vk_wiffer.swift`
(`USERSRCS`: `vkOpen`, `VKWiffer`); `user/vktest` (new, `LIBS: vk spirv`);
`lib/venus/tests/venus_fake_host.swift` (the fake host split out of the
runtime tests, plus `vkWaitRingSeqnoMESA` submits, bound fence rings and
fenced-submit failure injection); `hosttest/hosttest.sh` (`TESTSRCS`: test-only
files from elsewhere, so lib/vk's tests reuse the fake host). API in SDK.md
(`vk`). No kernel change: the VK4 caps (`GPULimit`) were enough.

How it maps onto Venus (Mesa 25.1 `vn_*.c` and virglrenderer 1.2.0 read for
each):

- **Generic over the transport** (`VKDevice<T: VenusTransport>`); programs
  use `VKWiffer`. Classes with explicit idempotent `destroy()`, parents
  `unowned(unsafe)`; the device counts live objects per kind and
  `destroy()` returns and logs (`instance.log`) a leak report, closing
  leaked mappings; the instance destroys leftover devices, then the Venus
  context (and `vkOpen`'s GPU fd).
- **Device:** Vulkan 1.3 required (synchronization2 and dynamic rendering
  are core; `unsupported` otherwise). Features through
  `vkGetPhysicalDeviceFeatures2` with the 1.2/1.3 structs (only chained for
  1.3 devices); enabled: sync2, dynamic rendering, timeline semaphores when
  present. One queue, family = first graphics+compute (else compute).
  The queue is fetched once with `vkGetDeviceQueue2` +
  `VkDeviceQueueTimelineInfoMESA(ringIdx)`, the ring taken from the
  instance's pool 1–63 (virglrenderer refuses a second fetch, ring 0 and
  an unbound ring); `vkGetDeviceQueue` (v1) is never used.
- **Fences block in the kernel:** `submit(..., fence:)` sends
  vkQueueSubmit2 on the ring, then SUBMIT_3D `vkWaitRingSeqnoMESA(ring,
  seqno after the submit)` fenced on the queue's ring_idx (Mesa's WSI path):
  the host's decoder waits for its ring thread to run the submit, then
  virglrenderer submits an empty fenced batch on that queue and retires the
  virtio fence when it signals. `VKFence.wait` is `gpu_fence_wait` (no
  spinning); on EAGAIN (8 kernel fences per process) the submit still goes
  and `wait` polls `vkGetFenceStatus`. `queue.waitIdle` uses the same
  kernel fence (vkQueueWaitIdle only as the EAGAIN fallback). Timeline
  semaphore waits poll the counter with the ring's relax (spin, then
  yield).
- **Memory:** `vkAllocateMemory` is a call (so it exists on the host
  before any blob); host-visible sizes rounded up to a page (the host
  checks the exported fd covers the page-rounded blob). The first `map()`
  makes a HOST3D + MAPPABLE blob with blob id = the VkDeviceMemory's object
  id (virglrenderer forces export of host-visible memory; map_info is
  CACHED for coherent+cached types, else WC); free closes the blob, then
  vkFreeMemory. Memory types follow Mesa's
  `vn_physical_device_init_memory_properties` (cached non-coherent types
  lose HOST_VISIBLE; flush/invalidate are fences). `VKMemoryUsage`:
  `.deviceLocal`, `.upload` (prefers ReBAR), `.readback` (prefers cached).
- **Objects:** buffer/image creation is one round trip (create +
  memory requirements, both with replies) so errors are VkResults;
  views, samplers, layouts, pools, set allocation, shader modules and
  pipelines are calls too (a failing compile is `result(...)`, and nothing
  is counted); fences, semaphores, command buffer allocation, binds,
  descriptor updates and destroys are async.
- **Command buffers** are encoded guest-side (`vkBeginCommandBuffer` ...
  `vkEndCommandBuffer`) and sent as one batch at `end()` like
  `vn_command_buffer.c`. Recording calls don't throw; invalid use (draw
  outside rendering, odd update sizes, destroyed objects, unbalanced
  rendering) marks the buffer invalid, `end()` throws and sends nothing.

**Host tests** (`./run.sh --hosttest vk`, 197 checks): memory type
selection (RTX 5090 and lavapipe layouts, Mesa's coherency rule, hostile
counts), formats, error mapping; then, byte-exact against the scripted
host: instance/physical device/device bring-up (ids, feature chain, queue
on ring 1, 1.2 devices and bad families refused, compute-only family),
memory (page rounding, blob = memory id, mapping, free order, refusals),
buffers and images with owned memory, views, samplers, a recorded command
stream (fill, update, barriers, copy) and every invalid-recording case,
submit + kernel fence (the SUBMIT_3D bytes, ring 1 only), reset, the
EAGAIN fallback to vkGetFenceStatus polling, other kernel errors,
descriptors/pipeline layout/shader/compute pipeline/dispatch stream, a
failing pipeline, the graphics create info, timeline and binary
semaphores, a VkResult error that keeps the context, ring FATAL (sticky
`deviceLost`, teardown without traffic), a bad capset, and the leak report.

**QEMU** (`/bin/vktest`, harness step `venus_vktest`): instance, device
(5 kernel-fenced waits, no fallback), memory (1 MiB upload and readback
mapped, written and verified), resources (two buffers in one allocation at
an aligned offset, a sampled image, a depth image), commands (copy, fill,
update, barriers, a cleared image read back), descriptors, **compute**
(`spvComputeFillShader`, 100 003 words verified plus 64 untouched
sentinels), **mandelbrot** (256x256, ~17% inside, checksum), **triangle**
(`spvTriangle*` with dynamic rendering, 64x64 RGBA8 read back: corners are
the clear color, all 420 interior pixels equal the interpolated vertex
colors to within 0, all 3484 exterior pixels clear), sync (timeline
semaphore signalled by the CPU and the queue, a queue wait released by a
CPU signal, a binary chain, 4 fences in flight). The harness then runs
compute/mandelbrot/triangle again (same checksum) and checks frames, heap
and `gpu` (0 contexts, blobs, fences) at baseline. `vktest` without a 3D
GPU says so (checked in the `gpu` section). **Host devices tried:**
lavapipe (the pinned default) and, with `WIFFER_VENUS_ICD=all`, the RTX
5090 (device-local, ReBAR WC and cached types all exercised), RADV on the
Ryzen iGPU, and llvmpipe: all 10 steps pass on each (the harness runs
`vktest --device N` for every extra device). Mandelbrot checksums differ
per driver (float rounding), so the harness compares runs on one device.

**Deviations / notes:** one queue per device; no render-pass objects,
query pools or secondary command buffers; pipeline caches not used;
timeline semaphore waits poll (a VKFence on the signalling submit blocks
instead); lavapipe doesn't refuse a third set from a 2-set descriptor pool
(drivers may over-allocate), NVIDIA and RADV do. No kill test of a
process mid-submit beyond VK4's (the kernel cleanup is the same path).

**For VK9:** render into a `.deviceLocal` image, `copyImageToBuffer` into a
`.readback` buffer (cached on every device tried), wait on the fence,
swizzle RGBA8 to the window's 0x00RRGGBB (or render B8G8R8A8). Double
buffering = two readback buffers, two command buffers, two fences (well
under the 8-fence cap); `fence.status()` (non-blocking, arms `wait` on the
GPU fd) lets a render loop share `wait` with window events — the GPU fd is
`inst.context.transport.gpu.file` (T is `VKWiffer`). Resize =
destroy and recreate the image, view and readback buffers after
`device.waitIdle()`. **For VK10:** `vkcompute` is `stepMandelbrot` into a
window; `vkspin` needs a depth image (`VKImageCreateInfo(format:
.d32Sfloat, usage: .depthStencilAttachment)`, `VKDepthAttachment`,
`VKGraphicsPipelineDesc.depthFormat/depthTest/depthWrite`, tested only by
creation so far), vertex/index buffers (`bindVertexBuffers`,
`bindIndexBuffer`, `drawIndexed`: encoded and host-tested, not yet drawn on
the host) and the mesh shaders, which have not run under VK7 yet.

## Phase VK8: SPIR-V (`lib/spirv`)

Host-only, parallel with everything else.

**VK8a. Module builder:** ID allocation, capabilities, memory model, entry
points, execution modes, decorations, types (scalars, vectors, matrices,
arrays, structs, pointers, images, samplers), constants, functions and
blocks, and the arithmetic, load/store, access-chain, branch, image and
built-in instructions the demos need.

**VK8b. Shaders for the demos**, built in Swift: a compute fill, a
Mandelbrot compute, and a vertex/fragment pair (MVP transform, per-vertex
color, simple lighting).

**Tests** (`./run.sh --hosttest spirv`): structural checks (header, ID
bound, every ID defined once, layout order) and golden words for small
modules. If `spirv-val` is installed on the host, run it too (optional,
like test262).

**Done when:** the demo shaders validate (structural checks always,
`spirv-val` where present) and run under VK7.

**As built (VK8, host side):** `lib/spirv` has `SPVModule` / `SPVFunction`
(SPIR-V 1.3, Vulkan 1.1 environment, typed `SPVError`) and the six demo
shaders `spvComputeFillShader`, `spvMandelbrotShader`,
`spvTriangleVertexShader/FragmentShader`, `spvMeshVertexShader/FragmentShader`.
Their interfaces (bindings, push-constant offsets, locations) are documented
in SDK.md under `spirv`. `./run.sh --hosttest spirv` checks structure, two
golden modules, dedup and error cases, and runs `spirv-val --target-env
vulkan1.1` on every shader when installed (all pass). **Still open:** the
"run under VK7" half is checked once lib/vk can create shader modules.
**Update (VK7, 2026-12-05):** `spvComputeFillShader`, `spvMandelbrotShader`
and `spvTriangleVertexShader/FragmentShader` run under lib/vk on lavapipe,
the RTX 5090, RADV and llvmpipe with correct results (`/bin/vktest`
compute, mandelbrot, triangle). The mesh pair is created and drawn in VK10
(`vkspin`).

## Phase VK9: presenting to a window

**VK9a. Readback path.** Render into a device-local image, copy it to a
host-visible buffer, wait on the fence, copy into the `AppWindow` buffer
(0x00RRGGBB; swizzle from `B8G8R8A8` if needed), and `win_present`. Double-
buffer the readback buffer so the next frame renders while this one is
copied.

**VK9b. A swapchain-shaped helper** in `lib/vk` (`VKWindowPresenter`:
acquire / present / resize) so demos are written as if there were a
swapchain, and zero-copy can replace the inside later. Resize follows the
6F rules (adopt the new buffer on `resize` events).

**Done when:** a Vulkan-rendered animation runs in a window at a steady
frame rate alongside other windows, and survives resize, close and kill.

### VK9 as built (2026-12-05)

Files: `lib/vk/vk_present.swift` (new: `VKWindowPresenter`,
`VKPresentFrame`, `VKPresenterConfig`, `vkCopyPixels`),
`lib/vk/user/vk_window.swift` (new, in `USERSRCS`: `show(in:)`, `waitFD`,
`VKAppRenderer`, `vkTextWindow`), `lib/vk/DEPS` (now `venus gui`: the
window glue needs `App`), `lib/vk/tests/vk_present_tests.swift` (new),
`user/vkspin` (new: the VK9 demo, finished in VK10),
`tests/serial_session.py` (the `venus-desktop` section).

- **VK9a. Readback.** Each frame owns a device-local color image (B8G8R8A8
  when the device can render to and copy from it, which every host device
  here can: the window's byte order, so the copy only clears alpha;
  R8G8B8A8 with an R/B swap otherwise), an optional depth image, a
  `.readback` buffer mapped once (one blob), a command buffer and a fence.
  `acquire` begins the command buffer and records the layout barriers
  (undefined → attachment layouts; the frame's previous use is known done
  because its fence was collected); `present` records the transition to
  TRANSFER_SRC, `copyImageToBuffer`, a host-read barrier, ends and submits
  with the fence (a kernel fence on the queue's ring, VK7). `collect`
  checks frames in submission order with `VKFence.status()` (non-blocking;
  it arms the kernel fence, so `wait` on the GPU fd wakes when the frame is
  done) and hands finished ones to the caller, who copies them into the
  window (`vkCopyPixels`) and calls `win_present`. Double buffered by
  default: the GPU renders frame n+1 while the CPU copies frame n.
  `source: .buffer` swaps the image for a storage buffer of 0x00RRGGBB
  words (compute; vkcompute) copied with `copyBuffer`.
- **VK9b. Swapchain shape.** acquire / present / resize, frames as "image
  indices", one acquired at a time; `abandon` drops a recording (nothing
  was sent: recording is guest-side). Resize follows 6F: App adopts the
  window's new buffer on the `resize` event, then `resize` waits for the
  frames in flight (dropped: they have the old size), destroys and
  recreates the sized resources; command buffers and fences stay.
- **`VKAppRenderer`** runs the loop inside `App.run` without spinning:
  App's one `wait` covers the window fd and the GPU fd (`app.watch`); its
  `nextTimeout` is the next frame's slot when a frame is free (frames
  paced at `maxFPS`, at most one slot behind), none while both frames are
  on the GPU (the fence wakes it), 10 ms only if a frame had to go without
  a kernel fence (EAGAIN). `onIdle` shows finished frames and starts the
  next.
- **Host tests** (`./run.sh --hosttest vk`, 242 checks, 45 new): pixel
  copy (both byte orders, strides, refusals), and a scripted presenter
  with depth: every object it makes (ids, create infos, page-rounded
  memory, one blob per readback buffer), the exact acquire/present
  streams, fence resets, frames in order and nil while both are on the
  GPU, delivery of what the host wrote, abandon, misuse refusals, a resize
  with a frame in flight (dropped, new ids, same blobs count), teardown
  (every blob closed, nothing leaked).
- **QEMU** (harness `venus-desktop` section, its own machine, `desktop`
  first; read through VNC as screendump refuses the GL scanout):
  `vkspin --size 360x270 &` opens a window that shows a shaded torus on the
  clear color (counted shaded pixels, many colors, clear corners) and
  moves between two grabs; it keeps 60 fps (the cap) next to the console
  window (VK10 adds vkcompute's window beside it); a grip drag resizes it and the presenter
  follows (`vkspin: resized to WxH` matches the window, the new area is
  drawn); `kill` with frames in flight ends it; frames and heap are back
  (8 frames / 64 KiB of slack for the console's scrollback on the
  desktop; a leaked window buffer alone would be ~95 frames) and `gpu`
  shows 0 contexts, blobs and fences out. Frame rates under KVM, 480x360,
  uncapped (`--fps 1000`): ~166 fps on the RTX 5090 and ~277 on RADV
  (the readback round trip and the CPU copy dominate); capped at 60 every
  device holds 60.
- **Found on the way:** the first torus showed its inside: with the
  projection's y flip (as GL-style matrices need in Vulkan) the winding
  seen on screen is the same as in view space, so the mesh is wound
  counter-clockwise from outside and `frontFace = .counterClockwise`.

## Phase VK10: demos, tests, docs

**Programs:** `/bin/vkinfo` (VK6), `/bin/vkcompute` (Mandelbrot into a
window, and a pass/fail checksum mode for the harness), `/bin/vkspin` (a
lit, rotating mesh with a depth buffer). All three go in the launcher, and
all exit with a clear message when there's no Venus.

**Harness:** the `venus` section runs `vkinfo`, `vkcompute --check` and a
`vkspin` screendump (loose pixel checks, like the browser tests), and
checks frames and heap back at baseline after exit. It skips cleanly
without host support. The `gpu` section (2D) always runs under `--gpu`.

**Docs:** SDK.md (GPU syscalls, libwiffer `GPU`, `lib/venus`, `lib/vk`,
`lib/spirv` in the library catalogue), ROADMAP.md's part list, CLAUDE.md
commands (`--gpu`, `--venus`), and this file's "As built" notes per phase.

**Done when:** the Goal at the top holds, and `./run.sh --test --venus`
exits 0 on the VK0 host.

### VK10 as built (2026-12-05)

Files: `user/vkcompute` (new), `user/vkspin` (VK9's demo, now with
`--launched`), `user/vkinfo` (`--launched`; `LIBS: vk`),
`window_user.swift` (the launcher), `tests/serial_session.py`, docs.

- **`/bin/vkcompute`**: `spvMandelbrotShader` into a window through a
  `source: .buffer` presenter (per-frame descriptor sets, rewritten when
  the presenter's `generation` moves): an animated glide and zoom into
  seahorse valley down to float32's limit and back; click recenters, the
  wheel zooms, Space pauses, R resets. **`--check`** (no window): two views
  (the whole set; 20x into elephant valley), 320x200, 256 iterations, each
  computed twice (must be identical, and every pixel written) and compared
  with a CPU reference doing the same float32 arithmetic (log2 by series,
  cos from lib/raster): at most 0.5% may disagree about being in the set
  and 2% differ by more than 6 in a channel. Drivers fuse multiply-adds
  differently; a numpy model (float32 with and without FMA) predicted the
  spread: seahorse valley at 2e-5 per pixel flips 1% of pixels and changes
  7% (the first choice; it failed on lavapipe), elephant valley flips
  0.2%. Measured: whole set 10/14/6 pixels disagree on the set (lavapipe /
  RTX 5090 / RADV), elephant valley 122/60/17, colors off 576/270/53 of
  64000; checksums differ per driver, runs on one device are identical.
- **`/bin/vkspin`**: VK9's torus (64x32 quads, 2145 vertices, 12288
  indices in one upload buffer: one blob), D32 depth (D16 if D32 isn't a
  depth attachment), back-face culling, the mesh shaders (MVP and model
  as 128 bytes of vertex push constants, per-vertex hue, the fixed
  light), spinning about its own axis with a tilt and wobble so the hole
  stays in view. `--frames N` quits after N frames; status every 2 s on
  serial (`vkspin: N frames, F fps, WxH`).
- **Launcher:** "+ Apps" lists clock, sysmon, browse, vkinfo, vkcompute,
  vkspin; the vk programs get `--launched` (`launchArguments`), so vkinfo
  shows its report in a scrollable window (`vkTextWindow`) and the demos
  show an error (no Venus, no device) in a window instead of only on the
  kernel log. From a shell, without a desktop, they print and exit 2.
- **Harness.** `venus`: `vkcompute --check --device i` on every host
  device, then frames/heap/GPU at baseline. `venus-desktop` (VK9's
  section): vkspin, then vkcompute beside it (moved clear by a title-bar
  drag): its window shows the set (> 40 colors) and changes; both report
  ≥ 10 fps (60, the cap, under KVM); vkspin resized; vkcompute closed with
  its close box (exits, `vkcompute: done`, no leak report); vkspin killed;
  baseline. With `WIFFER_VENUS_ICD=all` also vkspin on every other device
  (captured, shaded, moving). Then the launcher: "+ Apps" → vkinfo opens a
  window with its report (and "Physical devices:" on serial), and its
  close box ends it. `gpu` (2D): vkcompute (`--check` and
  windowed) and vkspin print "no 3D virtio-gpu". The desktop section's
  launcher check knows the six rows.
- **Frame rates** (KVM, 4 vCPUs): capped 60 fps on every device, with two
  Vulkan windows at once; uncapped 480x360 vkspin ~166 fps on the RTX 5090
  and ~277 on RADV; 512x384 vkcompute ~164 / ~209.
- **Found under TCG, then fixed in the test:** TCG `./run.sh --test
  --venus` failed VK4's "after the kill" selftest with one fence left out
  for good. `gputest kill` sent 2048 zero bytes, which make the host
  context fatal (virglrenderer logs a CS error); under KVM the ring-0
  fences retired before the kill, under TCG the kill came first and the
  fatal context never answered the fence (VK3's caveat). The test is about
  a kill with work in flight, not a fatal context, so `gputest kill` now
  sends only valid (empty) fenced submits. The kernel-side leak for fatal
  contexts stays open: see "After VK10".
- **Verified:** `./run.sh --hosttest vk venus spirv gui`; `./run.sh --test
  --kvm --gpu --venus` exit 0 (695 PASS); `./run.sh --test --kvm` exit 0
  (587 PASS); `WIFFER_VENUS_ICD=all` venus-only (KVM) exit 0 on the RTX
  5090, RADV and llvmpipe; TCG `./run.sh --test` exit 0 (587 PASS); TCG
  `./run.sh --test --venus` exit 0 with no FAIL after the `gputest kill`
  fix (it failed only that VK4 selftest before); vkspin and vkcompute
  still hold 60 fps under TCG (lavapipe runs on the host).

---

# After VK10

- **Zero-copy presentation:** render into a host3d blob that the
  compositor scans out or samples, using `SET_SCANOUT_BLOB` for fullscreen.
- **GPU compositor:** the compositor itself uses `lib/vk` for blending and
  window composition, with the CPU path kept as a fallback.
- **Acceleration in the browser:** `lib/raster` / layout paint through
  compute shaders, or an image-decode offload.
- **More of Vulkan:** render-pass objects, query pools, sparse binding, and
  multiple queues, only as programs need them.
- **Multiple contexts per process,** and GPU time in `sysmon`.

Open issues collected from the "As built" notes:

- **Presentation cost:** every frame is copied twice (GPU image → readback
  buffer, then the CPU into the window), which caps an RTX 5090 at ~166 fps
  for a 480x360 window. Zero-copy (above) removes both.
- **Fences:** a fence on a ring no VkQueue is bound to never answers and
  its control-queue slot is lost for good (VK3; lib/vk only fences bound
  rings). The per-process cap of 8 fences in flight is untested (VK4);
  past it lib/vk falls back to polling. Timeline semaphore waits poll
  (VK7). `vkSubmitVirtqueueSeqnoMESA` is unused (VK6).
- **Abandoned fences leak a slot:** a fence whose context dies before the
  host answers (a fatal Venus context, destroyed with the fence out) keeps
  its detached control-queue slot forever (15 device-wide). VK4's kill
  selftest hit it under TCG until it stopped sending a junk stream (see
  VK10 as built). A fix:
  reclaim a destroyed context's detached slots, or make CTX_DESTROY's
  answer retire them.
- **Kernel:** 2D completions and display-change events are polled (the
  config interrupt isn't wired, VK2); MSI-X for the GPU is on CPU 0 only;
  modern virtio-blk stays on INTx (VK1); the MMIO bump allocator never
  frees (VK3f: the host-visible region has its own allocator). The boot
  keeps Limine's mode rather than the device's preferred one.
- **lib/venus:** the encoder doesn't drop pNext structs the host lacks
  (callers must only chain advertised ones); the host-image-copy commands
  are left out; chain enums are `indirect` to dodge a swift-frontend IRGen
  crash (VK5).
- **lib/vk:** one queue, no render-pass objects, query pools, secondary
  command buffers or pipeline caches (VK7).
- **Hosts:** macOS depends on a third-party QEMU fork plus our egl-headless
  patch (VK0 macOS host recipe); QEMU's
  screendump refuses GL scanouts, so the harness reads the screen through
  VNC (VK2).
- **Harness:** on the desktop, memory baselines allow 8 frames / 64 KiB
  for the console's scrollback (a leaked window buffer is ~95 frames);
  `vkcompute --check` tolerates driver rounding (see VK10).

---

# Risks

- **The host stack** is the biggest risk: Venus on macOS is unmerged work,
  and the Linux path needs specific virglrenderer/QEMU builds. VK0 exists
  to pay this cost once, up front.
- **Protocol drift:** Venus protocol and capset versions move with Mesa and
  virglrenderer. Pin versions in VK0 and refuse unknown wire formats rather
  than guessing.
- **Debugging blind:** a wrong byte in the stream usually shows up as a
  fatal ring status or a host crash. Mitigations are golden vectors (VK5),
  a guest-side command trace (`VENUS_TRACE` in `lib/venus`), and comparing
  against Mesa's output on the Linux host.
- **Memory:** `hostmem` plus a memfd-backed guest makes QEMU's footprint
  larger. Keep `-m 1G` and a modest `hostmem` (e.g. 1–2 GiB) in `--venus`.
- **Embedded Swift code size:** a generated encoder for all of Vulkan would
  be huge. The VK5 allowlist keeps it to the subset.

# Decisions

Made 2026-12-04:

1. **Hosts:** both. Linux is the primary Venus host (development moves
   there); a patched QEMU on macOS is tracked and added when it works.
2. **Registry XML:** `vk.xml` and the Venus protocol XML are vendored as
   pinned generator input. The generator is our own.
3. **Shaders:** a Swift SPIR-V builder (`lib/spirv`); no glslang.
4. **Transport:** virtio-net and virtio-blk move to the modern transport
   in VK1 (VK1d), and the legacy path is removed afterwards.
5. **Venus protocol version** (VK5, 2026-12-04): wire format 1 as
   virglrenderer 1.2.0 speaks it: venus-protocol `7157163d`, vk.xml
   1.4.307, `VK_EXT_command_serialization` 1, `VK_MESA_venus_protocol` 3
   (the same commit as Mesa 25.1.0's driver). VK6 refuses a capset with a
   different wire format version.

Settled in VK0/VK1: the Linux recipe's versions (QEMU 10.2.1,
virglrenderer 1.2.0; see VK0 as built), and modern virtio-blk keeps INTx
for now (MSI-X for the disk is a separate change).
