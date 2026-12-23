// Attributes of functions, preconditions, sizes of types.
@inlinable @inline(__always) public func p<T: FixedWidthInteger>(_ x: T, _ n: T = 2) -> T { x &* n }
@_cdecl("c_name") public func q(_ x: Int32) -> Int32 { x }
@_silgen_name("ext_fn") func ext(_ x: Int) -> Int
@discardableResult func r(_ x: Int) -> Int { x }
public struct S: Sendable { @usableFromInline var a: Int; public init() { a = 0 }; public static let shared = S(); @inline(never) func f() -> Int { a } }
func a() -> Int { r(1); _ = q(2); return ext(p(3)) + S.shared.f() + #line + Int(#column) + #function.count }
func b(_ x: Int) { precondition(x > 0, "no"); assert(x > 1); if x == 9 { fatalError("nine") }; let _ = x }
func c(_ x: Int) -> Never { while true { r(x) } }
func d<T>(_ t: T.Type) -> Int { MemoryLayout<T>.size + MemoryLayout<T>.stride + MemoryLayout.size(ofValue: 1) }
#if hasFeature(Embedded)
func e() -> Int { d(Int.self) }
#endif
typealias F = (Int) -> Int
func g(_ f: F?) -> F { f ?? { $0 } }
