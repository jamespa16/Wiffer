// "definite-init" with what only a compiler knows and SIL text doesn't say: the declarations
// of functions and globals, what a location stands for, and the places of declarations.
// Upstream's definite_init*.sil files test the rest.

/// Runs the pass; the diagnostics as `line: message`, in order.
private func stInitDiagnostics(_ t: Tests, _ library: StxTypeTable, _ sil: String, _ prepare: (SldLoader) -> () = { _ in }) -> [String] {
    var r: [String] = []
    stMandatory(t, library, "import Builtin\nimport Swift\n" + sil, ["definite-init"], prepare: { l in
        prepare(l)
        l.module.ast.diagnosticHandler = { r.append("\($0.location.position): \($0.message)") }
    }) { _ in }
    return r
}

private func stSame(_ t: Tests, _ got: [String], _ wanted: [String], _ what: String) {
    t.check(got == wanted, what, got.joined(separator: " | "))
}

func stTestInitialization(_ t: Tests) {
    guard let header = t.readFile("lib/silload/fixtures/Swift.decls") else { return }
    let library = StxTypeTable(StxContext())
    library.add(header); library.addShims(); library.endLibrary()
    func function(_ l: SldLoader, _ name: String) -> NsilFunctionNode { l.module.function(named: name)!.bridged.node }

    t.section("definite-init: what uses a global variable")
    let global = """
    sil_global hidden [let] @g : $Int
    sil [ossa] @top : $@convention(thin) () -> () {
    bb0:
      alloc_global @g
      %1 = global_addr @g : $*Int
      %2 = mark_uninitialized [var] %1
      mark_function_escape %2
      %4 = tuple ()
      return %4
    }
    """
    for (node, text) in [(NsilLocation.Node.other, "used by function definition"), (.closure, "captured by a closure"), (.defer, "used in defer")] {
        stSame(t, stInitDiagnostics(t, library, global) { l in
            let v = l.ast.makeVar("counter", in: l.ast.makeModule("main"), type: l.module.globals[0].type.bridged.ast)
            v.nsilFlags.insert(.isLet)
            l.module.globals[0].bridged.nsilSetDecl(v)
            for i in l.module.function(named: "top")!.instructions where i is MarkFunctionEscapeInst { i.bridged.node.nsilLocation.node = node }
        }, ["9: constant 'counter' \(text) before being initialized", "8: constant defined here"], text)
    }

    t.section("definite-init: a `let` that is changed")
    let change = """
    struct F { @_hasStorage var n: Int }
    struct S {
      @_hasStorage let f: F
      @_hasStorage @_hasInitialValue let k: Int
    }
    sil @change : $@convention(method) (@inout F) -> ()
    sil [ossa] @make : $@convention(thin) (F) -> S {
    bb0(%0 : $F):
      %1 = alloc_stack $S, var, name "self"
      %2 = mark_uninitialized [rootself] %1
      %3 = struct_element_addr %2, #S.f
      assign %0 to %3
      %5 = struct_element_addr %2, #S.k
      %6 = struct_element_addr %3, #F.n
      %7 = load [trivial] %6
      assign %7 to %5
      %9 = struct_element_addr %2, #S.f
      %10 = function_ref @change : $@convention(method) (@inout F) -> ()
      %11 = apply %10(%9) : $@convention(method) (@inout F) -> ()
      %12 = load [trivial] %2
      dealloc_stack %1
      return %12
    }
    """
    func changed(_ what: String, _ message: String, _ prepare: @escaping (SldLoader, NsilFunctionNode) -> ()) {
        stSame(t, stInitDiagnostics(t, library, change) { l in prepare(l, function(l, "change")) },
                ["21: " + message, "5: change 'let' to 'var' to make it mutable"], what)
    }
    changed("unknown", "immutable value 'self.f' must not be passed inout") { _, _ in }
    changed("method", "mutating method 'change' may not be used on immutable value 'self.f'") { l, f in
        f.nsilDeclRef = BridgedDeclRef(l.ast.makeFunc("change", in: l.ast.makeModule("main")), .function)
    }
    changed("operator", "mutating operator '+=' may not be used on immutable value 'self.f'") { l, f in
        f.nsilDeclRef = BridgedDeclRef(l.ast.makeFunc("+=", in: l.ast.makeModule("main")), .function)
    }
    func accessor(_ name: String, _ kind: StaticString) -> (SldLoader, NsilFunctionNode) -> () {
        { l, f in
            let a = l.ast.makeAccessor(name, in: l.ast.makeModule("main"))
            a.nsilAccessorKind = BridgedStringRef(kind)
            f.nsilDeclRef = BridgedDeclRef(a, .function)
        }
    }
    changed("setter", "cannot mutate property 'n' of immutable value 'self.f'", accessor("n", "setter"))
    changed("subscript", "cannot mutate subscript of immutable value 'self.f'", accessor("subscript", "modify"))
    changed("getter", "mutating accessor for property 'n' may not be used on immutable value 'self.f'", accessor("n", "getter"))
    changed("assignment", "immutable value 'self.f' must not be assigned to") { l, _ in
        for i in l.module.function(named: "make")!.instructions where i is ApplyInst { i.bridged.node.nsilLocation.node = .assignment }
    }
    stSame(t, stInitDiagnostics(t, library, """
    struct S {
      @_hasStorage @_hasInitialValue let k: Int
    }
    sil [ossa] @make : $@convention(thin) (Int) -> S {
    bb0(%0 : $Int):
      %1 = alloc_stack $S, var, name "self"
      %2 = mark_uninitialized [rootself] %1
      %3 = struct_element_addr %2, #S.k
      assign %0 to %3
      assign %0 to %3
      %6 = load [trivial] %2
      dealloc_stack %1
      return %6
    }
    """), ["12: immutable value 'self.k' may only be initialized once", "4: initial value already provided in 'let' declaration",
           "4: change 'let' to 'var' to make it mutable"], "a second value")

    t.section("definite-init: `self` before it is complete")
    let method = """
    class C {
      @_hasStorage var x: Int
    }
    sil @use : $@convention(method) (@guaranteed C) -> ()
    sil @generic : $@convention(method) <T> (@in_guaranteed T) -> ()
    sil [ossa] @direct : $@convention(method) (@owned C) -> @owned C {
    bb0(%0 : @owned $C):
      %1 = mark_uninitialized [rootself] %0
      %2 = begin_borrow %1
      %3 = function_ref @use : $@convention(method) (@guaranteed C) -> ()
      %4 = apply %3(%2) : $@convention(method) (@guaranteed C) -> ()
      end_borrow %2
      unreachable
    }
    sil [ossa] @temporary : $@convention(method) (@owned C) -> @owned C {
    bb0(%0 : @owned $C):
      %1 = mark_uninitialized [rootself] %0
      %2 = begin_borrow %1
      %3 = alloc_stack $C
      %4 = store_borrow %2 to %3
      %5 = function_ref @generic : $@convention(method) <T> (@in_guaranteed T) -> ()
      %6 = apply %5<C>(%4) : $@convention(method) <T> (@in_guaranteed T) -> ()
      end_borrow %4
      dealloc_stack %3
      end_borrow %2
      unreachable
    }
    """
    stSame(t, stInitDiagnostics(t, library, method) { l in
        for (f, m) in [("use", "look"), ("generic", "describe")] {
            function(l, f).nsilDeclRef = BridgedDeclRef(l.ast.makeFunc(m, in: l.ast.makeModule("main")), .function)
        }
    }, ["13: 'self' used in method call 'look' before all stored properties are initialized", "4: 'self.x' not initialized",
        "22: 'self' used in method call 'describe' before all stored properties are initialized", "4: 'self.x' not initialized"], "methods")

    t.section("definite-init: ways out")
    let failable = """
    class C {
      @_hasStorage var x: Int
    }
    sil [ossa] @make : $@convention(method) (Int, @owned C) -> @owned Optional<C> {
    bb0(%0 : $Int, %1 : @owned $C):
      %2 = mark_uninitialized [rootself] %1
      br bb1
    bb1:
      %4 = copy_value %2
      %5 = enum $Optional<C>, #Optional.some!enumelt, %4
      destroy_value %2
      return %5
    }
    """
    func returns(_ l: SldLoader) {
        for i in l.module.function(named: "make")!.instructions where i is BranchInst { i.bridged.node.nsilLocation.kind = .return }
    }
    stSame(t, stInitDiagnostics(t, library, failable) { l in
        let d = l.ast.makeConstructor(in: l.ast.makeModule("main"))
        d.nsilFlags.insert(.isFailable)
        function(l, "make").nsilDeclRef = BridgedDeclRef(d, .initializer)
        returns(l)
    }.prefix(2).map { $0 }, ["9: return from failable initializer before initializing all stored properties; did you mean to return 'nil'?",
                            "4: 'self.x' not initialized"], "return without nil")
    stSame(t, stInitDiagnostics(t, library, """
    struct S {
      @_hasStorage var x: Int
    }
    sil [ossa] @make : $@convention(method) (Int) -> S {
    bb0(%0 : $Int):
      %1 = alloc_stack $S, var, name "self"
      %2 = mark_uninitialized [rootself] %1
      br bb1
    bb1:
      %4 = load [trivial] %2
      dealloc_stack %1
      return %4
    }
    """, returns), ["10: return from initializer without initializing all stored properties", "4: 'self.x' not initialized"], "at the statement")
    t.equal(stInitDiagnostics(t, library, """
    class B {}
    class C : B {
      @_hasStorage var x: Int
    }
    sil @superinit : $@convention(method) (@owned B) -> @owned B
    sil [ossa] @make : $@convention(method) (@owned C) -> @owned C {
    bb0(%0 : @owned $C):
      %1 = alloc_stack $C, let, name "self"
      %2 = mark_uninitialized [derivedself] %1
      store %0 to [init] %2
      %4 = load [take] %2
      %5 = upcast %4 to $B
      %6 = function_ref @superinit : $@convention(method) (@owned B) -> @owned B
      %7 = apply %6(%5) : $@convention(method) (@owned B) -> @owned B
      %8 = unchecked_ref_cast %7 to $C
      store %8 to [init] %2
      %10 = load [copy] %2
      destroy_addr %2
      dealloc_stack %1
      return %10
    }
    """) { l in
        for i in l.module.function(named: "make")!.instructions where i is ApplyInst { i.bridged.node.nsilLocation = NsilLocation() }
    }.first ?? "", "8: property 'self.x' not initialized at implicitly generated super.init call", "a call that nobody wrote")

    t.section("definite-init: a superclass's property without a setter")
    func inherited(before: String, after: String) -> String {
        let set = """
          %20 = load_borrow %2
          %21 = upcast %20 to $B
          %22 = function_ref @x : $@convention(thin) (Int, @thick B.Type) -> @out Int
          %23 = value_metatype $@thick B.Type, %21
          %24 = partial_apply [callee_guaranteed] [on_stack] %22(%23) : $@convention(thin) (Int, @thick B.Type) -> @out Int
          assign_or_init #B.x, self %21 : $B, value %0 : $Int, init %24 : $@noescape @callee_guaranteed (Int) -> @out Int, set undef : $@noescape @callee_guaranteed (Int) -> ()
          destroy_value %24
          end_borrow %20
        """
        return """
        class B {
          @_hasStorage var _x: Int
          var x: Int {
            @storageRestrictions(initializes: _x) init
            get
          }
        }
        class C : B {}
        sil @superinit : $@convention(method) (@owned B) -> @owned B
        sil @x : $@convention(thin) (Int, @thick B.Type) -> @out Int
        sil [ossa] @make : $@convention(method) (Int, @owned C) -> @owned C {
        bb0(%0 : $Int, %1 : @owned $C):
          %2a = alloc_stack $C, let, name "self"
          %2 = mark_uninitialized [derivedself] %2a
          store %1 to [init] %2
        \(before.isEmpty ? "" : set)
          %4 = load [take] %2
          %5 = upcast %4 to $B
          %6 = function_ref @superinit : $@convention(method) (@owned B) -> @owned B
          %7 = apply %6(%5) : $@convention(method) (@owned B) -> @owned B
          %8 = unchecked_ref_cast %7 to $C
          store %8 to [init] %2
        \(after.isEmpty ? "" : set)
          %10 = load [copy] %2
          destroy_addr %2
          dealloc_stack %2a
          return %10
        }
        """
    }
    stSame(t, stInitDiagnostics(t, library, inherited(before: "", after: "x")), ["30: immutable value 'x' may only be initialized once"], "after super.init")
    stSame(t, stInitDiagnostics(t, library, inherited(before: "x", after: "")), ["23: 'self' used before 'super.init' call"], "before super.init")

    t.section("definite-init: an init accessor's results have the fields' names")
    let results = """
    struct S {
      @_hasStorage let x: Int
      @_hasStorage var y: Int
    }
    sil [ossa] @initx : $@convention(thin) (Int) -> (@out Int, @out Int) {
    bb0(%0 : $*Int, %1 : $*Int, %2 : $Int):
      %3 = mark_uninitialized [out] %0
      %4 = mark_uninitialized [out] %1
      assign %2 to %3
      assign %2 to %3
      %7 = tuple ()
      return %7
    }
    """
    stSame(t, stInitDiagnostics(t, library, results) { l in
        let fields = l.module.function(named: "initx")!.blocks.first { _ in true }!.arguments
        let m = l.ast.makeModule("main"), type = fields[0].type.objectType.bridged.ast
        fields[0].bridged.nsilSetDecl(l.ast.makeVar("x", in: m, type: type, isLet: true))
        fields[1].bridged.nsilSetDecl(l.ast.makeVar("y", in: m, type: type))
    }, ["12: immutable value 'x' may only be initialized once", "7: property 'y' not initialized by init accessor"], "names")

    t.section("definite-init: the loader's declarations")
    stMandatory(t, library, """
    import Builtin
    import Swift
    @propertyWrapper struct Box<T> { @_hasStorage var v: T }
    struct S {
      @Box var a: Int { get set _modify }
      @_hasStorage var _a: Box<Int> { get set }
      @_hasStorage var _b: Int { get set }
      var b: Int {
        @storageRestrictions(initializes: _b, accesses: _a) init(v)
        get
      }
    }
    actor A {}
    sil @f : $@convention(thin) (S, A) -> ()
    """, []) { l in
        let p = l.module.function(named: "f")!.argumentTypes, s = p[0].nominal!
        t.equal(s.nsilFields.map { $0.nsilWrappedName.description }, ["a", ""], "wrapped names")
        t.equal(s.nsilInitAccessorProperties.map { v in
            let a = v.nsilInitAccessor!, names = { (l: [VarDecl]) in l.map { $0.nsilNameIdentifier.description }.joined(separator: ",") }
            return v.nsilNameIdentifier.description + "/" + names(a.initializes) + "/" + names(a.accesses) + (a.hasSetter ? "/set" : "/")
        }, ["a/_a//set", "b/_b/_a/"], "init accessors")
        t.check(p[1].nominal!.nsilFlags.contains(.isActor), "an actor")
    }
}
