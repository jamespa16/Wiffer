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
