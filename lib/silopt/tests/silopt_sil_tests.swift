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
    stTestCombine(t, library)
    stTestProgram(t, library)
    stTestCFG(t, library)
    stTestAggregates(t, library)
    stTestLoops(t, library)
    stTestBounds(t, library)
    stTestPhiArguments(t, library)
    stTestCounting(t, library)
    stTestInheritedWitness(t, library)
    stTestSelfType(t, library)
    stTestDestroyAddr(t, library)
    t.section("a variable made of one object twice")
    stRun(t, library, """
    import Builtin
    class B { @_hasStorage var n: Builtin.Int64 }
    class C : B {}
    struct Two { let a: B; let b: C }
    sil_global private @object : $C = {
      %initval = object $C ()
    }
    sil @twice : $@convention(thin) () -> () {
    bb0:
      %0 = global_value @object : $C
      strong_retain %0 : $C
      %1 = upcast %0 : $C to $B
      %2 = struct $Two (%1 : $B, %0 : $C)
      debug_value %2 : $Two, let, name "two"
      strong_release %0 : $C
      %5 = tuple ()
      return %5 : $()
    }
    """, ["sil-combine"]) { f in
        t.check(stCount(f["twice"], "strong_re") == 0 && stCount(f["twice"], "struct") == 0, "nothing counts it", f["twice"] ?? "")
    }
    t.section("an initialiser that is empty but for memory that nobody reads")
    let initializer = { (last: String) in """
    import Builtin
    struct Row { @_hasStorage var a: Builtin.Int64; @_hasStorage var b: Builtin.Int64 }
    sil_global private @token : $Builtin.Word
    sil_global @row : $Row
    sil_global @other : $Builtin.Int64
    sil [global_init_once_fn] @start : $@convention(c) (Builtin.RawPointer) -> () {
    bb0(%0 : $Builtin.RawPointer):
      %1 = alloc_stack $Row
      %2 = struct_element_addr %1 : $*Row, #Row.a
      %3 = builtin "prepareInitialization"(%2 : $*Builtin.Int64) : $()
      %4 = integer_literal $Builtin.Int64, 1
      store %4 to %2 : $*Builtin.Int64
      %6 = struct_element_addr %1 : $*Row, #Row.b
      store %4 to %6 : $*Builtin.Int64
      \(last)
      dealloc_stack %1 : $*Row
      %20 = tuple ()
      return %20 : $()
    }
    sil @get : $@convention(thin) () -> Builtin.Int64 {
    bb0:
      %0 = global_addr @token : $*Builtin.Word
      %1 = address_to_pointer %0 : $*Builtin.Word to $Builtin.RawPointer
      %2 = function_ref @start : $@convention(c) (Builtin.RawPointer) -> ()
      %3 = builtin "once"(%1 : $Builtin.RawPointer, %2 : $@convention(c) (Builtin.RawPointer) -> ()) : $Builtin.SILToken
      %4 = global_addr @row : $*Row depends_on %3
      %5 = struct_element_addr %4 : $*Row, #Row.b
      %6 = load %5 : $*Builtin.Int64
      return %6 : $Builtin.Int64
    }
    """ }
    stRun(t, library, initializer(""), ["sil-combine"]) { f in
        t.check(!stHas(f["start"], "alloc_stack") && !stHas(f["start"], "store") && !stHas(f["get"], "once") && stHas(f["get"], "global_addr @row"), "nothing is called", (f["start"] ?? "") + (f["get"] ?? ""))
    }
    stRun(t, library, initializer("""
    %8 = load %6 : $*Builtin.Int64
          %9 = global_addr @other : $*Builtin.Int64
          store %8 to %9 : $*Builtin.Int64
    """), ["sil-combine"]) { f in
        t.check(stHas(f["start"], "alloc_stack") && stHas(f["get"], "once"), "what is read stays, and so does the call", (f["start"] ?? "") + (f["get"] ?? ""))
    }
    t.section("an argument in parts")
    stRun(t, library, """
    import Builtin
    class D { @_hasStorage var a: D; @_hasStorage var b: D }
    struct Two { let a: D; let b: D }
    sil @use2 : $@convention(thin) (@guaranteed Two) -> ()
    sil @parts : $@convention(thin) (Builtin.Int1, @owned Two, @owned Two) -> () {
    bb0(%0 : $Builtin.Int1, %1 : $Two, %2 : $Two):
      %3 = function_ref @use2 : $@convention(thin) (@guaranteed Two) -> ()
      cond_br %0, bb1, bb2
    bb1:
      %5 = apply %3(%1) : $@convention(thin) (@guaranteed Two) -> ()
      br bb3(%1 : $Two)
    bb2:
      %7 = apply %3(%2) : $@convention(thin) (@guaranteed Two) -> ()
      br bb3(%2 : $Two)
    bb3(%9 : $Two):
      %10 = apply %3(%9) : $@convention(thin) (@guaranteed Two) -> ()
      release_value %9 : $Two
      %12 = tuple ()
      return %12 : $()
    }
    """, ["simplify-cfg"]) { f in
        t.check(stCount(f["parts"], "struct_extract") == 4 && !stHas(f["parts"], "#D."), "a struct has parts, a class has none", f["parts"] ?? "")
    }
    t.section("a closure that throws only by its type")
    stRun(t, library, """
    import Builtin
    import Swift
    sil @body : $@convention(thin) (Builtin.Int64) -> Builtin.Int64
    sil @converted : $@convention(thin) (Builtin.Int64) -> Builtin.Int64 {
    bb0(%0 : $Builtin.Int64):
      %1 = function_ref @body : $@convention(thin) (Builtin.Int64) -> Builtin.Int64
      %2 = partial_apply [callee_guaranteed] %1(%0) : $@convention(thin) (Builtin.Int64) -> Builtin.Int64
      %3 = convert_function %2 : $@callee_guaranteed () -> Builtin.Int64 to $@callee_guaranteed () -> (Builtin.Int64, @error any Error)
      %4 = apply [nothrow] %3() : $@callee_guaranteed () -> (Builtin.Int64, @error any Error)
      strong_release %3 : $@callee_guaranteed () -> (Builtin.Int64, @error any Error)
      return %4 : $Builtin.Int64
    }
    """, ["sil-combine"]) { f in
        t.check(stHas(f["converted"], "apply %") && !stHas(f["converted"], "nothrow"), "is called directly", f["converted"] ?? "")
    }
    t.section("a switch on a truth value")
    stRun(t, library, """
    import Builtin
    sil @truth : $@convention(thin) (Builtin.Int1, Builtin.Int64, Builtin.Int64) -> Builtin.Int64 {
    bb0(%0 : $Builtin.Int1, %1 : $Builtin.Int64, %2 : $Builtin.Int64):
      %3 = integer_literal $Builtin.Int1, -1
      switch_value %0 : $Builtin.Int1, case %3: bb1, default bb2
    bb1:
      br bb3(%1 : $Builtin.Int64)
    bb2:
      br bb3(%2 : $Builtin.Int64)
    bb3(%8 : $Builtin.Int64):
      return %8 : $Builtin.Int64
    }
    """, ["sil-combine"]) { f in
        t.check(stHas(f["truth"], "cond_br %0, bb1, bb2"), "is a branch", f["truth"] ?? "")
    }
    t.section("the payload of an enum that nobody owns")
    stRun(t, library, """
    import Builtin
    import Swift
    class C {}
    enum V { case number(Builtin.Int64); case object(C) }
    sil [ossa] @again : $@convention(thin) (Builtin.Int1, Builtin.Int64) -> @owned Optional<V> {
    bb0(%0 : $Builtin.Int1, %1 : $Builtin.Int64):
      cond_br %0, bb1, bb2
    bb1:
      %5 = enum $V, #V.number!enumelt, %1 : $Builtin.Int64
      %6 = enum $Optional<V>, #Optional.some!enumelt, %5 : $V
      br bb3(%6 : $Optional<V>)
    bb2:
      %8 = enum $Optional<V>, #Optional.none!enumelt
      br bb3(%8 : $Optional<V>)
    bb3(%9 : @owned $Optional<V>):
      switch_enum %9 : $Optional<V>, case #Optional.some!enumelt: bb4, case #Optional.none!enumelt: bb5
    bb4(%11 : @owned $V):
      %12 = enum $Optional<V>, #Optional.some!enumelt, %11 : $V
      br bb6(%12 : $Optional<V>)
    bb5:
      %14 = enum $Optional<V>, #Optional.none!enumelt
      br bb6(%14 : $Optional<V>)
    bb6(%16 : @owned $Optional<V>):
      return %16 : $Optional<V>
    }
    """, ["simplify-cfg"]) { f in
        t.check(!stHas(f["again"], "unchecked_enum_data"), "goes with its last use", f["again"] ?? "")
    }
    t.section("moves that separate nothing")
    stRun(t, library, """
    import Builtin
    class C {}
    sil @make : $@convention(thin) () -> @owned C
    sil @use : $@convention(thin) (@guaranteed C) -> ()
    sil [ossa] @plain : $@convention(thin) () -> () {
    bb0:
      %0 = function_ref @make : $@convention(thin) () -> @owned C
      %1 = apply %0() : $@convention(thin) () -> @owned C
      %2 = move_value [var_decl] %1 : $C
      %3 = function_ref @use : $@convention(thin) (@guaranteed C) -> ()
      %4 = apply %3(%2) : $@convention(thin) (@guaranteed C) -> ()
      destroy_value %2 : $C
      %6 = tuple ()
      return %6 : $()
    }
    sil [ossa] @variable : $@convention(thin) () -> () {
    bb0:
      %0 = function_ref @make : $@convention(thin) () -> @owned C
      %1 = apply %0() : $@convention(thin) () -> @owned C
      %2 = move_value [lexical] [var_decl] %1 : $C
      %3 = function_ref @use : $@convention(thin) (@guaranteed C) -> ()
      %4 = apply %3(%2) : $@convention(thin) (@guaranteed C) -> ()
      destroy_value %2 : $C
      %6 = tuple ()
      return %6 : $()
    }
    """, ["copy-propagation"]) { f in
        t.check(stCount(f["plain"], "move_value") == 0 && stCount(f["plain"], "destroy_value") == 1, "a move that says nothing", f["plain"] ?? "")
        t.check(stCount(f["variable"], "move_value [lexical]") == 1, "a variable's lifetime stays apart", f["variable"] ?? "")
    }
    t.section("copies that meet in phis")
    stRun(t, library, """
    import Builtin
    import Swift
    class C {}
    struct Pair { var a: C; var b: C }
    sil @use : $@convention(thin) (@guaranteed C) -> ()
    sil @take : $@convention(thin) (@owned C) -> ()
    sil @more : $@convention(thin) () -> Builtin.Int1
    sil [ossa] @loop : $@convention(thin) (@guaranteed Pair) -> () {
    bb0(%0 : @guaranteed $Pair):
      %1 = struct_extract %0 : $Pair, #Pair.a
      %2 = struct_extract %0 : $Pair, #Pair.b
      %3 = copy_value %1 : $C
      br bb1(%3 : $C)
    bb1(%5 : @owned $C):
      %6 = function_ref @use : $@convention(thin) (@guaranteed C) -> ()
      %7 = apply %6(%5) : $@convention(thin) (@guaranteed C) -> ()
      %8 = function_ref @more : $@convention(thin) () -> Builtin.Int1
      %9 = apply %8() : $@convention(thin) () -> Builtin.Int1
      cond_br %9, bb2, bb3
    bb2:
      %11 = apply %8() : $@convention(thin) () -> Builtin.Int1
      cond_br %11, bb4, bb5
    bb3:
      destroy_value %5 : $C
      %14 = tuple ()
      return %14 : $()
    bb4:
      destroy_value %5 : $C
      %17 = copy_value %2 : $C
      br bb6(%17 : $C)
    bb5:
      br bb6(%5 : $C)
    bb6(%20 : @owned $C):
      br bb1(%20 : $C)
    }
    sil [ossa] @parts : $@convention(thin) (@guaranteed Pair) -> () {
    bb0(%0 : @guaranteed $Pair):
      %1 = struct_extract %0 : $Pair, #Pair.a
      %2 = struct_extract %0 : $Pair, #Pair.b
      %3 = copy_value %1 : $C
      %4 = copy_value %2 : $C
      %5 = struct $Pair (%4 : $C, %3 : $C)
      (%6, %7) = destructure_struct %5 : $Pair
      %8 = function_ref @use : $@convention(thin) (@guaranteed C) -> ()
      %9 = apply %8(%6) : $@convention(thin) (@guaranteed C) -> ()
      destroy_value %6 : $C
      destroy_value %7 : $C
      %12 = tuple ()
      return %12 : $()
    }
    sil [ossa] @taken : $@convention(thin) (@guaranteed C, @owned C, Builtin.Int1) -> () {
    bb0(%0 : @guaranteed $C, %1 : @owned $C, %2 : $Builtin.Int1):
      cond_br %2, bb1, bb2
    bb1:
      %4 = copy_value %0 : $C
      br bb3(%4 : $C)
    bb2:
      %6 = copy_value %0 : $C
      br bb3(%6 : $C)
    bb3(%8 : @owned $C):
      %9 = function_ref @take : $@convention(thin) (@owned C) -> ()
      %10 = apply %9(%8) : $@convention(thin) (@owned C) -> ()
      cond_br %2, bb4, bb5
    bb4:
      %12 = copy_value %0 : $C
      destroy_value %1 : $C
      br bb6(%12 : $C)
    bb5:
      br bb6(%1 : $C)
    bb6(%16 : @owned $C):
      destroy_value %16 : $C
      %18 = tuple ()
      return %18 : $()
    }
    enum Maybe { case some(C); case none }
    sil [ossa] @nothing : $@convention(thin) (Builtin.Int1) -> () {
    bb0(%0 : $Builtin.Int1):
      cond_br %0, bb1, bb2
    bb1:
      %2 = enum $Maybe, #Maybe.none!enumelt
      br bb3(%2 : $Maybe)
    bb2:
      %4 = enum $Maybe, #Maybe.none!enumelt
      br bb3(%4 : $Maybe)
    bb3(%6 : @owned $Maybe):
      destroy_value %6 : $Maybe
      %8 = tuple ()
      return %8 : $()
    }
    """, ["semantic-arc-opts"]) { f in
        t.check(stHas(f["nothing"], "@owned $Maybe") && stCount(f["nothing"], "destroy_value") == 1, "only literals: stays owned", f["nothing"] ?? "")
        for n in ["loop", "parts"] {
            t.check(stCount(f[n], "copy_value") == 0 && stCount(f[n], "destroy_value") == 0, "\(n): borrowed all the time", f[n] ?? "")
        }
        t.check(stCount(f["loop"], "borrowed ") == 2, "with a borrowed-from for each phi", f["loop"] ?? "")
        t.check(stCount(f["taken"], "copy_value") == 3 && stCount(f["taken"], "destroy_value") == 2, "consumed, or owned from elsewhere: as it was", f["taken"] ?? "")
    }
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

private func stCount(_ f: String?, _ s: String) -> Int {
    guard let f else { return -1 }
    var n = 0
    for l in f.split(separator: "\n") where stHas(String(l), s) { n += 1 }
    return n
}

/// sil-combine: what the vendored tests of upstream don't show.
private func stTestCombine(_ t: Tests, _ library: StxTypeTable) {
    t.section("sil-combine")
    stRun(t, library, """
    import Builtin
    import Swift
    class C {}
    struct Pair { var a: C; var n: Int }
    enum Three { case none; case one(C); case two }
    sil @use : $@convention(thin) (@guaranteed C) -> ()
    sil @take : $@convention(thin) (@owned C) -> ()
    sil [ossa] @parts : $@convention(thin) (@in_guaranteed Pair) -> Int {
    bb0(%0 : $*Pair):
      %1 = load [copy] %0 : $*Pair
      %2 = begin_borrow %1 : $Pair
      %3 = struct_extract %2 : $Pair, #Pair.n
      end_borrow %2 : $Pair
      destroy_value %1 : $Pair
      return %3 : $Int
    }
    sil [ossa] @twice : $@convention(thin) (@guaranteed C, Builtin.Int1) -> () {
    bb0(%0 : @guaranteed $C, %1 : $Builtin.Int1):
      %2 = copy_value %0 : $C
      %3 = copy_value %2 : $C
      destroy_value %2 : $C
      %5 = function_ref @use : $@convention(thin) (@guaranteed C) -> ()
      cond_br %1, bb1, bb2
    bb1:
      %7 = apply %5(%3) : $@convention(thin) (@guaranteed C) -> ()
      br bb3
    bb2:
      br bb3
    bb3:
      destroy_value %3 : $C
      %11 = tuple ()
      return %11 : $()
    }
    sil [ossa] @last : $@convention(thin) (@owned C) -> () {
    bb0(%0 : @owned $C):
      %1 = copy_value %0 : $C
      %2 = function_ref @take : $@convention(thin) (@owned C) -> ()
      %3 = apply %2(%1) : $@convention(thin) (@owned C) -> ()
      destroy_value %0 : $C
      %5 = tuple ()
      return %5 : $()
    }
    sil [ossa] @branch : $@convention(thin) (@owned Three) -> Builtin.Int1 {
    bb0(%0 : @owned $Three):
      %1 = integer_literal $Builtin.Int1, -1
      %2 = integer_literal $Builtin.Int1, 0
      %3 = begin_borrow %0 : $Three
      %4 = select_enum %3 : $Three, case #Three.none!enumelt: %1, default %2 : $Builtin.Int1
      end_borrow %3 : $Three
      cond_br %4, bb1, bb2
    bb1:
      br bb3(%1 : $Builtin.Int1)
    bb2:
      br bb3(%2 : $Builtin.Int1)
    bb3(%10 : $Builtin.Int1):
      destroy_value %0 : $Three
      return %10 : $Builtin.Int1
    }
    sil [ossa] @tested : $@convention(thin) (@in_guaranteed Three) -> Builtin.Int1 {
    bb0(%0 : $*Three):
      %1 = integer_literal $Builtin.Int1, -1
      %2 = integer_literal $Builtin.Int1, 0
      %3 = select_enum_addr %0 : $*Three, case #Three.none!enumelt: %1, default %2 : $Builtin.Int1
      return %3 : $Builtin.Int1
    }
    sil @lowered : $@convention(thin) (@in_guaranteed Three) -> Builtin.Int1 {
    bb0(%0 : $*Three):
      %1 = integer_literal $Builtin.Int1, -1
      %2 = integer_literal $Builtin.Int1, 0
      %3 = select_enum_addr %0 : $*Three, case #Three.none!enumelt: %1, default %2 : $Builtin.Int1
      return %3 : $Builtin.Int1
    }
    sil [ossa] @opaque : $@convention(thin) <T> (@in_guaranteed Optional<T>) -> Builtin.Int1 {
    bb0(%0 : $*Optional<T>):
      %1 = integer_literal $Builtin.Int1, -1
      %2 = integer_literal $Builtin.Int1, 0
      %3 = select_enum_addr %0 : $*Optional<T>, case #Optional.none!enumelt: %1, default %2 : $Builtin.Int1
      return %3 : $Builtin.Int1
    }
    sil [ossa] @unknown : $@convention(thin) (Builtin.RawPointer) -> Builtin.Int1 {
    bb0(%0 : $Builtin.RawPointer):
      %1 = builtin "ptrtoint_Int64"(%0 : $Builtin.RawPointer) : $Builtin.Int64
      %2 = integer_literal $Builtin.Int64, 0
      %3 = builtin "cmp_eq_Int64"(%1 : $Builtin.Int64, %2 : $Builtin.Int64) : $Builtin.Int1
      return %3 : $Builtin.Int1
    }
    """, ["sil-combine"]) { f in
        t.check(stHas(f["parts"], "#Pair.n") && stCount(f["parts"], "load ") == 1 && !stHas(f["parts"], "[copy]"), "only the part is loaded", f["parts"] ?? "")
        t.check(!stHas(f["twice"], "copy_value") && !stHas(f["twice"], "destroy_value"), "a guaranteed argument needs no copies", f["twice"] ?? "")
        t.check(!stHas(f["last"], "copy_value") && !stHas(f["last"], "destroy_value"), "the last use consumes", f["last"] ?? "")
        t.check(stHas(f["branch"], "switch_enum") && !stHas(f["branch"], "select_enum"), "a branch on a case", f["branch"] ?? "")
        t.check(stHas(f["tested"], "load_borrow") && stHas(f["tested"], "end_borrow") && stHas(f["tested"], "select_enum ") && !stHas(f["tested"], "select_enum_addr"),
                "the case of an enum in memory, of its value", f["tested"] ?? "")
        t.check(stHas(f["lowered"], "load ") && stHas(f["lowered"], "select_enum ") && !stHas(f["lowered"], "borrow"), "and without ownership", f["lowered"] ?? "")
        t.check(stHas(f["opaque"], "select_enum_addr") && !stHas(f["opaque"], "load"), "not of a value that can't be loaded", f["opaque"] ?? "")
        t.check(stHas(f["unknown"], "cmp_eq"), "a pointer that may be null", f["unknown"] ?? "")
    }
}

/// Dead functions and the inliner's decisions.
private func stTestProgram(_ t: Tests, _ library: StxTypeTable) {
    let sil = """
    import Builtin
    import Swift
    import SwiftShims
    sil hidden [noinline] [ossa] @leaf : $@convention(thin) (Builtin.Int64) -> Builtin.Int64 {
    bb0(%0 : $Builtin.Int64):
      return %0 : $Builtin.Int64
    }
    sil hidden [ossa] @small : $@convention(thin) (Builtin.Int64) -> Builtin.Int64 {
    bb0(%0 : $Builtin.Int64):
      %1 = function_ref @leaf : $@convention(thin) (Builtin.Int64) -> Builtin.Int64
      %2 = apply %1(%0) : $@convention(thin) (Builtin.Int64) -> Builtin.Int64
      return %2 : $Builtin.Int64
    }
    sil hidden [ossa] @ping : $@convention(thin) () -> () {
    bb0:
      %0 = function_ref @pong : $@convention(thin) () -> ()
      %1 = apply %0() : $@convention(thin) () -> ()
      return %1 : $()
    }
    sil hidden [ossa] @pong : $@convention(thin) () -> () {
    bb0:
      %0 = function_ref @ping : $@convention(thin) () -> ()
      %1 = apply %0() : $@convention(thin) () -> ()
      return %1 : $()
    }
    sil [ossa] @top : $@convention(thin) (Builtin.Int64) -> Builtin.Int64 {
    bb0(%0 : $Builtin.Int64):
      %1 = function_ref @small : $@convention(thin) (Builtin.Int64) -> Builtin.Int64
      %2 = apply %1(%0) : $@convention(thin) (Builtin.Int64) -> Builtin.Int64
      return %2 : $Builtin.Int64
    }
    """
    t.section("dead functions and inlining")
    stRun(t, library, sil, ["sil-deadfuncelim"]) { f in
        t.check(f["ping"] == nil && f["pong"] == nil, "functions that only call each other go")
        t.check(f["top"] != nil && f["small"] != nil && f["leaf"] != nil, "what is called stays")
    }
    stRun(t, library, sil, ["inline", "sil-deadfuncelim"]) { f in
        t.check(stCount(f["top"], "apply") == 1 && stHas(f["top"], "@leaf"), "a small function is inlined, [noinline] is not", f["top"] ?? "")
        t.check(f["small"] == nil, "and then is dead")
    }
    // The value comes later in the list than what uses it, which is used itself.
    stRun(t, library, """
    import Builtin
    sil [ossa] @f : $@convention(thin) (Builtin.Int64) -> () {
    bb0(%0 : $Builtin.Int64):
      %1 = integer_literal $Builtin.Int1, -1
      cond_br %1, bb1, bb4
    bb1:
      br bb5
    bb2:
      %4 = builtin "add_Int64"(%9 : $Builtin.Int64, %0 : $Builtin.Int64) : $Builtin.Int64
      %5 = builtin "add_Int64"(%4 : $Builtin.Int64, %0 : $Builtin.Int64) : $Builtin.Int64
      %6 = builtin "add_Int64"(%5 : $Builtin.Int64, %4 : $Builtin.Int64) : $Builtin.Int64
      br bb5
    bb4:
      %9 = builtin "add_Int64"(%0 : $Builtin.Int64, %0 : $Builtin.Int64) : $Builtin.Int64
      br bb2
    bb5:
      %11 = tuple ()
      return %11 : $()
    }
    """, ["diagnose-unreachable"]) { f in
        t.check(f["f"] != nil && !stHas(f["f"], "add_Int64"), "blocks that nothing leads to, in any order", f["f"] ?? "")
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

private func stTestCFG(_ t: Tests, _ library: StxTypeTable) {
    let sil = """
    import Builtin
    import Swift
    import SwiftShims
    class C {}
    sil [ossa] @use : $@convention(thin) (@guaranteed C, Builtin.Int64) -> ()
    sil [ossa] @known : $@convention(thin) (Builtin.Int1, @guaranteed C, Builtin.Int64) -> Builtin.Int64 {
    bb0(%0 : $Builtin.Int1, %1 : @guaranteed $C, %2 : $Builtin.Int64):
      cond_br %0, bb1, bb2
    bb1:
      %4 = copy_value %1 : $C
      %5 = enum $Optional<C>, #Optional.some!enumelt, %4 : $C
      br bb3(%5 : $Optional<C>)
    bb2:
      %7 = enum $Optional<C>, #Optional.none!enumelt
      br bb3(%7 : $Optional<C>)
    bb3(%9 : @owned $Optional<C>):
      %10 = integer_literal $Builtin.Int64, 3
      %11 = builtin "xor_Int64"(%2 : $Builtin.Int64, %10 : $Builtin.Int64) : $Builtin.Int64
      switch_enum %9 : $Optional<C>, case #Optional.some!enumelt: bb4, case #Optional.none!enumelt: bb5
    bb4(%13 : @owned $C):
      %14 = function_ref @use : $@convention(thin) (@guaranteed C, Builtin.Int64) -> ()
      %15 = apply %14(%13, %11) : $@convention(thin) (@guaranteed C, Builtin.Int64) -> ()
      destroy_value %13 : $C
      br bb6
    bb5:
      br bb6
    bb6:
      return %11 : $Builtin.Int64
    }
    sil [ossa] @loop : $@convention(thin) (Builtin.Int1) -> () {
    bb0(%0 : $Builtin.Int1):
      %1 = integer_literal $Builtin.Int1, -1
      br bb1(%1 : $Builtin.Int1)
    bb1(%3 : $Builtin.Int1):
      cond_br %3, bb2, bb3
    bb2:
      br bb1(%0 : $Builtin.Int1)
    bb3:
      %6 = tuple ()
      return %6 : $()
    }
    sil [ossa] @twice : $@convention(thin) (Builtin.Int1, Builtin.Int64, Builtin.Int64) -> Builtin.Int64 {
    bb0(%0 : $Builtin.Int1, %1 : $Builtin.Int64, %2 : $Builtin.Int64):
      %3 = function_ref @use : $@convention(thin) (@guaranteed C, Builtin.Int64) -> ()
      cond_br %0, bb1, bb2
    bb1:
      %5 = alloc_ref $C
      %6 = apply %3(%5, %1) : $@convention(thin) (@guaranteed C, Builtin.Int64) -> ()
      destroy_value %5 : $C
      br bb3
    bb2:
      br bb3
    bb3:
      cond_br %0, bb4, bb5
    bb4:
      br bb6(%1 : $Builtin.Int64)
    bb5:
      br bb6(%2 : $Builtin.Int64)
    bb6(%13 : $Builtin.Int64):
      return %13 : $Builtin.Int64
    }
    sil [ossa] @deadloop : $@convention(thin) (Builtin.Int1, Builtin.Int1) -> Builtin.Int1 {
    bb0(%0 : $Builtin.Int1, %1 : $Builtin.Int1):
      cond_br %0, bb1, bb2
    bb1:
      %3 = integer_literal $Builtin.Int1, -1
      br bb3(%3 : $Builtin.Int1)
    bb2:
      br bb3(%1 : $Builtin.Int1)
    bb3(%6 : $Builtin.Int1):
      cond_br %6, bb4, bb5
    bb4:
      %8 = integer_literal $Builtin.Int1, 0
      cond_br %8, bb6, bb9
    bb5:
      br bb10(%0 : $Builtin.Int1)
    bb6:
      br bb7
    bb7:
      cond_fail %6 : $Builtin.Int1, "in the loop"
      cond_br %0, bb8, bb11
    bb8:
      br bb7
    bb9:
      br bb10(%6 : $Builtin.Int1)
    bb11:
      br bb10(%6 : $Builtin.Int1)
    bb10(%20 : $Builtin.Int1):
      return %20 : $Builtin.Int1
    }
    sil [ossa] @failure : $@convention(thin) (Builtin.Int1, Builtin.Int64) -> Builtin.Int64 {
    bb0(%0 : $Builtin.Int1, %1 : $Builtin.Int64):
      cond_br %0, bb1, bb2
    bb1:
      %3 = integer_literal $Builtin.Int1, -1
      cond_fail %3 : $Builtin.Int1, "no"
      unreachable
    bb2:
      return %1 : $Builtin.Int64
    }
    enum One { case only }
    sil [ossa] @onecase : $@convention(thin) (Builtin.Int1, One) -> () {
    bb0(%0 : $Builtin.Int1, %1 : $One):
      br bb1(%1 : $One)
    bb1(%3 : $One):
      switch_enum %3 : $One, case #One.only!enumelt: bb2
    bb2:
      switch_enum %3 : $One, case #One.only!enumelt: bb3
    bb3:
      %6 = enum $One, #One.only!enumelt
      cond_br %0, bb4, bb5
    bb4:
      %8 = tuple ()
      return %8 : $()
    bb5:
      br bb1(%6 : $One)
    }
    class Base {}
    class Derived : Base {}
    class Big {}
    sil @make : $@convention(thin) () -> @owned Derived
    sil @makebig : $@convention(thin) () -> @owned Big
    sil @cantthrow : $@convention(thin) () -> @owned Optional<Base> {
    bb0:
      %0 = function_ref @make : $@convention(thin) () -> @owned Derived
      %1 = convert_function %0 : $@convention(thin) () -> @owned Derived to $@convention(thin) () -> (@owned Optional<Base>, @error Error)
      try_apply %1() : $@convention(thin) () -> (@owned Optional<Base>, @error Error), normal bb1, error bb2
    bb1(%3 : $Optional<Base>):
      return %3 : $Optional<Base>
    bb2(%5 : $Error):
      unreachable
    }
    sil @cantthrowbig : $@convention(thin) () -> @owned Optional<Big> {
    bb0:
      %0 = function_ref @makebig : $@convention(thin) () -> @owned Big
      %1 = convert_function %0 : $@convention(thin) () -> @owned Big to $@convention(thin) () -> (@owned Optional<Big>, @error Error)
      try_apply %1() : $@convention(thin) () -> (@owned Optional<Big>, @error Error), normal bb1, error bb2
    bb1(%3 : $Optional<Big>):
      return %3 : $Optional<Big>
    bb2(%5 : $Error):
      unreachable
    }
    """
    t.section("control flow")
    stRun(t, library, sil, ["simplify-cfg"]) { f in
        t.check(!stHas(f["known"], "switch_enum"), "a known enum is not switched on again", f["known"] ?? "")
        t.check(stCount(f["known"], "return") == 1, "the return is not copied")
        t.check(stHas(f["loop"], "cond_br") && stCount(f["loop"], "cond_br") == 1, "a loop stays as it is", f["loop"] ?? "")
        t.check(stCount(f["twice"], "cond_br") == 2, "threading by dominance is for the other pass")
        t.check(f["deadloop"] != nil && !stHas(f["deadloop"], "cond_fail"), "a loop that can't be reached", f["deadloop"] ?? "")
        for (n, last) in [("cantthrow", "upcast"), ("cantthrowbig", "enum $Optional<Big>")] {
            t.check(!stHas(f[n], "try_apply") && stHas(f[n], "enum $Optional") && stHas(f[n], last) && !stHas(f[n], "unchecked_"), "a call that can't throw, with another result: \(n)", f[n] ?? "")
        }
        t.check(!stHas(f["failure"], "cond_br") && stHas(f["failure"], "cond_fail %0"), "a way that must fail", f["failure"] ?? "")
    }
    stRun(t, library, sil, ["jumpthread-simplify-cfg"]) { f in
        t.check(stCount(f["twice"], "cond_br") == 1, "the same condition is asked once", f["twice"] ?? "")
        t.check(f["onecase"] != nil && !stHas(f["onecase"], "switch_enum"), "a switch with one way out", f["onecase"] ?? "")
    }
}

private func stTestLoops(_ t: Tests, _ library: StxTypeTable) {
    func loop(_ name: String, _ from: Int, _ step: String, _ compare: String, _ to: Int, ends: Bool) -> String {
        """
        sil [ossa] @\(name) : $@convention(thin) () -> Builtin.Int64 {
        bb0:
          %0 = integer_literal $Builtin.Int64, \(from)
          %1 = integer_literal $Builtin.Int64, 1
          %2 = integer_literal $Builtin.Int64, \(to)
          %3 = integer_literal $Builtin.Int1, -1
          br bb1(%0 : $Builtin.Int64)
        bb1(%5 : $Builtin.Int64):
          %6 = function_ref @use : $@convention(thin) (Builtin.Int64) -> ()
          %7 = apply %6(%5) : $@convention(thin) (Builtin.Int64) -> ()
          %8 = builtin "\(step)_with_overflow_Int64"(%5 : $Builtin.Int64, %1 : $Builtin.Int64, %3 : $Builtin.Int1) : $(Builtin.Int64, Builtin.Int1)
          %9 = tuple_extract %8 : $(Builtin.Int64, Builtin.Int1), 0
          %10 = builtin "cmp_\(compare)_Int64"(%9 : $Builtin.Int64, %2 : $Builtin.Int64) : $Builtin.Int1
          cond_br %10, \(ends ? "bb3, bb2" : "bb2, bb3")
        bb2:
          br bb1(%9 : $Builtin.Int64)
        bb3:
          return %9 : $Builtin.Int64
        }

        """
    }
    var sil = """
    import Builtin
    import Swift
    import SwiftShims
    class C {}
    struct Pair { var c: C; var n: Builtin.Int64 }
    sil @use : $@convention(thin) (Builtin.Int64) -> ()
    sil [ossa] @marked : $@convention(thin) (@inout Pair, @inout_aliasable Pair) -> Builtin.Int64 {
    bb0(%0 : $*Pair, %1 : $*Pair):
      %2 = begin_access [modify] [static] %0 : $*Pair
      %3 = struct_element_addr %2 : $*Pair, #Pair.n
      %4 = begin_access [read] [unsafe] %3 : $*Builtin.Int64
      %5 = load [trivial] %4 : $*Builtin.Int64
      end_access %4 : $*Builtin.Int64
      end_access %2 : $*Pair
      %8 = begin_access [read] [dynamic] %1 : $*Pair
      end_access %8 : $*Pair
      return %5 : $Builtin.Int64
    }

    """
    // Name, first, step, comparison, limit, whether true ends it; how often the body runs, 0: stays a loop.
    let loops: [(String, Int, String, String, Int, Bool, Int)] = [
        ("eq", 0, "sadd", "eq", 5, true, 5), ("ne", 2, "uadd", "ne", 5, false, 3), ("lt", 0, "sadd", "slt", 4, false, 4),
        ("le", 0, "sadd", "sle", 4, false, 5), ("down", 6, "ssub", "sgt", 3, false, 3), ("downge", 6, "ssub", "sge", 3, false, 4),
        ("negative", -2, "sadd", "eq", 1, true, 3), ("many", 0, "sadd", "eq", 33, true, 0), ("most", 0, "sadd", "eq", 32, true, 32),
        ("wraps", 5, "sadd", "eq", 2, true, 0), ("same", 5, "sadd", "eq", 5, true, 0),
        ("far", Int.min, "sadd", "eq", Int.max, true, 0),
    ]
    for (n, from, step, compare, to, ends, _) in loops { sil += loop(n, from, step, compare, to, ends: ends) }
    stRun(t, library, sil, ["loop-unroll"]) { f in
        for (n, _, _, _, _, _, rounds) in loops {
            t.check(stCount(f[n], "apply") == max(rounds, 1), "unrolled \(rounds) times: \(n)", f[n] ?? "")
            t.check(rounds == 0 || rounds == stCount(f[n], "cond_br") + 1, "the last round leaves: \(n)", f[n] ?? "")
        }
    }
    // Once unrolled, the counter is known: nothing is left to ask.
    stRun(t, library, sil, ["loop-unroll", "sil-combine", "simplify-cfg", "sil-combine"]) { f in
        for (n, _, _, _, _, _, rounds) in loops where rounds > 0 {
            t.check(stCount(f[n], "apply") == rounds && !stHas(f[n], "cond_br"), "folded after unrolling: \(n)", f[n] ?? "")
        }
    }
    stRun(t, library, sil, ["access-marker-elim"]) { f in
        t.check(f["marked"] != nil && !stHas(f["marked"], "_access") && stHas(f["marked"], "struct_element_addr %0"), "no markers are left", f["marked"] ?? "")
    }
}

/// How often a check of an array is made in front of a loop and in it.
private func stChecks(_ f: String?) -> (before: Int, inside: Int) {
    guard let f else { return (-1, -1) }
    var before = 0, inside = 0, isInside = false
    for l in f.split(separator: "\n") {
        let line = String(l)
        if line.hasPrefix("bb1(") { isInside = true }
        if stHas(line, "(Int, Bool, @guaranteed") && stHas(line, "apply") { if isInside { inside += 1 } else { before += 1 } }
    }
    return (before, inside)
}

private func stTestBounds(_ t: Tests, _ library: StxTypeTable) {
    t.section("checks of indices")
    /// for i in start ..< end, with the test at the end. `guards`: what is known in front.
    func loop(_ name: String, start: String = "%z", end: String = "%n", guards: String = "", checksStep: Bool = true, index: String = "%i",
              before: String = "", body: String = "", then: String = "", array: String = "%0", type: String = "Array<Int>") -> String {
        """
        sil @\(name) : $@convention(thin) (@guaranteed Array<Int>, @inout Array<Int>, Builtin.Int64, Builtin.Int64, Builtin.Int1, @guaranteed C, @guaranteed ArraySlice<Int>) -> () {
        bb0(%0 : $Array<Int>, %1 : $*Array<Int>, %2 : $Builtin.Int64, %3 : $Builtin.Int64, %4 : $Builtin.Int1, %5 : $C, %6 : $ArraySlice<Int>):
          %z = integer_literal $Builtin.Int64, 0
          %one = integer_literal $Builtin.Int64, 1
          %five = integer_literal $Builtin.Int64, 5
          %true = integer_literal $Builtin.Int1, -1
          %native = struct $Bool (%true : $Builtin.Int1)
          %count = function_ref @count : $@convention(method) (@guaranteed Array<Int>) -> Int
          %c = apply %count(%0) : $@convention(method) (@guaranteed Array<Int>) -> Int
          %n = struct_extract %c : $Int, #Int._value
          %slicecount = function_ref @slicecount : $@convention(method) (@guaranteed ArraySlice<Int>) -> Int
          %sc = apply %slicecount(%6) : $@convention(method) (@guaranteed ArraySlice<Int>) -> Int
          %sn = struct_extract %sc : $Int, #Int._value
          %check = function_ref @check\(type == "Array<Int>" ? "" : "slice") : $@convention(method) (Int, Bool, @guaranteed \(type)) -> _DependenceToken
          %use = function_ref @use : $@convention(thin) (Builtin.Int64) -> ()
          \(guards)
          br bb1(\(start) : $Builtin.Int64)
        bb1(%i : $Builtin.Int64):
          \(before)
          %x = struct $Int (\(index) : $Builtin.Int64)
          %d = apply %check(%x, %native, \(array)) : $@convention(method) (Int, Bool, @guaranteed \(type)) -> _DependenceToken
          \(body)
          br bb2
        bb2:
          \(then)
          %s = builtin "sadd_with_overflow_Int64"(%i : $Builtin.Int64, %one : $Builtin.Int64, %true : $Builtin.Int1) : $(Builtin.Int64, Builtin.Int1)
          %next = tuple_extract %s : $(Builtin.Int64, Builtin.Int1), 0
          \(checksStep ? "%o = tuple_extract %s : $(Builtin.Int64, Builtin.Int1), 1\n  cond_fail %o : $Builtin.Int1, \"step\"" : "")
          %e = builtin "cmp_eq_Int64"(%next : $Builtin.Int64, \(end) : $Builtin.Int64) : $Builtin.Int1
          cond_br %e, bb4, bb3
        bb3:
          br bb1(%next : $Builtin.Int64)
        bb4:
          %r = tuple ()
          return %r : $()
        }

        """
    }
    func compare(_ how: String, _ a: String, _ b: String, fails: Bool) -> String {
        "%g\(how)\(fails ? "f" : "t") = builtin \"cmp_\(how)_Int64\"(\(a) : $Builtin.Int64, \(b) : $Builtin.Int64) : $Builtin.Int1\n  "
            + (fails ? "cond_fail %g\(how)f : $Builtin.Int1, \"range\"" : "%not\(how) = builtin \"xor_Int1\"(%g\(how)t : $Builtin.Int1, %true : $Builtin.Int1) : $Builtin.Int1\n  cond_fail %not\(how) : $Builtin.Int1, \"range\"")
    }
    func add(_ a: String, _ b: String, checked: Bool = true) -> String {
        """
        %a = builtin "sadd_with_overflow_Int64"(\(a) : $Builtin.Int64, \(b) : $Builtin.Int64, %true : $Builtin.Int1) : $(Builtin.Int64, Builtin.Int1)
          %ai = tuple_extract %a : $(Builtin.Int64, Builtin.Int1), 0
          %ao = tuple_extract %a : $(Builtin.Int64, Builtin.Int1), 1
          \(checked ? "cond_fail %ao : $Builtin.Int1, \"add\"" : "")
        """
    }
    let call = "%u = apply %use(%i) : $@convention(thin) (Builtin.Int64) -> ()", load = "%l = load %1 : $*Array<Int>"
    let below = compare("slt", "%2", "%3", fails: false), notEmpty = compare("eq", "%z", "%n", fails: true)
    func change(_ f: String) -> String {
        "%m = function_ref @\(f) : $@convention(method) (@inout Array<Int>) -> ()\n  %mu = apply %m(%1) : $@convention(method) (@inout Array<Int>) -> ()"
    }
    // The checks that must be left in front of the loop and in it.
    let cases: [(String, Int, Int, String)] = [
        ("counts", 0, 0, loop("counts", guards: notEmpty)),
        ("countsnostep", 0, 0, loop("countsnostep", guards: notEmpty, checksStep: false)),
        ("mayBeEmpty", 0, 1, loop("mayBeEmpty", checksStep: false)),
        ("mayBeEmptyChecked", 0, 0, loop("mayBeEmptyChecked")),
        ("fromOne", 2, 0, loop("fromOne", start: "%one", guards: compare("slt", "%one", "%n", fails: false))),
        ("range", 2, 0, loop("range", start: "%2", end: "%3", guards: below)),
        ("rangenostep", 2, 0, loop("rangenostep", start: "%2", end: "%3", guards: below, checksStep: false)),
        // `from` <= `to` alone isn't enough without a checked step.
        ("rangele", 0, 1, loop("rangele", start: "%2", end: "%3", guards: compare("sle", "%2", "%3", fails: false), checksStep: false)),
        ("rangelene", 2, 0, loop("rangelene", start: "%2", end: "%3", guards: compare("sle", "%2", "%3", fails: false) + "\n  " + compare("eq", "%2", "%3", fails: true), checksStep: false)),
        ("rangegt", 0, 1, loop("rangegt", start: "%2", end: "%3", guards: compare("sgt", "%2", "%3", fails: false), checksStep: false)),
        ("unsigned", 0, 1, loop("unsigned", start: "%2", end: "%3", guards: compare("ult", "%2", "%3", fails: false), checksStep: false)),
        ("literals", 2, 0, loop("literals", end: "%five", checksStep: false)),
        ("literalsWrong", 0, 1, loop("literalsWrong", start: "%five", end: "%one", checksStep: false)),
        ("offset", 2, 0, loop("offset", guards: notEmpty, index: "%ai", before: add("%i", "%2"))),
        ("offsetFirst", 2, 0, loop("offsetFirst", guards: notEmpty, index: "%ai", before: add("%2", "%i"))),
        ("offsetWraps", 0, 1, loop("offsetWraps", guards: notEmpty, index: "%ai", before: add("%i", "%2", checked: false))),
        ("plusOne", 2, 0, loop("plusOne", guards: notEmpty, index: "%ai", before: add("%i", "%one", checked: false))),
        ("doubled", 0, 1, loop("doubled", guards: notEmpty, index: "%ai", before: add("%i", "%i"))),
        ("invariant", 1, 0, loop("invariant", end: "%3", guards: "", index: "%2")),
        ("sideEffect", 0, 0, loop("sideEffect", guards: notEmpty, body: call)),
        ("sliceCount", 2, 0, loop("sliceCount", end: "%sn", guards: compare("eq", "%z", "%sn", fails: true), array: "%6", type: "ArraySlice<Int>")),
        ("loaded", 2, 0, loop("loaded", guards: notEmpty, before: load, array: "%l")),
        ("loadedCall", 0, 1, loop("loadedCall", guards: notEmpty, before: load, body: call, array: "%l")),
        ("loadedShrinks", 0, 1, loop("loadedShrinks", guards: notEmpty, before: load, body: change("shrink"), array: "%l")),
        ("loadedMutable", 2, 0, loop("loadedMutable", guards: notEmpty, before: load, body: change("mutable"), array: "%l")),
        ("loadedStore", 0, 1, loop("loadedStore", guards: notEmpty, before: load, body: "store %0 to %1 : $*Array<Int>", array: "%l")),
        ("loadedRelease", 0, 1, loop("loadedRelease", guards: notEmpty, before: load, body: "strong_retain %5 : $C\n  strong_release %5 : $C", array: "%l")),
        ("loadedOwnRelease", 2, 0, loop("loadedOwnRelease", guards: notEmpty, before: load, body: "retain_value %l : $Array<Int>\n  release_value %l : $Array<Int>", array: "%l")),
        ("shrinksOther", 0, 0, loop("shrinksOther", guards: notEmpty, body: change("shrink"))),
    ]
    var sil = """
    import Builtin
    import Swift
    import SwiftShims
    class C {}
    struct _DependenceToken {}
    sil @use : $@convention(thin) (Builtin.Int64) -> ()
    sil [_semantics "array.get_count"] @count : $@convention(method) (@guaranteed Array<Int>) -> Int
    sil [_semantics "array.get_count"] @slicecount : $@convention(method) (@guaranteed ArraySlice<Int>) -> Int
    sil [_semantics "array.check_subscript"] @check : $@convention(method) (Int, Bool, @guaranteed Array<Int>) -> _DependenceToken
    sil [_semantics "array.check_subscript"] @checkslice : $@convention(method) (Int, Bool, @guaranteed ArraySlice<Int>) -> _DependenceToken
    sil [_semantics "array.make_mutable"] @mutable : $@convention(method) (@inout Array<Int>) -> ()
    sil [_semantics "array.mutate_unknown"] @shrink : $@convention(method) (@inout Array<Int>) -> ()

    """
    for c in cases { sil += c.3 }
    // Two ways out: only a check that can't fail may go.
    sil += loop("leavesCount", guards: notEmpty, body: "cond_br %4, bb6, bb5\nbb6:\n  unreachable\nbb5:")
    sil += loop("leavesRange", start: "%2", end: "%3", guards: below, body: "cond_br %4, bb6, bb5\nbb6:\n  unreachable\nbb5:")
    sil += loop("inOneRound", start: "%2", end: "%3", guards: below, before: "cond_br %4, bb6, bb7\nbb7:\n  br bb2\nbb6:")
    sil += loop("inOneRoundCount", guards: notEmpty, before: "cond_br %4, bb6, bb7\nbb7:\n  br bb2\nbb6:")
    sil += """
    sil @straight : $@convention(thin) (@inout Array<Int>, Int, Int) -> () {
    bb0(%0 : $*Array<Int>, %1 : $Int, %2 : $Int):
      %3 = integer_literal $Builtin.Int1, -1
      %4 = struct $Bool (%3 : $Builtin.Int1)
      %5 = function_ref @check : $@convention(method) (Int, Bool, @guaranteed Array<Int>) -> _DependenceToken
      %6 = load %0 : $*Array<Int>
      %7 = apply %5(%1, %4, %6) : $@convention(method) (Int, Bool, @guaranteed Array<Int>) -> _DependenceToken
      %8 = apply %5(%2, %4, %6) : $@convention(method) (Int, Bool, @guaranteed Array<Int>) -> _DependenceToken
      %9 = load %0 : $*Array<Int>
      %10 = apply %5(%1, %4, %9) : $@convention(method) (Int, Bool, @guaranteed Array<Int>) -> _DependenceToken
      %11 = function_ref @shrink : $@convention(method) (@inout Array<Int>) -> ()
      %12 = apply %11(%0) : $@convention(method) (@inout Array<Int>) -> ()
      %13 = load %0 : $*Array<Int>
      %14 = apply %5(%1, %4, %13) : $@convention(method) (Int, Bool, @guaranteed Array<Int>) -> _DependenceToken
      br bb1(%1 : $Int)
    bb1(%16 : $Int):
      %17 = tuple ()
      return %17 : $()
    }

    """
    stRun(t, library, sil, ["bcopts"]) { f in
        for (n, before, inside, _) in cases {
            let c = stChecks(f[n])
            t.check(c == (before, inside), "\(n): \(before) checks in front of the loop, \(inside) in it", "\(c.before), \(c.inside)\n" + (f[n] ?? ""))
        }
        t.check(stHas(f["mayBeEmptyChecked"], "loop induction variable overflowed"), "an empty range still fails", f["mayBeEmptyChecked"] ?? "")
        t.check(!stHas(f["countsnostep"], "loop induction") && !stHas(f["counts"], "\"step\""), "the step can't overflow", f["counts"] ?? "")
        for (n, inside) in [("leavesCount", 0), ("leavesRange", 1), ("inOneRound", 1), ("inOneRoundCount", 0)] {
            t.check(stChecks(f[n]) == (0, inside), "not done in every round: \(n)", f[n] ?? "")
        }
        t.check(stChecks(f["straight"]).before == 3, "the same check again", f["straight"] ?? "")
    }

    // The count of an array that is made in the function.
    func made(_ name: String, _ make: String, _ uses: String) -> String {
        """
        sil [ossa] @\(name) : $@convention(thin) (Int, Int, @inout Array<Int>) -> Int {
        bb0(%0 : $Int, %1 : $Int, %2 : $*Array<Int>):
          %c = function_ref @count : $@convention(method) (@guaranteed Array<Int>) -> Int
          \(make)
          \(uses)
          %n = apply %c(%a) : $@convention(method) (@guaranteed Array<Int>) -> Int
          destroy_value %a : $Array<Int>
          return %n : $Int
        }

        """
    }
    let room = """
    %f = function_ref @room : $@convention(thin) (Int) -> (@owned Array<Int>, UnsafeMutablePointer<Int>)
      %t = apply %f(%0) : $@convention(thin) (Int) -> (@owned Array<Int>, UnsafeMutablePointer<Int>)
      (%a, %p) = destructure_tuple %t : $(Array<Int>, UnsafeMutablePointer<Int>)
    """
    let borrow = "%b = begin_borrow %a : $Array<Int>\n  end_borrow %b : $Array<Int>"
    let repeated = """
    %m = metatype $@thin Array<Int>.Type
      %f = function_ref @repeated : $@convention(method) (Int, Int, @thin Array<Int>.Type) -> @owned Array<Int>
      %a = apply %f(%1, %0, %m) : $@convention(method) (Int, Int, @thin Array<Int>.Type) -> @owned Array<Int>
    """
    let counts: [(StaticString, Bool, String)] = [
        ("roomCount", true, made("roomCount", room, borrow)),
        ("repeatedCount", true, made("repeatedCount", repeated, "")),
        ("keptCount", false, made("keptCount", room, "%k = function_ref @keep : $@convention(thin) (@guaranteed Array<Int>) -> ()\n  %r = apply %k(%a) : $@convention(thin) (@guaranteed Array<Int>) -> ()")),
        ("copiedCount", false, made("copiedCount", room, "%k = copy_value %a : $Array<Int>\n  store %k to [assign] %2 : $*Array<Int>")),
        ("givenCount", false, made("givenCount", "%a = load [copy] %2 : $*Array<Int>", "")),
    ]
    var countSIL = """
    import Builtin
    import Swift
    import SwiftShims
    sil [_semantics "array.get_count"] @count : $@convention(method) (@guaranteed Array<Int>) -> Int
    sil [_semantics "array.uninitialized"] @room : $@convention(thin) (Int) -> (@owned Array<Int>, UnsafeMutablePointer<Int>)
    sil [_semantics "array.init"] @repeated : $@convention(method) (Int, Int, @thin Array<Int>.Type) -> @owned Array<Int>
    sil @keep : $@convention(thin) (@guaranteed Array<Int>) -> ()

    """
    for c in counts { countSIL += c.2 }
    stRun(t, library, countSIL, ["array-count-propagation"]) { f in
        for (n, known, _) in counts {
            let text = f["\(n)"] ?? ""
            t.check(stHas(text, "return %0") == known && stHas(text, "apply %3") != known, "the count of an array: \(n)", text)
        }
    }

    // The address of memory from builtin "stackAlloc" in a variable, inside of an alloc_stack.
    stRun(t, library, """
    import Builtin
    import Swift
    import SwiftShims
    sil [ossa] @temporary : $@convention(thin) (Builtin.Word) -> () {
    bb0(%0 : $Builtin.Word):
      %1 = alloc_stack $Int
      %2 = builtin "stackAlloc"(%0 : $Builtin.Word, %0 : $Builtin.Word, %0 : $Builtin.Word) : $Builtin.RawPointer
      %3 = move_value [var_decl] %2 : $Builtin.RawPointer
      debug_value %3 : $Builtin.RawPointer, let, name "address"
      %5 = builtin "stackDealloc"(%3 : $Builtin.RawPointer) : $()
      extend_lifetime %3 : $Builtin.RawPointer
      dealloc_stack %1 : $*Int
      %8 = tuple ()
      return %8 : $()
    }
    """, ["silgen-cleanup", "mandatory-allocbox-to-stack"]) { f in
        t.check(stHas(f["temporary"], "stackDealloc"), "it is one of the function's allocations", f["temporary"] ?? "")
    }

    // Objects that are only written to.
    func dead(_ name: String, _ make: String, _ uses: String) -> String {
        """
        sil @\(name) : $@convention(thin) (Int, @guaranteed C, @inout Int) -> () {
        bb0(%0 : $Int, %1 : $C, %2 : $*Int):
          \(make)
          store %0 to %a : $*Int
          \(uses)
          %r = tuple ()
          return %r : $()
        }

        """
    }
    let object = "%o = alloc_ref [stack] $D\n  %u = upcast %o : $D to $C\n  %a = ref_element_addr %u : $C, #C.n"
    let gone = "%d = begin_dealloc_ref %o : $D of %o : $D\n  dealloc_ref %d : $D\n  dealloc_stack_ref %o : $D"
    let memory = "%s = alloc_stack $Int\n  %a = begin_access [modify] [static] %s : $*Int"
    let gone2 = "end_access %a : $*Int\n  dealloc_stack %s : $*Int"
    let objects: [(StaticString, Bool, String)] = [
        ("writtenObject", true, dead("writtenObject", object, "%c = end_cow_mutation %u : $C\n  fix_lifetime %c : $C\n  " + gone)),
        ("readObject", false, dead("readObject", object, "%l = load %a : $*Int\n  store %l to %2 : $*Int\n  " + gone)),
        ("holdingObject", false, dead("holdingObject", object, "%k = ref_element_addr %o : $D, #D.c\n  strong_retain %1 : $C\n  store %1 to %k : $*C\n  " + gone)),
        ("passedObject", false, dead("passedObject", object, "%f = function_ref @look : $@convention(thin) (@guaranteed C) -> ()\n  %x = apply %f(%u) : $@convention(thin) (@guaranteed C) -> ()\n  " + gone)),
        ("releasedObject", false, dead("releasedObject", "%o = alloc_ref $D\n  %u = upcast %o : $D to $C\n  %a = ref_element_addr %u : $C, #C.n", "strong_release %o : $D")),
        ("writtenMemory", true, dead("writtenMemory", memory, gone2)),
        ("copiedMemory", false, dead("copiedMemory", memory, "copy_addr %a to %2 : $*Int\n  " + gone2)),
        ("escapingMemory", false, dead("escapingMemory", memory, "%p = address_to_pointer %a : $*Int to $Builtin.RawPointer\n  %q = alloc_stack $Builtin.RawPointer\n  store %p to %q : $*Builtin.RawPointer\n  %l = load %q : $*Builtin.RawPointer\n  fix_lifetime %l : $Builtin.RawPointer\n  dealloc_stack %q : $*Builtin.RawPointer\n  " + gone2)),
    ]
    var objectSIL = """
    import Builtin
    import Swift
    import SwiftShims
    class C { var n: Int }
    class D : C { var c: C }
    sil @look : $@convention(thin) (@guaranteed C) -> ()

    """
    for o in objects { objectSIL += o.2 }
    stRun(t, library, objectSIL, ["deadobject-elim"]) { f in
        for (n, isDead, _) in objects {
            let text = f["\(n)"] ?? ""
            t.check(text != "" && (stHas(text, "alloc_") || stHas(text, "store")) != isDead, "\(n): \(isDead ? "goes" : "stays")", text)
        }
    }

    // Loops with the test at the start.
    func early(_ name: String, header: String = "", body: String = "", exit: String = "", result: String = "%i") -> String {
        """
        sil @\(name) : $@convention(thin) (Builtin.Int64, Builtin.Int1, @guaranteed C) -> Builtin.Int64 {
        bb0(%0 : $Builtin.Int64, %1 : $Builtin.Int1, %2 : $C):
          %z = integer_literal $Builtin.Int64, 0
          br bb1(%z : $Builtin.Int64)
        bb1(%i : $Builtin.Int64):
          \(header)
          %use = function_ref @use : $@convention(thin) (Builtin.Int64) -> ()
          %one = integer_literal $Builtin.Int64, 1
          %e = builtin "cmp_eq_Int64"(%i : $Builtin.Int64, %0 : $Builtin.Int64) : $Builtin.Int1
          cond_br %e, bb4, bb2
        bb2:
          \(body)
          %u = apply %use(%i) : $@convention(thin) (Builtin.Int64) -> ()
          %n = builtin "add_Int64"(%i : $Builtin.Int64, %one : $Builtin.Int64) : $Builtin.Int64
          br bb1(%n : $Builtin.Int64)
        bb4:
          \(exit.isEmpty ? "return \(result) : $Builtin.Int64" : exit)
        }

        """
    }
    var rotated = """
    import Builtin
    import Swift
    import SwiftShims
    class C {}
    sil @use : $@convention(thin) (Builtin.Int64) -> ()

    """
    rotated += early("rotates") + early("usesHeader", header: "%h = builtin \"xor_Int64\"(%i : $Builtin.Int64, %0 : $Builtin.Int64) : $Builtin.Int64", result: "%h")
    rotated += early("stops", exit: "unreachable") + early("stack", header: "%st = alloc_stack $Int\n  dealloc_stack %st : $*Int")
    rotated += early("bodyLeaves", body: "cond_br %1, bb5, bb3\nbb5:\n  unreachable\nbb3:")
    rotated += early("twoWaysBack", body: "cond_br %1, bb5, bb3\nbb5:\n  br bb1(%0 : $Builtin.Int64)\nbb3:", result: "%i")
    rotated += early("nested", body: """
        br bb6(%z : $Builtin.Int64)
        bb6(%j : $Builtin.Int64):
          %f = builtin "cmp_eq_Int64"(%j : $Builtin.Int64, %i : $Builtin.Int64) : $Builtin.Int1
          cond_br %f, bb8, bb7
        bb7:
          %v = apply %use(%j) : $@convention(thin) (Builtin.Int64) -> ()
          %k = builtin "add_Int64"(%j : $Builtin.Int64, %one : $Builtin.Int64) : $Builtin.Int64
          br bb6(%k : $Builtin.Int64)
        bb8:
        """)
    stRun(t, library, rotated, ["loop-rotate"]) { f in
        for (n, tests) in [("rotates", 2), ("usesHeader", 2), ("stops", 1), ("stack", 1), ("bodyLeaves", 2), ("nested", 4)] {
            t.check(stCount(f[n], "cond_br") == tests, "\(n): \(tests) tests", f[n] ?? "")
        }
        t.check(stCount(f["nested"], "apply") == 2 && stCount(f["rotates"], "apply") == 1, "only the test is copied", f["nested"] ?? "")
        t.check(stHas(f["usesHeader"], "return"), "a value from the header after the loop", f["usesHeader"] ?? "")
        t.check(stCount(f["twoWaysBack"], "cond_br") == 3, "two ways back become one", f["twoWaysBack"] ?? "")
    }
}

/// redundant-phi-elimination and phi-expansion: what upstream's tests don't show.
private func stTestPhiArguments(_ t: Tests, _ library: StxTypeTable) {
    t.section("arguments of blocks")
    let head = """
    import Builtin
    import Swift
    class C {}
    struct Pair { var c: C; var n: Builtin.Int64 }
    struct Outer { var p: Pair; var m: Builtin.Int64 }
    struct Twice { var a: Pair; var b: Pair }
    sil @get : $@convention(thin) () -> Builtin.Int64
    sil @use : $@convention(thin) (Builtin.Int64) -> ()

    """
    /// Two values that go around a loop.
    func loop(_ name: String, _ x: String, _ y: String, _ nextX: String, _ nextY: String, body: String = "") -> String {
        """
        sil @\(name) : $@convention(thin) (Builtin.Int64, Builtin.Int64, @in_guaranteed Builtin.Int64) -> () {
        bb0(%0 : $Builtin.Int64, %1 : $Builtin.Int64, %2 : $*Builtin.Int64):
          %one = integer_literal $Builtin.Int64, 1
          %get = function_ref @get : $@convention(thin) () -> Builtin.Int64
          %use = function_ref @use : $@convention(thin) (Builtin.Int64) -> ()
          br bb1(\(x) : $Builtin.Int64, \(y) : $Builtin.Int64)
        bb1(%x : $Builtin.Int64, %y : $Builtin.Int64):
          %u = apply %use(%x) : $@convention(thin) (Builtin.Int64) -> ()
          %v = apply %use(%y) : $@convention(thin) (Builtin.Int64) -> ()
          %nx = builtin "add_Int64"(%x : $Builtin.Int64, %one : $Builtin.Int64) : $Builtin.Int64
          %ny = builtin "add_Int64"(%y : $Builtin.Int64, %one : $Builtin.Int64) : $Builtin.Int64
          \(body)
          %e = builtin "cmp_eq_Int64"(%x : $Builtin.Int64, %1 : $Builtin.Int64) : $Builtin.Int1
          cond_br %e, bb3, bb2
        bb2:
          br bb1(\(nextX) : $Builtin.Int64, \(nextY) : $Builtin.Int64)
        bb3:
          %r = tuple ()
          return %r : $()
        }

        """
    }
    func chain(_ v: String, _ n: Int) -> String {
        (0 ..< n).map { "%\(v)\($0) = builtin \"xor_Int64\"(\($0 == 0 ? "%n" + v : "%\(v)\($0 - 1)") : $Builtin.Int64, %1 : $Builtin.Int64) : $Builtin.Int64" }.joined(separator: "\n")
    }
    let twice: [(String, Int, String)] = [
        ("counters", 1, loop("counters", "%0", "%0", "%nx", "%ny")),
        ("crossed", 1, loop("crossed", "%0", "%0", "%ny", "%nx")),
        ("starts", 2, loop("starts", "%0", "%1", "%nx", "%ny")),
        ("crossedStarts", 2, loop("crossedStarts", "%0", "%1", "%ny", "%nx")),
        ("steps", 2, loop("steps", "%0", "%0", "%nx", "%y")),
        ("operands", 2, loop("operands", "%0", "%0", "%a", "%b", body: """
            %a = builtin "sub_Int64"(%x : $Builtin.Int64, %one : $Builtin.Int64) : $Builtin.Int64
            %b = builtin "sub_Int64"(%one : $Builtin.Int64, %y : $Builtin.Int64) : $Builtin.Int64
            """)),
        ("loads", 2, loop("loads", "%0", "%0", "%a", "%b", body: "%a = load %2 : $*Builtin.Int64\n%b = load %2 : $*Builtin.Int64")),
        ("calls", 2, loop("calls", "%0", "%0", "%a", "%b", body: "%a = apply %get() : $@convention(thin) () -> Builtin.Int64\n%b = apply %get() : $@convention(thin) () -> Builtin.Int64")),
        ("short", 1, loop("short", "%0", "%0", "%x9", "%y9", body: chain("x", 10) + "\n" + chain("y", 10))),
        ("long", 2, loop("long", "%0", "%0", "%x99", "%y99", body: chain("x", 100) + "\n" + chain("y", 100))),
    ]
    stRun(t, library, head + twice.map { $0.2 }.joined(), ["redundant-phi-elimination"]) { f in
        for (n, count, _) in twice {
            let one = stHas(f[n], "br bb1(%0 : $Builtin.Int64)\n")
            t.check(one == (count == 1), "\(n): \(count) arguments", f[n] ?? "")
        }
    }

    /// A pair that goes through `n` blocks.
    func pairs(_ name: String, _ n: Int, _ end: String) -> String {
        var s = """
        sil @\(name) : $@convention(thin) (Builtin.Int1, @guaranteed Pair, @guaranteed Pair) -> Builtin.Int64 {
        bb0(%0 : $Builtin.Int1, %1 : $Pair, %2 : $Pair):
          cond_br %0, bba, bbb
        bba:
          br bb1(%1 : $Pair)
        bbb:
          br bb1(%2 : $Pair)

        """
        for i in 1 ..< n { s += "bb\(i)(%p\(i) : $Pair):\n  br bb\(i + 1)(%p\(i) : $Pair)\n" }
        return s + "bb\(n)(%p : $Pair):\n  \(end)\n}\n\n"
    }
    let field = "%f = struct_extract %p : $Pair, #Pair.n\n  return %f : $Builtin.Int64"
    var structs = head + pairs("one", 1, field) + pairs("three", 3, field) + pairs("endless", 1000, field)
    structs += pairs("both", 2, "%c = struct_extract %p : $Pair, #Pair.c\n  strong_retain %c : $C\n  strong_release %c : $C\n  " + field)
    structs += pairs("whole", 2, "retain_value %p : $Pair\n  release_value %p : $Pair\n  " + field)
    structs += pairs("shown", 2, "debug_value %p : $Pair, let, name \"pair\"\n  " + field)
    // One debug_value with the argument twice: both operands change at a time.
    structs += pairs("twice", 2, """
      debug_value (%p : $Pair, %p : $Pair), let, name "two", type $Twice, transform {
      bb0(%0 : $Pair, %1 : $Pair):
        %2 = struct $Twice (%0 : $Pair, %1 : $Pair)
        return %2 : $Twice
      }
      debug_value %p : $Pair, let, name "pair"

    """ + field)
    structs += """
    sil @nested : $@convention(thin) (Builtin.Int1, @guaranteed Outer, @guaranteed Outer) -> Builtin.Int64 {
    bb0(%0 : $Builtin.Int1, %1 : $Outer, %2 : $Outer):
      br bb1(%1 : $Outer)
    bb1(%3 : $Outer):
      %4 = struct_extract %3 : $Outer, #Outer.p
      %5 = struct_extract %4 : $Pair, #Pair.n
      cond_br %0, bb2, bb3
    bb2:
      br bb1(%3 : $Outer)
    bb3:
      return %5 : $Builtin.Int64
    }
    """
    stRun(t, library, structs, ["phi-expansion"]) { f in
        for n in ["one", "three", "shown", "twice"] {
            t.check(stCount(f[n], "struct_extract") == 2 && !stHas(f[n], ": $Pair):  "), "\(n): only the field is passed on", f[n] ?? "")
        }
        t.check(stHas(f["shown"], "debug_value") && stHas(f["shown"], "name \"pair\"") && stHas(f["shown"], "debug_value (undef : $C, %10 : $Builtin.Int64)") && stHas(f["shown"], "struct $Pair (%0"), "the debugger still sees it", f["shown"] ?? "")
        t.check(stCount(f["twice"], "debug_value") == 2 && stHas(f["twice"], "name \"two\"") && stHas(f["twice"], "name \"pair\""), "a variable that has it twice", f["twice"] ?? "")
        for n in ["both", "whole"] { t.check(!stHas(f[n], "bb1(%4 : $Builtin.Int64)") && stHas(f[n], " : $Pair):"), "\(n): the struct stays", f[n] ?? "") }
        t.check(stHas(f["endless"], "return"), "a long chain")
        t.check(stCount(f["nested"], "struct_extract") == 2 && !stHas(f["nested"], "bb1(%3 : $Outer)"), "a struct in a struct", f["nested"] ?? "")
    }
}

/// The value of `Self.self` in a class isn't the type that is written there.
private func stTestSelfType(_ t: Tests, _ library: StxTypeTable) {
    t.section("Self of a class")
    var sil = """
    import Builtin
    import Swift
    class Base { class func count() -> Builtin.Int64 }
    class Leaf : Base { override class func count() -> Builtin.Int64 }
    sil @base_count : $@convention(method) (@thick Base.Type) -> Builtin.Int64
    sil @leaf_count : $@convention(method) (@thick Leaf.Type) -> Builtin.Int64
    sil_vtable Base { #Base.count: (Base.Type) -> () -> Builtin.Int64 : @base_count }
    sil_vtable Leaf { #Base.count: (Base.Type) -> () -> Builtin.Int64 : @leaf_count [override] }

    """
    for (name, type) in [("written", "Base"), ("own", "@dynamic_self Base")] {
        sil += """
        sil @\(name) : $@convention(method) (@guaranteed Base) -> Builtin.Int64 {
        bb0(%0 : $Base):
          %1 = metatype $@thick \(type).Type
          %2 = \(name == "own" ? "upcast %1 : $@thick @dynamic_self Base.Type to $@thick Base.Type" : "metatype $@thick Base.Type")
          %3 = class_method %2 : $@thick Base.Type, #Base.count : (Base.Type) -> () -> Builtin.Int64, $@convention(method) (@thick Base.Type) -> Builtin.Int64
          %4 = apply %3(%2) : $@convention(method) (@thick Base.Type) -> Builtin.Int64
          return %4 : $Builtin.Int64
        }

        """
    }
    stRun(t, library, sil, ["devirtualizer"]) { f in
        t.check(stHas(f["written"], "function_ref @base_count") && !stHas(f["written"], "class_method"), "the type itself is known", f["written"] ?? "")
        t.check(stHas(f["own"], "class_method") && !stHas(f["own"], "@base_count"), "Self may be a subclass", f["own"] ?? "")
    }
    // A method that asks for Self has it from its last parameter. Elsewhere that is something else.
    let methods = """
    import Builtin
    import Swift
    class Base {}
    sil [always_inline] @method : $@convention(method) (@guaranteed Base) -> @thick Base.Type {
    bb0(%0 : $Base):
      %1 = metatype $@thick @dynamic_self Base.Type
      %2 = upcast %1 : $@thick @dynamic_self Base.Type to $@thick Base.Type
      return %2 : $@thick Base.Type
    }
    sil @elsewhere : $@convention(thin) (@guaranteed Base, Builtin.Int64) -> @thick Base.Type {
    bb0(%0 : $Base, %1 : $Builtin.Int64):
      %2 = function_ref @method : $@convention(method) (@guaranteed Base) -> @thick Base.Type
      %3 = apply %2(%0) : $@convention(method) (@guaranteed Base) -> @thick Base.Type
      return %3 : $@thick Base.Type
    }
    sil @last : $@convention(thin) (Builtin.Int64, @guaranteed Base) -> @thick Base.Type {
    bb0(%0 : $Builtin.Int64, %1 : $Base):
      %2 = function_ref @method : $@convention(method) (@guaranteed Base) -> @thick Base.Type
      %3 = apply %2(%1) : $@convention(method) (@guaranteed Base) -> @thick Base.Type
      return %3 : $@thick Base.Type
    }
    sil @other : $@convention(method) (@guaranteed Base, @guaranteed Base) -> @thick Base.Type {
    bb0(%0 : $Base, %1 : $Base):
      %2 = function_ref @method : $@convention(method) (@guaranteed Base) -> @thick Base.Type
      %3 = apply %2(%0) : $@convention(method) (@guaranteed Base) -> @thick Base.Type
      return %3 : $@thick Base.Type
    }
    """
    stRun(t, library, methods, ["inline"]) { f in
        t.check(stHas(f["elsewhere"], "apply"), "a function without Self", f["elsewhere"] ?? "")
        t.check(stHas(f["other"], "apply"), "another object's Self", f["other"] ?? "")
        t.check(!stHas(f["last"], "apply") && stHas(f["last"], "metatype $@thick @dynamic_self Base.Type"), "the same object, and last", f["last"] ?? "")
    }
}

/// The witness that a class inherits takes the superclass's metatype.
private func stTestInheritedWitness(_ t: Tests, _ library: StxTypeTable) {
    t.section("inherited witnesses")
    var sil = """
    import Builtin
    import Swift
    protocol Counts { static func count() -> Builtin.Int64 }
    class Base : Counts { class func count() -> Builtin.Int64 }
    class Middle : Base {}
    class Leaf : Middle {}
    sil @base_count : $@convention(witness_method: Counts) (@thick Base.Type) -> Builtin.Int64
    sil_witness_table hidden Base: Counts module main {
      method #Counts.count: <Self where Self : Counts> (Self.Type) -> () -> Builtin.Int64 : @base_count
    }

    """
    for c in ["Base", "Middle", "Leaf"] {
        sil += """
        sil [ossa] @of\(c) : $@convention(thin) (@thick \(c).Type) -> Builtin.Int64 {
        bb0(%0 : $@thick \(c).Type):
          %1 = witness_method $\(c), #Counts.count : <Self where Self : Counts> (Self.Type) -> () -> Builtin.Int64 : $@convention(witness_method: Counts) <τ_0_0 where τ_0_0 : Counts> (@thick τ_0_0.Type) -> Builtin.Int64
          %2 = apply %1<\(c)>(%0) : $@convention(witness_method: Counts) <τ_0_0 where τ_0_0 : Counts> (@thick τ_0_0.Type) -> Builtin.Int64
          return %2 : $Builtin.Int64
        }

        """
    }
    stRun(t, library, sil, ["devirtualizer"]) { f in
        for c in ["Base", "Middle", "Leaf"] {
            let b = f["of" + c]
            t.check(stHas(b, "function_ref @base_count") && !stHas(b, "witness_method $") && stHas(b, "upcast %0 : $@thick \(c).Type to $@thick Base.Type") == (c != "Base"), c, b ?? "")
        }
    }
    // From a generic superclass: the witness's parameters are the superclass's, not the class.
    sil = """
    import Builtin
    import Swift
    protocol Counts {
      static func count() -> Builtin.Int64
      func add<U>(_ u: U) -> Builtin.Int64
    }
    class Box<T> : Counts { class func count() -> Builtin.Int64; func add<U>(_ u: U) -> Builtin.Int64 }
    class Two<A, B> : Box<(B, A)> {}
    class Half<B> : Two<Builtin.Int8, B> {}
    class Leaf : Half<Builtin.Int16> {}
    class Bytes : Box<Builtin.Int8> {}
    sil @box_count : $@convention(witness_method: Counts) <τ_0_0> (@thick Box<τ_0_0>.Type) -> Builtin.Int64
    sil @box_add : $@convention(witness_method: Counts) <τ_0_0><τ_1_0> (@in_guaranteed τ_1_0, @in_guaranteed Box<τ_0_0>) -> Builtin.Int64
    sil_witness_table hidden <T> Box<T>: Counts module main {
      method #Counts.count: <Self where Self : Counts> (Self.Type) -> () -> Builtin.Int64 : @box_count
      method #Counts.add: <Self where Self : Counts><U> (Self) -> (U) -> Builtin.Int64 : @box_add
    }

    """
    let types = [("box", "Box<Builtin.Int8>", "Builtin.Int8"), ("bytes", "Bytes", "Builtin.Int8"), ("two", "Two<Builtin.Int8, Builtin.Int32>", "(Builtin.Int32, Builtin.Int8)"),
                 ("half", "Half<Builtin.Int64>", "(Builtin.Int64, Builtin.Int8)"), ("leaf", "Leaf", "(Builtin.Int16, Builtin.Int8)")]
    for (n, c, _) in types {
        sil += """
        sil [ossa] @count_\(n) : $@convention(thin) (@thick \(c).Type) -> Builtin.Int64 {
        bb0(%0 : $@thick \(c).Type):
          %1 = witness_method $\(c), #Counts.count : <Self where Self : Counts> (Self.Type) -> () -> Builtin.Int64 : $@convention(witness_method: Counts) <τ_0_0 where τ_0_0 : Counts> (@thick τ_0_0.Type) -> Builtin.Int64
          %2 = apply %1<\(c)>(%0) : $@convention(witness_method: Counts) <τ_0_0 where τ_0_0 : Counts> (@thick τ_0_0.Type) -> Builtin.Int64
          return %2 : $Builtin.Int64
        }
        sil [ossa] @add_\(n) : $@convention(thin) (@in_guaranteed Builtin.Word, @in_guaranteed \(c)) -> Builtin.Int64 {
        bb0(%0 : $*Builtin.Word, %1 : $*\(c)):
          %2 = witness_method $\(c), #Counts.add : <Self where Self : Counts><U> (Self) -> (U) -> Builtin.Int64 : $@convention(witness_method: Counts) <τ_0_0 where τ_0_0 : Counts><τ_1_0> (@in_guaranteed τ_1_0, @in_guaranteed τ_0_0) -> Builtin.Int64
          %3 = apply %2<\(c), Builtin.Word>(%0, %1) : $@convention(witness_method: Counts) <τ_0_0 where τ_0_0 : Counts><τ_1_0> (@in_guaranteed τ_1_0, @in_guaranteed τ_0_0) -> Builtin.Int64
          return %3 : $Builtin.Int64
        }

        """
    }
    stRun(t, library, sil, ["devirtualizer"]) { f in
        for (n, _, a) in types {
            let count = f["count_" + n], add = f["add_" + n]
            t.check(stHas(count, "function_ref @box_count") && stHas(count, "<\(a)>(") && !stHas(count, "witness_method $"), "count of " + n, count ?? "")
            t.check(stHas(add, "function_ref @box_add") && stHas(add, "<\(a), Builtin.Word>(") && !stHas(add, "witness_method $"), "add of " + n, add ?? "")
        }
    }
}

/// destroy-addr-hoisting: what upstream's tests don't show.
private func stTestDestroyAddr(_ t: Tests, _ library: StxTypeTable) {
    t.section("destroys of memory")
    var sil = """
    import Builtin
    import Swift
    class C {}
    struct Pair { var a: C; var b: C }
    sil @unknown : $@convention(thin) () -> ()
    sil [ossa] @nothing : $@convention(thin) () -> () {
    bb0:
      %0 = tuple ()
      return %0 : $()
    }
    sil @use : $@convention(thin) (@guaranteed C) -> ()

    // The old value goes before the call that can't see it, and not before the other one.
    sil [ossa] @assign : $@convention(thin) (@inout C, @owned C) -> () {
    bb0(%0 : $*C, %1 : @owned $C):
      %2 = function_ref @unknown : $@convention(thin) () -> ()
      %3 = apply %2() : $@convention(thin) () -> ()
      %4 = function_ref @nothing : $@convention(thin) () -> ()
      %5 = apply %4() : $@convention(thin) () -> ()
      store %1 to [assign] %0 : $*C
      %7 = tuple ()
      return %7 : $()
    }
    sil [ossa] @stays : $@convention(thin) (@inout C, @owned C) -> () {
    bb0(%0 : $*C, %1 : @owned $C):
      %2 = load [copy] %0 : $*C
      %3 = function_ref @use : $@convention(thin) (@guaranteed C) -> ()
      %4 = apply %3(%2) : $@convention(thin) (@guaranteed C) -> ()
      destroy_value %2 : $C
      %6 = load_borrow %0 : $*C
      %7 = apply %3(%6) : $@convention(thin) (@guaranteed C) -> ()
      end_borrow %6 : $C
      store %1 to [assign] %0 : $*C
      %10 = tuple ()
      return %10 : $()
    }
    sil [ossa] @copies : $@convention(thin) (@inout C, @in_guaranteed C) -> () {
    bb0(%0 : $*C, %1 : $*C):
      copy_addr %1 to %0 : $*C
      %3 = tuple ()
      return %3 : $()
    }
    // A variable that lives to the end of its scope: the call may see its deinit.
    sil [ossa] @scope : $@convention(thin) (@owned C) -> () {
    bb0(%0 : @owned $C):
      %1 = alloc_stack [lexical] [var_decl] $C, let, name "x"
      store %0 to [init] %1 : $*C
      %3 = function_ref @unknown : $@convention(thin) () -> ()
      %4 = apply %3() : $@convention(thin) () -> ()
      %5 = function_ref @nothing : $@convention(thin) () -> ()
      %6 = apply %5() : $@convention(thin) () -> ()
      destroy_addr %1 : $*C
      dealloc_stack %1 : $*C
      %9 = tuple ()
      return %9 : $()
    }
    // One half is taken elsewhere: the load of the other half may not take it all.
    sil [ossa] @half : $@convention(thin) (@owned Pair) -> @owned C {
    bb0(%0 : @owned $Pair):
      %1 = alloc_stack $Pair
      store %0 to [init] %1 : $*Pair
      %3 = struct_element_addr %1 : $*Pair, #Pair.a
      %4 = load [copy] %3 : $*C
      destroy_addr %1 : $*Pair
      dealloc_stack %1 : $*Pair
      return %4 : $C
    }
    // Both ends of the branch destroy it: once before the branch.
    sil [ossa] @branch : $@convention(thin) (@in C, Builtin.Int1) -> () {
    bb0(%0 : $*C, %1 : $Builtin.Int1):
      %2 = function_ref @unknown : $@convention(thin) () -> ()
      %3 = apply %2() : $@convention(thin) () -> ()
      cond_br %1, bb1, bb2
    bb1:
      destroy_addr %0 : $*C
      br bb3
    bb2:
      destroy_addr %0 : $*C
      br bb3
    bb3:
      %8 = tuple ()
      return %8 : $()
    }
    // One of them has a use: the destroys stay on both sides.
    sil [ossa] @oneside : $@convention(thin) (@in C, Builtin.Int1) -> () {
    bb0(%0 : $*C, %1 : $Builtin.Int1):
      cond_br %1, bb1, bb2
    bb1:
      %3 = load_borrow %0 : $*C
      %4 = function_ref @use : $@convention(thin) (@guaranteed C) -> ()
      %5 = apply %4(%3) : $@convention(thin) (@guaranteed C) -> ()
      end_borrow %3 : $C
      destroy_addr %0 : $*C
      br bb3
    bb2:
      %9 = function_ref @nothing : $@convention(thin) () -> ()
      %10 = apply %9() : $@convention(thin) () -> ()
      destroy_addr %0 : $*C
      br bb3
    bb3:
      %13 = tuple ()
      return %13 : $()
    }

    // What the call returns is still in the memory, and so is a part of it.
    sil @borrows : $@convention(thin) (@in_guaranteed Pair) -> @guaranteed Pair
    sil [ossa] @borrowed : $@convention(thin) (@in Pair) -> () {
    bb0(%0 : $*Pair):
      %1 = function_ref @borrows : $@convention(thin) (@in_guaranteed Pair) -> @guaranteed Pair
      %2 = apply %1(%0) : $@convention(thin) (@in_guaranteed Pair) -> @guaranteed Pair
      %3 = struct_extract %2 : $Pair, #Pair.a
      fix_lifetime %3 : $C
      destroy_addr %0 : $*Pair
      %6 = tuple ()
      return %6 : $()
    }

    """
    // `x = x`: a destroy that goes up without its copy leaves nothing to copy.
    sil += """
    struct One { var c: C }
    class Node { @_hasStorage var next: One }
    sil [ossa] @itself : $@convention(thin) <T> (@inout T) -> () {
    bb0(%0 : $*T):
      %1 = function_ref @nothing : $@convention(thin) () -> ()
      %2 = apply %1() : $@convention(thin) () -> ()
      copy_addr %0 to %0 : $*T
      %4 = tuple ()
      return %4 : $()
    }
    // The load would become a take.
    sil [ossa] @loaded : $@convention(thin) (@inout C) -> @owned C {
    bb0(%0 : $*C):
      %1 = load [copy] %0 : $*C
      %2 = function_ref @nothing : $@convention(thin) () -> ()
      %3 = apply %2() : $@convention(thin) () -> ()
      copy_addr %0 to %0 : $*C
      return %1 : $C
    }
    sil [ossa] @ofpart : $@convention(thin) (@inout One) -> () {
    bb0(%0 : $*One):
      %1 = struct_element_addr %0 : $*One, #One.c
      %2 = unchecked_addr_cast %1 : $*C to $*One
      %3 = function_ref @nothing : $@convention(thin) () -> ()
      %4 = apply %3() : $@convention(thin) () -> ()
      copy_addr %2 to %0 : $*One
      %6 = tuple ()
      return %6 : $()
    }
    sil [ossa] @reading : $@convention(thin) (@inout C) -> () {
    bb0(%0 : $*C):
      %1 = begin_access [read] [static] %0 : $*C
      %2 = function_ref @nothing : $@convention(thin) () -> ()
      %3 = apply %2() : $@convention(thin) () -> ()
      copy_addr %1 to %0 : $*C
      end_access %1 : $*C
      %6 = tuple ()
      return %6 : $()
    }
    // The access doesn't have the source among its uses.
    sil [ossa] @writing : $@convention(thin) (@inout C) -> () {
    bb0(%0 : $*C):
      %1 = begin_access [modify] [static] %0 : $*C
      %2 = function_ref @nothing : $@convention(thin) () -> ()
      %3 = apply %2() : $@convention(thin) () -> ()
      copy_addr %0 to %1 : $*C
      end_access %1 : $*C
      %6 = tuple ()
      return %6 : $()
    }
    // Other memory, but the old value keeps it alive.
    sil @first : $@convention(thin) (@in_guaranteed One) -> @guaranteed Node
    sil [ossa] @behind : $@convention(thin) (@inout One) -> () {
    bb0(%0 : $*One):
      %1 = function_ref @first : $@convention(thin) (@in_guaranteed One) -> @guaranteed Node
      %2 = apply %1(%0) : $@convention(thin) (@in_guaranteed One) -> @guaranteed Node
      %3 = ref_element_addr %2 : $Node, #Node.next
      %4 = function_ref @nothing : $@convention(thin) () -> ()
      %5 = apply %4() : $@convention(thin) () -> ()
      copy_addr %3 to %0 : $*One
      %7 = tuple ()
      return %7 : $()
    }
    sil [ossa] @other : $@convention(thin) (@inout C, @in_guaranteed C) -> () {
    bb0(%0 : $*C, %1 : $*C):
      %2 = function_ref @nothing : $@convention(thin) () -> ()
      %3 = apply %2() : $@convention(thin) () -> ()
      copy_addr %1 to %0 : $*C
      %5 = tuple ()
      return %5 : $()
    }
    sil [ossa] @field : $@convention(thin) (@inout One, @guaranteed Node) -> () {
    bb0(%0 : $*One, %1 : @guaranteed $Node):
      %2 = ref_element_addr %1 : $Node, #Node.next
      %3 = function_ref @nothing : $@convention(thin) () -> ()
      %4 = apply %3() : $@convention(thin) () -> ()
      copy_addr %2 to %0 : $*One
      %6 = tuple ()
      return %6 : $()
    }

    """
    // A long way up, and many variables.
    sil += "sil [ossa] @long : $@convention(thin) (@in C, Builtin.Int1) -> () {\nbb0(%0 : $*C, %1 : $Builtin.Int1):\n  br bb1\n"
    for i in 1 ..< 2000 { sil += "bb\(i):\n  br bb\(i + 1)\n" }
    sil += "bb2000:\n  destroy_addr %0 : $*C\n  %3 = tuple ()\n  return %3 : $()\n}\n"
    // Before `y`, if both are there.
    func at(_ f: String?, _ x: String) -> Int { f.flatMap { stFind(Array(x.utf8), in: Array($0.utf8)) } ?? -1 }
    func before(_ f: String?, _ x: String, _ y: String) -> Bool { at(f, x) >= 0 && at(f, y) >= 0 && at(f, x) < at(f, y) }
    stRun(t, library, sil, ["compute-side-effects", "destroy-addr-hoisting"]) { f in
        t.check(before(f["assign"], "apply %2", "destroy_addr") && before(f["assign"], "destroy_addr", "@nothing") && stHas(f["assign"], "to [init] %0"), "the old value goes as soon as it can", f["assign"] ?? "")
        t.check(stHas(f["stays"], "to [assign] %0") && !stHas(f["stays"], "destroy_addr"), "an assignment behind a use stays one", f["stays"] ?? "")
        t.check(stHas(f["copies"], "copy_addr %1 to %0 :") && !stHas(f["copies"], "destroy_addr"), "a copy over what the caller gave stays one", f["copies"] ?? "")
        for (n, copy) in [("itself", "copy_addr %0 to %0 :"), ("loaded", "copy_addr %0 to %0 :"), ("ofpart", "copy_addr %2 to %0 :"), ("reading", "copy_addr %1 to %0 :"),
                          ("writing", "copy_addr %0 to %1 :"), ("behind", "to %0 :")] {
            t.check(stHas(f[n], copy) && !stHas(f[n], "destroy_addr") && !stHas(f[n], "[take]"), "the old value stays until it is copied: \(n)", f[n] ?? "")
        }
        for n in ["other", "field"] { t.check(before(f[n], "destroy_addr", "@nothing") && stHas(f[n], "to [init] %0"), "a copy from elsewhere: \(n)", f[n] ?? "") }
        t.check(before(f["scope"], "apply %3", "destroy_addr") && before(f["scope"], "destroy_addr", "@nothing"), "not over a call that could see it", f["scope"] ?? "")
        t.check(stHas(f["half"], "load [copy]") && before(f["half"], "load [copy]", "destroy_addr"), "a load of one half takes nothing", f["half"] ?? "")
        t.check(stCount(f["branch"], "destroy_addr") == 1 && before(f["branch"], "destroy_addr", "cond_br") && before(f["branch"], "apply", "destroy_addr"), "before the branch, once", f["branch"] ?? "")
        t.check(stCount(f["oneside"], "destroy_addr") == 2 && before(f["oneside"], "cond_br", "destroy_addr"), "on both sides", f["oneside"] ?? "")
        t.check(before(f["borrowed"], "fix_lifetime", "destroy_addr"), "not over a use of what a call borrowed from it", f["borrowed"] ?? "")
        t.check(before(f["long"], "destroy_addr", "bb1:"), "a long way", String((f["long"] ?? "").prefix(300)))
    }
}

private func stTestAggregates(_ t: Tests, _ library: StxTypeTable) {
    let sil = """
    import Builtin
    import Swift
    import SwiftShims
    class C {}
    struct Pair { var c: C; var n: Builtin.Int64 }
    sil [ossa] @split : $@convention(thin) (@owned C, Builtin.Int64) -> Builtin.Int64 {
    bb0(%0 : @owned $C, %1 : $Builtin.Int64):
      %2 = alloc_stack $Pair, var, name "p"
      %3 = struct $Pair (%0 : $C, %1 : $Builtin.Int64)
      store %3 to [init] %2 : $*Pair
      %5 = struct_element_addr %2 : $*Pair, #Pair.n
      %6 = load [trivial] %5 : $*Builtin.Int64
      %7 = load [take] %2 : $*Pair
      destroy_value %7 : $Pair
      dealloc_stack %2 : $*Pair
      return %6 : $Builtin.Int64
    }
    sil @counts : $@convention(thin) (@in_guaranteed Pair, @inout Pair) -> () {
    bb0(%0 : $*Pair, %1 : $*Pair):
      copy_addr %0 to %1 : $*Pair
      %3 = tuple ()
      return %3 : $()
    }
    sil [ossa] @nothing : $@convention(thin) (Builtin.Int1, Builtin.Int64) -> Builtin.Int64 {
    bb0(%0 : $Builtin.Int1, %1 : $Builtin.Int64):
      cond_br %0, bb1, bb2
    bb1:
      %3 = builtin "xor_Int64"(%1 : $Builtin.Int64, %1 : $Builtin.Int64) : $Builtin.Int64
      br bb3(%3 : $Builtin.Int64)
    bb2:
      br bb3(%1 : $Builtin.Int64)
    bb3(%6 : $Builtin.Int64):
      br bb4(%6 : $Builtin.Int64)
    bb4(%8 : $Builtin.Int64):
      cond_br %0, bb5, bb6
    bb5:
      br bb4(%8 : $Builtin.Int64)
    bb6:
      return %1 : $Builtin.Int64
    }
    """
    t.section("aggregates and dead code")
    stRun(t, library, sil, ["sroa"]) { f in
        t.check(!stHas(f["split"], "alloc_stack $Pair") && stCount(f["split"], "= alloc_stack") == 2, "one location per field", f["split"] ?? "")
        t.check(stHas(f["split"], "op_fragment:#Pair.n"), "a variable in parts", f["split"] ?? "")
    }
    stRun(t, library, sil, ["lower-aggregate-instrs"]) { f in
        t.check(!stHas(f["counts"], "copy_addr") && stCount(f["counts"], "strong_retain") == 1 && stCount(f["counts"], "strong_release") == 1, "a copy in parts", f["counts"] ?? "")
    }
    stRun(t, library, sil, ["dce"]) { f in
        t.check(!stHas(f["nothing"], "xor") && !stHas(f["nothing"], "cond_br"), "a branch and a loop with nothing in them", f["nothing"] ?? "")
    }
}

/// Retains and releases in pairs: what the vendored tests of upstream don't show.
private func stTestCounting(_ t: Tests, _ library: StxTypeTable) {
    t.section("retains and releases")
    let sil = """
    import Builtin
    import Swift
    class C {}
    struct Pair { var c: C; var n: Int }
    sil @use : $@convention(thin) (@guaranteed C) -> ()
    sil @any : $@convention(thin) () -> ()
    sil @aroundLoop : $@convention(thin) (@guaranteed Pair, Builtin.Int1) -> () {
    bb0(%0 : $Pair, %1 : $Builtin.Int1):
      %2 = struct_extract %0 : $Pair, #Pair.c
      strong_retain %2 : $C
      br bb1
    bb1:
      fix_lifetime %2 : $C
      cond_br %1, bb2, bb3
    bb2:
      br bb1
    bb3:
      release_value %0 : $Pair
      %8 = tuple ()
      return %8 : $()
    }
    sil @needed : $@convention(thin) (@inout C, Builtin.Int1) -> () {
    bb0(%0 : $*C, %1 : $Builtin.Int1):
      %2 = load %0 : $*C
      strong_retain %2 : $C
      br bb1
    bb1:
      %5 = function_ref @any : $@convention(thin) () -> ()
      %6 = apply %5() : $@convention(thin) () -> ()
      cond_br %1, bb1a, bb2
    bb1a:
      br bb1
    bb2:
      %8 = function_ref @use : $@convention(thin) (@guaranteed C) -> ()
      %9 = apply %8(%2) : $@convention(thin) (@guaranteed C) -> ()
      strong_release %2 : $C
      %11 = tuple ()
      return %11 : $()
    }
    sil @oneSide : $@convention(thin) (@inout C, Builtin.Int1) -> () {
    bb0(%0 : $*C, %1 : $Builtin.Int1):
      %2 = load %0 : $*C
      strong_retain %2 : $C
      cond_br %1, bb1, bb2
    bb1:
      strong_release %2 : $C
      br bb3
    bb2:
      br bb3
    bb3:
      %8 = tuple ()
      return %8 : $()
    }
    sil @twoEntries : $@convention(thin) (@guaranteed C, Builtin.Int1) -> () {
    bb0(%0 : $C, %1 : $Builtin.Int1):
      strong_retain %0 : $C
      cond_br %1, bb1, bb2
    bb1:
      br bb3
    bb2:
      br bb4
    bb3:
      cond_br %1, bb4a, bb5
    bb4a:
      br bb4
    bb4:
      br bb3
    bb5:
      strong_release %0 : $C
      %10 = tuple ()
      return %10 : $()
    }
    """
    stRun(t, library, sil, ["arc-sequence-opts"]) { f in
        t.check(stCount(f["aroundLoop"], "retain") == 0 && stCount(f["aroundLoop"], "release") == 0, "a pair around a loop, one of the whole and one of a part", f["aroundLoop"] ?? "")
        t.check(stCount(f["needed"], "strong_retain") == 1 && stCount(f["needed"], "strong_release") == 1, "a pair that a use after an unknown call needs", f["needed"] ?? "")
        t.check(stCount(f["oneSide"], "strong_retain") == 1 && stCount(f["oneSide"], "strong_release") == 1, "a release on one side only", f["oneSide"] ?? "")
        t.check(stCount(f["twoEntries"], "strong_retain") == 1, "a cycle that is no loop", f["twoEntries"] ?? "")
    }
}
