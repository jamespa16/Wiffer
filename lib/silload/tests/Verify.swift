// The verifier on functions that are wrong: fixtures/invalid.sil says what it has to find,
// `brokenGraphs` does the same for what no text can say, and `graphMutants` changes loaded
// functions at random: nothing may trap.

/// The line before each function of invalid.sil: `// place: message`, the first error.
func invalidFunctions(_ t: Tests, _ library: StxTypeTable) {
    t.section("invalid.sil")
    guard let text = t.readFile("lib/silload/fixtures/invalid.sil") else { return }
    var want: [String: String] = [:], last = "", count = 0
    for line in String(decoding: text, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false) {
        if line.hasPrefix("sil "), line.hasSuffix("{"), let at = line.firstIndex(of: "@") {
            want[String(line[line.index(after: at)...].prefix { $0 != " " })] = last
        }
        last = line.hasPrefix("// ") ? String(line.dropFirst(3)) : ""
    }
    load(library, String(decoding: text, as: UTF8.self)) { l, errors in
        for e in errors + l.problems { t.check(false, "loads", "\(l.ctx.string(e.item)) %\(e.instruction): \(e.message)") }
        let context = NsilContext(l.module)
        for (name, message) in want.sorted(by: { $0.key < $1.key }) {
            guard let f = l.module.function(named: name) else { t.check(false, "@\(name) is there"); continue }
            count += 1
            t.equal(sldVerify(f, context).first?.text ?? "no error", message, "@" + name)
            t.equal(sldVerify(f, context, limit: 1).count, 1, "@\(name): the limit")
        }
    }
    // Text like this doesn't load, but a pass could make it.
    load(library, """
    struct Two { var a: Int; var b: Int }
    sil @few : $@convention(thin) (Int) -> Two {
    bb0(%0 : $Int):
      %1 = struct $Two (%0, %0)
      return %1
    }
    """) { l, errors in
        guard errors.isEmpty, let f = l.module.function(named: "few"), let s = f.entryBlock.instructions.first else { t.check(false, "@few loads"); return }
        l.module.setOperands(s.bridged.obj, [f.arguments[0].bridged.obj], typeDependent: [])
        t.equal(sldVerify(f, NsilContext(l.module)).first?.text ?? "no error", "bb0 #0 struct: 1 values for the 2 fields of $Two", "a struct with too few fields")
        count += 1
    }
    t.check(count >= 87, "functions", "\(count)")
    print("  \(count) functions")
}

/// Conversions between function types that change nothing for a caller: swiftc makes them too.
func compatibleFunctions(_ t: Tests, _ library: StxTypeTable) {
    t.section("compatible function types")
    let g = "@callee_guaranteed "
    let pairs: [(String, String, String)] = [
        ("convert_function", g + "() -> Int", g + "() -> (Int, @error any Error)"),
        ("convert_function", g + "() -> Int", g + "() -> (Int, @error Bad)"),
        ("convert_function", g + "() -> (Int, @error any Error)", g + "() -> Int"),
        ("convert_function", g + "(@guaranteed C) -> ()", g + "(@guaranteed D) -> ()"),
        ("convert_function", g + "() -> @owned D", g + "() -> @owned Optional<C>"),
        ("convert_function", g + "() -> @owned (D, Int)", g + "() -> @owned (C, Int)"),
        ("convert_function", g + "() -> @thick D.Type", g + "() -> @thick C.Type"),
        ("convert_function", g + "(@in_guaranteed Int) -> ()", g + "(@in_guaranteed C) -> ()"),
        ("convert_function", g + "() -> @owned @callee_guaranteed () -> @owned D", g + "() -> @owned @callee_guaranteed () -> (@owned C, @error any Error)"),
        ("convert_function", g + "@substituted <T> () -> (@out T, @error any Error) for <Int>", g + "() -> (@out Int, @error any Error)"),
        ("convert_function", g + "@substituted <T> (@guaranteed T) -> () for <D>", g + "(@guaranteed D) -> ()"),
        ("convert_escape_to_noescape", g + "() -> ()", "@noescape " + g + "() -> @error any Error"),
        ("thin_to_thick_function", "@convention(thin) () -> @error Bad", g + "() -> @error Bad"),
        ("convert_function", g + "(@guaranteed Optional<AnyObject>) -> ()", g + "(@guaranteed C) -> ()"),
        ("convert_function", g + "(@guaranteed AnyObject) -> ()", g + "(@guaranteed D) -> ()"),
        ("thin_to_thick_function", "@convention(thin) () -> @error any Error", g + "() -> ()"),
        ("thin_to_thick_function", "@convention(thin) (Int) -> ()", "@noescape " + g + "(Int) -> ()"),
    ]
    var text = "class C { init() }\nclass D: C {}\nenum Bad: Error { case plain, text(String) }\n"
    for (k, (inst, from, to)) in pairs.enumerated() {
        text += "sil @c\(k) : $@convention(thin) (\(inst == "thin_to_thick_function" ? "" : "@guaranteed ")\(from)) -> () {\nbb0(%0 : $\(from)):\n"
        text += "  %1 = \(inst) %0 to $\(to)\n  %r = tuple ()\n  return %r\n}\n"
    }
    load(library, text) { l, errors in
        for e in errors + l.problems { t.check(false, "loads", "\(l.ctx.string(e.item)) %\(e.instruction): \(e.message)") }
        let context = NsilContext(l.module)
        for (k, (inst, from, to)) in pairs.enumerated() {
            guard let f = l.module.function(named: "c\(k)") else { t.check(false, "@c\(k) is there"); continue }
            t.equal(sldVerify(f, context).first?.text ?? "no error", "no error", "\(inst) \(from) to \(to)")
        }
    }
}

/// Upstream's own tests of its MemoryLifetimeVerifier: what one file's functions do is fine, and
/// what is wrong in the other is in a `CHECK:` line in front of the function.
func memoryLifetimes(_ t: Tests, _ library: StxTypeTable) {
    t.section("memory lifetimes")
    func has(_ s: String, _ x: String) -> Bool { let s = Array(s.utf8), x = Array(x.utf8); return s.count >= x.count && (0 ... s.count - x.count).contains { s[$0...].starts(with: x) } }
    let kinds = [("argument memory is not initialized", "is an argument and not initialised"), ("memory is not initialized", "is not initialised"),
                 ("memory is initialized at function return", "is still initialised at the return"), ("memory is initialized, but", "is initialised already"),
                 ("not alive at function return", "is not initialised at the return"), ("lifetime mismatch", "and not on another"),
                 ("store-borrow location", "belongs to a store_borrow and can't be written to or taken")]
    for (file, count, wrong) in [("memory_lifetime", 60, 0), ("memory_lifetime_failures", 75, 62)] {
        guard let text = t.readFile("vendor/swift-tests/SIL/\(file).sil") else { continue }
        // The file has other messages for these, turned off; sil-opt says this.
        var want: [String: [String]] = wrong == 0 ? [:] : [
            "test_store_borrow_inout": [kinds[6].1], "test_guaranteed_address_consume": [kinds[2].1], "test_guaranteed_nested_address_consume": [kinds[2].1]]
        for line in String(decoding: text, as: UTF8.self).split(separator: "\n") where line.hasPrefix("// CHECK: SIL memory lifetime failure in @") {
            let rest = line.dropFirst("// CHECK: SIL memory lifetime failure in @".utf8.count), name = String(rest.prefix { $0 != ":" })
            guard let k = kinds.first(where: { has(String(rest), $0.0) }) else { t.check(false, "a known message", String(rest)); continue }
            want[name, default: []].append(k.1)
        }
        load(library, String(decoding: text, as: UTF8.self)) { l, errors in
            for e in errors + l.problems { t.check(false, "loads", "\(l.ctx.string(e.item)) %\(e.instruction): \(e.message)") }
            let context = NsilContext(l.module)
            var bodies = 0, rejected = 0
            for f in Array(l.module.functions) where f.isDefinition {
                bodies += 1
                let name = f.name.string, found = sldVerify(f, context).filter { $0.step == .memory }
                if !found.isEmpty { rejected += 1 }
                for w in want[name] ?? [] { t.check(found.contains { has($0.message, w) }, "@\(name): \(w)", found.first?.text ?? "no error") }
                if want[name] == nil { t.check(found.isEmpty, "@\(name)", found.first?.text ?? "") }
            }
            t.equal(bodies, count, file + ": functions")
            t.equal(rejected, wrong, file + ": rejected")
        }
    }
}

private let graphText = """
sil_stage canonical
import Builtin
import Swift

class C { var next: C? }
struct S { var x: Int; var c: C }
enum E { case a(C), b, c(Int) }

sil @take : $@convention(thin) (@owned C) -> ()

sil [ossa] @main : $@convention(thin) (@owned C, Int, Builtin.Int1) -> Int {
bb0(%0 : @owned $C, %1 : $Int, %2 : $Builtin.Int1):
  %3 = alloc_stack $Int
  store %1 to [trivial] %3
  %5 = load [trivial] %3
  cond_br %2, bb1, bb2
bb1:
  %7 = struct $S (%5, %0)
  destroy_value %7
  br bb3(%5)
bb2:
  %10 = function_ref @take : $@convention(thin) (@owned C) -> ()
  %11 = apply %10(%0) : $@convention(thin) (@owned C) -> ()
  br bb3(%1)
bb3(%13 : $Int):
  dealloc_stack %3
  return %13
}

sil [ossa] @other : $@convention(thin) (Int) -> Int {
bb0(%0 : $Int):
  %1 = tuple (%0, %0)
  (%2, %3) = destructure_tuple %1
  return %3
}
"""

/// Kinds of declarations that decide whether SIL is valid. sil-opt accepts these functions.
func declarationCases(_ t: Tests, _ library: StxTypeTable) {
    t.section("declarations")
    let sil = """
    sil_stage canonical
    import Builtin
    import Swift

    class C { init() }
    @objc protocol O {}
    protocol K: class {}
    protocol B: C {}
    struct NC: ~Copyable { var x: Int; deinit }
    struct Box<T: ~Copyable>: ~Copyable { var value: T }
    extension Box: Copyable where T: Copyable {}
    enum E { case one (C), two (Int), three }

    sil [ossa] @copies : $@convention(thin) (@guaranteed Box<C>) -> @owned Box<C> {
    bb0(%0 : @guaranteed $Box<C>):
      %1 = copy_value %0
      return %1
    }

    sil [ossa] @trivial : $@convention(thin) (Int) -> Box<Int> {
    bb0(%0 : $Int):
      %1 = struct $Box<Int> (%0)
      return %1
    }

    sil [ossa] @noncopyable : $@convention(thin) (@owned NC) -> @owned Box<NC> {
    bb0(%0 : @owned $NC):
      %1 = struct $Box<NC> (%0)
      return %1
    }

    sil @no_ownership : $@convention(thin) (Int) -> @owned NC {
    bb0(%0 : $Int):
      %1 = struct $NC (%0)
      return %1
    }

    sil [ossa] @objc_existential : $@convention(thin) (@guaranteed any O, @guaranteed any K) -> () {
    bb0(%0 : @guaranteed $any O, %1 : @guaranteed $any K):
      %2 = open_existential_ref %0 to $@opened(1, any O) Self
      %3 = open_existential_ref %1 to $@opened(2, any K) Self
      %4 = tuple ()
      return %4
    }

    sil [ossa] @base : $@convention(thin) <T where T : B> (@guaranteed T) -> @owned C {
    bb0(%0 : @guaranteed $T):
      %1 = upcast %0 to $C
      %2 = copy_value %1
      return %2
    }

    sil [ossa] @payload : $@convention(thin) (@owned C) -> @owned E {
    bb0(%0 : @owned $C):
      %1 = enum $E, #E.one!enumelt, %0
      return %1
    }
    """
    load(library, sil) { l, errors in
        for e in errors + l.problems { t.check(false, "loads", "\(l.ctx.string(e.item)) %\(e.instruction): \(e.message)") }
        let context = NsilContext(l.module)
        for f in Array(l.module.functions) { for e in sldVerify(f, context) { t.check(false, "valid: @\(f.name.string)", e.text) } }
        guard let f = l.module.function(named: "noncopyable" as String), let g = l.module.function(named: "copies" as String), let h = l.module.function(named: "trivial" as String) else { t.check(false, "functions"); return }
        t.check(f.bridged.getSILResultType().isMoveOnly(), "Box<NC> is not copyable")
        t.check(!g.bridged.getSILResultType().isMoveOnly(), "Box<C> is")
        t.check(h.bridged.getSILResultType().isTrivial(h.bridged), "Box<Int> is trivial")
        t.check(!contains(SldPrinter(l).text(), "forwarding"), "no ownership to forward without [ossa]")
    }
}

/// `any Holder<Branch>`: what is inside has `Self.Item == Branch`, which the call's requirement
/// `Item : Node` follows from.
func primaryTypes(_ t: Tests, _ library: StxTypeTable) {
    t.section("primary associated types")
    let sil = """
    sil_stage canonical
    import Builtin
    import Swift

    protocol Node : AnyObject { var weight: Int { get } }
    class Branch : Node { init() }
    class Root : Node { init() }
    protocol Holder<Item> : AnyObject { associatedtype Item; var item: Self.Item { get } }
    protocol Link<From, To> : AnyObject { associatedtype From; associatedtype To }

    sil @inside : $@convention(thin) <H where H : Holder, H.Item : Node> (@guaranteed H) -> Int
    sil @both : $@convention(thin) <L where L : Link, L.From : Node, L.To : Node> (@guaranteed L) -> Int
    sil @first : $@convention(thin) <L where L : Link, L.From : Node, L.To == Int> (@guaranteed L) -> Int

    sil @holder : $@convention(thin) (@guaranteed any Holder<Branch>) -> @out Branch {
    bb0(%0 : $*Branch, %1 : $any Holder<Branch>):
      %2 = open_existential_ref %1 to $@opened(1, any Holder<Branch>) Self
      %3 = function_ref @inside : $@convention(thin) <H where H : Holder, H.Item : Node> (@guaranteed H) -> Int
      %4 = apply %3<@opened(1, any Holder<Branch>) Self>(%2) : $@convention(thin) <H where H : Holder, H.Item : Node> (@guaranteed H) -> Int
      %5 = witness_method $@opened(1, any Holder<Branch>) Self, #Holder.item!getter : <Self where Self : Holder> (Self) -> () -> Self.Item, %2 : $@opened(1, any Holder<Branch>) Self : $@convention(witness_method: Holder) <Self where Self : Holder> (@guaranteed Self) -> @out Self.Item
      %6 = apply %5<@opened(1, any Holder<Branch>) Self>(%0, %2) : $@convention(witness_method: Holder) <Self where Self : Holder> (@guaranteed Self) -> @out Self.Item
      %7 = tuple ()
      return %7
    }

    sil @links : $@convention(thin) (@guaranteed any Link<Branch, Root>, @guaranteed any Link<Root, Int>) -> () {
    bb0(%0 : $any Link<Branch, Root>, %1 : $any Link<Root, Int>):
      %2 = open_existential_ref %0 to $@opened(1, any Link<Branch, Root>) Self
      %3 = function_ref @both : $@convention(thin) <L where L : Link, L.From : Node, L.To : Node> (@guaranteed L) -> Int
      %4 = apply %3<@opened(1, any Link<Branch, Root>) Self>(%2) : $@convention(thin) <L where L : Link, L.From : Node, L.To : Node> (@guaranteed L) -> Int
      %5 = open_existential_ref %1 to $@opened(2, any Link<Root, Int>) Self
      %6 = function_ref @first : $@convention(thin) <L where L : Link, L.From : Node, L.To == Int> (@guaranteed L) -> Int
      %7 = apply %6<@opened(2, any Link<Root, Int>) Self>(%5) : $@convention(thin) <L where L : Link, L.From : Node, L.To == Int> (@guaranteed L) -> Int
      %8 = tuple ()
      return %8
    }

    sil @given : $@convention(thin) <T where T : Node> (@guaranteed any Holder<T>) -> Int {
    bb0(%0 : $any Holder<T>):
      %1 = open_existential_ref %0 to $@opened(1, any Holder<T>) Self
      %2 = function_ref @inside : $@convention(thin) <H where H : Holder, H.Item : Node> (@guaranteed H) -> Int
      %3 = apply %2<@opened(1, any Holder<T>) Self>(%1) : $@convention(thin) <H where H : Holder, H.Item : Node> (@guaranteed H) -> Int
      return %3
    }

    sil @given_branch : $@convention(thin) (@guaranteed any Holder<Branch>) -> Int
    """
    /// What the associated types that the calls have requirements on are, if they conform.
    /// (T of the function around the call, its archetype, is written τ_0_0.)
    func items(_ f: Function) -> String {
        var r: [String] = []
        for i in f.instructions {
            guard let a = i as? ApplyInst else { continue }
            let m = a.substitutionMap.bridged
            var types: [BridgedASTType] = []
            for q in m.signature.requirements { if case .conformance(let t, _) = q { types.append(t.subst(m)) } }
            for (c, u) in zip(m.conformances, types).dropFirst() { r.append(c.isValid() && c.getType().type == u.type && !u.hasTypeParameter() ? nsilDescribe(u) : "none") }
        }
        return r.joined(separator: " ")
    }
    load(library, sil) { l, errors in
        for e in errors + l.problems { t.check(false, "loads", "\(l.ctx.string(e.item)) %\(e.instruction): \(e.message)") }
        let context = NsilContext(l.module)
        for f in Array(l.module.functions) { for e in sldVerify(f, context) { t.check(false, "valid: @\(f.name.string)", e.text) } }
        for (name, want) in [("holder", "Branch"), ("links", "Branch Root Root"), ("given", "τ_0_0")] {
            guard let f = l.module.function(named: name) else { t.check(false, "functions"); continue }
            t.equal(items(f), want, "@\(name): what conforms to Node")
        }
        // Specialised: T in the signature of the opened type is Branch as well.
        guard let from = l.module.function(named: "given"), let to = l.module.function(named: "given_branch"),
              let branch = l.module.function(named: "holder")?.arguments.first?.type.rawType.bridged else { t.check(false, "functions"); return }
        let native = NsilContext(l.module, function: to)
        let map = l.ast.substitutionMap(from.bridged.node.signature, [branch])
        var cloner = TypeSubstitutionCloner(fromFunction: from, toEmptyFunction: to, substitutions: SubstitutionMap(bridged: map), NsilPassContext(native))
        cloner.cloneFunctionBody()
        cloner.deinitialize()
        t.equal(items(to), "Branch", "@given for Branch: what conforms to Node")
        for e in sldVerify(to, native) { t.check(false, "valid: @given for Branch", e.text) }
    }
}

/// Changes that a pass with a bug could make, each undone again.
func brokenGraphs(_ t: Tests, _ library: StxTypeTable) {
    t.section("broken graphs")
    load(library, graphText) { l, errors in
        t.equal(errors.count + l.problems.count, 0, "loads")
        guard let f = l.module.function(named: "main" as String), let g = l.module.function(named: "other" as String) else { t.check(false, "functions"); return }
        graphCases(t, l.module, f, g)
    }
}

private func graphCases(_ t: Tests, _ m: NsilModule, _ f: Function, _ g: Function) {
    let context = NsilContext(m), fn = f.bridged.node
    func list(_ f: Function) -> (blocks: [SwiftObject], insts: [[SwiftObject]]) {
        var b: [SwiftObject] = [], i: [[SwiftObject]] = [], p = f.bridged.node.firstBlock
        while let q = p {
            var l: [SwiftObject] = [], x = nsilBlock(q).first
            while let y = x { l.append(y); x = nsilInst(y).nsilNext }
            b.append(q); i.append(l)
            p = nsilBlock(q).nsilNext
        }
        return (b, i)
    }
    let (blocks, insts) = list(f), foreign = list(g).insts[0]
    func value(_ p: SwiftObject) -> NsilValueNode { p.getAs(NsilValueNode.self) }
    let argument = nsilBlock(blocks[0]).nsilArguments[1], allocation = insts[0][0], load = nsilInst(insts[0][2]), store = nsilInst(insts[0][1])
    let branch = nsilInst(insts[0][3]), final = nsilInst(insts[3][1]), make = nsilInst(insts[1][0]), ref = nsilInst(insts[2][0])
    t.equal(sldVerify(f, context).count, 0, "valid before")
    func broken(_ want: String, _ change: () -> Void, _ undo: () -> Void) {
        change()
        t.equal(sldVerify(f, context).first?.text ?? "no error", want, "broken graph")
        undo()
        for e in sldVerify(f, context) { t.check(false, "valid again after: \(want)", e.text) }
    }
    func operand(_ want: String, _ v: SwiftObject) {
        broken(want, { final.nsilOperands!.unlink(); final.nsilOperands!.link(to: v) }, { final.nsilOperands!.unlink(); final.nsilOperands!.link(to: nsilBlock(blocks[3]).nsilArguments[0]) })
    }

    // Lists.
    broken("the list of blocks is broken", { nsilBlock(blocks[2]).nsilPrevious = blocks[0] }, { nsilBlock(blocks[2]).nsilPrevious = blocks[1] })
    broken("the list of blocks is broken", { nsilBlock(blocks[3]).nsilNext = blocks[1] }, { nsilBlock(blocks[3]).nsilNext = nil })
    broken("the list of blocks is broken", { fn.lastBlock = blocks[1] }, { fn.lastBlock = blocks[3] })
    broken("a block belongs to something else", { nsilBlock(blocks[1]).parent = SwiftObject(g) }, { nsilBlock(blocks[1]).parent = SwiftObject(f) })
    broken("bb0 #1 store: the list of instructions is broken", { store.nsilPrevious = nil }, { store.nsilPrevious = allocation })
    broken("bb0 #2 load: the list of instructions is broken", { load.parent = blocks[1] }, { load.parent = blocks[0] })
    broken("bb0 #2 load: the list of instructions is broken", { load.flags.isDeleted = true }, { load.flags.isDeleted = false })
    broken("bb0 #2 alloc_stack: the list of instructions is broken", { store.nsilNext = allocation }, { store.nsilNext = insts[0][2] })
    broken("bb0 #4 cond_br: the list of instructions is broken", { nsilBlock(blocks[0]).last = allocation }, { nsilBlock(blocks[0]).last = insts[0][3] })
    let order = load.order
    broken("bb0 #2 load: the instructions' numbers are not in order", { load.order = store.order }, { load.order = order })
    let (first, last) = (nsilBlock(blocks[3]).first, nsilBlock(blocks[3]).last)
    broken("bb3: the block is empty", { nsilBlock(blocks[3]).first = nil; nsilBlock(blocks[3]).last = nil }, { nsilBlock(blocks[3]).first = first; nsilBlock(blocks[3]).last = last })
    broken("bb0 #2 load: the block doesn't end with a terminator",
           { load.nsilNext = nil; nsilBlock(blocks[0]).last = insts[0][2] }, { load.nsilNext = insts[0][3]; nsilBlock(blocks[0]).last = insts[0][3] })
    broken("bb0 #2 cond_br: a terminator that isn't the last instruction", { m.move(insts[0][3], before: insts[0][2]) }, { m.move(insts[0][2], before: insts[0][3]) })
    broken("bb0 argument 1: it belongs to something else", { argument.getAs(NsilOwnedValueNode.self).owner = blocks[1] }, { argument.getAs(NsilOwnedValueNode.self).owner = blocks[0] })
    let int = value(argument).nsilValueType
    broken("bb0 argument 1: it has no type", { value(argument).nsilValueType = BridgedType() }, { value(argument).nsilValueType = int })
    broken("bb0 argument 1: not a function argument, in the entry block", { value(argument).nodeKind = .argument }, { value(argument).nodeKind = .functionArgument })
    let phi = nsilBlock(blocks[3]).nsilArguments[0]
    broken("bb3 argument 0: a function argument, not in the entry block", { value(phi).nodeKind = .functionArgument }, { value(phi).nodeKind = .argument })
    let type = fn.nsilType
    broken("the function has no lowered function type", { fn.nsilType = int.ast }, { fn.nsilType = type })

    // Operands.
    broken("bb0 #2 load: 0 operands instead of 1", { load.numOperands = 0 }, { load.numOperands = 1 })
    broken("bb0 #2 load: wrong number of operands", { load.numTypeDependent = 2 }, { load.numTypeDependent = 0 })
    let used = final.nsilOperands!.pointee.value!
    broken("bb3 #1 return: operand 0 is missing", { final.nsilOperands!.unlink(); final.nsilOperands!.pointee.value = nil }, { final.nsilOperands!.link(to: used) })
    broken("bb0 #2 load: operand 0 belongs to another instruction", { load.nsilOperands!.pointee.user = insts[0][1] }, { load.nsilOperands!.pointee.user = insts[0][2] })
    operand("bb3 #1 return: operand 0: it is in another function", foreign[0])
    operand("bb3 #1 return: operand 0: it is in another function", nsilInst(foreign[1]).extra!.results[1])
    operand("bb3 #1 return: operand 0: it is an argument of another function", nsilBlock(nsilInst(foreign[0]).parent!).nsilArguments[0])
    operand("bb3 #1 return: operand 0: it is an instruction without a result", insts[0][1])
    operand("bb3 #1 return: operand 0: it is the undef of another function", nsilUndef(g.bridged.node, int))
    let deleted = m.makeInst(.tupleInst, NsilLocation(), operands: [], type: int)
    operand("bb3 #1 return: operand 0: it is in no block", deleted)
    nsilInst(deleted).flags.isDeleted = true
    operand("bb3 #1 return: operand 0: it was deleted", deleted)
    m.deleted.append(deleted)
    m.liveInstructions -= 1
    let uses = value(allocation).firstUse
    broken("bb3 #0 dealloc_stack: operand 0 is not in the value's list of uses", { value(allocation).firstUse = nil }, { value(allocation).firstUse = uses })
    let foreignUse = nsilInst(foreign[0]).nsilOperands!, foreignValue = foreignUse.pointee.value!
    broken("bb0 argument 1: an instruction that is not in the function uses it", { foreignUse.unlink(); foreignUse.link(to: argument) }, { foreignUse.unlink(); foreignUse.link(to: foreignValue) })
    broken("bb0 #2 load: the result has no type", { load.nsilValueType = BridgedType() }, { load.nsilValueType = int })
    broken("bb0 #2 load: the instruction is of another category than its kind", { load.nodeKind = .instruction }, { load.nodeKind = .singleValueInstruction })
    broken("bb2 #0 function_ref: no function", { ref.setPayload(nil) }, { ref.setPayload(m.function(named: "take" as String).map { SwiftObject($0) }) })

    // Edges.
    let edge = branch.extra!.successors!
    broken("bb0 #3 cond_br: 1 targets instead of 2", { (edge + 1).unlink(); branch.extra!.numSuccessors = 1 }, { branch.extra!.numSuccessors = 2; (edge + 1).link(to: blocks[2]) })
    broken("bb0 #3 cond_br: target 0 is not in the function", { edge.unlink(); edge.link(to: nsilInst(foreign[0]).parent!) }, { edge.unlink(); edge.link(to: blocks[1]) })
    broken("bb0 #3 cond_br: target 0 doesn't have this as a predecessor", { edge.pointee.terminator = insts[1][2] }, { edge.pointee.terminator = insts[0][3] })
    broken("bb0 #3 cond_br: target 0 doesn't have this as a predecessor", { nsilBlock(blocks[1]).firstPred = nil }, { nsilBlock(blocks[1]).firstPred = edge })

    // Types that no text would load with.
    let made = make.nsilValueType
    broken("bb1 #0 struct: the result is $C, not a struct", { make.nsilValueType = value(make.nsilOperands![1].value!).nsilValueType }, { make.nsilValueType = made })
    broken("bb0 #2 load: the result is $S, not $Int", { load.nsilValueType = made }, { load.nsilValueType = int })
    m.flushDeleted()
}

// MARK: mutants

/// One to three changes to a loaded function, the verifier, and everything back.
private final class GraphMutator {
    let m: NsilModule, f: Function
    var values: [SwiftObject] = [], insts: [SwiftObject] = [], blocks: [SwiftObject] = [], types: [BridgedType] = []
    var undo: [() -> Void] = []
    /// What was changed, for SILLOAD_TRACE.
    var log = ""

    init(_ m: NsilModule, _ f: Function) {
        self.m = m; self.f = f
        var p = f.bridged.node.firstBlock
        while let b = p {
            blocks.append(b)
            values += nsilBlock(b).nsilArguments
            var i = nsilBlock(b).first
            while let x = i {
                insts.append(x)
                if nsilInst(x).nodeKind == .singleValueInstruction { values.append(x) }
                values += nsilInst(x).extra?.results ?? []
                i = nsilInst(x).nsilNext
            }
            p = nsilBlock(b).nsilNext
        }
        for v in values { types.append(v.getAs(NsilValueNode.self).nsilValueType) }
        if let t = types.first { values.append(nsilUndef(f.bridged.node, t)) }
    }

    func change(_ rng: inout TestRandom) {
        let p = insts[rng.below(insts.count)], n = nsilInst(p)
        func operands() -> ([SwiftObject], [SwiftObject]) {
            let all = (0 ..< Int(n.numOperands)).map { n.nsilOperands![$0].value! }, k = Int(n.numOperands - n.numTypeDependent)
            return (Array(all[..<k]), Array(all[k...]))
        }
        let what = rng.below(12)
        log += " \(what):\(n.nsilKind.name)"
        switch what {
        case 0, 1, 2:
            if n.numOperands == 0 || values.isEmpty { return }
            // By its index: setOperands gives the instruction another array.
            let k = rng.below(Int(n.numOperands)), old = n.nsilOperands![k].value!
            func set(_ v: SwiftObject) { let o = n.nsilOperands! + k; o.unlink(); o.link(to: v) }
            set(values[rng.below(values.count)])
            undo.append { set(old) }
        case 3, 4:
            if values.isEmpty || types.isEmpty { return }
            let v = values[rng.below(values.count)].getAs(NsilValueNode.self), old = v.nsilValueType
            var new = types[rng.below(types.count)]
            if rng.below(4) == 0 { new = new.isAddress() ? new.getObjectType() : new.getAddressType() }
            v.nsilValueType = new
            undo.append { v.nsilValueType = old }
        case 5:
            guard [.structExtractInst, .tupleExtractInst, .refElementAddrInst, .structElementAddrInst, .tupleElementAddrInst, .enumInst, .uncheckedEnumDataInst,
                   .initEnumDataAddrInst, .injectEnumAddrInst, .uncheckedTakeEnumDataAddrInst, .projectBoxInst].contains(n.nsilKind) else { return }
            let old = n.small
            n.small = [-1, 0, 1, 2, 3, Int32.max, Int32.min][rng.below(7)]
            undo.append { n.small = old }
        case 6:
            let bit: Int
            switch n.nsilKind {
            case .loadInst, .storeInst: bit = 8 + rng.below(2)
            case .allocRefInst, .allocRefDynamicInst, .partialApplyInst: bit = [NsilBit.onStack, NsilBit.notNested][rng.below(2)]
            case .applyInst, .beginApplyInst: bit = NsilBit.nonThrowing
            case .copyAddrInst, .explicitCopyAddrInst: bit = 8 + rng.below(2)
            case .switchEnumInst, .switchEnumAddrInst, .selectEnumInst, .selectEnumAddrInst, .switchValueInst: bit = NsilBit.hasDefault
            default: return
            }
            n.flags[bit] = !n.flags[bit]
            undo.append { n.flags[bit] = !n.flags[bit] }
        case 7:
            if values.isEmpty { return }
            let v = values[rng.below(values.count)].getAs(NsilValueNode.self), old = v.storedOwnership
            v.storedOwnership = [BridgedValue.Ownership.None, .Owned, .Guaranteed, .Unowned][rng.below(4)]
            undo.append { v.storedOwnership = old }
        case 8:
            let q = insts[rng.below(insts.count)]
            if p == q || n.nsilKind.category == .term { return }
            // Not the terminator, so something follows.
            let next = n.nsilNext!
            m.move(p, before: q)
            undo.append { [m] in m.move(p, before: next) }
        case 9:
            guard let last = nsilBlock(n.parent!).last, let e = nsilInst(last).extra, e.numSuccessors > 0 else { return }
            let s = e.successors! + rng.below(e.numSuccessors), old = s.pointee.target!
            s.unlink(); s.link(to: blocks[rng.below(blocks.count)])
            undo.append { s.unlink(); s.link(to: old) }
        case 10:
            let (old, dependent) = operands()
            var new = old
            switch rng.below(3) {
            case 0: if new.isEmpty { return }; new.remove(at: rng.below(new.count))
            case 1: if values.isEmpty { return }; new.insert(values[rng.below(values.count)], at: rng.below(new.count + 1))
            default: if new.count < 2 { return }; new.swapAt(rng.below(new.count), rng.below(new.count))
            }
            m.setOperands(p, new, typeDependent: dependent)
            undo.append { [m] in m.setOperands(p, old, typeDependent: dependent) }
        default:
            if let d = n.detail, !d.indices.isEmpty {
                let k = rng.below(d.indices.count), old = d.indices[k]
                d.indices[k] = [-1, 0, 1, 2, 1 << 40, Int.min][rng.below(6)]
                undo.append { d.indices[k] = old }
            } else if let d = n.detail, !d.types.isEmpty {
                let k = rng.below(d.types.count), old = d.types[k]
                if types.isEmpty { return }
                d.types[k] = types[rng.below(types.count)].ast
                undo.append { d.types[k] = old }
            } else if let e = n.extra, !e.results.isEmpty {
                let old = e.results.removeLast()
                undo.append { e.results.append(old) }
            }
        }
    }

    func restore() { log = ""; while let u = undo.popLast() { u() } }
}

func graphMutants(_ t: Tests, _ library: StxTypeTable) {
    t.section("graph mutants")
    let count = getenv("SILLOAD_MUTANTS").flatMap { Int(String(cString: $0)) } ?? 40
    let trace = getenv("SILLOAD_TRACE") != nil
    var rng = TestRandom(seed: 0x9e_7215), steps: [String: Int] = [:], runs = 0, functions = 0
    for name in ["lib/silload/fixtures/module.sil", "lib/silload/fixtures/lowering.sil", "lib/silload/fixtures/shapes.sil", "lib/silload/fixtures/owned.sil", "lib/silload/fixtures/printing.sil",
                 "lib/siltext/fixtures/osize.sil", "lib/siltext/fixtures/onone.sil", "lib/siltext/fixtures/raw.sil", "lib/siltext/fixtures/upstream.sil"] {
        guard let text = t.readFile(name) else { continue }
        var items: [StxItem] = []
        let r = StxReader(library.ctx, text, mode: .printed)
        do { while let i = try r.next() { items.append(i) } } catch { t.check(false, "\(name) can be read", "\(error.message)"); continue }
        withLoader(library, items) { l in
            _ = l.load(items)
            mutate(l, name)
        }
    }
    @inline(never) func mutate(_ l: SldLoader, _ name: String) {
        let context = NsilContext(l.module)
        let lifetimes = l.module.stage == .Raw ? SldLifetimes.incomplete : .complete
        for f in Array(l.module.functions) where !f.blocks.isEmpty {
            if !sldVerify(f, context, lifetimes: lifetimes).isEmpty { continue }
            functions += 1
            host_guard_label("silload: \(name) @\(f.name.string)")
            let g = GraphMutator(l.module, f)
            for _ in 0 ..< count {
                runs += 1
                for _ in 0 ... rng.below(3) { g.change(&rng) }
                if trace { print("  \(name) @\(f.name.string):\(g.log)") }
                if let e = sldVerify(f, context, lifetimes: lifetimes).first { steps[e.step.name, default: 0] += 1 } else { steps["no error", default: 0] += 1 }
                g.restore()
            }
            for e in sldVerify(f, context, lifetimes: lifetimes) { t.check(false, "valid again: \(name) @\(f.name.string)", e.text) }
        }
    }
    print("  \(runs) mutants of \(functions) functions; " + steps.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
    for s in ["structure", "dominance", "types", "flow", "ownership", "vendored", "no error"] where count >= 40 { t.check(steps[s, default: 0] > 0, "mutants reach every step", s) }
}
