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
    usbTransferTests(&t, c)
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

/// USB3: a stalled control request recovers EP0; every interrupt IN
/// endpoint has its reports queued, and a stop / Set TR Dequeue Pointer /
/// re-arm cycle leaves it the same.
func usbTransferTests(_ t: inout SelfTest, _ c: XHCIController) {
    let devs = c.devices.compactMap { $0 }
    guard let d = devs.first else { return }
    // SYNCH_FRAME (isochronous only): QEMU's HID devices stall it.
    var stalled = false
    do throws(USBError) {
        let b = try c.controlTransfer(d, USBSetupPacket(requestType: 0x82, request: 12, value: 0, index: 0x81, length: 2))
        print("  note usb: SYNCH_FRAME answered \(b.count) bytes")
    } catch {
        stalled = error == .stall
        if !stalled { print("  note usb: SYNCH_FRAME: \(usbErrorName(error))") }
    }
    var after = false
    do throws(USBError) { after = try c.controlTransfer(d, usbReqGetStatus(recipient: 0)).count == 2 } catch {
        print("  note usb: GET_STATUS after the stall: \(usbErrorName(error))")
    }
    t.check("USB3: a stalled control request throws .stall, and EP0 works after recovery", stalled && after)

    // 120 IN transfers of 3 TRBs: EP0's 255-TRB ring wraps (a TD across
    // the Link TRB included) and every one reads the same descriptor.
    var same = 0
    for _ in 0..<120 {
        if let b = try? c.controlTransfer(d, usbReqGetDescriptor(type: USBDescType.device, length: 18)), b == d.deviceBytes {
            same += 1
        }
    }
    t.check("USB3: 120 control transfers across EP0's ring wrap all succeed", same == 120 && d.ep0.inFlight == 0)

    var outBytes = 0
    do throws(USBError) {
        // SET_IDLE(0) to the HID interface: a no-data OUT request (USB4 uses it).
        _ = try c.controlTransfer(d, usbReqHIDSetIdle(interface: 0))
        outBytes = 1
    } catch {
        print("  note usb: SET_IDLE: \(usbErrorName(error))")
    }
    t.check("USB3: a no-data class request (SET_IDLE) completes", outBytes == 1)

    let eps = devs.flatMap { $0.interruptEndpoints }
    t.check("USB3: every HID device has an interrupt IN endpoint with its reports queued",
            !eps.isEmpty && devs.allSatisfy { !$0.interruptEndpoints.isEmpty }
                && eps.allSatisfy { $0.ring.inFlight == $0.depth && $0.errors == 0 })
    guard let ep = d.interruptEndpoints.first else { return }
    let ctx = XHCIEndpointContext(dwords: xhciReadContext(from: pmm.identity(d.outputPhys),
        offset: XHCIContextLayout(hccparams1: c.hccParams1).deviceEndpointOffset(dci: ep.dci)))
    t.check("USB3: the endpoint context is running, interrupt IN, with the converted interval",
            ctx.state == XHCIEndpointState.running && ctx.type == XHCIEndpointType.interruptIn
                && ctx.interval == ep.interval && Int(ctx.maxPacketSize) == ep.maxPacket)
    let strays = c.strayEvents
    c.recoverEndpoint(d, dci: ep.dci, halted: false)
    let idle = ep.ring.inFlight == 0
    c.armEndpoint(d, ep)
    c.drainEvents()
    t.check("USB3: Stop Endpoint + Set TR Dequeue Pointer + re-arm: reports queued again, no stray events",
            idle && ep.ring.inFlight == ep.depth && c.strayEvents == strays && !d.disabled)
}
