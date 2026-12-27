// Passes of the diagnostic pipeline (sopt_mand_*.swift) on modules in SIL text, where upstream's
// files can't be read here or don't say. What comes out is what sil-opt makes of the same text;
// for the linker, what swiftc has after it.

/// `prepare` gets the module before the passes, to add what the text doesn't say. Locations are lines.
func stMandatory(_ t: Tests, _ library: StxTypeTable, _ sil: String, _ passes: [String], bodies: String? = nil,
                 _ change: (inout SoptOptions) -> () = { _ in }, prepare: (SldLoader) -> () = { _ in }, _ body: (SldLoader) -> ()) {
    var items: [StxItem] = []
    let reader = StxReader(library.ctx, Array(sil.utf8), mode: .source)
    reader.recordsLines = true
    do { while let i = try reader.next() { items.append(i) } } catch { t.check(false, passes.first ?? "no pass", "line \(error.line): \(error.message)"); return }
    var run = StUpstreamRun("", line: 0, [], nil)
    run.reason = nil
    run.wholeModule = true
    run.features = [.Embedded]
    run.declarationLines = reader.declarationLines
    change(&run.options)
    stLoadAll(library, items, run) { l, errors in
        for e in errors { t.check(false, passes.first ?? "no pass", e.message) }
        let m = SoptPassManager(l.module, run.options), other = bodies.map { StLibrary(Array($0.utf8)) }
        other?.attach(m, l)
        m.watchesCalls = true
        defer { other?.detach() }
        prepare(l)
        if passes == ["@onone"] { _ = m.run(pipelines: SoptPipelines.diagnostic(optimizing: false)) }
        else { t.equal(m.run(named: passes), [], "passes") }
        for e in other?.errors ?? [] { t.check(false, passes.first ?? "no pass", e) }
        m.verifyModule()
        for e in m.errors { t.check(false, e.pass, e.message) }
        for e in m.lostCalls { t.check(false, e.pass, "lost a call of @\(e.callee) in @\(e.caller)") }
        body(l)
    }
}

/// The names of a function's instructions, `|` before each block.
func stShape(_ bodies: [String: String], _ name: String) -> String {
    var r: [String] = []
    for l in (bodies[name] ?? "").split(separator: "\n").dropFirst() {
        let words = l.split(separator: " ")
        guard let w = words.first, w != "}" else { continue }
        r.append(w.hasPrefix("bb") ? "|" : String(words.count > 2 && words[1] == "=" ? words[2] : w))
    }
    return r.joined(separator: " ")
}

func stTestMandatory(_ t: Tests) {
    stTestInitialization(t)
    stTestFolding(t)
    stTestAccessesAndLifetimes(t)
    stTestCapturesAndExclusivity(t)
    stTestNoncopyable(t)
    guard let header = t.readFile("lib/silload/fixtures/Swift.decls") else { return }
    let library = StxTypeTable(StxContext())
    library.add(header); library.addShims(); library.endLibrary()
    stTestKeyPaths(t, library)
    stTestKeyPathAccess(t, library)
    stTestOnDemand(t, library)

    t.section("closures get their lifetime")
    let use = "sil @use : $@convention(thin) (@guaranteed @noescape @callee_guaranteed () -> ()) -> ()\n"
    let twice = """
      %f = function_ref @use : $@convention(thin) (@guaranteed @noescape @callee_guaranteed () -> ()) -> ()
      %5 = apply %f(%4) : $@convention(thin) (@guaranteed @noescape @callee_guaranteed () -> ()) -> ()
      %6 = apply %f(%4) : $@convention(thin) (@guaranteed @noescape @callee_guaranteed () -> ()) -> ()
      destroy_value %4
    """
    stMandatory(t, library, """
    import Builtin
    import Swift
    class K {}
    \(use)
    sil @body : $@convention(thin) (@guaranteed K, @inout_aliasable Int) -> ()
    sil [ossa] @in_loop : $@convention(thin) (@owned @callee_guaranteed () -> ()) -> () {
    bb0(%1 : @owned $@callee_guaranteed () -> ()):
      br bb1
    bb1:
      %3 = copy_value %1
      %4 = convert_escape_to_noescape [not_guaranteed] %3 : $@callee_guaranteed () -> () to $@noescape @callee_guaranteed () -> ()
      destroy_value %3
    \(twice)
      cond_br undef, bb2, bb3
    bb2:
      br bb1
    bb3:
      destroy_value %1
      %r = tuple ()
      return %r
    }
    sil [ossa] @in_entry : $@convention(thin) (@guaranteed @callee_guaranteed () -> ()) -> () {
    bb0(%1 : @guaranteed $@callee_guaranteed () -> ()):
      %3 = copy_value %1
      %4 = convert_escape_to_noescape [not_guaranteed] %3 : $@callee_guaranteed () -> () to $@noescape @callee_guaranteed () -> ()
      destroy_value %3
    \(twice)
      cond_br undef, bb2, bb3
    bb2:
      unreachable
    bb3:
      %r = tuple ()
      return %r
    }
    sil [ossa] @on_stack : $@convention(thin) (@owned K, @inout Int) -> () {
    bb0(%0 : @owned $K, %1 : $*Int):
      %2 = function_ref @body : $@convention(thin) (@guaranteed K, @inout_aliasable Int) -> ()
      %3 = copy_value %0
      %4 = partial_apply [callee_guaranteed] %2(%3, %1) : $@convention(thin) (@guaranteed K, @inout_aliasable Int) -> ()
      %5 = convert_escape_to_noescape [not_guaranteed] %4 : $@callee_guaranteed () -> () to $@noescape @callee_guaranteed () -> ()
      destroy_value %4
      %f = function_ref @use : $@convention(thin) (@guaranteed @noescape @callee_guaranteed () -> ()) -> ()
      %6 = apply %f(%5) : $@convention(thin) (@guaranteed @noescape @callee_guaranteed () -> ()) -> ()
      destroy_value %5
      destroy_value %0
      %r = tuple ()
      return %r
    }
    sil @closure : $@convention(thin) () -> ()
    sil [ossa] @on_one_way : $@convention(thin) (@guaranteed @noescape @callee_guaranteed () -> ()) -> () {
    bb0(%0 : @guaranteed $@noescape @callee_guaranteed () -> ()):
      %2 = function_ref @closure : $@convention(thin) () -> ()
      %3 = thin_to_thick_function %2 : $@convention(thin) () -> () to $@callee_guaranteed () -> ()
      cond_br undef, bb1, bb2
    bb1:
      %5 = copy_value %0 : $@noescape @callee_guaranteed () -> ()
      br bb3(%5)
    bb2:
      %7 = convert_escape_to_noescape [not_guaranteed] %3 : $@callee_guaranteed () -> () to $@noescape @callee_guaranteed () -> ()
      br bb3(%7)
    bb3(%9 : @owned $@noescape @callee_guaranteed () -> ()):
      %10 = apply %9() : $@noescape @callee_guaranteed () -> ()
      destroy_value %9
      %r = tuple ()
      return %r
    }
    """, ["closure-lifetime-fixup"]) { l in
        let b = stBodies(l, ["in_loop", "in_entry", "on_stack", "on_one_way"])
        t.equal(stShape(b, "in_loop"), "| enum begin_borrow br | borrowed copy_value copy_value end_borrow destroy_value convert_escape_to_noescape enum begin_borrow mark_dependence destroy_value function_ref apply apply destroy_value cond_br | br | destroy_value tuple end_borrow destroy_value return", "an optional has the copy")
        t.equal(stShape(b, "in_entry"), "| copy_value copy_value convert_escape_to_noescape destroy_value function_ref apply apply destroy_value cond_br | destroy_value unreachable | tuple destroy_value return", "a copy until the exits")
        t.equal(stShape(b, "on_stack"), "| function_ref copy_value begin_borrow partial_apply function_ref apply destroy_value end_borrow destroy_value destroy_value tuple return", "captures are borrowed")
        t.equal(stShape(b, "on_one_way"), "| enum begin_borrow function_ref thin_to_thick_function cond_br | copy_value br | copy_value end_borrow convert_escape_to_noescape enum begin_borrow mark_dependence br | borrowed apply destroy_value tuple end_borrow destroy_value return", "the optional is empty on the other way")
    }

    t.section("mandatory-linker")
    let other = """
    import Builtin
    import Swift
    sil_global public_external @table : $Int = {
      %0 = function_ref @in_table : $@convention(thin) () -> ()
      %1 = integer_literal $Builtin.Int64, 1
      %initval = struct $Int (%1)
    }
    sil shared [serialized] @shared : $@convention(thin) () -> () {
    bb0:
      %0 = function_ref @deeper : $@convention(thin) () -> ()
      %1 = apply %0() : $@convention(thin) () -> ()
      return %1
    }
    sil shared [serialized] @deeper : $@convention(thin) () -> () {
    bb0:
      %1 = tuple ()
      return %1
    }
    sil @public : $@convention(thin) () -> () {
    bb0:
      %0 = global_addr @table : $*Int
      %1 = tuple ()
      return %1
    }
    sil @in_table : $@convention(thin) () -> () {
    bb0:
      %1 = tuple ()
      return %1
    }
    sil @swift_runtime : $@convention(thin) () -> () {
    bb0:
      %1 = tuple ()
      return %1
    }
    """
    let main = """
    import Builtin
    import Swift
    sil shared [serialized] @shared : $@convention(thin) () -> ()
    sil @public : $@convention(thin) () -> ()
    sil @main : $@convention(thin) () -> () {
    bb0:
      %0 = function_ref @shared : $@convention(thin) () -> ()
      %1 = apply %0() : $@convention(thin) () -> ()
      %2 = function_ref @public : $@convention(thin) () -> ()
      %3 = apply %2() : $@convention(thin) () -> ()
      return %3
    }
    """
    func names(_ l: SldLoader) -> [String] { l.module.functions.filter { $0.isDefinition }.map { $0.name.string }.sorted { $0 < $1 } }
    stMandatory(t, library, main, ["mandatory-linker"], bodies: other) { l in
        t.equal(names(l), ["deeper", "main", "shared"], "shared functions")
    }
    stMandatory(t, library, main, ["mandatory-linker"], bodies: other, { $0.isEmbedded = true; $0.linkedFunctions = ["swift_runtime", "not_there"] }) { l in
        t.equal(names(l), ["deeper", "in_table", "main", "public", "shared", "swift_runtime"], "all that can be reached, and the runtime")
        t.equal(l.module.function(named: "swift_runtime")?.linkage == .public, true, "nothing removes the runtime")
    }
    func tableNames(_ l: SldLoader, _ isMeant: (BridgedLinkage) -> Bool) -> [String] {
        l.module.witnessTables.filter { isMeant($0.linkage) }.map { nsilDescribe($0.conformance.getType()) }.sorted { $0 < $1 }
    }
    // Another module's tables, of what goes into existentials: a struct, and a class that has the
    // conformance from two classes further up.
    let tables = """
    import Builtin
    import Swift
    protocol Counts { func count() -> Int }
    struct Cell : Counts { func count() -> Int }
    struct Other : Counts { func count() -> Int }
    class Base : Counts { func count() -> Int }
    class Middle : Base {}
    class Leaf : Middle {}
    sil shared @cell_count : $@convention(witness_method: Counts) (@in_guaranteed Cell) -> Int
    sil shared @other_count : $@convention(witness_method: Counts) (@in_guaranteed Other) -> Int
    sil shared @base_count : $@convention(witness_method: Counts) (@in_guaranteed Base) -> Int
    sil_witness_table public_external Cell: Counts module main {
      method #Counts.count: <Self where Self : Counts> (Self) -> () -> Int : @cell_count
    }
    sil_witness_table public_external Other: Counts module main {
      method #Counts.count: <Self where Self : Counts> (Self) -> () -> Int : @other_count
    }
    sil_witness_table public_external Base: Counts module main {
      method #Counts.count: <Self where Self : Counts> (Self) -> () -> Int : @base_count
    }
    sil @cell : $@convention(thin) (Cell) -> @out any Counts {
    bb0(%0 : $*any Counts, %1 : $Cell):
      %2 = init_existential_addr %0 : $*any Counts, $Cell
      store %1 to %2 : $*Cell
      %4 = tuple ()
      return %4 : $()
    }
    sil @leaf : $@convention(thin) (@owned Leaf) -> @out any Counts {
    bb0(%0 : $*any Counts, %1 : $Leaf):
      %2 = init_existential_addr %0 : $*any Counts, $Leaf
      store %1 to %2 : $*Leaf
      %4 = tuple ()
      return %4 : $()
    }
    """
    stMandatory(t, library, tables, ["mandatory-linker"], bodies: "", { $0.isEmbedded = true }) { l in
        t.equal(tableNames(l) { $0 == .Shared }, ["Base", "Cell"], "tables that existentials need stay, also a superclass's")
        t.equal(tableNames(l) { $0 == .PublicExternal }, ["Other"], "the others are still external")
    }
    // A variable whose address goes to a callee that is a barrier for deinits is lexical from
    // then on, also what a closure captures (@inout_aliasable), but not what is modified (@inout).
    // A callee whose effects say that it's none changes nothing.
    let barriers = """
    import Builtin
    import Swift
    sil @other : $@convention(thin) () -> ()
    sil [transparent] [ossa] @captures : $@convention(thin) (@inout_aliasable Int) -> () {
    bb0(%0 : $*Int):
      %1 = function_ref @other : $@convention(thin) () -> ()
      %2 = apply %1() : $@convention(thin) () -> ()
      return %2
    }
    sil [transparent] [ossa] @modifies : $@convention(thin) (@inout Int) -> () {
    bb0(%0 : $*Int):
      %1 = function_ref @other : $@convention(thin) () -> ()
      %2 = apply %1() : $@convention(thin) () -> ()
      return %2
    }
    sil [transparent] [ossa] @reads : $@convention(thin) (@in_guaranteed Int) -> () {
    [%0: read v**]
    [global: ]
    bb0(%0 : $*Int):
      %1 = tuple ()
      return %1
    }
    sil [ossa] @variables : $@convention(thin) (Int) -> () {
    bb0(%0 : $Int):
      %1 = alloc_stack $Int, var, name "a"
      %2 = alloc_stack $Int, var, name "b"
      %3 = alloc_stack $Int, var, name "c"
      store %0 to [trivial] %1
      store %0 to [trivial] %2
      store %0 to [trivial] %3
      %7 = function_ref @captures : $@convention(thin) (@inout_aliasable Int) -> ()
      %8 = apply %7(%1) : $@convention(thin) (@inout_aliasable Int) -> ()
      %9 = function_ref @modifies : $@convention(thin) (@inout Int) -> ()
      %10 = apply %9(%2) : $@convention(thin) (@inout Int) -> ()
      %11 = function_ref @reads : $@convention(thin) (@in_guaranteed Int) -> ()
      %12 = apply %11(%3) : $@convention(thin) (@in_guaranteed Int) -> ()
      dealloc_stack %3
      dealloc_stack %2
      dealloc_stack %1
      return %12
    }
    """
    stMandatory(t, library, barriers, ["mandatory-inlining"]) { l in
        let stacks = l.module.function(named: "variables")!.instructions.compactMap { $0 as? AllocStackInst }
        t.equal(stacks.map { $0.isLexical }, [true, false, false], "lexical variables after inlining")
    }

    t.section("overloads by their labels")
    func ids(_ s: StaticString) -> [String] { soptMangledIdentifiers(BridgedStringRef(s)).map { String(decoding: $0, as: UTF8.self) } }
    t.equal(ids("$e4main1CV12firstOfWords0bC5Thing0D0"), ["main", "C", "firstOfWords", "firstOfThing", "Words"], "words that stand for earlier ones")
    t.equal(ids("$e4main99x"), ["main"], "a length beyond the end")
    t.equal(ids("$e0z"), [], "a word that isn't there")
    let conforms = """
    import Builtin
    import Swift
    protocol P { init<T>(_: T); init<T>(clamping: T); init<T>(truncatingIfNeeded: T) }
    struct S : P {}
    sil @$e4main1SVAA1PA2aDPyxqd__clufCTW : $@convention(witness_method: P) <T> (@in T, @thick S.Type) -> @out S
    sil @$e4main1SVAA1PA2aDP8clampingxqd___tclufCTW : $@convention(witness_method: P) <T> (@in T, @thick S.Type) -> @out S
    sil @$e4main1SVAA1PA2aDP18truncatingIfNeededxqd___tclufCTW : $@convention(witness_method: P) <T> (@in T, @thick S.Type) -> @out S
    sil_witness_table hidden S: P module main {
      method #P.init!allocator: <Self where Self : P><T> (Self.Type) -> (T) -> Self : @$e4main1SVAA1PA2aDPyxqd__clufCTW
      method #P.init!allocator: <Self where Self : P><T> (Self.Type) -> (T) -> Self : @$e4main1SVAA1PA2aDP8clampingxqd___tclufCTW
      method #P.init!allocator: <Self where Self : P><T> (Self.Type) -> (T) -> Self : @$e4main1SVAA1PA2aDP18truncatingIfNeededxqd___tclufCTW
    }
    """
    stMandatory(t, library, conforms, []) { l in
        guard let table = l.module.witnessTables.first, case .method(let r, _)? = table.entries.first?.storage else { t.check(false, "witness table"); return }
        func chosen(_ name: String) -> String {
            let d = l.ast.makeConstructor(in: r.decl.nsilParent!.getAs(Decl.self))
            d.nsilInterfaceType = r.decl.nsilInterfaceType
            d.nsilFullName = l.ast.identifier(name)
            let f = soptWitness(l.module, table.conformance, BridgedDeclRef(d, .allocator))
            return f.map { soptMangledIdentifiers($0.getName()).last { $0.count > 2 && $0.first != 0x6d }.map { String(decoding: $0, as: UTF8.self) } ?? "_" } ?? "none"
        }
        t.equal(chosen(""), "none", "text against text")
        t.equal(chosen("init(_:)"), "_", "no label")
        t.equal(chosen("init(clamping:)"), "clamping", "one word")
        t.equal(chosen("init(truncatingIfNeeded:)"), "truncatingIfNeeded", "several words")
        t.equal(chosen("init(exactly:)"), "none", "a label that no witness has")
    }

    // As sil-opt has it. What the closure captured dies where the closure does then, after
    // `other` (in a class's case with its deinit), not after the last call.
    t.section("a closure that is borrowed stays without optimizations")
    func borrowing(_ name: String, _ first: String, _ last: String) -> String {
        """
        sil [ossa] @\(name) : $@convention(thin) (@owned Builtin.NativeObject, @inout Builtin.Int64) -> () {
        bb0(%0 : @owned $Builtin.NativeObject, %1 : $*Builtin.Int64):
          %2 = function_ref @body : $@convention(thin) (@guaranteed Builtin.NativeObject, @inout_aliasable Builtin.Int64) -> ()
          %3 = partial_apply [callee_guaranteed] [on_stack] %2(%0, %1) : $@convention(thin) (@guaranteed Builtin.NativeObject, @inout_aliasable Builtin.Int64) -> ()
          \(first)
          %8 = apply %5() : $@noescape @callee_guaranteed () -> ()
          %9 = function_ref @other : $@convention(thin) () -> ()
          %10 = apply %9() : $@convention(thin) () -> ()
          end_borrow %5 : $@noescape @callee_guaranteed () -> ()
          destroy_value \(last) : $@noescape @callee_guaranteed () -> ()
          destroy_value %0 : $Builtin.NativeObject
          %20 = tuple ()
          return %20 : $()
        }

        """
    }
    // A client that has no use for debug_step gets the same code without any.
    let chain = """
    sil_stage canonical
    import Builtin
    import Swift
    sil @other : $@convention(thin) () -> ()
    sil [ossa] @chain : $@convention(thin) (Builtin.Int64) -> Builtin.Int64 {
    bb0(%0 : $Builtin.Int64):
      br bb1(%0 : $Builtin.Int64)
    bb1(%2 : $Builtin.Int64):
      %3 = function_ref @other : $@convention(thin) () -> ()
      %4 = apply %3() : $@convention(thin) () -> ()
      br bb2
    bb2:
      %6 = apply %3() : $@convention(thin) () -> ()
      return %2 : $Builtin.Int64
    }
    """
    var shapes: [String] = []
    for leavesOut in [false, true] {
        stMandatory(t, library, chain, ["onone-simplification"], { $0.preservesDebugInfo = true; $0.leavesOutDebugSteps = leavesOut }) { l in shapes.append(stShape(stBodies(l, ["chain"]), "chain")) }
    }
    t.equal(shapes, ["| debug_step function_ref apply debug_step apply return", "| function_ref apply apply return"], "debug_step")
    let mark = "%4 = mark_dependence [nonescaping] %3 : $@noescape @callee_guaranteed () -> () on %1 : $*Builtin.Int64\n  "
    let borrows = """
    sil_stage canonical
    import Builtin
    import Swift
    sil @body : $@convention(thin) (@guaranteed Builtin.NativeObject, @inout_aliasable Builtin.Int64) -> ()
    sil @other : $@convention(thin) () -> ()

    """ + borrowing("lexical", "%5 = begin_borrow [lexical] %3 : $@noescape @callee_guaranteed () -> ()", "%3")
        + borrowing("marked", mark + "%5 = begin_borrow %4 : $@noescape @callee_guaranteed () -> ()", "%4")
        + borrowing("both", mark + "%5 = begin_borrow [lexical] %4 : $@noescape @callee_guaranteed () -> ()", "%4")
    for optimizes in [false, true] {
        stMandatory(t, library, borrows, [optimizes ? "sil-combine" : "onone-simplification"] + ["mandatory-destroy-hoisting"], { $0.preservesDebugInfo = !optimizes }) { l in
            for n in ["lexical", "marked", "both"] {
                let shape = stShape(stBodies(l, [n]), n), words = shape.split(separator: " ")
                t.check(words.contains("partial_apply") != optimizes, n + (optimizes ? ": goes" : ": stays"), shape)
                let calls = words.indices.filter { words[$0] == "apply" }, end = words.lastIndex(of: "destroy_value")
                t.check(calls.count == 2 && end != nil && (optimizes || calls[1] < end!), n + ": what is captured dies after the last call", shape)
            }
        }
    }

    // `var limit = other; let other = 100`: what uses a global comes first in the file, and other
    // modules' functions go when nobody calls them any more.
    t.section("the whole -Onone pipeline")
    func global(_ name: String, _ value: String) -> String {
        """
        sil_global private @\(name)_token : $Builtin.Word
        sil_global hidden \(name == "other" ? "[let] " : "")@\(name) : $Builtin.Int64
        sil private [global_init_once_fn] [ossa] @\(name)_init : $@convention(c) (Builtin.RawPointer) -> () {
        bb0(%0 : $Builtin.RawPointer):
          alloc_global @\(name)
          %2 = global_addr @\(name) : $*Builtin.Int64
        \(value)
          store %9 to [trivial] %2 : $*Builtin.Int64
          %11 = tuple ()
          return %11 : $()
        }
        sil hidden [global_init] [ossa] @\(name)_address : $@convention(thin) () -> Builtin.RawPointer {
        bb0:
          %0 = global_addr @\(name)_token : $*Builtin.Word
          %1 = address_to_pointer %0 : $*Builtin.Word to $Builtin.RawPointer
          %2 = function_ref @\(name)_init : $@convention(c) (Builtin.RawPointer) -> ()
          %3 = builtin "once"(%1 : $Builtin.RawPointer, %2 : $@convention(c) (Builtin.RawPointer) -> ()) : $Builtin.SILToken
          %4 = global_addr @\(name) : $*Builtin.Int64 depends_on %3
          %5 = address_to_pointer %4 : $*Builtin.Int64 to $Builtin.RawPointer
          return %5 : $Builtin.RawPointer
        }

        """
    }
    let whole = """
    sil_stage raw
    import Builtin
    import Swift
    sil_global public_external @c_variable : $Builtin.Int64
    sil @plain : $@convention(thin) () -> ()
    sil [transparent] @inlined : $@convention(thin) () -> ()

    """ + global("limit", """
          %3 = function_ref @other_address : $@convention(thin) () -> Builtin.RawPointer
          %4 = apply %3() : $@convention(thin) () -> Builtin.RawPointer
          %5 = pointer_to_address %4 : $Builtin.RawPointer to [strict] $*Builtin.Int64
          %9 = load [trivial] %5 : $*Builtin.Int64
        """) + global("other", "  %9 = integer_literal $Builtin.Int64, 100") + """
    sil [ossa] @use : $@convention(thin) () -> (Builtin.Int64, Builtin.Int64) {
    bb0:
      %0 = function_ref @plain : $@convention(thin) () -> ()
      %1 = apply %0() : $@convention(thin) () -> ()
      %2 = function_ref @inlined : $@convention(thin) () -> ()
      %3 = apply %2() : $@convention(thin) () -> ()
      %4 = global_addr @c_variable : $*Builtin.Int64
      %5 = load [trivial] %4 : $*Builtin.Int64
      %6 = function_ref @limit_address : $@convention(thin) () -> Builtin.RawPointer
      %7 = apply %6() : $@convention(thin) () -> Builtin.RawPointer
      %8 = pointer_to_address %7 : $Builtin.RawPointer to [strict] $*Builtin.Int64
      %9 = load [trivial] %8 : $*Builtin.Int64
      %10 = tuple (%5 : $Builtin.Int64, %9 : $Builtin.Int64)
      return %10 : $(Builtin.Int64, Builtin.Int64)
    }
    """
    let body = " : $@convention(thin) () -> () {\nbb0:\n  %0 = tuple ()\n  return %0 : $()\n}\n"
    stMandatory(t, library, whole, ["@onone"], bodies: "sil [ossa] @plain" + body + "sil [transparent] [ossa] @inlined" + body, { o in
        o.preservesDebugInfo = true
        o.isEmbedded = true
    }) { l in
        t.check(l.module.global(named: "limit")?.staticInitializerInstructions != nil, "@limit is static data")
        for n in ["other", "limit"] { t.check(l.module.function(named: n + "_init") == nil, "@\(n) has no initializer") }
        t.check(l.module.global(named: "c_variable")?.bridged.node.nsilLinkage == .PublicExternal, "a variable in C stays external")
        t.check(l.module.function(named: "plain")?.bridged.node.nsilLinkage == .PublicExternal, "a function of another module is external")
        t.check(l.module.function(named: "inlined") == nil, "and goes once it isn't used")
        t.check(l.module.functions.allSatisfy { !$0.shouldOptimize }, "-Onone optimises no function")
    }

    // Both existentials become one, and the second call is made anew with its type.
    t.section("a call with another opened type isn't lost")
    stMandatory(t, library, """
    import Builtin
    import Swift
    protocol P: AnyObject { func f() }
    sil [ossa] @both : $@convention(thin) (@guaranteed any P) -> () {
    bb0(%0 : @guaranteed $any P):
      %1 = open_existential_ref %0 to $@opened("00000000-0000-0000-0000-000000000001", any P) Self
      %2 = witness_method $@opened("00000000-0000-0000-0000-000000000001", any P) Self, #P.f : <Self where Self : P> (Self) -> () -> (), %1 : $@opened("00000000-0000-0000-0000-000000000001", any P) Self : $@convention(witness_method: P) <τ_0_0 where τ_0_0 : P> (@guaranteed τ_0_0) -> ()
      %3 = apply %2<@opened("00000000-0000-0000-0000-000000000001", any P) Self>(%1) : $@convention(witness_method: P) <τ_0_0 where τ_0_0 : P> (@guaranteed τ_0_0) -> ()
      %4 = open_existential_ref %0 to $@opened("00000000-0000-0000-0000-000000000002", any P) Self
      %5 = witness_method $@opened("00000000-0000-0000-0000-000000000002", any P) Self, #P.f : <Self where Self : P> (Self) -> () -> (), %4 : $@opened("00000000-0000-0000-0000-000000000002", any P) Self : $@convention(witness_method: P) <τ_0_0 where τ_0_0 : P> (@guaranteed τ_0_0) -> ()
      %6 = apply %5<@opened("00000000-0000-0000-0000-000000000002", any P) Self>(%4) : $@convention(witness_method: P) <τ_0_0 where τ_0_0 : P> (@guaranteed τ_0_0) -> ()
      %7 = tuple ()
      return %7 : $()
    }
    """, ["common-subexpression-elimination"]) { l in
        let f = l.module.function(named: "both")
        t.check(f != nil && f!.instructions.reduce(0) { $0 + ($1 is OpenExistentialRefInst ? 1 : 0) } == 1, "one existential")
        t.check(f != nil && f!.instructions.reduce(0) { $0 + ($1 is ApplyInst ? 1 : 0) } == 2, "two calls")
    }

    t.section("== of an enum with raw values")
    let comparison = """
    import Builtin
    import Swift
    enum E: String { case a, b, c }
    sil [_semantics "rawrepresentable.is_equal"] @is_equal : $@convention(thin) <T where T : RawRepresentable, T.RawValue : Equatable> (@in_guaranteed T, @in_guaranteed T) -> Bool
    sil [ossa] @compare : $@convention(thin) (@in_guaranteed E, @in_guaranteed E) -> Bool {
    bb0(%0 : $*E, %1 : $*E):
      %2 = function_ref @is_equal : $@convention(thin) <T where T : RawRepresentable, T.RawValue : Equatable> (@in_guaranteed T, @in_guaranteed T) -> Bool
      %3 = apply %2<E>(%0, %1) : $@convention(thin) <τ_0_0 where τ_0_0 : RawRepresentable, τ_0_0.RawValue : Equatable> (@in_guaranteed τ_0_0, @in_guaranteed τ_0_0) -> Bool
      return %3 : $Bool
    }
    """
    stMandatory(t, library, comparison, ["onone-simplification"]) { l in
        let f = l.module.function(named: "compare")
        t.check(f != nil && !f!.instructions.contains { $0 is ApplyInst } && f!.instructions.contains { ($0 as? BuiltinInst)?.id == .GetEnumTag }, "compares the cases")
    }
    t.section("the cast of an array to its own type")
    let cast = """
    import Builtin
    import Swift
    sil [_semantics "array.conditional_cast"] @conditional_cast : $@convention(thin) <T, U> (@guaranteed Array<T>) -> @owned Optional<Array<U>>
    sil [ossa] @compare : $@convention(thin) (@guaranteed Array<Int>, Optional<Int>) -> @owned Optional<Array<Int>> {
    bb0(%0 : @guaranteed $Array<Int>, %other : $Optional<Int>):
      %1 = function_ref @conditional_cast : $@convention(thin) <T, U> (@guaranteed Array<T>) -> @owned Optional<Array<U>>
      %2 = apply %1<Int, Int>(%0) : $@convention(thin) <τ_0_0, τ_0_1> (@guaranteed Array<τ_0_0>) -> @owned Optional<Array<τ_0_1>>
      return %2 : $Optional<Array<Int>>
    }
    """
    stMandatory(t, library, cast, ["onone-simplification"]) { l in
        let f = l.module.function(named: "compare")
        t.check(f != nil && !f!.instructions.contains { $0 is ApplyInst } && f!.instructions.contains { $0 is EnumInst }, "becomes a copy")
    }
    // Three calls at one place, of which a pass replaces one, forgets one, and puts something
    // else at the place of the third.
    for sil in [comparison, cast] {
        stMandatory(t, library, sil, []) { l in
            guard let f = l.module.function(named: "compare") else { t.check(false, "@compare"); return }
            let m = SoptPassManager(l.module, SoptOptions())
            m.watchesCalls = true
            func calls(_ f: Function) -> [ApplyInst] { f.instructions.compactMap { $0 as? ApplyInst } }
            m.runPass(FunctionPass(name: "repeats") { f, c in
                let a = calls(f)[0]
                for _ in 0 ..< 2 { _ = Builder(before: a, c).createApply(function: a.callee, a.substitutionMap, arguments: Array(a.arguments)) }
            }, on: f)
            m.runPass(FunctionPass(name: "forgets") { f, c in
                for (k, a) in calls(f).enumerated() {
                    let b = Builder(before: a, c)
                    if k < 2 {
                        if a.type.isStruct {
                            for x in a.arguments.prefix(2 - k) {
                                _ = b.createBuiltin(name: "getEnumTag", type: c.getBuiltinIntegerType(bitWidth: 32), substitutions: a.substitutionMap, arguments: [x])
                            }
                        } else if k == 0 { _ = b.createEnum(caseIndex: 0, payload: nil, enumType: a.type) }
                        else { _ = b.createEnum(caseIndex: 0, payload: nil, enumType: f.arguments[1].type) }
                    }
                }
                for a in calls(f) { a.uses.replaceAll(with: Undef.get(type: a.type, c), c); c.erase(instruction: a) }
            }, on: f)
            t.equal(m.lostCalls.count, 2, "calls that nothing replaces are lost")
            m.watchesCalls = false
        }
    }

    // Next to a call that another one replaces, at the same place.
    stMandatory(t, library, comparison, []) { l in
        guard let f = l.module.function(named: "compare") else { t.check(false, "@compare"); return }
        let m = SoptPassManager(l.module, SoptOptions())
        m.watchesCalls = true
        func calls(_ f: Function) -> [ApplyInst] { f.instructions.compactMap { $0 as? ApplyInst } }
        func again(_ a: ApplyInst, _ c: FunctionPassContext) -> ApplyInst { Builder(before: a, c).createApply(function: a.callee, a.substitutionMap, arguments: Array(a.arguments)) }
        m.runPass(FunctionPass(name: "repeats") { f, c in _ = again(calls(f)[0], c) }, on: f)
        m.runPass(FunctionPass(name: "replaces") { f, c in
            let a = calls(f)
            for x in a[0].arguments {
                _ = Builder(before: a[0], c).createBuiltin(name: "getEnumTag", type: c.getBuiltinIntegerType(bitWidth: 32), substitutions: a[0].substitutionMap, arguments: [x])
            }
            c.erase(instruction: a[0])
            a[1].replace(with: again(a[1], c), c)
        }, on: f)
        t.equal(m.lostCalls.count, 0, "two calls at one place, each with something of its own in its place")
        m.watchesCalls = false
    }

    t.section("a method of a class asked twice")
    let asked = """
    import Builtin
    class Base { class func count() -> Builtin.Int64; class func mark() -> Builtin.Int64 }
    sil_global @marks : $Builtin.Int64
    sil [ossa] @base_count : $@convention(method) (@thick Base.Type) -> Builtin.Int64 {
    bb0(%0 : $@thick Base.Type):
      %1 = integer_literal $Builtin.Int64, 3
      return %1 : $Builtin.Int64
    }
    sil [ossa] @base_mark : $@convention(method) (@thick Base.Type) -> Builtin.Int64 {
    bb0(%0 : $@thick Base.Type):
      %1 = integer_literal $Builtin.Int64, 3
      %2 = global_addr @marks : $*Builtin.Int64
      store %1 to [trivial] %2 : $*Builtin.Int64
      return %1 : $Builtin.Int64
    }
    sil_vtable Base {
      #Base.count: (Base.Type) -> () -> Builtin.Int64 : @base_count
      #Base.mark: (Base.Type) -> () -> Builtin.Int64 : @base_mark
    }

    """ + [("same", "count", "%0"), ("other", "count", "%1"), ("marks", "mark", "%0")].map { (f, m, second) in """
    sil [ossa] @\(f) : $@convention(thin) (@thick Base.Type, @thick Base.Type) -> Builtin.Int64 {
    bb0(%0 : $@thick Base.Type, %1 : $@thick Base.Type):
      %2 = class_method %0 : $@thick Base.Type, #Base.\(m) : (Base.Type) -> () -> Builtin.Int64, $@convention(method) (@thick Base.Type) -> Builtin.Int64
      %3 = apply %2(%0) : $@convention(method) (@thick Base.Type) -> Builtin.Int64
      %4 = class_method \(second) : $@thick Base.Type, #Base.\(m) : (Base.Type) -> () -> Builtin.Int64, $@convention(method) (@thick Base.Type) -> Builtin.Int64
      %5 = apply %4(\(second)) : $@convention(method) (@thick Base.Type) -> Builtin.Int64
      %6 = builtin "xor_Int64"(%3 : $Builtin.Int64, %5 : $Builtin.Int64) : $Builtin.Int64
      return %6 : $Builtin.Int64
    }

    """ }.joined()
    func calls(_ l: SldLoader, _ name: String) -> [ApplyInst] { l.module.function(named: name)?.instructions.compactMap { $0 as? ApplyInst } ?? [] }
    stMandatory(t, library, asked, ["compute-side-effects", "common-subexpression-elimination"]) { l in
        t.equal(calls(l, "same").count, 1, "once is enough")
        t.equal(calls(l, "other").count, 2, "of another class")
        t.equal(calls(l, "marks").count, 2, "a method that does something")
    }
    // The pass forgets the last call, or all of them: only one that another answers may go.
    for (name, all, lost) in [("same", false, 0), ("same", true, 2), ("other", false, 1), ("marks", false, 1)] {
        stMandatory(t, library, asked, ["compute-side-effects"]) { l in
            guard let f = l.module.function(named: name) else { t.check(false, name); return }
            let m = SoptPassManager(l.module, SoptOptions())
            m.watchesCalls = true
            m.runPass(FunctionPass(name: "common-subexpression-elimination") { f, c in
                let a = calls(l, name)
                for x in all ? a : [a[1]] { x.uses.replaceAll(with: Undef.get(type: x.type, c), c); c.erase(instruction: x) }
            }, on: f)
            t.equal(m.lostCalls.count, lost, name + (all ? ", both" : ""))
            m.watchesCalls = false
        }
    }

    // The setter of an array's range checks both ends, and the getter that it uses does, too.
    t.section("an index of an array checked twice")
    let checked = """
    import Builtin
    import Swift
    sil [_semantics "array.check_index"] @check : $@convention(method) (Int, @guaranteed Array<Int>) -> ()

    """ + ["%0", "%1"].map { second in """
    sil [ossa] @\(second == "%0" ? "same" : "other") : $@convention(thin) (Int, Int, @guaranteed Array<Int>) -> () {
    bb0(%0 : $Int, %1 : $Int, %2 : @guaranteed $Array<Int>):
      %3 = function_ref @check : $@convention(method) (Int, @guaranteed Array<Int>) -> ()
      %4 = apply %3(%0, %2) : $@convention(method) (Int, @guaranteed Array<Int>) -> ()
      %5 = apply %3(\(second), %2) : $@convention(method) (Int, @guaranteed Array<Int>) -> ()
      %6 = tuple ()
      return %6 : $()
    }

    """ }.joined()
    for (name, pass, all, lost) in [("same", "bcopts", false, 0), ("same", "bcopts", true, 2), ("other", "bcopts", false, 1), ("same", "dce", false, 1)] {
        stMandatory(t, library, checked, []) { l in
            guard let f = l.module.function(named: name) else { t.check(false, name); return }
            let m = SoptPassManager(l.module, SoptOptions())
            m.watchesCalls = true
            m.runPass(FunctionPass(name: pass) { f, c in
                let a = calls(l, name)
                for x in all ? a : [a[1]] { c.erase(instruction: x) }
            }, on: f)
            t.equal(m.lostCalls.count, lost, "\(name) in \(pass)" + (all ? ", both" : ""))
            m.watchesCalls = false
        }
    }

    // The conformance that a class inherits has no substitutions of its own.
    t.section("the witness table of an inherited conformance")
    stMandatory(t, library, """
    import Builtin
    import Swift
    protocol Holds : AnyObject { associatedtype Unit; func unit() -> Unit }
    class Base<T> : Holds { typealias Unit = T; func unit() -> T }
    class Derived : Base<Int> {}
    sil [ossa] @Base_unit : $@convention(witness_method: Holds) <T> (@guaranteed Base<T>) -> @out T {
    bb0(%0 : $*T, %1 : @guaranteed $Base<T>):
      unreachable
    }
    sil_witness_table <T> Base<T>: Holds module main {
      associated_type Unit: T
      method #Holds.unit: <Self where Self : Holds> (Self) -> () -> Self.Unit : @Base_unit
    }
    sil_vtable Base {}
    sil_vtable Derived {}
    sil [ossa] @hides : $@convention(thin) (@owned Derived) -> @owned any Holds {
    bb0(%0 : @owned $Derived):
      %1 = init_existential_ref %0 : $Derived : $Derived, $any Holds
      return %1 : $any Holds
    }
    """, ["mandatory-performance-optimizations"]) { l in
        let made = l.module.witnessTables.filter { $0.isSpecialized }
        t.equal(made.count, 1, "one table")
        let types = (made.first?.entries ?? []).compactMap { e -> String? in if case .associatedType(_, let w) = e.storage { return nsilDescribe(w.getRawType()) } else { return nil } }
        t.equal(types, ["Int"], "the associated type")
    }

    // What only a debug_value names goes, and the function that has it changes.
    t.section("dead functions in debug_values")
    stMandatory(t, library, """
    import Builtin
    import Swift
    sil private [ossa] @unused : $@convention(thin) () -> () {
    bb0:
      %0 = tuple ()
      return %0 : $()
    }
    sil [ossa] @names : $@convention(thin) () -> () {
    bb0:
      debug_value undef : $@convention(thin) () -> (), let, name "f", transform {
      bb0(%0 : $@convention(thin) () -> ()):
        %1 = function_ref @unused : $@convention(thin) () -> ()
        return %1 : $@convention(thin) () -> ()
      }
      %1 = tuple ()
      return %1 : $()
    }
    """, []) { l in
        guard let f = l.module.function(named: "names") else { t.check(false, "@names"); return }
        var o = SoptOptions()
        o.verifyEach = true
        let m = SoptPassManager(l.module, o)
        _ = m.aliasCache(f)
        t.equal(m.run(named: ["sil-deadfuncelim"]), [], "passes")
        t.check(l.module.function(named: "unused") == nil, "@unused goes")
        for e in m.errors { t.check(false, e.pass, e.message) }
        t.check(m.existingInfo(f)?.alias == nil, "and the alias cache of @names")
    }

    // A call that initialises nothing any more can go; one that runs an initialiser can't.
    t.section("lost calls of globals' addressors")
    let addressors = """
    import Builtin
    import Swift
    sil @value : $@convention(thin) () -> Builtin.Int64

    """ + global("data", "  %9 = integer_literal $Builtin.Int64, 100") + global("lazy", """
          %3 = function_ref @value : $@convention(thin) () -> Builtin.Int64
          %9 = apply %3() : $@convention(thin) () -> Builtin.Int64
        """) + """
    sil [ossa] @careless : $@convention(thin) () -> () {
    bb0:
      %0 = function_ref @data_address : $@convention(thin) () -> Builtin.RawPointer
      %1 = apply %0() : $@convention(thin) () -> Builtin.RawPointer
      %2 = function_ref @lazy_address : $@convention(thin) () -> Builtin.RawPointer
      %3 = apply %2() : $@convention(thin) () -> Builtin.RawPointer
      %4 = tuple ()
      return %4 : $()
    }
    """
    for isStatic in [false, true] {
        stMandatory(t, library, addressors, isStatic ? ["initialize-static-globals"] : [], { $0.isEmbedded = true }) { l in
            t.check((l.module.global(named: "data")?.staticInitValue != nil) == isStatic, "@data is static data only after the pass")
            t.check(l.module.global(named: "lazy")?.staticInitValue == nil, "@lazy isn't")
            guard let f = l.module.function(named: "careless") else { t.check(false, "@careless"); return }
            let m = SoptPassManager(l.module, SoptOptions())
            m.invalidateAll()       // what the other manager knew
            m.watchesCalls = true
            m.runPass(FunctionPass(name: "forgets") { f, c in
                for i in f.instructions where i is ApplyInst { c.erase(instruction: i) }
            }, on: f)
            let lost = m.lostCalls.map { $0.callee }
            t.check(lost == (isStatic ? ["lazy_address"] : ["data_address", "lazy_address"]), isStatic ? "with static data" : "without static data", lost.joined(separator: " "))
            m.watchesCalls = false
        }
    }
}
