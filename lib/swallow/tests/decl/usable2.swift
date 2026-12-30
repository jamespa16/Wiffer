struct Hid { }
@inlinable func b1(_ x: Hid) { }  // ! function of a '@usableFromInline' declaration: its parameter uses must be '@usableFromInline' or public
@inlinable func b2() -> Hid { fatalError() }  // ! function of a '@usableFromInline' declaration: its result uses must be '@usableFromInline' or public
@usableFromInline func b3(_ x: Hid) { }  // ! function of a '@usableFromInline' declaration: its parameter uses must be '@usableFromInline' or public
@_alwaysEmitIntoClient func b4(_ x: Hid) { }  // ! function of a '@usableFromInline' declaration: its parameter uses must be '@usableFromInline' or public
public struct P { @inlinable init(a: Hid) { }; @inlinable var v: Hid { fatalError() }; var w: Hid { @inlinable get { fatalError() } }; @inlinable func x() { } }  // ! initializer of a '@usableFromInline' declaration: its parameter uses must be '@usableFromInline' or public | property of a '@usableFromInline' declaration: its type uses must be '@usableFromInline' or public
@inlinable public func b5() { b6(); _ = P.y; P().z() }  // ! P.init() is internal and cannot be referenced from an '@inlinable' function
@inlinable func b6() { }
extension P { @inlinable static var y: Int { 1 }; static var y2: Int { @inlinable get { 1 } }; @_alwaysEmitIntoClient func z() { }; init() { } }
@inlinable public func b7() { _ = P.y2 }  // ! P.y2 is internal and cannot be referenced from an '@inlinable' function
