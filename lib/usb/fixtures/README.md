# lib/usb fixtures (PROVISIONAL)

Descriptor bytes for QEMU's `usb-tablet`, `usb-mouse` and `usb-kbd`,
written from the standard layouts (HID 1.11 boot keyboard, the classic
QEMU tablet/mouse report descriptors), **not** recorded from a device.
USB_ROADMAP.md USB2 says to replace them with the bytes the kernel reads
from the real devices (`lsusb` on `./run.sh --usb`); until then treat
vendor/product ids, string indices, bInterval and max packet sizes as
illustrative. The report descriptors are the parts the tests lean on.

| File | What |
|---|---|
| `tablet_device.bin`, `mouse_device.bin`, `kbd_device.bin` | 18-byte device descriptors (vendor 0x0627, full-speed form) |
| `tablet_config.bin`, `mouse_config.bin`, `kbd_config.bin` | configuration: interface (HID), HID descriptor, interrupt IN endpoint 0x81 |
| `tablet_report.bin` | 3 buttons, absolute X/Y 0..0x7FFF (16-bit), relative wheel (8-bit): 6-byte reports |
| `mouse_report.bin` | 3 buttons, relative X/Y/wheel (8-bit): 4-byte reports |
| `kbd_report.bin` | boot keyboard: modifiers, reserved, 5 LEDs (output), 6-key array |

Regenerate by hand only; when replacing with recorded bytes, keep the
names and update the expectations in `tests/usb_tests.swift`.
