// Structs of many fields, which are in memory, and the fields that go in and out of them.
//
// Optimized SIL takes such a struct apart to change one field: each of the others is taken
// out of the old one, goes along as a block argument, and is put into the new one. As
// scalars that is a load, a spill, a copy at each edge, a reload and a store per field. Here
//
// - what is taken out of a value in memory remembers its place there. The scalars are
//   loaded too: the optimizer drops them if nobody wants them;
// - a struct is made from places: neighbours that are neighbours in the source as well go in
//   one copy;
// - a block whose arguments are fields of one struct has them in that struct's slot. Whoever
//   goes there writes them to their place.
//
// A place can be read whenever the value that it belongs to can be used. The memory of an
// SSA value is written once each time it is defined, before anything else sees it. To see a
// later definition a use would have to be reached from that one without passing the value's
// own, and then that way would lead to it from the start too, without the value. The one
// moment at which this fails is an edge, which writes the arguments of the next round while
// it reads those of this one: SlwFunctionLowering.prepare takes scalars or a copy then.

struct SlwPlace {
    /// The address of a value in memory, the same number wherever that value is meant.
    var base: Int32
    var offset: Int
}

/// A field on its way into a struct.
struct SlwPiece {
    /// `there`: it is where it goes to already.
    enum Source { case place(SlwPlace), value(SlwValue), there }
    /// In the struct.
    var offset: Int
    var layout: SlwLayout
    var source: Source
    /// The value itself, wherever it is as well.
    var value: SlwValue
}

extension SlwFunctionLowering {
    /// A struct with more pieces isn't looked through.
    private static let maxPieces = 512
    /// Fewer scalars in a block's arguments are better off as scalars.
    private static let joinedLeaves = 8

    func place(of v: Value) -> SlwPlace? {
        if let p = places[v.bridged.obj] { return p }
        // A payload, for one, has the address of its enum, which can be a field.
        if let x = known(v), x.isMemory { return placeOfAddress[x.at] ?? SlwPlace(base: x.at, offset: 0) }
        return nil
    }

    /// `v` is what is at `p`.
    func bindField(_ v: Value, _ l: SlwLayout, _ p: SlwPlace) throws(SlwError) {
        if l.size > 0 { places[v.bridged.obj] = p }
        if l.leaves != nil { try bind(v, try load(l, p.base, p.offset)); return }
        let at = f.ptradd(p.base, Int64(p.offset))
        if at != p.base { placeOfAddress[at] = p }
        try bind(v, .memory(at))
    }

    // MARK: Making a struct

    /// What `v`, which goes to `offset`, is made of, in order.
    func flatten(_ v: Value, _ l: SlwLayout, _ offset: Int, _ out: inout [SlwPiece]) throws(SlwError) {
        var stack: [(Value, SlwLayout, Int)] = [(v, l, offset)], steps = 0
        while let (v, l, at) = stack.popLast() {
            if l.size == 0 { continue }
            let x = try value(of: v), own = try valueLayout(v.type)
            guard own.size == l.size, x.isMemory == (l.leaves == nil), x.isMemory || Int(x.count) == l.leaves?.count else { throw SlwError("a field of another type") }
            steps += 1
            if let p = place(of: v) { out.append(SlwPiece(offset: at, layout: l, source: .place(p), value: x)); continue }
            if steps < SlwFunctionLowering.maxPieces, let i = v as? SingleValueInstruction, i.nsilKind == .structInst || i.nsilKind == .tupleInst,
               case .record(let fields) = l.shape, fields.count == i.operands.count {
                for (k, x) in fields.enumerated().reversed() { stack.append((i.operands[k].value, x.layout, at + x.offset)) }
                continue
            }
            out.append(SlwPiece(offset: at, layout: l, source: .value(x), value: x))
        }
    }

    /// Writes the pieces, which don't overlap and are in the order of their offsets: a copy
    /// goes over the gap between two of them. None comes from what is written here.
    func write(_ pieces: [SlwPiece], to address: Int32) throws(SlwError) {
        var k = 0, last = 0
        for p in pieces { if p.offset < last { throw SlwError("fields that overlap") }; last = p.offset + p.layout.size }
        while k < pieces.count {
            let first = pieces[k]
            if case .there = first.source { k += 1; continue }
            if case .value(let x) = first.source { try store(x, first.layout, address, first.offset); k += 1; continue }
            guard case .place(let from) = first.source else { throw SlwError("a field from nowhere") }
            // What follows here and there; in between is padding in the struct, as a piece that
            // is there already ends the run.
            var end = first.offset + first.layout.size, n = 1
            while k + n < pieces.count, case .place(let p) = pieces[k + n].source, p.base == from.base,
                  p.offset - pieces[k + n].offset == from.offset - first.offset, pieces[k + n].offset >= end, pieces[k + n].offset - end < 16 {
                end = pieces[k + n].offset + pieces[k + n].layout.size
                n += 1
            }
            let size = end - first.offset
            if n == 1 && !first.value.isMemory && (size < 16 || first.value.count < 2) { try store(first.value, first.layout, address, first.offset) } else {
                let to = f.ptradd(address, Int64(first.offset)), at = f.ptradd(from.base, Int64(from.offset))
                try cg { () throws(CgError) in try f.copyMemory(to, at, size: size) }
            }
            k += n
        }
    }
    /// A copy of what is at a place.
    func temporary(_ l: SlwLayout, _ p: SlwPlace) throws(SlwError) -> Int32 {
        let s = try storage(l), at = f.ptradd(p.base, Int64(p.offset))
        try cg { () throws(CgError) in try f.copyMemory(s, at, size: l.size) }
        return s
    }

    /// The memory of a struct or tuple that doesn't fit into scalars.
    func build(_ v: SingleValueInstruction, _ l: SlwLayout) throws(SlwError) -> Int32 {
        guard case .record(let fields) = l.shape, fields.count == v.operands.count else { throw SlwError("another number of fields than the type has") }
        var pieces: [SlwPiece] = []
        for (k, x) in fields.enumerated() { try flatten(v.operands[k].value, x.layout, x.offset, &pieces) }
        guard let slot = joinedStructs[SwiftObject(v)] else {
            let s = try storage(l)
            try write(pieces, to: s)
            return s
        }
        // The arguments are there already.
        let s = f.slotaddr(slot)
        slotOfAddress[s] = slot
        for k in pieces.indices { if case .place(let p) = pieces[k].source, slotOfAddress[p.base] == slot, p.offset == pieces[k].offset { pieces[k].source = .there } }
        try write(pieces, to: s)
        return s
    }

    // MARK: Arguments that are fields

    /// The struct in memory that `b`'s arguments become fields of, if it is made in `b`: a
    /// slot for it, and the offset of each argument, -1 for those that aren't in it.
    func join(_ b: BasicBlock) throws(SlwError) -> (slot: Int32, offsets: [Int32])? {
        if b.arguments.count < 4 { return nil }
        for p in b.predecessors where p.terminator.nsilKind != .branchInst && p.terminator.nsilKind != .condBranchInst { return nil }
        guard let s = try structOf(b) else { return nil }
        var indices: [SwiftObject: Int] = [:]
        for (k, a) in b.arguments.enumerated() { indices[SwiftObject(a)] = k }
        var offsets = [Int32](repeating: -1, count: b.arguments.count), count = 0
        var stack: [(Value, SlwLayout, Int)] = [(s, try layout(s.type), 0)], steps = 0
        while let (v, l, at) = stack.popLast(), steps < SlwFunctionLowering.maxPieces {
            steps += 1
            if l.size == 0 { continue }
            if let k = indices[v.bridged.obj] {
                if offsets[k] < 0 { offsets[k] = Int32(at); count += l.leaves?.count ?? SlwLayout.maxLeaves }
                continue
            }
            guard let i = v as? SingleValueInstruction, i.nsilKind == .structInst || i.nsilKind == .tupleInst, i.parentBlock == b,
                  case .record(let fields) = l.shape, fields.count == i.operands.count else { continue }
            for (k, x) in fields.enumerated() { stack.append((i.operands[k].value, x.layout, at + x.offset)) }
        }
        if count < SlwFunctionLowering.joinedLeaves { return nil }
        let l = try layout(s.type)
        if l.size > SlwFunctionLowering.maxSlot { throw SlwError("a stack slot of \(l.size) bytes") }
        let slot = f.slot(size: l.size, align: l.align)
        joinedStructs[SwiftObject(s)] = slot
        return (slot, offsets)
    }
    /// The outermost struct in memory that an argument goes into through structs of `b`.
    private func structOf(_ b: BasicBlock) throws(SlwError) -> SingleValueInstruction? {
        for a in b.arguments {
            var v: Value = a, found: SingleValueInstruction? = nil, steps = 0
            climb: while steps < 16 {
                steps += 1
                for u in v.uses {
                    guard let i = u.instruction as? SingleValueInstruction, i.nsilKind == .structInst || i.nsilKind == .tupleInst, i.parentBlock == b else { continue }
                    if try layout(i.type).leaves == nil { found = i }
                    v = i
                    continue climb
                }
                break
            }
            if let found { return found }
        }
        return nil
    }
}
