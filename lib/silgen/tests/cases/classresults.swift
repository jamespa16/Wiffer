// Closures that return a class where a class above it, `AnyObject` or a protocol for classes is wanted.
protocol Marked: AnyObject { var mark: Int { get } }
class Up { }
class Sig: Up, Marked { var mark: Int { 1 } }
final class Node { var parent: Node?; var sig: Sig?; init() {} }
func signature(of n: Node) -> Sig? { n.sig }
func sure(_ n: Node) -> Sig { n.sig! }
func same(_ a: Node, _ b: Node) -> Bool { a.parent.flatMap { signature(of: $0) } === b.parent.flatMap { signature(of: $0) } }
func up(_ a: Node) -> Up? { a.parent.flatMap { signature(of: $0) } }
func upSure(_ a: Node) -> Up? { a.parent.map { sure($0) } }
func any(_ a: Node) -> AnyObject? { a.parent.map { sure($0) } }
func marked(_ a: Node) -> (any Marked)? { a.parent.flatMap { signature(of: $0) } }
func markedSure(_ a: Node) -> (any Marked)? { a.parent.map { sure($0) } }
func both(_ a: Node) -> (any Marked & Up)? { a.parent.flatMap { signature(of: $0) } }
func list(_ a: [Node]) -> [AnyObject] { a.map { sure($0) } }
func compact(_ a: [Node]) -> [any Marked] { a.compactMap { signature(of: $0) } }
func take(_ f: (Node) -> AnyObject?) -> Bool { f(Node()) == nil }
func direct() -> Bool { take(signature(of:)) && take(sure) && take { signature(of: $0) } }
func hold(_ f: @escaping (Node) -> Sig?) -> (Node) -> AnyObject? { f }
func holdMarked(_ f: @escaping (Node) -> Sig) -> (Node) -> any Marked { f }
func given(_ f: @escaping (AnyObject?) -> Int) -> (Sig?) -> Int { f }
func givenMarked(_ f: @escaping (any Marked) -> Int) -> (Sig) -> Int { f }
func pair(_ f: @escaping (Node) -> (Sig, Int)) -> (Node) -> (AnyObject, Int) { f }
func holdUp(_ f: @escaping (Node) -> Sig?) -> (Node) -> Up? { f }
func holdSure(_ f: @escaping (Node) -> Sig) -> (Node) -> Up { f }
func givenUp(_ f: @escaping (Up) -> Int) -> (Sig) -> Int { f }
func holdGeneric<T: Sig>(_ f: @escaping (Node) -> T) -> (Node) -> AnyObject { f }
