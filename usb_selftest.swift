// USB1-USB3 selftests (USB_ROADMAP.md): on the live xHCI under
// ./run.sh --usb; nothing to check (and nothing run) without a controller.

func usbTests(_ t: inout SelfTest) {
    guard let c = xhciController else { return }
    t.check("USB1: the xHCI controller is running (rings set up)", c.ok && c.running)
    let before = c.commandsCompleted
    var code: UInt8 = 0
    do throws(USBError) { code = try c.runCommand(XHCITRB.noOpCommand(), "No-Op (selftest)").code } catch {
        print("  note usb: No-Op: \(usbErrorName(error))")
    }
    t.check("USB1: a No-Op command completes with Success", code == 1 && c.commandsCompleted == before + 1)
    t.check("USB1: no host system or controller error",
            c.status & (XHCISts.hostSystemError | XHCISts.hostControllerError | XHCISts.halted) == 0)
}
