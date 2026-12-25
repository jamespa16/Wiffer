struct A1 { var i: Int { 0 }; func i() {} }  // ! invalid redeclaration of 'i()'
struct A2 { static var i: Int { 0 }; static func i() {} }  // ! invalid redeclaration of 'i()'
struct A3 { struct j {}; static var j: Int { 0 } }  // ! invalid redeclaration of 'j'
struct A4 { struct j {}; var j: Int { 0 } }
struct A5 { struct k {}; static func k() {} }  // ! invalid redeclaration of 'k()'
struct A6 { struct k {}; static func k(x: Int) {} }  // ! invalid redeclaration of 'k(x:)'
func t1(code: Int) {}
func t1(code: Int) throws {}  // ! invalid redeclaration of 't1(code:)'
func e1(x: @escaping (Int) -> Int) {}
func e1(x: (Int) -> Int) {}  // ! invalid redeclaration of 'e1(x:)'
func e2(_ x: [(Int) -> Int]) {}
func e2(_ x: [(Int) throws -> Int]) {}
enum E1 { case foo(Int); case foo(String) }  // ! invalid redeclaration of 'foo(_:)'
enum E2 { static func foo(_ x: Int) -> E2 { .foo(x) }; case foo(Int) }  // ! ambiguous use of 'foo(_:)' | invalid redeclaration of 'foo(_:)'
enum E3 { static func foo(_ x: Int) -> Int { x }; case foo(Int) }
enum E4 { case A; struct A {} }  // ! invalid redeclaration of 'A'
enum E5 { typealias B = Int; case B }  // ! invalid redeclaration of 'B'
enum E6 { case c; static var c: Int { 1 } }  // ! invalid redeclaration of 'c'
enum E7 { case c; static func c() {} }
enum E8 { case c; case c(Int) }  // ! invalid redeclaration of 'c(_:)'
enum E9 { case c(x: Int); case c(y: Int) }
class C1 { init(x: Int) {}; init?(x: Int) { return nil } }  // ! invalid redeclaration of 'init(x:)'
class C2 { func f() -> Int { 1 }; func f() -> String { "" }; func f() -> Int { 2 } }  // ! invalid redeclaration of 'f()'
class mixed8 {}
var mixed8: Int = 0  // ! invalid redeclaration of 'mixed8'
func mixed9() {}
var mixed9: Int = 0  // ! invalid redeclaration of 'mixed9'
typealias mixed10 = Int
let mixed10 = 0  // ! invalid redeclaration of 'mixed10'
struct mixed11 {}
func mixed11() {}  // ! invalid redeclaration of 'mixed11()'
func inout1(_ x: inout Int) {}
func inout1(_ x: inout Int) {}  // ! invalid redeclaration of 'inout1(_:)'
func o1() -> some Equatable { 1 }
func o1() -> some Hashable { 1 }  // ! invalid redeclaration of 'o1()'
func iuo(_ x: Int?) {}
func iuo(_ x: Int!) {}  // ! invalid redeclaration of 'iuo(_:)'
func owned(_ x: __owned Int) {}
func owned(_ x: Int) {}
func gen<T>(_ x: T) {}
func gen<U>(_ x: U) {}  // ! invalid redeclaration of 'gen(_:)'
func gen2<T: Equatable>(_ x: T) {}
func gen2<T>(_ x: T) where T: Equatable {}  // ! invalid redeclaration of 'gen2(_:)'
func loc() { func inner(_: Int) {}; func inner(_: Int) {} }  // ! invalid redeclaration of 'inner(_:)'
func loc2() { func inner(_: Int) {}; func inner(_: String) {} }
func loc3() { func inner() {}; let inner = 1; _ = inner }
func loc4() { struct S {}; struct S {} }  // ! invalid redeclaration of 'S'
func loc5() { struct S {}; func S() {} }
protocol PP { var t: Int { get }; func t(); static func u(); static var u: Int { get }; associatedtype V; var V: Int { get } }  // ! invalid redeclaration of 't()' | invalid redeclaration of 'u'
struct Ext {}
extension Ext { func f() {} }
extension Ext { func f() {} }  // ! invalid redeclaration of 'f()'
extension Ext { var g: Int { 1 } }
extension Ext { func g() {} }  // ! invalid redeclaration of 'g()'
struct GG<T> {}
extension GG where T == Int { func f() {}; var v: Int { 1 } }
extension GG where T == Bool { func f() {}; var v: Int { 1 } }
extension GG { func f() {}; var v: Int { 1 } }
extension GG where T == Int { func f() {} }  // ! invalid redeclaration of 'f()'
extension GG where T == Int { typealias L = Int }
extension GG where T == Int { typealias L = Bool }  // ! invalid redeclaration of 'L'
