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
    usbDeviceTests(&t, c)
}

/// USB2: the devices at boot are enumerated and configured, and a control
/// transfer on EP0 still works afterwards.
func usbDeviceTests(_ t: inout SelfTest, _ c: XHCIController) {
    let devs = c.devices.compactMap { $0 }
    let connected = (1...max(c.maxPorts, 1)).filter { c.maxPorts > 0 && c.portSC($0) & XHCIPort.connected != 0 }
    t.check("USB2: one configured device per connected port",
            devs.count == connected.count && devs.allSatisfy { $0.configured && $0.problem.isEmpty })
    t.check("USB2: descriptors read: vendor, configuration, product string",
            devs.allSatisfy { $0.descriptor.vendorID != 0 && $0.configuration != nil && !$0.product.isEmpty })
    var statusOK = !devs.isEmpty
    for d in devs {
        do throws(USBError) {
            let s = try c.controlTransfer(d, usbReqGetStatus(recipient: 0))
            if s.count != 2 { statusOK = false }
        } catch {
            print("  note usb: GET_STATUS slot \(d.slot): \(usbErrorName(error))")
            statusOK = false
        }
    }
    t.check("USB2: GET_STATUS(device) on each device's EP0", statusOK || devs.isEmpty)
}
