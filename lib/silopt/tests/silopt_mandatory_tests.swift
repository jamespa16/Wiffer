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
private func stShape(_ bodies: [String: String], _ name: String) -> String {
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
    stTestNoncopyable(t)
    guard let header = t.readFile("lib/silload/fixtures/Swift.decls") else { return }
    let library = StxTypeTable(StxContext())
    library.add(header); library.addShims(); library.endLibrary()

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
            m.watchesCalls = true
            m.runPass(FunctionPass(name: "forgets") { f, c in
                for i in f.instructions where i is ApplyInst { c.erase(instruction: i) }
            }, on: f)
            t.equal(m.lostCalls.map { $0.callee }, isStatic ? ["lazy_address"] : ["data_address", "lazy_address"], "lost")
            m.watchesCalls = false
        }
    }
}
