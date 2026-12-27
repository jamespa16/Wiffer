// Instruction kinds, types, data structures, walkers and the SSA updater.

func ntTestKinds(_ t: Tests, _ w: NtWorld) {
    t.section("instruction kinds")
    guard let data = t.readFile("tools/swallow/sil-insts.txt") else { return }
    var names: Set<String> = []
    NsilInstKind.forEach { _, name in names.insert(String(BridgedStringRef(name))) }
    t.equal(names.count, 240, "names are unique")
    var wanted = 0
    for line in String(decoding: data, as: UTF8.self).split(separator: "\n") where !line.hasPrefix("#") {
        guard let name = line.split(separator: " ").first else { continue }
        wanted += 1
        t.check(names.contains(String(name)), "kind in the census", String(name))
    }
    t.check(wanted > 150, "the census was read")

    // One instruction of every kind, without operands: the class matches the kind, and
    // the questions that need no operands have answers.
    let f = w.function("kinds", [])
    var made = 0
    for raw in 0 ..< 240 {
        let kind = NsilInstKind(rawValue: UInt8(raw))!
        var o: [SwiftObject] = []
        for _ in 0 ..< 3 { o.append(nsilUndef(f.f, w.c.bridged)) }
        let p = w.module.makeInst(kind, NsilLocation(), operands: o, type: kind.category == .single ? w.c.bridged : BridgedType())
        // The payload that the kind can't do without.
        if nsilInst(p).isFunctionRef { nsilInst(p).setPayload(SwiftObject(f.f)); nsilInst(p).retainReferencedFunctions() }
        w.module.insert(p, in: SwiftObject(f.entry), before: nil)
        let i = BridgedInstruction(p).instruction
        let isSingle = i is SingleValueInstruction, isMulti = i is MultipleValueInstruction, isTerm = i is TermInst
        // Upstream's ThunkInst derives from Instruction, though SILNodes.def makes it a
        // single-value instruction.
        if kind == .thunkInst { t.check(!isSingle, "thunk is as upstream"); continue }
        t.check(isSingle == (kind.category == .single) && isMulti == (kind.category == .multiple) && isTerm == (kind.category == .term),
                "class of a kind", String(BridgedStringRef(kind.name)))
        // checkForwardingConformance of the verifier, for all kinds.
        t.check(i.bridged.shouldBeForwarding() == (i.nsilAsForwardingInstruction != nil), "forwarding protocol",
                String(BridgedStringRef(kind.name)))
        made += 1
    }
    t.equal(ntCount(f.entry.instructions), made + 1, "all inserted")
    t.equal(ntCount(Undef.get(type: w.c, f.context).uses), 720, "uses of undef")
}

func ntTestTypes(_ t: Tests, _ w: NtWorld) {
    t.section("types")
    let f = w.function("types", []).f
    t.check(w.int.isTrivial(in: f) && w.i64.isTrivial(in: f) && w.bool.isTrivial(in: f), "trivial")
    t.check(!w.c.isTrivial(in: f) && !w.optC.isTrivial(in: f) && !w.pair.isTrivial(in: f), "not trivial")
    t.check(w.pair.isLoadable(in: f) && w.optC.isLoadable(in: f), "loadable")
    t.check(w.pair.isStruct && w.optC.isEnum && w.c.isClass && w.empty.isTuple && w.empty.isVoid, "kinds of types")
    t.check(w.c.isReferenceCounted(in: f) && !w.pair.isReferenceCounted(in: f), "reference counted")
    let fields = w.pair.getNominalFields(in: f)
    t.check(fields?.count == 2 && fields?[0] == w.c && fields?[1] == w.int, "fields")
    t.check(fields?.getIndexOfField(withName: "b") == 1 && fields!.getNameOfField(withIndex: 0) == "a", "field names")
    let inherited = w.d.getNominalFields(in: f)
    t.check(inherited?.count == 3 && inherited?[2] == w.int.addressType, "a class's fields come after the inherited ones",
            inherited.map { x in var r = ""; for y in x { r += y.description + " " }; return r } ?? "nil")
    t.check(w.d.superClassType == w.c, "superclass")
    if let cases = w.optC.getEnumCases(in: f) {
        var s = ""
        for c in cases { s += c.name.string + (c.payload.map { $0 == w.c ? ":C " : ":? " } ?? " ") }
        t.equal(s, "none some:C ", "substituted cases")
    } else { t.check(false, "cases") }
    t.check(w.optC.getIndexOfEnumCase(withName: "some") == 1, "case index")
    t.check(w.c.addressType.isAddress && w.c.addressType.objectType == w.c && w.c.addressType != w.c, "address types")
    // Interning.
    let n = w.ast.typeCount
    t.check(BridgedType(w.ast.nominalType(w.optionalDecl, [w.c.rawType.bridged])).type == w.optC, "equal types are the same")
    t.equal(w.ast.typeCount, n, "no new type")
    t.check(w.pair.aggregateIsOrContains(w.i64, in: f) && !w.int.aggregateIsOrContains(w.c, in: f), "aggregateIsOrContains")
    t.equal(w.optC.description, "$Optional<C>", "description")
    t.equal(w.pair.addressType.description, "$*Pair", "description of an address type")

    // Declarations about which nothing is known, and the provider.
    let mystery = w.ast.makeStruct("Mystery", in: w.main)
    let m = BridgedType(w.ast.nominalType(mystery)).type
    t.check(!m.isTrivial(in: f) && m.isLoadable(in: f) && !mystery.nsilLayoutIsKnown, "unknown: loadable, not trivial")
    t.equal(m.getNominalFields(in: f)?.count ?? -1, -1, "unknown: no fields")
    var asked = 0
    w.ast.declProvider = { d in
        asked += 1
        if d.name == "Known" { _ = d.nsilSetFields([("p", w.ast.builtinType(.builtinRawPointer), false)]) }
        if d.name == "Handle" { d.nsilSetTraits([.trivial]) }
    }
    let known = BridgedType(w.ast.nominalType(w.ast.makeStruct("Known", in: w.main))).type
    let handle = BridgedType(w.ast.nominalType(w.ast.makeStruct("Handle", in: w.main))).type
    t.check(known.isTrivial(in: f) && !known.isTrivialNonPointer(in: f), "the provider's fields")
    t.check(handle.isTrivial(in: f) && handle.getNominalFields(in: f) == nil, "the provider's traits")
    let before = asked
    _ = known.isTrivial(in: f); _ = handle.getNominalFields(in: f)
    t.equal(asked, before, "the provider is asked once")
    t.check(BridgedType(w.ast.tupleType([w.i64.rawType.bridged, handle.rawType.bridged])).type.isTrivial(in: f), "tuple of trivial types")
    // An answer changes when a declaration does.
    _ = mystery.nsilSetFields([("v", w.i64.rawType.bridged, false)])
    t.check(m.isTrivial(in: f), "a later declaration counts")
    // Modules keep their own declarations: a program's type may have a stdlib type's name.
    let other = w.ast.makeStruct("Int", in: w.main)
    _ = other.nsilSetFields([("object", w.c.rawType.bridged, false)])
    let shadow = BridgedType(w.ast.nominalType(other)).type
    t.check(shadow != w.int && !shadow.isTrivial(in: f) && w.int.isTrivial(in: f), "types of the same name")
    // A generic class: the fields of the superclass get the arguments of the extends clause.
    let p0 = w.ast.genericParam(depth: 0, index: 0)
    let box = w.ast.makeClass("Box", in: w.main, w.ast.genericSignature([p0]))
    _ = box.nsilSetFields([("value", p0, false)])
    let sub = w.ast.makeClass("IntBox", in: w.main, superclass: w.ast.nominalType(box, [w.i64.rawType.bridged]))
    _ = sub.nsilSetFields([("more", w.ast.nominalType(box, [w.c.rawType.bridged]), false)])
    let ib = BridgedType(w.ast.nominalType(sub)).type.getNominalFields(in: f)
    t.check(ib?.count == 2 && ib?[0].objectType == w.i64, "inherited generic field")
    t.check(ib?[1].objectType.getNominalFields(in: f)?[0].objectType == w.c, "generic field")
    // Move-only and recursive types.
    let mo = w.ast.makeStruct("File", in: w.main)
    _ = mo.nsilSetFields([("fd", w.i64.rawType.bridged, false)])
    mo.nsilSetTraits([.moveOnly])
    let file = BridgedType(w.ast.nominalType(mo)).type
    t.check(file.isMoveOnly && !file.isTrivial(in: f) && !w.pair.isMoveOnly, "move-only")
    let rec = w.ast.makeStruct("Rec", in: w.main)
    let recType = w.ast.nominalType(rec)
    _ = rec.nsilSetFields([("a", w.ast.tupleType([recType, w.i64.rawType.bridged]), false)])
    _ = BridgedType(recType).type.isTrivial(in: f)      // must end
    var deep = w.i64.rawType.bridged
    for _ in 0 ..< 1000 { deep = w.ast.tupleType([deep, deep]) }
    t.check(BridgedType(deep).type.isTrivial(in: f) || deep.type == w.ast.errorType.type, "deep types end")
}

/// What protocols say about their associated types counts for every type that conforms.
func ntTestRequirements(_ t: Tests, _ w: NtWorld) {
    t.section("requirements")
    let ast = w.ast, me = ast.genericParam(depth: 0, index: 0)
    let equatable = ast.makeProtocol("Equatable", in: w.main), comparable = ast.makeProtocol("Comparable", in: w.main, inherits: [equatable])
    let iterator = ast.makeProtocol("Iterator", in: w.main), sequence = ast.makeProtocol("Sequence", in: w.main)
    let collection = ast.makeProtocol("Collection", in: w.main, inherits: [sequence])
    func member(_ b: BridgedASTType, _ n: String, _ p: ProtocolDecl) -> BridgedASTType { ast.dependentMember(b, ast.identifier(n), in: p) }
    var asked = 0
    ast.protocolRequirementsProvider = { p in
        asked += 1
        let e = member(me, "Element", sequence), i = member(me, "Iter", sequence), sub = member(me, "Sub", collection)
        if p === sequence { return [.conformance(i, iterator), .sameType(e, member(i, "Item", iterator))] }
        if p === collection {
            return [.conformance(member(me, "Index", collection), comparable), .conformance(sub, collection),
                    .sameType(sub, member(sub, "Sub", collection)), .sameType(member(sub, "Element", sequence), e)]
        }
        return []
    }
    let sig = ast.genericSignature([me], [.conformance(me, collection)])
    let index = member(me, "Index", collection), sub = member(me, "Sub", collection), element = member(me, "Element", sequence)
    t.check(sig.conforms(index, to: comparable) && sig.conforms(index, to: equatable), "T.Index: Comparable")
    t.check(sig.conforms(member(me, "Iter", sequence), to: iterator), "from an inherited protocol")
    t.check(!sig.conforms(element, to: equatable), "nothing about T.Element")
    t.check(sig.reduce(member(member(me, "Iter", sequence), "Item", iterator)).type == element.type, "T.Iter.Item is T.Element")
    t.check(sig.reduce(member(member(sub, "Sub", collection), "Element", sequence)).type == element.type, "T.Sub.Sub.Element is T.Element")
    t.check(sig.conforms(member(sub, "Index", collection), to: comparable), "T.Sub.Index: Comparable")
    t.check(ast.lookupConformance(sig.mapTypeIntoEnvironment(index), equatable).isValid(), "the archetype conforms")
    let before = asked
    _ = sig.conforms(index, to: comparable)
    t.equal(asked, before, "each protocol is asked once")
    // Whichever way round a requirement is written, the smaller type stands for both.
    let c = w.c.rawType.bridged
    let two = ast.genericSignature([me], [.conformance(me, collection), .sameType(index, element)])
    let flipped = ast.genericSignature([me], [.conformance(me, collection), .sameType(element, index)])
    t.check(two.reduce(index).type == element.type && flipped.reduce(index).type == element.type, "by name")
    t.check(two.conforms(element, to: comparable), "T.Element == T.Index: Comparable")
    let concrete = ast.genericSignature([me], [.conformance(me, collection), .sameType(c, element)])
    t.check(concrete.reduce(element).type == c.type && concrete.mapTypeIntoEnvironment(element).type == c.type, "a concrete type")
    ast.protocolRequirementsProvider = nil

    // A witness that no table has: the client is asked, once.
    var witnesses = 0
    ast.typeWitnessProvider = { _, n in witnesses += 1; return String(n.str()) == "Element" ? w.i64.rawType.bridged : nil }
    let list = ast.makeStruct("List", in: w.main)
    let lt = ast.nominalType(list)
    _ = ast.declareConformance(list, sequence)
    let env = ast.substitutionMap(ast.genericSignature([me], [.conformance(me, sequence)]), [lt])
    t.check(element.subst(env).type == w.i64.rawType.bridged.type && element.subst(env).type == w.i64.rawType.bridged.type, "a type witness")
    t.equal(witnesses, 1, "asked once")
    ast.typeWitnessProvider = nil
}

/// `any Holder<C>`, opened: what its item is, and conforms to, is only said by the signature.
func ntTestOpenedMembers(_ t: Tests, _ w: NtWorld) {
    t.section("members of opened types")
    let ast = w.ast, me = ast.genericParam(depth: 0, index: 0), c = w.c.rawType.bridged, int = w.int.rawType.bridged
    let holder = ast.makeProtocol("Holder", in: w.main), link = ast.makeProtocol("Link", in: w.main)
    func member(_ b: BridgedASTType, _ n: String, _ p: ProtocolDecl) -> BridgedASTType { ast.dependentMember(b, ast.identifier(n), in: p) }
    let item = member(me, "Item", holder), from = member(me, "From", link), to = member(me, "To", link), part = member(me, "Part", link)
    _ = ast.declareConformance(w.classDecl, w.protoDecl)

    // <H where H : Holder, H.Item : P>
    let inside = ast.genericSignature([me], [.conformance(me, holder), .conformance(item, w.protoDecl)])
    let known = ast.archetype(.opened, me, ast.genericSignature([me], [.conformance(me, holder), .sameType(item, c)]), id: 3)
    let subs = ast.substitutionMap(inside, [known])
    t.check(item.subst(subs).type == c.type, "its item is C")
    t.check(subs.conformances.count == 2 && subs.conformances.allSatisfy { $0.isValid() }, "both conformances are there")
    t.check(subs.conformances.last!.isConcrete() && subs.conformances.last!.getType().type == c.type, "the item's is that of C")

    // Without the equality it stays an opened type, of the same opening.
    let open = ast.genericSignature([me], [.conformance(me, holder)])
    let unknown = item.subst(ast.substitutionMap(open, [ast.archetype(.opened, me, open, id: 4)]))
    t.check(unknown.type == ast.archetype(.opened, item, open, id: 4).type, "an item that nothing is known of")
    t.check(!ast.substitutionMap(inside, [ast.archetype(.opened, me, open, id: 4)]).conformances.last!.isValid(), "and that conforms to nothing")

    // Two, which don't change places, and a third that is made of one, or the same as another.
    let both = ast.genericSignature([me], [.conformance(me, link)])
    func opened(_ r: [NsilRequirement]) -> BridgedSubstitutionMap {
        ast.substitutionMap(both, [ast.archetype(.opened, me, ast.genericSignature([me], [.conformance(me, link)] + r), id: 5)])
    }
    let one = opened([.sameType(from, c), .sameType(to, int)]), other = opened([.sameType(from, int), .sameType(to, c)])
    t.check(from.subst(one).type == c.type && to.subst(one).type == int.type, "C and Int")
    t.check(from.subst(other).type == int.type && to.subst(other).type == c.type, "Int and C")
    let pair = opened([.sameType(from, c), .sameType(part, ast.tupleType([from, to]))]), parts = part.subst(pair).node.children
    t.check(parts.count == 2 && parts[0].type == c.type && parts[1].type == to.subst(pair).type, "(From, To)")
    t.check(to.subst(pair).isExistentialArchetype() && to.subst(pair).node.b == 5, "To is still open")
    let equal = opened([.sameType(from, to)])
    t.check(from.subst(equal).type == to.subst(equal).type && to.subst(equal).isExistentialArchetype(), "From is To")
}

/// `<A> { var A } <Int>`: A belongs to the box.
func ntTestBoxes(_ t: Tests, _ w: NtWorld) {
    t.section("boxes")
    let me = w.ast.genericParam(depth: 0, index: 0), sig = w.ast.genericSignature([me])
    let int = w.int.rawType.bridged, f = w.function("boxes", []).f
    let box = w.ast.boxType(fields: [(me, true)], arguments: [int], signature: sig)
    t.check(!box.hasTypeParameter() && sig.mapTypeIntoEnvironment(box).type == box.type, "its parameter is not the function's")
    t.check(box.subst(w.ast.substitutionMap(sig, [w.c.rawType.bridged])).type == box.type, "or anybody's")
    t.check(BridgedType.getBoxFieldType(box.canonical, 0, f.bridged).type == w.int.addressType, "the field's type")
    let generic = w.ast.boxType(fields: [(me, true)], arguments: [me], signature: sig)
    t.check(generic.hasTypeParameter() && generic.subst(w.ast.substitutionMap(sig, [int])).type == box.type, "its argument can be")
}

func ntTestStructures(_ t: Tests, _ w: NtWorld) {
    t.section("data structures")
    let f = w.function("structures", [(w.i1, .Direct_Unowned)])
    let a = f.block(), b = f.block(), c = f.block()
    let i0 = f.b.createIntegerLiteral(1, type: w.i64)
    _ = f.b.createCondBranch(condition: f.args(0), trueBlock: a, falseBlock: b)
    let i1 = f.at(a).createIntegerLiteral(2, type: w.i64)
    _ = f.at(a).createBranch(to: c)
    _ = f.at(b).createBranch(to: c)
    let i2 = f.at(c).createIntegerLiteral(3, type: w.i64)
    f.ret(c)

    var s = Stack<Int>(f.context)
    for i in 0 ..< 5000 { s.push(i) }
    var sum = 0
    for x in s { sum += x }
    t.equal(sum, 12_497_500, "stack iteration")
    var ok = true
    for i in (2500 ..< 5000).reversed() { ok = ok && s.pop() == i }
    t.check(ok && s.last == 2499 && s.first == 0, "stack pop")
    var values = Stack<Value>(f.context)
    for i in f.entry.instructions { if let v = i as? SingleValueInstruction { values.push(v) } }
    values.push(f.args(0))
    t.check(values.pop()! == f.args(0) && values.pop()! == i0 && values.isEmpty, "stack of existentials")
    s.deinitialize(); values.deinitialize()
    t.check(f.native.isCleared, "slabs are given back")

    var blocks = BasicBlockSet(f.context), second = BasicBlockSet(f.context)
    t.check(blocks.insert(a) && !blocks.insert(a) && blocks.contains(a) && !blocks.contains(b), "block set")
    t.check(second.insert(b) && !second.contains(a) && !blocks.contains(b), "two block sets")
    blocks.erase(a)
    t.check(!blocks.contains(a), "erase")
    second.deinitialize(); blocks.deinitialize()
    var again = BasicBlockSet(f.context)
    t.check(!again.contains(a) && !again.contains(b), "a new set is empty")
    again.deinitialize()
    // More sets, one after the other, than there are set numbers in one node's field.
    var clean = true
    for n in 0 ..< 100_000 {
        var x = ValueSet(f.context)
        clean = clean && !x.contains(i0)
        if n % 3 == 0 { x.insert(i0) }
        x.deinitialize()
    }
    t.check(clean, "100000 sets in a row start empty")

    var work = BasicBlockWorklist(f.context)
    work.transitivelyAddBlockWithSuccessors(startingAt: f.entry)
    var n = 0
    for x in f.f.blocks where work.hasBeenPushed(x) { n += 1 }
    t.equal(n, 4, "worklist reaches all blocks")
    work.deinitialize()

    var range = InstructionRange(begin: i0, f.context)
    range.insert(i2)
    t.check(range.contains(i1) && range.contains(i0) && !range.contains(i2) && range.inclusiveRangeContains(i2), "instruction range")
    t.equal(ntCount(range.ends), 1, "range ends")
    t.equal(ntCount(range.exits), 0, "range exits")
    range.deinitialize()
    var short = InstructionRange(begin: i0, f.context)
    short.insert(i1)
    t.equal(ntCount(short.exits), 1, "exit into the other branch")
    t.check(short.contains(f.entry.terminator) && !short.contains(i2), "short range")
    short.deinitialize()

    var order = ""
    for x in f.f.postOrderBlocks(f.context) { order += x.name + " " }
    t.check(order == "bb3 bb2 bb1 bb0 " || order == "bb3 bb1 bb2 bb0 ", "post order", order)
    t.check(f.native.isCleared, "nothing is left")
    t.equal([1, 2].count, 2, "arrays")
    t.equal(f.entry.successors.description, "[bb1, bb2]", "description of a list")
}

// MARK: - Walkers

private struct NtUses: ValueDefUseWalker, AddressDefUseWalker {
    var leaves = ""
    var walkDownCache = WalkerCache<SmallProjectionPath>()
    mutating func leafUse(value: Operand, path: SmallProjectionPath) -> WalkResult { note(value, path) }
    mutating func leafUse(address: Operand, path: SmallProjectionPath) -> WalkResult { note(address, path) }
    private mutating func note(_ o: Operand, _ path: SmallProjectionPath) -> WalkResult {
        leaves += String(BridgedStringRef(o.instruction.bridged.kind.name)) + "(" + path.description + ") "
        return .continueWalk
    }
}

private struct NtDefs: ValueUseDefWalker, AddressUseDefWalker {
    var roots = ""
    var walkUpCache = WalkerCache<SmallProjectionPath>()
    mutating func rootDef(value: Value, path: SmallProjectionPath) -> WalkResult { note(value, path) }
    mutating func rootDef(address: Value, path: SmallProjectionPath) -> WalkResult { note(address, path) }
    private mutating func note(_ v: Value, _ path: SmallProjectionPath) -> WalkResult {
        roots += (v.definingInstruction.map { String(BridgedStringRef($0.bridged.kind.name)) } ?? "argument") + "(" + path.description + ") "
        return .continueWalk
    }
}

func ntTestWalkers(_ t: Tests, _ w: NtWorld) {
    t.section("projection paths and walkers")
    let p = SmallProjectionPath(.structField, index: 3).push(.classField, index: 1)
    t.equal(p.description, "c1.s3", "path")
    t.check(p.pop(kind: .classField)?.index == 1 && p.popIfMatches(.structField) == nil, "pop")
    t.check(p.matches(pattern: SmallProjectionPath(.anything)) && p.hasClassProjection, "matches")
    t.equal(p.merge(with: SmallProjectionPath(.classField, index: 1)).description, "c1.v**", "merge")
    t.check(!p.mayOverlap(with: SmallProjectionPath(.classField, index: 2)), "no overlap")

    let f = w.function("walk", [(w.pair, .Direct_Owned), (w.pair, .Indirect_Inout), (w.i1, .Direct_Unowned)])
    let parts = f.b.createDestructureStruct(struct: f.args(0))
    t.check(parts.results.count == 2 && parts.results[0].type == w.c && parts.results[0].ownership == .owned
            && parts.results[1].ownership == .none, "destructure_struct")
    let whole = f.b.createStruct(type: w.pair, elements: [parts.results[0], parts.results[1]])
    t.check(whole.ownership == .owned, "forwarded ownership")
    let addr = f.b.createStructElementAddr(structAddress: f.args(1), fieldIndex: 0)
    let loaded = f.b.createLoad(fromAddress: addr, ownership: .copy)
    f.b.createStore(source: whole, destination: f.args(1), ownership: .assign)
    let borrow = f.b.createBeginBorrow(of: loaded)
    let x = f.b.createRefElementAddrForTest(borrow, fieldIndex: 0, w)
    let xv = f.b.createStructElementAddr(structAddress: x, fieldIndex: 0)
    _ = f.b.createLoad(fromAddress: xv, ownership: .trivial)
    f.b.createEndBorrow(of: borrow)
    f.b.createDestroyValue(operand: loaded)
    f.ret()
    t.equal(f.verify(), "", "verifies")

    var uses = NtUses()
    t.check(uses.walkDownUses(ofValue: f.args(0), path: SmallProjectionPath(.structField, index: 0)) == .continueWalk, "walk down")
    t.equal(uses.leaves, "store(s0) ", "uses of field 0 through destructure and struct")
    uses = NtUses()
    _ = uses.walkDownUses(ofAddress: f.args(1), path: SmallProjectionPath(.anyValueFields))
    t.check(uses.leaves == "load(v**) store(v**) " || uses.leaves == "store(v**) load(v**) ", "address uses", uses.leaves)
    var defs = NtDefs()
    _ = defs.walkUp(value: whole, path: SmallProjectionPath(.structField, index: 1))
    t.equal(defs.roots, "argument(s1) ", "walk up")
    defs = NtDefs()
    _ = defs.walkUp(address: xv, path: SmallProjectionPath())
    t.equal(defs.roots, "ref_element_addr(s0) ", "walk up an address")

    let path = xv.accessPath
    if case .class(let rea) = path.base { t.check(rea == x, "access base") } else { t.check(false, "access base", path.description) }
    t.equal(path.projectionPath.description, "s0", "access path")
    t.check(addr.accessPath.isDistinct(from: path), "an inout argument and a field of a loaded object")
    t.check(f.args(1).accessPath.isEqualOrContains(addr.accessPath), "contains")
    let stack = f.b
    _ = stack
    t.check(loaded.uses.endingLifetime.singleElement?.instruction is DestroyValueInst, "lifetime-ending use")
    var intro = ""
    for v in (x.instance as any Value).getBorrowIntroducers(f.context) { intro += String(BridgedStringRef(v.value.definingInstruction!.bridged.kind.name)) }
    t.equal(intro, "begin_borrow", "borrow introducers")
    t.check(!findPointerEscapingUse(of: loaded) && f.native.isCleared, "no pointer escape")
}

// MARK: - SSAUpdater

func ntTestSSAUpdater(_ t: Tests, _ w: NtWorld) {
    t.section("SSAUpdater")
    // entry -> (a | b) -> join -> loop <-> loop, exit
    let f = w.function("ssa", [(w.i1, .Direct_Unowned)], [(w.i64, .Unowned)])
    let a = f.block(), b = f.block(), join = f.block(), loop = f.block(), exit = f.block()
    _ = f.b.createCondBranch(condition: f.args(0), trueBlock: a, falseBlock: b)
    let one = f.at(a).createIntegerLiteral(1, type: w.i64)
    _ = f.at(a).createBranch(to: join)
    let two = f.at(b).createIntegerLiteral(2, type: w.i64)
    _ = f.at(b).createBranch(to: join)
    _ = f.at(join).createBranch(to: loop)
    let bk = f.block()
    _ = f.at(loop).createCondBranch(condition: f.args(0), trueBlock: bk, falseBlock: exit)
    _ = f.at(bk).createBranch(to: loop)
    var u = SSAUpdater(type: w.i64, ownership: .none, f.context)
    u.addAvailableValue(one, in: a)
    u.addAvailableValue(two, in: b)
    let v = u.getValue(atBeginOf: exit)
    t.check(u.getValue(atEndOf: a) == one, "available value")
    t.equal(u.insertedPhis.count, 1, "one phi, none in the loop")
    t.check(v.parentBlock == join && v is Argument && !(v is FunctionArgument), "the phi is in the join block")
    if let phi = Phi(v) {
        var n = 0
        for x in phi.incomingValues where x == one || x == two { n += 1 }
        t.equal(n, 2, "incoming values")
    } else { t.check(false, "phi") }
    u.deinitialize()
    _ = f.at(exit).createReturn(of: v)
    t.equal(f.verify(), "", "verifies")

    // A value defined in the loop needs a phi at its head.
    let three = Builder(before: bk.terminator, f.context).createIntegerLiteral(3, type: w.i64)
    var u2 = SSAUpdater(type: w.i64, ownership: .none, f.context)
    u2.addAvailableValue(one, in: f.entry)
    u2.addAvailableValue(three, in: bk)
    let head = u2.getValue(atBeginOf: loop)
    t.check(head.parentBlock == loop && Phi(head) != nil && loop.arguments.count == 1, "phi at the loop head")
    u2.deinitialize()
    t.check(f.native.isCleared, "sets are given back")

    // Blocks that only reach each other, as folding a branch leaves them behind, and one after them.
    let d = w.function("dead", [(w.i1, .Direct_Unowned)], [(w.i64, .Unowned)])
    let dead = d.block(), dead2 = d.block(), out = d.block()
    let four = d.b.createIntegerLiteral(4, type: w.i64)
    _ = d.b.createBranch(to: out)
    _ = d.at(dead).createCondBranch(condition: d.args(0), trueBlock: dead2, falseBlock: out)
    _ = d.at(dead2).createBranch(to: dead)
    var u3 = SSAUpdater(type: w.i64, ownership: .none, d.context)
    u3.addAvailableValue(four, in: d.entry)
    t.check(u3.getValue(atBeginOf: dead2) is Undef, "undef in an unreachable cycle")
    t.check(u3.getValue(atBeginOf: out) == four, "and the value after it")
    u3.deinitialize()

    // Phi updates: a guaranteed phi gets its borrowed_from and its reborrow flag.
    let g = w.function("reborrow", [(w.c, .Direct_Owned), (w.i1, .Direct_Unowned)])
    let l = g.block(), r = g.block(), m = g.block()
    let phi = m.addArgument(type: w.c, ownership: .guaranteed, g.context)
    _ = g.b.createCondBranch(condition: g.args(1), trueBlock: l, falseBlock: r)
    for x in [l, r] {
        let bb = g.at(x).createBeginBorrow(of: g.args(0))
        _ = g.at(x).createBranch(to: m, arguments: [bb])
    }
    g.at(m).createEndBorrow(of: phi)
    g.at(m).createDestroyValue(operand: g.args(0))
    g.ret(m)
    t.check(ntHas(g.verify(), "has non borrowed-from use: operand #0 of end_borrow"), "a missing borrowed-from is found", g.verify())
    updateGuaranteedPhis(in: g.f, g.context)
    t.equal(g.verify(), "", "verifies after the update")
    t.check(phi.isReborrow, "reborrow flag")
    if let bf = Phi(phi)?.borrowedFrom {
        t.check(bf.enclosingValues.count == 1 && bf.enclosingValues[0] == g.args(0), "enclosing value")
    } else { t.check(false, "borrowed-from") }
}
