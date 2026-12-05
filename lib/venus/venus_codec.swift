// lib/venus: the Venus wire format (VENUS_ROADMAP.md, phase VK5).
//
// Venus serializes Vulkan commands into a byte stream that virglrenderer
// replays on the host (VK_EXT_command_serialization + VK_MESA_venus_protocol,
// wire format version 1). This file is the hand-written runtime under the
// generated layer (venus_generated.swift, from tools/gen_venus.py). The
// Venus runtime on top (VK6) is venus_transport.swift, venus_ring.swift and
// venus_context.swift.
//
//   VenusEncoder   growable little-endian command buffer with a size limit.
//                  Encoding never throws: a bad argument or the limit sets a
//                  sticky `error`, later writes are dropped, and `finish()`
//                  throws it. A counting mode (`VenusEncoder.measure`) only
//                  adds up sizes, e.g. to size a reply buffer.
//   VenusDecoder   bounds-checked reads over reply bytes from the host. Every
//                  read throws `VenusError` instead of trapping, and array
//                  counts are capped by `VenusLimits` and by the bytes left,
//                  so hostile input can't force a large allocation.
//   VkClearColorValue / VkClearValue   the two unions the subset needs.
//
// Wire rules (all little endian, everything padded to 4 bytes):
//   uint32/int32/float/enum/flags/VkBool32   4 bytes
//   uint8/uint16 scalars                      4 bytes (zero padded)
//   uint64/int64/double/size_t/VkDeviceSize   8 bytes
//   handle                                    uint64 object id (0 = null)
//   pointer to one value                      uint64 count (0 or 1), then it
//   array / fixed-size array                  uint64 count, then the elements;
//                                             byte arrays padded as a whole
//   string                                    uint64 (strlen + 1), the bytes
//                                             and NUL, padded to 4
//   struct                                    sType, pNext chain, members
//   pNext chain                               per element: uint64 1, sType,
//                                             (the rest of the chain), body;
//                                             uint64 0 ends it
//   union                                     uint32 member index, member
//   command                                   VkCommandTypeEXT, VkCommandFlagsEXT,
//                                             parameters in order
//   reply                                     VkCommandTypeEXT, return value,
//                                             then the out parameters

/// Errors from encoding (bad arguments, size limit) and decoding replies.
enum VenusError: Error, Equatable {
    /// The reply ended before a value it needed.
    case truncated
    /// A count, string or chain in the reply is over a `VenusLimits` cap.
    case limitExceeded
    /// The encoder's buffer would pass its size limit.
    case encoderFull
    /// The reply is for a different command than expected.
    case wrongCommand(expected: Int32, got: Int32)
    /// A reply array's count disagrees with the count the reply also sent.
    case countMismatch
    /// A pNext chain in the reply names a struct this decoder can't read.
    case unknownStructType(Int32)
    /// A struct's sType in the reply is not the expected one.
    case wrongStructType(expected: Int32, got: Int32)
    /// A caller-supplied array's length disagrees with its count field
    /// (or another bad argument to the encoder or the runtime).
    case invalidArgument
    /// The Venus context is unusable (VK6e): the reason sticks, and every
    /// later use of the context throws it again. Open a new context.
    case deviceLost(VenusLostReason)
    /// The host's capset is one this runtime refuses (VK6a).
    case unsupportedHost(VenusHostIssue)
    /// The transport (the kernel's GPU fd) failed with this error code.
    case transport(Int32)
    /// A Vulkan command returned this (negative or unexpected) VkResult.
    case vkResult(Int32)
}

/// Why a Venus context was lost (`VenusError.deviceLost`).
enum VenusLostReason: Equatable {
    /// The ring head did not reach a command within the timeout.
    case timeout
    /// The host set VK_RING_STATUS_FATAL_BIT_MESA (it rejected the stream).
    case ringFatal
    /// A reply did not decode (wrong command, truncated, over a limit).
    case malformedReply
    /// The host wrote a ring head outside the window it may be in.
    case badRingHead
    /// The transport failed while the ring was live (submit, notify, map).
    case transport(Int32)
    /// `VenusContext.destroy()` ran.
    case closed
}

/// What is wrong with a host capset (`VenusError.unsupportedHost`).
enum VenusHostIssue: Equatable {
    /// The capset is shorter than its required fields (the byte count).
    case capsetTruncated(Int)
    /// The wire format version is not `venusWireFormatVersion`.
    case wireFormat(UInt32)
    /// vk.xml version below Vulkan 1.1, which Venus requires.
    case vkXmlVersion(UInt32)
    /// VK_EXT_command_serialization or VK_MESA_venus_protocol spec 0.
    case protocolVersion
    /// The host can't make shared-memory blobs (supports_blob_id_0 = 0).
    case noBlobID0
    /// The device has no Venus capset (id 4): a GPU, but not a Venus host.
    case noCapset
}

extension VenusError: CustomStringConvertible {
    var description: String {
        switch self {
        case .truncated: return "truncated"
        case .limitExceeded: return "limit exceeded"
        case .encoderFull: return "encoder full"
        case let .wrongCommand(expected, got): return "wrong command \(got) (expected \(expected))"
        case .countMismatch: return "count mismatch"
        case .unknownStructType(let t): return "unknown struct type \(t)"
        case let .wrongStructType(expected, got): return "wrong sType \(got) (expected \(expected))"
        case .invalidArgument: return "invalid argument"
        case .deviceLost(let r): return "device lost (\(r))"
        case .unsupportedHost(let i): return "unsupported Venus host (\(i))"
        case .transport(let c): return "transport error \(c)"
        case .vkResult(let r): return "VkResult \(r)"
        }
    }
}

extension VenusLostReason: CustomStringConvertible {
    var description: String {
        switch self {
        case .timeout: return "timeout"
        case .ringFatal: return "ring fatal"
        case .malformedReply: return "malformed reply"
        case .badRingHead: return "bad ring head"
        case .transport(let c): return "transport error \(c)"
        case .closed: return "closed"
        }
    }
}

extension VenusHostIssue: CustomStringConvertible {
    var description: String {
        switch self {
        case .capsetTruncated(let n): return "capset truncated (\(n) bytes)"
        case .wireFormat(let v): return "wire format \(v), want \(venusWireFormatVersion)"
        case .vkXmlVersion(let v): return "vk.xml version \(v >> 22).\((v >> 12) & 0x3ff).\(v & 0xfff) below 1.1"
        case .protocolVersion: return "Venus protocol spec version 0"
        case .noBlobID0: return "no shared-memory blobs (supports_blob_id_0 = 0)"
        case .noCapset: return "no Venus capset"
        }
    }
}

/// Caps on what a decoder accepts from the host.
struct VenusLimits {
    /// Elements in one array.
    var maxArrayCount = 1 << 16
    /// Bytes in one string or blob.
    var maxBlobBytes = 1 << 20
    /// Structs in one pNext chain.
    var maxChainLength = 16

    init() {}
}

// MARK: - Encoder

struct VenusEncoder {
    /// The encoded bytes (empty in counting mode).
    private(set) var bytes: [UInt8] = []
    /// Bytes written (or counted) so far.
    private(set) var count = 0
    /// The size limit in bytes.
    let limit: Int
    /// The first error; once set, later writes are ignored.
    private(set) var error: VenusError? = nil
    private let counting: Bool

    init(limit: Int = 1 << 24, reserve: Int = 256) {
        self.limit = max(0, limit)
        counting = false
        bytes.reserveCapacity(min(max(0, reserve), self.limit))
    }

    private init(countingWithLimit limit: Int) {
        self.limit = limit
        counting = true
    }

    /// The size `body` would encode, without storing bytes.
    static func measure(_ body: (inout VenusEncoder) -> Void) -> Int {
        var e = VenusEncoder(countingWithLimit: Int.max)
        body(&e)
        return e.count
    }

    /// The bytes, or the first error.
    func finish() throws(VenusError) -> [UInt8] {
        if let e = error { throw e }
        return bytes
    }

    /// Drop the contents (keeps capacity) so the encoder can be reused.
    mutating func reset() {
        bytes.removeAll(keepingCapacity: true)
        count = 0
        error = nil
    }

    /// Record an error (the first one sticks).
    mutating func fail(_ e: VenusError) {
        if error == nil { error = e }
    }

    var ok: Bool { error == nil }

    private mutating func room(_ n: Int) -> Bool {
        guard error == nil else { return false }
        guard n <= limit - count else { fail(.encoderFull); return false }
        return true
    }

    mutating func u32(_ v: UInt32) {
        guard room(4) else { return }
        count += 4
        if counting { return }
        bytes.append(UInt8(truncatingIfNeeded: v))
        bytes.append(UInt8(truncatingIfNeeded: v >> 8))
        bytes.append(UInt8(truncatingIfNeeded: v >> 16))
        bytes.append(UInt8(truncatingIfNeeded: v >> 24))
    }

    mutating func u64(_ v: UInt64) {
        guard room(8) else { return }
        count += 8
        if counting { return }
        var x = v
        for _ in 0..<8 { bytes.append(UInt8(truncatingIfNeeded: x)); x >>= 8 }
    }

    mutating func i32(_ v: Int32) { u32(UInt32(bitPattern: v)) }
    mutating func i64(_ v: Int64) { u64(UInt64(bitPattern: v)) }
    mutating func f32(_ v: Float) { u32(v.bitPattern) }
    mutating func f64(_ v: Double) { u64(v.bitPattern) }
    mutating func bool32(_ v: Bool) { u32(v ? 1 : 0) }
    /// uint8_t and uint16_t scalars take 4 bytes on the wire.
    mutating func u8(_ v: UInt8) { u32(UInt32(v)) }
    mutating func u16(_ v: UInt16) { u32(UInt32(v)) }

    /// An array count (uint64).
    mutating func arraySize(_ n: Int) { u64(UInt64(max(0, n))) }

    /// A pointer to one value: 1 if present, 0 if NULL.
    mutating func pointer(_ present: Bool) { u64(present ? 1 : 0) }

    /// Raw bytes padded with zeros to a multiple of 4 (no count).
    mutating func padded(_ b: [UInt8]) {
        let n = (b.count + 3) & ~3
        guard room(n) else { return }
        count += n
        if counting { return }
        bytes.append(contentsOf: b)
        for _ in b.count..<n { bytes.append(0) }
    }

    /// A NUL-terminated string: count (strlen + 1), bytes, NUL, padding.
    /// nil is a NULL pointer (count 0). Stops at an embedded NUL, like C.
    mutating func string(_ s: String?) {
        guard let s = s else { arraySize(0); return }
        var b: [UInt8] = []
        for c in s.utf8 { if c == 0 { break }; b.append(c) }
        b.append(0)
        arraySize(b.count)
        padded(b)
    }

    /// A fixed-size char array (char name[N]): count N, then N bytes
    /// (the string, NUL, zero fill). Longer strings are cut to N - 1 bytes.
    mutating func fixedString(_ s: String, size: Int) {
        guard size > 0 else { fail(.invalidArgument); return }
        var b: [UInt8] = []
        for c in s.utf8 { if c == 0 || b.count == size - 1 { break }; b.append(c) }
        while b.count < size { b.append(0) }
        arraySize(size)
        padded(b)
    }

    /// The command header: type and flags.
    mutating func commandHeader(_ type: VkCommandTypeEXT, _ flags: VkCommandFlagsEXT) {
        i32(type.rawValue)
        u32(flags.rawValue)
    }

    /// Check a caller's array against its count field.
    @discardableResult
    mutating func checkCount(_ arrayCount: Int, _ expected: Int) -> Bool {
        if arrayCount == expected { return true }
        fail(.invalidArgument)
        return false
    }
}

// MARK: - Decoder

struct VenusDecoder {
    let bytes: [UInt8]
    private(set) var offset: Int
    let end: Int
    var limits: VenusLimits

    init(_ bytes: [UInt8], from start: Int = 0, count: Int? = nil, limits: VenusLimits = VenusLimits()) {
        self.bytes = bytes
        let s = min(max(start, 0), bytes.count)
        offset = s
        if let c = count { end = s + min(max(c, 0), bytes.count - s) } else { end = bytes.count }
        self.limits = limits
    }

    var remaining: Int { end - offset }
    var atEnd: Bool { offset >= end }

    private mutating func take(_ n: Int) throws(VenusError) -> Int {
        guard n >= 0, n <= end - offset else { throw .truncated }
        let at = offset
        offset += n
        return at
    }

    mutating func u32() throws(VenusError) -> UInt32 {
        let at = try take(4)
        return UInt32(bytes[at]) | UInt32(bytes[at + 1]) << 8 | UInt32(bytes[at + 2]) << 16 | UInt32(bytes[at + 3]) << 24
    }

    mutating func u64() throws(VenusError) -> UInt64 {
        let at = try take(8)
        var v: UInt64 = 0
        for i in (0..<8).reversed() { v = v << 8 | UInt64(bytes[at + i]) }
        return v
    }

    mutating func i32() throws(VenusError) -> Int32 { Int32(bitPattern: try u32()) }
    mutating func i64() throws(VenusError) -> Int64 { Int64(bitPattern: try u64()) }
    mutating func f32() throws(VenusError) -> Float { Float(bitPattern: try u32()) }
    mutating func f64() throws(VenusError) -> Double { Double(bitPattern: try u64()) }
    mutating func bool32() throws(VenusError) -> Bool { try u32() != 0 }
    mutating func u8() throws(VenusError) -> UInt8 { UInt8(truncatingIfNeeded: try u32()) }
    mutating func u16() throws(VenusError) -> UInt16 { UInt16(truncatingIfNeeded: try u32()) }

    /// A pointer marker: true if a value follows.
    mutating func pointer() throws(VenusError) -> Bool { try u64() != 0 }

    /// An array count for elements of at least `minElementSize` wire bytes,
    /// capped by the limits and by the bytes left.
    mutating func arraySize(minElementSize: Int = 4) throws(VenusError) -> Int {
        let n = try u64()
        guard n <= UInt64(limits.maxArrayCount) else { throw .limitExceeded }
        let c = Int(n)
        if minElementSize > 0 && c > remaining / minElementSize { throw .truncated }
        return c
    }

    /// The count of a fixed-size array (at most `size` elements).
    mutating func fixedArraySize(_ size: Int, minElementSize: Int = 4) throws(VenusError) -> Int {
        let n = try arraySize(minElementSize: minElementSize)
        guard n <= size else { throw .limitExceeded }
        return n
    }

    /// n bytes plus padding to 4.
    mutating func padded(_ n: Int) throws(VenusError) -> [UInt8] {
        guard n >= 0, n <= limits.maxBlobBytes else { throw .limitExceeded }
        let p = (n + 3) & ~3
        let at = try take(p)
        return Array(bytes[at..<(at + n)])
    }

    /// A counted byte array (count then padded bytes).
    mutating func blob() throws(VenusError) -> [UInt8] {
        let n = try u64()
        guard n <= UInt64(limits.maxBlobBytes) else { throw .limitExceeded }
        return try padded(Int(n))
    }

    /// A NUL-terminated string; nil for a NULL pointer (count 0).
    mutating func string() throws(VenusError) -> String? {
        let b = try blob()
        if b.isEmpty { return nil }
        return venusCString(b)
    }

    /// A fixed-size char array of at most `size` bytes.
    mutating func fixedString(size: Int) throws(VenusError) -> String {
        let n = try u64()
        guard n <= UInt64(size) else { throw .limitExceeded }
        return venusCString(try padded(Int(n)))
    }

    /// The reply header: check the command type.
    mutating func replyHeader(_ type: VkCommandTypeEXT) throws(VenusError) {
        let got = try i32()
        guard got == type.rawValue else { throw .wrongCommand(expected: type.rawValue, got: got) }
    }

    /// A struct's sType, which must be `expected`.
    mutating func sType(_ expected: VkStructureType) throws(VenusError) {
        let got = try i32()
        guard got == expected.rawValue else { throw .wrongStructType(expected: expected.rawValue, got: got) }
    }

    /// The sTypes of a pNext chain, in chain order. Their bodies follow in
    /// reverse order (the innermost first), which the generated decoders
    /// read next.
    mutating func chainTypes() throws(VenusError) -> [Int32] {
        var types: [Int32] = []
        while try pointer() {
            guard types.count < limits.maxChainLength else { throw .limitExceeded }
            types.append(try i32())
        }
        return types
    }
}

// MARK: - pNext chains

/// A generated `Vk...Next` enum: one case per struct that may extend a
/// given struct. In a chain an element's own pNext is not used: Venus
/// flattens the whole chain onto the base struct, so list every extending
/// struct in the base's `pNext` array.
protocol VenusChainElement {
    var venusStructType: Int32 { get }
    func venusEncodeBody(_ e: inout VenusEncoder)
    func venusEncodeBodyPartial(_ e: inout VenusEncoder)
    static func venusDecodeBody(_ d: inout VenusDecoder, type: Int32) throws(VenusError) -> Self
}

extension VenusEncoder {
    /// A pNext chain: every element's marker and sType, the end marker,
    /// then the bodies innermost first (the wire nests each element's rest
    /// of the chain between its sType and its body).
    mutating func chain<T: VenusChainElement>(_ items: [T]) {
        for x in items { pointer(true); i32(x.venusStructType) }
        pointer(false)
        var i = items.count
        while i > 0 { i -= 1; items[i].venusEncodeBody(&self) }
    }

    /// The chain of an out struct: only what the host needs to fill it.
    mutating func chainPartial<T: VenusChainElement>(_ items: [T]) {
        for x in items { pointer(true); i32(x.venusStructType) }
        pointer(false)
        var i = items.count
        while i > 0 { i -= 1; items[i].venusEncodeBodyPartial(&self) }
    }
}

extension VenusDecoder {
    /// A pNext chain of known structs, in chain order.
    mutating func chain<T: VenusChainElement>(_: T.Type) throws(VenusError) -> [T] {
        let types = try chainTypes()
        var out: [T] = []
        var i = types.count
        while i > 0 { i -= 1; out.append(try T.venusDecodeBody(&self, type: types[i])) }
        out.reverse()
        return out
    }

    /// A pNext chain that must be empty (no extending struct is known).
    mutating func emptyChain() throws(VenusError) {
        let types = try chainTypes()
        if let t = types.first { throw .unknownStructType(t) }
    }
}

/// Bytes up to the first NUL, as UTF-8 (invalid sequences replaced).
func venusCString(_ b: [UInt8]) -> String {
    var n = 0
    while n < b.count && b[n] != 0 { n += 1 }
    return String(decoding: b[0..<n], as: UTF8.self)
}

// MARK: - Unions

/// VkClearColorValue. Venus always sends it as the uint32 member (index 2)
/// carrying the raw bits, as Mesa's encoder does; the host reads the bits.
enum VkClearColorValue: Equatable {
    case float32(Float, Float, Float, Float)
    case int32(Int32, Int32, Int32, Int32)
    case uint32(UInt32, UInt32, UInt32, UInt32)

    init() { self = .uint32(0, 0, 0, 0) }

    var bits: (UInt32, UInt32, UInt32, UInt32) {
        switch self {
        case let .float32(a, b, c, d): return (a.bitPattern, b.bitPattern, c.bitPattern, d.bitPattern)
        case let .int32(a, b, c, d):
            return (UInt32(bitPattern: a), UInt32(bitPattern: b), UInt32(bitPattern: c), UInt32(bitPattern: d))
        case let .uint32(a, b, c, d): return (a, b, c, d)
        }
    }

    func venusEncode(_ e: inout VenusEncoder) {
        let (a, b, c, d) = bits
        e.u32(2)
        e.arraySize(4)
        e.u32(a); e.u32(b); e.u32(c); e.u32(d)
    }
}

/// VkClearValue. Sent as the color member (index 0), as Mesa does; a
/// depth/stencil value travels in the same bits (depth, stencil, 0, 0).
enum VkClearValue: Equatable {
    case color(VkClearColorValue)
    case depthStencil(VkClearDepthStencilValue)

    init() { self = .color(VkClearColorValue()) }

    func venusEncode(_ e: inout VenusEncoder) {
        e.u32(0)
        switch self {
        case .color(let c): c.venusEncode(&e)
        case .depthStencil(let ds):
            VkClearColorValue.uint32(ds.depth.bitPattern, ds.stencil, 0, 0).venusEncode(&e)
        }
    }
}
