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

**Status (2026-12-19): USB0-USB8 done; every phase of this plan is
built (see "After USB8" for what is left). USB0-USB7: USB on by default in `./run.sh`
and `--test`, `--nousb` to opt out; harness QMP,
the `usb` section, the input-routing finding; `lib/usb` built,
host-tested and compiled into the kernel, including the library parts of
USB8; the xHCI runs with command and event rings and MSI-X; devices at
boot are reset, addressed, read and configured, and `lsusb` lists them;
control transfers and interrupt IN endpoints run; the tablet and a USB
mouse drive the pointer, and the USB keyboard types like PS/2 with
software repeat; devices are hot-plugged and torn down, and controller
errors reset and re-enumerate. USB8: a usb-storage FAT32 disk mounts
read/write as `sda` and survives a reboot (`./run.sh --usbdisk IMG`),
and devices behind hubs (two tiers checked) work, the tablet behind a
usb-hub exactly as on a root port.**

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

**As built (run.sh and harness, 2026-12-18):**

- `./run.sh --usb` adds exactly the three devices above (no ids), on any
  display and with `--gpu` / `--venus` / `--uefi`. `--test --usb` exports
  `WIFFER_USB=1`: *every* harness machine then gets an xHCI, tablet and
  keyboard (so the whole existing harness runs with them present), and a
  `usb` section boots one more machine (`--usb-only` runs just that).
- QMP: every `Session(monitor=True)` also has `-qmp unix:<dir>/qmp.sock`.
  Helpers: `Session.qmp(execute, args)` (one shared connection, events
  kept in `qmp_events`), `qmp_wait_event`, `input_send(events, usb=)`
  with `abs_event` / `rel_event` / `btn_event` / `key_event`,
  `device_del(id)` (waits for `DEVICE_DELETED`) and `device_add(driver,
  **props)`. `usb_info(s)` parses HMP `info usb`.
- **Finding: how QEMU 10.2 routes input with USB devices present**
  (checked against the real QEMU here). QEMU sends each event to the first
  *handler* whose mask takes it (`ui/input.c`): handlers bound to the
  event's console first, then unbound ones, most recently activated first.
  - `info mice` at boot lists `Mouse #3: QEMU HID Tablet (absolute)` and
    `* Mouse #2: QEMU PS/2 Mouse`: the PS/2 mouse stays the active (`*`)
    mouse while the guest doesn't poll the tablet (a HID pointer activates
    itself when polled, i.e. from USB4 on). `mouse_set 2` is accepted but
    changes nothing now.
  - HMP `mouse_move` is always *relative*, so it reaches the first handler
    taking relative motion: the PS/2 mouse, even with the tablet active
    (the tablet takes only absolute axes and buttons). It keeps working
    unchanged. `mouse_button`, though, goes to the active mouse, so once
    USB4 polls the tablet it would go there.
  - **The keyboard is the real problem:** a `usb-kbd` activates itself at
    realize, so with one present HMP `sendkey` (and QMP key events with no
    `device`) go to it and the PS/2 keyboard gets nothing. Under `--usb`
    the harness's keyboard checks failed until this was handled, and
    interactively the window's keys go to the usb-kbd (driven since USB5,
    so the window keyboard works under `--usb`; before that it was dead
    and you typed over serial).
  - QMP `input-send-event`'s `device` argument names a **display**
    (console), not an input device. Naming the tablet's id aborted QEMU
    under `-display none` (`Property 'qemu-fixed-text-console.device' not
    found`, an `&error_abort` in the console lookup).
  - **The fix in the harness:** bind the USB devices to the display with
    their `display=<id>` property (the harness gives the display device an
    id: a `-vga none -device VGA,id=wifferdisplay` in place of q35's
    default VGA, same 1234:1111 at 00:01.0, or an id on the
    virtio-vga / virtio-vga-gl device). Bound handlers only see input for
    that console, so console-less HMP `sendkey` / `mouse_move` /
    `mouse_button` keep reaching PS/2 exactly as before (no `mouse_set`
    needed, now or after USB4), and USB input is sent with
    `input_send(..., usb=True)` (QMP `device` = that display). USB4/USB5
    tests use that path; USB7 should keep the binding for `--test`.
- The `usb` section checks `lspci` (`1b36:000d 0c.03 USB`), `info usb`
  (tablet and keyboard with their ids), that HMP mouse and keys still
  drive PS/2, that QMP input to the USB display is accepted, and a QMP
  `device_del` / `device_add` round trip of the tablet (for USB6).

**As built (lib/usb):** `usb_desc.swift` (device, configuration,
interface, endpoint, HID, SS endpoint companion and string descriptors;
`usbDescParseConfiguration` walks a whole configuration into interfaces
with their endpoints and HID descriptors; typed `USBDescError`, limits in
`USBDescLimits`) and `usb_request.swift` (every SETUP packet the later
phases need). Fixtures for the tablet, mouse and keyboard are in
`lib/usb/fixtures/`, written from the standard layouts and marked
provisional in its README: USB2 still has to replace them with the bytes
read from the devices. `./run.sh --hosttest usb` passes.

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

**As built, register half (2026-12-18; rings pending `lib/usb`):**

- `xhci.swift`: `xhciInit()` (called from kernel.swift after `netInit`)
  takes the first PCI function of class 0C/03/30; none, and nothing at
  all happens (no log line, no allocation). `XHCIController` maps BAR0
  (`mapMMIO`), turns on memory decoding and bus mastering, and reads the
  capability registers, refusing a layout whose operational, port,
  runtime or doorbell registers fall outside the BAR. CAPLENGTH and
  HCIVERSION are read as one dword: QEMU's xHCI answers a 16-bit read of
  HCIVERSION with 0.
- Extended capabilities (`xhciWalkExtCaps`: bounded by the BAR and 64
  entries): Legacy Support does the BIOS handoff (OS-owned semaphore, up
  to a second for the BIOS to let go, else taken anyway and logged; SMIs
  off); Supported Protocol is parsed (`xhciParseProtocol`: port range,
  slot type, speed IDs) and rejected if impossible.
- Halt (R/S off, wait for HCH), reset (HCRST, wait for it and CNR), each
  wait bounded by timer ticks *and* a spin count, logging a timeout
  instead of hanging. Then CONFIG.MaxSlotsEn = MaxSlots, a zeroed DCBAA
  frame in DCBAAP (read back to check), the scratchpad array and buffers
  in entry 0 (4 KiB page size only; QEMU has no scratchpads), and port
  power (PP) when HCCPARAMS1.PPC says the ports have switches.
- **Seam:** `XHCIController.setupRings()` is where the command ring
  (CRCR), interrupter 0's event ring (ERSTSZ / ERDP / ERSTBA) and R/S go,
  on `lib/usb`'s ring layer; its comment lists the registers. Until then
  the controller is left reset and **halted** (USBSTS 0x1, no HSE/HCE):
  it never runs without rings. The `usb` line `rings: pending (lib/usb);
  commands 0, events 0` is the placeholder for the counters.
- Ports: PORTSC is read live (connected, enabled, power, reset,
  over-current, speed by the protocol's speed IDs or the defaults, link
  state, change bits). QEMU's `qemu-xhci`: xHCI 1.00, 64 slots, 8 ports,
  16 interrupters, 32-byte contexts, 0 scratchpads, AC64, no Legacy
  Support capability; **ports 1-4 are USB 3.0 and 5-8 USB 2.0**; the
  tablet and keyboard sit on ports 5 and 6 as high-speed devices,
  `connected power`, link `Polling` (a USB 2 port waits for a port reset,
  USB2), with CSC set from the reset.
- `usb` (shell; `Shell.usbCommands()`): controller, state and USBSTS,
  DCBAA, legacy state, protocols, and one line per port. `usb log`: the
  driver's event log, a 128-line ring (`xhciLogEvent`, spinlocked,
  tick-stamped). Without a controller: `no xHCI controller`.
- Harness: the `usb` section checks `usb` (version, the USB 2 / USB 3
  ranges, two connected USB 2 ports matching `info usb`, halted without
  error), `usb log` (no timeouts), and that PORTSC follows a QMP unplug
  and replug of the tablet. Without `--usb` the main session checks `usb`
  says `no xHCI controller`.
- Left for the ring phase: command ring, event ring, Run, the No-Op
  command (and the selftest that runs it), command/event counters.

**As built, rings (2026-12-18):**

- `build.sh` compiles `lib/usb/*.swift` into the kernel (`KERNEL_USB`,
  in the kernel's cache key); no name clashed.
- `setupRings()`: one PMM frame each for the command ring
  (`XHCIProducerRing`, 255 usable TRBs + Link) and interrupter 0's event
  ring (`XHCIEventRing`, 256 TRBs); the one-entry ERST sits in the
  DCBAA's frame at +0x800 (the DCBAA needs at most 2 KiB). Order: CRCR
  (pointer | RCS), ERSTSZ = 1, ERDP, then ERSTBA (which arms the ring),
  IMAN = IP acknowledged with IE off, then R/S and a bounded wait for HCH
  to clear. Polling only (USBCMD.INTE off) until USB4's MSI-X.
- `runCommand(trb, what) throws(USBError)`: enqueue, doorbell 0 (after a
  `compiler_barrier()`), drain the event ring until that TRB's Command
  Completion Event (a second at most), the code mapped by
  `xhciCompletionError`. A timeout aborts the command ring (CRCR.CA,
  wait for CRR clear) and throws `.timeout`.
- `drainEvents()`: pops while the cycle matches, dispatches by event
  type, moves ERDP every 64 events during a burst and at the end (with
  EHB), then acknowledges IMAN.IP and USBSTS.EINT. Not re-entrant (a
  guard flag). The main loop calls it through `xhciPoll()` in
  `pollEvents` (beside `netPollHook`); a quiet poll is one TRB's cycle
  bit read. Everything USB runs on CPU 0 (the main loop and the shells are
  cooperative `.cpu(0)` tasks), so a synchronous command, which never
  yields, can't interleave with the main loop's drain: no lock needed.
- Port Status Change events only set a bit; after the drain the port's
  change bits are cleared (so the next change raises a new event) and the
  change is logged.
- Bring-up ends with a No-Op command (`usb log`: `No-Op command:
  completed (Success)`); `usbTests` (`usb_selftest.swift`, called from the
  selftest list) runs another and checks there's no HSE/HCE, and does
  nothing without a controller. On QEMU the first command completes in
  the same tick.
- `usb`: `state: running`, the rings' addresses, and `commands N
  (completed N, timeouts 0); events E (transfer, port, controller, stray,
  unknown)`. The harness checks those, the log, and (under `--test
  --usb`) the selftest's No-Op line.
- QEMU leaves CSC set on every port after the controller reset but sends
  no Port Status Change events for it; USB2's port resets clear it on
  the connected ports (the empty ones keep it).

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

**As built (2026-12-18):** `xhci_device.swift`.

- `USBDevice` (a class, one per slot; `XHCIController.devices` is a
  `[USBDevice?]` sized MaxSlotsEn + 1 at bring-up, so the event path
  finds a device by slot id without allocating): four frames (output
  device context, input context, EP0 ring, a 4 KiB control buffer), the
  raw and parsed descriptors, strings, HID report descriptors by
  interface, `configured` / `problem` / `connected`.
- Boot: `enumeratePorts()` after the No-Op, for each port with CCS.
  `resetPort`: a USB 2 port gets PR (`XHCIPortStatus.writeReset`), then
  the driver drains events and polls PORTSC until PRC is set and PR clear
  (half a second at most), clears the change bits, waits 10 ms of reset
  recovery and checks PED; a USB 3 port that is already enabled is used
  as is (warm reset is USB6). Enable Slot (the protocol's slot type), the
  DCBAA entry, an input context (add slot + EP0; route string 0, root
  port, speed, one context entry; EP0 control with
  `xhciDefaultMaxPacket0`), Address Device.
- `controlTransfer(dev, setup, data:, ticksAllowed:) throws(USBError) ->
  [UInt8]`: synchronous. Setup (immediate), Data (IN into the device's
  buffer with ISP, so a short packet reports its residual; OUT from the
  buffer, or as immediate data when 8 bytes or less), Status (IOC),
  queued as one TD (`enqueueTD`), doorbell (slot, DCI 1), then drain until
  the Status TRB's event or an error (a second by default). Returns what
  arrived (short packets are not errors). Errors are the completion code
  as `USBError`; a halting one (stall, babble, transaction) is followed by
  Reset Endpoint + Set TR Dequeue Pointer (`ring.abandon()`), a timeout by
  Stop Endpoint + Set TR Dequeue Pointer, so EP0 is usable again.
- Descriptors: device (8 bytes → `usbEP0MaxPacket`; Evaluate Context if
  it differs from the speed default, never on QEMU: every device is
  high-speed with 64), device (18), configuration header (9) then
  wTotalLength (at most 4 KiB), strings (LANGID list, then manufacturer,
  product, serial in the first language; a failed string is just empty),
  each HID interface's report descriptor (GET_DESCRIPTOR(report) to the
  interface), then SET_CONFIGURATION with the first configuration. Any
  parse error or failed request leaves the device unconfigured with the
  reason in `lsusb` and the log.
- Port Status Change events after boot only mark a device whose port lost
  its connection as disconnected (`lsusb` says so); enumeration on
  connect, and freeing, are USB6.
- `lsusb` / `lsusb -x` (hex dumps). QEMU 10.2's devices, recorded into
  `lib/usb/fixtures/` (README there): tablet, keyboard and mouse are all
  0627:0001, USB 2.00, high-speed on ports 5, 6 (and 7), bMaxPacketSize0
  64, one configuration (remote wakeup, 100 mA), one HID interface
  (tablet 03/00/00 with bcdHID 0x0001 and a 74-byte report descriptor:
  5 buttons, 16-bit absolute X/Y, 8-bit wheel; keyboard 03/01/01, HID
  1.11, 63 bytes; mouse 03/01/02, HID 0x0001, 52 bytes), and interrupt IN
  0x81 (tablet max packet 8, bInterval 4 = 1 ms; keyboard 8, bInterval 7
  = 8 ms; mouse 4, bInterval 7). Strings: manufacturer "QEMU", products
  "QEMU USB Tablet" / "QEMU USB Keyboard" / "QEMU USB Mouse", serials
  like "28754-0000:00:02.0-1". The provisional fixtures had full-speed
  values (mps0 8, bInterval 10, 3 tablet buttons); the host tests now
  expect the recorded ones.
- Each device takes about 3 ticks (30 ms) to enumerate, mostly the reset
  recovery wait.
- Selftest: one configured device per connected port, descriptors and
  product string read, GET_STATUS on each EP0. Harness: `lsusb` shows
  both devices (0627, product strings, configured), a HID interface and
  interrupt IN endpoint each; `lsusb -x` dumps; the log has two
  `configured` lines and no failures; `usb` shows the ports enabled.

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

**As built (kernel, 2026-12-18):** `xhci_transfer.swift` (and
`controlTransfer` in `xhci_device.swift`).

- Control transfers: `c.controlTransfer(dev, setup, data: [], ticksAllowed:
  timerHz) throws(USBError) -> [UInt8]` (USB2's as-built note): IN, OUT
  (immediate data up to 8 bytes) and no-data, a timeout, the completion
  code as the error, EP0 recovered after a stall or a timeout. The
  selftest stalls EP0 on purpose (SYNCH_FRAME, which QEMU's HID devices
  stall; a missing string index is *not* stalled: QEMU answers with zero
  bytes) and checks GET_STATUS works after the Reset Endpoint + Set TR
  Dequeue Pointer recovery, runs 120 descriptor reads across EP0's ring
  wrap (the Data Stage's address is taken past the Link TRB when the
  Setup Stage is the last usable TRB), and sends SET_IDLE (no data).
- Interrupt IN endpoints: `USBInterruptEndpoint` (a class): a transfer
  ring frame, a buffer frame of `depth` reports (`depth` = min(8, 4096 /
  stride), stride = max packet rounded up to 64), the context interval,
  counters, the last report (an array allocated once at max packet size
  and rewritten in place) and a `sink`. `configure(dev)`: one Configure
  Endpoint for every interrupt IN endpoint of the default interfaces
  (input control context: add slot + each DCI, configuration value; the
  slot context copied from the output context with Context Entries = the
  highest DCI; endpoint contexts from `XHCIEndpointContext.forEndpoint`),
  then SET_CONFIGURATION, then `usbAttachClassDrivers(c, dev)`, then
  `armEndpoint`: `depth` Normal TRBs (ISP + IOC), one doorbell. Other
  endpoint types are logged and left alone (bulk is USB8).
- Event path (`handleReport`, from `handleTransfer` after the EP0 check):
  slot → `devices[slot]`, DCI → `dev.endpointByDCI` (32 entries, filled at
  configure), `ring.complete(trbPhysical:)`, the TRB itself gives the
  buffer and length, the report goes to `usbDispatchReport`, and the same
  TRB is queued again with a doorbell. No allocation, no logging on
  success. Stopped codes (after Stop Endpoint) are dropped without
  re-queueing. A halting error (stall, babble, transaction) marks the
  endpoint; after the drain `serviceRecovery` runs Reset Endpoint, Set TR
  Dequeue Pointer (`ring.abandon()`), CLEAR_FEATURE(ENDPOINT_HALT) after
  a stall, and re-arms. `usbMaxConsecutiveErrors` (8) errors in a row
  without a good report disable the device (Disable Slot, `lsusb` shows
  why); the controller and other devices carry on. Events for a
  disconnected or disabled device are swallowed (not stray).
- **The HID seam for USB4/USB5:** `enum USBReportSink { case count }`
  on each endpoint, `usbDispatchReport(dev, ep, report:
  UnsafeRawBufferPointer)` (event path: must not allocate or wait) and
  `usbAttachClassDrivers(c, dev)` (after SET_CONFIGURATION, before the
  endpoints are armed: synchronous control transfers allowed, e.g.
  `try c.controlTransfer(dev, usbReqHIDSetIdle(interface: n))`,
  `usbReqHIDSetProtocol(interface:boot:)`). A class driver parses
  `dev.reportDescriptors` (by interface number) and sets `ep.sink` to a
  new case carrying its state (e.g. `.pointer(HIDPointerSummary)`,
  `.bootKeyboard`), and adds the branch in `usbDispatchReport`.
- QEMU: the tablet's bInterval 4 at high speed becomes context interval 3
  (1 ms), the keyboard's 7 becomes 6 (8 ms). Reports come only on input
  (QEMU's HID idle rate is 0): the count follows QMP events. The
  harness sends 3000 QMP absolute moves, paced (4 per 10 ms): about
  2200 reports complete here (at least 1000 required; both rings wrap many
  times), with no errors, frames used and heap bytes unchanged, and no
  stray or unknown events. Unpaced, only about 560 arrive: while polled,
  the guest drains about once per 10 ms tick, at most 8 reports (the
  queue depth) each time, and QEMU merges the moves that wait behind
  them. USB4's MSI-X removes the tick from that path.
- Hot-unplug (still USB6): the port change marks the device
  disconnected, and nothing stray arrives; a replugged tablet comes back
  on the next free port (7) and is left alone.
- `lsusb`: per interrupt endpoint, the context interval, reports (short
  ones), errors, TRBs in flight, recoveries and the last report in hex.
  `usb`: devices, configured, interrupt reports, errors, recoveries.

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

**As built (kernel, 2026-12-19):** `usb_pointer.swift`, MSI-X in
`xhci.swift`.

- Class drivers: `usbAttachClassDrivers` parses each HID interface's
  report descriptor (`hidReportParse`; a rejected one is logged) and offers
  the interface to the pointer driver (`attachPointer`). X and Y in an
  input report make it a pointer in report protocol (`hidPointerSummary`);
  a boot mouse (03/01/02) without a usable descriptor gets SET_PROTOCOL(boot)
  and `hidBootMouseSummary`. SET_IDLE(0) either way (a stall is logged and
  ignored). The endpoint's sink becomes `.pointer(USBPointer)`; anything
  unclaimed keeps `.count` and a `no driver` log line. QEMU's tablet logs
  `HID absolute pointer (X 0..32767, Y 0..32767), 5 buttons, wheel, report
  protocol`.
- Reports (`usbPointerReport`, the event path, no allocation): the
  endpoint's `lastReport` array (now zeroed past the bytes received) goes
  to `hidPointerExtract` / `hidBootMouseExtract`. Absolute X/Y are scaled
  with `hidScaleAbsolute` to `mouse.width/height`, the logical screen *at
  report time*, and set directly: `screenResized` already keeps those
  current through `gpu mode` / VNC resizes and `scale`, so nothing else
  was needed. A tablet report whose X/Y equal its previous ones (a button
  or the wheel alone) doesn't move the pointer, so a tablet click doesn't
  drag it back from a PS/2 move made since. Relative X/Y are deltas (+Y
  down), clamped. Buttons 1-3 are the PS/2 bits (left, right, middle);
  the wheel is posted as `.wheel` with HID's sign (+ = away from the
  user = up, Event.wheel's), at most 8 notches a report. Events go through
  `events.postMouse` like PS/2 packets; the cursor moves once per drain
  (`usbPointerFlush` from `poll`).
- Last mover: `pointerLastMoved` (`.ps2` set by PS/2 packets that move,
  `.usb(slot)` by USB reports that move). `mouse` now prints `last moved by
  PS/2 | USB slot N '<product>' | none` and a line per USB pointer (kind,
  protocol, reports, moves, wheel notches, buttons); without a PS/2 mouse
  it still reports when a USB pointer exists.
- Lifecycle: `usbDetachClassDrivers(dev)` (called on a port disconnect and
  from `disableDevice`; USB6's hotplug uses the same) runs
  `usbPointerDetach`: the device's held buttons are released (a
  `.mouse` event with buttons 0) and it is forgotten as the last mover.
- **MSI-X:** `enableInterrupts()` at the end of bring-up:
  `pciEnableMSIX(vector: Vector.usb = 0x52, apicID: CPU 0)` (only with
  x2APIC, like virtio: the EOI needs it), IMOD 1000 (250 us), IMAN = IE |
  IP, USBCMD.INTE. `xhciInterrupt` (interrupts.swift dispatch) writes
  USBSTS.EINT then IMAN (IP acknowledged, IE kept) through raw MMIO
  pointers (no class reference in the handler), sets `xhciIRQPending`,
  mixes entropy and EOIs. The interrupt wakes the main loop's `hlt`
  (idleStep), and `pollEvents` → `xhciPoll` drains as before. The drain
  writes ERDP with EHB even when it found no events if an interrupt came
  (a synchronous drain may have taken them), so EHB never stays set and
  blocks the next interrupt; it acknowledges IMAN with IE kept on. No
  MSI-X (or no x2APIC): logged, and the ring stays polled. `usb` shows
  `interrupts: MSI-X vector 0x52, N taken`.
- Throughput (3000 unpaced QMP moves, sent in 0.72 s): polled 608 tablet
  reports, MSI-X 711. The tablet's endpoint interval is 1 ms and QEMU
  honours it, so about 720 reports is the ceiling for that burst: the
  guest is now limited by the device, not by the 10 ms tick (the USB3
  note's 8 reports a tick). The paced 3000-move test gives about 2200
  either way.
- Harness (`usb_pointer`, in the `usb` section, on the desktop): `usb
  log` claims the tablet as above; `usb` shows MSI-X; five QMP absolute
  positions (corners included) land exactly on `x * (w - 1) / 0x7FFF`
  for the screen `mouse` reports, with `last moved by USB slot 1 'QEMU USB
  Tablet'`; an HMP `mouse_move` then takes over (`last moved by PS/2`,
  exact position) and a tablet right button press/release keeps that
  position; `wintest`'s button gets a tablet click (`ev click 1`) and its
  window the wheel (`ev wheel 1 at 100 120`, then a negative one: wintest
  now logs wheel records); `scale 2` halves the logical screen and the
  positions are exact on it, and again after `scale auto`. Under `--usb
  --gpu`, `gpu_resize` checks the same exact positions after each VNC
  resize (1280x720, 800x600, back). The USB0 binding (`display=<id>`)
  still keeps HMP `mouse_move` / `mouse_button` on PS/2 with the tablet
  polled: every existing desktop check passes under `--test --usb`.
  Selftest: the tablet claimed (report protocol, 0..32767), MSI-X on,
  synthetic reports through the tablet's summary (absolute, scaled),
  QEMU's usb-mouse descriptor (relative, clamped) and boot protocol.
- A `usb-mouse` isn't in the harness: with the tablet and a mouse both
  bound to the display, QEMU sends button events to whichever HID pointer
  it polled last, so button checks would be racy. Its report-protocol
  path (QEMU's descriptor) and boot protocol are covered by the selftest.
- **By hand (not run here; needs a Wayland desktop):** `./run.sh --usb
  --venus` (or `--usb --gpu`, or plain `--usb`) on a Wayland session:
  1. Boot to the desktop; don't click into the window.
  2. Move the host pointer into the QEMU window: the Wiffer cursor should
     jump to it and follow with no click-to-grab and no offset (GTK hides
     the host pointer over the window; the guest's sprite is what you
     see). Move to all four corners and check the sprite reaches each
     edge exactly.
  3. In the shell window run `mouse`: `last moved by USB slot 1 'QEMU USB
     Tablet'`. Click a taskbar button and scroll a terminal / the browser
     with the wheel.
  4. Resize the QEMU window (`--gpu` / `--venus`: the guest follows) and
     repeat the corners; `scale 2` and repeat.
  5. With `gl=on`, if the pointer is offset or scaled wrongly, note the
     QEMU version and display (QEMU issues #761 / #2447; USB7 records the
     workaround).
  6. `usb` should show `interrupts: MSI-X vector 0x52` with a count that
     grows as you move.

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

**As built (kernel, 2026-12-19):** `usb_kbd.swift`.

- Attach (`attachKeyboard`, offered before the pointer driver): a 03/01/01
  interface, or a report descriptor laid out like the boot report
  (`hidLooksLikeBootKeyboard`), gets SET_PROTOCOL(boot) (if that fails a
  boot-layout one carries on in report protocol) and SET_IDLE(0), so
  reports come only on a change. The sink is `.keyboard(USBKeyboard)`;
  the keyboard is added to `usbKeyboards`. `usb log`: `HID keyboard, boot
  protocol`.
- Reports (`usbKeyboardReport`, event path, no allocation):
  `HIDBootKeyboard.apply` diffs; each change becomes the scancode set 1
  bytes the PS/2 keyboard would send (`usbUsageScancode`: usage → make
  code, 0x100 for E0-prefixed; letters, digits, punctuation, F1-F12,
  arrows and the navigation block, the keypad, Caps/Num/Scroll Lock, the
  eight modifiers, the menu key; Pause and the international keys map to
  nothing) and is fed to the keyboard's own `ScancodeDecoder`, the PS/2
  decoder type, so the `Key`s are identical by construction and Shift,
  Ctrl, Alt/AltGr, Super, Caps and Num Lock are tracked by the same code.
  Each USB keyboard has its own decoder (modifier and lock state, and no
  shared E0 state with the PS/2 byte stream). Order within a report:
  modifiers down, modifiers up, keys up, keys down. Keys go to
  `events.post(.key)` like PS/2's.
- Typematic repeat in software: a key down (not a modifier, Caps, Num or
  Scroll Lock) becomes the repeating key, first repeat after 50 ticks
  (500 ms), then every 3 ticks (30 ms, ~33/s), by feeding its make code
  again, as a PS/2 keyboard's own repeat does. It stops when that key is
  released, when another key goes down (which repeats instead, as on
  PS/2), and on detach. Run from `poll` after the drain
  (`keyboardPoll`), which the 100 Hz timer wakes; one repeat per poll at
  most, so a late loop doesn't burst. The harness's 1 s hold types 18
  characters.
- LEDs: `keyboardPoll` sends SET_REPORT(output) with the Num/Caps Lock
  bits whenever the decoder's lock state differs from what was last sent
  (once at start: 0x00). A control transfer, so never from the event
  path; three failures and it stops trying. `usb` shows `LEDs 0x02`
  with Caps Lock on.
- `usb`: a line per keyboard (reports, keys, repeats, roll-overs, held
  modifiers and locks, the repeating usage, LEDs).
- **Lifecycle (what USB6's hotplug must tear down):** `usbDetachClassDrivers
  (dev)`, already called on a port disconnect and from `disableDevice`,
  runs `usbKeyboardDetach` (stops the repeat, releases every held key and
  modifier through the decoder via `HIDBootKeyboard.reset()`, removes the
  keyboard from `usbKeyboards`) and `usbPointerDetach` (releases held
  buttons, forgets the device as `pointerLastMoved`). The sinks are owned
  by the endpoints (`USBInterruptEndpoint.sink`); `USBKeyboard` holds the
  slot number, not the device, so there is no reference cycle. USB6 must
  call it *before* it frees the endpoint rings and the slot, and reset
  `ep.sink` with the endpoints. A re-enumerated device gets fresh sinks
  from `usbAttachClassDrivers`.
- Harness (`usb_keyboard`, before the desktop): every PS/2
  `KEYBOARD_CHECKS` entry plus Shift symbols, Caps Lock, the keypad
  operators and Enter, Ctrl-A, Ctrl-C and Delete are typed through HMP
  `sendkey` (PS/2) and then as QMP key events to the usb-kbd (each
  modifier down, key down, key up, modifiers up, paced 30 ms); the two
  transcripts must match (colour resets and uptime's digits aside). Caps
  Lock's LED goes to 0x02 and back. A 1 s hold of `x` types 8-45 `x`s
  and nothing after the release. On the desktop, usb-kbd keys reach
  `wintest`. Selftest: boot reports through a scratch keyboard give the
  same `Key`s as the PS/2 decoder fed the matching scancodes, and the
  repeat bookkeeping (start, move, stop, modifiers, Caps Lock, detach).
- Interactive `./run.sh --usb`: the window's keys go to the usb-kbd
  (QEMU activates it), which now types; PS/2 stays for the harness's
  console-less `sendkey`.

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

**As built (2026-12-19):** `xhci_hotplug.swift` (and small changes in
`xhci.swift`, `xhci_device.swift`, `xhci_transfer.swift`).

- **Hotplug, all in the main loop.** The event path still only sets a
  port's bit. `servicePortChanges` (from `poll`, after the drain) reads
  and clears the port's change bits; not connected → every device on the
  port is removed; connected with CSC (a new connection, or an unplug and
  replug faster than the poll) → any old device there is removed and the
  port gets a debounce deadline (`usbConnectDebounceTicks`, 100 ms; a
  change in between restarts it, a disconnect cancels it).
  `serviceConnects` (once per tick) enumerates ports whose deadline has
  passed and that still have a connection and no device, through the boot
  path (`enumerate(port:)`). The bring-up now clears every port's change
  bits first: QEMU leaves CSC set after the controller reset, and a change
  bit already set raises no Port Status Change event, so a later plug on
  an empty port went unseen (that was the "replugged tablet left alone on
  port 7" of USB3).
- **Unplug during enumeration.** Enumeration is synchronous, so the waits
  watch for it: `rootPortConnected(port)` (PORTSC read only after a Port
  Status Change for that port) ends the port reset wait and a control
  transfer's wait at once (QEMU completes nothing for a detached device:
  without this each request would wait out its second), the half-made
  device stays with its reason, and the next `servicePortChanges` tears it
  down. `resetPort` clears the reset's change bits but not CSC, so an
  unplug or replug during the reset is still seen afterwards. The harness
  unplugs during the replug's debounce or enumeration three times (50,
  120, 200 ms after `device_add`) and then replugs cleanly.
- **Teardown** (`removeDevice` → `releaseDevice`): `usbDetachClassDrivers`
  first (buttons and keys released, the repeat stopped, the keyboard
  dropped from `usbKeyboards`, the last mover forgotten), then Disable
  Slot (it stops every endpoint, so nothing of the slot runs after it
  completes; no separate Stop Endpoint), then `freeDeviceMemory`: the
  DCBAA entry cleared (if it still points at this device's output
  context), the four device frames (output and input contexts, EP0 ring,
  control buffer) and each interrupt endpoint's ring and report-buffer
  frames freed, the endpoints dropped (`interruptEndpoints`,
  `endpointByDCI`, each sink back to `.count`), `released` set. The
  slot is marked retired: its late Transfer Events are swallowed, not
  stray, until Enable Slot hands it out again. A failed Disable Slot
  keeps the memory (the controller may still use it) and requests a
  controller reset, which frees it. `disableDevice` (USB3's error path)
  goes through the same release and keeps the record for `lsusb` until
  the port disconnects or the slot is reused. Nothing touches a released
  device's rings: the event path checks `released` before the ring.
- **Controller errors:** USBSTS HSE, HCE, or HCH while it should run
  (checked once per tick in `poll`, and when a command times out), and a
  Host Controller Event with any code but Success (Event Ring Full, Event
  Lost: events may be gone, the rings can't be trusted) log and set
  `resetPending`; `poll` then runs `resetController` (never the event
  path). `resetController`: every device's class drivers detached,
  in-flight bookkeeping cleared, halt + HCRST, *then* every device's memory
  freed (halted: nothing reads it), the DCBAA's device entries zeroed
  (entry 0, the scratchpad array, kept), MaxSlotsEn and DCBAAP written
  again, ports powered, `commandRing.reset()` / `eventRing.reset()`
  (lib/usb), `startRings()` (split out of `setupRings`), No-Op, the ports
  enumerated, and the interrupter re-armed (IMOD, IMAN.IE, INTE; the PCI
  MSI-X setup survives HCRST, so `pciEnableMSIX` isn't called again, which
  would map another table). More than three automatic resets in ten
  seconds and the controller is halted, its devices freed, and left alone
  (`state: failed: repeated controller errors`). QEMU's xHCI can't be made
  to raise HSE/HCE from outside, so `usb reset` (shell) forces the same
  path; the selftest does one too.
- `usb`: `hotplug: connects N, disconnects N, devices freed N (F frames);
  controller resets N`; `usb reset` prints `usb reset: done; N device(s)
  configured; state: running`.
- Selftest (`usbResetTests`): a forced reset frees exactly the device
  frames counted before it (4 + 2 per interrupt endpoint), brings back the
  same devices configured with their class drivers, running without
  error.
- Harness (in the `usb` section): the keyboard unplugged and replugged
  types in the shell; `usb reset` brings both devices back (keyboard types,
  tablet positions exact, MSI-X still on: interrupts keep arriving after
  HCRST in QEMU); on the desktop, ten tablet cycles: `device_del` → gone
  from `lsusb` → an HMP `mouse_move` moves the pointer by exactly that
  and `mouse` says `last moved by PS/2` → `device_add` with the same bus,
  id and `display=` binding → configured again → a QMP absolute move lands
  exactly. Before measuring, warm-up cycles run until the 128-line log
  ring is full (its lines are then replaced, not added). Over the ten
  cycles (about 1.3 s each): frames used outside the heap 574 → 574
  (8347 used, 7773 of them heap chunks, both unchanged), heap bytes
  31,736,960 → 31,737,472 (+512); `usb` 2 devices (2 configured) before
  and after; 10 connects, 10 disconnects, 10 devices and 60 frames freed
  (6 a tablet: 4 + ring + report buffers). `usb log` has no stray events,
  failures, timeouts or controller errors. QEMU puts a replugged device on
  a free physical port, so the tablet moves between root ports from cycle
  to cycle. The three unplugs during the replug logged `port N: gone
  before enumeration` (inside the debounce) and `Address Device failed
  (TRB)` (mid-enumeration: QEMU fails the command for a detached port),
  each cleaned up, then the clean replug worked. Full runs: `./run.sh
  --test` 599 PASS, 0 FAIL, 943 selftests, 367 s; `./run.sh --test --usb`
  671 PASS, 0 FAIL, 965 selftests, 435 s.
- **Where USB8 plugs in:** a hub's port changes go through the same
  debounce-then-`enumerate` path (route string and parent hub in place of
  the root port; `rootPortConnected` becomes "the hub port still has it");
  removing a hub removes its children first (a loop over `devices` by
  parent slot, deepest first, not recursion). Bulk endpoints (storage) add
  their frames to `freeDeviceMemory` and their detach (fail outstanding
  block requests, unregister the `BlockDevice`) to
  `usbDetachClassDrivers`.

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

**As built (2026-12-19):** run.sh and the harness only; no kernel change.

- `./run.sh` adds `-device qemu-xhci,id=xhci -device usb-tablet,bus=xhci.0
  -device usb-kbd,bus=xhci.0` to every run: the plain desktop, `--gpu`,
  `--venus` (sdl,gl=on or egl-headless with `--nographic`), `--uefi`,
  `--nodesktop`, `--nographic`. Interactively the devices are *not* bound
  to a display, so the window's absolute pointer goes to the tablet and
  its keys to the usb-kbd. `--nousb` leaves them out; `--usb` is still
  accepted and does nothing. The PS/2 mouse and keyboard stay (Decision 2).
- `--test` exports `WIFFER_USB=1` (`=0` with `--nousb`); the harness
  treats an unset `WIFFER_USB` as on, so running `tests/serial_session.py`
  directly (`--web-only`, `--usb-only`, ...) has USB too unless
  `WIFFER_USB=0`. Every harness machine keeps USB0's `display=<id>`
  binding, so HMP `mouse_move` / `mouse_button` / `sendkey` reach PS/2 and
  every existing check passes unchanged; the `usb` section runs in every
  full run. `--test262-qemu` passes the same setting through.
- **Harness time:** `./run.sh --test` went from 367 s (599 PASS, 943
  selftests) to 436 s (671 PASS, 965 selftests); `--test --nousb` is 367
  s, the old run. The 69 s are the `usb` section's own machine (about 70
  s alone); the devices on every other machine cost nothing measurable
  (`--test --usb` at USB6 was 435 s), so there was no need to bind them
  only where needed.
- **GL displays and pointer scaling (QEMU issues #761, #2447).** Those
  reports are about QEMU's GTK/SDL window mapping the *host* pointer's
  window position to the tablet's 0..0x7FFF range under `gl=on` (HiDPI
  scale factors, the GL drawing area's size). Checked here: under
  `egl-headless,gl=on` with virtio-vga-gl (the `venus-desktop` section,
  host Venus on lavapipe; it ran here), QMP absolute moves through the
  tablet land exactly on `x * (w - 1) / 0x7FFF` (`venus_usb_tablet`),
  as on VGA and virtio-vga (and after `gpu_resize`'s VNC resizes under
  `--test --gpu`). That covers the guest side and QEMU's console path, not
  the window mapping. Not checked: an actual `gtk,gl=on` / `sdl,gl=on`
  window with a host pointer moving over it. This machine has a Wayland
  session, but no Xvfb or xdotool, and driving the user's real pointer
  over a window on their desktop isn't something the harness (or an
  agent) should do; the "By hand" list in USB4 is the check. No
  workaround is recorded because no offset has been seen; if one shows
  up, `WIFFER_GL_DISPLAY=gtk` / `sdl` swaps the backend for comparison,
  and the fallback is `--nousb` (PS/2 with grab).

## Phase USB8: mass storage and hubs

- Bulk endpoints (USB3's rings, bulk type); Bulk-Only Transport (CBW /
  CSW) with SCSI INQUIRY, READ CAPACITY(10), READ(10), WRITE(10), TEST
  UNIT READY, REQUEST SENSE; a `BlockDevice` like virtio-blk, so FAT32
  mounts it (`-device usb-storage`).
- Hubs (`-device usb-hub`): hub descriptor, port power and reset through
  hub class requests, route strings and the slot context's hub fields.

**Done when:** a FAT32 image on `usb-storage` mounts read/write and
survives a reboot, and a tablet behind a `usb-hub` works.

**As built, mass storage (2026-12-19):** `usb_storage.swift`, with
changes in `xhci_device.swift` (attach points), `xhci_transfer.swift`
(Configure Endpoint for bulk) and `xhci_hotplug.swift` (freeing).

- **What QEMU's `usb-storage` is** (10.2, read with `lsusb`): `46f4:0001`
  'QEMU USB HARDDRIVE' by 'QEMU', USB 3.00, class 00 with one interface
  08/06/50 (SCSI, Bulk-Only), bulk IN 0x81 and OUT 0x02. On `qemu-xhci`
  it is a **SuperSpeed** device on a USB 3 root port (1-4): EP0 512,
  bulk max packet 1024 with an SS companion (max burst 15); behind a
  full-speed hub it is full speed with 64-byte bulk packets (the hub
  part). INQUIRY 'QEMU QEMU HARDDISK 2.5+', type 0 (disk), 512-byte
  blocks. Its first TEST UNIT READY already passes (no unit attention);
  GET MAX LUN answers 0.
- **Attach points.** `USBDevice` now records where it hangs
  (`USBAttachPoint`: root port, speed, route string, parent hub slot and
  id, hub port, TT hub slot and port; `dev.location` is `5` or `5.1.3`),
  and every device gets a unique `id` (slots are reused; what outlives a
  device names it by slot and id). `enumerate(port:)` resets the root port
  and calls `enumerateDevice(at)`, the path the hub driver uses too;
  `addressDevice(at, slot:)` writes the route string and TT fields.
  `lsusb` prints `Port <location>`.
- **Bulk endpoints:** `configureEndpoints` (was `configureInterruptEndpoints`)
  adds, in the same Configure Endpoint, a ring for each bulk endpoint of a
  mass storage interface (08/06/50; other bulk endpoints are logged `not
  used`), with the SS companion's max burst (`forEndpoint(companion:)`
  now gets the real companion). `USBBulkEndpoint` (ring frame, counters);
  `abandonRing` and `freeDeviceMemory` know them. `bulkTransfer(dev, ep,
  buffer:, length:, ticksAllowed:)` is synchronous like
  `controlTransfer`: the buffer is cut at 64 KiB physical boundaries into
  chained Normal TRBs (TD Size from the packets left, ISP on IN, IOC on
  the last), one doorbell, drain until the TD's event, an error or the
  timeout (5 s; 2 s for wrappers), and returns the bytes moved (a short
  packet: the pieces before the event's TRB plus its length less the
  residual). A short packet ends the TD early: its remaining TRBs are
  freed, and a late event for the last one is swallowed (QEMU sends none).
  An error runs `recoverEndpoint` (Reset Endpoint after stall / babble /
  transaction, Stop Endpoint after a timeout, then Set TR Dequeue
  Pointer) before it is thrown; an unplug during the wait throws at once
  (`rootPortConnected`, as for control transfers).
- **Bulk-Only Transport** (`botCommand`): CBW (31 bytes) from a wrapper
  frame, the data stage in a 64 KiB DMA buffer (16 frames), CSW (13 bytes)
  checked by `usbBOTDecodeStatus` against the tag and length. Per the BOT
  spec: a stalled data stage → CLEAR_FEATURE(HALT) and read the CSW; a
  stalled CSW → clear and read it once more; a failed CBW, a transport
  error or timeout, a phase error or an invalid CSW → reset recovery
  (`storageResetRecovery`: Bulk-Only Mass Storage Reset, then each bulk
  endpoint's xHCI ring stopped and restarted if it still had TRBs, and
  CLEAR_FEATURE(HALT) on IN then OUT). `scsiCommand`: CSW status 1 →
  REQUEST SENSE, thrown as `USBStorageError.failed(sense)`.
- **Attach** (`attachStorage`, first in `usbAttachClassDrivers`): GET MAX
  LUN (a stall = one LUN; LUN 0 is used), INQUIRY, TEST UNIT READY until
  it passes (UNIT ATTENTION retried at once, NOT READY after 100 ms, 30
  tries), READ CAPACITY(10). A device that isn't a disk (type 0) or has
  blocks other than 512 bytes is logged and gets no disk; capacity is cut
  at 2^32 blocks (READ(10)). Then a `USBDisk` (a `BlockDevice`) named
  `sda`, `sdb`, ... (the first name neither a block device nor a mounted
  volume uses), appended to `blockDevices`; the kernel prints `sda: USB
  mass storage at port 3 (slot 1), 'QEMU QEMU HARDDISK 2.5+', 131072
  sectors (64 MiB)`. Nothing is mounted automatically: `mkdir /usb;
  mount sda /usb` (`mkfs sda` formats it).
- **I/O:** `USBDisk` holds the device's slot and id only and looks the
  device up for every chunk (`resolve()`; gone, released, disconnected or
  another device in the slot → `.io`). Reads and writes are split into
  READ(10)/WRITE(10) of at most 128 sectors (the data buffer), under
  `diskOperationLock`; a unit attention is retried once. `flush()` is
  SYNCHRONIZE CACHE(10) (new in lib/usb); a device that rejects it with
  ILLEGAL REQUEST is taken to have no cache (QEMU accepts it). Block I/O
  runs on CPU 0 (the VFS's `onCPU0`), and like every USB transfer never
  yields, so it can't interleave with the main loop's drain.
- **Teardown:** `usbDetachClassDrivers` → `usbStorageDetach`: the disk is
  marked gone (every later read, write, flush throws `.io`) and removed
  from `blockDevices`; a volume mounted on it stays mounted (the kernel
  prints `sda: USB disk removed while mounted at /usb (umount it)`), its
  writes fail with `I/O error` (cached directory listings and small
  cached files still show), and `umount` works (it ignores the failing
  sync). The device's frames are 4 + 2 bulk rings + 17 BOT frames = 23,
  freed by `freeDeviceMemory` (`dev.classFrames`); `dev.frameCount`
  counts them for the selftests.
- `lsusb`: a `mass storage:` line (disk, sectors, read and written,
  INQUIRY strings, BOT commands, failed, resets, last sense) and a `bulk:`
  line (transfers, bytes, errors, stalls per endpoint).
- `run.sh --usbdisk IMG` (repeatable) adds `-drive
  file=IMG,if=none,id=usbdiskN,format=raw -device
  usb-storage,bus=xhci.0,drive=usbdiskN`; a missing image is made 64 MiB
  FAT32, label USBDISK, by `tests/fat32.py`. Not with `--nousb` or
  `--test`.
- **Selftest** (`usbStorageTests`, when there is a USB disk: the harness
  gives the main machine a blank 8 MiB one): the device configured with
  two bulk endpoints, INQUIRY and capacity; a write/read/flush round trip
  on the last sector and a 131-sector one across the data buffer (both
  restored); an unknown opcode fails with ILLEGAL REQUEST sense and the
  next command works; a READ(10) of one block with a 1024-byte data stage
  (BOT case Hi > Di; QEMU answers with a short packet, CSW passed with
  residue 512, no stall); a forced reset recovery; no stray events. The
  reset test counts `frameCount` (35 frames with the disk) and checks the
  disk comes back.
- **Harness** (`usb-storage`, its own machine, plus `usb-storage-reboot`):
  a 64 MiB FAT32 image made by `tests/fat32.py` with `/hello.txt` and a
  3 MiB `/big.bin`, attached with `Session(usb_devices=usb_storage_args(img))`.
  `lsusb` (08/06/50, bulk IN and OUT, sda), `disks`, mount, the host's
  files read back (`/bin/wc` over the 3 MiB file), files and a directory
  written, `/bin/iotest /usb` (ring 3), `fsck`, `df`. Unplugged while
  mounted: the kernel's message, a write and a read fail, `disks` drops
  it, `umount` works; plugged back in (`drive_add` + `device_add`: QEMU
  drops the drive with the device) it is `sda` again with the files;
  unplugged in the middle of a 3 MiB read: the read ends, the shell
  carries on. Five unplug/replug cycles while unmounted: frames outside
  the heap unchanged, heap +7 KiB (the log ring). Then `reboot.txt` is
  written, QEMU is killed, the host reads the image (`fat32.fsck` clean,
  every file the guest wrote, the 3 MiB file intact), and a second QEMU
  on the same image mounts it and reads the files back, `fsck` clean.
  `Session.device_del` now waits for the device's own DEVICE_DELETED (a
  usb-storage sends one for its SCSI disk first). `--usb-storage-only`
  runs just these. `./run.sh --test`: 699 PASS, 0 FAIL, 972 selftests.

**As built, hubs (2026-12-19):** `usb_hub_driver.swift`, with the
tree teardown in `xhci_hotplug.swift`.

- **What QEMU's `usb-hub` is** (10.2): `0409:55aa` 'QEMU USB Hub', USB
  1.10, **full speed** (so on a USB 2 root port, 5-8), EP0 8, class 09,
  one interrupt IN endpoint 0x81 (max packet 2, bInterval 255 → context
  interval 10, 128 ms); hub descriptor: 8 ports, no power switching,
  bPwrOn2PwrGood 1 (2 ms), no TT (a full-speed hub has none). Devices
  behind it are **full speed** too (EP0 8, so the Evaluate Context path
  of USB2 now runs: 64 → 8; the tablet's and keyboard's bInterval 10 →
  context interval 6; usb-storage's bulk max packet 64). `-device
  usb-hub,bus=xhci.0,port=1` sits on bus port 1, its devices at
  `port=1.1` ... `1.8`, a hub on its port 4 at `1.4`, and so on.
- **Attach** (`attachHub`, after `attachStorage` in
  `usbAttachClassDrivers`): SET_HUB_DEPTH for a SuperSpeed hub,
  GET_HUB_DESCRIPTOR (`usbHubParseDescriptor`), then Configure Endpoint
  with only the slot context added: Hub = 1, Number of Ports, TT Think
  Time for a high-speed hub, MTT off (multi-TT hubs run single-TT at
  alternate setting 0), as Linux does after reading the descriptor.
  Every port gets SET_PORT_FEATURE(PORT_POWER), then the power-on-to-good
  time (at least 20 ms), then GET_PORT_STATUS: change bits cleared
  (CLEAR_FEATURE C_PORT_*, `changeFeaturesToClear`) and a connected port
  given the root ports' 100 ms debounce. The status change endpoint's
  sink becomes `.hub(USBHub)`. A hub at tier 5 (its devices would need a
  sixth route nibble) or ports past 15 are logged and not used.
- **Port changes:** the event path ORs the report's bitmap into
  `hub.pending` and sets `hubChangesPending` (no allocation).
  `serviceHubChanges` (main loop, after the drain): GET_HUB_STATUS for
  bit 0 (C_HUB_* cleared), and for each flagged port GET_PORT_STATUS,
  the changes cleared, then like a root port: not connected → its
  devices removed; connect change → old device removed, debounce.
  `serviceHubConnects` (once per tick, from `serviceConnects`):
  PORT_RESET, GET_PORT_STATUS each tick until C_PORT_RESET (500 ms at
  most; a disconnect ends it), C_PORT_RESET and the others cleared but
  C_PORT_CONNECTION (a change during the reset stays for the status
  endpoint to report again), 10 ms recovery, the speed from wPortStatus,
  then `enumerateDevice` with the attach point from `usbHubChildAttach`:
  route string (`usbHubRouteString`: the hub's route plus the port at the
  hub's tier), the root port of the path, the parent hub's slot, id and
  port, and for a low- or full-speed device behind a high-speed hub that
  hub's slot and port as TT (inherited from a LS/FS parent hub that has
  one). Every slot on the path uses the root port's slot type.
- **Teardown:** `removeDevice` first removes everything behind the
  device: a list built breadth-first by parent slot *and* id (slots are
  reused), removed from its end, so the deepest go first (`usb log`: the
  mouse behind the inner hub `behind a removed hub: freed`, then the
  inner hub), then the device itself. Root port changes look only at
  root devices (`parentSlot == 0`); `disableDevice` of a hub removes its
  devices too. A controller reset frees every device as before; the root
  hub comes back at once and its devices after their debounce.
- Control transfers to a device behind a hub use `rootPortConnected` of
  the path's root port, as before; a device unplugged from a hub port
  makes QEMU fail its transfers quickly, so no extra check was needed.
- `lsusb`: `Port 5.4.1` locations; for a hub `hub: 8 ports, tier 1, no
  power switching, power-on to good 2 ms; status reports N, port changes
  N, connects N, disconnects N` and `hub ports: 1 full-speed; 2 -; ...`.
- **Selftest** (`usbHubAttachTests`, pure, every run with a controller):
  route strings, parents and TT for FS on HS (TT = the hub), HS on HS (no
  TT), LS behind a FS hub behind a HS hub (TT inherited, route 0x42,
  location `5.2.4`), nothing past 5 tiers or port 15. The TT cases can't
  happen on QEMU (its only hub is full speed): they are untested on a
  device.
- **Harness** (`usb-hub`, its own machine): `usb_args(...,
  root_devices=False)` gives the xHCI alone, then `usb-hub` on port 1
  with the tablet (1.1) and keyboard (1.2), both bound to the display,
  and a usb-storage disk (1.3). `lsusb` shows the hub on root port 5
  and the three devices at 5.1-5.3, all full speed and configured; the
  keyboard types; the disk mounts, reads the 3 MiB file (full-speed bulk:
  64-byte packets), writes, `fsck` clean; on the desktop the tablet's QMP
  absolute moves land exactly; the tablet unplugged from its hub port is
  removed (the hub stays) and plugged back in works; a second hub on
  port 1.4 (tier 2) with a usb-mouse at 1.4.1 enumerates (`Port
  5.4.1`), and removing that hub removes the mouse first; `usb reset`
  brings the whole tree back; unplugging the outer hub removes it and
  every device behind it (the disk too: `sda: removed`), and four
  unplug/replug cycles of the hub with tablet and keyboard leave frames
  outside the heap unchanged and the heap within a few KiB, 3 devices
  freed and back each time, the tablet exact after each. `--usb-hub-only`
  runs just this section.
- Full run with both USB8 parts: `./run.sh --test` 726 PASS, 0 FAIL, 973
  selftests, 466 s (USB7: 671 PASS, 436 s; the `usb-storage`,
  `usb-storage-reboot` and `usb-hub` machines are the difference).

**As built (lib/usb):** `usb_bot.swift` (CBW encode, CSW decode with
signature, tag, status and residue checks; SCSI INQUIRY, TEST UNIT
READY, REQUEST SENSE, READ CAPACITY(10), READ(10), WRITE(10) and their
parsers, fixed and descriptor sense; USB8 added SYNCHRONIZE CACHE(10)) and `usb_hub.swift` (USB 2 and
SuperSpeed hub descriptors, port status and change bits with the
C_PORT_* features to clear, route strings to 5 tiers); the hub class
requests are in `usb_request.swift`, the slot context's hub and TT
fields in `XHCISlotContext`.

---

# After USB8

- **USB 2 hubs with a TT, and SuperSpeed hubs, on a device:** QEMU's
  only hub is full speed, so the TT fields (LS/FS behind a HS hub), MTT,
  TT Think Time and SET_HUB_DEPTH / the SuperSpeed hub descriptor are
  written but only checked by the selftest's arithmetic. A SuperSpeed
  hub's USB 2 half (a second hub on the USB 2 ports) is untested too.
- **Storage:** LUNs past 0, READ(16)/WRITE(16) for disks over 2 TiB,
  4096-byte blocks, write protection (MODE SENSE), UAS (`usb-uas`), and a
  BOT stall on QEMU (it never stalls: a too-long data stage ends with a
  short packet and the residue; the stall paths are written to the spec
  but unexercised). The xHCI data toggle after CLEAR_FEATURE(HALT) on an
  endpoint that wasn't halted on the xHCI side isn't reset (Linux does a
  Configure Endpoint drop/add); QEMU doesn't model toggles.
- **Automount:** a USB disk is mounted by hand (`mount sda /usb`); an
  automount on attach would run FAT32 I/O from the main loop.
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

Resolved:

1. **USB or virtio-input first?** USB was done first (USB0-USB7), for its
   own sake as well as the pointer: it also gives real-hardware input and,
   with USB8, storage. A virtio-tablet stays a possible small extra
   (After USB8).
2. **Default devices at USB7:** interactive runs keep the PS/2 mouse and
   keyboard alongside the tablet and usb-kbd. Harmless: QEMU routes the
   window's absolute pointer motion to the tablet and the window's keys to
   the usb-kbd (the most recently activated keyboard), and the guest's
   PS/2 drivers just see nothing; HMP `mouse_move` / `sendkey` and the
   harness (which binds the USB devices to its display) still reach PS/2.
   `--nousb` gives the PS/2-only machine.
