// The generic specialiser on modules in SIL text. How many functions there are, and what they
// call, is what sil-opt makes of the same text.

private func stSpecialize(_ t: Tests, _ library: StxTypeTable, _ sil: String, _ passes: [String], embedded: Bool = false, errors expected: [NsilDiagID] = [],
                          libraryHas prefix: String? = nil, _ body: ([String: String], SldLoader) -> ()) {
    var items: [StxItem] = []
    let reader = StxReader(library.ctx, Array(sil.utf8), mode: .source)
    do { while let i = try reader.next() { items.append(i) } } catch { t.check(false, passes[0], "line \(error.line): \(error.message)"); return }
    var run = StUpstreamRun("", line: 0, [], nil)
    run.reason = nil
    run.wholeModule = true
    if embedded { run.features = [.Embedded] }
    stLoadAll(library, items, run) { l, errors in
        for e in errors { t.check(false, passes[0], e.message) }
        var input: Set<String> = []
        for f in l.module.functions { input.insert(f.name.string) }
        var diagnosed: [NsilDiagID] = []
        l.module.ast.diagnosticHandler = { diagnosed.append($0.id) }
        let m = SoptPassManager(l.module, run.options)
        m.options.isEmbedded = prefix != nil
        if let prefix { m.options.isLibrary = { $0.name.string.hasPrefix(prefix) } }
        t.equal(m.run(named: passes), [], "passes")
        m.verifyModule()
        for e in m.errors { t.check(false, e.pass, e.message) }
        t.check(diagnosed == expected, "diagnostics")
        body(stBodies(l, input), l)
    }
}

private func stNames(_ l: SldLoader) -> [String] { l.module.functions.filter { $0.isDefinition }.map { $0.name.string }.sorted { $0 < $1 } }
private func stContains(_ f: String?, _ s: String) -> Bool { f.map { ntHas($0, s) } ?? false }

func stTestSpecialize(_ t: Tests) {
    guard let header = t.readFile("lib/silload/fixtures/Swift.decls") else { return }
    let library = StxTypeTable(StxContext())
    library.add(header); library.addShims(); library.endLibrary()

    t.section("specialising ends")
    // Each call asks for the next type: Int, Box<Int>, Box<Box<Int>>, ...
    stSpecialize(t, library, """
    import Builtin
    import Swift
    struct Box<T> { var x: T }
    sil @grow : $@convention(thin) <T> (@in_guaranteed T) -> () {
    bb0(%0 : $*T):
      %1 = alloc_stack $Box<T>
      %2 = struct_element_addr %1 : $*Box<T>, #Box.x
      copy_addr %0 to [init] %2 : $*T
      %4 = function_ref @grow : $@convention(thin) <τ_0_0> (@in_guaranteed τ_0_0) -> ()
      %5 = apply %4<Box<T>>(%1) : $@convention(thin) <τ_0_0> (@in_guaranteed τ_0_0) -> ()
      destroy_addr %1 : $*Box<T>
      dealloc_stack %1 : $*Box<T>
      %8 = tuple ()
      return %8 : $()
    }
    sil @start : $@convention(thin) (@in_guaranteed Int) -> () {
    bb0(%0 : $*Int):
      %1 = function_ref @grow : $@convention(thin) <τ_0_0> (@in_guaranteed τ_0_0) -> ()
      %2 = apply %1<Int>(%0) : $@convention(thin) <τ_0_0> (@in_guaranteed τ_0_0) -> ()
      %3 = tuple ()
      return %3 : $()
    }
    """, ["generic-specializer"]) { f, l in
        t.equal(stNames(l).joined(separator: " "), "$s4grow13TBox_3cInt_3eTg5 $s4grow4TIntTg5 grow start", "until the type grows again")
        t.check(stContains(f["start"], "(Int) -> ()"), "the first call is of the specialised function", f["start"] ?? "")
        t.check(f.values.contains { stContains($0, "apply %") && stContains($0, "<Box<Box<Int>>>(") }, "the last call stays generic")
    }

    stTestLibraryPasses(t, library)
    t.section("classes, embedded")
    stSpecialize(t, library, """
    import Builtin
    import Swift
    class C<T> { @_hasStorage var x: T; init(_ x: T); func get() -> T; func twice(_ n: Int) -> Int; deinit }
    class D<T> : C<T> { override func twice(_ n: Int) -> Int; deinit }
    sil @C_get : $@convention(method) <T> (@guaranteed C<T>) -> @out T {
    bb0(%0 : $*T, %1 : $C<T>):
      %2 = ref_element_addr %1 : $C<T>, #C.x
      copy_addr %2 to [init] %0 : $*T
      %4 = tuple ()
      return %4 : $()
    }
    sil @C_twice : $@convention(method) <T> (Int, @guaranteed C<T>) -> Int {
    bb0(%0 : $Int, %1 : $C<T>):
      return %0 : $Int
    }
    sil @D_twice : $@convention(method) <T> (Int, @guaranteed D<T>) -> Int {
    bb0(%0 : $Int, %1 : $D<T>):
      return %0 : $Int
    }
    sil @C_deinit : $@convention(method) <T> (@owned C<T>) -> () {
    bb0(%0 : $C<T>):
      %1 = ref_element_addr %0 : $C<T>, #C.x
      destroy_addr %1 : $*T
      dealloc_ref %0 : $C<T>
      %4 = tuple ()
      return %4 : $()
    }
    sil @D_deinit : $@convention(method) <T> (@owned D<T>) -> () {
    bb0(%0 : $D<T>):
      %1 = upcast %0 : $D<T> to $C<T>
      %2 = ref_element_addr %1 : $C<T>, #C.x
      destroy_addr %2 : $*T
      dealloc_ref %0 : $D<T>
      %5 = tuple ()
      return %5 : $()
    }
    sil_vtable C {
      #C.get: <T> (C<T>) -> () -> T : @C_get
      #C.twice: <T> (C<T>) -> (Int) -> Int : @C_twice
      #C.deinit!deallocator: @C_deinit
    }
    sil_vtable D {
      #C.get: <T> (C<T>) -> () -> T : @C_get [inherited]
      #C.twice: <T> (C<T>) -> (Int) -> Int : @D_twice [override]
      #D.deinit!deallocator: @D_deinit
    }
    sil @use : $@convention(thin) (Int) -> Int {
    bb0(%0 : $Int):
      %1 = alloc_ref $D<Int>
      %2 = upcast %1 : $D<Int> to $C<Int>
      %3 = class_method %2 : $C<Int>, #C.twice : <T> (C<T>) -> (Int) -> Int, $@convention(method) <τ_0_0> (Int, @guaranteed C<τ_0_0>) -> Int
      %4 = apply %3<Int>(%0, %2) : $@convention(method) <τ_0_0> (Int, @guaranteed C<τ_0_0>) -> Int
      strong_release %2 : $C<Int>
      return %4 : $Int
    }
    """, ["mandatory-performance-optimizations"], embedded: true) { f, l in
        // One table for each class that is made, and for its superclass.
        let tables = l.module.vTables.filter { $0.specializedType != nil }
        t.equal(tables.map { String($0.classDecl.nsilName) }.sorted { $0 < $1 }.joined(separator: " "), "C D", "tables")
        t.equal(stNames(l).filter { $0.hasPrefix("$e") }.joined(separator: " "), "$e5C_get4TIntTg5 $e7C_twice4TIntTg5 $e7D_twice4TIntTg5 $e8C_deinit4TIntTg5 $e8D_deinit4TIntTg5", "methods")
        t.check(tables.allSatisfy { $0.entries.allSatisfy { !$0.implementation.node.nsilType.hasTypeParameter() } }, "no generic function in them")
        t.check(stContains(f["use"], "$@convention(method) (Int, @guaranteed C<Int>) -> Int"), "the call's type", f["use"] ?? "")
    }
    // The overrides are thunks with the conventions of the generic methods.
    t.section("a class that isn't generic overrides, embedded")
    func overriding(_ x: String, _ name: String) -> String { """
    class \(name) : C<\(x)> { override func take(_ x: \(x)) -> Int; override func give() -> \(x); override func count() -> Int; deinit }
    class \(name)Leaf : \(name) { deinit }
    sil hidden @\(name)_take : $@convention(method) (@guaranteed \(x), @guaranteed \(name)) -> Int
    sil hidden @\(name)_give : $@convention(method) (@guaranteed \(name)) -> @owned \(x)
    sil private [transparent] [thunk] [ossa] @\(name)_take_thunk : $@convention(method) (@in_guaranteed \(x), @guaranteed \(name)) -> Int {
    bb0(%0 : $*\(x), %1 : @guaranteed $\(name)):
      %2 = \(x == "Int" ? "load [trivial]" : "load_borrow") %0 : $*\(x)
      %3 = function_ref @\(name)_take : $@convention(method) (@guaranteed \(x), @guaranteed \(name)) -> Int
      %4 = apply %3(%2, %1) : $@convention(method) (@guaranteed \(x), @guaranteed \(name)) -> Int
      \(x == "Int" ? "" : "end_borrow %2 : $\(x)")
      return %4 : $Int
    }
    sil private [transparent] [thunk] [ossa] @\(name)_give_thunk : $@convention(method) (@guaranteed \(name)) -> @out \(x) {
    bb0(%0 : $*\(x), %1 : @guaranteed $\(name)):
      %2 = function_ref @\(name)_give : $@convention(method) (@guaranteed \(name)) -> @owned \(x)
      %3 = apply %2(%1) : $@convention(method) (@guaranteed \(name)) -> @owned \(x)
      store %3 to [\(x == "Int" ? "trivial" : "init")] %0 : $*\(x)
      %5 = tuple ()
      return %5 : $()
    }
    sil hidden [ossa] @\(name)_count : $@convention(method) (@guaranteed \(name)) -> Int {
    bb0(%0 : @guaranteed $\(name)):
      unreachable
    }
    sil_vtable \(name) {
      #C.take: <T> (C<T>) -> (T) -> Int : @\(name)_take_thunk [override]
      #C.give: <T> (C<T>) -> () -> T : @\(name)_give_thunk [override]
      #C.count: <T> (C<T>) -> () -> Int : @\(name)_count [override]
    }
    sil_vtable \(name)Leaf {
      #C.take: <T> (C<T>) -> (T) -> Int : @\(name)_take_thunk [inherited]
      #C.give: <T> (C<T>) -> () -> T : @\(name)_give_thunk [inherited]
      #C.count: <T> (C<T>) -> () -> Int : @\(name)_count [inherited]
    }
    sil [ossa] @use\(name) : $@convention(thin) (@in_guaranteed \(x), @guaranteed C<\(x)>) -> (@out \(x), @owned \(name)Leaf) {
    bb0(%0 : $*\(x), %1 : $*\(x), %2 : @guaranteed $C<\(x)>):
      %3 = class_method %2 : $C<\(x)>, #C.take : <T> (C<T>) -> (T) -> Int, $@convention(method) <τ_0_0> (@in_guaranteed τ_0_0, @guaranteed C<τ_0_0>) -> Int
      %4 = apply %3<\(x)>(%1, %2) : $@convention(method) <τ_0_0> (@in_guaranteed τ_0_0, @guaranteed C<τ_0_0>) -> Int
      %5 = class_method %2 : $C<\(x)>, #C.give : <T> (C<T>) -> () -> T, $@convention(method) <τ_0_0> (@guaranteed C<τ_0_0>) -> @out τ_0_0
      %6 = apply %5<\(x)>(%0, %2) : $@convention(method) <τ_0_0> (@guaranteed C<τ_0_0>) -> @out τ_0_0
      %7 = alloc_ref $\(name)Leaf
      return %7 : $\(name)Leaf
    }

    """ }
    stSpecialize(t, library, """
    import Builtin
    import Swift
    class C<T> { func take(_ x: T) -> Int; func give() -> T; func count() -> Int; deinit }
    sil hidden [ossa] @C_take : $@convention(method) <T> (@in_guaranteed T, @guaranteed C<T>) -> Int {
    bb0(%0 : $*T, %1 : @guaranteed $C<T>):
      unreachable
    }
    sil hidden [ossa] @C_give : $@convention(method) <T> (@guaranteed C<T>) -> @out T {
    bb0(%0 : $*T, %1 : @guaranteed $C<T>):
      unreachable
    }
    sil hidden [ossa] @C_count : $@convention(method) <T> (@guaranteed C<T>) -> Int {
    bb0(%0 : @guaranteed $C<T>):
      unreachable
    }
    sil_vtable C {
      #C.take: <T> (C<T>) -> (T) -> Int : @C_take
      #C.give: <T> (C<T>) -> () -> T : @C_give
      #C.count: <T> (C<T>) -> () -> Int : @C_count
    }

    """ + overriding("Int", "Whole") + overriding("String", "Name"), ["mandatory-performance-optimizations"], embedded: true) { f, l in
        // Each entry takes and gives what the calls through the table of `C<x>` pass.
        func hasT(_ x: String, _ i: NsilFunctionInfo) -> String {
            i.parameters.dropLast().map { x + ($0.convention == .Direct_Unowned ? " unowned" : $0.convention == .Direct_Guaranteed ? " guaranteed" : " other") }.joined()
                + " -> " + i.results.map { $0.convention == .Unowned ? "unowned" : $0.convention == .Owned ? "owned" : "other" }.joined()
        }
        for (name, x, take, give) in [("Whole", "Int", "unowned", "unowned"), ("Name", "String", "guaranteed", "owned")] {
            for c in [name, name + "Leaf"] {
                let table = l.module.vTables.first { $0.specializedType == nil && String($0.classDecl.nsilName) == c }
                let found = table?.entries.map { hasT(x, $0.implementation.function.bridged.node.nsilType.node.function!) } ?? []
                t.check(found == [x + " " + take + " -> unowned", " -> " + give, " -> unowned"], c, found.joined(separator: "; "))
                t.check(table?.entries.last?.implementation.function.name.string == name + "_count", c + ": what has no T stays")
            }
            t.check(!(f["use" + name] ?? "@in").contains("τ"), "the calls", f["use" + name] ?? "")
        }
    }
    t.section("methods whose types grow for ever")
    // sil-opt stops at the same number of functions, with the same errors.
    stSpecialize(t, library, """
    import Builtin
    import Swift
    class Box<T> { @_hasStorage var x: T; init(_ x: T); func wrap() -> AnyObject; deinit }
    sil @Box_wrap : $@convention(method) <T> (@guaranteed Box<T>) -> @owned AnyObject {
    bb0(%0 : $Box<T>):
      %1 = alloc_ref $Box<Optional<T>>
      %2 = init_existential_ref %1 : $Box<Optional<T>> : $Box<Optional<T>>, $AnyObject
      return %2 : $AnyObject
    }
    sil @Box_deinit : $@convention(method) <T> (@owned Box<T>) -> () {
    bb0(%0 : $Box<T>):
      dealloc_ref %0 : $Box<T>
      %2 = tuple ()
      return %2 : $()
    }
    sil_vtable Box {
      #Box.wrap: <T> (Box<T>) -> () -> AnyObject : @Box_wrap
      #Box.deinit!deallocator: @Box_deinit
    }
    sil @make : $@convention(thin) () -> @owned Box<Int> {
    bb0:
      %0 = alloc_ref $Box<Int>
      return %0 : $Box<Int>
    }
    """, ["mandatory-performance-optimizations"], embedded: true, errors: [.embedded_infinite_class_specialization]) { _, l in
        t.equal(stNames(l).count, 25, "a class")
    }
    stSpecialize(t, library, """
    import Builtin
    import Swift
    protocol P { func next(_ n: Int) }
    struct S<T> : P { @_hasStorage var x: T; func next(_ n: Int) }
    sil @consume : $@convention(thin) (@in_guaranteed any P) -> ()
    sil shared @S_next : $@convention(witness_method: P) <T> (Int, @in_guaranteed S<T>) -> () {
    bb0(%0 : $Int, %1 : $*S<T>):
      %2 = alloc_stack $any P
      %3 = init_existential_addr %2 : $*any P, $S<Optional<T>>
      %4 = struct_element_addr %3 : $*S<Optional<T>>, #S.x
      inject_enum_addr %4 : $*Optional<T>, #Optional.none!enumelt
      %6 = function_ref @consume : $@convention(thin) (@in_guaranteed any P) -> ()
      %7 = apply %6(%2) : $@convention(thin) (@in_guaranteed any P) -> ()
      destroy_addr %2 : $*any P
      dealloc_stack %2 : $*any P
      %10 = tuple ()
      return %10 : $()
    }
    sil_witness_table shared <T> S<T>: P module main {
      method #P.next: <Self where Self : P> (Self) -> (Int) -> () : @S_next
    }
    sil @start : $@convention(thin) (@in_guaranteed S<Int>) -> () {
    bb0(%0 : $*S<Int>):
      %1 = alloc_stack $any P
      %2 = init_existential_addr %1 : $*any P, $S<Int>
      copy_addr %0 to [init] %2 : $*S<Int>
      %4 = function_ref @consume : $@convention(thin) (@in_guaranteed any P) -> ()
      %5 = apply %4(%1) : $@convention(thin) (@in_guaranteed any P) -> ()
      destroy_addr %1 : $*any P
      dealloc_stack %1 : $*any P
      %8 = tuple ()
      return %8 : $()
    }
    """, ["mandatory-performance-optimizations"], embedded: true, errors: [.embedded_infinite_conformance_specialization]) { _, l in
        t.equal(stNames(l).count, 13, "a conformance")
    }

    t.section("witnesses and closures")
    stSpecialize(t, library, """
    import Builtin
    import Swift

    protocol Shape { func area(_ n: Int) -> Int; associatedtype Unit; func unit() -> Unit }
    struct Square<T> : Shape { var side: T; typealias Unit = T; func area(_ n: Int) -> Int; func unit() -> T }

    sil @Square_area : $@convention(witness_method: Shape) <T> (Int, @in_guaranteed Square<T>) -> Int {
    bb0(%0 : $Int, %1 : $*Square<T>):
      return %0 : $Int
    }
    sil @Square_unit : $@convention(witness_method: Shape) <T> (@in_guaranteed Square<T>) -> @out T {
    bb0(%0 : $*T, %1 : $*Square<T>):
      %2 = struct_element_addr %1 : $*Square<T>, #Square.side
      copy_addr %2 to [init] %0 : $*T
      %4 = tuple ()
      return %4 : $()
    }
    sil_witness_table <T> Square<T>: Shape module wit {
      method #Shape.area: <Self where Self : Shape> (Self) -> (Int) -> Int : @Square_area
      associated_type Unit: T
      method #Shape.unit: <Self where Self : Shape> (Self) -> () -> Self.Unit : @Square_unit
    }
    sil @total : $@convention(thin) <S where S : Shape> (Int, @in_guaranteed S) -> Int {
    bb0(%0 : $Int, %1 : $*S):
      %2 = witness_method $S, #Shape.area : <Self where Self : Shape> (Self) -> (Int) -> Int : $@convention(witness_method: Shape) <τ_0_0 where τ_0_0 : Shape> (Int, @in_guaranteed τ_0_0) -> Int
      %3 = apply %2<S>(%0, %1) : $@convention(witness_method: Shape) <τ_0_0 where τ_0_0 : Shape> (Int, @in_guaranteed τ_0_0) -> Int
      return %3 : $Int
    }
    sil @both : $@convention(thin) <T, U> (@in_guaranteed T, @in_guaranteed U) -> @out T {
    bb0(%0 : $*T, %1 : $*T, %2 : $*U):
      copy_addr %1 to [init] %0 : $*T
      %4 = tuple ()
      return %4 : $()
    }
    sil @user : $@convention(thin) (Int, @in_guaranteed Square<Int>) -> @owned @callee_owned (@in_guaranteed Int) -> @out Int {
    bb0(%0 : $Int, %1 : $*Square<Int>):
      %2 = function_ref @total : $@convention(thin) <τ_0_0 where τ_0_0 : Shape> (Int, @in_guaranteed τ_0_0) -> Int
      %3 = apply %2<Square<Int>>(%0, %1) : $@convention(thin) <τ_0_0 where τ_0_0 : Shape> (Int, @in_guaranteed τ_0_0) -> Int
      %4 = alloc_stack $Int
      store %3 to %4 : $*Int
      %6 = function_ref @both : $@convention(thin) <τ_0_0, τ_0_1> (@in_guaranteed τ_0_0, @in_guaranteed τ_0_1) -> @out τ_0_0
      %7 = partial_apply %6<Int, Int>(%4) : $@convention(thin) <τ_0_0, τ_0_1> (@in_guaranteed τ_0_0, @in_guaranteed τ_0_1) -> @out τ_0_0
      dealloc_stack %4 : $*Int
      return %7 : $@callee_owned (@in_guaranteed Int) -> @out Int
    }
    """, ["generic-specializer"]) { f, l in
        // `both` is a closure: a thunk takes its arguments in memory.
        t.equal(l.module.functions.filter { $0.isDefinition && !f.keys.contains($0.name.string) }.map { $0.thunkKind == .thunk ? "thunk" : "function" }.sorted { $0 < $1 },
                ["function", "function", "thunk"], "new functions")
        t.check(stContains(f["user"], "(Int, Square<Int>) -> Int"), "the call", f["user"] ?? "")
        t.check(stContains(f["user"], "partial_apply") && stContains(f["user"], "(@in_guaranteed Int, @in_guaranteed Int) -> @out Int"), "the closure keeps its type", f["user"] ?? "")
    }
    t.section("two requirements that look the same in text")
    // `init(_:)` and `init(cut:)`. With the first one for both, as sil-opt has it, `S_init` and
    // `P_init` are inlined into each other for ever.
    stSpecialize(t, library, """
    import Builtin
    import Swift
    protocol P { init(_ x: Int); init(cut x: Int) }
    struct S : P { @_hasStorage var x: Int; init(_ x: Int); init(cut x: Int) }
    sil [transparent] [ossa] @P_init : $@convention(method) <Self where Self : P> (Int, @thick Self.Type) -> @out Self {
    bb0(%0 : $*Self, %1 : $Int, %2 : $@thick Self.Type):
      %3 = witness_method $Self, #P.init!allocator : <Self where Self : P> (Self.Type) -> (Int) -> Self : $@convention(witness_method: P) <τ_0_0 where τ_0_0 : P> (Int, @thick τ_0_0.Type) -> @out τ_0_0
      %4 = apply %3<Self>(%0, %1, %2) : $@convention(witness_method: P) <τ_0_0 where τ_0_0 : P> (Int, @thick τ_0_0.Type) -> @out τ_0_0
      %5 = tuple ()
      return %5 : $()
    }
    sil shared [transparent] [ossa] @S_init : $@convention(witness_method: P) (Int, @thick S.Type) -> @out S {
    bb0(%0 : $*S, %1 : $Int, %2 : $@thick S.Type):
      %3 = function_ref @P_init : $@convention(method) <τ_0_0 where τ_0_0 : P> (Int, @thick τ_0_0.Type) -> @out τ_0_0
      %4 = apply %3<S>(%0, %1, %2) : $@convention(method) <τ_0_0 where τ_0_0 : P> (Int, @thick τ_0_0.Type) -> @out τ_0_0
      %5 = tuple ()
      return %5 : $()
    }
    sil shared [transparent] [ossa] @S_cut : $@convention(witness_method: P) (Int, @thick S.Type) -> @out S {
    bb0(%0 : $*S, %1 : $Int, %2 : $@thick S.Type):
      %3 = struct $S (%1 : $Int)
      store %3 to [trivial] %0 : $*S
      %5 = tuple ()
      return %5 : $()
    }
    sil_witness_table shared S: P module main {
      method #P.init!allocator: <Self where Self : P> (Self.Type) -> (Int) -> Self : @S_init
      method #P.init!allocator: <Self where Self : P> (Self.Type) -> (Int) -> Self : @S_cut
    }
    sil [ossa] @start : $@convention(thin) (Int, @thick S.Type) -> S {
    bb0(%0 : $Int, %1 : $@thick S.Type):
      %2 = alloc_stack $S
      %3 = function_ref @S_init : $@convention(witness_method: P) (Int, @thick S.Type) -> @out S
      %4 = apply %3(%2, %0, %1) : $@convention(witness_method: P) (Int, @thick S.Type) -> @out S
      %5 = load [trivial] %2 : $*S
      dealloc_stack %2 : $*S
      return %5 : $S
    }
    """, ["mandatory-performance-optimizations"], embedded: true) { f, _ in
        t.check(stContains(f["start"], "witness_method $S, #P.init!allocator"), "the call stays", f["start"] ?? "")
    }
}

/// Generic functions of the library go through the library's own passes first (sopt_library.swift).
private func stTestLibraryPasses(_ t: Tests, _ library: StxTypeTable) {
    t.section("a global that a function of the library fills by a closure")
    let fill = """
    import Builtin
    import Swift
    struct Two<T> { var a: T; var b: T }
    sil private [ossa] @lib_closure : $@convention(thin) <T> (Builtin.RawPointer, @in_guaranteed T) -> () {
    bb0(%0 : $Builtin.RawPointer, %1 : $*T):
      %2 = pointer_to_address %0 : $Builtin.RawPointer to [strict] $*Two<T>
      %3 = struct_element_addr %2 : $*Two<T>, #Two.a
      copy_addr %1 to [init] %3 : $*T
      %5 = struct_element_addr %2 : $*Two<T>, #Two.b
      copy_addr %1 to [init] %5 : $*T
      %7 = tuple ()
      return %7 : $()
    }
    sil [ossa] @lib_fill : $@convention(thin) <T> (@in_guaranteed T) -> @out Two<T> {
    bb0(%0 : $*Two<T>, %1 : $*T):
      %2 = address_to_pointer %0 : $*Two<T> to $Builtin.RawPointer
      %3 = function_ref @lib_closure : $@convention(thin) <τ_0_0> (Builtin.RawPointer, @in_guaranteed τ_0_0) -> ()
      %4 = apply %3<T>(%2, %1) : $@convention(thin) <τ_0_0> (Builtin.RawPointer, @in_guaranteed τ_0_0) -> ()
      %5 = tuple ()
      return %5 : $()
    }
    sil_global @two : $Two<Int>
    sil [global_init_once_fn] [ossa] @start : $@convention(c) (Builtin.RawPointer) -> () {
    bb0(%0 : $Builtin.RawPointer):
      alloc_global @two
      %2 = global_addr @two : $*Two<Int>
      %3 = integer_literal $Builtin.Int64, 7
      %4 = struct $Int (%3 : $Builtin.Int64)
      %5 = alloc_stack $Int
      store %4 to [trivial] %5 : $*Int
      %7 = function_ref @lib_fill : $@convention(thin) <τ_0_0> (@in_guaranteed τ_0_0) -> @out Two<τ_0_0>
      %8 = apply %7<Int>(%2, %5) : $@convention(thin) <τ_0_0> (@in_guaranteed τ_0_0) -> @out Two<τ_0_0>
      dealloc_stack %5 : $*Int
      %10 = tuple ()
      return %10 : $()
    }
    """
    for prefix in ["lib_", nil] as [String?] {
        stSpecialize(t, library, fill, ["mandatory-performance-optimizations", "initialize-static-globals"], embedded: true, libraryHas: prefix) { f, l in
            let isStatic = l.module.globals.contains { $0.name.string == "two" && $0.staticInitValue != nil }
            t.check(isStatic == (prefix != nil), prefix != nil ? "static data" : "a program's own closure stays a call, as with swiftc", f["start"] ?? "")
            t.check(stContains(f["lib_fill"], "apply") == (prefix == nil), "the closure in the generic function", f["lib_fill"] ?? "")
        }
    }

    t.section("a take of what has become trivial")
    // lib_move only reads %3, so a loop around it may have been allowed to initialise that once.
    stSpecialize(t, library, """
    import Builtin
    import Swift
    sil [always_inline] [ossa] @lib_move : $@convention(thin) <T> (@in T) -> @out T {
    bb0(%0 : $*T, %1 : $*T):
      copy_addr [take] %1 to [init] %0 : $*T
      %3 = tuple ()
      return %3 : $()
    }
    sil [ossa] @lib_use : $@convention(thin) <T> (@in_guaranteed T, Int) -> Int {
    bb0(%0 : $*T, %1 : $Int):
      %2 = alloc_stack $Int
      %3 = alloc_stack $Int
      store %1 to [trivial] %3 : $*Int
      %5 = function_ref @lib_move : $@convention(thin) <τ_0_0> (@in τ_0_0) -> @out τ_0_0
      %6 = apply %5<Int>(%2, %3) : $@convention(thin) <τ_0_0> (@in τ_0_0) -> @out τ_0_0
      %7 = load [trivial] %2 : $*Int
      dealloc_stack %3 : $*Int
      dealloc_stack %2 : $*Int
      return %7 : $Int
    }
    sil [ossa] @use : $@convention(thin) (@in_guaranteed Int, Int) -> Int {
    bb0(%0 : $*Int, %1 : $Int):
      %2 = function_ref @lib_use : $@convention(thin) <τ_0_0> (@in_guaranteed τ_0_0, Int) -> Int
      %3 = apply %2<Int>(%0, %1) : $@convention(thin) <τ_0_0> (@in_guaranteed τ_0_0, Int) -> Int
      return %3 : $Int
    }
    """, ["mandatory-performance-optimizations"], embedded: true, libraryHas: "lib_") { f, _ in
        t.check(f["lib_use"] != nil && !stContains(f["lib_use"], "apply") && !stContains(f["lib_use"], "[take]"), "is a copy", f["lib_use"] ?? "")
    }

    t.section("transparent functions of the library")
    // The message only becomes a literal in the library's own function if its passes run there.
    let transparent = """
    import Builtin
    import Swift
    sil [transparent] [ossa] @lib_check : $@convention(thin) (Builtin.Int1) -> () {
    bb0(%0 : $Builtin.Int1):
      %1 = string_literal utf8 "overflow"
      %2 = alloc_stack $Builtin.RawPointer
      store %1 to [trivial] %2 : $*Builtin.RawPointer
      %4 = load [trivial] %2 : $*Builtin.RawPointer
      dealloc_stack %2 : $*Builtin.RawPointer
      %6 = builtin "condfail_message"(%0 : $Builtin.Int1, %4 : $Builtin.RawPointer) : $()
      %7 = tuple ()
      return %7 : $()
    }
    sil [ossa] @use : $@convention(thin) (Builtin.Int1) -> () {
    bb0(%0 : $Builtin.Int1):
      %1 = function_ref @lib_check : $@convention(thin) (Builtin.Int1) -> ()
      %2 = apply %1(%0) : $@convention(thin) (Builtin.Int1) -> ()
      %3 = tuple ()
      return %3 : $()
    }
    """
    for prefix in ["lib_", nil] as [String?] {
        stSpecialize(t, library, transparent, ["mandatory-inlining"], embedded: true, libraryHas: prefix) { f, _ in
            t.check(stContains(f["use"], "cond_fail %0") == (prefix != nil), "goes in as its own passes leave it", f["use"] ?? "")
            t.check(!stContains(f["use"], "apply"), "goes in", f["use"] ?? "")
        }
    }

    t.section("the order in which the library's functions are asked for")
    let circle = { (first: String, second: String) in """
    import Builtin
    import Swift
    sil [ossa] @lib_a : $@convention(thin) <T> (@in_guaranteed T) -> () {
    bb0(%0 : $*T):
      %1 = function_ref @lib_b : $@convention(thin) <τ_0_0> (@in_guaranteed τ_0_0) -> ()
      %2 = apply %1<T>(%0) : $@convention(thin) <τ_0_0> (@in_guaranteed τ_0_0) -> ()
      %3 = function_ref @lib_known : $@convention(thin) <τ_0_0> (@in_guaranteed τ_0_0) -> ()
      %4 = apply %3<T>(%0) : $@convention(thin) <τ_0_0> (@in_guaranteed τ_0_0) -> ()
      %5 = tuple ()
      return %5 : $()
    }
    sil [ossa] @lib_b : $@convention(thin) <T> (@in_guaranteed T) -> () {
    bb0(%0 : $*T):
      %1 = function_ref @lib_c : $@convention(thin) <τ_0_0> (@in_guaranteed τ_0_0) -> ()
      %2 = apply %1<T>(%0) : $@convention(thin) <τ_0_0> (@in_guaranteed τ_0_0) -> ()
      %3 = tuple ()
      return %3 : $()
    }
    sil [ossa] @lib_c : $@convention(thin) <T> (@in_guaranteed T) -> () {
    bb0(%0 : $*T):
      %1 = function_ref @outside : $@convention(thin) () -> Builtin.Int1
      %2 = apply %1() : $@convention(thin) () -> Builtin.Int1
      cond_br %2, bb1, bb2
    bb1:
      %4 = function_ref @lib_a : $@convention(thin) <τ_0_0> (@in_guaranteed τ_0_0) -> ()
      %5 = apply %4<T>(%0) : $@convention(thin) <τ_0_0> (@in_guaranteed τ_0_0) -> ()
      br bb3
    bb2:
      br bb3
    bb3:
      %8 = tuple ()
      return %8 : $()
    }
    sil [_semantics "array.check_subscript"] [ossa] @lib_known : $@convention(thin) <T> (@in_guaranteed T) -> () {
    bb0(%0 : $*T):
      %1 = tuple ()
      return %1 : $()
    }
    sil @outside : $@convention(thin) () -> Builtin.Int1
    sil [ossa] @use : $@convention(thin) (@in_guaranteed Int) -> () {
    bb0(%0 : $*Int):
      %1 = function_ref @\(first) : $@convention(thin) <τ_0_0> (@in_guaranteed τ_0_0) -> ()
      %2 = apply %1<Int>(%0) : $@convention(thin) <τ_0_0> (@in_guaranteed τ_0_0) -> ()
      %3 = function_ref @\(second) : $@convention(thin) <τ_0_0> (@in_guaranteed τ_0_0) -> ()
      %4 = apply %3<Int>(%0) : $@convention(thin) <τ_0_0> (@in_guaranteed τ_0_0) -> ()
      %5 = tuple ()
      return %5 : $()
    }
    """ }
    var before = ""
    for (a, b) in [("lib_a", "lib_b"), ("lib_b", "lib_c"), ("lib_c", "lib_a")] {
        stSpecialize(t, library, circle(a, b), ["mandatory-performance-optimizations"], embedded: true, libraryHas: "lib_") { f, _ in
            let now = ["lib_a", "lib_b", "lib_c"].map { f[$0] ?? "?" }.joined(separator: "\n")
            if before.isEmpty { before = now } else { t.equal(now, before, "the same functions") }
            // a comes first, by its name, and goes into c; b's callee isn't through when it's b's turn.
            t.check(stContains(f["lib_a"], "@lib_b"), "in a circle somebody is first", f["lib_a"] ?? "")
            t.check(!stContains(f["lib_c"], "@lib_a"), "and goes into the others", f["lib_c"] ?? "")
            t.check(stContains(f["lib_a"], "@lib_known"), "a call that programs are to see stays", f["lib_a"] ?? "")
        }
    }

    t.section("functions of the library that aren't generic")
    // lib_plain calls lib_step, which calls a copy of lib_twice: made for the library, or one that
    // the program has asked for before. The results are the same in every order.
    let calls = [
        "%2 = function_ref @lib_plain : $@convention(thin) (Int) -> Int\n  %3 = apply %2(%0) : $@convention(thin) (Int) -> Int",
        "%4 = function_ref @lib_step : $@convention(thin) (Int) -> Int\n  %5 = apply %4(%0) : $@convention(thin) (Int) -> Int",
        "%6 = alloc_stack $Int\n  %7 = function_ref @lib_twice : $@convention(thin) <τ_0_0> (@in_guaranteed τ_0_0) -> @out τ_0_0\n"
            + "  %8 = apply %7<Int>(%6, %1) : $@convention(thin) <τ_0_0> (@in_guaranteed τ_0_0) -> @out τ_0_0\n  dealloc_stack %6 : $*Int",
    ]
    let plain = { (kind: String, order: [Int]) in """
    import Builtin
    import Swift
    sil \(kind)[ossa] @lib_copy : $@convention(thin) <T> (@in_guaranteed T) -> @out T {
    bb0(%0 : $*T, %1 : $*T):
      copy_addr %1 to [init] %0 : $*T
      %3 = tuple ()
      return %3 : $()
    }
    sil \(kind)[ossa] @lib_twice : $@convention(thin) <T> (@in_guaranteed T) -> @out T {
    bb0(%0 : $*T, %1 : $*T):
      %2 = alloc_stack $T
      %3 = function_ref @lib_copy : $@convention(thin) <τ_0_0> (@in_guaranteed τ_0_0) -> @out τ_0_0
      %4 = apply %3<T>(%2, %1) : $@convention(thin) <τ_0_0> (@in_guaranteed τ_0_0) -> @out τ_0_0
      %5 = apply %3<T>(%0, %2) : $@convention(thin) <τ_0_0> (@in_guaranteed τ_0_0) -> @out τ_0_0
      destroy_addr %2 : $*T
      dealloc_stack %2 : $*T
      %8 = tuple ()
      return %8 : $()
    }
    sil \(kind)[ossa] @lib_step : $@convention(thin) (Int) -> Int {
    bb0(%0 : $Int):
      %1 = alloc_stack $Int
      %2 = alloc_stack $Int
      store %0 to [trivial] %2 : $*Int
      %4 = function_ref @lib_twice : $@convention(thin) <τ_0_0> (@in_guaranteed τ_0_0) -> @out τ_0_0
      %5 = apply %4<Int>(%1, %2) : $@convention(thin) <τ_0_0> (@in_guaranteed τ_0_0) -> @out τ_0_0
      %6 = load [trivial] %1 : $*Int
      dealloc_stack %2 : $*Int
      dealloc_stack %1 : $*Int
      return %6 : $Int
    }
    sil \(kind)[ossa] @lib_plain : $@convention(thin) (Int) -> Int {
    bb0(%0 : $Int):
      %1 = function_ref @lib_step : $@convention(thin) (Int) -> Int
      %2 = apply %1(%0) : $@convention(thin) (Int) -> Int
      %3 = apply %1(%2) : $@convention(thin) (Int) -> Int
      return %3 : $Int
    }
    sil [ossa] @use : $@convention(thin) (Int, @in_guaranteed Int) -> () {
    bb0(%0 : $Int, %1 : $*Int):
      \(order.map { calls[$0] }.joined(separator: "\n  "))
      %9 = tuple ()
      return %9 : $()
    }
    """ }
    for (kind, order) in ["[serialized] ", ""].flatMap({ k in [[0, 1, 2], [2, 1, 0], [1, 2, 0], [2, 0, 1]].map { (k, $0) } }) {
        if order == [0, 1, 2] { before = "" }
        stSpecialize(t, library, plain(kind, order), ["mandatory-performance-optimizations"], embedded: true, libraryHas: "lib_") { f, _ in
            let now = ["lib_plain", "lib_step"].map { f[$0] ?? "?" }.joined(separator: "\n")
            if before.isEmpty { before = now } else { t.equal(now, before, "the same functions") }
            for n in ["lib_plain", "lib_step"] {
                t.check(f[n] != nil && !stContains(f[n], "apply") && !stContains(f[n], "alloc_stack"), n + " has been through the library's passes", f[n] ?? "")
            }
            t.check(stContains(f["use"], "@lib_plain"), "and doesn't go into the program yet", f["use"] ?? "")
        }
    }
    stSpecialize(t, library, plain("", [0, 1, 2]), ["mandatory-performance-optimizations"], embedded: true) { f, _ in
        t.check(stContains(f["lib_plain"], "@lib_step"), "a program's own function stays as it is", f["lib_plain"] ?? "")
    }
}
