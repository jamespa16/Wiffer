# lib/usb fixtures (recorded)

Descriptor bytes read from QEMU 10.2's `usb-tablet`, `usb-mouse` and
`usb-kbd` on a `qemu-xhci` root port by the kernel's USB2 enumeration
(`lsusb -x` on `./run.sh --usb`; the mouse added by hand with `-device
usb-mouse,bus=xhci.0`), 2026-12-18. All three enumerate as high-speed USB
2.0 devices: vendor 0x0627, product 0x0001, bMaxPacketSize0 64, one
configuration (value 1, remote wakeup, 100 mA) with one HID interface and
one interrupt IN endpoint 0x81.

| File | What |
|---|---|
| `tablet_device.bin`, `mouse_device.bin`, `kbd_device.bin` | 18-byte device descriptors (strings: manufacturer 1, product 3 / 2 / 4, serial 10 / 9 / 11) |
| `tablet_config.bin` | interface 03/00/00, HID 0x0001 (sic), report descriptor 74 bytes; endpoint max packet 8, bInterval 4 (2^3 microframes: 1 ms) |
| `mouse_config.bin` | interface 03/01/02 (boot mouse), HID 0x0001, report descriptor 52 bytes; max packet 4, bInterval 7 (8 ms) |
| `kbd_config.bin` | interface 03/01/01 (boot keyboard), HID 1.11, report descriptor 63 bytes; max packet 8, bInterval 7 (8 ms) |
| `tablet_report.bin` | 5 buttons (+3 padding), absolute X/Y 0..0x7FFF (16-bit), relative wheel (8-bit): 6-byte reports |
| `mouse_report.bin` | 5 buttons (+3 padding), relative X/Y/wheel (8-bit): 4-byte reports |
| `kbd_report.bin` | boot keyboard: modifiers, reserved, 5 LEDs (output), 6-key array |

Re-record with `lsusb -x` (the hex dumps are these files byte for byte);
keep the names and update the expectations in `tests/usb_tests.swift`.
