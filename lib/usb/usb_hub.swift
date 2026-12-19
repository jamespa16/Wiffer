// lib/usb: hubs (USB 2.0 §11.23-11.24, USB 3.2 §10.15-10.16;
// USB_ROADMAP.md, USB8): the hub descriptor, port status and change bits,
// and route strings for the slot context.

/// A hub descriptor, USB 2 (type 0x29) or SuperSpeed (type 0x2A).
struct USBHubDescriptor: Equatable {
    var superSpeed: Bool
    var numberOfPorts: UInt8
    var characteristics: UInt16
    /// Port power-on to power-good time, in ms (bPwrOn2PwrGood x 2).
    var powerOnToGoodMs: Int
    var controllerCurrent: UInt8
    /// SuperSpeed only: bHubHdrDecLat and wHubDelay (ns).
    var headerDecodeLatency: UInt8 = 0
    var hubDelay: UInt16 = 0
    /// Bit n = device on port n is non-removable (bit 0 reserved).
    var removableMask: UInt32 = 0

    /// wHubCharacteristics bits 1:0: 0 ganged, 1 per-port power switching.
    var perPortPower: Bool { characteristics & 3 == 1 }
    var noPowerSwitching: Bool { characteristics & 2 != 0 }
    var compound: Bool { characteristics & 4 != 0 }
    /// USB 2 TT think time in FS bit times: 8, 16, 24 or 32.
    var ttThinkTimeBits: Int { (Int((characteristics >> 5) & 3) + 1) * 8 }
    /// The slot context's TT Think Time field (0...3).
    var ttThinkTime: UInt8 { UInt8((characteristics >> 5) & 3) }
    var portIndicators: Bool { characteristics & 0x80 != 0 }

    func isRemovable(port: Int) -> Bool {
        guard port >= 1 && port <= 31 else { return true }
        return removableMask & (1 << UInt32(port)) == 0
    }
}

enum USBHubError: Error, Equatable {
    case truncated
    case badType
    case badLength
    /// More ports than a hub can have (USB 2: 255 by format, we cap at
    /// 31 for the bitmaps; SuperSpeed: 15).
    case tooManyPorts
}

/// Parses either hub descriptor type.
func usbHubParseDescriptor(_ b: [UInt8]) throws(USBHubError) -> USBHubDescriptor {
    guard b.count >= 2 else { throw .truncated }
    let len = Int(b[0])
    guard b.count >= len else { throw .truncated }
    switch b[1] {
    case USBDescType.hub:
        guard len >= 7 else { throw .badLength }
        let ports = Int(b[2])
        guard ports <= 31 else { throw .tooManyPorts }
        var d = USBHubDescriptor(superSpeed: false, numberOfPorts: b[2], characteristics: usbLE16(b, 3),
                                 powerOnToGoodMs: Int(b[5]) * 2, controllerCurrent: b[6])
        // DeviceRemovable: (ports + 1) bits, rounded up to bytes.
        let bytes = (ports + 1 + 7) / 8
        guard len >= 7 + bytes else { throw .badLength }
        var mask: UInt32 = 0
        for i in 0..<bytes { mask |= UInt32(b[7 + i]) << UInt32(8 * i) }
        d.removableMask = mask
        return d
    case USBDescType.superSpeedHub:
        guard len >= 12 else { throw .badLength }
        guard b[2] <= 15 else { throw .tooManyPorts }
        var d = USBHubDescriptor(superSpeed: true, numberOfPorts: b[2], characteristics: usbLE16(b, 3),
                                 powerOnToGoodMs: Int(b[5]) * 2, controllerCurrent: b[6])
        d.headerDecodeLatency = b[7]
        d.hubDelay = usbLE16(b, 8)
        d.removableMask = UInt32(usbLE16(b, 10))
        return d
    default:
        throw .badType
    }
}

// MARK: - Port status

/// wPortStatus / wPortChange from GET_PORT_STATUS, USB 2 or SuperSpeed
/// layout.
struct USBHubPortStatus: Equatable {
    var status: UInt16
    var change: UInt16
    var superSpeed: Bool

    /// The 4 bytes of a GET_PORT_STATUS reply; nil if short.
    init?(_ b: [UInt8], superSpeed: Bool) {
        guard b.count >= 4 else { return nil }
        status = usbLE16(b, 0); change = usbLE16(b, 2); self.superSpeed = superSpeed
    }

    init(status: UInt16, change: UInt16, superSpeed: Bool) {
        self.status = status; self.change = change; self.superSpeed = superSpeed
    }

    var connected: Bool { status & 1 != 0 }
    var enabled: Bool { status & 2 != 0 }
    var suspended: Bool { !superSpeed && status & 4 != 0 }
    var overCurrent: Bool { status & 8 != 0 }
    var resetting: Bool { status & 0x10 != 0 }
    var powered: Bool { superSpeed ? status & 0x200 != 0 : status & 0x100 != 0 }
    /// SuperSpeed link state (bits 8:5; 0 = U0).
    var linkState: UInt8 { superSpeed ? UInt8((status >> 5) & 0xF) : 0 }

    /// The attached device's speed as an XHCISpeed value: USB 2 hubs
    /// report low/high in bits 9/10 (neither = full); SuperSpeed hub
    /// ports are always SuperSpeed.
    var speed: UInt8 {
        if superSpeed { return XHCISpeed.superSpeed }
        if status & 0x200 != 0 { return XHCISpeed.low }
        if status & 0x400 != 0 { return XHCISpeed.high }
        return XHCISpeed.full
    }

    var connectionChanged: Bool { change & 1 != 0 }
    var enableChanged: Bool { !superSpeed && change & 2 != 0 }
    var suspendChanged: Bool { !superSpeed && change & 4 != 0 }
    var overCurrentChanged: Bool { change & 8 != 0 }
    var resetChanged: Bool { change & 0x10 != 0 }
    var warmResetChanged: Bool { superSpeed && change & 0x20 != 0 }
    var linkStateChanged: Bool { superSpeed && change & 0x40 != 0 }
    var configErrorChanged: Bool { superSpeed && change & 0x80 != 0 }

    /// The C_PORT_* feature selectors to clear for every set change bit
    /// (at most 6; CLEAR_FEATURE each).
    var changeFeaturesToClear: [UInt16] {
        var f: [UInt16] = []
        if connectionChanged { f.append(USBHubFeature.cPortConnection) }
        if enableChanged { f.append(USBHubFeature.cPortEnable) }
        if suspendChanged { f.append(USBHubFeature.cPortSuspend) }
        if overCurrentChanged { f.append(USBHubFeature.cPortOverCurrent) }
        if resetChanged { f.append(USBHubFeature.cPortReset) }
        if warmResetChanged { f.append(USBHubFeature.cBHPortReset) }
        if linkStateChanged { f.append(USBHubFeature.cPortLinkState) }
        if configErrorChanged { f.append(USBHubFeature.cPortConfigError) }
        return f
    }
}

// MARK: - Route strings

/// Hub tiers a route string can describe (USB 3: five hubs deep).
let usbHubMaxDepth = 5

/// The route string of a device on `port` (1...15) of a hub whose own
/// route string is `hubRoute` at `hubDepth` hubs below the root (a hub on
/// a root port has route 0, depth 0). nil past depth 5 or for a port the
/// 4-bit field can't hold. Devices on root ports have route 0.
func usbHubRouteString(hubRoute: UInt32, hubDepth: Int, port: Int) -> UInt32? {
    guard hubDepth >= 0, hubDepth < usbHubMaxDepth, port >= 1, port <= 15 else { return nil }
    let shift = UInt32(4 * hubDepth)
    // The tier being filled must be empty in the hub's own route.
    guard (hubRoute >> shift) & 0xF == 0, hubRoute >> 20 == 0 else { return nil }
    return hubRoute | UInt32(port) << shift
}

/// Hub tiers in a route string (count of non-zero nibbles from the
/// bottom, stopping at the first zero).
func usbHubRouteDepth(_ route: UInt32) -> Int {
    var d = 0
    while d < usbHubMaxDepth && (route >> UInt32(4 * d)) & 0xF != 0 { d += 1 }
    return d
}

/// The port numbers along a route string, root side first.
func usbHubRoutePorts(_ route: UInt32) -> [UInt8] {
    var out: [UInt8] = []
    let n = usbHubRouteDepth(route)
    for i in 0..<n { out.append(UInt8((route >> UInt32(4 * i)) & 0xF)) }
    return out
}
