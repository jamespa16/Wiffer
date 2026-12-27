func libTests(_ t: Tests) {
    if let r = t.readFile(getenv("SILLOAD_RULES").map { String(cString: $0) } ?? "lib/silload/fixtures/rules.txt") {
        ruleBook = RuleBook(r)
        t.check(ruleBook != nil, "the rules can be read")
    }
    if let p = getenv("SILLOAD_FILES") { loadFiles(t, String(cString: p)); reportRules(); return }
    if let p = getenv("SILLOAD_CORPUS") { corpus(t, String(cString: p)); reportRules(); return }
    guard let text = t.readFile("lib/silload/fixtures/Swift.decls") else { return }
    let ctx = StxContext(), library = stdlibTypes(ctx, text)
    if let p = getenv("SILLOAD_LIB"), let full = hostReadFile(String(cString: p)) { trimmedHeader(t, ctx, library, full) }
    fixtures(t, library)
    finishRules(t, "module.sil and lowering.sil", bodies: 176, instructions: 3_230)
    loadCases(t, library)
    accessCases(t, library)
    rawLayoutCases(t, library)
    boxCases(t, library)
    unprintedCases(t, library)
    errorCases(t, library)
    declarationCases(t, library)
    primaryTypes(t, library)
    invalidFunctions(t, library)
    compatibleFunctions(t, library)
    memoryLifetimes(t, library)
    brokenGraphs(t, library)
    graphMutants(t, library)
    upstreamTests(t, text)
    finishRules(t, "upstream's tests", bodies: 8_722, instructions: 84_354)
    fuzz(t, text)
}

func load(_ library: StxTypeTable, _ sil: String, prepare: (SldLoader) -> Void = { _ in }, _ body: (SldLoader, [SldError]) -> Void) {
    let r = StxReader(library.ctx, Array(sil.utf8), mode: .source)
    var items: [StxItem] = []
    do { while let i = try r.next() { items.append(i) } } catch { print("  siltext: \(error.message) at \(error.line)"); return }
    withLoader(library, items) { l in prepare(l); body(l, l.load(items)) }
}

/// The checked-in header says the same as the one that it was made from.
func trimmedHeader(_ t: Tests, _ ctx: StxContext, _ trimmed: StxTypeTable, _ full: [UInt8]) {
    t.section("Swift.decls")
    let whole = stdlibTypes(ctx, full)
    func text(_ d: StxTypeDecl) -> String {
        func list(_ l: [StxType]) -> String { l.map { ctx.text($0) }.joined(separator: ",") }
        func clause(_ c: StxType) -> String { list(ctx.elems(c).map { $0.type }) }
        var s = "\(ctx.string(d.path)) \(d.kind.rawValue) \(ctx.text(d.signature)):\(list(d.inherited)) where \(clause(d.requirements)) \(d.hasDeinit) \(d.isNoncopyable) \(d.hasRawLayout) \(d.alignment)"
        for a in d.associatedTypes { s += ";\(ctx.string(a.name)):\(list(a.inherited)) \(clause(a.requirements))" }
        for f in d.fields where !f.isStatic { s += ";\(ctx.string(f.name)):\(ctx.text(f.type)) \(f.isLet) \(f.ownership.rawValue)" }
        for c in d.cases { s += ";\(ctx.string(c.name))\(ctx.text(c.payload)) \(c.isIndirect)" }
        return s
    }
    t.equal(trimmed.decls.count, whole.decls.count, "declarations")
    t.equal(trimmed.conformances.count, whole.conformances.count, "conformances")
    var differ = 0
    for (a, b) in zip(trimmed.decls, whole.decls) where text(a) != text(b) {
        if differ < 3 { print("    \(text(a))\n    \(text(b))") }
        differ += 1
    }
    for (a, b) in zip(trimmed.conformances, whole.conformances) where a.type != b.type || a.protocol != b.protocol || a.requirements != b.requirements { differ += 1 }
    t.equal(differ, 0, "the same as in the whole header")
}

/// siltext's fixtures are a selection of items: types that only other parts of the header
/// declare are missing.
func fixtures(_ t: Tests, _ library: StxTypeTable) {
    t.section("fixtures")
    var all = LoadStats()
    for (name, loaded, equal) in [("onone", 28, 71), ("osize", 21, 58), ("raw", 14, 50), ("upstream", 152, 380), ("upstream-loc", 64, 0)] {
        guard let text = t.readFile("lib/siltext/fixtures/\(name).sil") else { continue }
        var s = LoadStats()
        loadFile(library, text, .printed, "siltext/" + name, &s, print: true)
        print("  \(name): \(s.loaded) of \(s.bodies) bodies, \(s.instructions) instructions, \(s.verified) verified, \(s.printed.equal) of \(s.printed.items) items print equal")
        if getenv("SILLOAD_VERBOSE") != nil { report(s) }
        t.equal(s.loaded, loaded, name + ": bodies that load")
        t.equal(s.printed.equal, equal, name + ": items that print equal")
        all.notLoaded += s.notLoaded
    }
    checkNotLoaded(t, all) { $0.hasPrefix("siltext/") }
    // module.swift, a whole program: swiftc -Onone -emit-silgen -wmo -parse-as-library
    // -module-name module -target x86_64-unknown-none-elf -enable-experimental-feature Embedded
    // printing.sil is what sil-opt makes of hand-written functions: an apply of a type with
    // `@dynamic_self`, opened types, `struct $NC ()`, debug variables with two transforms.
    // lowering.sil, from lowering.swift as module.sil from module.swift: functions in stored
    // properties and payloads, packs, `inout` and `consuming`, `partial_apply` of `@substituted`.
    // throwing.sil, from throwing.swift in the same way: typed errors where a type parameter is
    // declared, default values in a payload.
    // shapes.sil is written by hand from what the corpus has: a global that refers to a later
    // one, a result with labels, a type in a function, a use order inside a transform.
    // typed.sil and owned.sil are what sil-opt prints of the same functions, about `@moveOnly`
    // types and kinds of ownership, with -sil-print-types and with -sil-print-ownership.
    for name in ["module.sil", "printing.sil", "lowering.sil", "shapes.sil", "throwing.sil", "typed.sil", "owned.sil"] {
        guard let text = t.readFile("lib/silload/fixtures/" + name) else { continue }
        printedWith = name == "typed.sil" ? "types" : name == "owned.sil" ? "ownership" : ""
        defer { printedWith = "" }
        var s = LoadStats()
        loadFile(library, text, .printed, name, &s, print: true)
        t.equal(s.errors.count, 0, name + ": errors")
        t.equal(s.verified, s.bodies, name + ": verified")
        t.equal(s.printed.equal, s.printed.items, name + ": items print equal")
        if s.errors.count + s.printed.causes.count + s.verifier.count > 0 { report(s) }
    }
}

func loadCases(_ t: Tests, _ library: StxTypeTable) {
    t.section("a module")
    let sil = """
    sil_stage canonical
    import Builtin
    import Swift

    protocol Shape { associatedtype Unit : Equatable; func area() -> Int }
    struct Box<T> { var value: T; let id: Int }
    class Node { var next: Node?; weak var up: Node?; var size: Int { get } }
    class Leaf : Node { var kind: Kind }
    enum Kind { case none, some(Int), pair(Node, Int) }

    sil_global hidden [let] @limit : $Int = {
      %0 = integer_literal $Builtin.Int64, 7
      %initval = struct $Int (%0 : $Builtin.Int64)
    }
    sil_global hidden [let] @early : $@convention(thin) (Int) -> Int = {
      %initval = function_ref @callee : $@convention(thin) (Int) -> Int
    }

    sil @callee : $(Int) -> Int
    sil @generic : $@convention(thin) <T where T : Shape> (@in_guaranteed T) -> Bool

    sil [ossa] [noinline] @phis : $@convention(thin) (@guaranteed Leaf, Builtin.Int1) -> () {
    bb0(%0 : @guaranteed $Leaf, %1 : $Builtin.Int1):
      %2 = upcast %0 : $Leaf to $Node
      %3 = begin_borrow %2 : $Node
      %4 = begin_borrow %3 : $Node
      cond_br %1, bb1, bb2
    bb1:
      br bb3(%3 : $Node, %4 : $Node)
    bb2:
      br bb3(%3 : $Node, %4 : $Node)
    bb3(%8 : @guaranteed $Node, %9 : @reborrow $Node):
      %10 = borrowed %9 : $Node from (%8 : $Node)
      %11 = borrowed %8 : $Node from (%0 : $Leaf)
      end_borrow %10 : $Node
      end_borrow %11 : $Node
      %14 = tuple ()
      return %14 : $()
    }

    sil @fields : $@convention(thin) (@guaranteed Leaf, @in_guaranteed Box<Kind>) -> Int {
    bb0(%0 : $Leaf, %1 : $*Box<Kind>):
      %2 = ref_element_addr %0 : $Leaf, #Leaf.kind
      %3 = struct_element_addr %1 : $*Box<Kind>, #Box.value
      copy_addr %3 to %2 : $*Kind
      %5 = load %2 : $*Kind
      switch_enum %5 : $Kind, case #Kind.some!enumelt: bb1, default bb2
    bb1(%7 : $Int):
      %8 = function_ref @callee : $@convention(thin) (Int) -> Int
      %9 = apply %8(%7) : $@convention(thin) (Int) -> Int
      br bb5(%9)
    bb2:
      cond_br undef, bb3, bb4
    bb3:
      unreachable
    bb4:
      %14 = global_addr @limit : $*Int
      %15 = load %14 : $*Int
      br bb5(%15)
    bb5(%17 : $Int):
      return %17 : $Int
    }
    """
    load(library, sil) { l, errors in
        let all = SldPrinter(l).text(), names = Array(l.module.functions).map { $0.name.string }
        t.equal(names, ["callee", "generic", "phis", "fields"], "functions are in the order of the text, though a global refers to one")
        t.check(contains(all, "%initval = function_ref @callee : $@convention(thin) (Int) -> Int"), "the initialiser is printed")
        for e in errors + l.problems { t.check(false, "loads", "\(l.ctx.string(e.item)) %\(e.instruction): \(e.message)") }
        t.equal(l.unknownTypes.count, 0, "every type is known")
        guard let f = l.module.function(named: "fields" as String), let g = l.module.function(named: "phis" as String) else { t.check(false, "functions"); return }
        t.equal(Array(f.blocks).count, 6, "blocks")
        do {      // nothing may hold the instructions when the body goes
            let insts = Array(f.instructions)
            t.equal(insts.count, 14, "instructions")
            if let r = insts.first as? RefElementAddrInst {
                t.equal(r.fieldIndex, 2, "a superclass's fields come first")
                t.equal(nsilDescribe(r.type.bridged), "$*Kind", "its type")
                t.equal(Array(r.uses).count, 2, "its uses")
                t.check(!r.type.isTrivial(in: f), "an enum with a class in it is not trivial")
            } else { t.check(false, "ref_element_addr") }
        }
        let phi = Array(g.blocks)[3].arguments[0]
        t.check(Phi(phi)?.isReborrow == true, "@reborrow is added")
        t.check(phi.ownership == .guaranteed, "ownership")
        t.check(g.hasOwnership && !f.hasOwnership, "[ossa]")
        let written = Array(g.blocks)[3].arguments[1]
        t.check(Phi(written)?.isReborrow == true && written.ownership == .guaranteed, "@reborrow without @guaranteed")
        let context = NsilContext(l.module)
        for h in [f, g] { for e in sldVerify(h, context) { t.check(false, "valid", e.text) } }
        l.module.eraseBody(f)
        t.check(f.blocks.isEmpty, "a body can go again")
    }
}

/// A type is no more visible than what it is in, and its members are as visible as it.
func accessCases(_ t: Tests, _ library: StxTypeTable) {
    t.section("access levels")
    load(library, """
    struct Outer { public struct Inner { var x: Int } }
    @_alignment(16) public struct Seen { private struct Hidden { var x: Int }; public struct Shown { var x: Int } }
    open class C { func m() }
    protocol P : C {}
    sil @f : $@convention(thin) (Outer.Inner, Seen.Hidden, Seen.Shown, @guaranteed C) -> () {
    bb0(%0 : $Outer.Inner, %1 : $Seen.Hidden, %2 : $Seen.Shown, %3 : $C):
      %4 = class_method %3 : $C, #C.m : (C) -> () -> (), $@convention(method) (@guaranteed C) -> ()
      %5 = apply %4(%3) : $@convention(method) (@guaranteed C) -> ()
      %6 = tuple ()
      return %6 : $()
    }
    """) { l, errors in
        for e in errors { t.check(false, "loads", e.message) }
        guard let f = l.module.function(named: "f" as String) else { t.check(false, "f"); return }
        var got = f.arguments.map { "\($0.type.nominal!.nsilAccess.rawValue)" }.joined(separator: " ")
        for i in f.instructions { if let m = i as? ClassMethodInst { got += " \(m.member.decl.nsilAccess.rawValue)" } }
        t.equal(got, "2 1 4 5 5", "Outer.Inner, Seen.Hidden, Seen.Shown, C, C.m")
        let p = try? l.nominalDecl(l.ctx.internType(.name, name: l.ctx.intern("P"))) as? ProtocolDecl
        t.check(p?.requiresClass == true, "only subclasses of C conform to P")
        t.check(l.module.declares(f.arguments[0].type.nominal!), "declared here")
        let seen = try? l.nominalDecl(l.ctx.internType(.name, name: l.ctx.intern("Seen")))
        t.equal(seen?.nsilAlignment ?? -1, 16, "@_alignment")
        t.equal(f.arguments[2].type.nominal!.nsilAlignment, 0, "none")
    }
}

/// Storage without fields is like a type that depends on the parameters.
func rawLayoutCases(_ t: Tests, _ library: StxTypeTable) {
    t.section("@_rawLayout")
    load(library, """
    protocol Rep { associatedtype AtomicRep }
    struct Word { var x: Int }
    struct Num : Rep { typealias AtomicRep = Word; var n: Int }
    @_rawLayout(like: Value.AtomicRep) struct Atomic<Value> : ~Copyable where Value : Rep {}
    @_rawLayout(likeArrayOf: T, count: N, movesAsLike) struct Several<T, let N : Int> : ~Copyable {}
    @_rawLayout(size: 12, alignment: 4) struct Twelve : ~Copyable {}
    sil @f : $@convention(thin) (@in_guaranteed Atomic<Num>, @in_guaranteed Several<Int, 3>, @in_guaranteed Twelve) -> () {
    bb0(%0 : $*Atomic<Num>, %1 : $*Several<Int, 3>, %2 : $*Twelve):
      %3 = tuple ()
      return %3 : $()
    }
    """) { l, errors in
        for e in errors { t.check(false, "loads", e.message) }
        guard let f = l.module.function(named: "f" as String) else { t.check(false, "f"); return }
        let got = f.arguments.map { a -> String in
            let r = a.type.nominal!.nsilRawLayout!
            return "\(r.size) \(r.alignment) \(a.type.rawLayoutSubstitutedLikeType?.description ?? "-") \(a.type.rawLayoutSubstitutedCountType?.description ?? "-") \(r.movesAsLike)"
        }
        t.equal(got.joined(separator: "; "), "0 0 Word - false; 0 0 Int 3 true; 12 4 - - false", "what they are like")
        t.check(l.problems.isEmpty, "problems", l.problems.first?.message ?? "")
    }
}

/// A box in a method with parameters of its own has a list for each depth.
func boxCases(_ t: Tests, _ library: StxTypeTable) {
    t.section("boxes")
    load(library, """
    struct S<T> { func m<U>(_ u: U) }
    sil [ossa] @f : $@convention(method) <T><U> (@in_guaranteed U, S<T>) -> () {
    bb0(%0 : $*U, %1 : $S<T>):
      %2 = alloc_box $<τ_0_0><τ_1_0> { var τ_1_0 } <T, U>, var, name "u"
      %3 = project_box %2 : $<τ_0_0><τ_1_0> { var τ_1_0 } <T, U>, 0
      copy_addr %0 to [init] %3 : $*U
      destroy_value %2 : $<τ_0_0><τ_1_0> { var τ_1_0 } <T, U>
      %6 = tuple ()
      return %6 : $()
    }
    """) { l, errors in
        for e in errors { t.check(false, "loads", e.message) }
        guard let f = l.module.function(named: "f" as String) else { t.check(false, "f"); return }
        let p = Array(f.instructions).compactMap { $0 as? ProjectBoxInst }.first
        t.check(p?.type == f.arguments[0].type, "the field has the caller's type")
        t.check(contains(SldPrinter(l).text(), "alloc_box $<τ_0_0><τ_1_0> { var τ_1_0 } <T, U>, var, name \"u\""), "printed")
    }
}

/// What upstream's text leaves out: a requirement's labels, and that variables have declarations.
func unprintedCases(_ t: Tests, _ library: StxTypeTable) {
    t.section("labels and variables")
    func sil(_ n: String) -> String {
        """
        sil @\(n) : $@convention(thin) <T where T : BinaryInteger> (@inout T) -> () {
        bb0(%0 : $*T):
          debug_value %0, var, name "x"
          debug_value %0, let, name "x"
          %3 = witness_method $T, #BinaryInteger.init!allocator!labels.truncatingIfNeeded : <Self where Self : BinaryInteger><T where T : BinaryInteger> (Self.Type) -> (T) -> Self : $@convention(witness_method: BinaryInteger) <τ_0_0 where τ_0_0 : BinaryInteger><τ_1_0 where τ_1_0 : BinaryInteger> (@in τ_1_0, @thick τ_0_0.Type) -> @out τ_0_0
          %4 = witness_method $T, #BinaryInteger.init!allocator!labels._ : <Self where Self : BinaryInteger><T where T : BinaryInteger> (Self.Type) -> (T) -> Self : $@convention(witness_method: BinaryInteger) <τ_0_0 where τ_0_0 : BinaryInteger><τ_1_0 where τ_1_0 : BinaryInteger> (@in τ_1_0, @thick τ_0_0.Type) -> @out τ_0_0
          %5 = tuple ()
          return %5
        }
        """
    }
    for declares in [false, true] {
        load(library, sil("f"), prepare: { $0.declaresVariables = declares }) { l, errors in
            for e in errors { t.check(false, "loads", e.message) }
            guard let f = l.module.function(named: "f" as String) else { t.check(false, "f"); return }
            let i = Array(f.instructions), d = i.compactMap { ($0 as? DebugValueInst)?.varDecl }, w = i.compactMap { $0 as? WitnessMethodInst }
            t.equal(d.map { "\($0.isLet ? "let" : "var") \($0.nsilNameIdentifier.description)" }.joined(separator: ", "), declares ? "var x, let x" : "", "declarations")
            t.equal(w.map { $0.member.decl.nsilFullName.description }.joined(separator: ", "), "init(truncatingIfNeeded:), init(_:)", "labels")
            t.check(!contains(SldPrinter(l).text(), "labels"), "the printer doesn't write them")
        }
    }
}

func errorCases(_ t: Tests, _ library: StxTypeTable) {
    t.section("errors")
    let start = "struct S { var x: Int }\nenum E { case a(Int), b }\nclass C {}\nprotocol P {}\nsil @f : $@convention(thin) (Int) -> Int\nsil @g : $@convention(thin) <T where T : P> (@in T) -> ()\n"
    func body(_ s: String, _ type: String = "() -> ()", _ args: String = "") -> String {
        start + "sil @test : $@convention(thin) \(type) {\nbb0\(args):\n  \(s)\n  unreachable\n}\n"
    }
    let cases: [(String, String)] = [
        (body("%1 = struct_extract %0 : $S, #S.y", "(S) -> ()", "(%0 : $S)"), "%1 struct_extract: no field #S.y in $S"),
        (body("%1 = struct_extract %0 : $C, #S.x", "(S) -> ()", "(%0 : $S)"), "%1 struct_extract: %0 is $S, not $C"),
        (body("%1 = struct_extract %0 : $E, #S.x", "(E) -> ()", "(%0 : $E)"), "%1 struct_extract: no field #S.x in $E"),
        (body("%1 = struct $S (%0 : $Int, %0 : $Int)", "(Int) -> ()", "(%0 : $Int)"), "%1 struct: 2 values for the 1 fields of $S"),
        (body("%1 = struct $S ()"), "%0 struct: 0 values for the 1 fields of $S"),
        // A local type: the text names it, but doesn't say what is in it.
        ("struct Local {\n  init(x: Int)\n}\n" + body("%1 = struct $Local (%0 : $Int)", "(Int) -> ()", "(%0 : $Int)"), "%1 struct: 1 values for the 0 fields of $Local: the layout of the type is not known"),
        (body("%1 = unchecked_enum_data %0 : $E, #E.b!enumelt", "(E) -> ()", "(%0 : $E)"), "%1 unchecked_enum_data: the case has no payload"),
        (body("%1 = enum $E, #E.c!enumelt"), "%0 enum: no case #E.c!enumelt"),
        (body("%1 = load %0 : $S", "(S) -> ()", "(%0 : $S)"), "%1 load: the operand is not an address"),
        (body("%2 = tuple_extract %0 : $(Int, Int), 2", "((Int, Int)) -> ()", "(%0 : $Int, %1 : $Int)"), "the entry block has 2 arguments, the type 1"),
        (body("%1 = function_ref @f : $@convention(thin) () -> ()"), "%0 function_ref: @f has type @convention(thin) (Int) -> Int, not @convention(thin) () -> ()"),
        (body("%1 = function_ref @f : $@convention(thin) (Int) -> Int\n  %2 = apply %1() : $@convention(thin) (Int) -> Int"), "%1 apply: 0 arguments for 1 parameters"),
        (body("%1 = function_ref @g : $@convention(thin) <T where T : P> (@in T) -> ()\n  %2 = apply %1(%0) : $@convention(thin) <T where T : P> (@in T) -> ()", "(@in Int) -> ()", "(%0 : $*Int)"),
         "%2 apply: 0 substitutions for 1 parameters"),
        (body("%1 = pointer_to_address %0 to $Int", "(Builtin.RawPointer) -> ()", "(%0 : $Builtin.RawPointer)"), "%1 pointer_to_address: the result is not an address"),
        (body("%1 = global_addr @none : $*Int"), ""),
        (body("alloc_global @none"), "%0 alloc_global: unknown global @none"),
        (body("%1 = tuple ()", "(Int) -> ()", "(%0 : $Bool)"), "argument 0 is $Bool, not $Int"),
        (start + "sil @f : $@convention(thin) () -> ()\n", "@f has type @convention(thin) (Int) -> Int, not @convention(thin) () -> ()"),
        (start + "sil @f : $@convention(thin) (Int) -> Int\n", "two functions with this name"),
        (start + "sil @h : $Int\n", "not a function type: Int"),
    ]
    for (sil, want) in cases {
        load(library, sil) { l, errors in
            var got = ""
            if let e = errors.first { got = (e.instruction >= 0 ? "%\(e.instruction) " : "") + e.message }
            t.equal(got, want, "error")
            t.check(errors.count <= 1, "one error")
        }
    }
}

/// Bodies that upstream's own sil-opt rejects as well: tests of passes that repair them, run
/// with -sil-disable-input-verify, or older than the check. Many forget a value or a stack
/// allocation on purpose.
let upstreamRejects: [(file: String, functions: [String])] = [
    ("accesspath_uses_ossa.sil", ["testRootPhiCycle"]),
    ("address_lowering_preprocessed.sil", ["destroy_before_copy_in_use_list"]),
    ("borrowed_from_updater.sil", ["introducer_identity", "introducer_trivial", "introducer_revisit_reborrow", "introducer_multiple_borrow", "testSelfIntroducer", "testEnclosingRevisitReborrow", "testLoadBorrow", "testTwoLevels", "testTwoLevelsWithPair", "testTwoLevelReborrow", "test_borrow_accessor", "forwarding_phi1"]),
    ("break_infinite_loops_unit.sil", ["simple_infinite_loop", "loop_with_phi", "more_complex_cfg", "two_infinite_loops", "nested_infinite_loop"]),
    ("copy-sinking.sil", ["sink_copies_of_guaranteed_phi"]),
    ("cse_ossa.sil", ["cse_open_existential_ref_blockarg_implicit_borrow"]),
    ("cyclic_entry.sil", ["patatino"]),
    ("dead_code_elimination_nontrivial_ossa.sil", ["dce_dead_guaranteedphi"]),
    ("lifetime_resolution_block_order.sil", ["storage_laid_out_after_load"]),
    ("lifetime_resolution_remove_silgen_lifetimes.sil", ["test_move_value_load_copy_nonlexical", "test_move_value_load_copy_lexical"]),
    ("lifetime_resolution_storage_unit.sil", ["cpa_indirect_in_apply_is_take", "cpa_indirect_in_apply_is_take_twice", "cpa_indirect_in_apply_is_take_twice_nc", "cpa_loop_reinit_is_take", "cpa_field_take_then_whole"]),
    ("lifetime_resolution_resolve_markdep.sil", ["test_markdep_escaping_interior_consume"]),
    ("lifetime_resolution_resolve_unit_xfail.sil", ["test_two_consumes_one_instruction"]),
    ("lifetime_resolution_resolve_unit.sil", ["test_copy_before_interior_consume", "test_copy_before_interior_consume_noncopyable", "test_use_before_final_consume", "test_hoist_destroy_across_branch", "test_copy_and_hoist_across_branch", "test_hoist_into_dead_end", "test_consume_inside_loop", "test_copy_before_assign", "test_hoist_destroy_across_assign_branch", "test_deinit_barrier_forces_boundary_consume_copy", "test_lexical_hoist_across_branch_with_barrier", "test_lexical_hoist_join_point_barrier", "test_use_before_branch_consume", "test_interior_destroy", "test_borrow_scope_then_consume", "test_consume_one_path_no_use", "test_lexical_barrier_below_consume", "test_lexical_barrier_below_consume_branch"]),
    ("lifetime-completion-unit.sil", ["lexicalOwnedArg", "enumTest_no_destroy", "argTest", "testLexicalLifetimeCompletion", "testPartialApplyStack1", "project_box_deadend", "project_box_owned", "alloc_box", "begin_apply", "test_borrowed_from", "test_borrowed_from2", "test_borrowed_from3", "load_borrow_of_store_borrow_1", "load_borrow_1", "load_borrow_of_begin_access", "testInteriorMarkDepNonEscAddressValue", "testOwnedMarkDepNonEscAddressValue", "test_borrow_accessor1", "test_borrow_accessor2", "unchecked_ownership_conversion", "unchecked_ownership_conversion_with_ends"]),
    ("ossa_lifetime_completion.sil", ["eagerConsumeOwnedArg", "lexicalOwnedArg", "enumTest", "enumTest_no_destroy", "argTest", "testLexicalLifetimeCompletion", "testPartialApplyStack1", "availability_boundary_1", "availability_boundary_2_after_loop", "availability_boundary_3_after_loop", "project_box_owned", "alloc_box", "begin_apply", "load_borrow_of_store_borrow_1", "load_borrow_1", "load_borrow_of_begin_access", "testOwnedMarkDepNonEscAddressValue", "test_borrow_accessor2"]),
    ("predictable_memopt.sil", ["diamond_test_6"]),
    ("sil_verify_all_triggers_verifier_without_asserts.sil", ["leaky_code"]),
    ("silgen_cleanup_complete_ossa.sil", ["testCompleteOSSALifetimes", "store_borrow", "unreachable_def", "unreachable_def_2"]),
    ("simplify_cfg_args_ossa.sil", ["simplify_switch_dont_include_args_nested", "simplify_switch_wrong_args"]),
    ("simplify_cfg_ossa_switch_enum.sil", ["test_simplify_switch_enum_unreachable4"]),
    ("simplify_cfg_ossa.sil", ["test_dead_block", "elim_trampoline_loop", "dead_loop", "dont_thread_throw_block", "dont_hang"]),
    ("simplify_cfg_stress_ossa.sil", ["testit"]),
    ("ssa-updater.sil", ["reuse_phi_arg1", "reuse_phi_arg2"]),
    ("stack-nesting-lowered.sil", ["test_mark_alloc_pack_metadata_non_nested"]),
    ("stack-nesting.sil", ["test_simple", "test_flow", "test_simple_dead", "test_flow_dead", "test_flow_dead_2", "test_merge_alloc", "test_merge_dealloc", "test_merge_alloc_dead_end_loop", "test_simple_non_nested", "test_async_let_non_nested", "test_two_async_lets", "test_cancellation_non_nested", "test_priority_non_nested", "test_mark_partial_apply_non_nested", "test_mark_alloc_ref_non_nested", "test_mark_alloc_ref_dynamic_non_nested", "test_task_local_non_nested", "test_deadline_non_nested", "test_pending_async_let"]),
    ("stack_nesting.sil", ["begin_apply_fixup"]),
]

/// Bodies that only we reject.
let onlyOursRejects: [(file: String, function: String, why: String)] = [
    // sil-opt doesn't read these two files at all.
    ("address_lowering_borrowed_switch_enum.sil", "resilient_switch_opaque_payload", "library evolution: there may be a case that the switch doesn't name"),
    ("address_lowering_borrowed_switch_enum.sil", "resilient_switch_in_loop", "the same"),
    ("address_lowering_borrowed_switch_enum.sil", "resilient_switch_noncopyable", "the same"),
    ("resilience_and_stack_promotion.sil", "promote_non_resilient", "a class of another module"),
    ("resilience_and_stack_promotion.sil", "dont_promote_resilient", "the same"),
    // sil-opt accepts these.
    ("cse_ossa_nontrivial.sil", "test_rauwfailsandthensucceeds", "the macOS library's array buffer has other fields than ours"),
    ("global_property_opt_objc.sil", "test_unknown_init", "the same"),
    ("escape_effects.sil", "borrow_accessor2", "returns a Wrapper for a Klass; upstream doesn't check return_borrow"),
    ("sil_combine_apply_unit.sil", "convert_function__to_optional__owned_as_guaranteed__1", "the file is the module Swift with an Optional of its own, which is just an enum here"),
    ("sil_combine_apply_unit.sil", "convert_function__to_optional__owned_as_guaranteed__2", "the same"),
    ("sil_combine_apply_unit.sil", "convert_function__to_optional__owned_as_guaranteed__3", "the same"),
    ("sil_combine_apply_unit.sil", "convert_function__to_optional__owned_as_guaranteed__4", "the same"),
]

func upstreamTests(_ t: Tests, _ text: [UInt8]) {
    t.section("vendor/swift-tests/SILOptimizer")
    var s = LoadStats()
    let files = hostLines("find vendor/swift-tests/SILOptimizer -name '*.sil' | sort")
    var ctx = StxContext(), library = stdlibTypes(ctx, text)
    for (i, p) in files.enumerated() {
        if i % 100 == 99 { ctx = StxContext(); library = stdlibTypes(ctx, text) }
        guard let sil = t.readFile(p) else { continue }
        let name = String(p.split(separator: "/").last!)
        host_guard_label("silload: \(name)")
        loadFile(library, sil, .source, name, &s)
    }
    report(s)
    t.check(s.files >= 714, "all 714 files are there", "\(s.files)")
    t.equal(s.clean, 690, "files without errors")
    t.equal(s.loaded, 10_415, "bodies loaded")
    checkNotLoaded(t, s) { $0.hasSuffix(".sil") }
    let expected = Set(upstreamRejects.flatMap { x in x.functions.map { "\(x.file) \($0)" } } + onlyOursRejects.map { "\($0.file) \($0.function)" })
    for r in s.rejected where !expected.contains(r) { t.check(false, "the verifier accepts \(r)") }
    for r in expected.subtracting(s.rejected).sorted() { t.check(false, "the verifier rejects \(r)") }
    t.equal(s.verified + s.rejected.count, s.loaded, "verified")
}

/// Mutants: nothing in the text may trap the loader.
func fuzz(_ t: Tests, _ text: [UInt8]) {
    t.section("mutants")
    var seeds: [[UInt8]] = []
    for name in ["handwritten.sil", "upstream.sil", "raw.sil", "onone.sil"] {
        guard let sil = t.readFile("lib/siltext/fixtures/" + name) else { continue }
        seeds += silSeeds(sil).prefix(400)
    }
    var ctx = StxContext(), library = stdlibTypes(ctx, text), runs = 0, loaded = 0, parsed = 0
    func run(_ m: [UInt8]) {
        runs += 1
        if ctx.nameCount > 60_000 || runs % 2000 == 0 { ctx = StxContext(); library = stdlibTypes(ctx, text) }
        var limits = StxLimits()
        limits.itemBytes = 1 << 20; limits.instructions = 10_000
        let r = StxReader(ctx, m, mode: .source, limits: limits)
        var items: [StxItem] = []
        do { while let i = try r.next() { items.append(i) } } catch {}
        if items.isEmpty { return }
        parsed += 1
        withLoader(library, items) { l in if l.load(items).isEmpty && l.problems.isEmpty { loaded += 1 }; _ = SldPrinter(l).text(debugInfo: true) }
    }
    t.fuzz("bytes", seeds: seeds, iterations: 6_000) { run($0) }
    // Most of these parse: a word or number in place of another of the same seed.
    var rng = TestRandom(seed: 0x51_10ad)
    for _ in 0 ..< 12_000 {
        let m = swapWords(seeds[rng.below(seeds.count)], &rng)
        run(m)
    }
    print("  \(seeds.count) seeds, \(runs) inputs, \(parsed) with items, \(loaded) load without errors")
}

/// The items of a file as texts, the declarations in front of each function that needs them
/// left out: unknown types are one more thing to survive.
func silSeeds(_ sil: [UInt8]) -> [[UInt8]] {
    var out: [[UInt8]] = [], from = 0, i = 0
    while i + 2 < sil.count {
        if sil[i] == 10 && sil[i + 1] == 10 {
            if i - from > 40 && i - from < 6000 { out.append(Array(sil[from ..< i]) + [10]) }
            from = i + 2
        }
        i += 1
    }
    return out
}

func swapWords(_ s: [UInt8], _ rng: inout TestRandom) -> [UInt8] {
    var words: [Range<Int>] = [], i = 0
    func isWord(_ c: UInt8) -> Bool { c >= 0x30 && c <= 0x39 || c >= 0x41 && c <= 0x5a || c >= 0x61 && c <= 0x7a || c == 0x5f || c >= 0x80 }
    while i < s.count {
        let from = i
        if s[i] == 0x25 || s[i] == 0x24 || s[i] == 0x40 { i += 1 }
        while i < s.count && isWord(s[i]) { i += 1 }
        if i > from { words.append(from ..< i) } else { i += 1 }
    }
    if words.isEmpty { return s }
    var out = s
    for _ in 0 ... rng.below(2) {
        let a = words[rng.below(words.count)]
        var b = words[rng.below(words.count)]
        // Usually one of the same kind.
        for _ in 0 ..< 20 where s[a.lowerBound] != s[b.lowerBound] { b = words[rng.below(words.count)] }
        if a.upperBound <= out.count { out.replaceSubrange(a, with: s[b]) }
    }
    return out
}
