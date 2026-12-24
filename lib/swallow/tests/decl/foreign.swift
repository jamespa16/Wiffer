struct S {}
enum E { case a }
enum ER: Int { case a }
class C {}
protocol P {}
struct G<T> { let f: @convention(c) (T) -> Void }  // ! '(A) -> ()' is not representable in C, so it cannot be used with '@convention(c)'
let a1: @convention(c) (Int, UInt8, Bool, Double, UInt) -> Int32 = { _, _, _, _, _ in 1 }
let a2: @convention(c) (UnsafePointer<S>, UnsafeMutableRawPointer?, OpaquePointer?) -> UnsafePointer<Int>? = { _, _, _ in nil }  // ! '(Swift.UnsafePointer<foreign.S>, Swift.UnsafeMutableRawPointer?, Swift.OpaquePointer?) -> Swift.UnsafePointer<Swift.Int>?' is not representable in C, so it cannot be used with '@co
let a3: @convention(c) (S) -> Void = { _ in }  // ! '(foreign.S) -> ()' is not representable in C, so it cannot be used with '@convention(c)'
let a4: @convention(c) () -> S = { S() }  // ! '() -> foreign.S' is not representable in C, so it cannot be used with '@convention(c)'
let a5: @convention(c) (E) -> Void = { _ in }  // ! '(foreign.E) -> ()' is not representable in C, so it cannot be used with '@convention(c)'
let a6: @convention(c) (ER) -> Void = { _ in }  // ! '(foreign.ER) -> ()' is not representable in C, so it cannot be used with '@convention(c)'
let a7: @convention(c) (C) -> Void = { _ in }  // ! '(foreign.C) -> ()' is not representable in C, so it cannot be used with '@convention(c)'
let a8: @convention(c) (any P) -> Void = { _ in }  // ! '(foreign.P) -> ()' is not representable in C, so it cannot be used with '@convention(c)'
let a9: @convention(c) (String) -> Void = { _ in }  // ! '(Swift.String) -> ()' is not representable in C, so it cannot be used with '@convention(c)'
let b1: @convention(c) ([Int]) -> Void = { _ in }  // ! '([Swift.Int]) -> ()' is not representable in C, so it cannot be used with '@convention(c)'
let b2: @convention(c) (Int?) -> Void = { _ in }  // ! '(Swift.Int?) -> ()' is not representable in C, so it cannot be used with '@convention(c)'
let b3: @convention(c) ((Int, Int)) -> Void = { _ in }  // ! '((Swift.Int, Swift.Int)) -> ()' is not representable in C, so it cannot be used with '@convention(c)'
let b4: @convention(c) (@convention(c) () -> Void) -> Void = { _ in }
let b5: @convention(c) (() -> Void) -> Void = { _ in }
let b6: @convention(c) (inout Int) -> Void = { _ in }  // ! '(inout Swift.Int) -> ()' is not representable in C, so it cannot be used with '@convention(c)'
let b7: @convention(c) (Character) -> Void = { _ in }  // ! '(Swift.Character) -> ()' is not representable in C, so it cannot be used with '@convention(c)'
let b8: @convention(c) (C?) -> Void = { _ in }  // ! '(foreign.C?) -> ()' is not representable in C, so it cannot be used with '@convention(c)'
let b9: @convention(c) (UnsafeBufferPointer<Int>) -> Void = { _ in }  // ! '(Swift.UnsafeBufferPointer<Swift.Int>) -> ()' is not representable in C, so it cannot be used with '@convention(c)'
let c1: @convention(c) (Int.Type) -> Void = { _ in }  // ! '(Swift.Int.Type) -> ()' is not representable in C, so it cannot be used with '@convention(c)'
let c2: @convention(c) (Void) -> Void = { _ in }  // ! '(()) -> ()' is not representable in C, so it cannot be used with '@convention(c)'
let c3: @convention(c) () throws -> Void = { }  // ! '() throws -> ()' is not representable in C, so it cannot be used with '@convention(c)'
let c4: @convention(c) (Unmanaged<C>) -> Void = { _ in }  // ! '(Swift.Unmanaged<foreign.C>) -> ()' is not representable in C, so it cannot be used with '@convention(c)'
let c5: @convention(c) (UnsafePointer<UnsafePointer<S?>>) -> Void = { _ in }  // ! '(Swift.UnsafePointer<Swift.UnsafePointer<foreign.S?>>) -> ()' is not representable in C, so it cannot be used with '@convention(c)'
let c6: @convention(c) (Any) -> Void = { _ in }  // ! '(Any) -> ()' is not representable in C, so it cannot be used with '@convention(c)'
let c7: @convention(c) (AnyObject) -> Void = { _ in }  // ! '(Swift.AnyObject) -> ()' is not representable in C, so it cannot be used with '@convention(c)'
let c8: (@convention(c) () -> Void)? = nil
let c9: @convention(c) ((@convention(c) () -> Void)?) -> Void = { _ in }
let d1: @convention(c) (Int, Int...) -> Void  // ! '(Swift.Int, Swift.Int...) -> ()' is not representable in C, so it cannot be used with '@convention(c)' | global 'let' declaration requires an initializer expression or an explicitly stated getter
let d2: @convention(c) (UInt128, Float, Int8, Unicode.Scalar) -> Void = { _, _, _, _ in }
let d3: @convention(c) (Never) -> Never  // ! '(Swift.Never) -> Swift.Never' is not representable in C, so it cannot be used with '@convention(c)' | global 'let' declaration requires an initializer expression or an explicitly stated getter
let d4: @convention(c) (StaticString) -> Void = { _ in }  // ! '(Swift.StaticString) -> ()' is not representable in C, so it cannot be used with '@convention(c)'
let d5: @convention(c) () -> Never  // ! '() -> Swift.Never' is not representable in C, so it cannot be used with '@convention(c)' | global 'let' declaration requires an initializer expression or an explicitly stated getter
let d6: @convention(c) (SIMD4<Float>) -> Void = { _ in }  // ! '(Swift.SIMD4<Swift.Float>) -> ()' is not representable in C, so it cannot be used with '@convention(c)'
let d7: @convention(c) (UnsafePointer<Int>?, UnsafeRawPointer, UnsafeMutablePointer<C>, AutoreleasingUnsafeMutablePointer<C>) -> Void  // ! cannot find type 'AutoreleasingUnsafeMutablePointer' in scope | global 'let' declaration requires an initializer expression or an explicitly stated getter
@_cdecl("e1") func e1(_ x: S) {}  // ! global function cannot be marked '@_cdecl' because the type of the parameter 'x' cannot be represented in C
@_cdecl("e2") func e2(_ x: String) -> Int { 1 }  // ! global function cannot be marked '@_cdecl' because the type of the parameter 'x' cannot be represented in C
@_cdecl("e3") func e3(_ x: Int?) -> (Int, Int) { (1, 1) }  // ! global function cannot be marked '@_cdecl' because its result type cannot be represented in C | global function cannot be marked '@_cdecl' because the type of the parameter 'x' cannot be represented in C
@_cdecl("e4") func e4(_ x: C) {}  // ! global function cannot be marked '@_cdecl' because the type of the parameter 'x' cannot be represented in C
@_cdecl("e5") func e5<T>(_ x: T) {}  // ! global function cannot be marked '@_cdecl' because it has generic parameters
@_cdecl("e6") func e6(_ x: inout Int) {}  // ! global function cannot be marked '@_cdecl' because inout parameters cannot be represented in C
@_cdecl("e7") func e7(_ x: E) throws {}  // ! global function cannot be marked '@_cdecl' because it throws
@_silgen_name("e8") func e8(_ x: S) -> String
@_extern(c, "e9") func e9(_ x: S)  // ? '@_extern' requires '-enable-experimental-feature Extern'
@_cdecl("f1") func f1() -> Never { fatalError() }
@_cdecl("f2") func f2(_ x: UnsafeMutablePointer<S>?) {}  // ! global function cannot be marked '@_cdecl' because the type of the parameter 'x' cannot be represented in C
@_cdecl("f3") func f3(_ x: UnsafePointer<UnsafeMutableRawPointer?>?, _ y: Float16, _ z: Int128) {}
@_cdecl("f4") func f4(_ x: @convention(c) (Int) -> Void, _ y: (() -> Void)?) {}
@_cdecl("f5") func f5(_ x: @escaping (Int) -> Void) {}
@_cdecl("f6") func f6(_ x: (S) -> Void) {}  // ! global function cannot be marked '@_cdecl' because the type of the parameter 'x' cannot be represented in C
@_cdecl("f7") func f7(_ x: Int...) {}  // ! global function cannot be marked '@_cdecl' because it has a variadic parameter
@_cdecl("f8") func f8(_ x: Void) {}  // ! global function cannot be marked '@_cdecl' because the type of the parameter 'x' cannot be represented in C
@_cdecl("f9") func f9() -> S? { nil }  // ! global function cannot be marked '@_cdecl' because its result type cannot be represented in C
@_cdecl("g1") func g1(_ x: UnsafeRawBufferPointer) {}  // ! global function cannot be marked '@_cdecl' because the type of the parameter 'x' cannot be represented in C
@_cdecl("g2") func g2(_ x: CVaListPointer, _ y: CInt, _ z: CChar) {}
@_cdecl("g3") func g3(_ x: ObjectIdentifier, _ y: UnsafePointer<Void>) {}  // ! global function cannot be marked '@_cdecl' because the type of the parameter 'x' cannot be represented in C
struct M { @_cdecl("m1") static func m1(_ x: S) {}; @_cdecl("m2") func m2() {} }  // ? '@_cdecl' can only be applied to global functions
@_cdecl("g4") func g4(_ x: UnsafePointer<(Int, Int)>) {}  // ! global function cannot be marked '@_cdecl' because the type of the parameter 'x' cannot be represented in C
@_cdecl("g5") func g5(_ x: UnsafePointer<(UInt8, UInt8)>?, _ y: UnsafePointer<E>, _ z: Any?) {}  // ! global function cannot be marked '@_cdecl' because the type of the parameter 'x' cannot be represented in C | global function cannot be marked '@_cdecl' because the type of the parameter 'y' cannot be represented in C | global function cannot be marked '@_cdecl' because the type of the parameter 'z' cannot be represented in C
@_cdecl("g6") func g6(_ x: UnsafePointer<Never>) {}  // ! global function cannot be marked '@_cdecl' because the type of the parameter 'x' cannot be represented in C
@_cdecl("g7") func g7(_ x: UnsafePointer<Int?>) {}  // ! global function cannot be marked '@_cdecl' because the type of the parameter 'x' cannot be represented in C
@_cdecl("g8") func g8() async {}  // ? '_Concurrency' module not imported, required for async
@_cdecl("g9") func g9(_ x: some P) {}  // ! global function cannot be marked '@_cdecl' because it has generic parameters
@c func h1(_ x: S) {}  // ! global function cannot be marked '@c' because the type of the parameter 'x' cannot be represented in C
@c(h2x) func h2(_ x: Int) -> Int { x }
@c enum H3: Int32 { case a }
@_cdecl("h4") func h4(_ x: H3, _ y: UnsafePointer<H3>) -> H3 { x }
@_cdecl("h5") public var h5: Int { 1 }  // ! '@_cdecl' attribute cannot be applied to this declaration
