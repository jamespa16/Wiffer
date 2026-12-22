// SH11: a bounded cache of a block device, between the FAT32 volume and its
// disk (or partition).
//
// - Lines of 64 KiB (128 sectors, one virtio request), aligned on the device,
//   in frames of their own, least recently used first out. A miss reads the
//   whole line, which is also the read-ahead: small files lie next to each
//   other, big ones are read in order.
// - Write-through: `write` goes to the device first, then into the lines
//   that hold those sectors. So a line is never dirty, eviction never writes,
//   and what reaches the disk, and in which order, is exactly what the FAT
//   code asks for (its crash safety depends on that order). A write that
//   fails drops the lines it touched: the device may hold any part of it.
// - Bound: all caches together take 1/16 of memory, at most 256 MiB; past
//   that (or when only memoryReserveFrames are left) a cache reuses its own
//   oldest line. Each cache may always have `minLines`, memory permitting;
//   with no line at all, reads go straight to the device.
// - Transfers of 1 MiB or more read straight into the caller's buffer, so
//   loading one big file doesn't push everything else out.
//
// CPU 0, under diskOperationLock, like the device: a transfer may sleep, and
// the lock keeps every other task out of the cache meanwhile. Locks are taken
// in this order: diskOperationLock, then (for frames) pmmLock.

final class BlockCache {
    static let lineFrames = 16
    static let lineBytes = lineFrames * frameSize
    static let lineSectors = lineBytes / sectorSize
    static let minLines = 16
    /// Requests of at least this many bytes bypass the cache on a miss.
    static let directBytes = 1 << 20
    /// Lines held by every cache, and how many that may be.
    private(set) static var totalLines = 0
    static var maxTotalLines: Int { max(min(pmm.totalFrames / 16, (256 << 20) / frameSize) / lineFrames, minLines) }

    private struct Line {
        /// Device sector / lineSectors; `empty` for a line holding nothing.
        var number: UInt64
        var phys: UInt
        /// LRU list (newer, older) and hash chain; -1 ends each.
        var newer: Int32 = -1
        var older: Int32 = -1
        var chain: Int32 = -1
    }
    private static let empty = UInt64.max

    let device: BlockDevice
    /// Selftests: a fixed limit instead of the shared one.
    private let limit: Int?
    private var lines: [Line] = []
    private var buckets: [Int32]
    private var newest: Int32 = -1
    private var oldest: Int32 = -1
    private(set) var hits: UInt64 = 0
    private(set) var misses: UInt64 = 0

    init(_ device: BlockDevice, limit: Int? = nil) {
        self.device = device
        self.limit = limit
        let deviceLines = Int(min(device.sectorCount / UInt64(BlockCache.lineSectors) + 1, 1 << 16))
        var n = 16
        while n < min(deviceLines, limit ?? BlockCache.maxTotalLines) { n *= 2 }
        buckets = [Int32](repeating: -1, count: n)
    }

    deinit { drop() }

    var lineCount: Int { lines.count }

    /// Forget everything and give the frames back.
    func drop() {
        for l in lines { pmm.free(l.phys, count: BlockCache.lineFrames) }
        BlockCache.totalLines -= lines.count
        lines = []
        newest = -1
        oldest = -1
        for i in 0..<buckets.count { buckets[i] = -1 }
    }

    // MARK: Transfers

    /// `count` sectors from `lba`, as count * 512 bytes.
    func read(_ lba: UInt64, count: Int) throws(BlockError) -> [UInt8] {
        guard count > 0, lba < device.sectorCount, UInt64(count) <= device.sectorCount - lba else { throw .outOfRange }
        var out = [UInt8](repeating: 0, count: count * sectorSize)
        var failure: BlockError? = nil
        out.withUnsafeMutableBytes { buf in
            do throws(BlockError) { try readBytes(lba * UInt64(sectorSize), into: buf) } catch { failure = error }
        }
        if let failure { throw failure }
        return out
    }

    /// Fill `buf` from byte `offset` of the device (any alignment).
    func readBytes(_ offset: UInt64, into buf: UnsafeMutableRawBufferPointer) throws(BlockError) {
        guard buf.count > 0 else { return }
        guard offset < device.byteCount, UInt64(buf.count) <= device.byteCount - offset else { throw .outOfRange }
        let lineBytes = UInt64(BlockCache.lineBytes)
        var done = 0
        while done < buf.count {
            let at = offset + UInt64(done)
            let number = at / lineBytes, within = Int(at % lineBytes)
            var n = min(buf.count - done, BlockCache.lineBytes - within)
            var i = find(number)
            if i < 0 {
                misses += 1
                if buf.count - done >= BlockCache.directBytes && at % UInt64(sectorSize) == 0 {
                    // Up to the next line that is here, in whole sectors.
                    while done + n < buf.count && find((at + UInt64(n)) / lineBytes) < 0 {
                        n += min(buf.count - done - n, BlockCache.lineBytes)
                    }
                    n &= ~(sectorSize - 1)
                    try device.read(at / UInt64(sectorSize), count: n / sectorSize,
                                    into: UnsafeMutableRawBufferPointer(rebasing: buf[done..<(done + n)]))
                    done += n
                    continue
                }
                i = try fill(number)
            } else {
                hits += 1
                touch(i)
            }
            if i >= 0 {
                (buf.baseAddress! + done).copyMemory(from: pmm.identity(lines[Int(i)].phys) + within, byteCount: n)
            } else {
                // No memory for even one line: just the sectors asked for.
                let first = at / UInt64(sectorSize), skip = Int(at % UInt64(sectorSize))
                let bytes = try device.read(first, count: (skip + n + sectorSize - 1) / sectorSize)
                bytes.withUnsafeBytes { (buf.baseAddress! + done).copyMemory(from: $0.baseAddress! + skip, byteCount: n) }
            }
            done += n
        }
    }

    /// Write whole sectors through to the device.
    func write(_ lba: UInt64, _ bytes: UnsafeRawBufferPointer) throws(BlockError) {
        do throws(BlockError) {
            try device.write(lba, from: bytes)
        } catch {
            if bytes.count > 0 && error != .outOfRange {
                let first = lba / UInt64(BlockCache.lineSectors)
                let last = (lba + UInt64(bytes.count / sectorSize) - 1) / UInt64(BlockCache.lineSectors)
                for number in first...last { let i = find(number); if i >= 0 { forget(i) } }
            }
            throw error
        }
        var done = 0
        let offset = lba * UInt64(sectorSize), lineBytes = UInt64(BlockCache.lineBytes)
        while done < bytes.count {
            let at = offset + UInt64(done)
            let number = at / lineBytes, within = Int(at % lineBytes)
            let n = min(bytes.count - done, BlockCache.lineBytes - within)
            var i = find(number)
            // A whole new line is worth keeping: what's written is often read next.
            if i < 0 && n == BlockCache.lineBytes && bytes.count < BlockCache.directBytes { i = take(number) }
            if i >= 0 {
                (pmm.identity(lines[Int(i)].phys) + within).copyMemory(from: bytes.baseAddress! + done, byteCount: n)
                touch(i)
            }
            done += n
        }
    }

    // MARK: Lines

    private func bucket(_ number: UInt64) -> Int { Int(truncatingIfNeeded: number) & (buckets.count - 1) }

    private func find(_ number: UInt64) -> Int32 {
        var i = buckets[bucket(number)]
        while i >= 0 && lines[Int(i)].number != number { i = lines[Int(i)].chain }
        return i
    }

    /// A line for `number`, read from the device; -1 if there is no memory.
    private func fill(_ number: UInt64) throws(BlockError) -> Int32 {
        let i = take(number)
        guard i >= 0 else { return -1 }
        let first = number * UInt64(BlockCache.lineSectors)
        let count = Int(min(UInt64(BlockCache.lineSectors), device.sectorCount - first))
        do throws(BlockError) {
            try device.read(first, count: count, into: UnsafeMutableRawBufferPointer(
                start: pmm.identity(lines[Int(i)].phys), count: count * sectorSize))
        } catch {
            forget(i)
            throw error
        }
        return i
    }

    /// A line now called `number` (its bytes are the caller's to fill): a new
    /// one while the bound allows, else the oldest. -1 without either.
    private func take(_ number: UInt64) -> Int32 {
        var i: Int32 = -1
        let may = limit.map { lines.count < $0 }
            ?? (BlockCache.totalLines < BlockCache.maxTotalLines || lines.count < BlockCache.minLines)
        if may, let phys = pmm.allocate(count: BlockCache.lineFrames, keeping: memoryReserveFrames) {
            i = Int32(lines.count)
            lines.append(Line(number: BlockCache.empty, phys: phys))
            BlockCache.totalLines += 1
        } else {
            i = oldest
            guard i >= 0 else { return -1 }
            unhash(i)
            unlink(i)
        }
        let b = bucket(number)
        lines[Int(i)].number = number
        lines[Int(i)].chain = buckets[b]
        buckets[b] = i
        linkNewest(i)
        return i
    }

    /// Empty line `i` and make it the next to be reused.
    private func forget(_ i: Int32) {
        unhash(i)
        unlink(i)
        lines[Int(i)].number = BlockCache.empty
        lines[Int(i)].newer = oldest
        lines[Int(i)].older = -1
        if oldest >= 0 { lines[Int(oldest)].older = i } else { newest = i }
        oldest = i
    }

    private func touch(_ i: Int32) {
        if newest == i { return }
        unlink(i)
        linkNewest(i)
    }

    private func linkNewest(_ i: Int32) {
        lines[Int(i)].newer = -1
        lines[Int(i)].older = newest
        if newest >= 0 { lines[Int(newest)].newer = i } else { oldest = i }
        newest = i
    }

    private func unlink(_ i: Int32) {
        let l = lines[Int(i)]
        if l.newer >= 0 { lines[Int(l.newer)].older = l.older } else { newest = l.older }
        if l.older >= 0 { lines[Int(l.older)].newer = l.newer } else { oldest = l.newer }
    }

    private func unhash(_ i: Int32) {
        let l = lines[Int(i)]
        guard l.number != BlockCache.empty else { return }
        let b = bucket(l.number)
        if buckets[b] == i { buckets[b] = l.chain; return }
        var at = buckets[b]
        while at >= 0 {
            if lines[Int(at)].chain == i { lines[Int(at)].chain = l.chain; return }
            at = lines[Int(at)].chain
        }
    }
}

func blockCacheTests(_ t: inout SelfTest) {
    let base = HeapUsage(), frames = pmm.freeFrames, chunks = heap.chunkFrames, held = BlockCache.totalLines
    do {
        let span = BlockCache.lineSectors
        let d = RamDisk(sectors: UInt64(5 * span + 3)) // the last line is 3 sectors
        var data = [UInt8](repeating: 0, count: Int(d.byteCount))
        for i in 0..<data.count { data[i] = UInt8(truncatingIfNeeded: i &* 31 &+ (i >> 9)) }
        _ = try? d.write(0, data)
        let c = BlockCache(d, limit: 2)
        func bytes(_ offset: Int, _ n: Int) -> Bool {
            var out = [UInt8](repeating: 0, count: n)
            let ok = out.withUnsafeMutableBytes { (try? c.readBytes(UInt64(offset), into: $0)) != nil }
            return ok && out == Array(data[offset..<(offset + n)])
        }
        let r0 = d.sectorsRead
        t.check("cache: a miss reads its whole line, a hit nothing", bytes(700, 10) && bytes(BlockCache.lineBytes - 1, 1)
                && d.sectorsRead - r0 == UInt64(span) && c.lineCount == 1)
        t.check("cache: a read across lines, and the short last line", bytes(BlockCache.lineBytes - 5, 10)
                && bytes(5 * BlockCache.lineBytes + 100, 3 * 512 - 100) && (try? c.read(d.sectorCount - 1, count: 2)) == nil)
        var walk = true
        for i in 0..<40 { walk = walk && bytes((i * 7919 * 13) % (data.count - 600), 600) }
        t.check("cache: stays within its bound", walk && c.lineCount == 2)
        // Write-through: the device has it, and so does the cached line.
        _ = bytes(0, 1)
        let new = [UInt8](repeating: 0xA5, count: 2 * sectorSize)
        data.replaceSubrange(sectorSize..<(3 * sectorSize), with: new)
        let wrote = new.withUnsafeBytes { (try? c.write(1, $0)) != nil }
        let r1 = d.sectorsRead
        let cached = bytes(0, 4 * sectorSize) && d.sectorsRead == r1
        t.check("cache: writes go through and update the line", wrote && cached && (try? d.read(1, count: 2)) == new)
        // A write that fails half-way: the line is read again.
        d.failWritesAfter = 1
        let torn = [UInt8](repeating: 0x3C, count: 2 * sectorSize)
        let failed = torn.withUnsafeBytes { (try? c.write(1, $0)) == nil }
        d.failWritesAfter = nil
        data.replaceSubrange(sectorSize..<(2 * sectorSize), with: torn[0..<sectorSize])
        t.check("cache: a failed write drops its lines", failed && bytes(0, 4 * sectorSize))
    }
    t.check("cache: frames and heap given back", HeapUsage() == base && BlockCache.totalLines == held
            && frames - pmm.freeFrames == heap.chunkFrames - chunks)
}
