# USB Roadmap: xHCI, HID, an absolute pointer

Wiffer's only pointing device is the PS/2 mouse, which reports *relative*
motion. QEMU's display windows have to grab the host pointer to feed that,
and on a Wayland host the grab is broken: under `./run.sh --venus`
(`gtk,gl=on`) the guest gets no motion at all, though the same moves sent
through the QEMU monitor work (found 2026-12-05). An *absolute* device,
QEMU's `usb-tablet`, sends the window position directly, with no grab, on
every display backend. That needs a USB stack, which Wiffer doesn't have.

This document plans one: a pure-Swift xHCI host controller driver in the
kernel, device enumeration, HID (tablet, keyboard, mouse), then hotplug,
mass storage and hubs. It sits beside ROADMAP.md, JS_ROADMAP.md and
VENUS_ROADMAP.md and uses the same rules: phases land one at a time, each
has a "Done when" and an "As built" note, and SDK.md is updated in the same
change as any public surface.

Phases are named **USB0–USB8** (ROADMAP.md already has a Phase U).

**Status (2026-12-18): `lib/usb` built and host-tested (the library parts
of USB0, USB3, USB4, USB5, USB8); the kernel driver is not yet wired in.**

---

# Goal

`./run.sh` (any display, `--venus` included, on a Wayland or X11 host)
boots with a `qemu-xhci` controller and a `usb-tablet`. The pointer follows
the host mouse as soon as it enters the window, with no click-to-grab, and
the composited cursor is where the host pointer is. A `usb-kbd` types like
the PS/2 keyboard. The harness drives both through QEMU's input events and
checks the pointer, the keys and hot-unplug and replug.

Not goals: USB device (gadget) mode, isochronous transfers (audio, video),
USB 3 streams, UHCI/OHCI/EHCI controllers, a user-space driver API, or
running on real hardware as a requirement. Real hardware should be
*possible* (see "Real hardware" under After USB8); it isn't tested.

---

# Where we are

What this builds on (from the code, 2026-12-05):

- **PCI** (`pci.swift`): enumeration, BAR sizing (64-bit, prefetchable), a
  capability-list walker (`pciWalkCapabilities`) and `pciEnableMSIX(dev,
  vector:, apicID:)`, all from VK1. An xHCI controller is class 0x0C,
  subclass 0x03, prog-if 0x30. QEMU's `qemu-xhci` is 1b36:000d.
- **MMIO**: `mapMMIO(phys, size)` (vmm.swift) maps device memory uncached
  from a bump allocator that never unmaps (fine for one controller). PAT is
  programmed (VK3), so nothing else is needed for xHCI's register BAR.
- **DMA memory**: physical memory is identity-mapped, so a pointer is its
  DMA address, and `pmm.allocate(count:)` gives contiguous frames. Every
  xHCI structure (DCBAA, contexts, rings, scratchpads) fits in single
  frames, and alignment and boundary rules (64 B aligned, no 64 KiB
  crossing) hold within a 4 KiB frame.
- **Interrupts**: MSI-X vectors 0x50 (virtio-net) and 0x51 (virtio-gpu) are
  taken; USB gets **0x52**, aimed at CPU 0 like the others. The GPU's
  pattern applies: the IRQ handler only acknowledges and sets a flag, and
  the main loop does the work.
- **Input**: `MouseState` (mouse.swift) applies relative PS/2 packets and
  clamps to the screen; `events.postMouse(x:y:buttons:)` already carries an
  *absolute* position, so the WM and windows need no change. Keys arrive
  as `Key` (events.swift) from the PS/2 scancode decoder (keyboard.swift).
  `screenResized()` (VK2) updates the pointer's limits when the display
  size changes.
- **Cursor**: the composited sprite is the default pointer on every
  display (2026-12-05); `gpu cursor hardware` puts it on the virtio-gpu's
  cursor plane. With an absolute device QEMU's GTK window hides the host
  pointer over the window, so the guest must draw one, and the sprite
  already does.
- **Harness**: pointer tests go through the HMP monitor (`mouse_move`,
  `mouse_button`) and the shell's `warp`; the monitor socket takes one
  client. HMP has no absolute or per-device input command; QMP's
  `input-send-event` has both (`abs` events, a `device` argument).

---

# Design decisions

- **xHCI only.** One controller type covers every speed (low, full, high,
  super) and is what QEMU recommends (`qemu-xhci`) and what modern
  hardware has. UHCI/OHCI/EHCI aren't planned.
- **Kernel driver, like PS/2.** Input sits in the kernel's main loop today,
  and USB HID feeds the same `MouseState` and event queue. No user-space
  USB drivers and no new syscalls; `lsusb` and `usb` are shell commands.
- **Parsing in `lib/usb`, host-tested.** Descriptors (device,
  configuration, interface, endpoint, HID, hub) and HID report descriptors
  are device-supplied, so they're hostile input under the `lib/` rules:
  bounds-checked, explicit limits, no recursion (the HID collection stack
  is a fixed-depth array), never trap. Pure functions on `[UInt8]`, so
  they run under `./run.sh --hosttest usb` and get fuzzed. The kernel
  compiles them in (the `SRCS` / one-module-per-binary pattern, prefixed
  names: `usbDesc...`, `hidReport...`).
- **The ring layer is pure too.** TRB encoding, the cycle bit, link TRBs,
  ring wrap and event-ring dequeue logic are value types over a buffer,
  host-tested against a scripted fake controller, before they ever touch
  QEMU (the same approach as `lib/venus`'s fake host).
- **No allocation in the interrupt path.** Rings, contexts and report
  buffers are allocated at enumeration; the event handler only advances
  indices and posts events.
- **Polling first, then interrupts.** USB1–USB3 drain the event ring from
  the main loop (like VK2's 2D completions); USB4 turns on MSI-X so input
  latency doesn't depend on the loop's timer.
- **Absolute pointer semantics.** The tablet reports 0..0x7FFF on each
  axis; the driver scales to the *current* screen (so a resize needs
  nothing more) and sets `mouse.x/y` directly rather than applying deltas.
  PS/2 stays, and whichever device moved last wins. The wheel and buttons
  go through the existing events.
- **Defaults change only at USB7,** after the harness covers it. Until
  then everything is behind `./run.sh --usb`.

---

# Dependency graph

```
USB0 run.sh + harness ─→ USB1 xHCI bring-up ─→ USB2 enumeration ─→ USB3 transfers ─┬─→ USB4 HID tablet/mouse ─┬─→ USB7 default on
                                                                                    ├─→ USB5 HID keyboard ─────┘
lib/usb descriptors + HID parser (host-only, from USB0 on) ───────────────────────┘   USB6 hotplug ─→ USB8 storage, hubs
```

`lib/usb` can be written in parallel with USB1–USB3: it needs no QEMU.

---

## Phase USB0: run.sh, harness plumbing, lib/usb skeleton

- `./run.sh --usb`: `-device qemu-xhci,id=xhci -device
  usb-tablet,bus=xhci.0 -device usb-kbd,bus=xhci.0`. Works with `--test`
  (env `WIFFER_USB=1`) and with `--gpu` / `--venus`. The default run is
  unchanged.
- Harness: a QMP socket beside the HMP one, for `input-send-event` with
  `abs` axes and a `device` id, and for `device_del` / `device_add`
  (USB6). A `usb` section, run when `WIFFER_USB=1`; it never needs a SKIP
  (stock QEMU has `qemu-xhci`).
- **Verify early:** what HMP `mouse_move` does once an absolute device is
  the active mouse (`info mice`, `mouse_set`). The existing desktop checks
  assume relative moves; under `--usb` they must keep the PS/2 mouse
  active or switch to absolute moves.
- `lib/usb` with a `tests/` directory: descriptor structs and the
  configuration-descriptor walker, with fixtures captured from QEMU's
  tablet, keyboard and mouse (their descriptors are fixed byte strings in
  QEMU's `hw/usb/dev-hid.c`; record them from the device in USB2 rather
  than copying QEMU source).

**Done when:** `./run.sh --usb` boots unchanged (the guest ignores the
controller), `lspci` lists it as `0c.03`, and `./run.sh --hosttest usb`
passes.

**As built (lib/usb):** `usb_desc.swift` (device, configuration,
interface, endpoint, HID, SS endpoint companion and string descriptors;
`usbDescParseConfiguration` walks a whole configuration into interfaces
with their endpoints and HID descriptors; typed `USBDescError`, limits in
`USBDescLimits`) and `usb_request.swift` (every SETUP packet the later
phases need). Fixtures for the tablet, mouse and keyboard are in
`lib/usb/fixtures/`, written from the standard layouts and marked
provisional in its README: USB2 still has to replace them with the bytes
read from the devices. `./run.sh --hosttest usb` passes; the run.sh and
harness halves of USB0 are not done.

## Phase USB1: xHCI controller bring-up

- Find the controller (class 0C/03/30), map BAR0, read the capability
  registers (CAPLENGTH, HCSPARAMS1–3, HCCPARAMS1/2, DBOFF, RTSOFF): max
  slots, ports, interrupters, scratchpad count, context size (CSZ:
  32 or 64 bytes), 64-bit addressing (AC64).
- Walk the extended capabilities: USB Legacy Support (BIOS handoff:
  set the OS-owned semaphore, wait for BIOS release; QEMU has none, real
  firmware does) and Supported Protocol (which ports are USB 2 and which
  USB 3).
- Halt, reset (HCRST, wait for CNR clear), program MaxSlotsEn, the DCBAA
  (with the scratchpad buffer array in entry 0), the command ring (CRCR),
  and interrupter 0's event ring (one-segment ERST, ERDP), then Run.
- Commands: a ring with link TRB and cycle bit; submit, ring doorbell 0,
  wait for the Command Completion Event. No-Op Command as the first test.
- `usb` shell command: controller version, slots, ports, each port's
  PORTSC (connected, enabled, speed, power), commands and events counted.

**Done when:** the selftest runs a No-Op command to completion on
`--usb`, `usb` lists the tablet's and keyboard's ports as connected, and
`./run.sh --test` (no USB) is unchanged.

## Phase USB2: port reset and device enumeration

- On a connected port: reset it (USB 2 ports need PR; USB 3 ports come up
  enabled), wait for the Port Status Change event, read the speed.
- Enable Slot → slot id; an input context (slot context: route string 0,
  root port, speed; EP0 context: control, max packet size from the speed);
  Address Device. Output device context in the DCBAA.
- GET_DESCRIPTOR(device): first 8 bytes for full-speed devices' real
  bMaxPacketSize0 (then Evaluate Context), then the whole descriptor; the
  configuration descriptor (header, then wTotalLength); strings (language
  ids, then manufacturer/product, UTF-16LE → String) for `lsusb`.
- SET_CONFIGURATION. Parse with `lib/usb`; anything malformed leaves the
  device unconfigured and logged, never trapped.
- `lsusb`: bus/port, speed, vid:pid, class, product string.

**Done when:** `lsusb` on `--usb` shows QEMU's tablet and keyboard
(vendor 0627) with their product strings, interfaces and endpoints, and the descriptor
fixtures in `lib/usb` are the bytes read here.

## Phase USB3: transfers

- Control transfers in general (Setup / Data / Status stage TRBs,
  IN/OUT, immediate data), with a timeout.
- Interrupt IN endpoints: Configure Endpoint with the endpoint contexts
  (type, max packet, interval converted per speed), a transfer ring per
  endpoint, TRBs kept queued so a report is always in flight.
- Transfer Event dispatch by slot and endpoint; completion codes mapped to
  a typed `USBError` (stall, babble, transaction error, short packet,
  ...). A stall → Reset Endpoint + Set TR Dequeue Pointer; repeated errors
  disable the device, not the controller.
- Ring wrap under load (thousands of reports) without allocation.

**Done when:** host tests cover the ring logic against the fake
controller, and on `--usb` an interrupt endpoint completes reports
continuously with no leaks (`mem` before and after) and no stray events.

**As built (lib/usb):** `usb_xhci_trb.swift` (TRB builders for every
transfer and command TRB above, event decoding, completion codes as
`USBError`), `usb_xhci_ring.swift` (`XHCIRingMemory` over a raw pointer
plus physical base, so the kernel passes PMM frames and the tests pass
heap buffers; `XHCIProducerRing` for command and transfer rings: cycle
bit, Link TRB with Toggle Cycle rewritten every wrap and carrying the
chain bit, all-or-nothing TDs whose first TRB is made valid last,
free space returned only by completions, `abandon()` for Set TR Dequeue
Pointer; `XHCIEventRing`: pop while the cycle matches, ERDP value with
EHB, the ERST entry) and `usb_xhci_context.swift` (input control, slot
and endpoint contexts at CSZ 32 or 64, DCI, EP types, intervals per
speed, EP0 packet sizes, PORTSC decoding and safe write values). TRBs
are published with dwords 2-3 as one seq-cst 8-byte store, cycle bit
last; the kernel adds a compiler barrier before doorbell and ERDP
writes (SDK.md, usb). The scripted fake controller
(`lib/usb/tests/usb_fake_xhci.swift`) runs 20,000 commands and 30,000
transfers through 255- and 63-TRB rings with a 16-TRB event ring that
backs up behind ERDP.

## Phase USB4: HID pointer (tablet, mouse)

- `lib/usb` HID report descriptor parser: global/local item state, usage
  pages, report ids, logical min/max, fixed collection depth, a field list
  for X, Y, wheel and buttons. Fuzzed.
- Tablet: SET_IDLE(0), parse its report, scale absolute X/Y to the screen
  (`x * (width - 1) / 0x7FFF`), set the pointer, post `.mouse` and
  `.wheel` events, move the cursor. A USB relative mouse (`usb-mouse`)
  goes through the same field list as deltas, or boot protocol if the
  descriptor is unusable.
- MSI-X on vector 0x52; the handler sets a flag and EHB-acknowledges, the
  main loop drains the event ring.
- `mouse` shows which device moved last.

**Done when:** under `--usb`, QMP `abs` events put the pointer exactly
where sent (scaled), across a `gpu mode` resize too, and clicks and the
wheel reach a window. By hand: `./run.sh --usb --venus` on a Wayland host
moves the cursor with the host mouse and no click-to-grab.

**As built (lib/usb):** `usb_hid.swift`: `hidReportParse` (global
state with an 8-deep Push/Pop stack, locals per main item, extended
4-byte usages, report ids, a 16-deep collection stack, long items
skipped, Logical Maximum read unsigned when the signed value is below
the minimum, limits in `HIDLimits`), `hidPointerSummary` (X, Y, wheel
and up to 16 buttons per input report; absolute or relative),
`hidPointerExtract` (signed extraction for negative logical minimums),
`hidScaleAbsolute`, and boot-protocol mouse fallbacks.

## Phase USB5: HID keyboard

- Boot protocol (SET_PROTOCOL 0) 8-byte reports: modifiers byte plus a
  six-key array. Diff each report against the previous one for key-down
  and key-up; usage ids → `KeyEvent` through a table beside the PS/2
  scancode one, so both produce identical `Key`s.
- Typematic repeat in software (from key-down and the timer), which the
  PS/2 path gets from the device.
- Caps/Num Lock LEDs with SET_REPORT (output report), optional.

**Done when:** QMP key events sent to the `usb-kbd` device type in the
terminal exactly as `sendkey` through PS/2 does (same transcript), with
modifiers, and a held key repeats.

**As built (lib/usb):** `usb_keyboard.swift`: `HIDBootKeyboard.apply`
diffs 8-byte boot reports into key-down/key-up `HIDKeyList`s (six
usages packed in a UInt64, no allocation) and modifier bits set and
cleared; ErrorRollOver reports keep the held keys and apply only the
modifier byte. The usage → `Key` table and typematic repeat are kernel
work.

## Phase USB6: hotplug and robustness

- Port Status Change events after boot: connect → enumerate, disconnect →
  cancel the device's transfers, Disable Slot, free its rings and
  contexts.
- Controller errors (HSE, Host Controller Error) logged; the controller
  is reset and re-enumerated rather than left wedged.
- Harness: `device_del` the tablet (pointer falls back to PS/2),
  `device_add` it back (works again), repeated with `mem` steady.

**Done when:** ten unplug/replug cycles leave memory and slot counts
where they started and input still works.

## Phase USB7: on by default

- `./run.sh` (interactive, all displays) adds `qemu-xhci` + `usb-tablet`
  + `usb-kbd`. `--test` keeps the PS/2 devices active for the existing
  checks (or switches them to absolute moves, per USB0's finding), and the
  `usb` section runs in every full test run.
- Check QEMU's absolute-pointer scaling under `gtk,gl=on` and
  `sdl,gl=on`: upstream has reports of offset pointers with GL displays
  (QEMU issues #761 and #2447). If the offset shows up, record the
  workaround here.
- ROADMAP.md "Better input" and SDK.md (shell commands) updated.

**Done when:** `./run.sh`, `./run.sh --gpu` and `./run.sh --venus` all
track the host mouse without a grab, and `./run.sh --test` exits 0.

## Phase USB8: mass storage and hubs

- Bulk endpoints (USB3's rings, bulk type); Bulk-Only Transport (CBW /
  CSW) with SCSI INQUIRY, READ CAPACITY(10), READ(10), WRITE(10), TEST
  UNIT READY, REQUEST SENSE; a `BlockDevice` like virtio-blk, so FAT32
  mounts it (`-device usb-storage`).
- Hubs (`-device usb-hub`): hub descriptor, port power and reset through
  hub class requests, route strings and the slot context's hub fields.

**Done when:** a FAT32 image on `usb-storage` mounts read/write and
survives a reboot, and a tablet behind a `usb-hub` works.

**As built (lib/usb):** `usb_bot.swift` (CBW encode, CSW decode with
signature, tag, status and residue checks; SCSI INQUIRY, TEST UNIT
READY, REQUEST SENSE, READ CAPACITY(10), READ(10), WRITE(10) and their
parsers, fixed and descriptor sense) and `usb_hub.swift` (USB 2 and
SuperSpeed hub descriptors, port status and change bits with the
C_PORT_* features to clear, route strings to 5 tiers); the hub class
requests are in `usb_request.swift`, the slot context's hub and TT
fields in `XHCISlotContext`.

---

# After USB8

- **Real hardware:** BIOS handoff timing, controller quirks, USB 3 link
  training, multiple controllers, MSI fallback when there's no MSI-X.
- **Interrupters per CPU,** and a USB input path that doesn't depend on
  CPU 0's main loop.
- **Other classes** only as needed (USB audio would need isochronous
  transfers).
- **A virtio-tablet** (`virtio-input`), if wanted as a second absolute
  device: small on top of VK1's transport (see Decisions).

---

# Risks

- **Size.** xHCI is a big spec (contexts, rings, many completion codes).
  USB1–USB3 are most of the work before anything visible happens; the
  pure ring layer and the fake controller are there so that work can be
  tested in pieces.
- **Debugging blind:** a bad context or TRB usually shows up as a
  completion code (Context State Error, TRB Error) or silence. Log every
  command and event in a ring buffer the `usb` command can dump, and use
  QEMU's `-trace 'usb_xhci_*'` on the host.
- **Harness assumptions:** many desktop checks assume a relative mouse;
  adding a tablet changes which device QEMU treats as the active mouse.
  USB0 settles that before anything depends on it.
- **GL display scaling:** absolute coordinates under `gl=on` have a
  history of upstream bugs (USB7).

# Decisions

Open:

1. **USB or virtio-input first?** The immediate problem (no pointer under
   `--venus` on Wayland) is also solved by `-device virtio-tablet-pci`:
   a virtio-input driver is one small phase on the existing
   `VirtioModern` transport (an event queue of 8-byte evdev events), far
   less than USB1–USB4. It does nothing for real hardware or USB storage.
   This roadmap assumes USB is wanted for its own sake; if the goal is
   only the pointer, do virtio-input first and USB later.
2. **Default devices at USB7:** whether interactive runs keep the PS/2
   mouse alongside the tablet (harmless; QEMU routes host motion to the
   absolute device).
