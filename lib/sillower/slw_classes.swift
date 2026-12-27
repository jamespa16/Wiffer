// Classes: their metadata, making and freeing instances, and methods found at run time.
//
// Metadata is, from the address that objects point to:
//
//   -8   the value witness table; nothing reads it without `Any`, so it is 0
//    0   the superclass's metadata, or 0
//    8   the destroyer: the object is `self`
//   16   the destroyer of the class's own fields, or 0
//   24   the methods that some `class_method` asks for
//
// The first four are EmbeddedShims.h's. Which methods are asked for is only known when all
// code is lowered, so metadata is written last; methods that nobody calls are left out,
// and what only they use with them.

/// A method or another member, as a key.
struct SlwMember: Hashable {
    var decl: UInt, kind: UInt8, index: Int
    init(_ d: BridgedDeclRef) { decl = UInt(bitPattern: d.object); kind = d.kind.rawValue; index = d.defaultArgIndex }
}

struct SlwMetadata {
    var symbol: Int32
    var type: BridgedASTType
    var table: NsilVTable
    var superclass: Int32?
    var destroyer: Int32
    var fields: Int32?
    /// The class at the top, whose table says where methods are.
    var root: UInt
}

/// The methods of a class and all below it, or of a protocol, that need a place.
struct SlwSlots {
    var places: [SlwMember: Int] = [:]
    var members: [BridgedDeclRef] = []

    mutating func place(_ d: BridgedDeclRef) -> Int {
        let k = SlwMember(d)
        if let p = places[k] { return p }
        places[k] = members.count
        members.append(d)
        return members.count - 1
    }
}

extension SlwModule {
    static let methodOffset = 24

    private func key(_ d: ClassDecl) -> UInt { UInt(bitPattern: SwiftObject(d)) }

    private func root(_ t: BridgedASTType) throws(SlwError) -> UInt {
        var at = t, r: ClassDecl? = nil
        for _ in 0 ..< 1000 {
            guard at.type != nil, let d = at.node.decl.decl as? ClassDecl else { break }
            r = d
            at = at.getSuperClassType()
        }
        guard let r else { throw SlwError(slwName(t) + " is not a class") }
        return key(r)
    }

    /// Where the method is in the metadata of `t` and all classes derived from it.
    /// `type`: the method's, as `class_method` has it.
    func methodOffset(_ method: BridgedDeclRef, _ type: BridgedASTType, in t: BridgedASTType) throws(SlwError) -> Int64 {
        let m = try tableEntry(method, type, in: t)
        if separate {
            // The order of the sil_vtable, which all objects have: what a class inherits is first.
            guard let k = SlwModule.methods(try vtable(t)).firstIndex(where: { $0.method.isEqualTo(m) }) else { throw SlwError("a method that isn't in the sil_vtable of " + slwName(t)) }
            return Int64(SlwModule.methodOffset + 8 * k)
        }
        return Int64(SlwModule.methodOffset + 8 * methodSlots[try root(t), default: SlwSlots()].place(m))
    }

    /// What the sil_vtable of `t` calls the method. An override that needs no entry of its own
    /// is listed as the method that it overrides, but `class_method` can name the override.
    /// SIL doesn't say what overrides what, so the name must leave no choice; or, among overloads,
    /// the names of the arguments and the type of the function that the override's class has there.
    private func tableEntry(_ m: BridgedDeclRef, _ type: BridgedASTType, in t: BridgedASTType) throws(SlwError) -> BridgedDeclRef {
        let list = SlwModule.methods(try vtable(t))
        var equal = list.filter { $0.method.isEqualTo(m) }
        // SIL text doesn't have the labels that tell overloads apart.
        if equal.count > 1 {
            equal = equal.filter { $0.method.isExactly(m) }
            if equal.count != 1 { throw SlwError("a method that could be several in the sil_vtable of " + slwName(t)) }
        }
        if let e = equal.first { return e.method }
        let d = m.decl
        var same = list.filter { e in
            let o = e.method.decl
            return e.kind != .Normal && e.method.kind == m.kind && o.nsilNameIdentifier == d.nsilNameIdentifier
                && o.nsilAccessorKind.isSame(d.nsilAccessorKind)
        }
        if same.count > 1 {
            // A class below can have overridden it again.
            var owner = t, steps = 0
            while steps < 1000, owner.type != nil, let c = owner.node.decl.decl, d.nsilParent != SwiftObject(c) { owner = owner.getSuperClassType(); steps += 1 }
            guard owner.type != nil, owner.node.decl.decl is ClassDecl else { throw SlwError("a method of no class above " + slwName(t)) }
            let own = SlwModule.methods(try vtable(owner)).filter { e in
                let o = e.method.decl
                return e.kind == .Override && (o.nsilFullName.isEmpty || d.nsilFullName.isEmpty || o.nsilFullName == d.nsilFullName)
                    && e.implementation.function.loweredFunctionType.rawType.bridged.type == type.type
            }
            same = same.filter { e in own.contains { $0.method.isEqualTo(e.method) } }
        }
        guard same.count == 1 else { throw SlwError((same.isEmpty ? "a method that isn't in the sil_vtable of " : "a method that could be several in the sil_vtable of ") + slwName(t)) }
        return same[0].method
    }

    private static func methods(_ v: NsilVTable) -> [BridgedVTableEntry] { v.entries.filter { $0.method.kind != .deallocator && $0.method.kind != .ivarDestroyer } }

    func vtable(_ t: BridgedASTType) throws(SlwError) -> NsilVTable {
        if vtables == nil {
            var all: [UInt: NsilVTable] = [:]
            for v in sil.vTables {
                if let s = v.specializedType { all[UInt(bitPattern: s.ast.type)] = v } else { all[key(v.classDecl)] = v }
            }
            vtables = all
        }
        if let v = vtables?[UInt(bitPattern: t.type)] { return v }
        guard let d = t.node.decl.decl as? ClassDecl, t.node.children.isEmpty, let v = vtables?[key(d)] else { throw SlwError("no sil_vtable for " + slwName(t)) }
        return v
    }

    /// The symbol 8 bytes before the metadata of a class.
    func metadata(_ t: BridgedASTType) throws(SlwError) -> Int32 {
        let k = UInt(bitPattern: t.type)
        if let s = classMetadata[k] { return s }
        let v = try vtable(t), number = classMetadata.count
        // Another object's metadata of the class is the same one.
        var shared: String? = nil
        if separate, let e = v.entries.first(where: { $0.method.kind == .deallocator }) { shared = "slw.class." + SlwModule.symbolName(e.implementation.function) }
        let s = shared.map { module.symbol($0, .weakHidden) } ?? module.symbol(".Lslw.class.\(number)", .internal)
        classMetadata[k] = s
        var destroyer: Int32? = nil, fields: Int32? = nil
        for e in v.entries {
            if e.method.kind == .deallocator { destroyer = try symbol(e.implementation.function) }
            if e.method.kind == .ivarDestroyer { fields = try symbol(e.implementation.function) }
        }
        guard let destroyer else { throw SlwError("no deallocator in the sil_vtable of " + slwName(t)) }
        let above = t.getSuperClassType()
        // Superclasses form a short list; their number was limited by the layout.
        let superclass: Int32? = above.type == nil ? nil : try metadata(above)
        metadataList.append(SlwMetadata(symbol: s, type: t, table: v, superclass: superclass, destroyer: destroyer, fields: fields, root: try root(t)))
        return s
    }

    /// The metadata of a heap object that isn't a class instance.
    func boxMetadata(_ l: SlwLayout) throws(SlwError) -> Int32 {
        // All that matters of the contents is what destroying them does.
        let key: SlwBoxKey = l.isTrivial ? .plain(l.size, l.align) : .layout(ObjectIdentifier(l))
        if let s = boxMetadata[key] { return s }
        let n = boxMetadata.count, s = module.symbol(".Lslw.box.\(n)", .internal), d = module.symbol(".Lslw.unbox.\(n)", .internal)
        boxMetadata[key] = s; keyLayouts.append(l)
        helpers.append((d, .destroyer(l)))
        try cg { () throws(CgError) in try self.module.define(CgData(symbol: s, size: 32, relocs: [CgDataReloc(offset: 16, symbol: d)], writable: false)) }
        return s
    }

    /// Asks for the methods that some code wants by now. False: nothing new.
    func requestMethods() throws(SlwError) -> Bool {
        var isNew = false
        for (k, x) in metadataList.enumerated() {
            while methodsDone.count <= k { methodsDone.append([]) }
            if separate {
                let all = SlwModule.methods(x.table)
                if methodsDone[k].count < all.count { isNew = true; for e in all { methodsDone[k].append(try methodSymbol(e.implementation.function)) } }
                continue
            }
            guard let slots = methodSlots[x.root] else { continue }
            while methodsDone[k].count < slots.members.count {
                let m = slots.members[methodsDone[k].count]
                isNew = true
                var s: Int32 = -1
                for e in x.table.entries where e.method.isEqualTo(m) { s = try methodSymbol(e.implementation.function); break }
                methodsDone[k].append(s)
            }
        }
        return isNew
    }

    /// Of a function in a sil_vtable. One of a generic class that isn't specialized wants to be told
    /// what the class's parameters are; who calls it for a subclass doesn't know.
    private func methodSymbol(_ f: Function) throws(SlwError) -> Int32 {
        let t = f.loweredFunctionType.rawType.bridged
        if let i = t.node.function, i.hasSelf, let me = i.parameters.last, me.type.getRawType().hasTypeParameter(), let h = try hiddenArguments(t), !h.isEmpty {
            throw SlwError("a method of a generic class: " + SlwModule.symbolName(f))
        }
        return try symbol(f)
    }

    func writeMetadata() throws(SlwError) {
        for (k, x) in metadataList.enumerated() {
            let list = k < methodsDone.count ? methodsDone[k] : []
            var d = CgData(symbol: x.symbol, size: 8 + SlwModule.methodOffset + 8 * list.count, writable: false)
            if referenceWitnesses >= 0 { d.relocs.append(CgDataReloc(offset: 0, symbol: referenceWitnesses)) }
            if let s = x.superclass { d.relocs.append(CgDataReloc(offset: 8, symbol: s, addend: 8)) }
            d.relocs.append(CgDataReloc(offset: 16, symbol: x.destroyer))
            if let s = x.fields { d.relocs.append(CgDataReloc(offset: 24, symbol: s)) }
            for (n, s) in list.enumerated() where s >= 0 { d.relocs.append(CgDataReloc(offset: 8 + SlwModule.methodOffset + 8 * n, symbol: s)) }
            let data = d
            try cg { () throws(CgError) in try self.module.define(data) }
        }
    }
}

enum SlwBoxKey: Hashable {
    case plain(Int, Int)
    case layout(ObjectIdentifier)
}

extension SlwFunctionLowering {
    /// Stack objects larger than this go to the heap.
    static let maxStackObject = 1024

    func metadataAddress(_ t: BridgedASTType) throws(SlwError) -> Int32 { f.symaddr(try m.metadata(t), 8) }

    func classType(_ t: Type) throws(SlwError) -> BridgedASTType {
        var u = t.bridged.ast
        if u.node.kind == .dynamicSelf { u = u.node.children[0] }
        if u.node.kind == .archetype, u.getSuperClassType().type != nil { u = u.getSuperClassType() }
        guard u.node.decl.decl is ClassDecl else { throw SlwError(slwName(u) + " is not a class") }
        return u
    }

    /// Where the tail of an instance starts whose elements are laid out as `e`.
    func tailOffset(_ l: SlwLayout, _ e: SlwLayout) -> Int { slwAlign(l.size, e.align) }

    func allocRef(_ i: AllocRefInst) throws(SlwError) {
        let t = try classType(i.type), l = try layouts.classInstance(t)
        var align = max(l.align, 8), fixed = l.size, size: Int32 = -1
        for (k, e) in i.tailAllocatedTypes.enumerated() {
            let e = try layout(e), n = try scalar(i, k)
            align = max(align, e.align)
            // Constants are added up as long as there is nothing else.
            if size < 0, let c = constantCount(n), e.stride * c <= SlwLayouts.maxSize - fixed {
                fixed = slwAlign(fixed, e.align) + e.stride * c
                continue
            }
            let before: Int32
            if size < 0 { before = f.iconst(.i64, Int64(slwAlign(fixed, e.align))) } else {
                before = e.align <= 1 ? size : f.bin(.and, f.ptradd(size, Int64(e.align - 1)), f.iconst(.i64, Int64(-e.align)))
            }
            size = f.ptradd(before, wide(n), scale: Int64(e.stride))
        }
        if i.canAllocOnStack && size < 0 && fixed <= SlwFunctionLowering.maxStackObject {
            let a = f.slotaddr(f.slot(size: fixed, align: max(align, 16)))
            if !i.isBare {
                f.store(try metadataAddress(t), a)
                // One reference, and the bit that says not to free the memory.
                f.store(f.iconst(.i64, Int64(bitPattern: 0x8000_0000_0000_0001)), a, 8)
            }
            try define(i, a)
            return
        }
        if i.isBare { throw SlwError("a bare object that is too large for the stack") }
        if size < 0 { size = f.iconst(.i64, Int64(fixed)) }
        try define(i, try runtimeCall("swift_allocObject", [try metadataAddress(t), size, f.iconst(.i64, Int64(align - 1))], returns: [.i64]))
    }
    private func constantCount(_ n: Int32) -> Int? {
        guard let c = f.constant(n), c >= 0, c <= 1 << 30 else { return nil }
        return Int(c)
    }
    private func wide(_ n: Int32) -> Int32 { f.type(n) == .i64 ? n : f.conv(.sext, n, to: .i64) }

    /// The size and alignment mask that freeing an instance gives; as upstream, without tails.
    private func instanceSize(_ t: BridgedASTType) throws(SlwError) -> [Int32] {
        let l = try layouts.classInstance(t)
        return [f.iconst(.i64, Int64(l.size)), f.iconst(.i64, Int64(max(l.align, 8) - 1))]
    }
    /// The object that is destroyed in place has no header to put a count into.
    private func isBare(_ begin: Instruction) -> Bool {
        begin.operands.count == 2 && (begin.operands[1].value as? AllocRefInst)?.isBare == true
    }
    /// The inlined end of the last release: the count says that deinit runs.
    func beginDealloc(_ i: Instruction) throws(SlwError) {
        if !isBare(i) { _ = try runtimeCall("swift_setDeallocating", [try scalar(i, 0)]) }
        try define(i, try value(i, 0))
    }
    func deallocRef(_ i: Instruction) throws(SlwError) {
        if let b = i.operands[0].value as? BeginDeallocRefInst, isBare(b) { return }
        let t = try classType(try operand(i, 0).type)
        _ = try runtimeCall("swift_deallocClassInstance", [try scalar(i, 0)] + (try instanceSize(t)))
    }
    func deallocPartialRef(_ i: Instruction) throws(SlwError) {
        let t = try classType(try operand(i, 0).type), v = try value(i, 1)
        // A metatype that is known has no scalar.
        let metadata = v.count == 1 ? try scalar(v) : try metadataAddress(t)
        _ = try runtimeCall("swift_deallocPartialClassInstance", [try scalar(i, 0), metadata] + (try instanceSize(t)))
    }

    func refElement(_ i: RefElementAddrInst) throws(SlwError) {
        let t = try classType(i.instance.type), l = try layouts.classInstance(t)
        // `fieldIndex` counts the fields of superclasses too.
        guard case .record(let fields) = l.shape, i.fieldIndex >= 0, i.fieldIndex < fields.count else { throw SlwError("no such field") }
        try define(i, f.ptradd(try scalar(i, 0), Int64(fields[i.fieldIndex].offset)))
    }
    func refTail(_ i: Instruction) throws(SlwError) {
        guard let v = i as? SingleValueInstruction else { throw SlwError("no type") }
        let l = try layouts.classInstance(try classType(try operand(i, 0).type)), e = try layout(v.type.objectType)
        try define(i, f.ptradd(try scalar(i, 0), Int64(tailOffset(l, e))))
    }
    /// The next tail: after the elements, aligned for its own.
    func tailAddress(_ i: Instruction) throws(SlwError) {
        guard let v = i as? SingleValueInstruction else { throw SlwError("no type") }
        let from = try layout(try operand(i, 0).type.objectType), to = try layout(v.type.objectType)
        let end = f.ptradd(try address(i, 0), wide(try scalar(i, 1)), scale: Int64(from.stride))
        try define(i, to.align <= from.align ? end : f.bin(.and, f.ptradd(end, Int64(to.align - 1)), f.iconst(.i64, Int64(-to.align))))
    }

    func classMethod(_ i: ClassMethodInst) throws(SlwError) {
        let v = i.operand.value, t = v.type.bridged.ast
        let isMeta = t.node.kind == .metatype
        let c = isMeta ? t.node.children[0] : t
        guard c.getClassOrBoundClass() != nil else { throw SlwError("not a class") }
        let x = try value(of: v)
        let metadata = !isMeta ? f.load(.i64, try scalar(x)) : x.count == 1 ? try scalar(x) : try metadataAddress(c)
        try define(i, f.load(.i64, metadata, try m.methodOffset(i.member.bridged, i.type.bridged.ast, in: c.node.kind == .dynamicSelf ? c.node.children[0] : c.node.kind == .archetype ? c.getSuperClassType() : c)))
    }

    /// Whether the reference is the only one: `begin_cow_mutation` and `is_unique`. This is
    /// swift_isUniquelyReferenced_native, in place: the low half of the second word is the
    /// count (EmbeddedRuntime.swift).
    func isUnique(_ v: Int32, _ r: SlwRef, _ l: SlwLayout) throws(SlwError) -> Int32 {
        var v = v
        // The bits of a native object's address in a bridge object.
        if r == .bridge { v = f.bin(.and, v, f.iconst(.i64, 0x0FFF_FFFF_FFFF_FFF8)) }
        guard case .enumeration = l.shape else { return f.icmp(.eq, f.load(.i32, v, 8), f.iconst(.i32, 1)) }
        // Null isn't unique.
        let some = f.block(), end = f.block(), u = f.param(end, .i1)
        f.br(f.icmp(.eq, v, f.iconst(.i64, 0)), end, [f.iconst(.i1, 0)], some)
        f.start(some)
        f.jump(end, [f.icmp(.eq, f.load(.i32, v, 8), f.iconst(.i32, 1))])
        f.start(end)
        return u
    }

    func beginCOW(_ i: BeginCOWMutationInst) throws(SlwError) {
        let l = try layout(i.instance.type), v = try value(i, 0)
        guard let x = l.leaves, x.count == 1, x[0].ref != .none else { throw SlwError("not one reference") }
        let u = try isUnique(try scalar(v), x[0].ref, l)
        try bind(i.uniquenessResult, value([u]))
        try bind(i.instanceResult, v)
    }

    /// unconditional_checked_cast to a class.
    func castOrTrap(_ i: Instruction) throws(SlwError) {
        guard let c = i as? UnconditionalCheckedCastInst else { throw SlwError("no types") }
        let v = try value(i, 0), t = c.targetFormalType.bridged.getRawType(), zero = f.iconst(.i64, 0), line = f.iconst(.i32, 0)
        guard try layout(try operand(i, 0).type).plainReferences()?.count == 1, let x = scalars(v).first, t.node.decl.decl is ClassDecl else { throw SlwError("a cast to " + slwName(t)) }
        _ = try runtimeCall("swift_dynamicCastClassUnconditional", [x, try metadataAddress(t), zero, line, line], returns: [.i64])
        try define(i, x)
    }

    func checkedCast(_ i: CheckedCastBranchInst) throws(SlwError) -> Int32 {
        let from = try layout(i.source.type)
        // Of a class existential the reference comes first.
        guard let v = scalars(try value(i, 0)).first else { throw SlwError("not a reference") }
        let t = i.targetFormalType.bridged.getRawType()
        guard from.plainReferences()?.count == 1, t.node.decl.decl is ClassDecl else { throw SlwError("a cast to " + slwName(t)) }
        let to = try metadataAddress(t)
        if i.nsilExact { return f.icmp(.eq, f.load(.i64, v), to) }
        return f.icmp(.ne, try runtimeCall("swift_dynamicCastClass", [v, to], returns: [.i64]), f.iconst(.i64, 0))
    }
}
