// lib/usb: USB Mass Storage Bulk-Only Transport and the SCSI commands a
// block device needs (USB_ROADMAP.md, USB8).
//
// A command is three bulk transfers: a 31-byte Command Block Wrapper
// OUT, the data (IN or OUT, may be empty), a 13-byte Command Status
// Wrapper IN. SCSI fields are big-endian; the wrappers are little-endian.

enum USBBOTError: Error, Equatable {
    /// CSW shorter or longer than 13 bytes.
    case badLength
    /// dCSWSignature is not 'USBS'.
    case badSignature
    /// dCSWTag differs from the CBW's.
    case tagMismatch
    /// bCSWStatus 2: reset recovery (BOT reset, clear both halts) needed.
    case phaseError
    /// bCSWStatus above 2, or a residue larger than the transfer.
    case invalid
}

enum USBBOT {
    static let cbwSignature: UInt32 = 0x4342_5355 // "USBC"
    static let cswSignature: UInt32 = 0x5342_5355 // "USBS"
    static let cbwLength = 31
    static let cswLength = 13
}

/// A Command Block Wrapper.
struct USBBOTCommand: Equatable {
    var tag: UInt32
    var dataLength: UInt32
    var directionIn: Bool
    var lun: UInt8
    /// The SCSI CDB, 1...16 bytes.
    var cdb: [UInt8]

    /// The 31 bytes to send; nil for a CDB outside 1...16 bytes.
    func encode() -> [UInt8]? {
        guard cdb.count >= 1 && cdb.count <= 16 else { return nil }
        var b = [UInt8](repeating: 0, count: USBBOT.cbwLength)
        usbBOTPut32(&b, 0, USBBOT.cbwSignature)
        usbBOTPut32(&b, 4, tag)
        usbBOTPut32(&b, 8, dataLength)
        b[12] = directionIn ? 0x80 : 0
        b[13] = lun & 0x0F
        b[14] = UInt8(cdb.count)
        for (i, v) in cdb.enumerated() { b[15 + i] = v }
        return b
    }
}

func usbBOTPut32(_ b: inout [UInt8], _ i: Int, _ v: UInt32) {
    guard i >= 0, i + 4 <= b.count else { return }
    b[i] = UInt8(truncatingIfNeeded: v); b[i + 1] = UInt8(truncatingIfNeeded: v >> 8)
    b[i + 2] = UInt8(truncatingIfNeeded: v >> 16); b[i + 3] = UInt8(truncatingIfNeeded: v >> 24)
}

/// A decoded Command Status Wrapper.
struct USBBOTStatus: Equatable {
    var tag: UInt32
    /// Bytes of the expected data not transferred.
    var residue: UInt32
    /// 0 passed, 1 failed (send REQUEST SENSE).
    var status: UInt8
    var passed: Bool { status == 0 }
}

/// Validates a CSW against the command it answers. A failed command
/// (status 1) is returned, not thrown: the caller asks for sense data.
func usbBOTDecodeStatus(_ b: [UInt8], expectedTag: UInt32, dataLength: UInt32) throws(USBBOTError) -> USBBOTStatus {
    guard b.count == USBBOT.cswLength else { throw .badLength }
    guard usbLE32(b, 0) == USBBOT.cswSignature else { throw .badSignature }
    let tag = usbLE32(b, 4)
    guard tag == expectedTag else { throw .tagMismatch }
    let residue = usbLE32(b, 8)
    let status = b[12]
    if status == 2 { throw .phaseError }
    guard status <= 1, residue <= dataLength else { throw .invalid }
    return USBBOTStatus(tag: tag, residue: residue, status: status)
}

/// A CSW (for fakes and tests).
func usbBOTEncodeStatus(tag: UInt32, residue: UInt32, status: UInt8) -> [UInt8] {
    var b = [UInt8](repeating: 0, count: USBBOT.cswLength)
    usbBOTPut32(&b, 0, USBBOT.cswSignature); usbBOTPut32(&b, 4, tag); usbBOTPut32(&b, 8, residue)
    b[12] = status
    return b
}

/// Decodes a CBW (for fakes and tests); nil if malformed.
func usbBOTDecodeCommand(_ b: [UInt8]) -> USBBOTCommand? {
    guard b.count == USBBOT.cbwLength, usbLE32(b, 0) == USBBOT.cbwSignature else { return nil }
    let n = Int(b[14])
    guard n >= 1 && n <= 16 else { return nil }
    return USBBOTCommand(tag: usbLE32(b, 4), dataLength: usbLE32(b, 8), directionIn: b[12] & 0x80 != 0,
                         lun: b[13] & 0x0F, cdb: Array(b[15..<(15 + n)]))
}

// MARK: - SCSI commands

enum SCSIOp {
    static let testUnitReady: UInt8 = 0x00
    static let requestSense: UInt8 = 0x03
    static let inquiry: UInt8 = 0x12
    static let readCapacity10: UInt8 = 0x25
    static let read10: UInt8 = 0x28
    static let write10: UInt8 = 0x2A
    static let synchronizeCache10: UInt8 = 0x35
}

func scsiTestUnitReady() -> [UInt8] { [SCSIOp.testUnitReady, 0, 0, 0, 0, 0] }

func scsiInquiry(allocationLength: UInt8 = 36) -> [UInt8] {
    [SCSIOp.inquiry, 0, 0, 0, allocationLength, 0]
}

func scsiRequestSense(allocationLength: UInt8 = 18) -> [UInt8] {
    [SCSIOp.requestSense, 0, 0, 0, allocationLength, 0]
}

func scsiReadCapacity10() -> [UInt8] { [SCSIOp.readCapacity10, 0, 0, 0, 0, 0, 0, 0, 0, 0] }

private func scsiRW10(_ op: UInt8, lba: UInt32, blocks: UInt16) -> [UInt8] {
    [op, 0, UInt8(lba >> 24), UInt8((lba >> 16) & 0xFF), UInt8((lba >> 8) & 0xFF), UInt8(lba & 0xFF),
     0, UInt8(blocks >> 8), UInt8(blocks & 0xFF), 0]
}

/// READ(10): `blocks` blocks from `lba` (data IN, blocks x block size bytes).
func scsiRead10(lba: UInt32, blocks: UInt16) -> [UInt8] { scsiRW10(SCSIOp.read10, lba: lba, blocks: blocks) }

/// WRITE(10): data OUT.
func scsiWrite10(lba: UInt32, blocks: UInt16) -> [UInt8] { scsiRW10(SCSIOp.write10, lba: lba, blocks: blocks) }

/// SYNCHRONIZE CACHE(10) of the whole medium (LBA 0, 0 blocks = to the
/// end): no data. A device without a write cache may fail it with
/// ILLEGAL REQUEST.
func scsiSynchronizeCache10() -> [UInt8] { scsiRW10(SCSIOp.synchronizeCache10, lba: 0, blocks: 0) }

// MARK: - SCSI responses

enum SCSIError: Error, Equatable {
    case truncated
    case badFormat
}

struct SCSIInquiry: Equatable {
    /// Peripheral device type (0 = direct access block device).
    var deviceType: UInt8
    /// Peripheral qualifier (0 = connected).
    var qualifier: UInt8
    var removable: Bool
    var version: UInt8
    var vendor: String
    var product: String
    var revision: String
}

/// Trimmed printable ASCII from b[from..<to]; other bytes become '?'.
func scsiASCII(_ b: [UInt8], _ from: Int, _ to: Int) -> String {
    var out: [UInt8] = []
    var i = max(0, from)
    let end = min(to, b.count)
    while i < end {
        let c = b[i]
        out.append(c >= 0x20 && c < 0x7F ? c : 0x3F)
        i += 1
    }
    while let l = out.last, l == 0x20 { out.removeLast() }
    var s = 0
    while s < out.count && out[s] == 0x20 { s += 1 }
    return String(decoding: out[s...], as: UTF8.self)
}

/// Standard INQUIRY data (at least 36 bytes).
func scsiParseInquiry(_ b: [UInt8]) throws(SCSIError) -> SCSIInquiry {
    guard b.count >= 36 else { throw .truncated }
    return SCSIInquiry(deviceType: b[0] & 0x1F, qualifier: b[0] >> 5, removable: b[1] & 0x80 != 0,
                       version: b[2], vendor: scsiASCII(b, 8, 16), product: scsiASCII(b, 16, 32),
                       revision: scsiASCII(b, 32, 36))
}

struct SCSICapacity: Equatable {
    /// Number of blocks (last LBA + 1).
    var blockCount: UInt64
    var blockSize: UInt32
    var byteCount: UInt64 { blockCount &* UInt64(blockSize) }
}

/// READ CAPACITY(10) data (8 bytes). A block size of 0 or over 64 KiB is
/// `.badFormat`. A last LBA of 0xFFFFFFFF means "use READ CAPACITY(16)":
/// blockCount is then 2^32 and the caller should treat it as a limit.
func scsiParseReadCapacity10(_ b: [UInt8]) throws(SCSIError) -> SCSICapacity {
    guard b.count >= 8 else { throw .truncated }
    let last = UInt32(b[0]) << 24 | UInt32(b[1]) << 16 | UInt32(b[2]) << 8 | UInt32(b[3])
    let size = UInt32(b[4]) << 24 | UInt32(b[5]) << 16 | UInt32(b[6]) << 8 | UInt32(b[7])
    guard size > 0 && size <= 65536 else { throw .badFormat }
    return SCSICapacity(blockCount: UInt64(last) + 1, blockSize: size)
}

struct SCSISense: Equatable {
    /// 0 NO SENSE, 2 NOT READY, 3 MEDIUM ERROR, 5 ILLEGAL REQUEST, 6 UNIT ATTENTION, ...
    var key: UInt8
    /// Additional sense code / qualifier (0x3A/0 medium not present, 0x28/0 medium changed).
    var asc: UInt8
    var ascq: UInt8
}

enum SCSISenseKey {
    static let noSense: UInt8 = 0
    static let recoveredError: UInt8 = 1
    static let notReady: UInt8 = 2
    static let mediumError: UInt8 = 3
    static let hardwareError: UInt8 = 4
    static let illegalRequest: UInt8 = 5
    static let unitAttention: UInt8 = 6
    static let dataProtect: UInt8 = 7
}

/// Sense data, fixed (0x70/0x71) or descriptor (0x72/0x73) format.
func scsiParseSense(_ b: [UInt8]) throws(SCSIError) -> SCSISense {
    guard !b.isEmpty else { throw .truncated }
    switch b[0] & 0x7F {
    case 0x70, 0x71:
        guard b.count >= 3 else { throw .truncated }
        // ASC/ASCQ are absent when the additional length is short.
        let asc = b.count >= 13 ? b[12] : 0, ascq = b.count >= 14 ? b[13] : 0
        return SCSISense(key: b[2] & 0x0F, asc: asc, ascq: ascq)
    case 0x72, 0x73:
        guard b.count >= 4 else { throw .truncated }
        return SCSISense(key: b[1] & 0x0F, asc: b[2], ascq: b[3])
    default:
        throw .badFormat
    }
}
