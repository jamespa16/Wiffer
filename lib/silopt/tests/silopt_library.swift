// The standard library's functions and witness tables, for passes that ask for them: from the
// text of the whole library, one at a time. What upstream itself reads is
//   sil-opt -target x86_64-unknown-none-elf -enable-experimental-feature Embedded
//     -module-name Swift <toolchain>/usr/lib/swift/embedded/Swift.swiftmodule/x86_64-unknown-none-elf.swiftmodule
// (The corpus's Stdlib/Swift.sil is from before the diagnostic passes.)

final class StLibrary {
    private let text: [UInt8]
    private var places: [String: Range<Int>] = [:]
    /// By `Type: Protocol`.
    private var tables: [String: Range<Int>] = [:]
    private var asked: Set<String> = []
    private var loader: SldLoader? = nil
    private(set) var loaded = 0
    private(set) var errors: [String] = []

    init(_ t: [UInt8]) {
        text = t
        let start = Array("sil ".utf8), tableStart = Array("sil_witness_table ".utf8)
        var i = 0
        t.withUnsafeBufferPointer { p in
            while i < p.count {
                var end = i
                while end < p.count && p[end] != 10 { end += 1 }
                func starts(_ w: [UInt8]) -> Bool {
                    if end - i <= w.count { return false }
                    for k in 0 ..< w.count where p[i + k] != w[k] { return false }
                    return true
                }
                let isTable = starts(tableStart)
                guard isTable || starts(start) else { i = end + 1; continue }
                var a = i
                while a < end && p[a] != UInt8(ascii: "@") { a += 1 }
                var b = a + 1
                while b < end && p[b] != 32 { b += 1 }
                let from = i
                i = end + 1
                if p[end - 1] == UInt8(ascii: "{") {
                    // Up to the line that is `}`.
                    while i < p.count {
                        let isLast = p[i] == UInt8(ascii: "}")
                        while i < p.count && p[i] != 10 { i += 1 }
                        i += 1
                        if isLast { break }
                    }
                }
                if isTable { if let k = Self.key(Array(p[(from + tableStart.count) ..< end])) { tables[k] = from ..< min(i, p.count) } }
                else if a < end { places[String(decoding: p[(a + 1) ..< b], as: UTF8.self)] = from ..< min(i, p.count) }
            }
        }
    }

    /// Of `shared [serialized] <T where T : ~Copyable> UnsafePointer<T>: _Pointer module Swift {`,
    /// `UnsafePointer: _Pointer`.
    private static func key(_ s: [UInt8]) -> String? {
        guard let m = stFind(Array(" module ".utf8), in: s) else { return nil }
        var depth = 0, i = 0, word: [UInt8] = [], type: [UInt8]? = nil
        while i < m {
            let c = s[i]
            i += 1
            if c == UInt8(ascii: "<") || c == UInt8(ascii: "[") || c == UInt8(ascii: "(") { depth += 1; continue }
            if c == UInt8(ascii: ">") || c == UInt8(ascii: "]") || c == UInt8(ascii: ")") { depth -= 1; continue }
            if depth > 0 { continue }
            if c == UInt8(ascii: ":") { type = word; word = []; continue }
            if c == 32 { if type == nil { word = [] }; continue }
            word.append(c)
        }
        return type.map { String(decoding: $0 + [58, 32] + word, as: UTF8.self) }
    }

    private func table(_ c: BridgedConformance) {
        guard let l = loader, c.isConcrete(), let d = c.getType().getNominalDecl().obj else { return }
        var path = "", x: Decl? = d.getAs(Decl.self)
        while let n = x, n is NominalTypeDecl { path = String(n.nsilName) + (path.isEmpty ? "" : "." + path); x = n.nsilParent?.getAs(Decl.self) }
        let k = path + ": " + String(c.getRequirement().getAs(Decl.self).nsilName)
        guard asked.insert(k).inserted, let r = tables[k] else { return }
        let reader = StxReader(l.ctx, Array(text[r]), mode: .source)
        do {
            guard let i = try reader.next(), case .witnessTable(let t) = i else { return }
            for e in t.entries { if case .method(_, _, let f) = e, !f.isEmpty { _ = one(l.ctx.string(f), body: false) } }
            do throws(SldError) { try l.load(i) } catch { errors.append("\(k): \(error.message)") }
        }
        catch { errors.append("\(k): \(error.message)") }
    }

    /// Lets the pass manager load from here into the loader's module.
    func attach(_ m: SoptPassManager, _ l: SldLoader) {
        loader = l
        loaded = 0
        errors = []
        asked = []
        l.module.witnessTableLoader = { [unowned(unsafe) self] c in self.table(c) }
        m.functionLoader = { [unowned(unsafe) self] name, recursively in self.load(name, recursively) }
    }
    func detach() { loader?.module.witnessTableLoader = nil; loader = nil }

    private func item(_ name: String) -> StxFunction? {
        guard let r = places[name], let l = loader else { return nil }
        let reader = StxReader(l.ctx, Array(text[r]), mode: .source)
        do { if case .function(let f)? = try reader.next() { return f } } catch { errors.append("\(name): \(error.message)") }
        return nil
    }

    /// The function with its attributes; its body if it has none yet.
    private func one(_ name: String, body: Bool) -> Function? {
        guard let l = loader else { return nil }
        let known = l.module.function(named: name)
        if let f = known, f.isDefinition || (!body && !f.nsilIsOnlyMentioned) { return f }
        guard let i = item(name) else { return known }
        do throws(SldError) {
            let f: Function
            if let k = known, !k.nsilIsOnlyMentioned {
                f = k
                for a in i.attributes { if l.attributeKinds[l.ctx[a].name] == .ossa { f.nsilFlags.insert(.hasOwnership) } }
            } else { f = try l.declare(i) }
            if body && i.body != nil { try l.loadBody(i, f); loaded += 1 }
            return f
        } catch { errors.append("\(name): \(error.message)") }
        return known
    }

    private func load(_ name: String, _ recursively: Bool) -> Function? {
        guard let f = one(name, body: true) else { return nil }
        var work = [SwiftObject(f)], seen = Set(work)
        while let p = work.popLast() {
            var callees: [String] = []
            for i in p.getAs(Function.self).instructions {
                if let r = i as? FunctionRefBaseInst { callees.append(r.referencedFunction.name.string) }
            }
            for c in callees { if let g = one(c, body: recursively), recursively, seen.insert(SwiftObject(g)).inserted { work.append(SwiftObject(g)) } }
        }
        return f
    }
}
