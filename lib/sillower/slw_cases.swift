// Code for enums: making a case, telling cases apart, taking the payload out.

extension SlwEnum {
    /// `multi`: the bits that no payload has, by number, that hold which empty case it is.
    var emptyBits: SlwBits {
        var r = SlwBits(count: payloadSize * 8), n = 0, i = 0
        while i < payloadSize * 8 && n < 32 {
            if commonSpare.extract(i, 1) == 0 { r.set(i); n += 1 }
            i += 1
        }
        return r
    }
    /// Whether some of the tag's bits, or of those that are cleared with them, are in the payload.
    func isShared(with p: SlwLayout) -> Bool {
        strategy == .multi && SlwFunctionLowering.words(p.size).contains { commonSpare.extract($0.offset * 8, $0.type.size * 8) != 0 }
    }
    /// What has to be written to make case `i` out of storage that holds its payload.
    func written(_ i: Int) -> SlwBits {
        var r = SlwBits(count: payloadSize * 8)
        switch strategy {
        case .singleton: return r
        case .noPayload: break
        case .single:
            if payloads[i] == nil {
                if number[i] < inhabitantTags { for case let p? in payloads { r = p.inhabitantMask } } else { r = SlwBits(); r.append(min(payloadSize, 4) * 8, set: true) }
                r.pad(to: payloadSize * 8)
            }
        case .multi:
            r = commonSpare
            if payloads[i] == nil { r.formUnion(emptyBits) }
        }
        r.append(extraTagBytes * 8, set: true)
        return r
    }
    /// The bits on top of the payload that a case with one has, as in `written`.
    var tagMask: SlwBits {
        var r = strategy == .multi ? commonSpare : SlwBits(count: payloadSize * 8)
        r.append(extraTagBytes * 8, set: true)
        return r
    }
}

extension SlwFunctionLowering {
    func enumeration(_ l: SlwLayout, _ i: Int) throws(SlwError) -> SlwEnum {
        guard case .enumeration(let e) = l.shape else { throw SlwError("not a known enum") }
        guard i >= 0 && i < e.payloads.count else { throw SlwError("no such case") }
        return e
    }

    /// Case `i` with its payload, if it has one.
    func makeCase(_ l: SlwLayout, _ i: Int, _ payload: SlwValue?, _ payloadLayout: SlwLayout?) throws(SlwError) -> SlwValue {
        let e = try enumeration(l, i)
        if l.leaves == nil {
            let s = try storage(l)
            if let payload, let p = payloadLayout { try store(payload, p, s) }
            try writeCase(l, i, s)
            return .memory(s)
        }
        var from = SlwBitSource(leaves: [], values: [])
        if let payload, let p = payloadLayout { from = try source(payload, p) }
        // The bits of the tag are 0 in every payload.
        return try repack(from, to: try leaves(l), set: e.pattern(i))
    }

    /// The payload at `address` becomes case `i`; or, for a case without, all of it is written.
    func writeCase(_ l: SlwLayout, _ i: Int, _ address: Int32) throws(SlwError) {
        let e = try enumeration(l, i), mask = e.written(i), pattern = e.pattern(i)
        for w in SlwFunctionLowering.words(l.size) {
            let n = w.type.size * 8, m = mask.extract(w.offset * 8, n)
            if m == 0 { continue }
            let p = Int64(bitPattern: pattern.extract(w.offset * 8, n) & m)
            var v = f.iconst(w.type, p)
            if m != (n == 64 ? ~0 : 1 << UInt64(n) - 1) {
                let old = f.bin(.and, f.load(w.type, address, Int64(w.offset)), f.iconst(w.type, Int64(bitPattern: ~m)))
                v = p == 0 ? old : f.bin(.or, old, v)
            }
            f.store(v, address, Int64(w.offset))
        }
    }

    /// The payload of a value that is known to be case `i`.
    func payload(_ v: SlwValue, _ l: SlwLayout, _ i: Int, _ p: SlwLayout) throws(SlwError) -> SlwValue {
        let e = try enumeration(l, i)
        if p.leaves != nil {
            return try repack(try source(v, l), to: try leaves(p), clear: e.payloads[i] == nil || e.strategy != .multi ? nil : e.tagMask)
        }
        guard v.isMemory else { throw SlwError("a payload larger than its enum") }
        if e.strategy != .multi || e.pattern(i).isZero { return v }
        let s = try storage(p)
        try cg { () throws(CgError) in try f.copyMemory(s, v.at, size: p.size) }
        try clearTag(e, p, s)
        return .memory(s)
    }

    /// Makes a payload in place out of an enum at `address`.
    func clearTag(_ e: SlwEnum, _ p: SlwLayout, _ address: Int32) throws(SlwError) {
        if e.strategy != .multi { return }
        for w in SlwFunctionLowering.words(p.size) {
            let m = e.commonSpare.extract(w.offset * 8, w.type.size * 8)
            if m == 0 { continue }
            f.store(f.bin(.and, f.load(w.type, address, Int64(w.offset)), f.iconst(w.type, Int64(bitPattern: ~m))), address, Int64(w.offset))
        }
    }

    // MARK: Which case

    private func tagLeaf(_ e: SlwEnum, _ s: inout SlwBitSource) throws(SlwError) -> Int32 {
        guard e.extraTagBytes > 0, let k = s.leaves.firstIndex(where: { $0.offset == e.payloadSize }), s.leaves[k].type.size == e.extraTagBytes else {
            // Storage read as words may have the tag inside one.
            var m = SlwBits(count: e.payloadSize * 8)
            m.append(e.extraTagBytes * 8, set: true)
            return try gather(&s, m)
        }
        return try bits(&s, k)
    }

    /// 1 if the value is case `i`.
    func isCase(_ l: SlwLayout, _ i: Int, _ s: inout SlwBitSource) throws(SlwError) -> Int32 {
        let e = try enumeration(l, i)
        switch e.strategy {
        case .singleton: return f.iconst(.i1, 1)
        case .noPayload:
            let v = try tagLeaf(e, &s)
            return f.icmp(.eq, v, f.iconst(f.type(v), Int64(e.number[i])))
        case .single where e.payloads[i] == nil && e.number[i] < e.inhabitantTags:
            for case let p? in e.payloads {
                var m = p.inhabitantMask, x = p.inhabitant(e.number[i])
                m.pad(to: e.payloadSize * 8); x.pad(to: e.payloadSize * 8)
                m.append(e.extraTagBytes * 8, set: true)
                x.append(e.extraTagBytes * 8, set: false)
                return try matches(&s, m, x)
            }
        case .single where e.emptyCount == 1:
            // The payload is what the other case isn't.
            if e.payloads[i] == nil {
                let v = try tagLeaf(e, &s)
                return f.icmp(.ne, v, f.iconst(f.type(v), 0))
            }
            guard let other = e.payloads.firstIndex(where: { $0 == nil }) else { break }
            let c = try isCase(l, other, &s)
            // A comparison is turned around rather than its result.
            let d = f.values[c].def
            if d >= 0, f.insts[d].op == .icmp, let cc = CgCC(rawValue: f.insts[d].aux) { return f.icmp(cc.inverted, f.insts[d].a, f.insts[d].b) }
            return f.bin(.xor, c, f.iconst(.i1, 1))
        default: break
        }
        let n = try caseIndex(l, &s)
        return f.icmp(.eq, n, f.iconst(.i64, Int64(e.index(i))))
    }

    /// The number Builtin.getEnumTag gives a case, as an i64: cases with a payload first.
    func caseIndex(_ l: SlwLayout, _ s: inout SlwBitSource) throws(SlwError) -> Int32 {
        let e = try enumeration(l, 0)
        switch e.strategy {
        case .singleton: return f.iconst(.i64, 0)
        case .noPayload: return resize(try tagLeaf(e, &s), to: .i64)
        case .single:
            var r = f.iconst(.i64, 0)
            for case let p? in e.payloads where e.inhabitantTags > 0 {
                if let k = SlwFunctionLowering.run(p, e.inhabitantTags), let leaf = s.leaves.indices.first(where: { s.leaves[$0].offset * 8 == k.at && s.leaves[$0].type.size == k.size }) {
                    // Neighbouring numbers: one subtraction and one comparison.
                    var v = try bits(&s, leaf)
                    let t = f.type(v)
                    if k.mask != (t == .i64 ? ~0 : 1 << UInt64(t.bits) - 1) { v = f.bin(.and, v, f.iconst(t, Int64(bitPattern: k.mask))) }
                    let first = f.iconst(t, Int64(bitPattern: k.first))
                    let d = k.first == 0 && k.up ? v : k.up ? f.bin(.sub, v, first) : f.bin(.sub, first, v)
                    let c = f.icmp(.ult, d, f.iconst(t, Int64(e.inhabitantTags)))
                    r = f.select(c, f.bin(.add, resize(d, to: .i64), f.iconst(.i64, 1)), r)
                } else {
                    for n in 0 ..< e.inhabitantTags {
                        var m = p.inhabitantMask, x = p.inhabitant(n)
                        m.pad(to: l.size * 8); x.pad(to: l.size * 8)
                        r = f.select(try matches(&s, m, x), f.iconst(.i64, Int64(n + 1)), r)
                    }
                }
            }
            if e.extraTagBits > 0 {
                let tag = resize(try tagLeaf(e, &s), to: .i64)
                var low = SlwBits()
                low.append(min(e.payloadSize, 4) * 8, set: true)
                var k = e.emptyCount - e.inhabitantTags == 1 || e.payloadSize == 0 ? f.iconst(.i64, 0) : try gather(&s, low)
                if e.payloadSize < 4 { k = f.bin(.or, k, f.bin(.shl, f.bin(.sub, tag, f.iconst(.i64, 1)), f.iconst(.i64, Int64(e.payloadSize * 8)))) }
                k = f.bin(.add, k, f.iconst(.i64, Int64(1 + e.inhabitantTags)))
                r = f.select(f.icmp(.ne, tag, f.iconst(.i64, 0)), k, r)
            }
            return r
        case .multi:
            var tag = try gather(&s, e.tagBits)
            if e.extraTagBytes > 0 {
                let x = resize(try tagLeaf(e, &s), to: .i64), n = e.tagBits.ones
                tag = n == 0 ? x : f.bin(.or, tag, f.bin(.shl, x, f.iconst(.i64, Int64(n))))
            }
            if e.emptyCount == 0 { return tag }
            let first = f.iconst(.i64, Int64(e.payloadCount)), isPayload = f.icmp(.ult, tag, first)
            if e.emptyCount == 1 { return tag }
            var n = try gather(&s, e.emptyBits)
            let used = e.payloadSize * 8 - e.commonSpare.ones
            if used < 32 { n = f.bin(.or, n, f.bin(.shl, f.bin(.sub, tag, first), f.iconst(.i64, Int64(used)))) }
            return f.select(isPayload, tag, f.bin(.add, n, first))
        }
    }

    /// The first `n` extra inhabitants, if they are neighbouring numbers in one scalar.
    private static func run(_ p: SlwLayout, _ n: Int) -> (at: Int, size: Int, mask: UInt64, first: UInt64, up: Bool)? {
        let mask = p.inhabitantMask
        guard n >= 2, let low = mask.positions(1, set: true).first else { return nil }
        for size in [8, 4, 2, 1] {
            let at = low / (size * 8) * (size * 8)
            if at + size * 8 > p.size * 8 { continue }
            let m = mask.extract(at, size * 8)
            if m.nonzeroBitCount != mask.ones { continue }
            let first = p.inhabitant(0).extract(at, size * 8) & m, second = p.inhabitant(1).extract(at, size * 8) & m
            guard second &- first == 1 || first &- second == 1 else { return nil }
            let up = second &- first == 1
            // Far apart ones and the ends tell whether the rest is as regular.
            for k in Set([0, 1, n / 4, n / 2, n - 2, n - 1]) {
                let x = p.inhabitant(k).extract(at, size * 8) & m
                if x != (up ? first &+ UInt64(k) : first &- UInt64(k)) { return nil }
            }
            return (at, size, m, first, up)
        }
        return nil
    }

    /// Goes to the block of the case the value is; every case that can occur is in `targets`
    /// or goes to `other`.
    func dispatch(_ l: SlwLayout, _ s: inout SlwBitSource, _ targets: [(Int, CgBlockID)], other: CgBlockID?) throws(SlwError) {
        guard let last = other ?? targets.last?.1 else { f.trap(); return }
        let list = other == nil ? Array(targets.dropLast()) : targets
        if list.isEmpty { f.jump(last); return }
        if list.count == 1 {
            f.br(try isCase(l, list[0].0, &s), list[0].1, [], last)
            return
        }
        let e = try enumeration(l, list[0].0)
        var cases: [(Int64, CgBlockID)] = []
        for t in list { cases.append((Int64(try enumeration(l, t.0).index(t.0)), t.1)) }
        let n = e.strategy == .noPayload ? try tagLeaf(e, &s) : try caseIndex(l, &s)
        f.switch_(n, cases, default: last)
    }
}

extension SlwEnum {
    /// Builtin.getEnumTag's number of a case.
    func index(_ i: Int) -> Int { payloads[i] == nil ? payloadCount + number[i] : number[i] }
}
