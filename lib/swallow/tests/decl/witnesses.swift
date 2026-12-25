class C {}
protocol P0 { associatedtype AP: C; associatedtype AA: AnyObject }
struct X1: P0 { typealias AP = Int; typealias AA = Int }  // ! type 'witnesses.X1' does not conform to protocol 'P0': 'Swift.Int' does not inherit from 'witnesses.C' | type 'witnesses.X1' does not conform to protocol 'P0': 'Swift.Int' is not a class
struct X2: P0 { typealias AP = C; typealias AA = Int }  // ! type 'witnesses.X2' does not conform to protocol 'P0': 'Swift.Int' is not a class
struct X3: P0 { typealias AP = Int; typealias AA = C }  // ! type 'witnesses.X3' does not conform to protocol 'P0': 'Swift.Int' does not inherit from 'witnesses.C'
struct X4: P0 { typealias AP = C; typealias AA = C }
protocol P2 { func f(_: (Int) -> Int); func g(_: @escaping (Int) -> Int) }
struct Y1: P2 { func f(_: (Int) -> Int) {}; func g(_: (Int) -> Int) {} }
struct Y2: P2 { func f(_: @escaping (Int) -> Int) {}; func g(_: @escaping (Int) -> Int) {} }  // ! type 'witnesses.Y2' does not conform to protocol 'P2': nothing witnesses 'f(_:)'
struct Y3 {}
extension Y3 { func f(_: @escaping (Int) -> Int) {}; func g(_: @escaping (Int) -> Int) {} }
extension Y3: P2 {}  // ! type 'witnesses.Y3' does not conform to protocol 'P2': nothing witnesses 'f(_:)'
protocol P3 { func f(_ x: C!); func g(_ x: C?); func h() -> C!; func i() -> C?; var v: C! { get }; var w: C? { get } }
struct Z1: P3 { func f(_ x: C!) {}; func g(_ x: C?) {}; func h() -> C! { nil }; func i() -> C? { nil }; var v: C! { nil }; var w: C? { nil } }
struct Z2: P3 { func f(_ x: C?) {}; func g(_ x: C?) {}; func h() -> C! { nil }; func i() -> C? { nil }; var v: C! { nil }; var w: C? { nil } }  // ! type 'witnesses.Z2' does not conform to protocol 'P3': nothing witnesses 'f(_:)'
struct Z3: P3 { func f(_ x: C!) {}; func g(_ x: C!) {}; func h() -> C! { nil }; func i() -> C? { nil }; var v: C! { nil }; var w: C? { nil } }  // ! type 'witnesses.Z3' does not conform to protocol 'P3': nothing witnesses 'g(_:)'
struct Z4: P3 { func f(_ x: C!) {}; func g(_ x: C?) {}; func h() -> C? { nil }; func i() -> C? { nil }; var v: C! { nil }; var w: C? { nil } }  // ! type 'witnesses.Z4' does not conform to protocol 'P3': nothing witnesses 'h()'
struct Z5: P3 { func f(_ x: C!) {}; func g(_ x: C?) {}; func h() -> C! { nil }; func i() -> C! { nil }; var v: C! { nil }; var w: C? { nil } }  // ! type 'witnesses.Z5' does not conform to protocol 'P3': nothing witnesses 'i()'
struct Z6: P3 { func f(_ x: C!) {}; func g(_ x: C?) {}; func h() -> C! { nil }; func i() -> C? { nil }; var v: C? { nil }; var w: C? { nil } }  // ! type 'witnesses.Z6' does not conform to protocol 'P3': nothing witnesses 'v'
struct Z7: P3 { func f(_ x: C!) {}; func g(_ x: C?) {}; func h() -> C! { nil }; func i() -> C? { nil }; var v: C! { nil }; var w: C! { nil } }  // ! type 'witnesses.Z7' does not conform to protocol 'P3': nothing witnesses 'w'
protocol P4 { func foo(bar: C) }
struct U1: P4 { @available(*, unavailable) func foo(bar: C) {} }  // ! type 'witnesses.U1' does not conform to protocol 'P4': 'foo(bar:)', which witnesses 'foo(bar:)', is unavailable
struct U2 { @available(*, unavailable) func foo(bar: C) {} }
extension U2: P4 {}  // ! type 'witnesses.U2' does not conform to protocol 'P4': 'foo(bar:)', which witnesses 'foo(bar:)', is unavailable
@available(*, unavailable) struct U3: P4 { @available(*, unavailable) func foo(bar: C) {} }
struct U4 {}
@available(*, unavailable) extension U4: P4 { @available(*, unavailable) func foo(bar: C) {} }
struct U5: P4 {}  // ! type 'witnesses.U5' does not conform to protocol 'P4': 'foo(bar:)', which witnesses 'foo(bar:)', is unavailable
@available(*, unavailable) extension U5 { func foo(bar: C) {} }
protocol Un { associatedtype T; func req() }
extension Un { func req() {} }
extension Un where T == Self { @available(*, unavailable) func req() {} }
struct U6: Un { typealias T = Int }
struct U7: Un { typealias T = U7 }  // ! type 'witnesses.U7' does not conform to protocol 'Un': 'req()', which witnesses 'req()', is unavailable
protocol Q1 { associatedtype A }
protocol Q2: Q1 { associatedtype A }
struct S1<T> {}
extension S1: Q1 where T == Never { typealias A = Int }  // ! type 'witnesses.S1<A>' does not conform to protocol 'Q1': 'A' could be more than one type
extension S1: Q2 { typealias A = Bool }  // ! type 'witnesses.S1<A>' does not conform to protocol 'Q2': 'witnesses.S1<A>' does not conform to 'Q1'
struct S2<T> {}
extension S2: Q1 where T == Never { typealias A = Int }
extension S2: Q2 {}  // ! type 'witnesses.S2<A>' does not conform to protocol 'Q2': 'witnesses.S2<A>' does not conform to 'Q1' | type 'witnesses.S2<A>' does not conform to protocol 'Q2': can't infer 'A'
struct S3<T> {}
extension S3: Q1 where T == Never {}
extension S3: Q2 { typealias A = Int }  // ! type 'witnesses.S3<A>' does not conform to protocol 'Q2': 'witnesses.S3<A>' does not conform to 'Q1'
struct S4<T> {}
extension S4: Q1 { typealias A = Int }
extension S4: Q2 where T == Never { typealias A = Bool }  // ! type 'witnesses.S4<A>' does not conform to protocol 'Q2': 'A' could be more than one type
struct S5<T> {}
extension S5: Q1 { typealias A = Int }
extension S5: Q2 where T == Never {}
struct S6<T> {}
extension S6: Q1 {}  // ! type 'witnesses.S6<A>' does not conform to protocol 'Q1': can't infer 'A'
extension S6: Q2 where T == Never { typealias A = Bool }
struct S8<T> {}
extension S8: Q2 where T == Never {}
extension S8: Q1 { typealias A = Int }
protocol R1 { func d(_: () throws -> ()) rethrows }
struct R2: R1 { func d(_: () throws -> ()) throws {} }  // ! type 'witnesses.R2' does not conform to protocol 'R1': nothing witnesses 'd(_:)'
struct R3: R1 { func d(_: () throws -> ()) {} }
struct R4: R1 { func d(_: () -> ()) rethrows {} }  // ! 'rethrows' function must take a throwing function argument | type 'witnesses.R4' does not conform to protocol 'R1': nothing witnesses 'd(_:)'
struct R5: R1 { func d(_: () throws -> ()) rethrows {} }
protocol M1 { mutating func m(); func n(); var a: Int { get }; var b: Int { mutating get }; var c: Int { get nonmutating set } }
struct M2: M1 { mutating func m() {}; func n() {}; var a: Int { 1 }; var b: Int { mutating get { 1 } }; var c: Int { get { 1 } nonmutating set {} } }
struct M3: M1 { func m() {}; mutating func n() {}; var a: Int { 1 }; var b: Int { 1 }; var c: Int { get { 1 } nonmutating set {} } }  // ! type 'witnesses.M3' does not conform to protocol 'M1': nothing witnesses 'n()'
struct M4: M1 { func m() {}; func n() {}; var a: Int { mutating get { 1 } }; var b: Int { 1 }; var c: Int { get { 1 } nonmutating set {} } }  // ! type 'witnesses.M4' does not conform to protocol 'M1': nothing witnesses 'a'
struct M5: M1 { func m() {}; func n() {}; var a: Int { 1 }; var b: Int { 1 }; var c: Int = 1 }  // ! type 'witnesses.M5' does not conform to protocol 'M1': nothing witnesses 'c'
protocol O1 { static func s(); func i(); init(x: Int); init?(y: Int); init!(z: Int); var t: Int { get throws } }
struct O2: O1 { static func s() {}; func i() {}; init(x: Int) {}; init?(y: Int) {}; init!(z: Int) {}; var t: Int { get throws { 1 } } }
struct O3: O1 { func s() {}; func i() {}; init(x: Int) {}; init?(y: Int) {}; init!(z: Int) {}; var t: Int { 1 } }  // ! type 'witnesses.O3' does not conform to protocol 'O1': nothing witnesses 's()'
struct O4: O1 { static func s() {}; static func i() {}; init(x: Int) {}; init(y: Int) {}; init(z: Int) {}; var t: Int { 1 } }  // ! type 'witnesses.O4' does not conform to protocol 'O1': nothing witnesses 'i()'
struct O5: O1 { static func s() {}; func i() {}; init?(x: Int) {}; init(y: Int) {}; init(z: Int) {}; var t: Int { 1 } }  // ! type 'witnesses.O5' does not conform to protocol 'O1': nothing witnesses 'init(x:)'
struct O6: O1 { static func s() {}; func i() {}; init!(x: Int) {}; init!(y: Int) {}; init?(z: Int) {}; var t: Int { 1 } }
protocol V1 { var x: Int { get }; subscript(i: Int) -> Int { get set } }
struct V2: V1 { var x: Int { get throws { 1 } }; subscript(i: Int) -> Int { get { 1 } set {} } }  // ! type 'witnesses.V2' does not conform to protocol 'V1': nothing witnesses 'x'
struct V3: V1 { var x: Int; subscript(i: Int) -> Int { 1 } }  // ! type 'witnesses.V3' does not conform to protocol 'V1': nothing witnesses 'subscript(_:)'
protocol W1 { func a(_ x: inout Int); func b(_ x: Int...); func c(_ x: @autoclosure () -> Int); func d<T>(_ x: T) }
struct W2: W1 { func a(_ x: inout Int) {}; func b(_ x: Int...) {}; func c(_ x: @autoclosure () -> Int) {}; func d<T>(_ x: T) {} }
struct W3: W1 { func a(_ x: Int) {}; func b(_ x: Int...) {}; func c(_ x: @autoclosure () -> Int) {}; func d<T>(_ x: T) {} }  // ! type 'witnesses.W3' does not conform to protocol 'W1': nothing witnesses 'a(_:)'
struct W4: W1 { func a(_ x: inout Int) {}; func b(_ x: [Int]) {}; func c(_ x: @autoclosure () -> Int) {}; func d<T>(_ x: T) {} }  // ! type 'witnesses.W4' does not conform to protocol 'W1': nothing witnesses 'b(_:)'
struct W5: W1 { func a(_ x: inout Int) {}; func b(_ x: Int...) {}; func c(_ x: () -> Int) {}; func d<T>(_ x: T) {} }
struct W6: W1 { func a(_ x: inout Int) {}; func b(_ x: Int...) {}; func c(_ x: @autoclosure () -> Int) {}; func d(_ x: Int) {} }  // ! type 'witnesses.W6' does not conform to protocol 'W1': nothing witnesses 'd(_:)'
struct W7: W1 { func a(_ x: inout Int) {}; func b(_ x: Int...) {}; func c(_ x: @autoclosure () -> Int) {}; func d<T: Equatable>(_ x: T) {} }  // ! type 'witnesses.W7' does not conform to protocol 'W1': nothing witnesses 'd(_:)'
