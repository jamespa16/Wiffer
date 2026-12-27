// lib/silopt/sopt_ondemand.swift: functions of the library go through the mandatory passes when
// something needs them. What does come out is the same as without that, whoever asks first.

private let stOnDemandPasses = [
    "mandatory-inlining", "mandatory-linker", "mandatory-redundant-load-elimination", "diagnostic-constant-propagation",
    "mandatory-dead-object-elimination", "diagnose-unreachable", "diagnose-infinite-recursion", "dataflow-diagnostics", "onone-simplification",
    "mandatory-performance-optimizations", "onone-simplification", "initialize-static-globals", "mandatory-destroy-hoisting", "sil-deadfuncelim",
]

/// What is left of the module: its definitions, in their order, and their bodies; and the diagnostics.
private func stOnDemand(_ t: Tests, _ library: StxTypeTable, _ sil: String, onDemand: Bool, linked: [String] = [], librarysPasses: Bool = false) -> (names: [String], bodies: [String: String], diagnostics: [String]) {
    var r: (names: [String], bodies: [String: String], diagnostics: [String]) = ([], [:], [])
    var said: [String] = []
    stMandatory(t, library, sil, stOnDemandPasses, { o in
        o.isEmbedded = true
        o.linkedFunctions = linked
        o.isLibrary = { $0.name.string.hasPrefix("lib_") }
        o.isOnDemand = onDemand
        o.optimizesLibrary = librarysPasses
    }, prepare: { l in l.module.ast.diagnosticHandler = { said.append("\($0.location.position): \($0.message)") } }) { l in
        l.module.ast.diagnosticHandler = nil
        r.names = l.module.functions.filter { $0.isDefinition }.map { $0.name.string }
        r.bodies = stBodies(l, Set(l.module.functions.map { $0.name.string }))
        r.diagnostics = said
        t.equal(l.module.functionsSetAside.count, 0, "nothing stays set aside")
    }
    return r
}

/// Functions that the program needs are what they are when all go through the passes.
private func stSameOnDemand(_ t: Tests, _ library: StxTypeTable, _ sil: String, _ needed: [String], without: [String], linked: [String] = [], _ what: String) {
    let all = stOnDemand(t, library, sil, onDemand: false, linked: linked), some = stOnDemand(t, library, sil, onDemand: true, linked: linked)
    for n in needed { t.check(some.names.contains(n), what, "@\(n) is needed") }
    for n in without { t.check(!some.names.contains(n), what, "@\(n) isn't needed") }
    t.equal(some.names, all.names.filter { some.names.contains($0) }, what + ": the order")
    for n in some.names { t.equal(some.bodies[n], all.bodies[n], what + ": @" + n) }
    // After the library's own passes less is needed: what it calls has gone into the callers.
    let small = stOnDemand(t, library, sil, onDemand: true, linked: linked, librarysPasses: true)
    let others = stOnDemand(t, library, sil, onDemand: false, linked: linked, librarysPasses: true)
    for n in without + small.names.filter({ !some.names.contains($0) }) { t.check(!small.names.contains(n), what, "@\(n) isn't needed after the library's own passes") }
    for n in linked { t.check(small.names.contains(n), what, "@\(n) stays") }
    for n in small.names { t.equal(small.bodies[n], others.bodies[n], what + " after the library's own passes: @" + n) }
}

private let stOnDemandStart = """
import Builtin
import Swift
sil @opaque : $@convention(thin) () -> ()

"""

/// `lib_a` to `lib_c` call each other through transparent functions, one of which calls more.
private func stOnDemandLibrary(_ callers: [String]) -> String {
    var s = stOnDemandStart
    s += """
    sil [transparent] [ossa] @lib_small : $@convention(thin) (Int) -> Int {
    bb0(%0 : $Int):
      %1 = function_ref @lib_smaller : $@convention(thin) (Int) -> Int
      %2 = apply %1(%0) : $@convention(thin) (Int) -> Int
      return %2
    }
    sil [transparent] [ossa] @lib_smaller : $@convention(thin) (Int) -> Int {
    bb0(%0 : $Int):
      %1 = alloc_stack $Int
      store %0 to [trivial] %1
      %3 = load [trivial] %1
      dealloc_stack %1
      %5 = function_ref @opaque : $@convention(thin) () -> ()
      %6 = apply %5() : $@convention(thin) () -> ()
      return %3
    }

    """
    for (n, callee) in [("lib_a", "lib_b"), ("lib_b", "lib_c"), ("lib_c", "lib_small"), ("lib_unused", "lib_small")] {
        s += """
        sil [ossa] @\(n) : $@convention(thin) (Int) -> Int {
        bb0(%0 : $Int):
          %1 = function_ref @lib_small : $@convention(thin) (Int) -> Int
          %2 = apply %1(%0) : $@convention(thin) (Int) -> Int
          %3 = function_ref @\(callee) : $@convention(thin) (Int) -> Int
          %4 = apply %3(%2) : $@convention(thin) (Int) -> Int
          return %4
        }

        """
    }
    for (i, c) in callers.enumerated() {
        s += """
        sil [ossa] @user\(i) : $@convention(thin) (Int) -> Int {
        bb0(%0 : $Int):
          %1 = function_ref @\(c) : $@convention(thin) (Int) -> Int
          %2 = apply %1(%0) : $@convention(thin) (Int) -> Int
          return %2
        }

        """
    }
    return s
}

func stTestOnDemand(_ t: Tests, _ library: StxTypeTable) {
    t.section("the library on demand")
    stSameOnDemand(t, library, stOnDemandLibrary(["lib_a"]), ["user0", "lib_a", "lib_b", "lib_c"], without: ["lib_unused"], "calls")
    stSameOnDemand(t, library, stOnDemandLibrary(["lib_c"]), ["user0", "lib_c"], without: ["lib_a", "lib_b", "lib_unused"], "one call")
    // Also where the transparent function itself is wanted, before or after it goes into others.
    for order in [["lib_a", "lib_small", "lib_b"], ["lib_small", "lib_a"], ["lib_c", "lib_smaller", "lib_small", "lib_a"]] {
        stSameOnDemand(t, library, stOnDemandLibrary(order), ["lib_a", "lib_b", "lib_c"], without: ["lib_unused"], "asked for in the order \(order)")
    }
    let forward = stOnDemand(t, library, stOnDemandLibrary(["lib_a", "lib_b", "lib_small"]), onDemand: true)
    let backward = stOnDemand(t, library, stOnDemandLibrary(["lib_small", "lib_b", "lib_a"]), onDemand: true)
    for n in ["lib_a", "lib_b", "lib_c", "lib_small"] { t.equal(forward.bodies[n], backward.bodies[n], "the same @\(n) for another order") }

    // What the back end asks for by its name.
    stSameOnDemand(t, library, stOnDemandLibrary([]), ["lib_unused", "lib_c"], without: ["lib_a", "lib_b"], linked: ["lib_unused", "lib_c"], "by name")

    // Specialisation: only the copy is needed.
    let generic = { (linkage: String) in stOnDemandStart + """
    sil \(linkage)[ossa] @lib_generic : $@convention(thin) <T> (@in_guaranteed T) -> @out T {
    bb0(%0 : $*T, %1 : $*T):
      copy_addr %1 to [init] %0
      %3 = function_ref @lib_other : $@convention(thin) <T> (@in_guaranteed T) -> ()
      %4 = apply %3<T>(%1) : $@convention(thin) <τ_0_0> (@in_guaranteed τ_0_0) -> ()
      return %4
    }
    sil \(linkage)[ossa] @lib_other : $@convention(thin) <T> (@in_guaranteed T) -> () {
    bb0(%1 : $*T):
      %3 = function_ref @lib_plain : $@convention(thin) () -> ()
      %4 = apply %3() : $@convention(thin) () -> ()
      return %4
    }
    sil \(linkage)[ossa] @lib_plain : $@convention(thin) () -> () {
    bb0:
      %1 = function_ref @opaque : $@convention(thin) () -> ()
      %2 = apply %1() : $@convention(thin) () -> ()
      return %2
    }
    sil \(linkage)[ossa] @lib_never : $@convention(thin) () -> () {
    bb0:
      %1 = function_ref @lib_plain : $@convention(thin) () -> ()
      %2 = apply %1() : $@convention(thin) () -> ()
      return %2
    }
    sil [ossa] @user : $@convention(thin) (Int) -> Int {
    bb0(%0 : $Int):
      %1 = alloc_stack $Int
      %2 = alloc_stack $Int
      store %0 to [trivial] %1
      %4 = function_ref @lib_generic : $@convention(thin) <T> (@in_guaranteed T) -> @out T
      %5 = apply %4<Int>(%2, %1) : $@convention(thin) <τ_0_0> (@in_guaranteed τ_0_0) -> @out τ_0_0
      %6 = load [trivial] %2
      dealloc_stack %2
      dealloc_stack %1
      return %6
    }
    """ }
    stSameOnDemand(t, library, generic(""), ["user", "lib_plain"], without: ["lib_never"], "specialisation")
    // As the compiler has them: the generic functions go, and nothing may refer to them any more.
    stSameOnDemand(t, library, generic("shared "), ["user", "lib_plain"], without: ["lib_never", "lib_generic", "lib_other"], "specialisation, then only for the module")

    // A global's static initialiser and one that runs once.
    let globals = stOnDemandStart + """
    sil_global [let] @table : $@callee_guaranteed () -> () = {
      %0 = function_ref @lib_in_table : $@convention(thin) () -> ()
      %initval = thin_to_thick_function %0 to $@callee_guaranteed () -> ()
    }
    sil_global private @token : $Builtin.Word
    sil [ossa] @lib_in_table : $@convention(thin) () -> () {
    bb0:
      %1 = function_ref @opaque : $@convention(thin) () -> ()
      %2 = apply %1() : $@convention(thin) () -> ()
      return %2
    }
    sil [global_init_once_fn] [ossa] @lib_once : $@convention(c) () -> () {
    bb0:
      %1 = function_ref @opaque : $@convention(thin) () -> ()
      %2 = apply %1() : $@convention(thin) () -> ()
      return %2
    }
    sil [ossa] @lib_no_table : $@convention(thin) () -> () {
    bb0:
      %2 = tuple ()
      return %2
    }
    sil [ossa] @user : $@convention(thin) () -> () {
    bb0:
      %0 = global_addr @token : $*Builtin.Word
      %1 = address_to_pointer %0 to $Builtin.RawPointer
      %2 = function_ref @lib_once : $@convention(c) () -> ()
      %3 = builtin "once"(%1, %2) : $()
      %4 = global_addr @table : $*@callee_guaranteed () -> ()
      %5 = load [copy] %4
      %6 = apply %5() : $@callee_guaranteed () -> ()
      destroy_value %5
      return %6
    }
    """
    stSameOnDemand(t, library, globals, ["user", "lib_in_table", "lib_once"], without: ["lib_no_table"], "static initialisers")

    // Vtables, deinits, witness tables: only of what there is an object or a value of.
    let classes = stOnDemandStart + """
    class Used { init() }
    class Unused { init() }
    protocol Speaks { func speak() }
    struct Dog : Speaks { func speak() }
    struct Cat : Speaks { func speak() }
    sil [ossa] @lib_used_method : $@convention(method) (@guaranteed Used) -> () {
    bb0(%0 : @guaranteed $Used):
      %1 = tuple ()
      return %1
    }
    sil [ossa] @lib_used_deinit : $@convention(method) (@owned Used) -> () {
    bb0(%0 : @owned $Used):
      dealloc_ref %0
      %1 = tuple ()
      return %1
    }
    sil [ossa] @lib_unused_method : $@convention(method) (@guaranteed Unused) -> () {
    bb0(%0 : @guaranteed $Unused):
      %1 = tuple ()
      return %1
    }
    sil [ossa] @lib_dog : $@convention(witness_method: Speaks) (@in_guaranteed Dog) -> () {
    bb0(%0 : $*Dog):
      %1 = tuple ()
      return %1
    }
    sil [ossa] @lib_cat : $@convention(witness_method: Speaks) (@in_guaranteed Cat) -> () {
    bb0(%0 : $*Cat):
      %1 = tuple ()
      return %1
    }
    sil [ossa] @user : $@convention(thin) (Dog) -> (@owned Used, @out any Speaks) {
    bb0(%0 : $*any Speaks, %1 : $Dog):
      %2 = init_existential_addr %0, $Dog
      store %1 to [trivial] %2
      %4 = alloc_ref $Used
      return %4
    }
    sil_vtable Used {
      #Used.init!allocator: (Used.Type) -> () -> Used : @lib_used_method
      #Used.deinit!deallocator: @lib_used_deinit
    }
    sil_vtable Unused {
      #Unused.init!allocator: (Unused.Type) -> () -> Unused : @lib_unused_method
    }
    sil_witness_table hidden Dog: Speaks module Main {
      method #Speaks.speak: <Self where Self : Speaks> (Self) -> () -> () : @lib_dog
    }
    sil_witness_table hidden Cat: Speaks module Main {
      method #Speaks.speak: <Self where Self : Speaks> (Self) -> () -> () : @lib_cat
    }
    """
    stSameOnDemand(t, library, classes, ["user", "lib_used_method", "lib_used_deinit", "lib_dog"], without: ["lib_unused_method", "lib_cat"], "tables")

    // A generic function of the program, whose callees in the library are only declared afterwards.
    // The second question to the array goes, which is no lost call (stMandatory looks for them).
    let twice = stOnDemandStart + """
    sil [_semantics "array.get_count"] @lib_count : $@convention(method) <T> (@guaranteed Array<T>) -> Int
    sil [ossa] @user : $@convention(thin) <T> (@guaranteed Array<T>) -> (Int, Int) {
    bb0(%0 : @guaranteed $Array<T>):
      %1 = function_ref @lib_count : $@convention(method) <T> (@guaranteed Array<T>) -> Int
      %2 = apply %1<T>(%0) : $@convention(method) <τ_0_0> (@guaranteed Array<τ_0_0>) -> Int
      %3 = apply %1<T>(%0) : $@convention(method) <τ_0_0> (@guaranteed Array<τ_0_0>) -> Int
      %4 = tuple (%2, %3)
      return %4
    }
    """
    stMandatory(t, library, twice, ["high-level-common-subexpression-elimination"]) { l in
        t.equal(stShape(stBodies(l, ["user"]), "user"), "| function_ref apply tuple return", "the array is asked once")
    }

    // A transparent function destroys an object whose deinit calls the function. Its own passes may
    // not look at the deinit: what they find there depends on which of the two is wanted first.
    func circle(_ first: String, _ second: String) -> String {
        stOnDemandStart + """
        class Node { init() }
        sil [transparent] [ossa] @lib_drop : $@convention(thin) (Int) -> Int {
        bb0(%0 : $Int):
          %1 = alloc_ref $Node
          destroy_value %1
          %3 = alloc_stack $Int
          store %0 to [trivial] %3
          %5 = load [trivial] %3
          dealloc_stack %3
          return %5
        }
        sil [ossa] @lib_node_deinit : $@convention(method) (@owned Node) -> () {
        bb0(%0 : @owned $Node):
          %1 = integer_literal $Builtin.Int64, 1
          %2 = struct $Int (%1)
          %3 = function_ref @lib_drop : $@convention(thin) (Int) -> Int
          %4 = apply %3(%2) : $@convention(thin) (Int) -> Int
          dealloc_ref %0
          %6 = tuple ()
          return %6
        }
        sil [ossa] @\(first) : $@convention(thin) (Int) -> Int {
        bb0(%0 : $Int):
          %1 = function_ref @lib_drop : $@convention(thin) (Int) -> Int
          %2 = apply %1(%0) : $@convention(thin) (Int) -> Int
          return %2
        }
        sil [ossa] @\(second) : $@convention(thin) () -> @owned Node {
        bb0:
          %0 = alloc_ref $Node
          return %0
        }
        sil_vtable Node {
          #Node.deinit!deallocator: @lib_node_deinit
        }
        """
    }
    stSameOnDemand(t, library, circle("user", "user_node"), ["user", "user_node"], without: [], "a deinit in a circle")
    let deinitLast = stOnDemand(t, library, circle("user", "user_node"), onDemand: true)
    let deinitFirst = stOnDemand(t, library, circle("user", "user_node"), onDemand: true, linked: ["lib_node_deinit"])
    for n in ["user", "user_node", "lib_node_deinit"] { t.equal(deinitFirst.bodies[n], deinitLast.bodies[n], "the same @\(n) if the deinit is wanted first") }

    // Errors: all of the program's, also in what nobody calls; a library function's only if it is needed.
    func overflow(_ name: String) -> String {
        """
        sil [ossa] @\(name) : $@convention(thin) () -> Builtin.Int8 {
        bb0:
          %0 = integer_literal $Builtin.Int8, 127
          %1 = integer_literal $Builtin.Int8, 1
          %2 = integer_literal $Builtin.Int1, -1
          %3 = builtin "sadd_with_overflow_Int8"(%0, %1, %2) : $(Builtin.Int8, Builtin.Int1)
          (%4, %5) = destructure_tuple %3
          cond_fail %5, "arithmetic overflow"
          return %4
        }

        """
    }
    let wrong = stOnDemandStart + overflow("lib_wrong") + overflow("user_uncalled") + overflow("user_other")
    let all = stOnDemand(t, library, wrong, onDemand: false), some = stOnDemand(t, library, wrong, onDemand: true)
    t.equal(all.diagnostics.count, 3, "an error in each function")
    t.equal(some.diagnostics.count, 2, "errors in functions that nobody calls")
    t.equal(some.diagnostics, all.diagnostics.filter { some.diagnostics.contains($0) }, "the same errors in the same order")
    let needed = stOnDemand(t, library, wrong, onDemand: true, linked: ["lib_wrong"])
    t.equal(needed.diagnostics.count, 3, "and in a library function that is needed, once")
}
