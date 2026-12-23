// classes that conform, and what a protocol needs of them
@_semantics("arc.immortal")
public final class Bl { public var n = 0; public init() {} }
public class Node { public var n = 0; var k: [Int] = []; public init() {} }
public class Sub: Node { public var z: [Int] = [] }
public struct Arr: RandomAccessCollection {
  fileprivate let b: Bl
  public var startIndex: Int { 0 }
  public var endIndex: Int { b.n }
  public subscript(_ i: Int) -> Bl { b }
}
public class PL: RandomAccessCollection {
  public var startIndex: Int { 0 }
  public var endIndex: Int { 3 }
  public subscript(_ i: Int) -> Int { i }
}
public final class It: IteratorProtocol { public func next() -> Int? { nil } }
public class It2: IteratorProtocol, Sequence { public func next() -> Int? { nil } }
public protocol Mu { mutating func go(_ p: inout Int) -> Int; var v: Int { get set } }
public final class Mm: Mu { public func go(_ p: inout Int) -> Int { p }; public var v: Int = 1 }
