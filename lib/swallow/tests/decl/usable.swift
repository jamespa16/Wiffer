func hid() -> Int { 1 }
@inlinable func b1() -> Int { hid() }  // ! hid() is internal and cannot be referenced from an '@inlinable' function
@inlinable public func b2() -> Int { hid() }  // ! hid() is internal and cannot be referenced from an '@inlinable' function
@inlinable internal func b3() -> Int { hid() }  // ! hid() is internal and cannot be referenced from an '@inlinable' function
@inlinable private func b4() -> Int { hid() }  // ! '@inlinable' attribute can only be applied to internal or public declarations, but 'b4()' is private | hid() is internal and cannot be referenced from an '@inlinable' function
struct S { @inlinable func b5() -> Int { hid() } }
public struct S2 { @inlinable func b6() -> Int { hid() }; @usableFromInline func b7() -> Int { hid() }; @inlinable @inline(__always) func b8() -> Int { hid() } }  // ! hid() is internal and cannot be referenced from an '@inlinable' function | hid() is internal and cannot be referenced from an '@inlinable' function
@_transparent func b9() -> Int { hid() }
@_alwaysEmitIntoClient func c1() -> Int { hid() }  // ! hid() is internal and cannot be referenced from an '@export(implementation)' function
