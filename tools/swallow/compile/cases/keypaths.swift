// Key paths are constant objects: nothing allocates them, but their classes need method tables.
struct Token { var n: Int }
struct Block { var left: Token?; let right: Token; var name: String { "b" } }
func name(_ k: AnyKeyPath) -> String? {
  switch k { case \Block.left: return "left"; case \Block.right: return "right"; case \Block.name: return "name"; default: return nil } }
print(name(\Block.right) ?? "none")
class Tree { var kids = 3; var label = "t" }
func read<R, V>(_ r: R, _ k: KeyPath<R, V>) -> V { r[keyPath: k] }
let paths: [AnyKeyPath] = [\Block.left, \Block.right, \Block.name, \Tree.kids]
print("\(read(Tree(), \.kids)) \(read(Block(left: nil, right: Token(n: 4)), \.right.n)) \(paths.compactMap { name($0) }.count)")
