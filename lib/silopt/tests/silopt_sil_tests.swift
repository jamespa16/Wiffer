// Passes on small modules that are written as SIL text.

/// Loads it, runs the passes, verifies, and hands over the printed functions by name.
private func stRun(_ t: Tests, _ library: StxTypeTable, _ sil: String, _ passes: [String], wholeModule: Bool = true, bodies: StLibrary? = nil,
                   _ body: ([String: String]) -> ()) {
    var items: [StxItem] = []
    let reader = StxReader(library.ctx, Array(sil.utf8), mode: .source)
    do { while let i = try reader.next() { items.append(i) } } catch { t.check(false, passes[0], "line \(error.line): \(error.message)"); return }
    var run = StUpstreamRun("", line: 0, [], nil)
    run.reason = nil
    run.wholeModule = wholeModule
    stLoadAll(library, items, run) { l, errors in
        for e in errors { t.check(false, passes[0], e.message) }
        let m = SoptPassManager(l.module, run.options)
        var changed: [String] = [], input: Set<String> = []
        for f in l.module.functions { input.insert(f.name.string); t.check(!f.isDefinition || m.verify(f), "valid before") }
        m.didRun = { _, f, isChanged in if isChanged, let f { changed.append(f.name.string) } }
        bodies?.attach(m, l)
        defer { bodies?.detach() }
        t.equal(m.run(named: passes), [], "passes")
        for n in changed { if let f = l.module.function(named: n) { m.verify(f) } }
        for e in m.errors { t.check(false, e.pass, e.message) }
        body(stBodies(l, input))
    }
}

private func stHas(_ f: String?, _ s: String) -> Bool { f.map { stFind(Array(s.utf8), in: Array($0.utf8)) != nil } ?? false }

func stTestSil(_ t: Tests) {
    guard let header = t.readFile("lib/silload/fixtures/Swift.decls") else { return }
    let library = StxTypeTable(StxContext())
    library.add(header); library.addShims(); library.endLibrary()
    stTestCallees(t, library)
    stTestFieldCount(t, library)
    stTestDebugVariables(t, library)
    stTestLibrary(t, library)
    stTestLikeUpstream(t, library)
    t.section("lowering a store")
    stRun(t, library, """
    import Builtin
    sil [ossa] @f : $@convention(thin) (Builtin.Int64) -> Builtin.Int64 {
    bb0(%0 : $Builtin.Int64):
      %1 = alloc_stack [var_decl] $Builtin.Int64, var, name "x"
      store %0 to [trivial] %1 : $*Builtin.Int64
      %3 = load [trivial] %1 : $*Builtin.Int64
      dealloc_stack %1 : $*Builtin.Int64
      return %3 : $Builtin.Int64
    }
    """, ["ownership-model-eliminator"]) { f in
        t.check(stHas(f["f"], "store %0 to %1") && !stHas(f["f"], "debug_value"), "the variable is still in memory", f["f"] ?? "")
    }
}

/// Details that whole programs showed; the expected text is what sil-opt prints.
private func stTestLikeUpstream(_ t: Tests, _ library: StxTypeTable) {
    t.section("as upstream")
    stRun(t, library, """
    import Builtin
    import Swift
    struct Pair { var a, b: Int }
    sil @f : $@convention(thin) (Pair) -> () {
    bb0(%0 : $Pair):
      %1 = alloc_stack $Pair
      store %0 to %1 : $*Pair
      debug_value %1 : $*Pair, let, name "a", transform {
      bb0(%0 : $*Pair):
        %1 = struct_element_addr %0 : $*Pair, #Pair.a
        %2 = load %1 : $*Int
        return %2 : $Int
      }
      dealloc_stack %1 : $*Pair
      %5 = tuple ()
      return %5 : $()
    }
    """, ["dead-store-elimination"]) { f in
        t.check(stHas(f["f"], "debug_value undef : $*Pair, let") && stHas(f["f"], "struct_element_addr undef : $*Pair") && !stHas(f["f"], "store"),
                "a variable that nothing loads any more", f["f"] ?? "")
    }
    stRun(t, library, """
    import Swift
    class X {}
    sil @f : $@convention(thin) (@in_guaranteed Optional<X>) -> () {
    bb0(%0 : $*Optional<X>):
      switch_enum_addr %0 : $*Optional<X>, case #Optional.some!enumelt: bb1, case #Optional.none!enumelt: bb2
    bb1:
      %2 = tuple ()
      return %2 : $()
    bb2:
      unreachable
    }
    """, ["simplification"]) { f in
        t.check(stHas(f["f"], "bb2, forwarding: @owned"), "a switch forwards as owned what has no ownership", f["f"] ?? "")
    }
    // Without a vtable the deinit is found by its symbol.
    for prefix in ["$s", "$e"] {
        stRun(t, library, """
        import Swift
        final class Box { init(); deinit }
        sil @\(prefix)4main3BoxCfD : $@convention(method) (@owned Box) -> () {
        bb0(%0 : $Box):
          dealloc_ref %0 : $Box
          %2 = tuple ()
          return %2 : $()
        }
        sil @f : $@convention(thin) () -> () {
        bb0:
          %0 = alloc_ref [stack] $Box
          strong_release %0 : $Box
          dealloc_stack_ref %0 : $Box
          %3 = tuple ()
          return %3 : $()
        }
        """, ["release-devirtualizer"]) { f in
            t.check(stHas(f["f"], "begin_dealloc_ref %0") && stHas(f["f"], "4main3BoxCfD") && !stHas(f["f"], "strong_release"), "devirtualized \(prefix)", f["f"] ?? "")
        }
    }
}

/// A witness table and function bodies that the module gets when a pass asks for them. The
/// inliner leaves out the callee's debug variables, and hops in a caller that isn't async.
private func stTestLibrary(_ t: Tests, _ library: StxTypeTable) {
    t.section("on demand")
    let bodies = StLibrary(Array("""
    // the witness
    sil shared [transparent] [serialized] [thunk] [canonical] [ossa] @witness : $@convention(witness_method: P) (@in_guaranteed S) -> Int {
    bb0(%0 : $*S):
      debug_value %0 : $*S, let, name "self", argno 1, expr op_deref
      %2 = function_ref @seven : $@convention(thin) () -> Int
      %3 = apply %2() : $@convention(thin) () -> Int
      return %3 : $Int
    } // end sil function 'witness'

    sil public_external [transparent] [serialized] [canonical] [ossa] @seven : $@convention(thin) () -> Int {
    bb0:
      %0 = integer_literal $Builtin.Int64, 7
      debug_value %0 : $Builtin.Int64, let, name "n"
      %2 = struct $Int (%0 : $Builtin.Int64)
      return %2 : $Int
    } // end sil function 'seven'

    sil @bodiless : $@convention(thin) () -> ()

    sil_witness_table shared [serialized] S: P module main {
      method #P.m: <Self where Self : P> (Self) -> () -> Int : @witness
    }

    """.utf8))
    stRun(t, library, """
    import Builtin
    import Swift
    protocol P { func m() -> Int }
    struct S : P { func m() -> Int }
    sil [ossa] [no_locks] @f : $@convention(thin) (@in_guaranteed S) -> Int {
    bb0(%0 : $*S):
      %1 = witness_method $S, #P.m : <Self where Self : P> (Self) -> () -> Int : $@convention(witness_method: P) <τ_0_0 where τ_0_0 : P> (@in_guaranteed τ_0_0) -> Int
      %2 = apply %1<S>(%0) : $@convention(witness_method: P) <τ_0_0 where τ_0_0 : P> (@in_guaranteed τ_0_0) -> Int
      return %2 : $Int
    }
    """, ["mandatory-performance-optimizations"], bodies: bodies) { f in
        let s = f["f"] ?? ""
        t.check(stHas(s, "integer_literal $Builtin.Int64, 7") && !stHas(s, "apply") && !stHas(s, "witness_method"), "devirtualized and inlined", s)
        t.check(!stHas(s, "debug_value"), "without the callees' debug variables", s)
        t.equal(bodies.loaded, 2, "bodies loaded")
        t.equal(bodies.errors, [], "errors")
    }
}

/// What can a call through a table reach? The table is what sil-opt says for this file.
private func stTestCallees(_ t: Tests, _ library: StxTypeTable) {
    t.section("callees")
    func sil(_ access: String) -> String { """
    import Swift
    \(access == "open" ? "public" : access) protocol P { func m() }
    \(access) class C { func k(); init() }
    \(access == "private" ? "private" : "public") struct S : P { func m() }
    sil @w : $@convention(witness_method: P) (@in_guaranteed S) -> () {
    bb0(%0 : $*S):
      %1 = tuple ()
      return %1 : $()
    }
    sil @c : $@convention(method) (@guaranteed C) -> () {
    bb0(%0 : $C):
      %1 = tuple ()
      return %1 : $()
    }
    sil @witness : $@convention(thin) <T where T : P> (@in_guaranteed T) -> () {
    bb0(%0 : $*T):
      %1 = witness_method $T, #P.m : <Self where Self : P> (Self) -> () -> () : $@convention(witness_method: P) <τ_0_0 where τ_0_0 : P> (@in_guaranteed τ_0_0) -> ()
      %2 = apply %1<T>(%0) : $@convention(witness_method: P) <τ_0_0 where τ_0_0 : P> (@in_guaranteed τ_0_0) -> ()
      %3 = tuple ()
      return %3 : $()
    }
    sil @method : $@convention(thin) (@guaranteed C) -> () {
    bb0(%0 : $C):
      %1 = class_method %0 : $C, #C.k : (C) -> () -> (), $@convention(method) (@guaranteed C) -> ()
      %2 = apply %1(%0) : $@convention(method) (@guaranteed C) -> ()
      %3 = tuple ()
      return %3 : $()
    }
    sil_vtable C {
      #C.k: (C) -> () -> () : @c
    }
    sil_witness_table S: P module main {
      method #P.m: <Self where Self : P> (Self) -> () -> () : @w
    }
    """ }
    // Upstream knows the method of an open class too if the method isn't open; the
    // declarations that we read don't tell.
    for (access, whole, witness, method) in [
        ("private", false, true, true), ("internal", false, false, false), ("public", false, false, false), ("open", false, false, false),
        ("private", true, true, true), ("internal", true, true, true), ("public", true, false, true), ("open", true, false, false)] {
        stRun(t, library, sil(access), ["compute-side-effects"], wholeModule: whole) { f in
            for (name, known) in [("witness", witness), ("method", method)] {
                t.equal(stHas(f[name], "[global: ]"), known, "\(access) \(name), whole module \(whole)")
            }
        }
    }
}

/// A value of more than six fields stays whole. An enum has those of its largest case, and a
/// type without fields counts only as a struct's field.
private func stTestFieldCount(_ t: Tests, _ library: StxTypeTable) {
    t.section("shouldExpand")
    for (type, expands) in [("(Int, Int)", true), ("Six", true), ("Seven", false), ("Few", true), ("Many", false), ("(Six, E)", true), ("Eight", false)] {
        let sil = """
        import Builtin
        import Swift
        struct Six { var a, b, c, d, e, f: Int }
        struct Seven { var s: Six; var e: E }
        enum E { case a, b }
        enum Few { case a(Six), b(Six), c }
        enum Many { case a(Seven), b }
        struct Eight { var s: Builtin.FixedArray<8, Int> }
        sil @f : $@convention(thin) (@in \(type)) -> () {
        bb0(%0 : $*\(type)):
          %1 = load %0 : $*\(type)
          %2 = tuple ()
          return %2 : $()
        }
        """
        var items: [StxItem] = []
        let reader = StxReader(library.ctx, Array(sil.utf8), mode: .source)
        do { while let i = try reader.next() { items.append(i) } } catch { t.check(false, type, "\(error.message)") }
        stLoadAll(library, items, StUpstreamRun("", line: 0, [], nil)) { l, errors in
            for e in errors { t.check(false, type, e.message) }
            guard let f = l.module.function(named: "f" as String) else { t.check(false, type); return }
            let m = SoptPassManager(l.module, SoptOptions()), c = SoptContext(m, function: f)
            t.equal(BridgedPassContext(c.bridged).shouldExpand(f.arguments[0].type.objectType.bridged), expands, type)
        }
    }
}

/// Text without scopes: a variable is in its function's scope, which is alive as long as
/// there is an instruction in it.
private func stTestDebugVariables(_ t: Tests, _ library: StxTypeTable) {
    t.section("scopes")
    stRun(t, library, """
    import Builtin
    sil [ossa] @f : $@convention(thin) (Builtin.Int64, Builtin.Int64) -> Builtin.Int64 {
    bb0(%0 : $Builtin.Int64, %1 : $Builtin.Int64):
      debug_value %0 : $Builtin.Int64, var, name "x"
      %3 = builtin "xor_Int64"(%0 : $Builtin.Int64, %1 : $Builtin.Int64) : $Builtin.Int64
      return %3 : $Builtin.Int64
    }
    """, ["dead-debug-variable-elimination"]) { f in
        t.check(stHas(f["f"], "debug_value %0"), "the variable stays", f["f"] ?? "")
    }
}
