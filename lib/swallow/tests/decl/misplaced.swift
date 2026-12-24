@unchecked struct A1 {}  // ! attribute '@unchecked' can only be applied to types, not declarations
@retroactive struct A2 {}  // ! attribute '@retroactive' can only be applied to types, not declarations
struct A3: @retroactive P37 { func f() {} }; protocol P37 { func f() }  // ! '@retroactive' only applies in inheritance clauses in extensions
struct A4 {}; extension A4: @retroactive P37 { func f() {} }
func a5(@inline(never) _ a: Int) {}  // ! '@inline' attribute cannot be applied to this declaration
func a6(@discardableResult _ a: Int) {}  // ! '@discardableResult' attribute cannot be applied to this declaration
func a7(@autoclosure _ a: () -> Int) {}  // ! attribute '@autoclosure' can only be applied to types, not declarations
func a8(@escaping _ a: () -> Int) {}  // ! attribute '@escaping' can only be applied to types, not declarations
func a9(@unchecked _ a: Int) {}  // ! attribute '@unchecked' can only be applied to types, not declarations
func b1() { @available(*, unavailable) let x = 1; _ = x }  // ! stored properties cannot be marked unavailable with '@available'
struct B2 { @available(*, unavailable) var x = 1; @available(*, unavailable) var y: Int { 1 }; @available(*, unavailable) static var z = 1; @available(*, deprecated) var w = 1 }  // ! stored properties cannot be marked unavailable with '@available'
@available(*, unavailable) var b3 = 1
@globalActor struct B4 { static let shared = 1 }  // ! missing 'Actor' declaration, probably because the '_Concurrency' module was not imported
@MainActor func b5() {}  // ! unknown attribute 'MainActor'
@Sendable func b6() {}













@_silgen_name("") func d2()
@convention(c) func d3() {}  // ! attribute '@convention' can only be applied to types, not declarations
@escaping func d4() {}  // ! attribute '@escaping' can only be applied to types, not declarations
@_optimize(foo) func d5() {}  // ! unknown option 'foo' for attribute '@_optimize'


@_section("x") var d8 = 1

enum E1 { @available(*, unavailable) case a, b(Int); @available(*, unavailable) case c }
extension Never1 {}; @available(*, unavailable) struct Never1 {}  // ! 'Never1' is unavailable
extension Never1: P37 { func f() {} }  // ! 'Never1' is unavailable
@available(*, unavailable) extension Never1 { func g() {} }
func e2(_ x: Never1) {}  // ! 'Never1' is unavailable
@available(*, unavailable) func e3(_ x: Never1) {}
struct E4 { var x: Never1 }  // ! 'Never1' is unavailable
