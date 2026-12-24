// Key paths: which of them can be constant objects in Embedded Swift (KeyPathInst.staticInstanceClassType).

/// The declarations and accessors that the key paths here use.
private let world = """
import Builtin
import Swift
struct Part { var n: Int; let k: Int }
class Node { var part: Part; let fixed: Part; var x: Int { get set } }
struct Tree { let node: Node; var parts: (Int, Part); var maybe: Optional<Part> }
protocol Named { var name: Int { get } }
struct Pair<T> { var a: T }
sil @get_part : $@convention(keypath_accessor_getter) (@in_guaranteed Part) -> @out Int
sil @set_part : $@convention(keypath_accessor_setter) (@in_guaranteed Int, @inout Part) -> ()
sil @set_part_quietly : $@convention(keypath_accessor_setter) (@in_guaranteed Int, @in_guaranteed Part) -> ()
sil @id_part : $@convention(method) (Part) -> Int
sil @get_node : $@convention(keypath_accessor_getter) (@in_guaranteed Node) -> @out Int
sil @set_node : $@convention(keypath_accessor_setter) (@in_guaranteed Int, @in_guaranteed Node) -> ()
sil @get_named : $@convention(keypath_accessor_getter) (@in_guaranteed any Named) -> @out Int
sil @get_pair : $@convention(keypath_accessor_getter) <T> (@in_guaranteed Pair<T>) -> @out Int
sil @id_pair : $@convention(method) <T> (@in_guaranteed Pair<T>) -> Int

"""

func stTestKeyPaths(_ t: Tests, _ library: StxTypeTable) {
    t.section("constant key paths")
    let getter = "getter @get_part : $@convention(keypath_accessor_getter) (@in_guaranteed Part) -> @out Int", id = "id @id_part : $@convention(method) (Part) -> Int"
    let node = "id #Node.x!getter : (Node) -> () -> Int, getter @get_node : $@convention(keypath_accessor_getter) (@in_guaranteed Node) -> @out Int"
    // Type, pattern, class of the constant; nil: there can't be one.
    let cases: [(type: String, pattern: String, name: String?)] = [
        ("KeyPath<Int, Int>", "(root $Int)", "WritableKeyPath"),
        ("WritableKeyPath<Part, Int>", "(root $Part; stored_property #Part.n : $Int)", "WritableKeyPath"),
        ("KeyPath<Part, Int>", "(root $Part; stored_property #Part.k : $Int)", "KeyPath"),
        ("ReferenceWritableKeyPath<Node, Part>", "(root $Node; stored_property #Node.part : $Part)", "ReferenceWritableKeyPath"),
        ("KeyPath<Node, Part>", "(root $Node; stored_property #Node.fixed : $Part)", "KeyPath"),
        // What a class has can be written to, however one gets there.
        ("KeyPath<Tree, Part>", "(root $Tree; stored_property #Tree.node : $Node; stored_property #Node.part : $Part)", "ReferenceWritableKeyPath"),
        ("KeyPath<Node, Int>", "(root $Node; stored_property #Node.fixed : $Part; stored_property #Part.n : $Int)", "KeyPath"),
        ("WritableKeyPath<Tree, Int>", "(root $Tree; stored_property #Tree.parts : $(Int, Part); tuple_element #1 : $Part; stored_property #Part.n : $Int)", "WritableKeyPath"),
        ("KeyPath<Tree, Optional<Int>>", "(root $Tree; stored_property #Tree.maybe : $Optional<Part>; optional_chain : $Part; stored_property #Part.n : $Int; optional_wrap : $Optional<Int>)", "KeyPath"),
        ("WritableKeyPath<Tree, Int>", "(root $Tree; stored_property #Tree.maybe : $Optional<Part>; optional_force : $Part; stored_property #Part.n : $Int)", "WritableKeyPath"),
        ("KeyPath<Part, Int>", "(root $Part; gettable_property $Int, \(id), \(getter))", "KeyPath"),
        ("WritableKeyPath<Part, Int>", "(root $Part; settable_property $Int, \(id), \(getter), setter @set_part : $@convention(keypath_accessor_setter) (@in_guaranteed Int, @inout Part) -> ())", "WritableKeyPath"),
        ("KeyPath<Part, Int>", "(root $Part; settable_property $Int, \(id), \(getter), setter @set_part_quietly : $@convention(keypath_accessor_setter) (@in_guaranteed Int, @in_guaranteed Part) -> ())", "ReferenceWritableKeyPath"),
        ("KeyPath<Node, Int>", "(root $Node; settable_property $Int, \(node), setter @set_node : $@convention(keypath_accessor_setter) (@in_guaranteed Int, @in_guaranteed Node) -> ())", "ReferenceWritableKeyPath"),
        // A requirement is found in a witness table; swiftc refuses this one, too.
        ("KeyPath<any Named, Int>", "(root $any Named; gettable_property $Int, id #Named.name!getter : <Self where Self : Named> (Self) -> () -> Int, getter @get_named : $@convention(keypath_accessor_getter) (@in_guaranteed any Named) -> @out Int)", nil),
        ("KeyPath<Pair<Int>, Int>", "<τ_0_0> (root $Pair<τ_0_0>; gettable_property $Int, id @id_pair : $@convention(method) <τ_0_0> (@in_guaranteed Pair<τ_0_0>) -> Int, getter @get_pair : $@convention(keypath_accessor_getter) <τ_0_0> (@in_guaranteed Pair<τ_0_0>) -> @out Int) <Int>", nil),
        ("KeyPath<Pair<Int>, Int>", "<τ_0_0> (root $Pair<τ_0_0>; stored_property #Pair.a : $τ_0_0) <Int>", "WritableKeyPath"),
    ]
    var sil = world
    for (i, c) in cases.enumerated() {
        sil += """
        sil [ossa] @f\(i) : $@convention(thin) () -> @owned \(c.type) {
        bb0:
          %0 = keypath $\(c.type), \(c.pattern)
          return %0 : $\(c.type)
        }

        """
    }
    func find(_ l: SldLoader, _ i: Int) -> KeyPathInst? {
        guard let f = l.module.function(named: "f\(i)") else { return nil }
        for x in f.instructions { if let k = x as? KeyPathInst { return k } }
        return nil
    }
    stMandatory(t, library, sil, []) { l in
        for (i, c) in cases.enumerated() {
            guard let k = find(l, i) else { t.check(false, c.pattern, "no key path"); continue }
            let type = k.staticInstanceClassType
            t.check(type?.nominal?.name.string == c.name, c.pattern, type?.description ?? "none")
            if let type { t.check(type.bridged.ast.node.children.map { $0.type } == k.type.bridged.ast.node.children.map { $0.type }, c.pattern, "root and value") }
        }
    }

    // Exactly the two without a constant are errors.
    var said: [String] = []
    stMandatory(t, library, sil, ["embedded-swift-diagnostics"], { $0.isEmbedded = true }, prepare: { l in
        l.module.ast.diagnosticHandler = { said.append($0.message) }
    }) { _ in }
    t.equal(said.filter { $0 == "cannot use key path in embedded Swift" }.count, cases.filter { $0.name == nil }.count, "errors for key paths")
}

/// Reads and writes through key paths that are written down where they are used. What comes out
/// is what sil-opt makes of the same text.
func stTestKeyPathAccess(_ t: Tests, _ library: StxTypeTable) {
    t.section("accesses through key paths")
    enum Kind { case writable, reference, readOnly }
    let world = """
    import Builtin
    import Swift
    struct Part { @_hasStorage var n: Int; @_hasStorage var s: Optional<Part2>; @_hasStorage var o: Holder }
    struct Part2 { @_hasStorage var n: Int; @_hasStorage var o: Holder }
    class Holder { @_hasStorage var n: Int; @_hasStorage var next: Optional<Holder>; @_hasStorage var part: Part }
    class Leaf : Holder { @_hasStorage var more: Part }
    struct Tree { @_hasStorage var leaf: Leaf; @_hasStorage var both: (Int, Part); @_hasStorage var maybe: Optional<Part> }
    struct Pair<T> { @_hasStorage var a: T; @_hasStorage var b: T }
    sil @swift_getAtKeyPath : $@convention(thin) <Root, Value> (@in_guaranteed Root, @guaranteed KeyPath<Root, Value>) -> @out Value
    sil @swift_setAtWritableKeyPath : $@convention(thin) <Root, Value> (@inout Root, @guaranteed WritableKeyPath<Root, Value>, @in Value) -> ()
    sil @swift_setAtReferenceWritableKeyPath : $@convention(thin) <Root, Value> (@in_guaranteed Root, @guaranteed ReferenceWritableKeyPath<Root, Value>, @in Value) -> ()
    sil @g_part : $@convention(keypath_accessor_getter) (@in_guaranteed Part) -> @out Part2
    sil @s_part : $@convention(keypath_accessor_setter) (@in_guaranteed Part2, @inout Part) -> ()
    sil @i_part : $@convention(method) (@guaranteed Part) -> @owned Part2
    sil @g_holder : $@convention(keypath_accessor_getter) (@in_guaranteed Holder) -> @out Part
    sil @s_holder : $@convention(keypath_accessor_setter) (@in_guaranteed Part, @in_guaranteed Holder) -> ()
    sil @i_holder : $@convention(method) (@guaranteed Holder) -> @owned Part
    sil @g_pair : $@convention(keypath_accessor_getter) <T> (@in_guaranteed Pair<T>) -> @out T
    sil @i_pair : $@convention(method) <T> (@in_guaranteed Pair<T>) -> @out T
    sil @g_sub : $@convention(keypath_accessor_getter) (@in_guaranteed Part, @in_guaranteed Int) -> @out Int
    sil @i_sub : $@convention(method) (Int, @guaranteed Part) -> Int
    sil @e_sub : $@convention(keypath_accessor_equals) (@in_guaranteed Int, @in_guaranteed Int) -> Bool
    sil @h_sub : $@convention(keypath_accessor_hash) (@in_guaranteed Int) -> Int

    """
    let partGetter = "id @i_part : $@convention(method) (@guaranteed Part) -> @owned Part2, getter @g_part : $@convention(keypath_accessor_getter) (@in_guaranteed Part) -> @out Part2"
    let partSetter = partGetter + ", setter @s_part : $@convention(keypath_accessor_setter) (@in_guaranteed Part2, @inout Part) -> ()"
    let holderGetter = "id @i_holder : $@convention(method) (@guaranteed Holder) -> @owned Part, getter @g_holder : $@convention(keypath_accessor_getter) (@in_guaranteed Holder) -> @out Part"
    let holderSetter = holderGetter + ", setter @s_holder : $@convention(keypath_accessor_setter) (@in_guaranteed Part, @in_guaranteed Holder) -> ()"
    // Name, class, root, value, components, then the instructions for `get` and `set`.
    let cases: [(name: String, kind: Kind, root: String, value: String, path: String, get: String, set: String?)] = [
        ("self", .writable, "Part", "Part", "",
         "copy_addr",
         "destroy_addr copy_addr"),
        ("field", .writable, "Part", "Holder", "stored_property #Part.o : $Holder",
         "struct_element_addr copy_addr",
         "struct_element_addr destroy_addr copy_addr"),
        ("inclass", .reference, "Holder", "Int", "stored_property #Holder.part : $Part; stored_property #Part.n : $Int",
         "load_borrow ref_element_addr begin_access struct_element_addr copy_addr end_access end_borrow",
         "load_borrow ref_element_addr begin_access struct_element_addr destroy_addr copy_addr end_access end_borrow"),
        ("super", .reference, "Leaf", "Holder", "stored_property #Holder.part : $Part; stored_property #Part.o : $Holder",
         "load_borrow upcast ref_element_addr begin_access struct_element_addr copy_addr end_access end_borrow",
         "load_borrow upcast ref_element_addr begin_access struct_element_addr destroy_addr copy_addr end_access end_borrow"),
        ("sub", .reference, "Leaf", "Int", "stored_property #Leaf.more : $Part; stored_property #Part.n : $Int",
         "load_borrow ref_element_addr begin_access struct_element_addr copy_addr end_access end_borrow",
         "load_borrow ref_element_addr begin_access struct_element_addr destroy_addr copy_addr end_access end_borrow"),
        ("classes", .reference, "Tree", "Int", "stored_property #Tree.leaf : $Leaf; stored_property #Leaf.more : $Part; stored_property #Part.o : $Holder; stored_property #Holder.part : $Part; stored_property #Part.o : $Holder; stored_property #Holder.n : $Int",
         "struct_element_addr load_borrow ref_element_addr begin_access struct_element_addr load_borrow end_access ref_element_addr begin_access struct_element_addr load_borrow end_access ref_element_addr begin_access copy_addr end_access end_borrow end_borrow end_borrow",
         "struct_element_addr load_borrow ref_element_addr begin_access struct_element_addr load_borrow end_access ref_element_addr begin_access struct_element_addr load_borrow end_access ref_element_addr begin_access destroy_addr copy_addr end_access end_borrow end_borrow end_borrow"),
        ("tuple", .writable, "Tree", "Holder", "stored_property #Tree.both : $(Int, Part); tuple_element #1 : $Part; stored_property #Part.o : $Holder",
         "struct_element_addr tuple_element_addr struct_element_addr copy_addr",
         "struct_element_addr tuple_element_addr struct_element_addr destroy_addr copy_addr"),
        ("getter", .readOnly, "Part", "Part2", "gettable_property $Part2, \(partGetter)",
         "alloc_stack function_ref apply copy_addr destroy_addr dealloc_stack",
         nil),
        ("getters", .readOnly, "Leaf", "Int", "stored_property #Leaf.more : $Part; gettable_property $Part2, \(partGetter); stored_property #Part2.o : $Holder; stored_property #Holder.n : $Int",
         "load_borrow ref_element_addr begin_access alloc_stack function_ref apply end_access struct_element_addr load_borrow ref_element_addr begin_access copy_addr end_access end_borrow destroy_addr dealloc_stack end_borrow",
         nil),
        ("setter", .writable, "Part", "Part2", "settable_property $Part2, \(partSetter)",
         "alloc_stack function_ref apply copy_addr destroy_addr dealloc_stack",
         "alloc_stack copy_addr function_ref apply destroy_addr dealloc_stack"),
        ("through", .writable, "Part", "Holder", "settable_property $Part2, \(partSetter); stored_property #Part2.o : $Holder",
         "alloc_stack function_ref apply struct_element_addr copy_addr destroy_addr dealloc_stack",
         "alloc_stack function_ref apply struct_element_addr destroy_addr copy_addr function_ref apply destroy_addr dealloc_stack"),
        ("quiet", .reference, "Holder", "Int", "settable_property $Part, \(holderSetter); settable_property $Part2, \(partSetter); stored_property #Part2.n : $Int",
         "alloc_stack function_ref apply alloc_stack function_ref apply struct_element_addr copy_addr destroy_addr dealloc_stack destroy_addr dealloc_stack",
         "alloc_stack function_ref apply alloc_stack function_ref apply struct_element_addr destroy_addr copy_addr function_ref apply destroy_addr dealloc_stack function_ref apply destroy_addr dealloc_stack"),
        ("classsetter", .reference, "Leaf", "Part2", "stored_property #Leaf.more : $Part; settable_property $Part2, \(partSetter)",
         "load_borrow ref_element_addr begin_access alloc_stack function_ref apply end_access copy_addr destroy_addr dealloc_stack end_borrow",
         "load_borrow ref_element_addr begin_access alloc_stack copy_addr function_ref apply destroy_addr dealloc_stack end_access end_borrow"),
        ("force", .writable, "Tree", "Part", "stored_property #Tree.maybe : $Optional<Part>; optional_force : $Part",
         "struct_element_addr integer_literal integer_literal select_enum_addr cond_fail alloc_stack copy_addr unchecked_inplace_enum_data_addr copy_addr destroy_addr dealloc_stack",
         "struct_element_addr destroy_addr init_enum_data_addr copy_addr inject_enum_addr"),
        ("forcefield", .writable, "Tree", "Holder", "stored_property #Tree.maybe : $Optional<Part>; optional_force : $Part; stored_property #Part.o : $Holder",
         "struct_element_addr integer_literal integer_literal select_enum_addr cond_fail alloc_stack copy_addr unchecked_inplace_enum_data_addr struct_element_addr copy_addr destroy_addr dealloc_stack",
         "struct_element_addr integer_literal integer_literal select_enum_addr cond_fail alloc_stack unchecked_inplace_enum_data_addr copy_addr struct_element_addr destroy_addr copy_addr init_enum_data_addr copy_addr dealloc_stack inject_enum_addr"),
        ("chain", .readOnly, "Tree", "Optional<Holder>", "stored_property #Tree.maybe : $Optional<Part>; optional_chain : $Part; stored_property #Part.o : $Holder; optional_wrap : $Optional<Holder>",
         "alloc_stack struct_element_addr switch_enum_addr | alloc_stack copy_addr unchecked_inplace_enum_data_addr struct_element_addr alloc_stack init_enum_data_addr copy_addr inject_enum_addr copy_addr destroy_addr dealloc_stack destroy_addr dealloc_stack br | inject_enum_addr br | copy_addr destroy_addr dealloc_stack",
         nil),
        ("chains", .readOnly, "Holder", "Optional<Int>", "stored_property #Holder.next : $Optional<Holder>; optional_chain : $Holder; stored_property #Holder.next : $Optional<Holder>; optional_chain : $Holder; stored_property #Holder.part : $Part; stored_property #Part.s : $Optional<Part2>; optional_chain : $Part2; stored_property #Part2.n : $Int; optional_wrap : $Optional<Int>",
         "alloc_stack load_borrow ref_element_addr begin_access switch_enum_addr | alloc_stack copy_addr unchecked_inplace_enum_data_addr load_borrow end_access ref_element_addr begin_access switch_enum_addr | alloc_stack copy_addr unchecked_inplace_enum_data_addr load_borrow end_access ref_element_addr begin_access struct_element_addr switch_enum_addr | alloc_stack copy_addr unchecked_inplace_enum_data_addr struct_element_addr alloc_stack init_enum_data_addr copy_addr inject_enum_addr copy_addr destroy_addr dealloc_stack destroy_addr dealloc_stack br | inject_enum_addr br | end_access end_borrow destroy_addr dealloc_stack br | end_access inject_enum_addr br | end_borrow destroy_addr dealloc_stack br | end_access inject_enum_addr br | end_borrow copy_addr destroy_addr dealloc_stack",
         nil),
    ]
    let gets = "$@convention(thin) <τ_0_0, τ_0_1> (@in_guaranteed τ_0_0, @guaranteed KeyPath<τ_0_0, τ_0_1>) -> @out τ_0_1"
    var sil = world, expected: [(name: String, shape: String)] = []
    for c in cases {
        let kind = c.kind == .writable ? "WritableKeyPath" : c.kind == .reference ? "ReferenceWritableKeyPath" : "KeyPath"
        let type = "\(kind)<\(c.root), \(c.value)>", path = "(root $\(c.root)\(c.path.isEmpty ? "" : "; ")\(c.path))"
        sil += """
        sil [ossa] @get_\(c.name) : $@convention(thin) (@in_guaranteed \(c.root)) -> @out \(c.value) {
        bb0(%0 : $*\(c.value), %1 : $*\(c.root)):
          %2 = function_ref @swift_getAtKeyPath : \(gets)
          %3 = keypath $\(type), \(path)
        \(c.kind == .readOnly ? "" : "  %4 = upcast %3 : $\(type) to $KeyPath<\(c.root), \(c.value)>")
          %5 = apply %2<\(c.root), \(c.value)>(%0, %1, \(c.kind == .readOnly ? "%3" : "%4")) : \(gets)
          destroy_value \(c.kind == .readOnly ? "%3" : "%4") : $KeyPath<\(c.root), \(c.value)>
          %7 = tuple ()
          return %7 : $()
        }

        """
        expected.append(("get_" + c.name, c.get))
        guard let set = c.set else { continue }
        let root = c.kind == .writable ? "@inout" : "@in_guaranteed", function = c.kind == .writable ? "swift_setAtWritableKeyPath" : "swift_setAtReferenceWritableKeyPath"
        let sets = "$@convention(thin) <τ_0_0, τ_0_1> (\(root) τ_0_0, @guaranteed \(kind)<τ_0_0, τ_0_1>, @in τ_0_1) -> ()"
        sil += """
        sil [ossa] @set_\(c.name) : $@convention(thin) (\(root) \(c.root), @in \(c.value)) -> () {
        bb0(%0 : $*\(c.root), %1 : $*\(c.value)):
          %2 = function_ref @\(function) : \(sets)
          %3 = keypath $\(type), \(path)
          %4 = apply %2<\(c.root), \(c.value)>(%0, %3, %1) : \(sets)
          destroy_value %3 : $\(type)
          %6 = tuple ()
          return %6 : $()
        }

        """
        expected.append(("set_" + c.name, set))
    }
    // Generic accessors, and a captured value, which upstream leaves to the runtime, too.
    let subscriptGetter = "getter @g_sub : $@convention(keypath_accessor_getter) (@in_guaranteed Part, @in_guaranteed Int) -> @out Int"
    for (name, root, value, path) in [
        ("pair", "Pair<Holder>", "Holder", "<τ_0_0> (root $Pair<τ_0_0>; gettable_property $τ_0_0, id @i_pair : $@convention(method) <τ_0_0> (@in_guaranteed Pair<τ_0_0>) -> @out τ_0_0, getter @g_pair : $@convention(keypath_accessor_getter) <τ_0_0> (@in_guaranteed Pair<τ_0_0>) -> @out τ_0_0) <Holder>"),
        ("subscript", "Part", "Int", "(root $Part; gettable_property $Int, id @i_sub : $@convention(method) (Int, @guaranteed Part) -> Int, \(subscriptGetter), indices [%$0 : $Int : $Int], indices_equals @e_sub : $@convention(keypath_accessor_equals) (@in_guaranteed Int, @in_guaranteed Int) -> Bool, indices_hash @h_sub : $@convention(keypath_accessor_hash) (@in_guaranteed Int) -> Int) (%i)"),
    ] {
        sil += """
        sil [ossa] @get_\(name) : $@convention(thin) (@in_guaranteed \(root), Int) -> @out \(value) {
        bb0(%0 : $*\(value), %1 : $*\(root), %i : $Int):
          %2 = function_ref @swift_getAtKeyPath : \(gets)
          %3 = keypath $KeyPath<\(root), \(value)>, \(path)
          %4 = apply %2<\(root), \(value)>(%0, %1, %3) : \(gets)
          destroy_value %3 : $KeyPath<\(root), \(value)>
          %6 = tuple ()
          return %6 : $()
        }

        """
    }
    expected.append(("get_pair", "alloc_stack function_ref apply copy_addr destroy_addr dealloc_stack"))
    expected.append(("get_subscript", "function_ref keypath apply destroy_value"))
    for (name, value, path) in [("offset", "Holder", "stored_property #Tree.both : $(Int, Part); tuple_element #1 : $Part; stored_property #Part.o : $Holder"),
                                ("nooffset", "Part", "stored_property #Tree.leaf : $Leaf; stored_property #Leaf.more : $Part")] {
        sil += """
        sil [ossa] @\(name) : $@convention(thin) () -> Optional<Int> {
        bb0:
          %0 = keypath $KeyPath<Tree, \(value)>, (root $Tree; \(path))
          %1 = upcast %0 : $KeyPath<Tree, \(value)> to $AnyKeyPath
          %2 = class_method %1 : $AnyKeyPath, #AnyKeyPath._storedInlineOffset!getter : (AnyKeyPath) -> () -> Int?, $@convention(method) (@guaranteed AnyKeyPath) -> Optional<Int>
          %3 = apply %2(%1) : $@convention(method) (@guaranteed AnyKeyPath) -> Optional<Int>
          destroy_value %1 : $AnyKeyPath
          %5 = tuple ()
          return %3 : $Optional<Int>
        }

        """
    }
    expected.append(("offset", "base_addr_for_offset struct_element_addr tuple_element_addr struct_element_addr address_to_pointer unchecked_trivial_bit_cast struct enum"))
    expected.append(("nooffset", "enum"))
    for checks in [true, false] {
        stMandatory(t, library, sil, ["onone-simplification"], { $0.enforcesDynamicExclusivity = checks }) { l in
            let b = stBodies(l, Set(expected.map { $0.name }))
            for (name, shape) in expected {
                var words = shape.split(separator: " ").map { String($0) }
                if !checks { words.removeAll { $0 == "begin_access" || $0 == "end_access" } }
                t.equal(stShape(b, name), (["|"] + words + (name.hasSuffix("offset") ? [] : ["tuple"]) + ["return"]).joined(separator: " "), name)
            }
        }
    }

    // Two calls at one place, and one copy for both: the other call is lost.
    stMandatory(t, library, sil, []) { l in
        for name in ["get_getter", "set_setter", "get_classes"] {
            guard let f = l.module.function(named: name) else { t.check(false, name); continue }
            let m = SoptPassManager(l.module, SoptOptions())
            m.invalidateAll()
            m.watchesCalls = true
            func calls(_ f: Function) -> [ApplyInst] { f.instructions.compactMap { $0 as? ApplyInst } }
            m.runPass(FunctionPass(name: "repeats") { f, c in
                let a = calls(f)[0]
                _ = Builder(before: a, c).createApply(function: a.callee, a.substitutionMap, arguments: Array(a.arguments))
            }, on: f)
            m.runPass(FunctionPass(name: "forgets") { f, c in
                let both = calls(f)
                t.check(c.tryOptimizeKeypath(apply: both[0]), name, "replaced")
                for a in both { c.erase(instruction: a) }
            }, on: f)
            t.equal(m.lostCalls.count, 1, name + ": one call has nothing in its place")
            m.watchesCalls = false
        }
    }
}
