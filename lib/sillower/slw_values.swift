// Values in a function being lowered, and moving their bits between scalars.
//
// A value is a list of scalars (SlwLayout.leaves) or, if it has too many, the address of
// a stack slot that nobody changes while the value can be used.

struct SlwValue {
    /// First of the scalars in SlwFunctionLowering.pool; the address of a value in memory.
    var at: Int32
    /// -1: in memory.
    var count: Int32

    var isMemory: Bool { count < 0 }
    static func memory(_ address: Int32) -> SlwValue { SlwValue(at: address, count: -1) }
}

/// The bits of a stored value, read as they are needed.
struct SlwBitSource {
    let leaves: [SlwLeaf]
    /// The scalars, or -1: load from `address`.
    var values: [Int32]
    var address: Int32 = -1
}

extension SlwFunctionLowering {
    // MARK: Making values

    func value(_ scalars: [Int32]) -> SlwValue {
        let at = Int32(pool.count)
        pool.append(contentsOf: scalars)
        return SlwValue(at: at, count: Int32(scalars.count))
    }
    func scalars(_ v: SlwValue) -> [Int32] { v.isMemory ? [] : Array(pool[Int(v.at) ..< Int(v.at + v.count)]) }
    func scalar(_ v: SlwValue) throws(SlwError) -> Int32 {
        guard v.count == 1 else { throw SlwError("a value of one scalar was expected") }
        return pool[Int(v.at)]
    }
    func leaves(_ l: SlwLayout) throws(SlwError) -> [SlwLeaf] {
        guard let x = l.leaves else { throw SlwError("a value of too many scalars") }
        return x
    }

    /// The address of new stack storage. Of a value in memory it is a temporary, which has
    /// nothing in it yet; `kept`: of a variable, whose address may be anywhere until its end.
    func storage(_ l: SlwLayout, kept: Bool = false) throws(SlwError) -> Int32 {
        if l.size > SlwFunctionLowering.maxSlot { throw SlwError("a stack slot of \(l.size) bytes") }
        return f.slotaddr(f.slot(size: l.size, align: l.align, temporary: !kept))
    }

    // MARK: Memory

    func load(_ l: SlwLayout, _ address: Int32, _ offset: Int = 0) throws(SlwError) -> SlwValue {
        if l.isDynamic { throw SlwError("load of a generic type") }
        guard let list = l.leaves else {
            let s = try storage(l)
            let from = f.ptradd(address, Int64(offset))
            try cg { () throws(CgError) in try f.copyMemory(s, from, size: l.size) }
            return .memory(s)
        }
        return value(list.map { f.load($0.type, address, Int64(offset + $0.offset)) })
    }
    func store(_ v: SlwValue, _ l: SlwLayout, _ address: Int32, _ offset: Int = 0) throws(SlwError) {
        if v.isMemory {
            let to = f.ptradd(address, Int64(offset))
            try cg { () throws(CgError) in try f.copyMemory(to, v.at, size: l.size) }
            return
        }
        let list = try leaves(l)
        guard list.count == Int(v.count) else { throw SlwError("store: a value of another type") }
        // Between the fields is padding, which this value's storage has to itself.
        var isSorted = true
        for k in 0 ..< max(0, list.count - 1) where list[k].offset + list[k].type.size > list[k + 1].offset { isSorted = false }
        for (k, x) in list.enumerated() {
            let next = k + 1 < list.count ? list[k + 1].offset : l.size
            f.store(pool[Int(v.at) + k], address, Int64(offset + x.offset), padding: isSorted ? next - x.offset - x.type.size : 0)
        }
    }
    /// The address of the value, in new storage if it isn't in memory.
    func inMemory(_ v: SlwValue, _ l: SlwLayout) throws(SlwError) -> Int32 {
        if v.isMemory { return v.at }
        let s = try storage(l)
        try store(v, l, s)
        return s
    }

    // MARK: Bits

    func source(_ v: SlwValue, _ l: SlwLayout) throws(SlwError) -> SlwBitSource {
        if v.isMemory { return source(at: v.at, l) }
        let list = try leaves(l)
        guard list.count == Int(v.count) else { throw SlwError("a value of another type") }
        return SlwBitSource(leaves: list, values: scalars(v))
    }
    /// Storage at an address, as words and a tail.
    func source(at address: Int32, _ l: SlwLayout) -> SlwBitSource {
        let list = SlwFunctionLowering.words(l.size)
        return SlwBitSource(leaves: list, values: [Int32](repeating: -1, count: list.count), address: address)
    }
    static func words(_ size: Int) -> [SlwLeaf] {
        var list: [SlwLeaf] = [], at = 0
        while at < size {
            let left = size - at, t: CgType = left >= 8 ? .i64 : left >= 4 ? .i32 : left >= 2 ? .i16 : .i8
            list.append(SlwLeaf(offset: at, type: t))
            at += t.size
        }
        return list
    }

    /// Scalar `k` as an integer.
    func bits(_ s: inout SlwBitSource, _ k: Int) throws(SlwError) -> Int32 {
        if s.values[k] < 0 { s.values[k] = f.load(s.leaves[k].type, s.address, Int64(s.leaves[k].offset)) }
        return try integer(s.values[k])
    }
    private func integer(_ v: Int32) throws(SlwError) -> Int32 {
        switch f.type(v) {
        case .i1: return f.conv(.zext, v, to: .i8)
        case .f32: return f.conv(.bitcast, v, to: .i32)
        case .f64: return f.conv(.bitcast, v, to: .i64)
        case .v128, .void: throw SlwError("the bits of a vector")
        default: return v
        }
    }
    func resize(_ v: Int32, to t: CgType) -> Int32 {
        let s = f.type(v)
        return s == t ? v : f.conv(s.bits > t.bits ? .trunc : .zext, v, to: t)
    }

    /// Scalars `to` out of the same bytes that `from` has. The bits in `clear` become 0,
    /// then those in `set` 1. Bytes that no scalar covers are 0.
    func repack(_ from: SlwBitSource, to: [SlwLeaf], clear: SlwBits? = nil, set: SlwBits? = nil) throws(SlwError) -> SlwValue {
        var from = from, out: [Int32] = []
        for t in to {
            let at = t.offset, n = t.type.size
            let off = n > 8 ? 0 : clear?.extract(at * 8, n * 8) ?? 0, on = n > 8 ? 0 : set?.extract(at * 8, n * 8) ?? 0
            if off == 0 && on == 0, let k = from.leaves.firstIndex(where: { $0.offset == at && $0.type == t.type }) {
                if from.values[k] < 0 { from.values[k] = f.load(t.type, from.address, Int64(at)) }
                out.append(from.values[k])
                continue
            }
            if t.type == .v128 { throw SlwError("the bits of a vector") }
            let whole = SlwEnum.integer(n)
            var r: Int32 = -1
            for (k, s) in from.leaves.enumerated() where s.offset < at + n && s.offset + s.type.size > at {
                var v = try bits(&from, k)
                let delta = s.offset - at
                if delta < 0 { v = f.bin(.lshr, v, f.iconst(f.type(v), Int64(-delta * 8))) }
                v = resize(v, to: whole)
                if delta > 0 { v = f.bin(.shl, v, f.iconst(whole, Int64(delta * 8))) }
                r = r < 0 ? v : f.bin(.or, r, v)
            }
            if r < 0 { r = f.iconst(whole, Int64(bitPattern: on)) } else {
                if off != 0 { r = f.bin(.and, r, f.iconst(whole, Int64(bitPattern: ~off))) }
                if on != 0 { r = f.bin(.or, r, f.iconst(whole, Int64(bitPattern: on))) }
            }
            switch t.type {
            case .i1: r = f.conv(.trunc, r, to: .i1)
            case .f32, .f64: r = f.conv(.bitcast, r, to: t.type)
            default: break
            }
            out.append(r)
        }
        return value(out)
    }

    /// The bits of `mask` pushed together, the lowest first, as an i64.
    func gather(_ s: inout SlwBitSource, _ mask: SlwBits) throws(SlwError) -> Int32 {
        var r: Int32 = -1, at = 0
        for k in s.leaves.indices {
            let n = s.leaves[k].type.size * 8
            if n > 64 { throw SlwError("the bits of a vector") }
            var m = mask.extract(s.leaves[k].offset * 8, n)
            while m != 0 {
                let low = m.trailingZeroBitCount, ones = (~(m >> UInt64(low))).trailingZeroBitCount
                if at + ones > 64 { throw SlwError("too many bits in an enum's tag") }
                var v = resize(try bits(&s, k), to: .i64)
                if low > 0 { v = f.bin(.lshr, v, f.iconst(.i64, Int64(low))) }
                if low + ones < n { v = f.bin(.and, v, f.iconst(.i64, Int64(bitPattern: 1 << UInt64(ones) - 1))) }
                if at > 0 { v = f.bin(.shl, v, f.iconst(.i64, Int64(at))) }
                r = r < 0 ? v : f.bin(.or, r, v)
                at += ones
                m = ones + low >= 64 ? 0 : m & ~((1 << UInt64(ones) - 1) << UInt64(low))
            }
        }
        return r < 0 ? f.iconst(.i64, 0) : r
    }

    /// Whether the bits in `mask` are those of `pattern`.
    func matches(_ s: inout SlwBitSource, _ mask: SlwBits, _ pattern: SlwBits) throws(SlwError) -> Int32 {
        var r: Int32 = -1
        for k in s.leaves.indices {
            let at = s.leaves[k].offset * 8, n = s.leaves[k].type.size * 8
            if n > 64 { throw SlwError("the bits of a vector") }
            let m = mask.extract(at, n)
            if m == 0 { continue }
            var v = try bits(&s, k)
            let t = f.type(v)
            if m != (n == 64 ? ~0 : 1 << UInt64(n) - 1) { v = f.bin(.and, v, f.iconst(t, Int64(bitPattern: m))) }
            let c = f.icmp(.eq, v, f.iconst(t, Int64(bitPattern: pattern.extract(at, n) & m)))
            r = r < 0 ? c : f.bin(.and, r, c)
        }
        return r < 0 ? f.iconst(.i1, 1) : r
    }
}
