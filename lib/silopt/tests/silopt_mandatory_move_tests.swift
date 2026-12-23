// "sil-move-only-checker" on functions written for it. What is expected is what sil-opt makes of
// the same text.

/// The kinds of a function's instructions with their ownership, `|` before each block but the first, without functions, tuples and returns.
private func stMoves(_ l: SldLoader, _ name: String) -> String {
    guard let f = l.module.function(named: name) else { return "no @" + name }
    var r: [String] = []
    for b in f.blocks {
        if b != f.entryBlock { r.append("|") }
        for i in b.instructions where !(i is FunctionRefInst || i is TupleInst || i is ReturnInst) {
            var s = "\(i.nsilKind.name)"
            if let a = i as? BeginAccessInst { s += a.accessKind == .modify ? "[modify]" : a.accessKind == .read ? "[read]" : "[other]" }
            if let x = i as? LoadInst { s += x.loadOwnership == .take ? "[take]" : x.loadOwnership == .copy ? "[copy]" : "" }
            if let x = i as? StoreInst { s += x.storeOwnership == .initialize ? "[init]" : x.storeOwnership == .assign ? "[assign]" : "" }
            if let d = i as? DebugValueInst, d.operands[0].value is Undef { s = "undef" }
            r.append(s)
        }
    }
    return r.joined(separator: " ")
}

func stTestNoncopyable(_ t: Tests) {
    guard let header = t.readFile("lib/silload/fixtures/Swift.decls") else { return }
    let library = StxTypeTable(StxContext())
    library.add(header); library.addShims(); library.endLibrary()

    t.section("noncopyable values: the last copy is a move")
    var said: [String] = []
    stMandatory(t, library, """
    sil_stage raw
    import Builtin
    import Swift
    struct Resource : ~Copyable {
      @_hasStorage var fd: Int32
      deinit
    }
    struct Pair : ~Copyable {
      @_hasStorage var a: Resource
      @_hasStorage var b: Resource
    }
    sil @look : $@convention(thin) (@guaranteed Resource) -> ()
    sil @eat : $@convention(thin) (@owned Resource) -> ()
    sil @fill : $@convention(thin) () -> @owned Resource

    // SILGen's own deinit.
    sil [ossa] @deinit_ : $@convention(method) (@owned Resource) -> () {
    bb0(%0 : @owned $Resource):
      %1 = alloc_stack $Resource, let, name "self", argno 1
      %2 = mark_unresolved_non_copyable_value [consumable_and_assignable] %1 : $*Resource
      store %0 to [init] %2 : $*Resource
      %4 = drop_deinit %2 : $*Resource
      debug_value %4 : $*Resource, let, name "self", argno 1, expr op_deref
      dealloc_stack %1 : $*Resource
      %8 = tuple ()
      return %8 : $()
    }
    // The last copy is a move, the one before it a borrow.
    sil [ossa] @lastUse : $@convention(thin) (@owned Resource) -> () {
    bb0(%0 : @owned $Resource):
      %1 = alloc_stack [lexical] $Resource, var, name "x"
      %2 = mark_unresolved_non_copyable_value [consumable_and_assignable] %1 : $*Resource
      store %0 to [init] %2 : $*Resource
      %4 = begin_access [read] [static] %2 : $*Resource
      %5 = load [copy] %4 : $*Resource
      %6 = function_ref @look : $@convention(thin) (@guaranteed Resource) -> ()
      %7 = apply %6(%5) : $@convention(thin) (@guaranteed Resource) -> ()
      destroy_value %5 : $Resource
      end_access %4 : $*Resource
      %10 = begin_access [deinit] [static] %2 : $*Resource
      %11 = load [copy] %10 : $*Resource
      end_access %10 : $*Resource
      %13 = function_ref @eat : $@convention(thin) (@owned Resource) -> ()
      %14 = apply %13(%11) : $@convention(thin) (@owned Resource) -> ()
      destroy_addr %2 : $*Resource
      dealloc_stack %1 : $*Resource
      %17 = tuple ()
      return %17 : $()
    }
    // Consumed on one way only: the other destroys it.
    sil [ossa] @oneWay : $@convention(thin) (@owned Resource) -> () {
    bb0(%0 : @owned $Resource):
      %1 = alloc_stack [lexical] $Resource, var, name "x"
      %2 = mark_unresolved_non_copyable_value [consumable_and_assignable] %1 : $*Resource
      store %0 to [init] %2 : $*Resource
      cond_br undef, bb1, bb2
    bb1:
      %11 = load [copy] %2 : $*Resource
      %13 = function_ref @eat : $@convention(thin) (@owned Resource) -> ()
      %14 = apply %13(%11) : $@convention(thin) (@owned Resource) -> ()
      br bb3
    bb2:
      br bb3
    bb3:
      destroy_addr %2 : $*Resource
      dealloc_stack %1 : $*Resource
      %17 = tuple ()
      return %17 : $()
    }
    // One part goes, the other stays.
    sil [ossa] @part : $@convention(thin) (@owned Pair) -> () {
    bb0(%0 : @owned $Pair):
      %1 = alloc_stack [lexical] $Pair, var, name "x"
      %2 = mark_unresolved_non_copyable_value [consumable_and_assignable] %1 : $*Pair
      store %0 to [init] %2 : $*Pair
      %3 = struct_element_addr %2 : $*Pair, #Pair.a
      %11 = load [copy] %3 : $*Resource
      %13 = function_ref @eat : $@convention(thin) (@owned Resource) -> ()
      %14 = apply %13(%11) : $@convention(thin) (@owned Resource) -> ()
      destroy_addr %2 : $*Pair
      dealloc_stack %1 : $*Pair
      %17 = tuple ()
      return %17 : $()
    }
    // A new value after the old one has gone.
    sil [ossa] @again : $@convention(thin) (@inout Resource) -> () {
    bb0(%0 : $*Resource):
      %2 = mark_unresolved_non_copyable_value [consumable_and_assignable] %0 : $*Resource
      %11 = load [copy] %2 : $*Resource
      %13 = function_ref @eat : $@convention(thin) (@owned Resource) -> ()
      %14 = apply %13(%11) : $@convention(thin) (@owned Resource) -> ()
      %15 = function_ref @fill : $@convention(thin) () -> @owned Resource
      %16 = apply %15() : $@convention(thin) () -> @owned Resource
      store %16 to [assign] %2 : $*Resource
      %17 = tuple ()
      return %17 : $()
    }
    // A borrowed argument.
    sil [ossa] @borrowed : $@convention(thin) (@guaranteed Resource) -> () {
    bb0(%0 : @guaranteed $Resource):
      %1 = copy_value %0 : $Resource
      %2 = mark_unresolved_non_copyable_value [no_consume_or_assign] %1 : $Resource
      %3 = begin_borrow %2 : $Resource
      %6 = function_ref @look : $@convention(thin) (@guaranteed Resource) -> ()
      %7 = apply %6(%3) : $@convention(thin) (@guaranteed Resource) -> ()
      end_borrow %3 : $Resource
      destroy_value %2 : $Resource
      %17 = tuple ()
      return %17 : $()
    }
    sil [ossa] @borrowedAddress : $@convention(thin) (@in_guaranteed Resource) -> () {
    bb0(%0 : $*Resource):
      %2 = mark_unresolved_non_copyable_value [no_consume_or_assign] %0 : $*Resource
      %3 = load [copy] %2 : $*Resource
      %6 = function_ref @look : $@convention(thin) (@guaranteed Resource) -> ()
      %7 = apply %6(%3) : $@convention(thin) (@guaranteed Resource) -> ()
      destroy_value %3 : $Resource
      %17 = tuple ()
      return %17 : $()
    }
    // Errors.
    sil [ossa] @twice : $@convention(thin) (@owned Resource) -> () {
    bb0(%0 : @owned $Resource):
      %1 = alloc_stack [lexical] $Resource, var, name "twice"
      %2 = mark_unresolved_non_copyable_value [consumable_and_assignable] %1 : $*Resource
      store %0 to [init] %2 : $*Resource
      %11 = load [copy] %2 : $*Resource
      %13 = function_ref @eat : $@convention(thin) (@owned Resource) -> ()
      %14 = apply %13(%11) : $@convention(thin) (@owned Resource) -> ()
      %15 = load [copy] %2 : $*Resource
      %16 = apply %13(%15) : $@convention(thin) (@owned Resource) -> ()
      destroy_addr %2 : $*Resource
      dealloc_stack %1 : $*Resource
      %17 = tuple ()
      return %17 : $()
    }
    sil [ossa] @loop : $@convention(thin) (@owned Resource) -> () {
    bb0(%0 : @owned $Resource):
      %1 = alloc_stack [lexical] $Resource, var, name "loop"
      %2 = mark_unresolved_non_copyable_value [consumable_and_assignable] %1 : $*Resource
      store %0 to [init] %2 : $*Resource
      br bb1
    bb1:
      %11 = load [copy] %2 : $*Resource
      %13 = function_ref @eat : $@convention(thin) (@owned Resource) -> ()
      %14 = apply %13(%11) : $@convention(thin) (@owned Resource) -> ()
      cond_br undef, bb2, bb3
    bb2:
      br bb1
    bb3:
      destroy_addr %2 : $*Resource
      dealloc_stack %1 : $*Resource
      %17 = tuple ()
      return %17 : $()
    }
    sil [ossa] @lent : $@convention(thin) (@guaranteed Resource) -> () {
    bb0(%0 : @guaranteed $Resource):
      %1 = copy_value %0 : $Resource
      %2 = mark_unresolved_non_copyable_value [no_consume_or_assign] %1 : $Resource
      debug_value %2 : $Resource, let, name "lent"
      %13 = function_ref @eat : $@convention(thin) (@owned Resource) -> ()
      %14 = apply %13(%2) : $@convention(thin) (@owned Resource) -> ()
      %17 = tuple ()
      return %17 : $()
    }
    """, ["sil-move-only-checker"], prepare: { l in
        l.module.ast.diagnosticHandler = { said.append("\($0.location.position): \($0.message)") }
    }) { l in
        t.equal(stMoves(l, "deinit_"),
                "alloc_stack store[init] struct_element_addr undef drop_deinit undef debug_value dealloc_stack", "deinit_")
        t.equal(stMoves(l, "lastUse"),
                "alloc_stack store[init] begin_access[read] load_borrow apply end_borrow end_access begin_access[modify] load[take] undef end_access apply dealloc_stack", "lastUse")
        t.equal(stMoves(l, "oneWay"),
                "alloc_stack store[init] cond_br | load[take] undef apply br | destroy_addr undef br | dealloc_stack", "oneWay")
        t.equal(stMoves(l, "part"),
                "alloc_stack store[init] struct_element_addr load[take] undef apply struct_element_addr destroy_addr undef dealloc_stack", "part")
        t.equal(stMoves(l, "again"),
                "load[take] apply apply store[init]", "again")
        t.equal(stMoves(l, "borrowed"),
                "apply", "borrowed")
        t.equal(stMoves(l, "borrowedAddress"),
                "load_borrow apply end_borrow", "borrowedAddress")
        t.equal(stMoves(l, "twice"),
                "alloc_stack store[init] load_borrow explicit_copy_value end_borrow apply load_borrow explicit_copy_value end_borrow apply destroy_addr dealloc_stack", "twice")
        t.equal(stMoves(l, "loop"),
                "alloc_stack store[init] br | load_borrow explicit_copy_value end_borrow apply cond_br | br | destroy_addr dealloc_stack", "loop")
        t.equal(stMoves(l, "lent"),
                "explicit_copy_value debug_value apply", "lent")
    }
    t.equal(said.joined(separator: " | "), """
    125: 'twice' consumed more than once | 127: consumed here | 130: consumed again here | 140: 'loop' consumed in a loop | \
    144: consumed here | 159: 'lent' is borrowed and cannot be consumed | 162: consumed here
    """, "errors")

    t.section("noncopyable values: a part is consumed")
    said = []
    stMandatory(t, library, """
    sil_stage raw
    import Builtin
    import Swift
    struct Resource : ~Copyable {
      @_hasStorage var fd: Int32
      deinit
    }
    struct Pair : ~Copyable {
      @_hasStorage var a: Resource
      @_hasStorage var b: Resource
    }
    struct Outer : ~Copyable {
      @_hasStorage var first: Resource
      @_hasStorage var pair: Pair
    }
    sil @look : $@convention(thin) (@guaranteed Resource) -> ()
    sil @eat : $@convention(thin) (@owned Resource) -> ()
    sil @eat2 : $@convention(thin) (@owned Resource, @owned Resource) -> ()

    sil [ossa] @inner : $@convention(thin) (@owned Outer) -> () {
    bb0(%0 : @owned $Outer):
      %1 = alloc_stack [lexical] $Outer, var, name "x"
      %2 = mark_unresolved_non_copyable_value [consumable_and_assignable] %1 : $*Outer
      store %0 to [init] %2 : $*Outer
      %4 = load [copy] %2 : $*Outer
      %5 = begin_borrow %4 : $Outer
      %6 = struct_extract %5 : $Outer, #Outer.first
      %7 = function_ref @look : $@convention(thin) (@guaranteed Resource) -> ()
      %8 = apply %7(%6) : $@convention(thin) (@guaranteed Resource) -> ()
      %9 = struct_extract %5 : $Outer, #Outer.pair
      %10 = struct_extract %9 : $Pair, #Pair.b
      %11 = copy_value %10 : $Resource
      end_borrow %5 : $Outer
      %13 = function_ref @eat : $@convention(thin) (@owned Resource) -> ()
      %14 = apply %13(%11) : $@convention(thin) (@owned Resource) -> ()
      destroy_value %4 : $Outer
      destroy_addr %2 : $*Outer
      dealloc_stack %1 : $*Outer
      %17 = tuple ()
      return %17 : $()
    }
    sil [ossa] @meet : $@convention(thin) (@owned Pair) -> () {
    bb0(%0 : @owned $Pair):
      %1 = move_value [lexical] %0 : $Pair
      %2 = mark_unresolved_non_copyable_value [consumable_and_assignable] %1 : $Pair
      cond_br undef, bb1, bb2
    bb1:
      %5 = begin_borrow %2 : $Pair
      %7 = struct_extract %5 : $Pair, #Pair.a
      %8 = copy_value %7 : $Resource
      %13 = function_ref @eat : $@convention(thin) (@owned Resource) -> ()
      %14 = apply %13(%8) : $@convention(thin) (@owned Resource) -> ()
      end_borrow %5 : $Pair
      br bb3
    bb2:
      br bb3
    bb3:
      %20 = begin_borrow %2 : $Pair
      %22 = struct_extract %20 : $Pair, #Pair.b
      %23 = function_ref @look : $@convention(thin) (@guaranteed Resource) -> ()
      %24 = apply %23(%22) : $@convention(thin) (@guaranteed Resource) -> ()
      end_borrow %20 : $Pair
      destroy_value %2 : $Pair
      %17 = tuple ()
      return %17 : $()
    }
    sil [ossa] @after : $@convention(thin) (@owned Pair) -> () {
    bb0(%0 : @owned $Pair):
      %1 = move_value [lexical] %0 : $Pair
      %2 = mark_unresolved_non_copyable_value [consumable_and_assignable] %1 : $Pair
      debug_value %2 : $Pair, let, name "after"
      %5 = begin_borrow %2 : $Pair
      %7 = struct_extract %5 : $Pair, #Pair.a
      %8 = copy_value %7 : $Resource
      %13 = function_ref @eat : $@convention(thin) (@owned Resource) -> ()
      %14 = apply %13(%8) : $@convention(thin) (@owned Resource) -> ()
      %23 = function_ref @look : $@convention(thin) (@guaranteed Resource) -> ()
      %24 = apply %23(%7) : $@convention(thin) (@guaranteed Resource) -> ()
      end_borrow %5 : $Pair
      destroy_value %2 : $Pair
      %17 = tuple ()
      return %17 : $()
    }
    sil [ossa] @both : $@convention(thin) (@owned Pair) -> () {
    bb0(%0 : @owned $Pair):
      %1 = move_value [lexical] %0 : $Pair
      %2 = mark_unresolved_non_copyable_value [consumable_and_assignable] %1 : $Pair
      debug_value %2 : $Pair, let, name "both"
      %5 = begin_borrow %2 : $Pair
      %7 = struct_extract %5 : $Pair, #Pair.a
      %8 = copy_value %7 : $Resource
      %9 = copy_value %7 : $Resource
      end_borrow %5 : $Pair
      %13 = function_ref @eat2 : $@convention(thin) (@owned Resource, @owned Resource) -> ()
      %14 = apply %13(%8, %9) : $@convention(thin) (@owned Resource, @owned Resource) -> ()
      destroy_value %2 : $Pair
      %17 = tuple ()
      return %17 : $()
    }
    // Upstream's sil-opt fails on these two: ways that meet need a part of a part, and the
    // place where they meet begins a loop.
    sil [ossa] @deep : $@convention(thin) (@owned Outer) -> () {
    bb0(%0 : @owned $Outer):
      %1 = move_value [lexical] %0 : $Outer
      %2 = mark_unresolved_non_copyable_value [consumable_and_assignable] %1 : $Outer
      cond_br undef, bb1, bb2
    bb1:
      %5 = begin_borrow %2 : $Outer
      %6 = struct_extract %5 : $Outer, #Outer.pair
      %7 = struct_extract %6 : $Pair, #Pair.a
      %8 = copy_value %7 : $Resource
      %13 = function_ref @eat : $@convention(thin) (@owned Resource) -> ()
      %14 = apply %13(%8) : $@convention(thin) (@owned Resource) -> ()
      end_borrow %5 : $Outer
      br bb3
    bb2:
      br bb3
    bb3:
      %20 = begin_borrow %2 : $Outer
      %21 = struct_extract %20 : $Outer, #Outer.pair
      %22 = struct_extract %21 : $Pair, #Pair.b
      %23 = function_ref @look : $@convention(thin) (@guaranteed Resource) -> ()
      %24 = apply %23(%22) : $@convention(thin) (@guaranteed Resource) -> ()
      end_borrow %20 : $Outer
      destroy_value %2 : $Outer
      %17 = tuple ()
      return %17 : $()
    }
    sil [ossa] @loops : $@convention(thin) (@owned Pair) -> () {
    bb0(%0 : @owned $Pair):
      %1 = move_value [lexical] %0 : $Pair
      %2 = mark_unresolved_non_copyable_value [consumable_and_assignable] %1 : $Pair
      cond_br undef, bb1, bb2
    bb1:
      %5 = begin_borrow %2 : $Pair
      %7 = struct_extract %5 : $Pair, #Pair.a
      %8 = copy_value %7 : $Resource
      %13 = function_ref @eat : $@convention(thin) (@owned Resource) -> ()
      %14 = apply %13(%8) : $@convention(thin) (@owned Resource) -> ()
      end_borrow %5 : $Pair
      br bb3
    bb2:
      br bb3
    bb3:
      %20 = begin_borrow %2 : $Pair
      %21 = struct_extract %20 : $Pair, #Pair.b
      %23 = function_ref @look : $@convention(thin) (@guaranteed Resource) -> ()
      %24 = apply %23(%21) : $@convention(thin) (@guaranteed Resource) -> ()
      end_borrow %20 : $Pair
      cond_br undef, bb4, bb5
    bb4:
      br bb3
    bb5:
      destroy_value %2 : $Pair
      %17 = tuple ()
      return %17 : $()
    }
    """, ["sil-move-only-checker"], prepare: { l in
        l.module.ast.diagnosticHandler = { said.append("\($0.location.position): \($0.message)") }
    }) { l in
        t.equal(stMoves(l, "inner"),
                "alloc_stack store[init] load[take] undef begin_borrow struct_extract apply end_borrow destructure_struct destroy_value destructure_struct destroy_value apply dealloc_stack", "inner")
        t.equal(stMoves(l, "meet"),
                "move_value cond_br | destructure_struct apply br | destructure_struct destroy_value br | apply destroy_value", "meet")
        t.equal(stMoves(l, "after"),
                "move_value debug_value begin_borrow struct_extract explicit_copy_value apply apply end_borrow destroy_value", "after")
        t.equal(stMoves(l, "both"),
                "move_value debug_value begin_borrow struct_extract explicit_copy_value explicit_copy_value end_borrow apply destroy_value", "both")
        t.equal(stMoves(l, "deep"),
                "move_value cond_br | destructure_struct destructure_struct apply br | destructure_struct destructure_struct destroy_value br | destroy_value apply destroy_value", "deep")
        t.equal(stMoves(l, "loops"),
                "move_value cond_br | destructure_struct apply br | destructure_struct destroy_value br | apply cond_br | br | destroy_value", "loops")
    }
    t.equal(said.joined(separator: " | "), """
    70: cannot use 'after' after partial consume | 76: partially consumed here | 78: used here | \
    87: 'both' consumed more than once | 95: multiple consumes here | 87: 'both' consumed more than once | 95: multiple consumes here
    """, "errors")
}
