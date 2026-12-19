// lib/usb: standard USB descriptors (USB_ROADMAP.md, USB0/USB2).
//
// Everything here parses bytes a device sent, so it is hostile input under
// the lib/ rules: every read is bounds-checked, every count is limited, and
// a malformed descriptor is a typed error, never a trap. Multi-byte fields
// are little-endian (USB wire order).

/// Why a descriptor was rejected.
enum USBDescError: Error, Equatable {
    /// Fewer bytes than the descriptor (or its bLength) needs.
    case truncated
    /// bLength smaller than the descriptor's fixed part (or < 2 in a walk).
    case badLength
    /// bDescriptorType is not the one asked for.
    case badType
    /// wTotalLength smaller than the configuration header.
    case badTotalLength
    /// More interfaces or endpoints than `USBDescLimits` allows.
    case tooMany
}

/// Limits on what a configuration walk keeps (a device can claim anything).
enum USBDescLimits {
    /// Interfaces (counting alternate settings) per configuration.
    static let maxInterfaces = 32
    /// Endpoints per interface (the spec allows 30 plus EP0).
    static let maxEndpoints = 32
    /// Descriptors visited in one configuration walk.
    static let maxDescriptors = 1024
}

/// Descriptor type codes (bDescriptorType).
enum USBDescType {
    static let device: UInt8 = 1
    static let configuration: UInt8 = 2
    static let string: UInt8 = 3
    static let interface: UInt8 = 4
    static let endpoint: UInt8 = 5
    static let deviceQualifier: UInt8 = 6
    static let interfaceAssociation: UInt8 = 11
    static let bos: UInt8 = 15
    static let hid: UInt8 = 0x21
    static let hidReport: UInt8 = 0x22
    static let hub: UInt8 = 0x29
    static let superSpeedHub: UInt8 = 0x2A
    static let ssEndpointCompanion: UInt8 = 0x30
}

/// Class codes (bDeviceClass / bInterfaceClass) the stack cares about.
enum USBClass {
    static let perInterface: UInt8 = 0
    static let hid: UInt8 = 3
    static let massStorage: UInt8 = 8
    static let hub: UInt8 = 9
    static let vendor: UInt8 = 0xFF
}

@inline(__always) func usbLE16(_ b: [UInt8], _ i: Int) -> UInt16 {
    guard i >= 0, i + 1 < b.count else { return 0 }
    return UInt16(b[i]) | UInt16(b[i + 1]) << 8
}

@inline(__always) func usbLE32(_ b: [UInt8], _ i: Int) -> UInt32 {
    guard i >= 0, i + 3 < b.count else { return 0 }
    return UInt32(b[i]) | UInt32(b[i + 1]) << 8 | UInt32(b[i + 2]) << 16 | UInt32(b[i + 3]) << 24
}

@inline(__always) func usbByte(_ b: [UInt8], _ i: Int) -> UInt8 {
    guard i >= 0, i < b.count else { return 0 }
    return b[i]
}

/// Checks the header of the descriptor at `offset`: enough bytes for
/// `minLength`, bLength >= minLength and within the data, the right type.
/// Returns bLength.
func usbDescCheck(_ b: [UInt8], at offset: Int, type: UInt8, minLength: Int) throws(USBDescError) -> Int {
    guard offset >= 0, offset <= b.count, b.count - offset >= 2 else { throw .truncated }
    let len = Int(b[offset])
    guard b[offset + 1] == type else { throw .badType }
    guard len >= minLength else { throw .badLength }
    guard b.count - offset >= len else { throw .truncated }
    return len
}

// MARK: - Device

/// The 18-byte device descriptor.
struct USBDeviceDescriptor: Equatable {
    var bcdUSB: UInt16 = 0
    var deviceClass: UInt8 = 0
    var deviceSubClass: UInt8 = 0
    var deviceProtocol: UInt8 = 0
    /// Raw bMaxPacketSize0 (for SuperSpeed it is an exponent: 9 = 512).
    var maxPacketSize0: UInt8 = 0
    var vendorID: UInt16 = 0
    var productID: UInt16 = 0
    var bcdDevice: UInt16 = 0
    var manufacturerIndex: UInt8 = 0
    var productIndex: UInt8 = 0
    var serialIndex: UInt8 = 0
    var numConfigurations: UInt8 = 0
}

/// Parses a full device descriptor (18 bytes).
func usbDescParseDevice(_ b: [UInt8]) throws(USBDescError) -> USBDeviceDescriptor {
    _ = try usbDescCheck(b, at: 0, type: USBDescType.device, minLength: 18)
    var d = USBDeviceDescriptor()
    d.bcdUSB = usbLE16(b, 2)
    d.deviceClass = b[4]; d.deviceSubClass = b[5]; d.deviceProtocol = b[6]
    d.maxPacketSize0 = b[7]
    d.vendorID = usbLE16(b, 8); d.productID = usbLE16(b, 10); d.bcdDevice = usbLE16(b, 12)
    d.manufacturerIndex = b[14]; d.productIndex = b[15]; d.serialIndex = b[16]
    d.numConfigurations = b[17]
    return d
}

/// bMaxPacketSize0 from the first 8 bytes of a device descriptor (the
/// GET_DESCRIPTOR(device, 8) every driver does before addressing fully).
func usbDescParseDevicePrefix(_ b: [UInt8]) throws(USBDescError) -> UInt8 {
    guard b.count >= 8 else { throw .truncated }
    guard b[1] == USBDescType.device else { throw .badType }
    guard b[0] >= 8 else { throw .badLength }
    return b[7]
}

// MARK: - Configuration, interface, endpoint

/// The 9-byte configuration descriptor header.
struct USBConfigDescriptor: Equatable {
    var totalLength: UInt16 = 0
    var numInterfaces: UInt8 = 0
    var configurationValue: UInt8 = 0
    var configurationIndex: UInt8 = 0
    var attributes: UInt8 = 0
    /// bMaxPower (units of 2 mA, 8 mA at SuperSpeed).
    var maxPower: UInt8 = 0
    var selfPowered: Bool { attributes & 0x40 != 0 }
    var remoteWakeup: Bool { attributes & 0x20 != 0 }
}

/// The header alone (from a GET_DESCRIPTOR(config, 9)): gives wTotalLength.
func usbDescParseConfigHeader(_ b: [UInt8]) throws(USBDescError) -> USBConfigDescriptor {
    _ = try usbDescCheck(b, at: 0, type: USBDescType.configuration, minLength: 9)
    var c = USBConfigDescriptor()
    c.totalLength = usbLE16(b, 2)
    c.numInterfaces = b[4]; c.configurationValue = b[5]; c.configurationIndex = b[6]
    c.attributes = b[7]; c.maxPower = b[8]
    guard c.totalLength >= 9 else { throw .badTotalLength }
    return c
}

struct USBInterfaceDescriptor: Equatable {
    var interfaceNumber: UInt8 = 0
    var alternateSetting: UInt8 = 0
    var numEndpoints: UInt8 = 0
    var interfaceClass: UInt8 = 0
    var interfaceSubClass: UInt8 = 0
    var interfaceProtocol: UInt8 = 0
    var interfaceIndex: UInt8 = 0
}

func usbDescParseInterface(_ b: [UInt8], at o: Int = 0) throws(USBDescError) -> USBInterfaceDescriptor {
    _ = try usbDescCheck(b, at: o, type: USBDescType.interface, minLength: 9)
    return USBInterfaceDescriptor(interfaceNumber: b[o + 2], alternateSetting: b[o + 3],
                                  numEndpoints: b[o + 4], interfaceClass: b[o + 5],
                                  interfaceSubClass: b[o + 6], interfaceProtocol: b[o + 7],
                                  interfaceIndex: b[o + 8])
}

/// Endpoint transfer types (bmAttributes bits 1:0).
enum USBTransferType: UInt8, Equatable {
    case control = 0, isochronous = 1, bulk = 2, interrupt = 3
}

struct USBEndpointDescriptor: Equatable {
    /// bEndpointAddress: bit 7 = IN, bits 3:0 = endpoint number.
    var address: UInt8 = 0
    var attributes: UInt8 = 0
    /// Raw wMaxPacketSize (bits 12:11 = extra transactions per microframe at HS).
    var maxPacketSizeRaw: UInt16 = 0
    var interval: UInt8 = 0

    var number: UInt8 { address & 0x0F }
    var isIn: Bool { address & 0x80 != 0 }
    var transferType: USBTransferType { USBTransferType(rawValue: attributes & 3) ?? .control }
    /// Bytes per packet (bits 10:0).
    var maxPacketSize: Int { Int(maxPacketSizeRaw & 0x7FF) }
    /// Extra transactions per microframe for high-speed periodic endpoints (0..2).
    var highBandwidthMult: Int { min(Int((maxPacketSizeRaw >> 11) & 3), 2) }
}

func usbDescParseEndpoint(_ b: [UInt8], at o: Int = 0) throws(USBDescError) -> USBEndpointDescriptor {
    _ = try usbDescCheck(b, at: o, type: USBDescType.endpoint, minLength: 7)
    return USBEndpointDescriptor(address: b[o + 2], attributes: b[o + 3],
                                 maxPacketSizeRaw: usbLE16(b, o + 4), interval: b[o + 6])
}

/// SuperSpeed Endpoint Companion (type 0x30, 6 bytes).
struct USBSSCompanionDescriptor: Equatable {
    var maxBurst: UInt8 = 0
    var attributes: UInt8 = 0
    var bytesPerInterval: UInt16 = 0
    /// Bulk: log2 of max streams. Isochronous: Mult (bits 1:0).
    var maxStreamsExponent: UInt8 { attributes & 0x1F }
    var isochMult: UInt8 { attributes & 3 }
}

func usbDescParseSSCompanion(_ b: [UInt8], at o: Int = 0) throws(USBDescError) -> USBSSCompanionDescriptor {
    _ = try usbDescCheck(b, at: o, type: USBDescType.ssEndpointCompanion, minLength: 6)
    return USBSSCompanionDescriptor(maxBurst: min(b[o + 2], 15), attributes: b[o + 3],
                                    bytesPerInterval: usbLE16(b, o + 4))
}

/// The HID class descriptor (type 0x21) that follows a HID interface.
struct USBHIDDescriptor: Equatable {
    var bcdHID: UInt16 = 0
    var countryCode: UInt8 = 0
    /// wDescriptorLength of the first report descriptor (type 0x22), or 0.
    var reportDescriptorLength: UInt16 = 0
    /// Number of class descriptors listed (bNumDescriptors).
    var numDescriptors: UInt8 = 0
}

func usbDescParseHID(_ b: [UInt8], at o: Int = 0) throws(USBDescError) -> USBHIDDescriptor {
    let len = try usbDescCheck(b, at: o, type: USBDescType.hid, minLength: 6)
    var h = USBHIDDescriptor(bcdHID: usbLE16(b, o + 2), countryCode: b[o + 4],
                             reportDescriptorLength: 0, numDescriptors: b[o + 5])
    // (bDescriptorType, wDescriptorLength) pairs, as many as bLength holds.
    var i = 0
    while i < Int(h.numDescriptors) && 6 + i * 3 + 3 <= len {
        let p = o + 6 + i * 3
        if b[p] == USBDescType.hidReport { h.reportDescriptorLength = usbLE16(b, p + 1); break }
        i += 1
    }
    return h
}

// MARK: - Configuration walk

struct USBEndpoint: Equatable {
    var descriptor: USBEndpointDescriptor
    var companion: USBSSCompanionDescriptor? = nil
}

struct USBInterface: Equatable {
    var descriptor: USBInterfaceDescriptor
    var endpoints: [USBEndpoint] = []
    var hid: USBHIDDescriptor? = nil
    var hubDescriptorSeen = false
}

/// A parsed configuration: header, then every interface (alternate
/// settings are separate entries) with its endpoints and class descriptors.
struct USBConfiguration: Equatable {
    var descriptor: USBConfigDescriptor
    var interfaces: [USBInterface] = []

    /// The interfaces with alternate setting 0 (what SET_CONFIGURATION selects).
    var defaultInterfaces: [USBInterface] { interfaces.filter { $0.descriptor.alternateSetting == 0 } }
}

/// Walks a full configuration descriptor (wTotalLength bytes; extra bytes
/// after wTotalLength are ignored, fewer are `.truncated`). Descriptors
/// before the first interface (interface association, vendor) and unknown
/// types are skipped; endpoints, SS companions and HID descriptors attach
/// to the interface (or endpoint) before them. A bad descriptor header
/// anywhere is an error: the kernel leaves such a device unconfigured.
func usbDescParseConfiguration(_ b: [UInt8]) throws(USBDescError) -> USBConfiguration {
    let header = try usbDescParseConfigHeader(b)
    let total = Int(header.totalLength)
    guard b.count >= total else { throw .truncated }
    var config = USBConfiguration(descriptor: header)
    var o = Int(b[0])
    var visited = 0
    while o < total {
        visited += 1
        guard visited <= USBDescLimits.maxDescriptors else { throw .tooMany }
        guard total - o >= 2 else { throw .truncated }
        let len = Int(b[o]), type = b[o + 1]
        guard len >= 2 else { throw .badLength }
        guard total - o >= len else { throw .truncated }
        switch type {
        case USBDescType.interface:
            guard config.interfaces.count < USBDescLimits.maxInterfaces else { throw .tooMany }
            config.interfaces.append(USBInterface(descriptor: try usbDescParseInterface(b, at: o)))
        case USBDescType.endpoint:
            let ep = try usbDescParseEndpoint(b, at: o)
            let n = config.interfaces.count
            if n > 0 {
                guard config.interfaces[n - 1].endpoints.count < USBDescLimits.maxEndpoints else { throw .tooMany }
                config.interfaces[n - 1].endpoints.append(USBEndpoint(descriptor: ep))
            }
        case USBDescType.ssEndpointCompanion:
            let c = try usbDescParseSSCompanion(b, at: o)
            let n = config.interfaces.count
            if n > 0, !config.interfaces[n - 1].endpoints.isEmpty {
                let e = config.interfaces[n - 1].endpoints.count - 1
                config.interfaces[n - 1].endpoints[e].companion = c
            }
        case USBDescType.hid:
            let h = try usbDescParseHID(b, at: o)
            let n = config.interfaces.count
            if n > 0, config.interfaces[n - 1].hid == nil { config.interfaces[n - 1].hid = h }
        case USBDescType.hub, USBDescType.superSpeedHub:
            let n = config.interfaces.count
            if n > 0 { config.interfaces[n - 1].hubDescriptorSeen = true }
        default:
            break
        }
        o += len
    }
    return config
}

// MARK: - String descriptors

/// Longest string kept, in UTF-16 code units (a descriptor holds at most 126).
let usbDescMaxStringUnits = 126

/// String descriptor index 0: the supported LANGIDs (e.g. 0x0409).
func usbDescParseLanguages(_ b: [UInt8]) throws(USBDescError) -> [UInt16] {
    let len = try usbDescCheck(b, at: 0, type: USBDescType.string, minLength: 2)
    var out: [UInt16] = []
    var i = 2
    while i + 1 < len { out.append(usbLE16(b, i)); i += 2 }
    return out
}

/// A string descriptor's UTF-16LE text as a String. Unpaired surrogates
/// become U+FFFD; a trailing odd byte is dropped; trailing NULs (some
/// devices pad) are trimmed.
func usbDescParseString(_ b: [UInt8]) throws(USBDescError) -> String {
    let len = try usbDescCheck(b, at: 0, type: USBDescType.string, minLength: 2)
    var units: [UInt16] = []
    var i = 2
    while i + 1 < len && units.count < usbDescMaxStringUnits { units.append(usbLE16(b, i)); i += 2 }
    while let last = units.last, last == 0 { units.removeLast() }
    return usbUTF16ToString(units)
}

/// UTF-16 code units → String, replacing unpaired surrogates with U+FFFD.
func usbUTF16ToString(_ units: [UInt16]) -> String {
    var utf8: [UInt8] = []
    utf8.reserveCapacity(units.count * 3)
    var i = 0
    while i < units.count {
        var scalar = UInt32(units[i])
        if scalar >= 0xD800 && scalar <= 0xDBFF {
            if i + 1 < units.count, units[i + 1] >= 0xDC00, units[i + 1] <= 0xDFFF {
                scalar = 0x10000 + ((scalar - 0xD800) << 10) + (UInt32(units[i + 1]) - 0xDC00)
                i += 1
            } else {
                scalar = 0xFFFD
            }
        } else if scalar >= 0xDC00 && scalar <= 0xDFFF {
            scalar = 0xFFFD
        }
        usbAppendUTF8(&utf8, scalar)
        i += 1
    }
    return String(decoding: utf8, as: UTF8.self)
}

func usbAppendUTF8(_ out: inout [UInt8], _ s: UInt32) {
    switch s {
    case 0..<0x80:
        out.append(UInt8(s))
    case 0x80..<0x800:
        out.append(UInt8(0xC0 | (s >> 6))); out.append(UInt8(0x80 | (s & 0x3F)))
    case 0x800..<0x10000:
        out.append(UInt8(0xE0 | (s >> 12))); out.append(UInt8(0x80 | ((s >> 6) & 0x3F)))
        out.append(UInt8(0x80 | (s & 0x3F)))
    default:
        let v = min(s, 0x10FFFF)
        out.append(UInt8(0xF0 | (v >> 18))); out.append(UInt8(0x80 | ((v >> 12) & 0x3F)))
        out.append(UInt8(0x80 | ((v >> 6) & 0x3F))); out.append(UInt8(0x80 | (v & 0x3F)))
    }
}

/// Encodes a String as a string descriptor (for fakes and tests).
func usbDescEncodeString(_ s: String) -> [UInt8] {
    var units: [UInt16] = []
    for u in s.utf16 { if units.count >= usbDescMaxStringUnits { break }; units.append(u) }
    var out: [UInt8] = [UInt8(2 + units.count * 2), USBDescType.string]
    for u in units { out.append(UInt8(u & 0xFF)); out.append(UInt8(u >> 8)) }
    return out
}
