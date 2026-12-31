// silroute check: is everything there? A second look at the SIL text that shares nothing
// with the loader or the lowering: whatever a function in the finished program refers to
// has to be in the program too, starting from its entry. A call that was lost on the way,
// or a body that was replaced by a trap, is found here even if everything links.

/// What went wrong, each cause once, with a count and the first examples.
struct SlrTally {
    var causes: [String: (count: Int, examples: [String])] = [:]
    var total = 0
    mutating func add(_ cause: String, _ example: String) {
        total += 1
        causes[cause, default: (0, [])].count += 1
        if causes[cause]!.examples.count < 5 { causes[cause]!.examples.append(example) }
    }
    func report(_ title: String, limit: Int = 60) {
        if total == 0 { return }
        print("\(title): \(total) of \(causes.count) kinds")
        let all = causes.sorted { $0.value.count != $1.value.count ? $0.value.count > $1.value.count : $0.key < $1.key }
        for (k, v) in all.prefix(limit) { print("  \(v.count)  \(k)   e.g. \(v.examples.joined(separator: "\n      "))") }
    }
}

private struct Text {
    var functions: [String: Int32] = [:]
    var names: [String] = []
    /// Of a function with a body, what it uses; nil: only declared.
    var uses: [[Int32]?] = []
    /// It can return or throw, or calls something: then its code is more than a trap.
    var does: [Bool] = []
    /// It has more than one block.
    var branches: Set<Int32> = []
    /// It writes to memory (`store`, `copy_addr`; in an outline not to its own stack).
    var stores: Set<Int32> = []
    /// `[clang f]`: a C function's name.
    var shims: Set<Int32> = []
    /// The symbol of a name in SIL (`[asmname]`).
    var symbols: [Int32: String] = [:]
    var vtables: [[Int32]] = []

    mutating func number(_ n: String) -> Int32 {
        if let k = functions[n] { return k }
        let k = Int32(names.count)
        functions[n] = k; names.append(n); uses.append(nil); does.append(false)
        return k
    }
}

/// Lines of a file, without their ends. False if it can't be read, all of it.
private func eachLine(_ path: String, _ body: (UnsafeBufferPointer<UInt8>) -> Void) -> Bool {
    guard let file = HostStream(path) else { return false }
    var buffer = [UInt8](repeating: 0, count: 1 << 20), have = 0
    while true {
        if have == buffer.count { buffer += [UInt8](repeating: 0, count: buffer.count) }
        let n = buffer.withUnsafeMutableBytes { file.read(into: UnsafeMutableRawBufferPointer(rebasing: $0[have...])) }
        have += n
        var from = 0
        buffer.withUnsafeBufferPointer { b in
            var k = have - n
            while k < have { if b[k] == 10 { body(UnsafeBufferPointer(rebasing: b[from ..< k])); from = k + 1 }; k += 1 }
            if n == 0 && from < have { body(UnsafeBufferPointer(rebasing: b[from ..< have])); from = have }
        }
        if n == 0 { return file.close() }
        buffer.withUnsafeMutableBytes { b in for k in 0 ..< have - from { b[k] = b[from + k] } }
        have -= from
    }
}

private typealias Line = UnsafeBufferPointer<UInt8>

private func has(_ l: Line, _ s: StaticString, at k: Int) -> Bool {
    let n = s.utf8CodeUnitCount
    if k + n > l.count { return false }
    for i in 0 ..< n where l[k + i] != s.utf8Start[i] { return false }
    return true
}
private func find(_ l: Line, _ s: StaticString, from: Int = 0) -> Int? {
    var k = from
    while k + s.utf8CodeUnitCount <= l.count { if l[k] == s.utf8Start[0] && has(l, s, at: k) { return k }; k += 1 }
    return nil
}
/// The name after an `@` at `k`: a word or a string.
private func name(_ l: Line, at k: Int) -> String {
    var i = k + 1, end = l.count
    if i < l.count && l[i] == 0x22 { i += 1; end = i; while end < l.count && l[end] != 0x22 { end += 1 } } else {
        end = i
        while end < l.count, l[end] != 0x20, l[end] != 0x2c, l[end] != 0x3a, l[end] != 0x29 { end += 1 }
    }
    return String(decoding: l[i ..< end], as: UTF8.self)
}

private func scan(_ path: String) -> Text? {
    var t = Text(), current: Int32 = -1, uses: [Int32] = [], does = false, inTable = false, inDebug = false
    let ok = eachLine(path) { l in
        guard let c = l.first else { return }
        if current >= 0 {
            if c == 0x7d { t.uses[Int(current)] = uses; t.does[Int(current)] = does; current = -1; return }     // }
            if has(l, "bb", at: 0) && !has(l, "bb0", at: 0) { t.branches.insert(current); return }
            // The expression of a debug_value has a body of its own, which nobody runs.
            if inDebug { inDebug = !has(l, "  }", at: 0); return }
            if has(l, "debug_value ", at: 2) { inDebug = l[l.count - 1] == 0x7b; return }
            if has(l, "  store ", at: 0) || has(l, "  copy_addr ", at: 0) { t.stores.insert(current); return }
            // The comment after the instruction says who uses it.
            guard c == 0x20, l.count > 4, l[2] == 0x25 || has(l, "return ", at: 2) || has(l, "throw", at: 2) else { return }
            if l[2] != 0x25 { does = true; return }
            guard let eq = find(l, " = ") else { return }
            if has(l, "function_ref @", at: eq + 3) {
                if find(l, " // user", from: eq) != nil { uses.append(t.number(name(l, at: eq + 16))); does = true }
            }
            return
        }
        if has(l, "sil ", at: 0), let at = find(l, "@", from: 4) {
            // An `@` inside of an attribute's string comes before the name.
            var k = at, quoted = false, i = 4
            while i < l.count { if l[i] == 0x22 { quoted.toggle() } else if l[i] == 0x40 && !quoted { k = i; break }; i += 1 }
            let f = t.number(name(l, at: k))
            func attribute(_ s: StaticString) -> String? {
                guard let a = find(l, s), a < k else { return nil }
                var from = a + s.utf8CodeUnitCount
                if from < l.count && l[from] == 0x22 { from += 1 }
                var end = from
                while end < k, l[end] != 0x22, l[end] != 0x5d { end += 1 }
                return String(decoding: l[from ..< end], as: UTF8.self)
            }
            if let s = attribute("[asmname ") { t.symbols[f] = s }
            if let s = attribute("[clang ") { t.shims.insert(f); if t.symbols[f] == nil { t.symbols[f] = s } }
            if l[l.count - 1] == 0x7b { current = f; uses = []; does = false }
        } else if has(l, "sil_vtable ", at: 0) || has(l, "sil_witness_table ", at: 0) { inTable = true; t.vtables.append([]) }
        else if inTable {
            if c == 0x7d { inTable = false; return }
            if let at = find(l, ": @") { t.vtables[t.vtables.count - 1].append(t.number(name(l, at: at + 2))) }
        }
    }
    return ok ? t : nil
}

private struct Symbols {
    /// Functions, and whether their code is more than a trap.
    var functions: [String: Bool] = [:]
    /// Defined without a type: assembly.
    var others: Set<String> = []
}

/// What an ELF file's symbol table has of functions.
private func symbols(_ elf: [UInt8]) -> Symbols? {
    func u(_ at: Int, _ n: Int) -> Int {
        guard at >= 0, at + n <= elf.count else { return 0 }
        var v: UInt64 = 0
        for k in 0 ..< n { v |= UInt64(elf[at + k]) << UInt64(8 * k) }
        return Int(truncatingIfNeeded: v & 0x7fff_ffff_ffff_ffff)
    }
    guard elf.count > 64, u(0, 4) == 0x464c_457f else { return nil }
    let sections = u(40, 8), count = u(60, 2)
    for k in 0 ..< count where u(sections + 64 * k + 4, 4) == 2 {
        let s = sections + 64 * k, at = u(s + 24, 8), n = u(s + 32, 8) / 24
        let strings = u(sections + 64 * u(s + 40, 4) + 24, 8)
        var out = Symbols()
        /// Is the instruction at this address there, and not `ud2`?
        func works(_ address: Int, _ size: Int) -> Bool {
            let segments = u(32, 8)
            for k in 0 ..< u(56, 2) where u(segments + 56 * k, 4) == 1 {
                let p = segments + 56 * k, start = u(p + 16, 8)
                if address >= start && address - start < u(p + 32, 8) { return size > 0 && u(u(p + 8, 8) + address - start, 2) != 0x0b0f }
            }
            return false
        }
        guard at + 24 * n <= elf.count else { return nil }
        for i in 0 ..< n where u(at + 24 * i + 6, 2) != 0 {
            let type = u(at + 24 * i + 4, 1) & 15
            guard type == 2 || type == 0 else { continue }
            var from = strings + u(at + 24 * i, 4), name: [UInt8] = []
            while from < elf.count && elf[from] != 0 { name.append(elf[from]); from += 1 }
            let n = String(decoding: name, as: UTF8.self)
            if type == 0 { out.others.insert(n) } else { out.functions[n] = works(u(at + 24 * i + 8, 8), u(at + 24 * i + 16, 8)) }
        }
        return out
    }
    return nil
}

func slrCheck(sil: String, elf: String, entry: String) -> Bool {
    guard let t = scan(sil) else { print("can't read \(sil)"); return false }
    guard let bytes = hostReadFile(elf), let table = symbols(bytes) else { print("no symbols in \(elf)"); return false }
    let inside = table.functions
    // Functions that were inlined everywhere: whoever uses one has what it uses instead.
    var inlined: Set<String> = []
    let object = (elf.hasSuffix(".elf") ? String(elf.dropLast(4)) : elf) + ".o"
    if let list = hostReadFile(object + ".inlined") {
        for l in list.split(separator: 10) { inlined.insert(String(decoding: l, as: UTF8.self)) }
    }
    // "caller<tab>callee": what a function referred to only in code that was proven
    // unreachable, by whoever removed that code, or passed to an inlined function that
    // doesn't use it. Anything else that is missing was lost.
    var unreached: Set<String> = [], excused = 0
    if let list = hostReadFile(object + ".unreached") {
        for l in list.split(separator: 10) { unreached.insert(String(decoding: l, as: UTF8.self)) }
    }
    var problems = SlrTally(), present = 0, references = 0, instructions = 0
    func symbol(_ k: Int32) -> String { t.symbols[k] ?? t.names[Int(k)] }
    if inside[entry] == nil { problems.add("the entry isn't there", "@" + entry) }
    if !t.names.indices.contains(where: { t.uses[$0] != nil && symbol(Int32($0)) == entry }) { problems.add("no SIL for the entry", "@" + entry) }
    // A function can be declared under one name in SIL and defined under another, for one symbol.
    var bodies: [String: Int32] = [:]
    for k in t.names.indices where t.uses[k] != nil { bodies[symbol(Int32(k))] = Int32(k) }
    // A trap is all there has to be of a function that does nothing but use functions that are
    // no more than one, and that were inlined into it. With a branch or any other use it isn't.
    // Nor if it writes to memory before. Not seen in front of a trap: a call through a pointer,
    // and in SIL of swiftc's a builtin that writes.
    func isTrap(_ k: Int32, _ seen: Set<Int32> = []) -> Bool {
        if t.stores.contains(k) { return false }
        if !t.does[Int(k)] { return true }
        guard let uses = t.uses[Int(k)], !uses.isEmpty, !t.branches.contains(k), !seen.contains(k) else { return false }
        return uses.allSatisfy { u in
            guard inlined.contains(symbol(u)), let body = bodies[symbol(u)] else { return false }
            return isTrap(body, seen.union([k]))
        }
    }
    var known: Set<String> = []
    for k in t.names.indices {
        let s = symbol(Int32(k))
        known.insert(s)
        guard let works = inside[s], let uses = t.uses[k] else { continue }
        present += 1
        if !works && !isTrap(Int32(k)) { problems.add("no more than a trap", "@" + s) }
        // Each use with whose code it was, before that was inlined here.
        var todo = uses.map { ($0, s) }, seen: Set<Int32> = []
        while let (u, of) = todo.popLast() {
            references += 1
            let target = symbol(u)
            if inside[target] != nil || table.others.contains(target) { continue }
            if t.shims.contains(u) && target.hasPrefix("wm_") { instructions += 1; continue }
            // A function of EmbeddedShims.h has no SIL: what it does is in its callers now.
            if inlined.contains(target) && t.shims.contains(u) { continue }
            if inlined.contains(target), let body = bodies[target], let more = t.uses[Int(body)] { if seen.insert(body).inserted { todo += more.map { ($0, target) } }; continue }
            // Not reached in any case, or not with what this caller passes.
            if unreached.contains(of + "\t" + target) || unreached.contains(s + "\t" + target) { excused += 1; continue }
            problems.add(bodies[target] == nil ? "an undefined function is used" : "a function is used and isn't there", "@" + target + " in @" + s)
        }
    }
    // A class or a conformance: all or nothing.
    var partial = SlrTally()
    for v in t.vtables {
        let there = v.filter { inside[symbol($0)] != nil }
        if !there.isEmpty && there.count < v.count, let first = v.first(where: { inside[symbol($0)] == nil }) { partial.add("part of a table", "@" + symbol(first)) }
    }
    let other = inside.keys.filter { !known.contains($0) }
    problems.report("silroute check: \(elf)", limit: 20)
    print("\(elf): \(present) functions of the SIL, \(references) uses of functions, \(instructions) of them instructions; \(inlined.count) functions inlined away; \(excused) uses in code that is never reached; \(other.count) functions of others, \(partial.total) tables that are there in part")
    return problems.total == 0
}
