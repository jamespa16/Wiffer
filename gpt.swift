// SH11: GPT partitions as block devices.
//
// The layout is UEFI's (spec section 5.3), with 512-byte sectors: a
// protective MBR in sector 0, the primary header in sector 1 and its entry
// array, and a backup of both at the end of the disk. A disk counts as GPT
// only if the MBR has a 0xEE entry (a reformatted disk can keep an old
// backup header); then the primary header is used if it and its entries
// check out, else the backup.
//
// Everything on the disk is untrusted: CRCs over header and entries, then
// limits on the entry count and size, checked arithmetic, and a partition
// must lie inside the usable area and overlap no earlier one, or it is
// skipped (and counted).
//
// Partitions are found by type, never by position (diskMounts): the EFI
// System Partition goes to /boot and the first Microsoft basic data
// partition to /disk. tools/selfhost/mkimage.py writes such disks.

/// A GUID as its 16 bytes on disk (first three fields little-endian).
struct GPTGUID: Equatable {
    var low: UInt64
    var high: UInt64
    /// C12A7328-F81F-11D2-BA4B-00A0C93EC93B
    static let efiSystem = GPTGUID(low: 0x11D2_F81F_C12A_7328, high: 0x3BC9_3EC9_A000_4BBA)
    /// EBD0A0A2-B9E5-4433-87C0-68B6B72699C7
    static let basicData = GPTGUID(low: 0x4433_B9E5_EBD0_A0A2, high: 0xC799_26B7_B668_C087)
    var isZero: Bool { low == 0 && high == 0 }
}

struct GPTPartition: Equatable {
    /// Its entry's number, from 1.
    var number: Int
    var type: GPTGUID
    var first: UInt64
    var count: UInt64
}

struct GPTTable: Equatable {
    var partitions: [GPTPartition] = []
    /// Entries that are out of range or overlap an earlier one.
    var skipped = 0
    /// Read from the backup, the primary being damaged.
    var usedBackup = false
}

let gptMaxEntries = 1024
/// Partitions of one disk that become devices.
let gptMaxPartitions = 32

extension Array where Element == UInt8 {
    func le64(_ i: Int) -> UInt64 { UInt64(le32(i)) | UInt64(le32(i + 4)) << 32 }
}

/// CRC-32 (IEEE 802.3, reflected), as GPT uses it.
func gptCRC32(_ bytes: ArraySlice<UInt8>, _ start: UInt32 = 0) -> UInt32 {
    var c = ~start
    for b in bytes {
        c ^= UInt32(b)
        for _ in 0..<8 { c = c >> 1 ^ (c & 1 != 0 ? 0xEDB8_8320 : 0) }
    }
    return ~c
}

/// The table on `dev`, or nil if it isn't a GPT disk (or both copies are bad).
func gptRead(_ dev: BlockDevice) throws(BlockError) -> GPTTable? {
    guard dev.sectorCount >= 68 else { return nil }
    let mbr = try dev.read(0, count: 1)
    guard mbr[510] == 0x55, mbr[511] == 0xAA else { return nil }
    var protective = false
    for i in 0..<4 where mbr[446 + 16 * i + 4] == 0xEE { protective = true }
    guard protective else { return nil }
    if let t = try gptReadCopy(dev, header: 1) { return t }
    guard var t = try gptReadCopy(dev, header: dev.sectorCount - 1) else { return nil }
    t.usedBackup = true
    return t
}

private func gptReadCopy(_ dev: BlockDevice, header lba: UInt64) throws(BlockError) -> GPTTable? {
    let h = try dev.read(lba, count: 1)
    let headerSize = Int(h.le32(12))
    guard h.le64(0) == 0x5452_4150_2049_4645, h.le32(8) >> 16 == 1, // "EFI PART", revision 1.x
          headerSize >= 92, headerSize <= sectorSize else { return nil }
    var zeroed = h
    zeroed.put32(16, 0)
    guard gptCRC32(zeroed[0..<headerSize]) == h.le32(16), h.le64(24) == lba else { return nil }
    let usableFirst = h.le64(40), usableLast = h.le64(48)
    let entriesAt = h.le64(72), entryCount = Int(h.le32(80)), entrySize = Int(h.le32(84))
    guard usableFirst >= 2, usableFirst <= usableLast, usableLast < dev.sectorCount,
          entryCount >= 1, entryCount <= gptMaxEntries,
          entrySize >= 128, entrySize <= 4096, entrySize & (entrySize - 1) == 0 else { return nil }
    let length = entryCount * entrySize
    let sectors = (length + sectorSize - 1) / sectorSize
    guard entriesAt >= 2, entriesAt < dev.sectorCount, UInt64(sectors) <= dev.sectorCount - entriesAt,
          entriesAt + UInt64(sectors) <= usableFirst || entriesAt > usableLast else { return nil }
    // In pieces: the array may be 4 MiB.
    var crc: UInt32 = 0
    var table = GPTTable()
    var done = 0
    while done < length {
        let n = min(64 * 1024, length - done)
        let piece = try dev.read(entriesAt + UInt64(done / sectorSize), count: (n + sectorSize - 1) / sectorSize)
        crc = gptCRC32(piece[0..<n], crc)
        for o in stride(from: 0, to: n, by: entrySize) {
            let type = GPTGUID(low: piece.le64(o), high: piece.le64(o + 8))
            if type.isZero { continue }
            let first = piece.le64(o + 32), last = piece.le64(o + 40)
            guard first >= usableFirst, first <= last, last <= usableLast, table.partitions.count < gptMaxPartitions,
                  !table.partitions.contains(where: { first < $0.first + $0.count && $0.first <= last }) else {
                table.skipped += 1
                continue
            }
            table.partitions.append(GPTPartition(number: (done + o) / entrySize + 1, type: type, first: first,
                                                 count: last - first + 1))
        }
        done += n
    }
    return crc == h.le32(88) ? table : nil
}

/// One partition as a device: "vda2" is partition 2 of vda.
final class PartitionDevice: BlockDevice {
    let disk: BlockDevice
    let partition: GPTPartition

    init(_ disk: BlockDevice, _ partition: GPTPartition) {
        self.disk = disk
        self.partition = partition
        super.init(name: "\(disk.name)\(partition.number)", sectorCount: partition.count, readOnly: disk.readOnly)
    }

    override func readSectors(_ lba: UInt64, count: Int, into buf: UnsafeMutableRawBufferPointer) throws(BlockError) {
        try disk.read(partition.first + lba, count: count, into: buf)
    }

    override func writeSectors(_ lba: UInt64, count: Int, from buf: UnsafeRawBufferPointer) throws(BlockError) {
        try disk.write(partition.first + lba, from: buf)
    }

    override func flush() throws(BlockError) { try disk.flush() }
}

/// Add the partitions of every disk to blockDevices (each after its disk),
/// saying what was found.
func gptScan() {
    var all: [BlockDevice] = []
    for disk in blockDevices {
        all.append(disk)
        let found: GPTTable?
        do throws(BlockError) { found = try gptRead(disk) } catch {
            print("\(disk.name): partitions: \(error.message)")
            continue
        }
        guard let found else { continue }
        for p in found.partitions { all.append(PartitionDevice(disk, p)) }
        print("\(disk.name): GPT, \(found.partitions.count) partitions"
            + (found.skipped > 0 ? ", \(found.skipped) bad entries skipped" : "")
            + (found.usedBackup ? " (primary table damaged: read from the backup)" : ""))
    }
    let flags = Machine.irqSave()
    blockDevices = all
    Machine.irqRestore(flags)
}

/// What to mount at boot, in order: an EFI System Partition at /boot, and at
/// /disk the first basic data partition or, on an unpartitioned vda, vda
/// itself.
func diskMounts(_ devices: [BlockDevice]) -> [(dev: BlockDevice, dir: String)] {
    var boot: BlockDevice? = nil, data: BlockDevice? = nil
    for d in devices {
        if let p = d as? PartitionDevice {
            if p.partition.type == GPTGUID.efiSystem && boot == nil { boot = p }
            if p.partition.type == GPTGUID.basicData && data == nil { data = p }
        } else if d.name == "vda" && data == nil && !isPartitioned(d, devices) {
            data = d
        }
    }
    var out: [(dev: BlockDevice, dir: String)] = []
    if let boot { out.append((boot, "/boot")) }
    if let data { out.append((data, "/disk")) }
    return out
}

func isPartitioned(_ dev: BlockDevice, _ devices: [BlockDevice] = blockDevices) -> Bool {
    devices.contains(where: { ($0 as? PartitionDevice)?.disk === dev })
}

// MARK: Selftests

/// A GPT disk in memory: `parts` as (type, first, last), entries of `size`
/// bytes, primary and backup.
func gptTestDisk(_ parts: [(GPTGUID, UInt64, UInt64)], count: Int = 128, size: Int = 128, sectors: UInt64 = 200_000) -> RamDisk {
    let d = RamDisk(name: "ram7", sectors: sectors)
    var entries = [UInt8](repeating: 0, count: count * size)
    for (i, p) in parts.enumerated() {
        let o = i * size
        for (k, v) in [p.0.low, p.0.high, 0x1234 + UInt64(i), 7, p.1, p.2].enumerated() {
            entries.put32(o + 8 * k, UInt32(truncatingIfNeeded: v))
            entries.put32(o + 8 * k + 4, UInt32(truncatingIfNeeded: v >> 32))
        }
    }
    let crc = gptCRC32(entries[...])
    while entries.count % sectorSize != 0 { entries.append(0) }
    let n = UInt64(entries.count / sectorSize)
    var mbr = [UInt8](repeating: 0, count: sectorSize)
    mbr[450] = 0xEE
    mbr[510] = 0x55
    mbr[511] = 0xAA
    _ = try? d.write(0, mbr)
    for (at, table, other) in [(1, 2, sectors - 1), (sectors - 1, sectors - 1 - n, 1)] {
        _ = try? d.write(table, entries)
        gptTestHeader(d, at: at, other: other, table: table, first: 2 + n, last: sectors - 2 - n, count: count, size: size, crc: crc)
    }
    return d
}

func gptTestHeader(_ d: RamDisk, at: UInt64, other: UInt64, table: UInt64, first: UInt64, last: UInt64, count: Int,
                   size: Int, crc: UInt32) {
    var h = [UInt8](repeating: 0, count: sectorSize)
    h.put(0, Array("EFI PART".utf8))
    h.put32(8, 0x0001_0000)
    h.put32(12, 92)
    for (o, v) in [(24, at), (32, other), (40, first), (48, last), (72, table)] {
        h.put32(o, UInt32(truncatingIfNeeded: v))
        h.put32(o + 4, UInt32(truncatingIfNeeded: v >> 32))
    }
    h.put32(80, UInt32(truncatingIfNeeded: count))
    h.put32(84, UInt32(truncatingIfNeeded: size))
    h.put32(88, crc)
    h.put32(16, gptCRC32(h[0..<92]))
    _ = try? d.write(at, h)
}

func gptPoke(_ d: RamDisk, _ lba: UInt64, _ offset: Int) {
    guard var s = try? d.read(lba, count: 1) else { return }
    s[offset] ^= 0x40
    _ = try? d.write(lba, s)
}

func gptTry(_ d: BlockDevice) -> GPTTable? {
    do throws(BlockError) { return try gptRead(d) } catch { return nil }
}

func gptTests(_ t: inout SelfTest) {
    let base = HeapUsage()
    gptTableTests(&t)
    t.check("gpt: disks and tables freed (live blocks)", HeapUsage() == base)
}

@inline(never)
func gptTableTests(_ t: inout SelfTest) {
    t.check("gpt: CRC-32 check value", gptCRC32(Array("123456789".utf8)[...]) == 0xCBF4_3926)
    let other = GPTGUID(low: 1, high: 2)
    let parts = [(other, UInt64(100), UInt64(199)), (GPTGUID.basicData, UInt64(2048), UInt64(150_000)),
                 (GPTGUID.efiSystem, UInt64(160_000), UInt64(170_000))]
    let d = gptTestDisk(parts)
    let good = gptTry(d)
    t.check("gpt: partitions read from the primary", good.map { g in
        g.partitions.count == 3 && !g.usedBackup && g.skipped == 0
            && g.partitions[1] == GPTPartition(number: 2, type: .basicData, first: 2048, count: 147_953)
    } == true)
    // Entry arrays of other shapes (Limine's installer shrinks the count).
    t.check("gpt: other entry counts and sizes", gptTry(gptTestDisk(parts, count: 7))?.partitions.count == 3
        && gptTry(gptTestDisk(parts, count: 20, size: 512))?.partitions.count == 3)
    // A damaged primary header, or primary entries: the backup is used.
    gptPoke(d, 1, 56)
    let fromBackup = gptTry(d)
    let e = gptTestDisk(parts)
    gptPoke(e, 2, 32)
    t.check("gpt: a damaged primary falls back to the backup",
            fromBackup?.usedBackup == true && fromBackup?.partitions == good?.partitions && gptTry(e)?.usedBackup == true)
    gptPoke(d, d.sectorCount - 1, 8)
    gptPoke(e, e.sectorCount - 1 - 32, 3)
    t.check("gpt: both copies damaged is no table", gptTry(d) == nil && gptTry(e) == nil)
    let noMBR = gptTestDisk(parts)
    gptPoke(noMBR, 0, 450)
    t.check("gpt: no protective MBR is no GPT disk", gptTry(noMBR) == nil
        && gptTry(RamDisk(sectors: 20)) == nil && gptTry(RamDisk(sectors: 100)) == nil)
    // Entries with correct CRCs that make no sense are skipped.
    let wild = gptTry(gptTestDisk([(other, 100, 199), (other, 150, 300), (other, 0, 50), (other, 500, 400),
                                         (other, 199_000, .max), (other, .max, .max), (other, 200, 200)]))
    t.check("gpt: overlapping and out-of-range entries are skipped",
            wild?.partitions.map { $0.first } == [100, 200] && wild?.skipped == 5)
    // Headers with correct CRCs and hostile fields.
    func hostile(table: UInt64 = 2, first: UInt64 = 40, last: UInt64 = 199_000, count: Int = 128, size: Int = 128) -> Bool {
        let h = gptTestDisk(parts)
        gptPoke(h, h.sectorCount - 1, 0)
        gptTestHeader(h, at: 1, other: 0, table: table, first: first, last: last, count: count, size: size, crc: 0)
        return gptTry(h) == nil
    }
    t.check("gpt: hostile header fields are refused", hostile(table: .max) && hostile(table: 199_999) && hostile(table: 100)
        && hostile(first: 0) && hostile(first: 5000, last: 400) && hostile(last: .max) && hostile(count: 0)
        && hostile(count: 0xFFFF_FFFF) && hostile(size: 0) && hostile(size: 129) && hostile(size: 1 << 31))
    // The devices, and which is mounted where.
    guard let g = good else { return }
    let disk = gptTestDisk(parts)
    let devices: [BlockDevice] = [disk] + g.partitions.map { PartitionDevice(disk, $0) }
    let p = devices[2]
    let edge = [UInt8](repeating: 9, count: sectorSize)
    t.check("gpt: a partition is a device inside its bounds", p.name == "ram72" && p.sectorCount == 147_953
        && (try? p.write(p.sectorCount - 1, edge)) != nil && (try? disk.read(150_000, count: 1)) == edge
        && (try? p.read(p.sectorCount, count: 1)) == nil && (try? p.write(p.sectorCount - 1, edge + edge)) == nil)
    let mounts = diskMounts(devices)
    let plain = RamDisk(name: "vda", sectors: 100)
    let whole = diskMounts([plain, RamDisk(name: "vdb", sectors: 100)])
    t.check("gpt: /boot and /disk found by type; a plain vda is /disk", mounts.count == 2
        && mounts[0].dev === devices[3] && mounts[0].dir == "/boot" && mounts[1].dev === p && mounts[1].dir == "/disk"
        && whole.count == 1 && whole[0].dev === plain && whole[0].dir == "/disk" && diskMounts([]).isEmpty)
}
