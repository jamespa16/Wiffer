// A small kernel: pages, a slab allocator, a scheduler with noncopyable threads, a virtio-like ring, a file system.
struct PhysicalAddress: RawRepresentable, Hashable, Comparable { let rawValue: UInt64
    init(rawValue: UInt64) { self.rawValue = rawValue }
    init(_ page: Int) { self.init(rawValue: UInt64(page) << 12) }
    var page: Int { Int(rawValue >> 12) }
    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    static func + (a: Self, n: Int) -> Self { Self(rawValue: a.rawValue &+ UInt64(bitPattern: Int64(n))) }
}
struct PageFlags: OptionSet { let rawValue: UInt64
    static let present = PageFlags(rawValue: 1 << 0), writable = PageFlags(rawValue: 1 << 1), user = PageFlags(rawValue: 1 << 2), noExecute = PageFlags(rawValue: 1 << 63)
    static let kernelData: PageFlags = [.present, .writable, .noExecute], userCode = PageFlags([.present, .user]) }
struct Entry { private var bits: UInt64 = 0
    var flags: PageFlags { get { PageFlags(rawValue: bits & 0x8000_0000_0000_0fff) } set { bits = bits & ~0x8000_0000_0000_0fff | newValue.rawValue } }
    var address: PhysicalAddress { get { .init(rawValue: bits & 0x000f_ffff_ffff_f000) } set { bits = (bits & ~0x000f_ffff_ffff_f000) | newValue.rawValue } }
    static func to(_ a: PhysicalAddress, _ f: PageFlags) -> Entry { var e = Entry(); (e.address, e.flags) = (a, f); return e } }
final class Memory {
    static nonisolated(unsafe) var shared: Memory! = nil
    private let base: UnsafeMutableRawPointer, pages: Int; private var free: [UInt64]; private(set) var used = 0
    init(pages: Int) { base = .allocate(byteCount: pages << 12, alignment: 4096); self.pages = pages; free = Array(repeating: ~0, count: (pages + 63) / 64); if pages % 64 != 0 { free[free.endIndex - 1] = 1 << UInt64(pages % 64) - 1 } }
    deinit { base.deallocate() }
    func pointer<T>(_ a: PhysicalAddress, as _: T.Type = T.self) -> UnsafeMutablePointer<T> { (base + Int(a.rawValue)).assumingMemoryBound(to: T.self) }
    func take() -> PhysicalAddress? {
        for (i, word) in free.enumerated() where word != 0 { let bit = word.trailingZeroBitCount; free[i] &= ~(1 << bit); used += 1; let a = PhysicalAddress(i * 64 + bit); (base + a.page << 12).initializeMemory(as: UInt8.self, repeating: 0, count: 4096); return a }
        return nil
    }
    func give(_ a: PhysicalAddress) { precondition(free[a.page >> 6] & 1 << (a.page & 63) == 0, "double free"); free[a.page / 64] |= 1 << UInt64(a.page % 64); used -= 1 }
}
private func << (a: UnsafeMutableRawPointer, _: Int) -> UnsafeMutableRawPointer { a }
struct Map: ~Copyable {
    let root: PhysicalAddress; private let memory: Memory
    init?(_ m: Memory) { guard let root = m.take() else { return nil }; (self.root, memory) = (root, m) }
    private func entry(_ v: UInt64, make: Bool) -> UnsafeMutablePointer<Entry>? {
        var table: UnsafeMutablePointer<Entry> = memory.pointer(root)
        for level in stride(from: 3, to: 0, by: -1) {
            let e = table + Int(v >> (12 + 9 * UInt64(level)) & 511)
            if !e.pointee.flags.contains(.present) { guard make, let page = memory.take() else { return nil }; e.pointee = .to(page, [.present, .writable, .user]) }
            table = memory.pointer(e.pointee.address)
        }
        return table.advanced(by: Int(v >> 12 & 511))
    }
    mutating func map(_ v: UInt64, to p: PhysicalAddress, _ f: PageFlags) -> Bool { guard let e = entry(v, make: true) else { return false }; e.pointee = .to(p, f.union(.present)); return true }
    func translate(_ v: UInt64) -> PhysicalAddress? { entry(v, make: false).flatMap { $0.pointee.flags.isSuperset(of: .present) ? $0.pointee.address + Int(v & 0xfff) : nil } }
    private static func release(_ a: PhysicalAddress, _ level: Int, _ m: Memory) {
        let t: UnsafeMutablePointer<Entry> = m.pointer(a)
        if level > 0 { for i in 0..<512 where t[i].flags.contains(.present) { release(t[i].address, level - 1, m) } }
        m.give(a)
    }
    deinit { Map.release(root, 3, memory) }
}
struct Lock<Value: ~Copyable>: ~Copyable {
    private let held: UnsafeMutablePointer<Bool>, value: UnsafeMutablePointer<Value>
    init(_ v: consuming Value) { held = .allocate(capacity: 1); held.initialize(to: false); value = .allocate(capacity: 1); value.initialize(to: v) }
    deinit { value.deinitialize(count: 1); value.deallocate(); held.deallocate() }
    borrowing func with<R: ~Copyable, E>(_ body: (inout Value) throws(E) -> R) throws(E) -> R { precondition(!held.pointee); held.pointee = true; defer { held.pointee = false }; return try body(&value.pointee) }
}
struct Ring<Element>: ~Copyable {
    private var slots: UnsafeMutableBufferPointer<Element>, head = 0, tail = 0
    init(_ n: Int) { slots = .allocate(capacity: n) }
    var isFull: Bool { tail &- head == slots.count }; var isEmpty: Bool { head == tail }
    mutating func push(_ e: consuming Element) -> Bool { if isFull { return false }; slots.initializeElement(at: tail % slots.count, to: e); tail &+= 1; return true }
    mutating func pop() -> Element? { guard !isEmpty else { return nil }; defer { head &+= 1 }; return slots.moveElement(from: head % slots.count) }
    deinit { for i in head..<tail { (slots.baseAddress! + i % slots.count).deinitialize(count: 1) }; slots.deallocate() }
}
enum Wake: Equatable { case ready, sleeping(until: UInt64), blocked(on: ObjectIdentifier), done(status: Int32) }
final class Task { let id: Int; var name: String, wake = Wake.ready, priority: UInt8 = 1; fileprivate var body: ((Task) -> Wake)?
    init(_ id: Int, _ name: String, _ body: @escaping (Task) -> Wake) { (self.id, self.name) = (id, name); self.body = body } }
struct Scheduler: ~Copyable {
    private var tasks: [Task] = [], next = 0; private(set) var now: UInt64 = 0, switches = 0
    @discardableResult mutating func spawn(_ name: String, priority: UInt8 = 1, _ body: @escaping (Task) -> Wake) -> Task { let t = Task(tasks.count, name, body); t.priority = priority; tasks.append(t); return t }
    private func pick() -> Task? { tasks.lazy.filter { [now] in switch $0.wake { case .ready: true; case .sleeping(let t): t <= now; default: false } }.max { ($0.priority, $1.id) < ($1.priority, $0.id) } }
    mutating func wake(_ what: some AnyObject) { for t in tasks where t.wake == .blocked(on: ObjectIdentifier(what)) { t.wake = .ready } }
    mutating func run(until end: UInt64 = .max) -> [String: Int32] {
        while now < end {
            guard let t = pick() else {
                let times = tasks.compactMap { if case .sleeping(let t) = $0.wake { t } else { nil } }
                guard let first = times.min() else { break }
                now = max(now, first); continue
            }
            now += 1; switches &+= 1
            if let body = t.body { t.wake = body(t) }
            if case .done = t.wake { t.body = nil }
        }
        return .init(uniqueKeysWithValues: tasks.compactMap { t in guard case let .done(s) = t.wake else { return nil }; return ("\(t.name).\(t.id)", s) })
    }
}
protocol Device: AnyObject { static var name: StaticString { get }; init?(slot: Int); func handle(_ r: inout Request) -> Request.Status }
struct Request { enum Status: UInt8 { case ok, failed, unsupported }; enum Kind { case read, write, flush }; var kind: Kind, sector: Int, bytes: UnsafeMutableRawBufferPointer }
final class Disk: Device { static let name: StaticString = "disk"; private var data: [UInt8]
    init?(slot: Int) { guard slot >= 0 else { return nil }; data = .init(repeating: 0, count: 512 * 64) }
    func handle(_ r: inout Request) -> Request.Status {
        let range = r.sector * 512..<r.sector * 512 + r.bytes.count
        guard data.indices.contains(range.lowerBound), range.upperBound <= data.count else { return .failed }
        switch r.kind {
        case .read: data.withUnsafeBytes { r.bytes.copyMemory(from: .init(rebasing: $0[range])) }
        case .write: data.replaceSubrange(range, with: r.bytes)
        case .flush where r.bytes.isEmpty: break
        case .flush: return .unsupported
        }
        return .ok
    } }
let drivers: [any Device.Type] = [Disk.self]
struct INode: BitwiseCopyable { var size: UInt32 = 0, first: UInt16 = 0, kind: (isDirectory: Bool, links: UInt8) = (false, 1) }
struct FileSystem: ~Copyable {
    enum Failure: Error, Equatable { case io(Request.Status), notFound(String), full, tooLong }
    private let device: any Device; private var names: [String: Int] = [:], nodes: [INode] = [], nextSector = 1
    init(on d: any Device) { device = d }
    private func transfer(_ kind: Request.Kind, _ sector: Int, _ b: inout [UInt8]) throws(Failure) {
        let status = b.withUnsafeMutableBytes { p in var r = Request(kind: kind, sector: sector, bytes: p); return device.handle(&r) }
        guard status == .ok else { throw .io(status) }
    }
    mutating func write(_ name: String, _ bytes: borrowing [UInt8]) throws(Failure) {
        guard bytes.count <= Int(UInt16.max) else { throw .tooLong }
        var padded = copy bytes + [UInt8](repeating: 0, count: (512 - bytes.count % 512) % 512)
        try transfer(.write, nextSector, &padded)
        names[name] = nodes.count; nodes.append(.init(size: numericCast(bytes.count), first: .init(nextSector)))
        nextSector += padded.count / 512
        withUnsafeMutablePointer(to: &nodes[nodes.count - 1].kind) { $0.pointee.links += 1 }
    }
    func read(_ name: String) throws(Failure) -> [UInt8] {
        guard let node = names[name].map({ nodes[$0] }) else { throw .notFound(name) }
        var out = [UInt8](repeating: 0, count: (Int(node.size) + 511) & ~511)
        try transfer(.read, .init(node.first), &out)
        out.removeSubrange(Int(node.size)...)
        return out
    }
}
func boot() -> [String] {
    let memory = Memory(pages: 200); Memory.shared = memory
    var log: [String] = [], sum = 0 as UInt32
    do { if var map = Map(memory), let page = memory.take() { _ = map.map(0xffff_8000_0000_1000, to: page, .kernelData); log.append("\(map.translate(0xffff_8000_0000_1234)?.rawValue ?? 0)"); memory.give(page) } }
    let ring = Lock(Ring<(Int, String)>(4)), key = Memory.shared!
    var s = Scheduler()
    s.spawn("producer", priority: 2) { t in guard ring.with({ $0.push((t.id, "x")) }) else { return .done(status: 1) }; return .sleeping(until: 5) }
    s.spawn("consumer") { _ in while let (id, text) = ring.with({ $0.pop() }) { sum += UInt32(id + text.count) }; return sum > 3 ? .done(status: .init(sum)) : .blocked(on: .init(key)) }
    for step in 1...3 as ClosedRange<UInt64> { let r = s.run(until: step * 10); s.wake(key); log += r.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" } }
    guard let device = drivers.lazy.compactMap({ $0.init(slot: 0) }).first else { return log }
    var files = FileSystem(on: device)
    do { try files.write("motd", Array("hello".utf8)); log.append(String(decoding: try files.read("motd"), as: UTF8.self)); _ = try files.read("nope") }
    catch .notFound(let n) { log.append("no \(n)") } catch { if case .io(let s) = error, s != .ok { log.append("\(s.rawValue)") } }
    return log + ["\(type(of: device).name)", "\(memory.used) \(s.switches) \(MemoryLayout<INode>.stride)"]
}
