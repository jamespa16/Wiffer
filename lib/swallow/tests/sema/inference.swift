// Associated types that are inferred, mostly for random protocols and conforming types
// (tools/swallow/oracle/declare.py).
infix operator +++
protocol P1_13x { subscript(i00 i: (Self) -> Int) -> [String] { get } }
extension P1_13x { subscript(i00 i: (Self) -> Int) -> [String] { fatalError() } }
final class T1_13a: P1_13x { subscript(i00 i: (Self) -> Int) -> [String] { fatalError() } }
struct T1_13b {  }
extension T1_13b: P1_13x { subscript(i00 i: (Self) -> Int) -> [String] { fatalError() } }
protocol P2_51x<A> { associatedtype A: Equatable; init(n00: Self?); var v01: Self { get } }
extension P2_51x where A == Int { init(n00: Self?) { fatalError() } }
protocol P2_51y: P2_51x where A == E { associatedtype B; associatedtype E: Hashable; func f10(_ x: B) -> E; func f11(_ x: @escaping (Self) -> Int) -> Self }
extension P2_51y { func f10(_ x: B) -> E { fatalError() } }
enum T2_51a<T: Equatable>: P2_51y { var v01: Self { fatalError() }; func f11(_ x: @escaping (Self) -> Int) -> Self { fatalError() }; init(n00: Self?) { fatalError() }; func f10(_ x: (Int, String)) -> Int { fatalError() } }
enum T2_51b: P2_51x { init(n00: Self?) { fatalError() }; typealias A = Int; var v01: Self { fatalError() } }
protocol P2_68x where B: Equatable { associatedtype B where B == Int; associatedtype E: Hashable = Int?; mutating func m00(_ x: @escaping (Int) -> Int) -> Self; func f01(_ x: B) -> (Self) -> Int; func g02<T: Equatable>(_ x: T, _ y: B) -> T; func f03(_ x: Int) -> Self }
protocol P2_68y<E>: P2_68x { associatedtype E; init(n10: E) }
extension P2_68y { func f03(_ x: Int) -> Self { fatalError() } }
enum T2_68a {  }
extension T2_68a: P2_68y { init(n10: Int) { fatalError() }; func g02<T: Equatable>(_ x: T, _ y: Int?) -> T { fatalError() }; mutating func m00(_ x: @escaping (Int) -> Int) -> Self { fatalError() }; func f01(_ x: Int) -> (Self) -> Int { fatalError() }; func g02<T: Equatable>(_ x: T, _ y: Int) -> T { fatalError() } }
protocol P6_4x where B == E { associatedtype B; associatedtype E = [String: Int]; var v00: E { get set } }
extension P6_4x { var v00: E { get { fatalError() } set { } } }
struct T6_4a: P6_4x { struct B { } }
enum T6_4b: P6_4x { var v00: [String: Int] { get { fatalError() } set { } } }
final class T6_4c<T> {  }
extension T6_4c: P6_4x where T: Hashable {  }
protocol P8_21x { associatedtype A; subscript(i00 i: (Self) -> Int) -> Self? { get }; subscript(i01 i: [String: Int]) -> A { get }; func t02() throws -> (Int) -> Int }
extension P8_21x where A: Collection { subscript(i01 i: [String: Int]) -> A { fatalError() } }
extension P8_21x { func t02() throws -> (Int) -> Int { fatalError() } }
final class T8_21a<T, U> { subscript(i01 i: [String: Int]) -> Bool { fatalError() }; func t02() throws -> (Int) -> Int { fatalError() }; subscript(i00 i: (Self) -> Int) -> Self? { fatalError() } }
extension T8_21a: P8_21x where T: Comparable {  }
protocol P8_41x { associatedtype B: Hashable = String; func f00(_ x: (B, Int)) -> (Self, Int); func t01() throws -> [Int]; subscript(i02 i: Int) -> (B, Int) { get }; subscript(i03 i: Self) -> Int { get } }
protocol P8_41y { associatedtype A; static func s10(_ x: @escaping (Self) -> Int) -> Int; func f11(_ x: (A, Int)) -> A; func t12() throws -> Self }
extension P8_41y where A: Equatable { func t12() throws -> Self { fatalError() } }
final class T8_41a<T: Equatable> { func f11(_ x: (Int, Int)) -> Int { fatalError() }; static func s10(_ x: @escaping (Self) -> Int) -> Int { fatalError() }; func t12() throws -> Self { fatalError() } }
extension T8_41a: P8_41y where T: Comparable {  }
struct T8_41b: P8_41x { func t01() throws -> [Int] { fatalError() }; func f00(_ x: ((Int, String), Int)) -> (Self, Int) { fatalError() }; subscript(i03 i: Self) -> Int { fatalError() }; subscript(i02 i: Int) -> (Int, Int) { fatalError() }; func f00(_ x: (Int, Int)) -> (Self, Int) { fatalError() } }
protocol P8_81x { func f00(_ x: Int) -> Int; func g01<T: Equatable>(_ x: T, _ y: (Self, Int)) -> T }
extension P8_81x { func g01<T: Equatable>(_ x: T, _ y: (Self, Int)) -> T { fatalError() } }
struct T8_81a: P8_81x { func f00(_ x: Int) -> Int { fatalError() } }
final class T8_81b: P8_81x { func g01<T: Equatable>(_ x: T, _ y: (Self, Int)) -> T { fatalError() }; func f00(_ x: Int) -> Int { fatalError() } }
protocol P10_119x { func f00(_ x: String?) -> String; mutating func m01(_ x: @escaping (Self) -> Int) -> [String: Int] }
extension P10_119x { mutating func m01(_ x: @escaping (Self) -> Int) -> [String: Int] { fatalError() } }
final class T10_119a<T, U>: P10_119x { func m01(_ x: @escaping (Self) -> Int) -> [String: Int] { fatalError() }; func f00(_ x: String?) -> String { fatalError() } }
protocol P11_51x { associatedtype A: Hashable; var v00: (A, Int) { get } }
protocol P11_51y { func f10(_ x: @escaping (Self) -> Int) -> Self }
struct T11_51a: P11_51y { func f10(_ x: @escaping (Self) -> Int) -> Self { fatalError() } }
final class T11_51b<T, U: Equatable> { var v00: (String, Int) { fatalError() } }
extension T11_51b: P11_51x where T: Comparable { var v00: ([T], Int) { fatalError() } }
struct T11_51c: P11_51y { func f10(_ x: @escaping (Self) -> Int) -> Self { fatalError() } }
protocol P13_91x { associatedtype B = Int?; func f00(_ x: B) -> (Int) -> Int; init(n01: [Int]) }
protocol P13_91y where E == Int { associatedtype E: Equatable; func t10() throws -> (Int) -> Int; func f11(_ x: @escaping (Self) -> Int) -> [String: E] }
extension P13_91y where E == Int { func f11(_ x: @escaping (Self) -> Int) -> [String: E] { fatalError() } }
final class T13_91a { func f11(_ x: @escaping (Self) -> Int) -> [String: String] { fatalError() } }
extension T13_91a: P13_91y { func t10() throws -> (Int) -> Int { fatalError() } }
final class T13_91b { init(n01: [Int]) { fatalError() }; func f00(_ x: Int) -> (Int) -> Int { fatalError() } }
extension T13_91b: P13_91x {  }
protocol P15_35x { associatedtype B; func t00() throws -> (Self, Int); subscript(i01 i: Self) -> B { get }; func f02(a: (B, Int), b: Int?) }
extension P15_35x where B == String { func t00() throws -> (Self, Int) { fatalError() } }
extension P15_35x where B: Collection { func f02(a: (B, Int), b: Int?) { fatalError() } }
struct T15_35a<T> { subscript(i01 i: Self) -> Int { fatalError() }; func f02(a: (Int, Int), b: Int?) { fatalError() } }
extension T15_35a: P15_35x where T: Hashable { func t00() throws -> (Self, Int) { fatalError() } }
struct T15_35b<T>: P15_35x { subscript(i01 i: Self) -> Bool { fatalError() }; func f02(a: ([T], Int), b: Int?) { fatalError() }; subscript(i01 i: Self) -> [T] { fatalError() }; func t00() throws -> (Self, Int) { fatalError() } }
enum T15_35c: P15_35x { func t00() throws -> (Self, Int) { fatalError() }; func f02(a: ((Int, String), Int), b: Int?) { fatalError() }; subscript(i01 i: Self) -> String { fatalError() } }
protocol P16_67x { init(n00: (Self, Int)) }
extension P16_67x { init(n00: (Self, Int)) { fatalError() } }
class T16_67a: P16_67x { required init(n00: (T16_67a, Int)) { fatalError() } }
final class T16_67b: P16_67x { init(n00: (Self, Int)) { fatalError() } }
protocol P20_96x { subscript(i00 i: (Self) -> Int) -> (String, Int) { get }; var v01: String { get }; subscript(i02 i: (Int) -> Int) -> Int { get } }
extension P20_96x { var v01: String { fatalError() } }
struct T20_96a<T: Equatable, U> { subscript(i02 i: (Int) -> Int) -> Int { fatalError() } }
extension T20_96a: P20_96x where T: Comparable { subscript(i00 i: (Self) -> Int) -> (String, Int) { fatalError() } }
final class T20_96b<T: Equatable> { subscript(i02 i: (Int) -> Int) -> Int { fatalError() }; var v01: String { fatalError() } }
extension T20_96b: P20_96x { subscript(i00 i: (Self) -> Int) -> (String, Int) { fatalError() } }
protocol P21_26x { associatedtype A; mutating func m00(_ x: @escaping (Self) -> Int) -> A; subscript(i01 i: A) -> Self { get }; static func s02(_ x: Int) -> A }
struct T21_26a {  }
extension T21_26a: P21_26x { mutating func m00(_ x: @escaping (Self) -> Int) -> Int { fatalError() }; subscript(i01 i: Int) -> Self { fatalError() }; static func s02(_ x: Int) -> Int { fatalError() } }
final class T21_26b: P21_26x { static func s02(_ x: Int) -> Int { fatalError() }; static func s02(_ x: Int) -> [String: Int] { fatalError() }; func m00(_ x: @escaping (Self) -> Int) -> Int { fatalError() }; typealias A = Int; subscript(i01 i: Int) -> Self { fatalError() } }
final class T21_26c<T> { func m00(_ x: @escaping (Self) -> Int) -> Int { fatalError() }; typealias A = Int; static func s02(_ x: Int) -> Int { fatalError() } }
extension T21_26c: P21_26x where T: Comparable { subscript(i01 i: Int) -> Self { fatalError() } }
protocol P22_68x<B> { associatedtype B = [Int]; associatedtype A; func f00(_ x: @escaping (Self) -> Int) -> Int; var v01: A? { get set } }
struct T22_68a<T: Equatable, U>: P22_68x { var v01: String? { get { fatalError() } set { } }; typealias A = String; func f00(_ x: @escaping (Self) -> Int) -> Int { fatalError() }; typealias B = (Int, String) }
final class T22_68b<T: Equatable, U: Equatable>: P22_68x { func f00(_ x: @escaping (Self) -> Int) -> Int { fatalError() }; var v01: Int? { get { fatalError() } set { } } }
protocol P24_89x { associatedtype B; func f00(_ x: Self) -> (Int) -> Int }
protocol P24_89y { func f10(_ x: [String]) -> [String: String]; func f11(_ x: @escaping (Self) -> Int) -> (Int) -> Int; func g12<T: Comparable>(_ x: T, _ y: Int) -> T }
final class T24_89a<T> { func g12<T: Comparable>(_ x: T, _ y: Int) -> T { fatalError() }; func f11(_ x: @escaping (Self) -> Int) -> (Int) -> Int { fatalError() }; func f10(_ x: [String]) -> [String: String] { fatalError() } }
extension T24_89a: P24_89y {  }
protocol P25_33x { associatedtype A; var v00: A { get }; func f01(_ x: @escaping (Self) -> Int) -> Self }
final class T25_33a: P25_33x { var v00: (Int, String) { fatalError() }; func f01(_ x: @escaping (Self) -> Int) -> Self { fatalError() } }
protocol P27_94x { func t00() throws -> String; init(n01: (Self, Int)) }
extension P27_94x { init(n01: (Self, Int)) { fatalError() } }
struct T27_94a<T> {  }
extension T27_94a: P27_94x where T: Comparable { init(n01: (Self, Int)) { fatalError() }; func t00() throws -> String { fatalError() } }
struct T27_94b: P27_94x { func t00() throws -> String { fatalError() } }
class T27_94c<T> { func t00() throws -> String { fatalError() }; required init(n01: (T27_94c<T>, Int)) { fatalError() }; required init(n01: (Self, Int)) { fatalError() } }
extension T27_94c: P27_94x where T: Hashable {  }
protocol P30_75x { associatedtype E: Hashable; func f00(a: [String: Int], b: E); static func s01(_ x: E) -> [String: Int] }
protocol P30_75y: P30_75x where A == E { associatedtype A; func f10(_ x: Int?) -> A; func t11() throws -> A }
extension P30_75y where E: Collection { static func s01(_ x: E) -> [String: Int] { fatalError() } }
class T30_75a: P30_75y { func t11() throws -> Int { fatalError() }; typealias A = Int; func f00(a: [String: Int], b: Int) { fatalError() }; func f10(_ x: Int?) -> Int { fatalError() }; typealias E = Int; static func s01(_ x: Int) -> [String: Int] { fatalError() } }
final class T30_75b<T>: P30_75y { func f00(a: [String: Int], b: Int) { fatalError() }; static func s01(_ x: Int) -> [String: Int] { fatalError() }; func t11() throws -> Int { fatalError() }; func f10(_ x: Int?) -> Int { fatalError() } }
protocol P36_81x { associatedtype B; init(n00: Int); func f01(_ x: @escaping (Self) -> Int) -> (B, Int) }
final class T36_81a<T>: P36_81x { init(n00: Int) { fatalError() }; func f01(_ x: @escaping (Self) -> Int) -> (Int?, Int) { fatalError() } }
protocol P2_66x where Self.A: Comparable { associatedtype A; var v00: A { get set } }
extension P2_66x where A == Int { var v00: A { get { fatalError() } set { } } }
enum T2_66a: P2_66x {  }
protocol P9_109x<A> { associatedtype A; var v00: Self { get }; var v01: Self { get set }; func f02(_ x: A) -> Int; var v03: [String: A] { get set } }
extension P9_109x { var v00: Self { fatalError() } }
extension P9_109x where A: Equatable { func f02(_ x: A) -> Int { fatalError() } }
extension P9_109x where A == Int { var v03: [String: A] { get { fatalError() } set { } } }
struct T9_109a<T: Equatable> {  }
extension T9_109a: P9_109x where T: Comparable { var v01: Self { get { fatalError() } set { } }; var v00: Self { fatalError() }; func f02(_ x: (Int, String)) -> Int { fatalError() } }
// Hand-written
protocol T5PA { associatedtype A; var v: A { get } }
extension T5PA where A == Int { var v: A { 0 } }
struct T5SA: T5PA {}
protocol T5PB { associatedtype A; func v() -> A }
extension T5PB where A == Int { func v() -> A { 0 } }
protocol T5PC { associatedtype A; subscript(i: Int) -> A { get } }
extension T5PC where A == Int { subscript(i: Int) -> A { 0 } }
protocol T5PD { associatedtype A; subscript(i: A) -> Int { get } }
extension T5PD where A == Int { subscript(i: A) -> Int { 0 } }
protocol T5PE { associatedtype A; var v: [String: A] { get } }
extension T5PE where A == Int { var v: [String: A] { [:] } }
struct T5SE: T5PE {}
protocol T5PF { associatedtype A; init(_ a: A) }
extension T5PF where A == Int { init(_ a: A) { fatalError() } }
protocol T5PG { associatedtype A; func v() -> [A] }
extension T5PG where A == Int { func v() -> [A] { [] } }
protocol T5PH { associatedtype A; func v() -> A }
extension T5PH where A == Int { func v() -> Self.A { 0 } }
protocol T5PI { associatedtype A; func v() -> [A] }
extension T5PI where A == Int { func v() -> Array<A> { [] } }
protocol T5PJ { associatedtype A; var v: A { get } }
extension T5PJ where A == Int { var v: Self.A { 0 } }
struct T5SJ: T5PJ {}
protocol T5PK { associatedtype A; associatedtype B; var v: A { get }; func w() -> B }
extension T5PK where A == B { var v: A { fatalError() } }
struct T5SK: T5PK { func w() -> Int { 0 } }
protocol T5PL { associatedtype A; associatedtype B; var v: (A, Int) { get }; func w() -> B }
extension T5PL where A == B { var v: (B, Int) { fatalError() } }
struct T5SL: T5PL { func w() -> Int { 0 } }
protocol T5PM { associatedtype A; associatedtype B; func v() -> A; func w() -> B }
extension T5PM where A == B { func v() -> A { fatalError() } }
struct T5SM: T5PM { func w() -> Int { 0 } }
protocol T6P1 { func f(_ x: (Self, Int)) }
final class T6A2: T6P1 { func f(_ x: (T6A2, Int)) {} }
protocol T6P2 { func f(_ x: (Self) -> Int) }
final class T6B1: T6P2 { func f(_ x: (Self) -> Int) {} }
final class T6B2: T6P2 { func f(_ x: (T6B2) -> Int) {} }
protocol T6P3 { func f(_ x: () -> Self) }
final class T6C2: T6P3 { func f(_ x: () -> T6C2) {} }
protocol T6P4 { func f(_ x: (Int) -> [Self]) }
protocol T6P5 { func f() -> Self }
final class T6E1: T6P5 { func f() -> Self { self } }
class T6E2: T6P5 { func f() -> Self { self } }
final class T6E3: T6P5 { func f() -> T6E3 { self } }
protocol T6P6 { func f() -> Self? }
final class T6F1: T6P6 { func f() -> Self? { self } }
class T6F2: T6P6 { func f() -> Self? { self } }
protocol T6P7 { associatedtype T; func f(_ x: T); func g() -> T }
protocol T6P8 { associatedtype T; func g() -> T }
protocol T6P9 { init(_ x: (Self, Int)?) }
final class T6I2: T6P9 { init(_ x: (T6I2, Int)?) { fatalError() } }
class T7A1 { func f(_ x: (Self, Int)) {}; func g(_ x: (Self) -> Int) {}; func h(_ x: () -> Self) {}; func i() -> Self { self }; func j(_ x: (T7A1, Int)) {}; func k(_ x: (Self, Int)) {} ; func l(_ x: (Int) -> [Self]) {}; func m(_ x: ([Self]) -> Int) {} }
protocol T7P1 { func f(_ x: ([Self]) -> Int); func g(_ x: (Self?) -> Int) }
final class T7B1: T7P1 { func f(_ x: ([Self]) -> Int) {}; func g(_ x: (Self?) -> Int) {} }
class T7B2 { func f(_ x: (Self, Int)) {}; func f(_ x: (T7B2, Int)) {} }
protocol T7P2 { associatedtype T; var g: T { get } }
protocol T7P3 { associatedtype T; func g() -> T? }
protocol T7P4 { associatedtype T; func g(_ x: (T) -> Int) }
protocol T7P5 { associatedtype T; func g() -> T; func h() -> T }
class T7B8: T7P5 { func g() -> Self { self }; func h() -> T7B8 { self }; typealias T = T7B8 }
class T7B9<T> { }
protocol T7P6 { associatedtype T; func g() -> (T, Int) }
extension T7P6 { func g() -> (Self, Int) { fatalError() } }
class T7C1: T7P6 { }
protocol T8PL { associatedtype A; associatedtype B; var v: (A, Int) { get }; func w() -> B }
extension T8PL where A == B { var v: (B, Int) { fatalError() } }
struct T8SL: T8PL { func w() -> Int { 0 } }
protocol T8PM { associatedtype A; associatedtype B; var v: (A, Int) { get }; func w() -> B }
extension T8PM where A == B { var v: (A, Int) { fatalError() } }
struct T8SM: T8PM { func w() -> Int { 0 } }
protocol T8PN { associatedtype A; associatedtype B; func v() -> (A, Int); func w() -> B }
extension T8PN where A == B { func v() -> (B, Int) { fatalError() } }
struct T8SN: T8PN { func w() -> Int { 0 } }
protocol T8PO { associatedtype A; associatedtype B; func v() -> (B, Int); func w() -> A }
extension T8PO where A == B { func v() -> (A, Int) { fatalError() } }
struct T8SO: T8PO { func w() -> Int { 0 } }
protocol T9P51x { associatedtype A: Equatable; init(n00: Self?) }
protocol T9P51y: T9P51x where A == E { associatedtype B; associatedtype E: Hashable; func f10(_ x: B) -> E }
extension T9P51y { func f10(_ x: B) -> E { fatalError() } }
enum T9T51a: T9P51y { init(n00: Self?) { fatalError() }; func f10(_ x: (Int, String)) -> Int { fatalError() } }
protocol T9Q51x { associatedtype A: Equatable }
protocol T9Q51y: T9Q51x where A == E { associatedtype B; associatedtype E: Hashable; func f10(_ x: B) -> E }
enum T9U51a: T9Q51y { func f10(_ x: (Int, String)) -> Int { fatalError() } }
enum T9U51b: T9Q51y { func f10(_ x: Int) -> Int { fatalError() } }
protocol T9R51x { associatedtype A }
protocol T9R51y: T9R51x where A == E { associatedtype B; associatedtype E; func f10(_ x: B) -> E }
extension T9R51y { func f10(_ x: B) -> E { fatalError() } }
enum T9V51a: T9R51y { func f10(_ x: Int) -> Int { fatalError() } }
enum T9V51b<T: Equatable>: T9R51y { func f10(_ x: Int) -> Int { fatalError() } }
protocol TAP4x where B == E { associatedtype B; associatedtype E = [String: Int]; var v00: E { get set } }
extension TAP4x { var v00: E { get { fatalError() } set { } } }
final class TAT4c<T> {  }
extension TAT4c: TAP4x where T: Hashable {  }
final class TAT4d<T> {  }
extension TAT4d: TAP4x { }
final class TAT4e<T>: TAP4x {  }
protocol TAP5x { associatedtype E = [String: Int]; var v00: E { get set } }
extension TAP5x { var v00: E { get { fatalError() } set { } } }
final class TAT5c<T> {  }
extension TAT5c: TAP5x where T: Hashable {  }
protocol TAP6x { associatedtype B; associatedtype E = Int; func f() -> B }
extension TAP6x where B == E { func f() -> E { fatalError() } }
final class TAT6c<T> {  }
extension TAT6c: TAP6x where T: Hashable {  }
struct TAT6d: TAP6x {  }
protocol U10It { associatedtype El; func nx() -> El? }
protocol U10Sq { associatedtype El; associatedtype I: U10It where I.El == El; func mk() -> I }
extension U10Sq where Self.I == Self { func mk() -> Self { self } }
struct U10II<C: U10Co>: U10It { typealias El = C.El; func nx() -> C.El? { nil } }
protocol U10Co: U10Sq { override associatedtype El; associatedtype I = U10II<Self>; override func mk() -> I; func at() -> El }
extension U10Co where I == U10II<Self> { func mk() -> U10II<Self> { fatalError() } }
struct U10X1: U10Co { func at() -> Int { 0 } }
protocol U10Sr { associatedtype J: U10It; func mj() -> J }
extension U10Sr where Self.J == Self { func mj() -> Self { self } }
struct U10IJ: U10It { func nx() -> Int? { nil } }
extension U10Sr where J == U10IJ { func mj() -> U10IJ { U10IJ() } }
struct U10X2: U10Sr {}
struct U11W1: Collection { var startIndex: Int { 0 }; var endIndex: Int { 0 }; func index(after i: Int) -> Int { i }; subscript(i: Int) -> UInt8 { 0 } }
struct U11W3: Collection { typealias Element = UInt8; var startIndex: Int { 0 }; var endIndex: Int { 0 }; func index(after i: Int) -> Int { i }; subscript(i: Int) -> UInt8 { 0 }; subscript(i: Range<Int>) -> Slice<U11W3> { Slice(base: self, bounds: i) } }
protocol U12It { associatedtype El; func nx() -> El? }
struct U12IJ: U12It { func nx() -> Int? { nil } }
protocol U12Sr { associatedtype J: U12It; func mj() -> J }
extension U12Sr where Self.J == Self { func mj() -> Self { self } }
extension U12Sr where J == U12IJ { func mj() -> U12IJ { U12IJ() } }
protocol U12Ss { associatedtype J; func mj() -> J }
extension U12Ss where J == Int { func mj() -> Int { 0 } }
extension U12Ss where J == Bool { func mj() -> Bool { true } }
protocol U12St { associatedtype J; func mj() -> J }
extension U12St where Self.J == Self { func mj() -> Self { self } }
extension U12St where J == Bool { func mj() -> Bool { true } }
protocol U12Su { associatedtype J; func mj() -> J }
extension U12Su where J == [Int] { func mj() -> [Int] { [] } }
extension U12Su { func mj() -> Bool { true } }
struct U12X6: U12Su { }
extension U12It { func mj() -> Self { self } }

protocol Ed1X1 { associatedtype E = Bool }
protocol Ed1Y1: Ed1X1 { associatedtype E = Int? }
struct Ed1A1: Ed1Y1 { }
protocol Ed1X2 { associatedtype E = Bool; associatedtype B }
protocol Ed1Y2: Ed1X2 { associatedtype E = Int?; associatedtype A; func f(_ x: A) }
struct Ed1A2: Ed1Y2 { func f(_ x: Int) { }; typealias B = Int }
protocol Ed1X3 { associatedtype E = Bool; associatedtype B; func g(_ x: B) }
protocol Ed1Y3: Ed1X3 { associatedtype E = Int?; associatedtype A; func f(_ x: A) }
struct Ed1A3: Ed1Y3 { func f(_ x: Int) { }; func g(_ x: Int) { } }
protocol Ed1X4 { associatedtype E = Bool; associatedtype B; func g(_ x: B) }
protocol Ed1Y4: Ed1X4 { associatedtype E = Int? }
struct Ed1A4: Ed1Y4 { func g(_ x: Int) { } }
protocol Ed1X5 { associatedtype E: Equatable = Bool; associatedtype B; func g(_ x: B) }
protocol Ed1Y5: Ed1X5 where B: Equatable { associatedtype E = Int?; associatedtype A; func f(_ x: A) }
struct Ed1A5: Ed1Y5 { func f(_ x: Int) { }; func g(_ x: Int) { } }
struct Ed1A6: Ed1X5, Ed1Y5 { func f(_ x: Int) { }; func g(_ x: Int) { } }
struct Ed1A7: Ed1Y5 { func f(_ x: Int) { }; func g(_ x: Int) { }; typealias B = Int }
protocol Ed1X8 { associatedtype E = Bool; associatedtype B; func g(_ x: B); func h() -> E }
protocol Ed1Y8: Ed1X8 { associatedtype E = Int? }
protocol Ed1X9 { associatedtype E: Equatable = Bool; associatedtype B; func g(a: B, b: Int) }
protocol Ed1Y9: Ed1X9 where B: Equatable { associatedtype E = Int?; associatedtype A; func f(a: B, b: A) }
struct Ed1A9: Ed1Y9 { func f(a: Int, b: Int) { }; func g(a: Int, b: Int) { } }

protocol Ed2X1 { associatedtype E: Equatable = Bool; associatedtype B; func g(_ x: B) }
protocol Ed2Y1: Ed2X1 { associatedtype E = Int?; associatedtype A; func f(_ x: A) }
struct Ed2A1: Ed2Y1 { func f(_ x: Int) { }; func g(_ x: Int) { } }
protocol Ed2X2 { associatedtype E = Bool; associatedtype B; func g(_ x: B) }
protocol Ed2Y2: Ed2X2 where B: Equatable { associatedtype E = Int?; associatedtype A; func f(_ x: A) }
struct Ed2A2: Ed2Y2 { func f(_ x: Int) { }; func g(_ x: Int) { } }
protocol Ed2X3 { associatedtype E: Equatable = Bool }
protocol Ed2Y3: Ed2X3 { associatedtype E = Int? }
struct Ed2A3: Ed2Y3 { }
protocol Ed2X4 { associatedtype E = Bool; associatedtype B; func g(_ x: B) }
protocol Ed2Y4: Ed2X4 where B: Equatable { associatedtype E = Int? }
struct Ed2A4: Ed2Y4 { func g(_ x: Int) { } }
protocol Ed2X5 { associatedtype E = Bool; associatedtype B }
protocol Ed2Y5: Ed2X5 where B: Equatable { associatedtype E = Int? }
struct Ed2A5: Ed2Y5 { typealias B = Int }
protocol Ed2X6 { associatedtype E = Bool; associatedtype B = Int }
protocol Ed2Y6: Ed2X6 where B: Equatable { associatedtype E = Int? }
struct Ed2A6: Ed2Y6 { }
protocol Ed2X7 { associatedtype E = Bool; associatedtype B; func g(_ x: B) }
protocol Ed2Y7: Ed2X7 { associatedtype E = Int?; associatedtype A where A == B }
struct Ed2A7: Ed2Y7 { func g(_ x: Int) { } }
protocol Ed2X8 { associatedtype E = Bool; associatedtype B; func g(_ x: B) }
protocol Ed2Y8: Ed2X8 { associatedtype E = Int?; associatedtype B: Equatable }
protocol Ed2X9 { associatedtype E = Bool; associatedtype B; func g(_ x: B) }
protocol Ed2Y9: Ed2X9 where B: Equatable { associatedtype C; associatedtype E = Int?; func f(_ x: C) }
protocol Ed2Z9: Ed2Y9 { associatedtype E = String }
struct Ed2A9: Ed2Z9 { func g(_ x: Int) { }; func f(_ x: Int) { } }
struct Ed2B9: Ed2Y9 { func g(_ x: Int) { }; func f(_ x: Int) { } }
protocol Ed2Xa { associatedtype E = Bool; associatedtype B; associatedtype D; func g(_ x: B); func h(_ x: D) }
protocol Ed2Ya: Ed2Xa where B: Equatable { associatedtype E = Int? }
struct Ed2Aa: Ed2Ya { func g(_ x: Int) { }; func h(_ x: Int) { } }
struct Ed2Ba: Ed2Ya { func g(_ x: Int) { }; func h(_ x: Int) { }; typealias B = Int }
struct Ed2Ca: Ed2Ya { func g(_ x: Int) { }; func h(_ x: Int) { }; typealias D = Int }

protocol Ed3P { associatedtype E = Bool }
protocol Ed3Q { associatedtype E = Int }
struct Ed3A1: Ed3P, Ed3Q { }
struct Ed3A2: Ed3Q, Ed3P { }
struct Ed3A3 { }
extension Ed3A3: Ed3Q { }
extension Ed3A3: Ed3P { }
struct Ed3A4: Ed3P { }
extension Ed3A4: Ed3Q { }
extension Ed3A5: Ed3Q { }
struct Ed3A5: Ed3P { }
protocol Ed3P2 { associatedtype E; func ed3_f(_ x: E) }
struct Ed3A6: Ed3P2, Ed3Q { func ed3_f(_ x: String) { } }
protocol Ed3P3 { associatedtype E = Bool; associatedtype F = E }
struct Ed3A8: Ed3P3, Ed3Q { }
struct Ed3A9: Ed3Q, Ed3P3 { }
protocol Ed3Q4: Hashable { associatedtype E: Hashable = Int }
struct Ed3NH { }
protocol Ed3P4 { associatedtype E = Ed3NH }
struct Ed3B2: Ed3Q4, Ed3P4 { }
struct Ed3B3<T>: Ed3P, Ed3Q { }
struct Ed3B4<T> { }
extension Ed3B4: Ed3P { }
extension Ed3B4: Ed3Q where T == Int { }
extension Ed3B4 { func ed3_f() -> E { fatalError() } }
struct Ed3B5: Ed3P, Ed3Q { typealias E = Int; var e: E }
struct Ed3B6: Ed3Q, Ed3P { typealias E = String; var e: E }
func ed3_f<T: Ed3Q>(_ x: T) -> T.E { fatalError() }
func ed3_g() { let x = ed3_f(Ed3A1()); _ = x }
struct Ed3B7: Ed3P, Ed3Q { }

struct En1ES<Base: Sequence> { var _base: Base; init(_ b: Base) { _base = b } }
extension En1ES {
  struct Iterator { var _base: Base.Iterator; var _count = 0 }
}
extension En1ES.Iterator: IteratorProtocol, Sequence {
  typealias Element = (offset: Int, element: Base.Element)
  mutating func next() -> Element? { fatalError() }
}
extension En1ES: Sequence {
  func makeIterator() -> Iterator { fatalError() }
}
extension En1ES: Collection where Base: Collection {
  struct Index { let base: Base.Index; let offset: Int }
  var startIndex: Index { fatalError() }
  var endIndex: Index { fatalError() }
  var count: Int { _base.count }
  var isEmpty: Bool { _base.isEmpty }
  func index(after index: Index) -> Index { fatalError() }
  func index(_ i: Index, offsetBy distance: Int) -> Index { fatalError() }
  func distance(from start: Index, to end: Index) -> Int { fatalError() }
  subscript(_ position: Index) -> Element { fatalError() }
}
extension En1ES.Index: Comparable where Base: Collection {
  static func ==(lhs: Self, rhs: Self) -> Bool { return lhs.base == rhs.base }
  static func <(lhs: Self, rhs: Self) -> Bool { return lhs.base < rhs.base }
}

// What an opaque type says.
struct AyL1: Sequence { func makeIterator() -> some IteratorProtocol<Int> { [1].makeIterator() } }
struct AyL2: Sequence { typealias Element = Int; func makeIterator() -> some IteratorProtocol<Int> { [1].makeIterator() } }
struct AyL3: Sequence { func makeIterator() -> some IteratorProtocol { [1].makeIterator() } }
protocol AyP { associatedtype A; associatedtype B where B == A; func a() -> A }
protocol AyQ { associatedtype I: AyR; associatedtype E where E == I.E; func i() -> I }
protocol AyR<E> { associatedtype E; func e() -> E }
struct AyR1: AyR { func e() -> Int { 1 } }
struct AyM1: AyQ { func i() -> some AyR<Int> { AyR1() } }
struct AyM2: AyQ { func i() -> some AyR { AyR1() } }
struct AyM3<T>: AyQ { let t: T; func i() -> some AyR<T> { AyR2(t: t) } }
struct AyR2<T>: AyR { let t: T; func e() -> T { t } }
struct AyM4: AyQ { var x: Int; func i() -> some AyR<[Int]> { AyR2(t: [x]) } }

// Associated types that are only inherited: the one that a member names is inferred first.
protocol NamedPlain { associatedtype N }
protocol NamedValue { associatedtype N; static func value(_ x: Self) -> N }
protocol NamedOther { associatedtype N }
protocol NamedLast: NamedPlain, NamedValue { func use(_ a: [N]) }
struct NamedLast1: NamedLast { static func value(_ x: NamedLast1) -> String { "" }; func use(_ a: [String]) { } }
protocol NamedNested: NamedValue { }
protocol NamedInner: NamedPlain, NamedNested { func use(_ a: N) }
struct NamedInner1<T>: NamedInner { static func value(_ x: Self) -> T { fatalError() }; func use(_ a: T) { } }
protocol NamedAlias: NamedPlain, NamedOther, NamedValue { typealias L = [N]; func use(_ a: L) }
final class NamedAlias1: NamedAlias { static func value(_ x: NamedAlias1) -> Int { 1 }; func use(_ a: [Int]) { } }
protocol NamedAValue { associatedtype N; static func value(_ x: Self) -> N }
protocol NamedWhere: NamedPlain, NamedAValue where N: Equatable { }
struct NamedWhere1: NamedWhere { static func value(_ x: NamedWhere1) -> String { "" } }
protocol NamedSelf: NamedPlain, NamedAValue { func use(_ a: [Self.N]) }
struct NamedSelf1 { }
extension NamedSelf1: NamedSelf { static func value(_ x: NamedSelf1) -> String { "" }; func use(_ a: [String]) { } }
func namedUse(_ a: NamedLast1.N, _ b: NamedInner1<Int>.N, _ c: NamedAlias1.N, _ d: NamedWhere1.N, _ e: NamedSelf1.N) { }
protocol OrderC1 { associatedtype A }
protocol OrderH1: OrderC1 { associatedtype A; func va() -> A }
protocol OrderZ1: OrderC1, OrderH1 where A: Hashable { }
struct OrderT1: OrderZ1 { func va() -> String { fatalError() } }
protocol OrderC2 { associatedtype A }
protocol OrderH2: OrderC2 { associatedtype A; func va() -> A }
protocol OrderZ2: OrderC2, OrderH2 { func ua(_ x: [Self.A]) }
struct OrderT2: OrderZ2 { func va() -> String { fatalError() }; func ua(_ x: [String]) { } }
protocol OrderC3 { associatedtype A; func va() -> A }
protocol OrderH3: OrderC3 { associatedtype A }
protocol OrderZ3: OrderC3, OrderH3 { }
struct OrderT3: OrderZ3 { func va() -> String { fatalError() } }
protocol OrderC5 { associatedtype A; func va() -> A }
protocol OrderH5: OrderC5 { associatedtype A }
protocol OrderZ5: OrderH5 { }
struct OrderT5: OrderC5, OrderZ5 { func va() -> String { fatalError() } }
protocol OrderG6 { associatedtype A }
protocol OrderF6: OrderG6 { associatedtype A; func va() -> A }
protocol OrderB6: OrderG6 { associatedtype A; associatedtype B; func vb() -> B }
protocol OrderZ6: OrderF6, OrderB6 { func ua(_ x: A?) }
struct OrderT6: OrderZ6 { func ua(_ x: String?) { }; func va() -> String { fatalError() }; func vb() -> Bool { fatalError() } }
protocol OrderC7 { associatedtype A }
protocol OrderE7 { associatedtype A; func va() -> A; associatedtype B; func vb() -> B }
protocol OrderZ7: OrderC7, OrderE7 { func ub(_ x: B?) }
struct OrderT7: OrderZ7 { func vb() -> Int { fatalError() }; func ub(_ x: Int?) { }; func va() -> String { fatalError() } }
protocol OrderP11 where A == String { associatedtype A }
protocol OrderZ11: OrderP11 { associatedtype A; func ua(_ x: A) }
struct OrderT11: OrderZ11 { func ua(_ x: String) { } }
protocol OrderF13 where A == B { associatedtype A; func va() -> A; associatedtype B }
protocol OrderZ13: OrderF13 { associatedtype B }
struct OrderT13: OrderZ13 { func va() -> String { fatalError() } }
protocol OrderA20 { associatedtype B = String }
protocol OrderF20 { associatedtype A; associatedtype B; func vb() -> B }
protocol OrderZ20: OrderF20, OrderA20 { func ua(_ x: A); associatedtype A }
struct OrderT20: OrderZ20 { func vb() -> String { "" }; func ua(_ x: Bool) { } }
protocol OrderC21 { associatedtype A }
protocol OrderD21 where A == B { associatedtype A; associatedtype B }
protocol OrderZ21: OrderD21, OrderC21 { associatedtype B; func ub(_ x: B) }
struct OrderT21: OrderZ21 { func ub(_ x: Bool) { } }
