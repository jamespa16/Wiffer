// lib/usb: HID report descriptors (HID 1.11 §6.2.2) and pointer reports
// (USB_ROADMAP.md, USB4).
//
// `hidReportParse` turns a report descriptor (device-supplied: hostile)
// into a flat field list. It keeps the global item state with a
// fixed-depth Push/Pop stack, the local state per main item, and a
// fixed-depth collection stack: no recursion, every count limited.
// `hidPointerSummary` picks X, Y, wheel and buttons out of the input
// fields for each report id, and `hidPointerExtract` reads them from a
// report. Boot-protocol mice (3-4 byte reports) need no descriptor:
// `hidBootMouseExtract`.

enum HIDReportError: Error, Equatable {
    /// The descriptor is longer than `HIDLimits.maxDescriptorBytes`.
    case tooLong
    /// An item's data runs past the end.
    case truncatedItem
    case tooManyFields
    case collectionTooDeep
    /// End Collection without a Collection.
    case collectionUnderflow
    case pushTooDeep
    case popUnderflow
    /// A report would be longer than `HIDLimits.maxReportBits`.
    case reportTooLarge
    /// Report ID 0 (reserved) or above 255.
    case badReportID
}

enum HIDLimits {
    static let maxDescriptorBytes = 16384
    static let maxFields = 256
    static let maxCollectionDepth = 16
    static let maxPushDepth = 8
    /// Usages remembered per main item (later ones repeat the last).
    static let maxUsagesPerField = 64
    /// 4 KiB reports.
    static let maxReportBits = 4096 * 8
    static let maxReportSize = 1024
    static let maxReportCount = 4096
    /// Buttons a pointer summary tracks.
    static let maxButtons = 16
}

enum HIDMainKind: UInt8, Equatable {
    case input = 0, output = 1, feature = 2
}

/// Usage pages and usages (extended form: page << 16 | id).
enum HIDUsage {
    static let pageGenericDesktop: UInt32 = 0x01
    static let pageKeyboard: UInt32 = 0x07
    static let pageLED: UInt32 = 0x08
    static let pageButton: UInt32 = 0x09
    static let pageConsumer: UInt32 = 0x0C
    static let pageDigitizer: UInt32 = 0x0D
    static let pointer: UInt32 = 0x0001_0001
    static let mouse: UInt32 = 0x0001_0002
    static let keyboard: UInt32 = 0x0001_0006
    static let x: UInt32 = 0x0001_0030
    static let y: UInt32 = 0x0001_0031
    static let wheel: UInt32 = 0x0001_0038
    static let acPan: UInt32 = 0x000C_0238
}

/// One Input, Output or Feature main item.
struct HIDField: Equatable {
    var kind: HIDMainKind = .input
    /// 0 when the descriptor has no Report ID items.
    var reportID: UInt8 = 0
    /// Bit offset of the first element within the report, after the
    /// report id byte (bit 0 = least significant bit of the first byte).
    var bitOffset = 0
    /// Report Size: bits per element.
    var bitSize = 0
    /// Report Count: elements.
    var count = 0
    /// The main item's data bits: 0 Constant, 1 Variable, 2 Relative, ...
    var flags: UInt32 = 0
    /// Explicit Usage items (extended form), at most HIDLimits.maxUsagesPerField.
    var usages: [UInt32] = []
    /// Usage Minimum/Maximum (extended form), used after `usages` run out.
    var usageMin: UInt32 = 0
    var usageMax: UInt32 = 0
    var hasUsageRange = false
    var logicalMin: Int32 = 0
    var logicalMax: Int32 = 0
    /// The usage of the enclosing Application collection (e.g. HIDUsage.mouse), or 0.
    var application: UInt32 = 0

    var isConstant: Bool { flags & 1 != 0 }
    var isVariable: Bool { flags & 2 != 0 }
    var isRelative: Bool { flags & 4 != 0 }
    /// Logical values are signed when the minimum is negative.
    var isSigned: Bool { logicalMin < 0 }

    /// The usage of element `i` (variable fields), or 0 if none.
    func usage(at i: Int) -> UInt32 {
        guard i >= 0 else { return 0 }
        if i < usages.count { return usages[i] }
        if hasUsageRange {
            let k = UInt64(i - usages.count)
            let v = UInt64(usageMin) + k
            return v > UInt64(usageMax) ? usageMax : UInt32(v)
        }
        return usages.last ?? 0
    }
}

/// A parsed report descriptor.
struct HIDReportDescriptor: Equatable {
    var fields: [HIDField] = []
    /// True when any Report ID item was seen: every report then starts
    /// with its id byte.
    var usesReportIDs = false
    /// Top-level Application collection usages, in order.
    var applications: [UInt32] = []
    /// Bits per (kind, report id), excluding the id byte.
    var reportBits: [Int] = [Int](repeating: 0, count: 3 * 256)

    /// Bytes of a report (including its id byte when ids are used), or 0.
    func reportLength(_ kind: HIDMainKind, id: UInt8) -> Int {
        let bits = reportBits[Int(kind.rawValue) * 256 + Int(id)]
        if bits == 0 { return 0 }
        return (bits + 7) / 8 + (usesReportIDs ? 1 : 0)
    }
}

private struct HIDGlobalState {
    var usagePage: UInt32 = 0
    var logicalMin: Int64 = 0
    var logicalMax: Int64 = 0
    var logicalMaxUnsigned: Int64 = 0
    var reportSize = 0
    var reportCount = 0
    var reportID = 0
}

/// Parses a report descriptor into its fields. Long items, physical
/// ranges, units, string and designator locals and delimiters are
/// accepted and ignored. Unclosed collections at the end are tolerated
/// (real devices ship them); an End Collection too many is an error.
func hidReportParse(_ b: [UInt8]) throws(HIDReportError) -> HIDReportDescriptor {
    guard b.count <= HIDLimits.maxDescriptorBytes else { throw .tooLong }
    var out = HIDReportDescriptor()
    var g = HIDGlobalState()
    var stack: [HIDGlobalState] = []
    // Collection stack: (collection type, usage) per level, fixed depth.
    var collections: [UInt32] = []
    var application: UInt32 = 0
    // Locals: (value, extended) pairs.
    var usages: [UInt32] = []
    var usageExt: [Bool] = []
    var usageMin: (UInt32, Bool)? = nil
    var usageMax: (UInt32, Bool)? = nil
    var extraUsages = false

    var i = 0
    while i < b.count {
        let prefix = b[i]
        if prefix == 0xFE { // long item: bDataSize, bLongItemTag, data
            guard b.count - i >= 3 else { throw .truncatedItem }
            let size = Int(b[i + 1])
            guard b.count - i - 3 >= size else { throw .truncatedItem }
            i += 3 + size
            continue
        }
        let size = prefix & 3 == 3 ? 4 : Int(prefix & 3)
        guard b.count - i - 1 >= size else { throw .truncatedItem }
        var data: UInt32 = 0
        for k in 0..<size { data |= UInt32(b[i + 1 + k]) << UInt32(8 * k) }
        let signed: Int64
        switch size {
        case 1: signed = Int64(Int8(truncatingIfNeeded: data))
        case 2: signed = Int64(Int16(truncatingIfNeeded: data))
        case 4: signed = Int64(Int32(bitPattern: data))
        default: signed = 0
        }
        let type = (prefix >> 2) & 3, tag = prefix >> 4
        i += 1 + size

        switch type {
        case 0: // main
            switch tag {
            case 8, 9, 11: // Input, Output, Feature
                let kind: HIDMainKind = tag == 8 ? .input : (tag == 9 ? .output : .feature)
                let slot = Int(kind.rawValue) * 256 + g.reportID
                let start = out.reportBits[slot]
                let bits = g.reportSize * g.reportCount
                guard start + bits <= HIDLimits.maxReportBits else { throw .reportTooLarge }
                if bits > 0 {
                    guard out.fields.count < HIDLimits.maxFields else { throw .tooManyFields }
                    var f = HIDField()
                    f.kind = kind; f.reportID = UInt8(truncatingIfNeeded: g.reportID)
                    f.bitOffset = start; f.bitSize = g.reportSize; f.count = g.reportCount
                    f.flags = data
                    for (k, u) in usages.enumerated() { f.usages.append(hidResolveUsage(u, usageExt[k], g.usagePage)) }
                    if let mn = usageMin, let mx = usageMax {
                        f.usageMin = hidResolveUsage(mn.0, mn.1, g.usagePage)
                        f.usageMax = hidResolveUsage(mx.0, mx.1, g.usagePage)
                        f.hasUsageRange = f.usageMin <= f.usageMax
                    }
                    let lmin = g.logicalMin
                    let lmax = g.logicalMax < lmin ? g.logicalMaxUnsigned : g.logicalMax
                    f.logicalMin = Int32(clamping: lmin); f.logicalMax = Int32(clamping: lmax)
                    f.application = application
                    out.fields.append(f)
                    out.reportBits[slot] = start + bits
                }
            case 10: // Collection
                guard collections.count < HIDLimits.maxCollectionDepth else { throw .collectionTooDeep }
                let u = usages.isEmpty ? 0 : hidResolveUsage(usages[0], usageExt[0], g.usagePage)
                if data & 0xFF == 1 && collections.isEmpty {
                    application = u
                    if out.applications.count < HIDLimits.maxFields { out.applications.append(u) }
                }
                collections.append(u)
            case 12: // End Collection
                guard !collections.isEmpty else { throw .collectionUnderflow }
                collections.removeLast()
                if collections.isEmpty { application = 0 }
            default:
                break
            }
            usages.removeAll(keepingCapacity: true); usageExt.removeAll(keepingCapacity: true)
            usageMin = nil; usageMax = nil; extraUsages = false
        case 1: // global
            switch tag {
            case 0: g.usagePage = data & 0xFFFF
            case 1: g.logicalMin = signed
            case 2: g.logicalMax = signed; g.logicalMaxUnsigned = Int64(data)
            case 7:
                guard data <= UInt32(HIDLimits.maxReportSize) else { throw .reportTooLarge }
                g.reportSize = Int(data)
            case 8:
                guard data >= 1 && data <= 255 else { throw .badReportID }
                g.reportID = Int(data); out.usesReportIDs = true
            case 9:
                guard data <= UInt32(HIDLimits.maxReportCount) else { throw .reportTooLarge }
                g.reportCount = Int(data)
            case 10:
                guard stack.count < HIDLimits.maxPushDepth else { throw .pushTooDeep }
                stack.append(g)
            case 11:
                guard let top = stack.popLast() else { throw .popUnderflow }
                g = top
            default: break // physical min/max, unit exponent, unit
            }
        case 2: // local
            switch tag {
            case 0:
                if usages.count < HIDLimits.maxUsagesPerField {
                    usages.append(data); usageExt.append(size == 4)
                } else { extraUsages = true }
            case 1: usageMin = (data, size == 4)
            case 2: usageMax = (data, size == 4)
            default: break
            }
        default: // reserved
            break
        }
    }
    _ = extraUsages
    return out
}

/// A local usage in extended form: 4-byte usages carry their page.
@inline(__always) func hidResolveUsage(_ v: UInt32, _ extended: Bool, _ page: UInt32) -> UInt32 {
    extended ? v : (page << 16) | (v & 0xFFFF)
}

// MARK: - Bit extraction

/// `bitSize` bits (1...32) at `bitOffset` bits past byte `start` of
/// `bytes`, little-endian bit order; nil if any bit is past the end.
func hidExtractBits(_ bytes: [UInt8], start: Int = 0, bitOffset: Int, bitSize: Int) -> UInt32? {
    guard bitSize >= 1, bitSize <= 32, start >= 0, bitOffset >= 0,
          bitOffset <= Int.max / 2 - 64, start <= Int.max / 16 else { return nil }
    let first = start * 8 + bitOffset
    let last = first + bitSize - 1
    guard last / 8 < bytes.count else { return nil }
    var v: UInt64 = 0
    var k = 0
    var byte = first / 8
    while byte <= last / 8 {
        v |= UInt64(bytes[byte]) << UInt64(8 * k)
        k += 1; byte += 1
    }
    v >>= UInt64(first % 8)
    let mask: UInt64 = bitSize == 32 ? 0xFFFF_FFFF : (UInt64(1) << UInt64(bitSize)) - 1
    return UInt32(v & mask)
}

/// Sign-extends a `bitSize`-bit value.
func hidSignExtend(_ v: UInt32, bitSize: Int) -> Int32 {
    guard bitSize >= 1, bitSize < 32 else { return Int32(bitPattern: v) }
    let shift = UInt32(32 - bitSize)
    return Int32(bitPattern: v << shift) >> Int32(shift)
}

// MARK: - Pointer summary

/// Where one value lives in a report.
struct HIDValueLocation: Equatable {
    var bitOffset = 0
    var bitSize = 0
    var logicalMin: Int32 = 0
    var logicalMax: Int32 = 0
    var relative = false
    var signed: Bool { logicalMin < 0 }
}

/// The pointer-relevant parts of one input report.
struct HIDPointerReport: Equatable {
    var reportID: UInt8 = 0
    var x: HIDValueLocation? = nil
    var y: HIDValueLocation? = nil
    var wheel: HIDValueLocation? = nil
    /// Bit offset of button n+1, or -1 (at most HIDLimits.maxButtons).
    var buttonBits: [Int] = []
    /// Report length in bytes, including the id byte when ids are used.
    var length = 0

    var hasXY: Bool { x != nil && y != nil }
    /// X and Y are absolute (a tablet) rather than deltas (a mouse).
    var absolute: Bool { !(x?.relative ?? true) }
}

struct HIDPointerSummary: Equatable {
    var usesReportIDs = false
    /// Input reports with X/Y, a wheel or buttons, by report id.
    var reports: [HIDPointerReport] = []

    /// The report to use for the pointer: the first with X and Y.
    var primary: HIDPointerReport? {
        for r in reports where r.hasXY { return r }
        return nil
    }
}

/// Picks X, Y, wheel and buttons out of the variable input fields.
/// Values wider than 32 bits are ignored. Returns nil if no input report
/// has X and Y (fall back to boot protocol).
func hidPointerSummary(_ d: HIDReportDescriptor) -> HIDPointerSummary? {
    var s = HIDPointerSummary(usesReportIDs: d.usesReportIDs)
    for f in d.fields where f.kind == .input && f.isVariable && !f.isConstant {
        guard f.bitSize >= 1 && f.bitSize <= 32 else { continue }
        var ri = -1
        for (k, r) in s.reports.enumerated() where r.reportID == f.reportID { ri = k; break }
        if ri < 0 {
            guard s.reports.count < 256 else { continue }
            var r = HIDPointerReport(reportID: f.reportID)
            r.length = d.reportLength(.input, id: f.reportID)
            s.reports.append(r); ri = s.reports.count - 1
        }
        let n = min(f.count, HIDLimits.maxUsagesPerField + HIDLimits.maxButtons)
        for e in 0..<n {
            let u = f.usage(at: e)
            let loc = HIDValueLocation(bitOffset: f.bitOffset + e * f.bitSize, bitSize: f.bitSize,
                                       logicalMin: f.logicalMin, logicalMax: f.logicalMax,
                                       relative: f.isRelative)
            switch u {
            case HIDUsage.x: if s.reports[ri].x == nil { s.reports[ri].x = loc }
            case HIDUsage.y: if s.reports[ri].y == nil { s.reports[ri].y = loc }
            case HIDUsage.wheel: if s.reports[ri].wheel == nil { s.reports[ri].wheel = loc }
            default:
                if u >> 16 == HIDUsage.pageButton {
                    let button = Int(u & 0xFFFF)
                    if button >= 1 && button <= HIDLimits.maxButtons {
                        while s.reports[ri].buttonBits.count < button { s.reports[ri].buttonBits.append(-1) }
                        if s.reports[ri].buttonBits[button - 1] < 0 {
                            s.reports[ri].buttonBits[button - 1] = loc.bitOffset
                        }
                    }
                }
            }
        }
    }
    s.reports = s.reports.filter { $0.x != nil || $0.y != nil || $0.wheel != nil || !$0.buttonBits.isEmpty }
    guard s.primary != nil else { return nil }
    return s
}

/// One decoded pointer report.
struct HIDPointerSample: Equatable {
    var reportID: UInt8 = 0
    /// Absolute position (tablet) or delta (mouse), as the device sent it.
    var x: Int32 = 0
    var y: Int32 = 0
    /// Wheel delta (positive = away from the user).
    var wheel: Int32 = 0
    /// Bit n = button n+1 pressed.
    var buttons: UInt32 = 0
    var hasX = false
    var hasY = false
    var absolute = false
    var xMin: Int32 = 0
    var xMax: Int32 = 0
    var yMin: Int32 = 0
    var yMax: Int32 = 0
}

func hidReadValue(_ bytes: [UInt8], start: Int, _ loc: HIDValueLocation) -> Int32? {
    guard let raw = hidExtractBits(bytes, start: start, bitOffset: loc.bitOffset, bitSize: loc.bitSize) else { return nil }
    if loc.signed { return hidSignExtend(raw, bitSize: loc.bitSize) }
    return Int32(clamping: Int64(raw))
}

/// Decodes a report with a summary. nil when the report id is unknown,
/// or the report too short for X and Y. A missing wheel or button bit
/// (short report) reads as 0.
func hidPointerExtract(_ s: HIDPointerSummary, _ report: [UInt8]) -> HIDPointerSample? {
    var start = 0
    var id: UInt8 = 0
    if s.usesReportIDs {
        guard let first = report.first else { return nil }
        id = first; start = 1
    }
    var found: HIDPointerReport? = nil
    for r in s.reports where r.reportID == id { found = r; break }
    guard let r = found else { return nil }
    var out = HIDPointerSample(reportID: id)
    if let lx = r.x {
        guard let v = hidReadValue(report, start: start, lx) else { return nil }
        out.x = v; out.hasX = true; out.absolute = !lx.relative
        out.xMin = lx.logicalMin; out.xMax = lx.logicalMax
    }
    if let ly = r.y {
        guard let v = hidReadValue(report, start: start, ly) else { return nil }
        out.y = v; out.hasY = true
        out.yMin = ly.logicalMin; out.yMax = ly.logicalMax
    }
    if let lw = r.wheel, let v = hidReadValue(report, start: start, lw) {
        // An absolute wheel is unusual; report it as is.
        out.wheel = v
    }
    for (k, bit) in r.buttonBits.enumerated() where bit >= 0 {
        if let v = hidExtractBits(report, start: start, bitOffset: bit, bitSize: 1), v != 0 {
            out.buttons |= UInt32(1) << UInt32(k)
        }
    }
    return out
}

/// Scales an absolute value in [min, max] to [0, extent - 1] (the
/// tablet's `x * (width - 1) / 0x7FFF`), clamped. 0 if extent < 1.
func hidScaleAbsolute(_ v: Int32, min lo: Int32, max hi: Int32, extent: Int) -> Int {
    guard extent > 1 else { return 0 }
    let range = Int64(hi) - Int64(lo)
    guard range > 0 else { return 0 }
    let c = Swift.max(Int64(lo), Swift.min(Int64(hi), Int64(v))) - Int64(lo)
    return Int(c * Int64(extent - 1) / range)
}

/// Boot-protocol mouse report: buttons, dx, dy (int8) and an optional
/// wheel byte. nil if shorter than 3 bytes.
func hidBootMouseExtract(_ r: [UInt8]) -> HIDPointerSample? {
    guard r.count >= 3 else { return nil }
    var s = HIDPointerSample()
    s.buttons = UInt32(r[0] & 0x1F)
    s.x = Int32(Int8(bitPattern: r[1])); s.y = Int32(Int8(bitPattern: r[2]))
    s.wheel = r.count >= 4 ? Int32(Int8(bitPattern: r[3])) : 0
    s.hasX = true; s.hasY = true; s.absolute = false
    s.xMin = -127; s.xMax = 127; s.yMin = -127; s.yMax = 127
    return s
}

/// The summary a boot-protocol mouse report matches (buttons 1-3, 8-bit
/// relative X, Y, wheel), for code that wants one path.
func hidBootMouseSummary() -> HIDPointerSummary {
    let rel = HIDValueLocation(bitOffset: 8, bitSize: 8, logicalMin: -127, logicalMax: 127, relative: true)
    var r = HIDPointerReport()
    r.x = rel
    var y = rel; y.bitOffset = 16; r.y = y
    var w = rel; w.bitOffset = 24; r.wheel = w
    r.buttonBits = [0, 1, 2]
    r.length = 4
    return HIDPointerSummary(usesReportIDs: false, reports: [r])
}

/// True when the descriptor describes a keyboard laid out like the boot
/// report (modifier byte, reserved byte, 6-key array): then report
/// protocol and boot protocol reports read the same.
func hidLooksLikeBootKeyboard(_ d: HIDReportDescriptor) -> Bool {
    guard !d.usesReportIDs else { return false }
    var mods = false, keys = false
    for f in d.fields where f.kind == .input {
        if f.isVariable && f.bitSize == 1 && f.count == 8 && f.bitOffset == 0
            && f.usage(at: 0) == (HIDUsage.pageKeyboard << 16 | 0xE0) { mods = true }
        if !f.isVariable && f.bitSize == 8 && f.count == 6 && f.bitOffset == 16
            && (f.usageMin >> 16 == HIDUsage.pageKeyboard || f.usage(at: 0) >> 16 == HIDUsage.pageKeyboard) { keys = true }
    }
    return mods && keys
}
