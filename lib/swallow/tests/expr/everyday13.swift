// A linker: symbol tables, relocations, sections; a command-line tool around it.
struct Bytes: ~Copyable {
    private var base: UnsafeMutableRawPointer, capacity: Int
    private(set) var count = 0
    init(capacity: Int) { precondition(capacity > 0); base = .allocate(byteCount: capacity, alignment: 16); self.capacity = capacity }
    deinit { base.deallocate() }
    mutating func reserve(_ n: Int) {
        guard count + n > capacity else { return }
        let size = max(capacity * 2, count + n), new = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
        new.copyMemory(from: base, byteCount: count)
        base.deallocate()
        (base, capacity) = (new, size)
    }
    mutating func append<T: FixedWidthInteger>(_ value: T, _ order: Endian = .little) {
        reserve(MemoryLayout<T>.size)
        base.storeBytes(of: order == .little ? value.littleEndian : value.bigEndian, toByteOffset: count, as: T.self)
        count += MemoryLayout<T>.size
    }
    mutating func append(contentsOf s: some Collection<UInt8>) { reserve(s.count); for b in s { base.storeBytes(of: b, toByteOffset: count, as: UInt8.self); count += 1 } }
    mutating func pad(to n: Int) { while count % n != 0 { append(0 as UInt8) } }
    subscript<T: FixedWidthInteger>(at: Int, as type: T.Type = T.self) -> T {
        get { precondition(at >= 0 && at + MemoryLayout<T>.size <= count, "out of range"); return T(littleEndian: base.loadUnaligned(fromByteOffset: at, as: type)) }
        set { base.storeBytes(of: newValue.littleEndian, toByteOffset: at, as: type) }
    }
    consuming func finish() -> [UInt8] { withBytes { [UInt8]($0) } }
    borrowing func withBytes<R, E: Error>(_ body: (UnsafeRawBufferPointer) throws(E) -> R) throws(E) -> R { try body(UnsafeRawBufferPointer(start: base, count: count)) }
}
enum Endian { case little, big }
struct Handle<Tag>: Hashable { fileprivate let raw: UInt32; init(_ i: Int) { raw = numericCast(i) }; var index: Int { Int(raw) } }
struct Table<Tag, Row> {
    private var rows: [Row] = []
    typealias ID = Handle<Tag>
    @discardableResult mutating func insert(_ row: Row) -> ID { defer { rows.append(row) }; return ID(rows.count) }
    subscript(id: ID) -> Row { get { rows[id.index] } _modify { yield &rows[id.index] } }
    var ids: some RandomAccessCollection<ID> { rows.indices.lazy.map { ID($0) } }
    func first(where test: (borrowing Row) throws -> Bool) rethrows -> (id: ID, row: Row)? { for (i, r) in rows.enumerated() where try test(r) { return (ID(i), r) }; return nil }
}
enum SectionTag {}; enum SymbolTag {}
struct Flags: OptionSet { var rawValue: UInt32; static let write = Flags(rawValue: 1), run = Flags(rawValue: 4), data: Self = [.write] }
struct Section { let name: String; var flags: Flags; var address: UInt64 = 0, data: [UInt8] = [], alignment = 16; var end: UInt64 { address + UInt64(data.count) } }
struct Symbol {
    enum Binding: Comparable { case weak, global, local }
    enum Place { case undefined, absolute(UInt64), inside(Handle<SectionTag>, offset: UInt64), common(size: Int, align: Int) }
    var name: String, binding = Binding.global, place = Place.undefined
    var isDefined: Bool { if case .undefined = place { false } else { true } }
}
struct Relocation { enum Kind: UInt8 { case absolute64 = 1, relative32, high20 }; var section: Handle<SectionTag>, offset: Int, symbol: Handle<SymbolTag>, kind: Kind, addend: Int64 = 0 }
struct LinkErrors: Error { enum One { case undefined(String), duplicate(String, in: [String]), overflow(Relocation, Int64), misaligned(at: Int) }; var all: [One] }
func | (a: LinkErrors?, b: LinkErrors.One) -> LinkErrors { .init(all: (a?.all ?? []) + [b]) }
struct Linker {
    var sections = Table<SectionTag, Section>(), symbols = Table<SymbolTag, Symbol>(), relocations: [Relocation] = []
    private var byName: [String: Handle<SymbolTag>] = [:], files: [String] = [], errors: LinkErrors?
    var entry = "_start", base: UInt64 = 0x40_0000
    var log: (@autoclosure () -> String) -> Void = { _ in }
    init(entry: String? = nil) { if let entry { self.entry = entry } }
    mutating func define(_ s: Symbol, file: String) -> Handle<SymbolTag> {
        guard s.binding != .local, let old = byName[s.name] else { let id = symbols.insert(s); if s.binding != .local { byName[s.name] = id }; return id }
        switch (symbols[old], s) {
        case let (a, b) where !b.isDefined: _ = a
        case let (a, b) where !a.isDefined || a.binding < b.binding: symbols[old] = b
        case (_, let b) where b.binding == .weak: log("weak \(b.name)")
        case (let a, _): errors = errors | .duplicate(a.name, in: files.suffix(1) + [file])
        }
        return old
    }
    private func address(of id: Handle<SymbolTag>) throws(LinkErrors) -> UInt64 {
        let s = symbols[id]
        switch s.place {
        case .undefined where s.binding == .weak: return 0
        case .undefined, .common: throw .init(all: [.undefined(s.name)])
        case .absolute(let a): return a
        case .inside(let section, let offset): return sections[section].address &+ offset
        }
    }
    private mutating func layout() {
        var at = base
        for id in sections.ids.sorted(by: { sections[$0].flags.rawValue > sections[$1].flags.rawValue }) {
            let mask = UInt64(sections[id].alignment - 1)
            at = (at + mask) & ~mask
            sections[id].address = at
            at = sections[id].end
        }
        for id in symbols.ids { if case let .common(size, align) = symbols[id].place {
            let bss = sections.first { $0.name == ".bss" }?.id ?? sections.insert(Section(name: ".bss", flags: .data, address: at))
            while sections[bss].data.count % align != 0 { sections[bss].data.append(0) }
            symbols[id].place = .inside(bss, offset: .init(sections[bss].data.count))
            sections[bss].data += repeatElement(0, count: size)
        } }
    }
    private mutating func relocate(_ r: Relocation) throws(LinkErrors) {
        let target = Int64(bitPattern: try address(of: r.symbol)) &+ r.addend, here = Int64(sections[r.section].address) + Int64(r.offset)
        func patch<T: FixedWidthInteger>(_ value: T) { for i in 0..<MemoryLayout<T>.size { sections[r.section].data[r.offset + i] = UInt8(truncatingIfNeeded: value >> (8 * i)) } }
        switch r.kind {
        case .absolute64: patch(target)
        case .relative32:
            guard let x = Int32(exactly: target - here) else { throw LinkErrors(all: [.overflow(r, target - here)]) }
            patch(x)
        case .high20: guard here & 3 == 0 else { throw nil | .misaligned(at: r.offset) }; patch(UInt32(truncatingIfNeeded: target >> 12) << 12)
        }
    }
    mutating func link() throws(LinkErrors) -> [UInt8] {
        layout()
        for r in relocations { do { try relocate(r) } catch { for e in error.all { errors = errors | e } } }
        if let errors { throw errors }
        guard let start = byName[entry] else { throw LinkErrors(all: [.undefined(entry)]) }
        var out = Bytes(capacity: 4096)
        out.append(contentsOf: [0x7f, 0x45, 0x4c, 0x46]); out.append(2 as UInt8); out.pad(to: 8)
        out.append(try address(of: start))
        let places = out.count
        for _ in sections.ids { out.append(0 as UInt64); out.append(UInt32.max, .big) }
        for (i, id) in sections.ids.enumerated() {
            out.pad(to: sections[id].alignment)
            out[places + 12 * i] = UInt64(out.count)
            out[places + 12 * i + 8] = UInt32(truncatingIfNeeded: sections[id].data.count)
            out.append(contentsOf: sections[id].data)
        }
        return out.finish()
    }
}
struct Options {
    var inputs: [String] = [], output = "a.out", verbose = false, defines: [(name: String, value: UInt64)] = []
    private static let table: [(short: Character?, long: String, set: (inout Options, String?) throws(Bad) -> Bool)] = [
        ("o", "output", { o, v throws(Bad) in guard let v else { throw .missing("output") }; o.output = v; return true }),
        ("v", "verbose", { o, _ in o.verbose.toggle(); return false }),
        (nil, "define", { (o, v) throws(Bad) in
            let parts = v?.split(separator: "=") ?? []
            guard parts.count == 2, let n = UInt64(parts[1], radix: 16) else { throw .value("define", v ?? "") }
            o.defines.append((String(parts[0]), n)); return true
        }),
    ]
    enum Bad: Error { case missing(String), value(String, String), unknown(Substring) }
    init(_ arguments: some Sequence<String>) throws(Bad) {
        var rest = Array(arguments)[...]
        while let a = rest.popFirst() {
            guard a.hasPrefix("-"), a != "-" else { inputs.append(a); continue }
            let name = a.drop { $0 == "-" }, isLong = a.hasPrefix("--")
            guard let entry = Self.table.first(where: { isLong ? $0.long == name : $0.short == name.first && name.count == 1 }) else { throw .unknown(name) }
            if try entry.set(&self, rest.first) { _ = rest.popFirst() }
        }
    }
}
func main(_ arguments: [String], read: (String) throws -> [UInt8]?) -> Int32 {
    let options: Options
    do { options = try Options(arguments.dropFirst()) } catch { switch error { case .missing(let n), .value(let n, _): print(n); case .unknown(let n): print(String(n)) }; return 64 }
    var linker = Linker(), lines = [String]()
    if options.verbose { linker.log = { lines.append($0()) } }
    let text = linker.sections.insert(.init(name: ".text", flags: [.run]))
    for (i, path) in options.inputs.enumerated() {
        guard let data = try? read(path) else { print("cannot read \(path)"); return 1 }
        let offset = UInt64(linker.sections[text].data.count)
        linker.sections[text].data += data
        let s = linker.define(Symbol(name: i == 0 ? "_start" : path, binding: i % 3 == 0 ? .global : .weak, place: .inside(text, offset: offset)), file: path)
        if data.count >= 8 { linker.relocations.append(.init(section: text, offset: Int(offset), symbol: s, kind: Relocation.Kind(rawValue: data[0] % 4) ?? .absolute64)) }
    }
    options.defines.forEach { _ = linker.define(Symbol(name: $0.name, place: .absolute($0.value)), file: "command line") }
    do { let out = try linker.link(); print("\(options.output): \(out.count)"); return 0 }
    catch let e where e.all.count > 1 { print("\(e.all.count) errors") }
    catch { if case .undefined(let name)? = error.all.first { print("undefined " + name) } }
    return Int32(lines.count)
}
