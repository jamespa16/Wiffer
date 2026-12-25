class C {}
func a1() { static let x = 1; _ = x }  // ! 'static' cannot be used on a local variable
func a2() { private let x = 1; _ = x }  // ! 'private' cannot be used on a local variable
func a3() { mutating let x = 1; _ = x }  // ! 'mutating' cannot be used on a local variable
func a4() { @escaping let x = 1; _ = x }  // ! attribute '@escaping' can only be applied to types, not declarations
func a5() { @inlinable let x = 1; _ = x }  // ! '@inlinable' attribute cannot be applied to this declaration
func a6() { @discardableResult let x = 1; _ = x }  // ! '@discardableResult' attribute cannot be applied to this declaration
func a7() { @available(*, deprecated) let x = 1; _ = x }
func a8() { @available(*, unavailable) let x = 1; _ = x }  // ! stored properties cannot be marked unavailable with '@available'
func a9() { final let x = 1; _ = x }  // ! only classes and class members may be marked with 'final'
func b1() { override var x = 1; x = 2 }  // ! 'override' cannot be used on a local variable
func b2() { @usableFromInline var x: Int { 1 }; _ = x }  // ! '@usableFromInline' can only be used in a non-local scope
func b3() { weak var x = C(); _ = x }
func b4() { weak let x: C? = C(); _ = x }
func b5() { unowned let x = C(); _ = x }
func b6() { weak var x: C = C(); _ = x }  // ! 'weak' variable should have optional type 'localattributes.C?'
func b7() { public var x: Int { 1 }; _ = x }  // ! 'public' can only be used in a non-local scope
func b8() { lazy var x = 1; x = 2 }
func b9() { required let x = 1; _ = x }  // ! 'required' cannot be used on a local variable
func c1() { @_silgen_name("a") let x = 1; _ = x }  // ! '@_silgen_name' can only be used in a non-local scope
func c2() { @inline(never) let x = 1; _ = x }
func c3() { @inline(never) var x: Int { 1 }; _ = x }
func c4() { nonisolated let x = 1; _ = x }  // ! 'nonisolated' cannot be applied to local variables
func c5() { nonisolated(unsafe) var x = 1; x = 2 }
func c6() { indirect let x = 1; _ = x }  // ! 'indirect' cannot be used on a local variable
func c7() { convenience let x = 1; _ = x }  // ! 'convenience' cannot be used on a local variable
func c8() { dynamic var x = 1; x = 2 }
func c9() { optional var x = 1; x = 2 }  // ! 'optional' cannot be used on a local variable
func d1() { private(set) var x = 1; x = 2 }  // ! 'private' cannot be used on a local variable
func d2() { @_section("a") var x = 1; x = 2 }  // ! '@_section' can only be used in a non-local scope
func d3() { @available(*, unavailable) var x: Int { 1 }; _ = 1 }
func d4() { @available(*, unavailable) var x: Int { 1 }; _ = x }  // ! 'x' is unavailable
func d5() { @exclusivity(unchecked) var x = 1; x = 2 }  // ! '@exclusivity' can only be used on class properties, static properties and global variables
func d6() { @exclusivity(foo) var x = 1; x = 2 }  // ! '@exclusivity' can only be used on class properties, static properties and global variables
func d7() { class let x = 1; _ = x }  // ! 'class' cannot be used on a local variable
func d8() { @_noImplicitCopy let x = 1; _ = x }  // ! '@_noImplicitCopy' needs an experimental feature, which isn't enabled
func d9() { @_eagerMove let x = 1; _ = x }
func e1() { @frozen let x = 1; _ = x }  // ! '@frozen' attribute cannot be applied to this declaration
func e2() { @main let x = 1; _ = x }  // ! '@main' attribute cannot be applied to this declaration
func e3() { @inline(never) @inline(never) var x: Int { 1 }; _ = x }  // ! duplicate attribute
func e4() { prefix let x = 1; _ = x }  // ! 'prefix' cannot be used on a local variable
func e5() { static func x() {}; public func y() {}; mutating func z() {}; final func w() {}; override func v() {} }  // ! 'mutating' is only valid on methods | 'override' can only be specified on class members | 'public' can only be used in a non-local scope | only classes and class members may be marked with 'final' | static function may only be declared on a type
func e6() { @escaping func x() {} }  // ! attribute '@escaping' can only be applied to types, not declarations
func e7() { @inlinable func x() {} }  // ! '@inlinable' can only be used in a non-local scope
func e8() { @frozen struct x {}; public struct y {}; final struct z {}; indirect struct w {}; static struct v {} }  // ! '@frozen' can only be applied to '@usableFromInline', package, or public declarations, but 'x' is internal | 'final' modifier cannot be applied to this declaration | 'indirect' modifier cannot be applied to this declaration | 'public' can only be used in a non-local scope | declaration cannot be marked 'static'
func e9() { package let x = 1; _ = x }  // ! 'package' cannot be used on a local variable
