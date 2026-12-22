// Passes on small modules that are written as SIL text.

/// Loads it, runs the passes, verifies, and hands over the printed functions by name.
private func stRun(_ t: Tests, _ library: StxTypeTable, _ sil: String, _ passes: [String], wholeModule: Bool = true,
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
