// "access-enforcement-selection", "mandatory-arc-opts" and "sil-move-only-type-eliminator" on
// functions written for them. What is expected is what sil-opt makes of the same text.

/// The kinds of a function's instructions, `|` before each block but the first, without functions, tuples and returns.
private func stKinds(_ l: SldLoader, _ name: String) -> String {
    guard let f = l.module.function(named: name) else { return "no @" + name }
    var r: [String] = []
    for b in f.blocks {
        if b != f.entryBlock { r.append("|") }
        for i in b.instructions where !(i is FunctionRefInst || i is TupleInst || i is ReturnInst) {
            var s = "\(i.nsilKind.name)"
            if let a = i as? BeginAccessInst { s = a.enforcement == .dynamic ? "dynamic" : a.enforcement == .static ? "static" : "other" }
            if let x = i as? LoadInst, x.loadOwnership == .trivial { s += "[trivial]" }
            if let m = i as? MoveValueInst, m.isLexical { s += "[lexical]" }
            r.append(s)
        }
    }
    return r.joined(separator: " ")
}

func stTestAccessesAndLifetimes(_ t: Tests) {
    guard let header = t.readFile("lib/silload/fixtures/Swift.decls") else { return }
    let library = StxTypeTable(StxContext())
    library.add(header); library.addShims(); library.endLibrary()

    t.section("access enforcement: a box that may have escaped is checked")
    stMandatory(t, library, """
    sil_stage raw
    import Builtin
    import Swift
    sil @escape : $@convention(thin) (@owned @callee_guaranteed () -> ()) -> ()
    sil [ossa] @closure : $@convention(thin) (@guaranteed { var Int }) -> () {
    bb0(%0 : @guaranteed ${ var Int }):
      %1 = project_box %0, 0
      %2 = begin_access [read] [unknown] %1 : $*Int
      end_access %2
      %4 = tuple ()
      return %4
    }
    // Checked once a closure that has the box may be anywhere.
    sil [ossa] @straight : $@convention(thin) () -> () {
    bb0:
      %0 = alloc_box ${ var Int }
      %1 = project_box %0, 0
      %2 = begin_access [modify] [unknown] %1 : $*Int
      end_access %2
      %4 = function_ref @closure : $@convention(thin) (@guaranteed { var Int }) -> ()
      %5 = copy_value %0
      %6 = partial_apply [callee_guaranteed] %4(%5) : $@convention(thin) (@guaranteed { var Int }) -> ()
      %7 = function_ref @escape : $@convention(thin) (@owned @callee_guaranteed () -> ()) -> ()
      %8 = apply %7(%6) : $@convention(thin) (@owned @callee_guaranteed () -> ()) -> ()
      %9 = begin_access [read] [unknown] %1 : $*Int
      end_access %9
      destroy_value %0
      %12 = tuple ()
      return %12
    }
    // In a loop the escape may come first.
    sil [ossa] @loop : $@convention(thin) () -> () {
    bb0:
      %0 = alloc_box ${ var Int }
      %1 = project_box %0, 0
      br bb1
    bb1:
      %2 = begin_access [modify] [unknown] %1 : $*Int
      end_access %2
      %4 = function_ref @closure : $@convention(thin) (@guaranteed { var Int }) -> ()
      %5 = copy_value %0
      %6 = partial_apply [callee_guaranteed] %4(%5) : $@convention(thin) (@guaranteed { var Int }) -> ()
      %7 = function_ref @escape : $@convention(thin) (@owned @callee_guaranteed () -> ()) -> ()
      %8 = apply %7(%6) : $@convention(thin) (@owned @callee_guaranteed () -> ()) -> ()
      cond_br undef, bb2, bb3
    bb2:
      br bb1
    bb3:
      destroy_value %0
      %12 = tuple ()
      return %12
    }
    // Not a box, or an argument.
    sil [ossa] @stack : $@convention(thin) (@inout Int) -> () {
    bb0(%0 : $*Int):
      %1 = begin_access [modify] [unknown] %0 : $*Int
      end_access %1
      %3 = alloc_stack $Int
      %4 = begin_access [modify] [unknown] %3 : $*Int
      end_access %4
      dealloc_stack %3
      %12 = tuple ()
      return %12
    }
    // The closures come before what makes them, and are as their callers need them.
    sil [ossa] @captured_late : $@convention(thin) (@inout_aliasable Int) -> () {
    bb0(%0 : $*Int):
      %1 = begin_access [modify] [unknown] %0 : $*Int
      end_access %1
      %12 = tuple ()
      return %12
    }
    sil [ossa] @captured_early : $@convention(thin) (@inout_aliasable Int) -> () {
    bb0(%0 : $*Int):
      %1 = begin_access [modify] [unknown] %0 : $*Int
      end_access %1
      %12 = tuple ()
      return %12
    }
    sil [ossa] @captures : $@convention(thin) () -> () {
    bb0:
      %0 = alloc_box ${ var Int }
      %1 = project_box %0, 0
      %2 = function_ref @captured_early : $@convention(thin) (@inout_aliasable Int) -> ()
      %3 = apply %2(%1) : $@convention(thin) (@inout_aliasable Int) -> ()
      %4 = function_ref @closure : $@convention(thin) (@guaranteed { var Int }) -> ()
      %5 = copy_value %0
      %6 = partial_apply [callee_guaranteed] %4(%5) : $@convention(thin) (@guaranteed { var Int }) -> ()
      %7 = function_ref @escape : $@convention(thin) (@owned @callee_guaranteed () -> ()) -> ()
      %8 = apply %7(%6) : $@convention(thin) (@owned @callee_guaranteed () -> ()) -> ()
      %9 = function_ref @captured_late : $@convention(thin) (@inout_aliasable Int) -> ()
      %10 = apply %9(%1) : $@convention(thin) (@inout_aliasable Int) -> ()
      destroy_value %0
      %12 = tuple ()
      return %12
    }
    """, ["access-enforcement-selection"]) { l in
        func accesses(_ f: String) -> String { stKinds(l, f).split(separator: " ").filter { $0 == "dynamic" || $0 == "static" || $0 == "other" }.joined(separator: " ") }
        t.equal(accesses("closure"), "dynamic", "in the closure that has the box")
        t.equal(accesses("straight"), "static dynamic", "before and after the closure escapes")
        t.equal(accesses("loop"), "dynamic", "before it, but in a loop")
        t.equal(accesses("stack"), "static static", "an argument, and memory on the stack")
        t.equal(accesses("captured_early"), "static", "a closure that is called before the box escapes")
        t.equal(accesses("captured_late"), "dynamic", "and one after it")
    }

    t.section("mandatory-arc-opts: a copy takes over where the original ends")
    stMandatory(t, library, """
    sil_stage canonical
    import Builtin
    import Swift
    class C {}
    struct S { var c: C }
    sil @use : $@convention(thin) (@guaranteed C) -> ()
    sil @eat : $@convention(thin) (@owned C) -> ()
    sil @make : $@convention(thin) () -> @owned C

    // The copy is returned: it takes over.
    sil [ossa] @returned : $@convention(thin) (@owned C) -> @owned C {
    bb0(%0 : @owned $C):
      %1 = copy_value %0
      destroy_value %0
      return %1
    }
    // The original is used after the copy is gone.
    sil [ossa] @used_later : $@convention(thin) (@owned C) -> () {
    bb0(%0 : @owned $C):
      %1 = copy_value %0
      %2 = function_ref @eat : $@convention(thin) (@owned C) -> ()
      %3 = apply %2(%1) : $@convention(thin) (@owned C) -> ()
      %4 = function_ref @use : $@convention(thin) (@guaranteed C) -> ()
      %5 = apply %4(%0) : $@convention(thin) (@guaranteed C) -> ()
      destroy_value %0
      %7 = tuple ()
      return %7
    }
    // The copy ends after the original.
    sil [ossa] @ends_later : $@convention(thin) (@owned C) -> () {
    bb0(%0 : @owned $C):
      %1 = copy_value %0
      destroy_value %0
      %2 = function_ref @eat : $@convention(thin) (@owned C) -> ()
      %3 = apply %2(%1) : $@convention(thin) (@owned C) -> ()
      %7 = tuple ()
      return %7
    }
    // Of a guaranteed value nothing takes over.
    sil [ossa] @guaranteed : $@convention(thin) (@guaranteed C) -> @owned C {
    bb0(%0 : @guaranteed $C):
      %1 = copy_value %0
      return %1
    }
    // The copy is forwarded into a struct that lives on.
    sil [ossa] @forwarded : $@convention(thin) (@owned C) -> () {
    bb0(%0 : @owned $C):
      %1 = copy_value %0
      %2 = struct $S (%1)
      destroy_value %0
      destroy_value %2
      %7 = tuple ()
      return %7
    }
    // A move that says nothing new, and one that does.
    sil [ossa] @moved : $@convention(thin) () -> () {
    bb0:
      %0 = function_ref @make : $@convention(thin) () -> @owned C
      %1 = apply %0() : $@convention(thin) () -> @owned C
      %2 = move_value %1
      destroy_value %2
      %4 = apply %0() : $@convention(thin) () -> @owned C
      %5 = move_value [lexical] %4
      destroy_value %5
      %7 = tuple ()
      return %7
    }
    // Copies that nothing uses.
    sil [ossa] @unused : $@convention(thin) (@guaranteed S) -> () {
    bb0(%0 : @guaranteed $S):
      %1 = struct_extract %0, #S.c
      %7 = tuple ()
      return %7
    }
    """, ["mandatory-arc-opts"]) { l in
        t.equal(stKinds(l, "returned"), "", "returned")
        t.equal(stKinds(l, "used_later"), "copy_value apply apply destroy_value", "the original is used later")
        t.equal(stKinds(l, "ends_later"), "apply", "the copy ends later")
        t.equal(stKinds(l, "guaranteed"), "copy_value", "of a guaranteed value")
        t.equal(stKinds(l, "forwarded"), "struct destroy_value", "part of a struct")
        t.equal(stKinds(l, "moved"), "apply destroy_value apply move_value[lexical] destroy_value", "moves")
        t.equal(stKinds(l, "unused"), "struct_extract", "other values that nothing uses stay")
    }

    t.section("wrapped types, and moves of trivial values")
    stMandatory(t, library, """
    sil_stage raw
    import Builtin
    import Swift
    class C {}
    sil @use_int : $@convention(thin) (Int) -> ()
    sil @use : $@convention(thin) (@guaranteed C) -> ()
    // Moves of trivial values are nothing; of others they stay.
    sil [ossa] @moves : $@convention(thin) (Int, @owned C) -> () {
    bb0(%0 : $Int, %1 : @owned $C):
      %2 = move_value [var_decl] %0
      extend_lifetime %2
      %4 = move_value [lexical] %1
      extend_lifetime %4
      destroy_value %4
      %7 = tuple ()
      return %7
    }
    sil [ossa] @wrapped_int : $@convention(thin) (Int) -> () {
    bb0(%0 : $Int):
      %1 = copyable_to_moveonlywrapper [owned] %0
      %2 = move_value [lexical] %1
      %3 = begin_borrow %2
      %4 = moveonlywrapper_to_copyable [guaranteed] %3
      %5 = function_ref @use_int : $@convention(thin) (Int) -> ()
      %6 = apply %5(%4) : $@convention(thin) (Int) -> ()
      end_borrow %3
      destroy_value %2
      %9 = tuple ()
      return %9
    }
    sil [ossa] @wrapped_object : $@convention(thin) (@owned C) -> () {
    bb0(%0 : @owned $C):
      %1 = copyable_to_moveonlywrapper [owned] %0
      %2 = move_value [lexical] %1
      %3 = begin_borrow %2
      %4 = moveonlywrapper_to_copyable [guaranteed] %3
      %5 = function_ref @use : $@convention(thin) (@guaranteed C) -> ()
      %6 = apply %5(%4) : $@convention(thin) (@guaranteed C) -> ()
      end_borrow %3
      destroy_value %2
      %9 = tuple ()
      return %9
    }
    sil [ossa] @wrapped_memory : $@convention(thin) (Int) -> Int {
    bb0(%0 : $Int):
      %1 = alloc_stack $@moveOnly Int
      %2 = moveonlywrapper_to_copyable_addr %1
      store %0 to [trivial] %2
      %4 = load [take] %1
      %5 = moveonlywrapper_to_copyable [owned] %4
      dealloc_stack %1
      return %5
    }
    """, ["sil-move-only-type-eliminator"]) { l in
        t.equal(stKinds(l, "moves"), "move_value[lexical] extend_lifetime destroy_value", "moves")
        t.equal(stKinds(l, "wrapped_int"), "apply", "a trivial value")
        t.equal(stKinds(l, "wrapped_object"), "move_value[lexical] begin_borrow apply end_borrow destroy_value", "an object")
        t.equal(stKinds(l, "wrapped_memory"), "alloc_stack store load[trivial] dealloc_stack", "memory")
    }
}

/// "diagnose-invalid-escaping-captures" and "diagnose-static-exclusivity": the errors and lines are sil-opt's.
func stTestCapturesAndExclusivity(_ t: Tests) {
    guard let header = t.readFile("lib/silload/fixtures/Swift.decls") else { return }
    let library = StxTypeTable(StxContext())
    library.add(header); library.addShims(); library.endLibrary()

    t.section("closures that escape, and overlapping accesses")
    var said: [String] = []
    stMandatory(t, library, """
    sil_stage raw
    import Builtin
    import Swift
    struct Two {
      @_hasStorage var a: Int
      @_hasStorage var b: Int
    }
    sil @escape : $@convention(thin) (@owned @callee_guaranteed () -> ()) -> ()
    sil @run : $@convention(thin) (@guaranteed @noescape @callee_guaranteed () -> ()) -> ()
    sil @touch : $@convention(thin) (@inout Int) -> ()
    // The symbols say that the closures are inside.
    sil [ossa] @$s1m5outeryyFyycfU_ : $@convention(thin) (@inout_aliasable Two) -> () {
    bb0(%0 : @closureCapture $*Two):
      %1 = begin_access [modify] [unknown] %0 : $*Two
      %2 = struct_element_addr %1 : $*Two, #Two.a
      %3 = function_ref @touch : $@convention(thin) (@inout Int) -> ()
      %4 = apply %3(%2) : $@convention(thin) (@inout Int) -> ()
      end_access %1 : $*Two
      %6 = tuple ()
      return %6 : $()
    }
    // An `inout` parameter in a closure that something keeps.
    sil [ossa] @$s1m5outeryyF : $@convention(thin) (@inout Two) -> () {
    bb0(%0 : $*Two):
      debug_value %0 : $*Two, var, name "two", argno 1, expr op_deref
      %2 = function_ref @$s1m5outeryyFyycfU_ : $@convention(thin) (@inout_aliasable Two) -> ()
      %3 = partial_apply [callee_guaranteed] %2(%0) : $@convention(thin) (@inout_aliasable Two) -> ()
      %4 = function_ref @escape : $@convention(thin) (@owned @callee_guaranteed () -> ()) -> ()
      %5 = apply %4(%3) : $@convention(thin) (@owned @callee_guaranteed () -> ()) -> ()
      %6 = tuple ()
      return %6 : $()
    }
    // One that nothing keeps, while a part of the variable is changed: the other part, then the same one.
    sil [ossa] @$s1m4partyyF : $@convention(thin) () -> () {
    bb0:
      %0 = alloc_box ${ var Two }, var, name "pair"
      %1 = mark_uninitialized [var] %0 : ${ var Two }
      %2 = project_box %1 : ${ var Two }, 0
      %3 = function_ref @$s1m5outeryyFyycfU_ : $@convention(thin) (@inout_aliasable Two) -> ()
      %4 = partial_apply [callee_guaranteed] %3(%2) : $@convention(thin) (@inout_aliasable Two) -> ()
      %5 = convert_escape_to_noescape [not_guaranteed] %4 : $@callee_guaranteed () -> () to $@noescape @callee_guaranteed () -> ()
      %6 = function_ref @run : $@convention(thin) (@guaranteed @noescape @callee_guaranteed () -> ()) -> ()
      %7 = begin_access [modify] [unknown] %2 : $*Two
      %8 = struct_element_addr %7 : $*Two, #Two.b
      %9 = apply %6(%5) : $@convention(thin) (@guaranteed @noescape @callee_guaranteed () -> ()) -> ()
      %10 = function_ref @touch : $@convention(thin) (@inout Int) -> ()
      %11 = apply %10(%8) : $@convention(thin) (@inout Int) -> ()
      end_access %7 : $*Two
      %13 = begin_access [read] [unknown] %2 : $*Two
      %14 = struct_element_addr %13 : $*Two, #Two.a
      %15 = apply %6(%5) : $@convention(thin) (@guaranteed @noescape @callee_guaranteed () -> ()) -> ()
      %16 = load [trivial] %14 : $*Int
      end_access %13 : $*Two
      destroy_value %5 : $@noescape @callee_guaranteed () -> ()
      destroy_value %4 : $@callee_guaranteed () -> ()
      destroy_value %1 : ${ var Two }
      %21 = tuple ()
      return %21 : $()
    }
    // Two accesses in one function: of different parts, then of the whole and a part.
    sil [ossa] @$s1m4bothyyF : $@convention(thin) (@inout Two) -> () {
    bb0(%0 : $*Two):
      debug_value %0 : $*Two, var, name "two", argno 1, expr op_deref
      %2 = begin_access [modify] [unknown] %0 : $*Two
      %3 = struct_element_addr %2 : $*Two, #Two.a
      %4 = begin_access [modify] [unknown] %0 : $*Two
      %5 = struct_element_addr %4 : $*Two, #Two.b
      %6 = function_ref @touch : $@convention(thin) (@inout Int) -> ()
      %7 = apply %6(%3) : $@convention(thin) (@inout Int) -> ()
      %8 = apply %6(%5) : $@convention(thin) (@inout Int) -> ()
      end_access %4 : $*Two
      %10 = begin_access [read] [unknown] %0 : $*Two
      %11 = load [trivial] %10 : $*Two
      end_access %10 : $*Two
      end_access %2 : $*Two
      %14 = tuple ()
      return %14 : $()
    }
    """, ["diagnose-invalid-escaping-captures", "diagnose-static-exclusivity"], prepare: { l in
        l.module.ast.diagnosticHandler = { said.append("\($0.location.position): \($0.message)") }
    }) { l in
        t.check(l.module.function(named: "$s1m5outeryyFyycfU_")!.hasSemanticsAttribute("sil.optimizer.moveonly.diagnostic.ignore"), "the closure is marked")
    }
    t.equal(said.joined(separator: "\n"), """
    27: escaping closure captures 'inout' parameter 'two'
    23: parameter 'two' is declared 'inout'
    14: captured here
    14: overlapping accesses to 'pair.a', but modification requires exclusive access; consider copying to a local variable
    49: conflicting access is here
    64: overlapping accesses to 'two.a', but modification requires exclusive access; consider copying to a local variable
    72: conflicting access is here
    """, "errors")
}
