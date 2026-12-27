infix operator +++
protocol P1_56x { associatedtype B = Int?; func g00<T: Equatable>(_ x: T, _ y: [String: Self]) -> T; func f01(a: Int, b: [Int]) }
protocol P1_56y: P1_56x { associatedtype E: P1_56x; func f10(_ x: (E, Int)) -> [E]; var v11: (B, Int) { get }; func f12(_ x: (Int, Int)) -> E }
extension P1_56y where E == String { func g00<T: Equatable>(_ x: T, _ y: [String: Self]) -> T { fatalError() } }  // ! no type for 'A.E' can satisfy both 'A.E == Swift.String' and 'A.E : P1_56x' | no type for 'A.E' can satisfy both 'A.E == Swift.String' and 'A.E : P1_56x'
struct T1_56a: P1_56x { func f01(a: Int, b: [Int]) { fatalError() }; func g00<T: Equatable>(_ x: T, _ y: [String: Self]) -> T { fatalError() } }
protocol P1_82x { var v00: String? { get } }
protocol P1_82y where B == Int { associatedtype B: P1_82x; associatedtype E: Hashable = Bool; func f10(_ x: B) -> E?; func g11<T: Comparable>(_ x: T, _ y: E) -> T }  // ! no type for 'A.B' can satisfy both 'A.B == Swift.Int' and 'A.B : P1_82x'
struct T1_82a: P1_82y { func g11<T: Comparable>(_ x: T, _ y: Int) -> T { fatalError() }; typealias B = Int; func f10(_ x: Int) -> Int? { fatalError() } }  // ? type 'T1_82a' does not conform to protocol 'P1_82y'
final class T1_82b: P1_82y { func g11<T: Comparable>(_ x: T, _ y: String) -> T { fatalError() }; func g11<T: Comparable>(_ x: T, _ y: Int) -> T { fatalError() }; func f10(_ x: Int) -> Int? { fatalError() } }  // ? type 'T1_82b' does not conform to protocol 'P1_82y'
protocol P1_97x { func g00<T: Hashable>(_ x: T, _ y: String) -> T; subscript(i01 i: String?) -> Self { get } }
protocol P1_97y: P1_97x { associatedtype A: Equatable; func g10<T: Equatable>(_ x: T, _ y: A) -> T; static func s11(_ x: A) -> A; var v12: [String: A] { get set } }
final class T1_97a {  }
extension T1_97a: P1_97x { subscript(i01 i: String?) -> Self { fatalError() }; func g00<T: Hashable>(_ x: T, _ y: String) -> T { fatalError() } }
struct T1_97b<T> { static func s11(_ x: Int) -> Int { fatalError() }; func g10<T: Equatable>(_ x: T, _ y: Int) -> T { fatalError() }; subscript(i01 i: String?) -> Self { fatalError() }; var v12: [String: Int] { get { fatalError() } set { } } }
extension T1_97b: P1_97y where T: Hashable { func g00<T: Hashable>(_ x: T, _ y: String) -> T { fatalError() } }  // ! conditional conformance of type 'inference.T1_97b<A>' to protocol 'P1_97y' does not imply conformance to inherited protocol 'P1_97x'
protocol P3_71x { associatedtype B; subscript(i00 i: B?) -> Int { get }; func f01(_ x: @escaping (Int) -> Int) -> Self? }
protocol P3_71y<A>: P3_71x { associatedtype A; var v10: (B) -> Int { get } }
extension P3_71y { var v10: (B) -> Int { fatalError() } }
protocol P3_71z: P3_71x { associatedtype A: P3_71x where A == Int; associatedtype E: Equatable; var v20: Int { get }; mutating func m21(_ x: B) -> [String: Int] }  // ! no type for 'A.A' can satisfy both 'A.A == Swift.Int' and 'A.A : P3_71x' | no type for 'A.A' can satisfy both 'A.A == Swift.Int' and 'A.A : P3_71x'
struct T3_71a: P3_71x { subscript(i00 i: Int?) -> Int { fatalError() }; typealias B = Int; func f01(_ x: @escaping (Int) -> Int) -> Self? { fatalError() }; subscript(i00 i: Bool?) -> Int { fatalError() } }
final class T3_71b<T> {  }
extension T3_71b: P3_71y where T: Comparable { func f01(_ x: @escaping (Int) -> Int) -> Self? { fatalError() }; subscript(i00 i: (Int, String)?) -> Int { fatalError() }; typealias A = [Int]; subscript(i00 i: [String: Int]?) -> Int { fatalError() }; var v10: ((Int, String)) -> Int { fatalError() }; typealias B = (Int, String) }  // ! conditional conformance of type 'inference.T3_71b<A>' to protocol 'P3_71y' does not imply conformance to inherited protocol 'P3_71x'
protocol P4_18x { associatedtype A; func f00(a: A, b: (A, Int)); func f01(_ x: A) -> Int; mutating func m02(_ x: [String: Int]) -> Self }
extension P4_18x { mutating func m02(_ x: [String: Int]) -> Self { fatalError() } }
protocol P4_18y: P4_18x { func f10(a: A, b: Self?) }
extension P4_18y { func f10(a: A, b: Self?) { fatalError() } }
struct T4_18a<T> { func f01(_ x: Int) -> Int { fatalError() }; func f00(a: Int, b: (Int, Int)) { fatalError() } }
extension T4_18a: P4_18y where T: Comparable { mutating func m02(_ x: [String: Int]) -> Self { fatalError() } }  // ! conditional conformance of type 'inference.T4_18a<A>' to protocol 'P4_18y' does not imply conformance to inherited protocol 'P4_18x'
protocol P4_61x { associatedtype E; var v00: [String: Self] { get }; func g01<T: Hashable>(_ x: T, _ y: E) -> T }
extension P4_61x { var v00: [String: Self] { fatalError() } }
protocol P4_61y<B> where B == Int { associatedtype B: P4_61x; func t10() throws -> Int; init(n11: @escaping (Self) -> Int) }  // ! no type for 'A.B' can satisfy both 'A.B == Swift.Int' and 'A.B : P4_61x'
extension P4_61y where B: Collection { func t10() throws -> Int { fatalError() } }  // ! no type for 'A.B' can satisfy both 'A.B == Swift.Int' and 'A.B : Collection'
struct T4_61a<T, U>: P4_61y { func t10() throws -> Int { fatalError() }; init(n11: @escaping (Self) -> Int) { fatalError() } }  // ? type 'T4_61a<T, U>' does not conform to protocol 'P4_61y'
struct T4_61b: P4_61x { func g01<T: Hashable>(_ x: T, _ y: Bool) -> T { fatalError() }; var v00: [String: Self] { fatalError() } }
protocol P4_68x { associatedtype E: Equatable; func f00(_ x: (E, Int)) -> [E] }
extension P4_68x where E: Equatable { func f00(_ x: (E, Int)) -> [E] { fatalError() } }
protocol P4_68y { associatedtype E: Equatable = [String: Int]; var v10: (E) -> Int { get }; var v11: (Int) -> Int { get } }
protocol P4_68z: P4_68y { associatedtype B = Int?; func f20(_ x: Int) -> B; func f21(a: E?, b: @escaping (Self) -> Int) }
extension P4_68z where E == String { var v11: (Int) -> Int { fatalError() } }
class T4_68a: P4_68x { func f00(_ x: (Int?, Int)) -> [Int?] { fatalError() } }
struct T4_68b<T, U> { var v11: (Int) -> Int { fatalError() } }
extension T4_68b: P4_68z where T: Hashable { typealias E = T; func f21(a: T?, b: @escaping (Self) -> Int) { fatalError() }; func f20(_ x: Int) -> Int { fatalError() }; typealias B = Int; var v10: (T) -> Int { fatalError() } }  // ! conditional conformance of type 'inference.T4_68b<A, B>' to protocol 'P4_68z' does not imply conformance to inherited protocol 'P4_68y'
protocol P5_54x { associatedtype B: Equatable = [Int]; func f00(_ x: Int) -> [Int]; func g01<T: Comparable>(_ x: T, _ y: [String: B]) -> T }
extension P5_54x { func f00(_ x: Int) -> [Int] { fatalError() } }
extension P5_54x where B == String { func g01<T: Comparable>(_ x: T, _ y: [String: B]) -> T { fatalError() } }
struct T5_54a<T, U: Equatable>: P5_54x {  }  // ! type 'inference.T5_54a<A, B>' does not conform to protocol 'P5_54x': nothing witnesses 'g01(_:_:)'
struct T5_54b<T>: P5_54x { func f00(_ x: Int) -> [Int] { fatalError() }; typealias B = Int; func g01<T: Comparable>(_ x: T, _ y: [String: Int]) -> T { fatalError() } }
protocol P6_22x { func t00() throws -> Int; func f01(_ x: Self) -> Self }
extension P6_22x { func t00() throws -> Int { fatalError() } }
extension P6_22x { func f01(_ x: Self) -> Self { fatalError() } }
protocol P6_22y: P6_22x { func f10(_ x: (Self, Int)) -> (Int) -> Int; subscript(i11 i: Self) -> [String] { get }; var v12: Self? { get set } }
extension P6_22y { func f10(_ x: (Self, Int)) -> (Int) -> Int { fatalError() } }
extension P6_22y { var v12: Self? { get { fatalError() } set { } } }
extension P6_22y { func f01(_ x: Self) -> Self { fatalError() } }
protocol P6_22z: P6_22y { var v20: [String] { get }; func g21<T: Comparable>(_ x: T, _ y: String?) -> T }
extension P6_22z { func g21<T: Comparable>(_ x: T, _ y: String?) -> T { fatalError() } }
extension P6_22z { var v12: Self? { get { fatalError() } set { } } }
struct T6_22a: P6_22x { func t00() throws -> Int { fatalError() }; func f01(_ x: Self) -> Self { fatalError() } }
enum T6_22b: P6_22x { func f01(_ x: Self) -> Self { fatalError() } }
enum T6_22c<T: Equatable, U: Equatable> { subscript(i11 i: Self) -> [String] { fatalError() }; func g21<T: Comparable>(_ x: T, _ y: String?) -> T { fatalError() }; func t00() throws -> Int { fatalError() } }
extension T6_22c: P6_22z where T: Hashable { func f10(_ x: (Self, Int)) -> (Int) -> Int { fatalError() }; var v20: [String] { fatalError() } }  // ! conditional conformance of type 'inference.T6_22c<A, B>' to protocol 'P6_22z' does not imply conformance to inherited protocol 'P6_22x' | conditional conformance of type 'inference.T6_22c<A, B>' to protocol 'P6_22z' does not imply conformance to inherited protocol 'P6_22y'
protocol P6_23x { var v00: [String] { get } }
protocol P6_23y: P6_23x { func f10(_ x: Self) -> Self; func f11(a: [Int], b: Self); func f12(_ x: String) -> String }
protocol P6_23z { associatedtype E: P6_23x = Int where E == Int; associatedtype A; func f20(_ x: Int) -> Int; func g21<T: Hashable>(_ x: T, _ y: [String: A]) -> T }  // ! no type for 'A.E' can satisfy both 'A.E == Swift.Int' and 'A.E : P6_23x' | no type for 'A.E' can satisfy both 'A.E == Swift.Int' and 'A.E : P6_23x'
struct T6_23a { var v00: [String] { fatalError() } }
extension T6_23a: P6_23x {  }
struct T6_23b: P6_23x { var v00: [String] { fatalError() } }
protocol P6_66x { associatedtype A where A == Int; func g00<T: Comparable>(_ x: T, _ y: @escaping (A) -> Int) -> T; static func s01(_ x: (Self, Int)) -> [String: Int]; var v02: [String: Self] { get set } }
extension P6_66x where A == Int { static func s01(_ x: (Self, Int)) -> [String: Int] { fatalError() } }
extension P6_66x where A == Int { var v02: [String: Self] { get { fatalError() } set { } } }
protocol P6_66y: P6_66x { associatedtype A: Hashable = Int; var v10: Int { get }; static func s11(_ x: (Self, Int)) -> Self; var v12: (A, Int) { get set } }
extension P6_66y { var v02: [String: Self] { get { fatalError() } set { } } }
final class T6_66a<T>: P6_66y { func g00<T: Comparable>(_ x: T, _ y: @escaping (Int) -> Int) -> T { fatalError() }; static func s11(_ x: (Self, Int)) -> Self { fatalError() }; var v10: Int { fatalError() }; typealias A = Int; var v12: (Int, Int) { get { fatalError() } set { } } }  // ! type 'inference.T6_66a<A>' does not conform to protocol 'P6_66y': nothing witnesses 's11(_:)'
protocol P8_80x { associatedtype A: Hashable; func t00() throws -> [String: Self]; func g01<T: Equatable>(_ x: T, _ y: Int) -> T; func f02(a: A?, b: [Int]); mutating func m03(_ x: Self) -> [Int] }
extension P8_80x { func g01<T: Equatable>(_ x: T, _ y: Int) -> T { fatalError() } }
class T8_80a<T> {  }
extension T8_80a: P8_80x where T: Hashable { func m03(_ x: T8_80a<T>) -> [Int] { fatalError() }; func g01<T: Equatable>(_ x: T, _ y: Int) -> T { fatalError() }; func f02(a: Int?, b: [Int]) { fatalError() }; func t00() throws -> [String: T8_80a<T>] { fatalError() } }  // ! protocol 'P8_80x' requirement 't00()' cannot be satisfied by a non-final class ('T8_80a') because it uses 'Self' in a non-parameter, non-result type position
struct T8_80b<T>: P8_80x { func g01<T: Equatable>(_ x: T, _ y: Int) -> T { fatalError() }; func t00() throws -> [String: Self] { fatalError() }; typealias A = Int; mutating func m03(_ x: Self) -> [Int] { fatalError() }; func f02(a: Int?, b: [Int]) { fatalError() } }
protocol P9_108x { associatedtype E; func g00<T: Equatable>(_ x: T, _ y: (E, Int)) -> T; var v01: (Self, Int) { get set } }
protocol P9_108y: P9_108x where Self.E: Comparable { associatedtype E; func g10<T: Hashable>(_ x: T, _ y: E) -> T; mutating func m11(_ x: E) -> Int }
protocol P9_108z { associatedtype E: P9_108y; var v20: [String: Self] { get } }
extension P9_108z where E == String { var v20: [String: Self] { fatalError() } }  // ! no type for 'A.E' can satisfy both 'A.E == Swift.String' and 'A.E : P9_108y'
enum T9_108a: P9_108x { var v01: (Self, Int) { get { fatalError() } set { } }; func g00<T: Equatable>(_ x: T, _ y: (Int, Int)) -> T { fatalError() }; typealias E = Int }
protocol P10_24x { var v00: Int? { get set } }
protocol P10_24y: P10_24x { subscript(i10 i: [String: Int]) -> Int { get }; static func +++ (a: Self, b: Self) -> Int }
extension P10_24y { static func +++ (a: Self, b: Self) -> Int { fatalError() } }
struct T10_24a: P10_24y { static func +++ (a: Self, b: Self) -> Int { fatalError() }; var v00: Int? { get { fatalError() } set { } }; subscript(i10 i: [String: Int]) -> Int { fatalError() } }
final class T10_24b<T: Equatable> {  }
extension T10_24b: P10_24y where T: Hashable { var v00: Int? { get { fatalError() } set { } }; subscript(i10 i: [String: Int]) -> Int { fatalError() } }  // ! conditional conformance of type 'inference.T10_24b<A>' to protocol 'P10_24y' does not imply conformance to inherited protocol 'P10_24x'
protocol P10_32x { associatedtype E; var v00: E? { get set }; func f01(a: [String: Self], b: [E]) }
extension P10_32x { func f01(a: [String: Self], b: [E]) { fatalError() } }
protocol P10_32y: P10_32x { subscript(i10 i: Int) -> Int { get } }
extension P10_32y { func f01(a: [String: Self], b: [E]) { fatalError() } }
protocol P10_32z<A>: P10_32x { associatedtype A; func f20(a: Self?, b: Int); var v21: A { get set }; func f22(_ x: E?) -> (E, Int); static func +++ (a: Self, b: Self) -> A? }
extension P10_32z { func f01(a: [String: Self], b: [E]) { fatalError() } }
enum T10_32a<T: Equatable> { var v00: String? { get { fatalError() } set { } }; subscript(i10 i: Int) -> Int { fatalError() } }
extension T10_32a: P10_32y where T: Hashable {  }  // ! conditional conformance of type 'inference.T10_32a<A>' to protocol 'P10_32y' does not imply conformance to inherited protocol 'P10_32x'
struct T10_32b<T, U: Equatable> { var v21: [U] { get { fatalError() } set { } }; func f01(a: [String: Self], b: [T]) { fatalError() }; func f20(a: Self?, b: Int) { fatalError() } }
extension T10_32b: P10_32z { var v00: T? { get { fatalError() } set { } }; typealias E = T; static func +++ (a: Self, b: Self) -> [U]? { fatalError() }; func f22(_ x: T?) -> (T, Int) { fatalError() } }
protocol P10_95x { associatedtype B; static func s00(_ x: [B]) -> Int; mutating func m01(_ x: Int) -> Int? }
extension P10_95x where B == Int { static func s00(_ x: [B]) -> Int { fatalError() } }
extension P10_95x where B == Int { mutating func m01(_ x: Int) -> Int? { fatalError() } }
class T10_95a<T: Equatable> { func m01(_ x: Int) -> Int? { fatalError() }; typealias B = Int }
extension T10_95a: P10_95x { static func s00(_ x: [Int]) -> Int { fatalError() } }
struct T10_95b: P10_95x {  }  // ! type 'inference.T10_95b' does not conform to protocol 'P10_95x': can't infer 'B' | type 'inference.T10_95b' does not conform to protocol 'P10_95x': nothing witnesses 'm01(_:)' | type 'inference.T10_95b' does not conform to protocol 'P10_95x': nothing witnesses 's00(_:)'
protocol P11_35x { associatedtype E: Equatable = Int?; func f00(_ x: Self) -> Int; mutating func m01(_ x: @escaping (Self) -> Int) -> Self?; init(n02: Self); func f03(a: [String: Int], b: (Int, Int)) }
extension P11_35x { mutating func m01(_ x: @escaping (Self) -> Int) -> Self? { fatalError() } }
protocol P11_35y<B>: P11_35x { associatedtype B = Int?; associatedtype E: Equatable; func f10(_ x: [String: Int]) -> B; var v11: [String: B] { get set }; static func s12(_ x: Self) -> (Int) -> Int }
extension P11_35y { mutating func m01(_ x: @escaping (Self) -> Int) -> Self? { fatalError() } }
enum T11_35a<T> { var v11: [String: Int] { get { fatalError() } set { } } }
extension T11_35a: P11_35y where T: Hashable { typealias E = Int; static func s12(_ x: Self) -> (Int) -> Int { fatalError() }; func f10(_ x: [String: Int]) -> Int { fatalError() }; mutating func m01(_ x: @escaping (Self) -> Int) -> Self? { fatalError() }; init(n02: Self) { fatalError() }; var v11: [String: Bool] { get { fatalError() } set { } }; func f00(_ x: Self) -> Int { fatalError() }; func f03(a: [String: Int], b: (Int, Int)) { fatalError() } }  // ! conditional conformance of type 'inference.T11_35a<A>' to protocol 'P11_35y' does not imply conformance to inherited protocol 'P11_35x'
enum T11_35b { typealias E = Int; init(n02: Self) { fatalError() }; func f03(a: [String: Int], b: (Int, Int)) { fatalError() }; func f00(_ x: Self) -> Int { fatalError() } }
extension T11_35b: P11_35x {  }
protocol P11_75x { associatedtype A: Hashable where A == Int; static func +++ (a: Self, b: Self) -> Int?; var v01: (Int, Int) { get }; subscript(i02 i: (Self) -> Int) -> Int { get } }
extension P11_75x { static func +++ (a: Self, b: Self) -> Int? { fatalError() } }
protocol P11_75y: P11_75x { associatedtype A; init(n10: (Self, Int)); func f11(a: [Int], b: A) }
enum T11_75a<T> { func f11(a: [Int], b: Int) { fatalError() }; static func +++ (a: Self, b: Self) -> Int? { fatalError() }; init(n10: (Self, Int)) { fatalError() }; func f11(a: [Int], b: T) { fatalError() }; subscript(i02 i: (Self) -> Int) -> Int { fatalError() }; var v01: (Int, Int) { fatalError() } }
extension T11_75a: P11_75y where T: Hashable {  }  // ! conditional conformance of type 'inference.T11_75a<A>' to protocol 'P11_75y' does not imply conformance to inherited protocol 'P11_75x'
struct T11_75b { var v01: (Int, Int) { fatalError() } }
extension T11_75b: P11_75x { static func +++ (a: Self, b: Self) -> Int? { fatalError() }; subscript(i02 i: (Self) -> Int) -> Int { fatalError() } }
protocol P11_77x<A> { associatedtype A; func g00<T: Equatable>(_ x: T, _ y: Self?) -> T; var v01: A { get set } }
extension P11_77x { var v01: A { get { fatalError() } set { } } }
protocol P11_77y where Self.B: Comparable { associatedtype B; var v10: Int { get }; mutating func m11(_ x: B) -> Self }
protocol P11_77z: P11_77x { associatedtype A; var v20: (A) -> Int { get set }; func f21(_ x: [Self]) -> [A] }
extension P11_77z where A: Collection { var v20: (A) -> Int { get { fatalError() } set { } } }
extension P11_77z where A == String { func f21(_ x: [Self]) -> [A] { fatalError() } }
class T11_77a: P11_77z { var v01: Int { get { fatalError() } set { } }; func g00<T: Equatable>(_ x: T, _ y: T11_77a?) -> T { fatalError() } }  // ! type 'inference.T11_77a' does not conform to protocol 'P11_77x': nothing witnesses 'v01' | type 'inference.T11_77a' does not conform to protocol 'P11_77z': can't infer 'A' | type 'inference.T11_77a' does not conform to protocol 'P11_77z': nothing witnesses 'f21(_:)' | type 'inference.T11_77a' does not conform to protocol 'P11_77z': nothing witnesses 'v20'
final class T11_77b { var v10: Int { fatalError() }; func m11(_ x: Int) -> Self { fatalError() } }
extension T11_77b: P11_77y {  }
protocol P12_29x { func t00() throws -> (String, Int); func f01(a: [Int], b: (String, Int)) }
protocol P12_29y: P12_29x { associatedtype B; static func +++ (a: Self, b: Self) -> B; var v11: [String: Int] { get } }
extension P12_29y where B: Collection { var v11: [String: Int] { fatalError() } }
protocol P12_29z<B>: P12_29x { associatedtype B; var v20: B { get }; mutating func m21(_ x: B) -> [B] }
extension P12_29z where B: Collection { mutating func m21(_ x: B) -> [B] { fatalError() } }
extension P12_29z { func t00() throws -> (String, Int) { fatalError() } }
struct T12_29a { func t00() throws -> (String, Int) { fatalError() }; func f01(a: [Int], b: (String, Int)) { fatalError() } }
extension T12_29a: P12_29x {  }
struct T12_29b<T> { mutating func m21(_ x: Int) -> [Int] { fatalError() } }
extension T12_29b: P12_29z where T: Comparable { func f01(a: [Int], b: (String, Int)) { fatalError() }; var v20: Int { fatalError() } }  // ! conditional conformance of type 'inference.T12_29b<A>' to protocol 'P12_29z' does not imply conformance to inherited protocol 'P12_29x'
protocol P12_37x { func f00(_ x: @escaping (String) -> Int) -> (Self, Int); func f01(_ x: String) -> [String: Self] }
extension P12_37x { func f01(_ x: String) -> [String: Self] { fatalError() } }
protocol P12_37y: P12_37x { func f10(_ x: [String: Self]) -> Int; var v11: (String, Int) { get } }
extension P12_37y { func f10(_ x: [String: Self]) -> Int { fatalError() } }
extension P12_37y { func f00(_ x: @escaping (String) -> Int) -> (Self, Int) { fatalError() } }
enum T12_37a<T, U> { func f01(_ x: String) -> [String: Self] { fatalError() }; var v11: (String, Int) { fatalError() } }
extension T12_37a: P12_37y where T: Hashable { func f10(_ x: [String: Self]) -> Int { fatalError() } }  // ! conditional conformance of type 'inference.T12_37a<A, B>' to protocol 'P12_37y' does not imply conformance to inherited protocol 'P12_37x'
struct T12_37b: P12_37x { func f00(_ x: @escaping (String) -> Int) -> (Self, Int) { fatalError() } }
protocol P12_50x { func f00(_ x: Self?) -> Self? }
extension P12_50x { func f00(_ x: Self?) -> Self? { fatalError() } }
protocol P12_50y: P12_50x { associatedtype A = Bool; init(n10: (A, Int)) }
struct T12_50a<T> {  }
extension T12_50a: P12_50y where T: Comparable { func f00(_ x: Self?) -> Self? { fatalError() }; init(n10: (Bool, Int)) { fatalError() } }  // ! conditional conformance of type 'inference.T12_50a<A>' to protocol 'P12_50y' does not imply conformance to inherited protocol 'P12_50x'
enum T12_50b<T, U>: P12_50x {  }
protocol P12_79x { var v00: (Self) -> Int { get } }
protocol P12_79y: P12_79x { associatedtype B; mutating func m10(_ x: @escaping (Self) -> Int) -> B }
protocol P12_79z { associatedtype A: P12_79y; func g20<T: Comparable>(_ x: T, _ y: A) -> T; static func +++ (a: Self, b: Self) -> Int; var v22: Self { get }; func f23(a: Int?, b: Int) }
extension P12_79z where A == String { static func +++ (a: Self, b: Self) -> Int { fatalError() } }  // ! no type for 'A.A' can satisfy both 'A.A == Swift.String' and 'A.A : P12_79y'
extension P12_79z { var v22: Self { fatalError() } }
extension P12_79z where A == Int { func f23(a: Int?, b: Int) { fatalError() } }  // ! no type for 'A.A' can satisfy both 'A.A == Swift.Int' and 'A.A : P12_79y'
class T12_79a { var v00: (T12_79a) -> Int { fatalError() } }
extension T12_79a: P12_79x {  }
struct T12_79b {  }
extension T12_79b: P12_79x { var v00: (Self) -> Int { fatalError() } }
protocol P12_97x { func f00(_ x: [Int]) -> String }
protocol P12_97y where A == E { associatedtype E: P12_97x = Bool; associatedtype A where A == Int; func f10(_ x: E) -> E; func f11(a: Self, b: Self) }  // ! no type for 'A.A' can satisfy both 'A.A == Swift.Int' and 'A.A : P12_97x' | no type for 'A.E' can satisfy both 'A.E == Swift.Int' and 'A.E : P12_97x'
extension P12_97y { func f11(a: Self, b: Self) { fatalError() } }
protocol P12_97z: P12_97x { mutating func m20(_ x: String) -> String; func f21(_ x: @escaping (Int) -> Int) -> Self; func f22(_ x: Self) -> Self; static func +++ (a: Self, b: Self) -> Self }
extension P12_97z { func f00(_ x: [Int]) -> String { fatalError() } }
struct T12_97a { mutating func m20(_ x: String) -> String { fatalError() }; static func +++ (a: Self, b: Self) -> Self { fatalError() }; func f00(_ x: [Int]) -> String { fatalError() }; func f21(_ x: @escaping (Int) -> Int) -> Self { fatalError() } }
extension T12_97a: P12_97z { func f22(_ x: Self) -> Self { fatalError() } }
struct T12_97b<T: Equatable, U>: P12_97y { func f10(_ x: Int) -> Int { fatalError() } }  // ? type 'T12_97b<T, U>' does not conform to protocol 'P12_97y'
protocol P12_116x<B> { associatedtype B = Bool; func g00<T: Comparable>(_ x: T, _ y: Self?) -> T; func t01() throws -> [Int]; func f02(_ x: B) -> B; func t03() throws -> [Self] }
extension P12_116x { func t03() throws -> [Self] { fatalError() } }
protocol P12_116y<B>: P12_116x where B == Int { associatedtype B: Hashable = String; func f10(a: B, b: Int); var v11: [Self] { get }; func f12(_ x: Self) -> [String: Int] }
extension P12_116y where B == Int { func f10(a: B, b: Int) { fatalError() } }
extension P12_116y { func f02(_ x: B) -> B { fatalError() } }
enum T12_116a<T> {  }
extension T12_116a: P12_116y where T: Comparable { var v11: [Self] { fatalError() }; func t03() throws -> [Self] { fatalError() }; func f12(_ x: Self) -> [String: Int] { fatalError() }; func f10(a: Int, b: Int) { fatalError() }; func f02(_ x: Int) -> Int { fatalError() }; func g00<T: Comparable>(_ x: T, _ y: Self?) -> T { fatalError() }; func t01() throws -> [Int] { fatalError() } }  // ! conditional conformance of type 'inference.T12_116a<A>' to protocol 'P12_116y' does not imply conformance to inherited protocol 'P12_116x'
protocol P12_118x where Self.E: Comparable { associatedtype E; func f00(_ x: @escaping (Self) -> Int) -> [String: Self]; var v01: Int { get }; func g02<T: Comparable>(_ x: T, _ y: (Self, Int)) -> T; mutating func m03(_ x: @escaping (E) -> Int) -> E }
protocol P12_118y { func t10() throws -> String?; func g11<T: Hashable>(_ x: T, _ y: Self) -> T }
extension P12_118y { func t10() throws -> String? { fatalError() } }
extension P12_118y { func g11<T: Hashable>(_ x: T, _ y: Self) -> T { fatalError() } }
protocol P12_118z: P12_118y where E == [Int] { associatedtype B: P12_118y; associatedtype E: P12_118x; mutating func m20(_ x: [String: E]) -> E; mutating func m21(_ x: Self) -> B }  // ! no type for 'A.E' can satisfy both 'A.E == [Swift.Int]' and 'A.E : P12_118x'
extension P12_118z { mutating func m20(_ x: [String: E]) -> E { fatalError() } }
struct T12_118a: P12_118y { func t10() throws -> String? { fatalError() }; func g11<T: Hashable>(_ x: T, _ y: Self) -> T { fatalError() } }
protocol P13_43x { subscript(i00 i: (String) -> Int) -> (Self, Int) { get }; func f01(_ x: Self?) -> [String: String] }
protocol P13_43y: P13_43x { static func +++ (a: Self, b: Self) -> String; func t11() throws -> Self?; init(n12: String) }
struct T13_43a<T: Equatable> { static func +++ (a: Self, b: Self) -> String { fatalError() } }
extension T13_43a: P13_43y where T: Hashable { init(n12: String) { fatalError() }; func f01(_ x: Self?) -> [String: String] { fatalError() }; func t11() throws -> Self? { fatalError() }; subscript(i00 i: (String) -> Int) -> (Self, Int) { fatalError() } }  // ! conditional conformance of type 'inference.T13_43a<A>' to protocol 'P13_43y' does not imply conformance to inherited protocol 'P13_43x'
enum T13_43b: P13_43x { subscript(i00 i: (String) -> Int) -> (Self, Int) { fatalError() }; func f01(_ x: Self?) -> [String: String] { fatalError() } }
protocol P14_24x<B> { associatedtype B; func f00(_ x: [B]) -> (B, Int); var v01: Self { get }; var v02: Self { get set }; init(n03: Int) }
extension P14_24x where B == Int { var v01: Self { fatalError() } }
extension P14_24x { var v02: Self { get { fatalError() } set { } } }
extension P14_24x { init(n03: Int) { fatalError() } }
protocol P14_24y: P14_24x { associatedtype A = Int?; var v10: B? { get }; func f11(_ x: B) -> Self; func g12<T: Hashable>(_ x: T, _ y: Int) -> T }
extension P14_24y { func f11(_ x: B) -> Self { fatalError() } }
extension P14_24y { func g12<T: Hashable>(_ x: T, _ y: Int) -> T { fatalError() } }
extension P14_24y { init(n03: Int) { fatalError() } }
struct T14_24a: P14_24x { var v01: Self { fatalError() }; func f00(_ x: [[Int]]) -> ([Int], Int) { fatalError() }; init(n03: Int) { fatalError() }; typealias B = Int; func f00(_ x: [Int]) -> (Int, Int) { fatalError() } }
struct T14_24b<T> { var v10: T? { fatalError() }; init(n03: Int) { fatalError() }; var v01: Self { fatalError() }; typealias A = [Int] }
extension T14_24b: P14_24y { func g12<T: Hashable>(_ x: T, _ y: Int) -> T { fatalError() }; func f00(_ x: [T]) -> (T, Int) { fatalError() }; var v02: Self { get { fatalError() } set { } }; func f11(_ x: T) -> Self { fatalError() } }
struct T14_24c<T: Equatable, U> { var v10: Int? { fatalError() }; var v02: Self { get { fatalError() } set { } }; func f00(_ x: [Int]) -> (Int, Int) { fatalError() }; func g12<T: Hashable>(_ x: T, _ y: Int) -> T { fatalError() } }
extension T14_24c: P14_24y where T: Comparable { init(n03: Int) { fatalError() }; var v01: Self { fatalError() } }  // ! conditional conformance of type 'inference.T14_24c<A, B>' to protocol 'P14_24y' does not imply conformance to inherited protocol 'P14_24x'
protocol P14_52x { associatedtype B = [String: Int]; static func s00(_ x: (B, Int)) -> [B] }
protocol P14_52y<B>: P14_52x { associatedtype B; var v10: [String: Int] { get } }
extension P14_52y { var v10: [String: Int] { fatalError() } }
extension P14_52y { static func s00(_ x: (B, Int)) -> [B] { fatalError() } }
struct T14_52a<T, U> {  }
extension T14_52a: P14_52y where T: Comparable { static func s00(_ x: (Int, Int)) -> [Int] { fatalError() } }  // ! conditional conformance of type 'inference.T14_52a<A, B>' to protocol 'P14_52y' does not imply conformance to inherited protocol 'P14_52x'
enum T14_52b: P14_52y { var v10: [String: Int] { fatalError() }; static func s00(_ x: ((Int, String), Int)) -> [(Int, String)] { fatalError() }; static func s00(_ x: (Int, Int)) -> [Int] { fatalError() } }
protocol P14_105x { associatedtype E = String; var v00: [E] { get }; static func s01(_ x: Self) -> Self }
protocol P14_105y: P14_105x where Self.E: Comparable { static func s10(_ x: Self) -> Self; mutating func m11(_ x: (Int, Int)) -> [Int]; func t12() throws -> Int; var v13: Int? { get } }
extension P14_105y where E == String { mutating func m11(_ x: (Int, Int)) -> [Int] { fatalError() } }
protocol P14_105z { associatedtype E; func f20(_ x: Int) -> E; var v21: Self { get }; func f22(a: [String: Int], b: Self); subscript(i23 i: Int) -> Int { get } }
extension P14_105z where E == String { func f20(_ x: Int) -> E { fatalError() } }
extension P14_105z { var v21: Self { fatalError() } }
struct T14_105a<T, U> { static func s01(_ x: Self) -> Self { fatalError() } }
extension T14_105a: P14_105x where T: Hashable { var v00: [U] { fatalError() } }
struct T14_105b { var v21: Self { fatalError() } }
extension T14_105b: P14_105z { func f22(a: [String: Int], b: Self) { fatalError() }; subscript(i23 i: Int) -> Int { fatalError() } }  // ! type 'inference.T14_105b' does not conform to protocol 'P14_105z': can't infer 'E' | type 'inference.T14_105b' does not conform to protocol 'P14_105z': nothing witnesses 'f20(_:)'
protocol P15_53x { func f00(_ x: Self) -> Int; mutating func m01(_ x: [String: Self]) -> (Int, Int) }
extension P15_53x { func f00(_ x: Self) -> Int { fatalError() } }
extension P15_53x { mutating func m01(_ x: [String: Self]) -> (Int, Int) { fatalError() } }
protocol P15_53y: P15_53x { associatedtype A: Hashable; associatedtype E: Equatable; static func +++ (a: Self, b: Self) -> A; var v11: Int { get } }
extension P15_53y { func f00(_ x: Self) -> Int { fatalError() } }
extension P15_53y { mutating func m01(_ x: [String: Self]) -> (Int, Int) { fatalError() } }
protocol P15_53z: P15_53x { static func +++ (a: Self, b: Self) -> [String: Self]; mutating func m21(_ x: Int) -> Self?; func f22(_ x: String) -> String; init(n23: Int) }
struct T15_53a: P15_53z { static func +++ (a: Self, b: Self) -> [String: Self] { fatalError() }; init(n23: Int) { fatalError() }; func f22(_ x: String) -> String { fatalError() }; mutating func m01(_ x: [String: Self]) -> (Int, Int) { fatalError() }; mutating func m21(_ x: Int) -> Self? { fatalError() }; func f00(_ x: Self) -> Int { fatalError() } }
enum T15_53b<T> {  }
extension T15_53b: P15_53z where T: Comparable { init(n23: Int) { fatalError() }; mutating func m01(_ x: [String: Self]) -> (Int, Int) { fatalError() }; func f00(_ x: Self) -> Int { fatalError() }; func f22(_ x: String) -> String { fatalError() }; mutating func m21(_ x: Int) -> Self? { fatalError() }; static func +++ (a: Self, b: Self) -> [String: Self] { fatalError() } }  // ! conditional conformance of type 'inference.T15_53b<A>' to protocol 'P15_53z' does not imply conformance to inherited protocol 'P15_53x'
protocol P15_108x { associatedtype A: Equatable; func f00(_ x: A) -> Int }
extension P15_108x where A == String { func f00(_ x: A) -> Int { fatalError() } }
final class T15_108a<T>: P15_108x {  }  // ! type 'inference.T15_108a<A>' does not conform to protocol 'P15_108x': can't infer 'A' | type 'inference.T15_108a<A>' does not conform to protocol 'P15_108x': nothing witnesses 'f00(_:)'
protocol P16_38x { associatedtype B; associatedtype E; func g00<T: Equatable>(_ x: T, _ y: [String: B]) -> T; func t01() throws -> E; func f02(a: @escaping (B) -> Int, b: [B]); func f03(_ x: (Self, Int)) -> Int }
extension P16_38x { func f03(_ x: (Self, Int)) -> Int { fatalError() } }
protocol P16_38y where B == [Int] { associatedtype B: P16_38x; func t10() throws -> [String: B]; static func +++ (a: Self, b: Self) -> Self }  // ! no type for 'A.B' can satisfy both 'A.B == [Swift.Int]' and 'A.B : P16_38x'
extension P16_38y { func t10() throws -> [String: B] { fatalError() } }
extension P16_38y where B: Equatable { static func +++ (a: Self, b: Self) -> Self { fatalError() } }  // ! no type for 'A.B' can satisfy both 'A.B == [Swift.Int]' and 'A.B : P16_38x'
protocol P16_38z: P16_38x, P16_38y { associatedtype E; var v20: (Self) -> Int { get }; func f21(a: [String: Self], b: @escaping (Int) -> Int); var v22: [String: Int] { get } }  // ! no type for 'A.B' can satisfy both 'A.B == [Swift.Int]' and 'A.B : P16_38x'
extension P16_38z { func t10() throws -> [String: B] { fatalError() } }  // ! no type for 'A.B' can satisfy both 'A.B == [Swift.Int]' and 'A.B : P16_38x'
struct T16_38a { func f02(a: @escaping (Int) -> Int, b: [Int]) { fatalError() }; func f03(_ x: (Self, Int)) -> Int { fatalError() }; func t01() throws -> [String: Int] { fatalError() }; func g00<T: Equatable>(_ x: T, _ y: [String: Int]) -> T { fatalError() } }
extension T16_38a: P16_38x {  }
protocol P17_61x { associatedtype A: Hashable = Int; var v00: (Self) -> Int { get }; func t01() throws -> Self; mutating func m02(_ x: A) -> Self; func f03(a: @escaping (Int) -> Int, b: @escaping (Self) -> Int) }
extension P17_61x { var v00: (Self) -> Int { fatalError() } }
extension P17_61x where A == String { mutating func m02(_ x: A) -> Self { fatalError() } }
protocol P17_61y<B>: P17_61x { associatedtype B; var v10: Self { get }; subscript(i11 i: (B) -> Int) -> B { get }; func f12(_ x: Int) -> (A, Int); mutating func m13(_ x: [String: Int]) -> Self }
extension P17_61y { var v10: Self { fatalError() } }
extension P17_61y { mutating func m13(_ x: [String: Int]) -> Self { fatalError() } }
extension P17_61y { func f03(a: @escaping (Int) -> Int, b: @escaping (Self) -> Int) { fatalError() } }
protocol P17_61z: P17_61y { associatedtype B: Hashable = Int; var v20: A? { get } }
extension P17_61z where A: Collection { subscript(i11 i: (B) -> Int) -> B { fatalError() } }
extension P17_61z where B: Equatable { func f12(_ x: Int) -> (A, Int) { fatalError() } }
struct T17_61a<T: Equatable, U> { func t01() throws -> Self { fatalError() }; mutating func m02(_ x: T) -> Self { fatalError() }; func f03(a: @escaping (Int) -> Int, b: @escaping (Self) -> Int) { fatalError() }; var v00: (Self) -> Int { fatalError() } }
extension T17_61a: P17_61x where T: Comparable {  }  // ! type 'inference.T17_61a<A, B>' does not conform to protocol 'P17_61x': nothing witnesses 'm02(_:)'
protocol P17_106x<E> { associatedtype E: Hashable; func f00(a: @escaping (E) -> Int, b: E) }
extension P17_106x where E == String { func f00(a: @escaping (E) -> Int, b: E) { fatalError() } }
enum T17_106a<T: Equatable> {  }
extension T17_106a: P17_106x { func f00(a: @escaping (T) -> Int, b: T) { fatalError() } }  // ! type 'inference.T17_106a<A>' does not conform to protocol 'P17_106x': can't infer 'E' | type 'inference.T17_106a<A>' does not conform to protocol 'P17_106x': nothing witnesses 'f00(a:b:)'
struct T17_106b<T>: P17_106x {  }  // ! type 'inference.T17_106b<A>' does not conform to protocol 'P17_106x': can't infer 'E' | type 'inference.T17_106b<A>' does not conform to protocol 'P17_106x': nothing witnesses 'f00(a:b:)'
protocol P18_11x { associatedtype E; mutating func m00(_ x: Int?) -> (E, Int) }
extension P18_11x where E == String { mutating func m00(_ x: Int?) -> (E, Int) { fatalError() } }
final class T18_11a: P18_11x {  }  // ! type 'inference.T18_11a' does not conform to protocol 'P18_11x': can't infer 'E' | type 'inference.T18_11a' does not conform to protocol 'P18_11x': nothing witnesses 'm00(_:)'
final class T18_11b { func m00(_ x: Int?) -> (Int, Int) { fatalError() } }
extension T18_11b: P18_11x {  }
protocol P18_24x where E == Int { associatedtype E = [Int]; var v00: [Int] { get } }
protocol P18_24y where E: Equatable { associatedtype E: Equatable; var v10: E { get }; mutating func m11(_ x: Self) -> Int }
extension P18_24y { var v10: E { fatalError() } }
protocol P18_24z<E>: P18_24y, P18_24x where E: Equatable { associatedtype E: P18_24x; func t20() throws -> (E, Int); func f21(_ x: [E]) -> [E] }  // ! no type for 'A.E' can satisfy both 'A.E == Swift.Int' and 'A.E : P18_24x'
extension P18_24z where E == Int { var v10: E { fatalError() } }  // ! no type for 'A.E' can satisfy both 'A.E == Swift.Int' and 'A.E : P18_24x'
extension P18_24z where E == Int { var v00: [Int] { fatalError() } }  // ! no type for 'A.E' can satisfy both 'A.E == Swift.Int' and 'A.E : P18_24x'
struct T18_24a: P18_24y { mutating func m11(_ x: Self) -> Int { fatalError() }; var v10: Int? { fatalError() } }
protocol P18_55x<E> { associatedtype E = Bool; func g00<T: Equatable>(_ x: T, _ y: Int) -> T }
protocol P18_55y: P18_55x { associatedtype B: Equatable; associatedtype E = Bool; static func s10(_ x: (Int, Int)) -> [String: E]; func f11(_ x: B) -> Self; mutating func m12(_ x: [String: B]) -> [B]; subscript(i13 i: Self) -> Int? { get } }
extension P18_55y where B == Int { mutating func m12(_ x: [String: B]) -> [B] { fatalError() } }
enum T18_55a: P18_55y { func g00<T: Equatable>(_ x: T, _ y: Int) -> T { fatalError() }; subscript(i13 i: Self) -> Int? { fatalError() }; func f11(_ x: Int) -> Self { fatalError() }; static func s10(_ x: (Int, Int)) -> [String: [String: Int]] { fatalError() }; static func s10(_ x: (Int, Int)) -> [String: Int?] { fatalError() } }  // ! type 'inference.T18_55a' does not conform to protocol 'P18_55y': 'E' could be more than one type
class T18_55b: P18_55x { func g00<T: Equatable>(_ x: T, _ y: Int) -> T { fatalError() } }
protocol P18_96x { associatedtype B: Hashable; func f00(a: B, b: Int); init(n01: B) }
extension P18_96x where B == Int { func f00(a: B, b: Int) { fatalError() } }
protocol P18_96y: P18_96x { var v10: (B, Int) { get } }
protocol P18_96z<E>: P18_96x { associatedtype E: P18_96y; func f20(_ x: [String: Self]) -> E; func g21<T: Comparable>(_ x: T, _ y: B) -> T }
extension P18_96z where E: Collection { func f20(_ x: [String: Self]) -> E { fatalError() } }
extension P18_96z { func f00(a: B, b: Int) { fatalError() } }
enum T18_96a<T> {  }
extension T18_96a: P18_96y where T: Hashable { var v10: (T, Int) { fatalError() }; func f00(a: T, b: Int) { fatalError() }; init(n01: T) { fatalError() } }  // ! conditional conformance of type 'inference.T18_96a<A>' to protocol 'P18_96y' does not imply conformance to inherited protocol 'P18_96x'
struct T18_96b: P18_96x { func f00(a: Int, b: Int) { fatalError() }; init(n01: Int) { fatalError() } }
protocol P19_39x where A == Int { associatedtype E; associatedtype A; func f00(_ x: E) -> E; var v01: A? { get }; func g02<T: Equatable>(_ x: T, _ y: A?) -> T }
extension P19_39x where A: Collection { func g02<T: Equatable>(_ x: T, _ y: A?) -> T { fatalError() } }  // ! no type for 'A.A' can satisfy both 'A.A == Swift.Int' and 'A.A : Collection'
class T19_39a: P19_39x { var v01: Int? { fatalError() }; func g02<T: Equatable>(_ x: T, _ y: Int?) -> T { fatalError() }; typealias A = Int; func f00(_ x: Int) -> Int { fatalError() } }
protocol P19_92x where E == Int { associatedtype E: Hashable; var v00: Int { get } }
extension P19_92x { var v00: Int { fatalError() } }
protocol P19_92y<B>: P19_92x { associatedtype B: Equatable; func f10(_ x: B) -> Int; init(n11: [String: Self]) }
extension P19_92y { func f10(_ x: B) -> Int { fatalError() } }
extension P19_92y where E: Collection { var v00: Int { fatalError() } }  // ! no type for 'A.E' can satisfy both 'A.E == Swift.Int' and 'A.E : Collection'
class T19_92a<T, U> {  }
extension T19_92a: P19_92x {  }
protocol P20_52x { associatedtype A: Hashable; func f00(_ x: Int) -> Int; var v01: Self? { get }; init(n02: Self) }
protocol P20_52y: P20_52x { associatedtype A: Hashable; static func +++ (a: Self, b: Self) -> Int; func f11(_ x: Self) -> (A) -> Int; func f12(a: A, b: A) }
extension P20_52y { static func +++ (a: Self, b: Self) -> Int { fatalError() } }
extension P20_52y { func f00(_ x: Int) -> Int { fatalError() } }
struct T20_52a<T> { var v01: Self? { fatalError() }; init(n02: Self) { fatalError() } }
extension T20_52a: P20_52y where T: Hashable { func f11(_ x: Self) -> (Int) -> Int { fatalError() }; func f12(a: Int, b: Int) { fatalError() }; static func +++ (a: Self, b: Self) -> Int { fatalError() } }  // ! conditional conformance of type 'inference.T20_52a<A>' to protocol 'P20_52y' does not imply conformance to inherited protocol 'P20_52x'
protocol P21_61x { associatedtype A; func f00(_ x: (A, Int)) -> [String: A]; mutating func m01(_ x: Self) -> (Int, Int) }
extension P21_61x where A == Int { func f00(_ x: (A, Int)) -> [String: A] { fatalError() } }
protocol P21_61y: P21_61x { associatedtype E: P21_61x where E == Int; func g10<T: Hashable>(_ x: T, _ y: [String: E]) -> T; func f11(a: A, b: E) }  // ! no type for 'A.E' can satisfy both 'A.E == Swift.Int' and 'A.E : P21_61x' | no type for 'A.E' can satisfy both 'A.E == Swift.Int' and 'A.E : P21_61x' | no type for 'A.E' can satisfy both 'A.E == Swift.Int' and 'A.E : P21_61x'
struct T21_61a<T: Equatable>: P21_61x { func f00(_ x: ([T], Int)) -> [String: [T]] { fatalError() }; mutating func m01(_ x: Self) -> (Int, Int) { fatalError() } }
enum T21_61b<T, U>: P21_61y { func f00(_ x: ([Int], Int)) -> [String: [Int]] { fatalError() }; func g10<T: Hashable>(_ x: T, _ y: [String: Int]) -> T { fatalError() }; mutating func m01(_ x: Self) -> (Int, Int) { fatalError() }; func f11(a: (Int, String), b: [String: Int]) { fatalError() }; func f11(a: [Int], b: Int) { fatalError() }; typealias A = [Int] }  // ? type 'T21_61b<T, U>' does not conform to protocol 'P21_61y'
protocol P22_60x { associatedtype B; func f00(_ x: Self?) -> B }
protocol P22_60y: P22_60x where B == [Int] { associatedtype E: Hashable; associatedtype B: P22_60x; mutating func m10(_ x: E) -> B; static func s11(_ x: (B, Int)) -> (Int, Int); var v12: E { get set } }  // ! no type for 'A.B' can satisfy both 'A.B == [Swift.Int]' and 'A.B : P22_60x'
struct T22_60a { func f00(_ x: Self?) -> (Int, String) { fatalError() } }
extension T22_60a: P22_60x {  }
enum T22_60b: P22_60x { func f00(_ x: Self?) -> Int { fatalError() }; typealias B = Int }
protocol P23_17x<B> { associatedtype B: Equatable; mutating func m00(_ x: @escaping (B) -> Int) -> Self; static func s01(_ x: (Self, Int)) -> Int; func g02<T: Comparable>(_ x: T, _ y: @escaping (B) -> Int) -> T; var v03: Self? { get } }
extension P23_17x { static func s01(_ x: (Self, Int)) -> Int { fatalError() } }
extension P23_17x { func g02<T: Comparable>(_ x: T, _ y: @escaping (B) -> Int) -> T { fatalError() } }
protocol P23_17y: P23_17x { var v10: B { get } }
extension P23_17y { mutating func m00(_ x: @escaping (B) -> Int) -> Self { fatalError() } }
extension P23_17y { static func s01(_ x: (Self, Int)) -> Int { fatalError() } }
protocol P23_17z: P23_17x { associatedtype B = [String: Int]; associatedtype A: P23_17y; var v20: B { get }; static func +++ (a: Self, b: Self) -> Int; var v22: (Self, Int) { get }; static func s23(_ x: [String: B]) -> Self? }
extension P23_17z { var v22: (Self, Int) { fatalError() } }
extension P23_17z { static func s01(_ x: (Self, Int)) -> Int { fatalError() } }
enum T23_17a<T, U: Equatable> {  }
extension T23_17a: P23_17y where T: Comparable { var v10: Int { fatalError() }; static func s01(_ x: (Self, Int)) -> Int { fatalError() }; var v03: Self? { fatalError() }; typealias B = Int }  // ! conditional conformance of type 'inference.T23_17a<A, B>' to protocol 'P23_17y' does not imply conformance to inherited protocol 'P23_17x'
protocol P24_103x { func g00<T: Hashable>(_ x: T, _ y: Self?) -> T; static func +++ (a: Self, b: Self) -> Self? }
protocol P24_103y: P24_103x { func g10<T: Equatable>(_ x: T, _ y: [String]) -> T; subscript(i11 i: [String: String]) -> [String] { get }; mutating func m12(_ x: Self) -> Self?; static func s13(_ x: Self) -> String }
extension P24_103y { subscript(i11 i: [String: String]) -> [String] { fatalError() } }
extension P24_103y { mutating func m12(_ x: Self) -> Self? { fatalError() } }
extension P24_103y { static func s13(_ x: Self) -> String { fatalError() } }
struct T24_103a<T> { func g10<T: Equatable>(_ x: T, _ y: [String]) -> T { fatalError() }; static func +++ (a: Self, b: Self) -> Self? { fatalError() }; subscript(i11 i: [String: String]) -> [String] { fatalError() } }
extension T24_103a: P24_103y where T: Comparable { func g00<T: Hashable>(_ x: T, _ y: Self?) -> T { fatalError() } }  // ! conditional conformance of type 'inference.T24_103a<A>' to protocol 'P24_103y' does not imply conformance to inherited protocol 'P24_103x'
protocol P25_18x<A> { associatedtype A: Equatable; subscript(i00 i: A?) -> Self { get } }
extension P25_18x where A == String { subscript(i00 i: A?) -> Self { fatalError() } }
enum T25_18a {  }
extension T25_18a: P25_18x { subscript(i00 i: String?) -> Self { fatalError() } }
struct T25_18b<T>: P25_18x { subscript(i00 i: (Int, String)?) -> Self { fatalError() } }  // ! type 'inference.T25_18b<A>' does not conform to protocol 'P25_18x': can't infer 'A' | type 'inference.T25_18b<A>' does not conform to protocol 'P25_18x': nothing witnesses 'subscript(i00:)'
protocol P25_72x { associatedtype E; subscript(i00 i: [E]) -> E { get }; static func s01(_ x: [Self]) -> (E, Int) }
protocol P25_72y: P25_72x { associatedtype B = Int?; associatedtype E = String; func f10(_ x: E?) -> E }
struct T25_72a<T> {  }
extension T25_72a: P25_72y where T: Comparable { subscript(i00 i: [Int?]) -> Int? { fatalError() }; static func s01(_ x: [Self]) -> (Int?, Int) { fatalError() }; func f10(_ x: Int??) -> Int? { fatalError() } }  // ! conditional conformance of type 'inference.T25_72a<A>' to protocol 'P25_72y' does not imply conformance to inherited protocol 'P25_72x'
protocol P26_66x { func t00() throws -> [Self]; func f01(a: Int?, b: Self) }
protocol P26_66y: P26_66x { func f10(_ x: Int) -> [Int]; func g11<T: Hashable>(_ x: T, _ y: [String: Self]) -> T }
extension P26_66y { func f01(a: Int?, b: Self) { fatalError() } }
struct T26_66a<T> {  }
extension T26_66a: P26_66y where T: Comparable { func t00() throws -> [Self] { fatalError() }; func f10(_ x: Int) -> [Int] { fatalError() }; func g11<T: Hashable>(_ x: T, _ y: [String: Self]) -> T { fatalError() } }  // ! conditional conformance of type 'inference.T26_66a<A>' to protocol 'P26_66y' does not imply conformance to inherited protocol 'P26_66x'
struct T26_66b<T: Equatable>: P26_66y { func f01(a: Int?, b: Self) { fatalError() }; func g11<T: Hashable>(_ x: T, _ y: [String: Self]) -> T { fatalError() }; func f10(_ x: Int) -> [Int] { fatalError() }; func t00() throws -> [Self] { fatalError() } }
protocol P26_107x { var v00: [Int] { get set }; func f01(_ x: Int?) -> String; subscript(i02 i: Self) -> [String] { get }; func f03(a: (Int, Int), b: [String]) }
extension P26_107x { func f01(_ x: Int?) -> String { fatalError() } }
extension P26_107x { func f03(a: (Int, Int), b: [String]) { fatalError() } }
protocol P26_107y: P26_107x { var v10: [String: Self] { get } }
extension P26_107y { var v10: [String: Self] { fatalError() } }
extension P26_107y { var v00: [Int] { get { fatalError() } set { } } }
protocol P26_107z: P26_107x, P26_107y { associatedtype A: Equatable = [String: Int]; mutating func m20(_ x: [String: A]) -> Self; func f21(a: Self, b: Self); func f22(_ x: Int) -> [String: Int] }
extension P26_107z { func f03(a: (Int, Int), b: [String]) { fatalError() } }
struct T26_107a<T, U: Equatable> { subscript(i02 i: Self) -> [String] { fatalError() } }
extension T26_107a: P26_107y where T: Comparable { var v10: [String: Self] { fatalError() }; func f03(a: (Int, Int), b: [String]) { fatalError() } }  // ! conditional conformance of type 'inference.T26_107a<A, B>' to protocol 'P26_107y' does not imply conformance to inherited protocol 'P26_107x'
protocol P28_45x { associatedtype E; var v00: (E) -> Int { get } }
protocol P28_45y: P28_45x { associatedtype B; associatedtype E; func f10(_ x: Self) -> (Int) -> Int }
protocol P28_45z { associatedtype E: P28_45x; var v20: [E] { get }; init(n21: (Int, Int)) }
extension P28_45z where E == Int { var v20: [E] { fatalError() } }  // ! no type for 'A.E' can satisfy both 'A.E == Swift.Int' and 'A.E : P28_45x'
struct T28_45a<T> {  }
extension T28_45a: P28_45x where T: Comparable { var v00: (Int) -> Int { fatalError() } }
struct T28_45b<T: Equatable, U: Equatable>: P28_45x { var v00: (Int?) -> Int { fatalError() } }
protocol P28_47x<E> { associatedtype E = Int; init(n00: Self); func g01<T: Comparable>(_ x: T, _ y: E) -> T }
extension P28_47x { func g01<T: Comparable>(_ x: T, _ y: E) -> T { fatalError() } }
protocol P28_47y<E>: P28_47x { associatedtype E; func g10<T: Comparable>(_ x: T, _ y: Int) -> T; var v11: (Int) -> Int { get } }
extension P28_47y { func g10<T: Comparable>(_ x: T, _ y: Int) -> T { fatalError() } }
struct T28_47a<T>: P28_47y { var v11: (Int) -> Int { fatalError() }; init(n00: Self) { fatalError() }; func g01<T: Comparable>(_ x: T, _ y: Int) -> T { fatalError() } }
struct T28_47b: P28_47x { init(n00: Self) { fatalError() }; func g01<T: Comparable>(_ x: T, _ y: (Int, String)) -> T { fatalError() } }
struct T28_47c<T> {  }
extension T28_47c: P28_47y where T: Comparable { var v11: (Int) -> Int { fatalError() }; init(n00: Self) { fatalError() } }  // ! conditional conformance of type 'inference.T28_47c<A>' to protocol 'P28_47y' does not imply conformance to inherited protocol 'P28_47x'
protocol P28_98x { associatedtype A; var v00: Int { get }; mutating func m01(_ x: A) -> (Self, Int) }
extension P28_98x { var v00: Int { fatalError() } }
protocol P28_98y where A == Int { associatedtype A: P28_98x; func f10(_ x: A) -> A }  // ! no type for 'A.A' can satisfy both 'A.A == Swift.Int' and 'A.A : P28_98x'
protocol P28_98z: P28_98y { func f20(_ x: A) -> (A, Int); func f21(_ x: Self) -> Int; var v22: (Self) -> Int { get } }  // ! no type for 'A.A' can satisfy both 'A.A == Swift.Int' and 'A.A : P28_98x'
extension P28_98z { func f21(_ x: Self) -> Int { fatalError() } }  // ! no type for 'A.A' can satisfy both 'A.A == Swift.Int' and 'A.A : P28_98x'
extension P28_98z { var v22: (Self) -> Int { fatalError() } }  // ! no type for 'A.A' can satisfy both 'A.A == Swift.Int' and 'A.A : P28_98x'
extension P28_98z where A == Int { func f10(_ x: A) -> A { fatalError() } }  // ! no type for 'A.A' can satisfy both 'A.A == Swift.Int' and 'A.A : P28_98x'
struct T28_98a<T>: P28_98x { typealias A = Int; mutating func m01(_ x: Int) -> (Self, Int) { fatalError() } }
struct T28_98b<T: Equatable> { typealias A = T; mutating func m01(_ x: T) -> (Self, Int) { fatalError() }; var v00: Int { fatalError() } }
extension T28_98b: P28_98x where T: Comparable {  }
protocol P28_118x { associatedtype A = (Int, String); func f00(_ x: A) -> A; static func +++ (a: Self, b: Self) -> Int; func g02<T: Equatable>(_ x: T, _ y: Int) -> T }
struct T28_118a: P28_118x { static func +++ (a: Self, b: Self) -> Int { fatalError() }; typealias A = [Int]; func g02<T: Equatable>(_ x: T, _ y: Int) -> T { fatalError() }; func f00(_ x: [Int]) -> [Int] { fatalError() } }
class T28_118b: P28_118x { func g02<T: Equatable>(_ x: T, _ y: Int) -> T { fatalError() }; typealias A = Int; static func +++ (a: T28_118b, b: T28_118b) -> Int { fatalError() }; func f00(_ x: Int) -> Int { fatalError() } }
struct T28_118c<T: Equatable>: P28_118x { func g02<T: Equatable>(_ x: T, _ y: Int) -> T { fatalError() }; static func +++ (a: Self, b: Self) -> Int { fatalError() }; func f00(_ x: Int?) -> Int? { fatalError() }; func f00(_ x: Int) -> Int { fatalError() } }  // ! type 'inference.T28_118c<A>' does not conform to protocol 'P28_118x': 'A' could be more than one type
protocol P29_42x { associatedtype A = (Int, String); associatedtype B: Hashable = [String: Int]; static func s00(_ x: [B]) -> A }
extension P29_42x where A == Int { static func s00(_ x: [B]) -> A { fatalError() } }
protocol P29_42y: P29_42x { associatedtype A; associatedtype B: P29_42x; static func +++ (a: Self, b: Self) -> B; var v11: B { get }; var v12: B? { get }; init(n13: Int) }
extension P29_42y { static func +++ (a: Self, b: Self) -> B { fatalError() } }
extension P29_42y where B: Collection { var v11: B { fatalError() } }
final class T29_42a: P29_42x { typealias B = Int; typealias A = Int }
class T29_42b<T: Equatable>: P29_42x { static func s00(_ x: [Int]) -> Int { fatalError() } }
final class T29_42c<T: Equatable, U: Equatable> { static func s00(_ x: [T]) -> [U] { fatalError() } }
extension T29_42c: P29_42x {  }  // ! type 'inference.T29_42c<A, B>' does not conform to protocol 'P29_42x': nothing witnesses 's00(_:)'
protocol P29_45x { associatedtype B = String; associatedtype A; var v00: [Self] { get }; func t01() throws -> [A]; var v02: (Int, Int) { get } }
extension P29_45x where A: Equatable { var v00: [Self] { fatalError() } }
extension P29_45x { var v02: (Int, Int) { fatalError() } }
protocol P29_45y: P29_45x { func f10(_ x: [String: A]) -> [A] }
extension P29_45y { var v02: (Int, Int) { fatalError() } }
struct T29_45a<T: Equatable> { var v02: (Int, Int) { fatalError() }; struct B { }; func t01() throws -> [Int] { fatalError() }; var v00: [Self] { fatalError() }; func f10(_ x: [String: Int]) -> [Int] { fatalError() } }
extension T29_45a: P29_45y where T: Hashable {  }  // ! conditional conformance of type 'inference.T29_45a<A>' to protocol 'P29_45y' does not imply conformance to inherited protocol 'P29_45x'
struct T29_45b: P29_45x { var v02: (Int, Int) { fatalError() }; func t01() throws -> [Int] { fatalError() } }
protocol P30_22x { subscript(i00 i: Int) -> (Int, Int) { get }; static func s01(_ x: Self) -> [Int] }
extension P30_22x { subscript(i00 i: Int) -> (Int, Int) { fatalError() } }
protocol P30_22y: P30_22x { func f10(_ x: [Int]) -> (String, Int); func g11<T: Equatable>(_ x: T, _ y: Self) -> T; static func s12(_ x: [String: String]) -> [Self] }
struct T30_22a<T: Equatable, U> { subscript(i00 i: Int) -> (Int, Int) { fatalError() } }
extension T30_22a: P30_22x { static func s01(_ x: Self) -> [Int] { fatalError() } }
struct T30_22b<T> { func f10(_ x: [Int]) -> (String, Int) { fatalError() } }
extension T30_22b: P30_22y where T: Comparable { static func s12(_ x: [String: String]) -> [Self] { fatalError() }; subscript(i00 i: Int) -> (Int, Int) { fatalError() }; static func s01(_ x: Self) -> [Int] { fatalError() }; func g11<T: Equatable>(_ x: T, _ y: Self) -> T { fatalError() } }  // ! conditional conformance of type 'inference.T30_22b<A>' to protocol 'P30_22y' does not imply conformance to inherited protocol 'P30_22x'
protocol P30_90x { associatedtype E; func f00(_ x: Int) -> E; func f01(_ x: Int) -> Int }
extension P30_90x where E == String { func f00(_ x: Int) -> E { fatalError() } }
extension P30_90x where E: Equatable { func f01(_ x: Int) -> Int { fatalError() } }
struct T30_90a: P30_90x { func f01(_ x: Int) -> Int { fatalError() } }  // ! type 'inference.T30_90a' does not conform to protocol 'P30_90x': can't infer 'E' | type 'inference.T30_90a' does not conform to protocol 'P30_90x': nothing witnesses 'f00(_:)'
class T30_90b<T>: P30_90x { func f00(_ x: Int) -> (Int, String) { fatalError() }; typealias E = (Int, String); func f01(_ x: Int) -> Int { fatalError() } }
protocol P31_5x<B> { associatedtype B = [Int]; mutating func m00(_ x: (B, Int)) -> Self; mutating func m01(_ x: (B, Int)) -> (Int, Int) }
protocol P31_5y: P31_5x where Self.B: Comparable { func f10(_ x: [B]) -> Int }
extension P31_5y where B: Collection { func f10(_ x: [B]) -> Int { fatalError() } }
extension P31_5y { mutating func m01(_ x: (B, Int)) -> (Int, Int) { fatalError() } }
struct T31_5a: P31_5y { func f10(_ x: [[Int]]) -> Int { fatalError() }; mutating func m00(_ x: (String, Int)) -> Self { fatalError() }; mutating func m00(_ x: ([Int], Int)) -> Self { fatalError() }; mutating func m01(_ x: ([Int], Int)) -> (Int, Int) { fatalError() } }  // ! type 'inference.T31_5a' does not conform to protocol 'P31_5y': '[Swift.Int]' does not conform to 'Comparable'
enum T31_5b: P31_5y { mutating func m00(_ x: (Int, Int)) -> Self { fatalError() }; func f10(_ x: [Int]) -> Int { fatalError() }; mutating func m01(_ x: (Int, Int)) -> (Int, Int) { fatalError() }; func f10(_ x: [(Int, String)]) -> Int { fatalError() } }
protocol P31_9x { associatedtype E = [String: Int]; func f00(a: Int, b: E?) }
protocol P31_9y: P31_9x { func g10<T: Comparable>(_ x: T, _ y: E?) -> T; func f11(_ x: Int) -> Self; mutating func m12(_ x: [String: Self]) -> Int; var v13: (Int) -> Int { get set } }
final class T31_9a<T, U>: P31_9x { func f00(a: Int, b: U?) { fatalError() } }
struct T31_9b<T> {  }
extension T31_9b: P31_9y where T: Hashable { mutating func m12(_ x: [String: Self]) -> Int { fatalError() }; typealias E = Int; func g10<T: Comparable>(_ x: T, _ y: Int?) -> T { fatalError() }; var v13: (Int) -> Int { get { fatalError() } set { } }; func f11(_ x: Int) -> Self { fatalError() }; func f00(a: Int, b: Int?) { fatalError() } }  // ! conditional conformance of type 'inference.T31_9b<A>' to protocol 'P31_9y' does not imply conformance to inherited protocol 'P31_9x'
protocol P31_103x { associatedtype B: Hashable where B == Int; init(n00: [String: Int]); static func +++ (a: Self, b: Self) -> Int }
protocol P31_103y<E>: P31_103x { associatedtype E: Hashable; associatedtype B: P31_103x where B == Int; static func +++ (a: Self, b: Self) -> E; var v11: [Self] { get }; func g12<T: Comparable>(_ x: T, _ y: Int) -> T }  // ! no type for 'A.B' can satisfy both 'A.B == Swift.Int' and 'A.B : P31_103x' | no type for 'A.B' can satisfy both 'A.B == Swift.Int' and 'A.B : P31_103x' | no type for 'A.B' can satisfy both 'A.B == Swift.Int' and 'A.B : P31_103x'
extension P31_103y { var v11: [Self] { fatalError() } }  // ! no type for 'A.B' can satisfy both 'A.B == Swift.Int' and 'A.B : P31_103x'
extension P31_103y { init(n00: [String: Int]) { fatalError() } }  // ! no type for 'A.B' can satisfy both 'A.B == Swift.Int' and 'A.B : P31_103x'
protocol P31_103z { associatedtype A; var v20: (Int, Int) { get set }; func g21<T: Hashable>(_ x: T, _ y: A) -> T }
struct T31_103a { static func +++ (a: Self, b: Self) -> Int { fatalError() }; var v11: [Self] { fatalError() }; init(n00: [String: Int]) { fatalError() }; typealias E = Int; func g12<T: Comparable>(_ x: T, _ y: Int) -> T { fatalError() } }
extension T31_103a: P31_103y {  }  // ? type 'T31_103a' does not conform to protocol 'P31_103y'
protocol P31_112x { associatedtype A: Hashable = [Int]; static func s00(_ x: (A, Int)) -> (Self, Int) }
extension P31_112x where A == String { static func s00(_ x: (A, Int)) -> (Self, Int) { fatalError() } }
protocol P31_112y: P31_112x { associatedtype E: Hashable = [Int]; mutating func m10(_ x: @escaping (Self) -> Int) -> Int; static func s11(_ x: E?) -> (Self, Int) }
final class T31_112a: P31_112x {  }  // ! type 'inference.T31_112a' does not conform to protocol 'P31_112x': nothing witnesses 's00(_:)'
protocol P33_31x<E> { associatedtype E: Equatable = (Int, String) where E == Int; associatedtype A; static func +++ (a: Self, b: Self) -> Self; var v01: A { get }; func f02(_ x: Int) -> Int }
extension P33_31x { var v01: A { fatalError() } }
extension P33_31x { func f02(_ x: Int) -> Int { fatalError() } }
protocol P33_31y: P33_31x { associatedtype B: P33_31x; var v10: B { get }; func f11(_ x: E) -> Int?; var v12: (Self, Int) { get } }
protocol P33_31z: P33_31x, P33_31y { associatedtype B: P33_31y = [Int]; var v20: Self { get set } }
extension P33_31z where B == Int { var v20: Self { get { fatalError() } set { } } }  // ! no type for 'A.B' can satisfy both 'A.B == Swift.Int' and 'A.B : P33_31y'
extension P33_31z where A == String { var v01: A { fatalError() } }
extension P33_31z { var v10: B { fatalError() } }
struct T33_31a: P33_31x { typealias A = Int; static func +++ (a: Self, b: Self) -> Self { fatalError() } }
protocol P33_59x<A> where A: Equatable { associatedtype A: Hashable; func f00(a: Self, b: @escaping (A) -> Int) }
protocol P33_59y { associatedtype A = Bool; mutating func m10(_ x: (Int, Int)) -> Self?; func f11(_ x: A) -> Int }
protocol P33_59z: P33_59x { func g20<T: Hashable>(_ x: T, _ y: Int) -> T }
class T33_59a<T, U: Equatable> { func g20<T: Hashable>(_ x: T, _ y: Int) -> T { fatalError() } }
extension T33_59a: P33_59z where T: Hashable { func f00(a: T33_59a<T, U>, b: @escaping (T) -> Int) { fatalError() } }  // ! conditional conformance of type 'inference.T33_59a<A, B>' to protocol 'P33_59z' does not imply conformance to inherited protocol 'P33_59x'
enum T33_59b { func f00(a: Self, b: @escaping (String) -> Int) { fatalError() } }
extension T33_59b: P33_59z { func g20<T: Hashable>(_ x: T, _ y: Int) -> T { fatalError() } }
protocol P34_0x { func f00(_ x: [Int]) -> Self?; var v01: [String: Self] { get } }
extension P34_0x { func f00(_ x: [Int]) -> Self? { fatalError() } }
protocol P34_0y: P34_0x { var v10: (String) -> Int { get }; func f11(_ x: String) -> Int? }
extension P34_0y { var v10: (String) -> Int { fatalError() } }
extension P34_0y { func f00(_ x: [Int]) -> Self? { fatalError() } }
extension P34_0y { var v01: [String: Self] { fatalError() } }
protocol P34_0z: P34_0y, P34_0x where E: Equatable { associatedtype E: P34_0y = (Int, String); var v20: Self { get }; func t21() throws -> E?; init(n22: (Int, Int)) }
extension P34_0z where E == Int { var v20: Self { fatalError() } }  // ! no type for 'A.E' can satisfy both 'A.E == Swift.Int' and 'A.E : P34_0y'
extension P34_0z { init(n22: (Int, Int)) { fatalError() } }
enum T34_0a<T: Equatable, U: Equatable>: P34_0y { var v01: [String: Self] { fatalError() }; var v10: (String) -> Int { fatalError() }; func f11(_ x: String) -> Int? { fatalError() } }
struct T34_0b: P34_0y { func f00(_ x: [Int]) -> Self? { fatalError() }; func f11(_ x: String) -> Int? { fatalError() }; var v10: (String) -> Int { fatalError() } }
protocol P34_27x { associatedtype B; func f00(_ x: Self) -> [B]; func f01(_ x: B) -> (Self) -> Int }
extension P34_27x { func f00(_ x: Self) -> [B] { fatalError() } }
extension P34_27x where B == String { func f01(_ x: B) -> (Self) -> Int { fatalError() } }
enum T34_27a: P34_27x {  }  // ! type 'inference.T34_27a' does not conform to protocol 'P34_27x': can't infer 'B' | type 'inference.T34_27a' does not conform to protocol 'P34_27x': nothing witnesses 'f00(_:)' | type 'inference.T34_27a' does not conform to protocol 'P34_27x': nothing witnesses 'f01(_:)'
struct T34_27b {  }
extension T34_27b: P34_27x { func f00(_ x: Self) -> [[Int]] { fatalError() } }  // ! type 'inference.T34_27b' does not conform to protocol 'P34_27x': nothing witnesses 'f01(_:)'
protocol P34_103x where A == Int { associatedtype A: Equatable; associatedtype B: Hashable; mutating func m00(_ x: Self) -> [B]; func f01(_ x: Self) -> [B] }
extension P34_103x { func f01(_ x: Self) -> [B] { fatalError() } }
enum T34_103a<T: Equatable, U>: P34_103x { mutating func m00(_ x: Self) -> [Int?] { fatalError() }; mutating func m00(_ x: Self) -> [Int] { fatalError() } }  // ! type 'inference.T34_103a<A, B>' does not conform to protocol 'P34_103x': 'B' could be more than one type
protocol P34_114x<B> where B == Int { associatedtype B: Equatable = [Int]; func f00(_ x: Int) -> [String: B] }
extension P34_114x { func f00(_ x: Int) -> [String: B] { fatalError() } }
protocol P34_114y: P34_114x { associatedtype B: P34_114x; mutating func m10(_ x: @escaping (Self) -> Int) -> Int; func g11<T: Hashable>(_ x: T, _ y: Self) -> T; func f12(_ x: Self) -> (Self) -> Int }  // ! no type for 'A.B' can satisfy both 'A.B == Swift.Int' and 'A.B : P34_114x' | no type for 'A.B' can satisfy both 'A.B == Swift.Int' and 'A.B : P34_114x'
struct T34_114a {  }
extension T34_114a: P34_114y { func f00(_ x: Int) -> [String: Int] { fatalError() }; func f12(_ x: Self) -> (Self) -> Int { fatalError() }; func g11<T: Hashable>(_ x: T, _ y: Self) -> T { fatalError() }; mutating func m10(_ x: @escaping (Self) -> Int) -> Int { fatalError() } }  // ? type 'T34_114a' does not conform to protocol 'P34_114y'
struct T34_114b: P34_114x {  }
protocol P35_17x { func f00(_ x: String) -> String; static func s01(_ x: [String: String]) -> [String: String] }
protocol P35_17y: P35_17x { associatedtype A; associatedtype B: Hashable = Int where B == Int; func t10() throws -> B; func f11(a: B, b: Int) }
extension P35_17y where A == Int { func f11(a: B, b: Int) { fatalError() } }
extension P35_17y { static func s01(_ x: [String: String]) -> [String: String] { fatalError() } }
protocol P35_17z<B>: P35_17x { associatedtype B: P35_17y; static func s20(_ x: [String: Self]) -> Self?; subscript(i21 i: B) -> [String: Int] { get } }
extension P35_17z { subscript(i21 i: B) -> [String: Int] { fatalError() } }
extension P35_17z where B == String { static func s01(_ x: [String: String]) -> [String: String] { fatalError() } }  // ! no type for 'A.B' can satisfy both 'A.B == Swift.String' and 'A.B : P35_17y'
enum T35_17a: P35_17x { func f00(_ x: String) -> String { fatalError() }; static func s01(_ x: [String: String]) -> [String: String] { fatalError() } }
protocol P36_48x { var v00: [Int] { get } }
extension P36_48x { var v00: [Int] { fatalError() } }
protocol P36_48y: P36_48x { static func +++ (a: Self, b: Self) -> Self; func f11(a: Self?, b: Int); func f12(_ x: @escaping (String) -> Int) -> Int; subscript(i13 i: String) -> String { get } }
extension P36_48y { func f11(a: Self?, b: Int) { fatalError() } }
extension P36_48y { subscript(i13 i: String) -> String { fatalError() } }
final class T36_48a<T: Equatable>: P36_48x { var v00: [Int] { fatalError() } }
struct T36_48b<T> { func f12(_ x: @escaping (String) -> Int) -> Int { fatalError() } }
extension T36_48b: P36_48y where T: Hashable { subscript(i13 i: String) -> String { fatalError() }; var v00: [Int] { fatalError() }; static func +++ (a: Self, b: Self) -> Self { fatalError() } }  // ! conditional conformance of type 'inference.T36_48b<A>' to protocol 'P36_48y' does not imply conformance to inherited protocol 'P36_48x'
protocol P36_49x where B == Int { associatedtype B = Int; var v00: Int { get } }
protocol P36_49y: P36_49x { associatedtype B = (Int, String); var v10: Self? { get } }
extension P36_49y where B == Int { var v00: Int { fatalError() } }
protocol P36_49z: P36_49y where B == Int { static func s20(_ x: B) -> (Self) -> Int; func f21(_ x: [Self]) -> Int }
enum T36_49a<T: Equatable, U> { var v10: Self? { fatalError() } }
extension T36_49a: P36_49y where T: Comparable {  }  // ! conditional conformance of type 'inference.T36_49a<A, B>' to protocol 'P36_49y' does not imply conformance to inherited protocol 'P36_49x'
protocol P37_0x { static func s00(_ x: String) -> (String, Int); func t01() throws -> Int? }
extension P37_0x { static func s00(_ x: String) -> (String, Int) { fatalError() } }
protocol P37_0y { func f10(_ x: String) -> Int?; subscript(i11 i: [String: Int]) -> (Self) -> Int { get }; func f12(a: String?, b: Self) }
extension P37_0y { func f12(a: String?, b: Self) { fatalError() } }
protocol P37_0z: P37_0x { associatedtype B: Hashable = [String: Int] where B == Int; func f20(a: Int, b: Int) }
extension P37_0z where B: Collection { func f20(a: Int, b: Int) { fatalError() } }  // ! no type for 'A.B' can satisfy both 'A.B == Swift.Int' and 'A.B : Collection'
extension P37_0z where B: Collection { static func s00(_ x: String) -> (String, Int) { fatalError() } }  // ! no type for 'A.B' can satisfy both 'A.B == Swift.Int' and 'A.B : Collection'
struct T37_0a {  }
extension T37_0a: P37_0x { func t01() throws -> Int? { fatalError() }; static func s00(_ x: String) -> (String, Int) { fatalError() } }
protocol P37_10x { associatedtype E; var v00: E { get }; var v01: Self { get }; init(n02: Self) }
extension P37_10x where E: Equatable { init(n02: Self) { fatalError() } }
protocol P37_10y: P37_10x where Self.E: Comparable { var v10: Self { get }; subscript(i11 i: E) -> (Self, Int) { get }; func f12(_ x: E?) -> Int }
extension P37_10y where E: Equatable { var v10: Self { fatalError() } }
extension P37_10y where E == Int { subscript(i11 i: E) -> (Self, Int) { fatalError() } }
extension P37_10y { var v01: Self { fatalError() } }
struct T37_10a: P37_10y { var v00: Int { fatalError() }; func f12(_ x: Int?) -> Int { fatalError() }; init(n02: Self) { fatalError() }; var v10: Self { fatalError() } }
struct T37_10b<T> { var v00: Int { fatalError() }; var v01: Self { fatalError() } }
extension T37_10b: P37_10x {  }
struct T37_10c<T> { func f12(_ x: Int?) -> Int { fatalError() } }
extension T37_10c: P37_10y where T: Comparable { var v01: Self { fatalError() }; var v00: Int { fatalError() }; var v10: Self { fatalError() } }  // ! conditional conformance of type 'inference.T37_10c<A>' to protocol 'P37_10y' does not imply conformance to inherited protocol 'P37_10x'
protocol P37_21x<E> { associatedtype E; static func s00(_ x: Int) -> (Int) -> Int; func f01(a: @escaping (Self) -> Int, b: Int); static func s02(_ x: [Self]) -> Self; var v03: E { get set } }
extension P37_21x { static func s02(_ x: [Self]) -> Self { fatalError() } }
extension P37_21x { var v03: E { get { fatalError() } set { } } }
protocol P37_21y: P37_21x { associatedtype E: P37_21x = (Int, String); init(n10: [Int]) }
extension P37_21y { init(n10: [Int]) { fatalError() } }
extension P37_21y { static func s00(_ x: Int) -> (Int) -> Int { fatalError() } }
extension P37_21y where E == String { static func s02(_ x: [Self]) -> Self { fatalError() } }  // ! no type for 'A.E' can satisfy both 'A.E == Swift.String' and 'A.E : P37_21x'
struct T37_21a<T, U: Equatable>: P37_21x { static func s00(_ x: Int) -> (Int) -> Int { fatalError() }; static func s02(_ x: [Self]) -> Self { fatalError() }; var v03: U { get { fatalError() } set { } }; func f01(a: @escaping (Self) -> Int, b: Int) { fatalError() } }
protocol P37_39x { associatedtype B: Hashable = Bool; func f00(_ x: Self) -> B?; mutating func m01(_ x: [String: B]) -> [Self] }
extension P37_39x { func f00(_ x: Self) -> B? { fatalError() } }
extension P37_39x { mutating func m01(_ x: [String: B]) -> [Self] { fatalError() } }
struct T37_39a<T, U>: P37_39x { mutating func m01(_ x: [String: Int]) -> [Self] { fatalError() }; typealias B = Int; mutating func m01(_ x: [String: Int?]) -> [Self] { fatalError() } }
struct T37_39b: P37_39x { mutating func m01(_ x: [String: [String: Int]]) -> [Self] { fatalError() }; func f00(_ x: Self) -> Int? { fatalError() } }  // ! type 'inference.T37_39b' does not conform to protocol 'P37_39x': 'B' could be more than one type
enum T37_39c {  }
extension T37_39c: P37_39x { func f00(_ x: Self) -> Bool? { fatalError() } }
protocol P37_70x { init(n00: @escaping (String) -> Int); init(n01: [String]) }
protocol P37_70y: P37_70x { associatedtype B; func t10() throws -> B; func f11(_ x: Int) -> [String: B] }
struct T37_70a: P37_70y { func f11(_ x: Int) -> [String: Int] { fatalError() }; init(n00: @escaping (String) -> Int) { fatalError() }; init(n01: [String]) { fatalError() }; func t10() throws -> Int { fatalError() } }
struct T37_70b<T, U> { func f11(_ x: Int) -> [String: Int] { fatalError() } }
extension T37_70b: P37_70y where T: Hashable { init(n00: @escaping (String) -> Int) { fatalError() }; init(n01: [String]) { fatalError() }; func t10() throws -> Int { fatalError() } }  // ! conditional conformance of type 'inference.T37_70b<A, B>' to protocol 'P37_70y' does not imply conformance to inherited protocol 'P37_70x'
protocol P38_46x { func f00(_ x: [String: String]) -> String; func f01(_ x: Int) -> Self; static func s02(_ x: String) -> [Self] }
extension P38_46x { func f01(_ x: Int) -> Self { fatalError() } }
protocol P38_46y: P38_46x { subscript(i10 i: (Int, Int)) -> Self { get }; func f11(_ x: [String: String]) -> [String: Self]; init(n12: Int); static func +++ (a: Self, b: Self) -> [String: Int] }
extension P38_46y { init(n12: Int) { fatalError() } }
extension P38_46y { static func +++ (a: Self, b: Self) -> [String: Int] { fatalError() } }
struct T38_46a: P38_46x { func f00(_ x: [String: String]) -> String { fatalError() }; static func s02(_ x: String) -> [Self] { fatalError() }; func f01(_ x: Int) -> Self { fatalError() } }
struct T38_46b<T: Equatable> { subscript(i10 i: (Int, Int)) -> Self { fatalError() } }
extension T38_46b: P38_46y where T: Comparable { func f01(_ x: Int) -> Self { fatalError() }; static func +++ (a: Self, b: Self) -> [String: Int] { fatalError() }; init(n12: Int) { fatalError() }; static func s02(_ x: String) -> [Self] { fatalError() }; func f11(_ x: [String: String]) -> [String: Self] { fatalError() }; func f00(_ x: [String: String]) -> String { fatalError() } }  // ! conditional conformance of type 'inference.T38_46b<A>' to protocol 'P38_46y' does not imply conformance to inherited protocol 'P38_46x'
protocol P38_67x { associatedtype B: Hashable; static func s00(_ x: (B, Int)) -> Int; subscript(i01 i: (B, Int)) -> Int { get } }
protocol P38_67y: P38_67x { var v10: Int? { get set } }
struct T38_67a: P38_67x { static func s00(_ x: (Int, Int)) -> Int { fatalError() }; subscript(i01 i: (Int, Int)) -> Int { fatalError() } }
struct T38_67b<T: Equatable, U: Equatable> { var v10: Int? { get { fatalError() } set { } } }
extension T38_67b: P38_67y where T: Hashable { static func s00(_ x: (Int, Int)) -> Int { fatalError() }; subscript(i01 i: (Int, Int)) -> Int { fatalError() } }  // ! conditional conformance of type 'inference.T38_67b<A, B>' to protocol 'P38_67y' does not imply conformance to inherited protocol 'P38_67x'
protocol P38_71x<B> { associatedtype B; mutating func m00(_ x: Int) -> [Self]; subscript(i01 i: B) -> B { get }; var v02: B { get } }
protocol P38_71y: P38_71x { associatedtype E: P38_71x; func f10(_ x: @escaping (Self) -> Int) -> (Int, Int); var v11: [String: E] { get }; static func s12(_ x: B) -> Int }
extension P38_71y where E == String { var v02: B { fatalError() } }  // ! no type for 'A.E' can satisfy both 'A.E == Swift.String' and 'A.E : P38_71x'
struct T38_71a: P38_71x { subscript(i01 i: Int) -> Int { fatalError() }; var v02: Int { fatalError() }; typealias B = Int; mutating func m00(_ x: Int) -> [Self] { fatalError() } }
protocol P39_102x { static func +++ (a: Self, b: Self) -> (Self, Int) }
extension P39_102x { static func +++ (a: Self, b: Self) -> (Self, Int) { fatalError() } }
protocol P39_102y: P39_102x { associatedtype E = Int?; static func s10(_ x: E) -> (E, Int) }
extension P39_102y where E: Equatable { static func +++ (a: Self, b: Self) -> (Self, Int) { fatalError() } }
struct T39_102a<T> { typealias E = Int; static func s10(_ x: Int) -> (Int, Int) { fatalError() } }
extension T39_102a: P39_102y where T: Hashable {  }  // ! conditional conformance of type 'inference.T39_102a<A>' to protocol 'P39_102y' does not imply conformance to inherited protocol 'P39_102x'
protocol P40_17x { func f00(a: String, b: Int); static func s01(_ x: (Self, Int)) -> Self }
protocol P40_17y: P40_17x { func g10<T: Equatable>(_ x: T, _ y: (Self, Int)) -> T; func t11() throws -> Int }
extension P40_17y { func g10<T: Equatable>(_ x: T, _ y: (Self, Int)) -> T { fatalError() } }
struct T40_17a: P40_17x { func f00(a: String, b: Int) { fatalError() }; static func s01(_ x: (Self, Int)) -> Self { fatalError() } }
struct T40_17b<T, U> { func g10<T: Equatable>(_ x: T, _ y: (Self, Int)) -> T { fatalError() }; func t11() throws -> Int { fatalError() }; static func s01(_ x: (Self, Int)) -> Self { fatalError() }; func f00(a: String, b: Int) { fatalError() } }
extension T40_17b: P40_17y where T: Comparable {  }  // ! conditional conformance of type 'inference.T40_17b<A, B>' to protocol 'P40_17y' does not imply conformance to inherited protocol 'P40_17x'
protocol P40_111x { func f00(_ x: Int) -> Self }
protocol P40_111y { associatedtype B; associatedtype E: P40_111x = Int?; var v10: (B) -> Int { get }; static func +++ (a: Self, b: Self) -> B? }
protocol P40_111z: P40_111x { associatedtype B; func t20() throws -> Int; static func s21(_ x: B) -> B }
struct T40_111a { func t20() throws -> Int { fatalError() }; static func s21(_ x: Int) -> Int { fatalError() }; func f00(_ x: Int) -> Self { fatalError() } }
extension T40_111a: P40_111z {  }
class T40_111b<T> {  }
extension T40_111b: P40_111z where T: Comparable { static func s21(_ x: T) -> T { fatalError() }; func t20() throws -> Int { fatalError() }; func f00(_ x: Int) -> Self { fatalError() } }  // ! conditional conformance of type 'inference.T40_111b<A>' to protocol 'P40_111z' does not imply conformance to inherited protocol 'P40_111x'
struct T40_111c: P40_111z { func f00(_ x: Int) -> Self { fatalError() }; static func s21(_ x: (Int, String)) -> (Int, String) { fatalError() }; func t20() throws -> Int { fatalError() } }
protocol P1_100x { associatedtype B: Hashable where B == Int; mutating func m00(_ x: (Self, Int)) -> B?; func f01(_ x: B) -> Self; mutating func m02(_ x: B) -> Self; var v03: Int { get } }
final class T1_100a { func f01(_ x: Int) -> Self { fatalError() }; func m00(_ x: (Self, Int)) -> Int? { fatalError() }; var v03: Int { fatalError() } }
extension T1_100a: P1_100x { func m02(_ x: Int) -> Self { fatalError() } }  // ! type 'inference.T1_100a' does not conform to protocol 'P1_100x': nothing witnesses 'm00(_:)'
struct T1_100b { var v03: Int { fatalError() }; mutating func m02(_ x: Int) -> Self { fatalError() }; mutating func m00(_ x: (Self, Int)) -> Int? { fatalError() }; func f01(_ x: Int) -> Self { fatalError() } }
extension T1_100b: P1_100x {  }
protocol P2_7x { associatedtype E: Hashable where E == Int; func f00(_ x: [Int]) -> (Int) -> Int; func f01(_ x: (Self, Int)) -> E; func f02(_ x: E) -> Self; subscript(i03 i: E?) -> [String: Self] { get } }
extension P2_7x where E: Equatable { subscript(i03 i: E?) -> [String: Self] { fatalError() } }
final class T2_7a: P2_7x { func f02(_ x: Int) -> Self { fatalError() }; func f01(_ x: (Self, Int)) -> Int { fatalError() }; func f00(_ x: [Int]) -> (Int) -> Int { fatalError() } }  // ! type 'inference.T2_7a' does not conform to protocol 'P2_7x': nothing witnesses 'f01(_:)'
enum T2_7b<T, U: Equatable>: P2_7x { func f01(_ x: (Self, Int)) -> Int { fatalError() }; func f00(_ x: [Int]) -> (Int) -> Int { fatalError() }; func f02(_ x: Int) -> Self { fatalError() } }
protocol P3_118x { associatedtype E: Equatable = String; func f00(_ x: (Self, Int)) -> E; subscript(i01 i: E) -> Self { get }; subscript(i02 i: Self) -> (Self, Int) { get } }
extension P3_118x { subscript(i01 i: E) -> Self { fatalError() } }
extension P3_118x { subscript(i02 i: Self) -> (Self, Int) { fatalError() } }
struct T3_118a: P3_118x { func f00(_ x: (Self, Int)) -> Int { fatalError() }; subscript(i01 i: Int) -> Self { fatalError() } }
final class T3_118b<T: Equatable> { func f00(_ x: (Self, Int)) -> Bool { fatalError() } }
extension T3_118b: P3_118x where T: Hashable { subscript(i01 i: Bool) -> Self { fatalError() } }  // ! type 'inference.T3_118b<A>' does not conform to protocol 'P3_118x': nothing witnesses 'f00(_:)'
protocol P9_97x { static func s00(_ x: (Self, Int)) -> Self }
final class T9_97a: P9_97x { static func s00(_ x: (Self, Int)) -> Self { fatalError() } }  // ! type 'inference.T9_97a' does not conform to protocol 'P9_97x': nothing witnesses 's00(_:)'
struct T9_97b { static func s00(_ x: (Self, Int)) -> Self { fatalError() } }
extension T9_97b: P9_97x {  }
struct T9_97c<T: Equatable, U: Equatable>: P9_97x { static func s00(_ x: (Self, Int)) -> Self { fatalError() } }
protocol P17_42x { static func s00(_ x: (Self, Int)) -> (String, Int) }
protocol P17_42y: P17_42x { associatedtype E = (Int, String); func t10() throws -> (Self) -> Int; subscript(i11 i: Int) -> Self { get } }
final class T17_42a<T: Equatable>: P17_42x { static func s00(_ x: (Self, Int)) -> (String, Int) { fatalError() } }  // ! type 'inference.T17_42a<A>' does not conform to protocol 'P17_42x': nothing witnesses 's00(_:)'
class T17_42b<T: Equatable, U> { static func s00(_ x: (T17_42b<T, U>, Int)) -> (String, Int) { fatalError() } }
extension T17_42b: P17_42x {  }
protocol P22_38x { associatedtype E: Equatable; func f00(_ x: Int) -> Self; static func s01(_ x: (Self, Int)) -> (E, Int) }
protocol P22_38y: P22_38x where Self.A: Comparable { associatedtype E; associatedtype A: Hashable = [Int]; var v10: [String: E] { get }; var v11: (E) -> Int { get }; func f12(_ x: [String: E]) -> E }
extension P22_38y where A: Equatable { static func s01(_ x: (Self, Int)) -> (E, Int) { fatalError() } }
final class T22_38a: P22_38x { static func s01(_ x: (Self, Int)) -> (Int, Int) { fatalError() }; func f00(_ x: Int) -> Self { fatalError() } }  // ! type 'inference.T22_38a' does not conform to protocol 'P22_38x': nothing witnesses 's01(_:)'
protocol P24_75x { associatedtype E = Int?; var v00: [String: Self] { get set }; init(n01: (Self, Int)) }
extension P24_75x { var v00: [String: Self] { get { fatalError() } set { } } }
struct T24_75a { var v00: [String: Self] { get { fatalError() } set { } }; init(n01: (Self, Int)) { fatalError() } }
extension T24_75a: P24_75x {  }
struct T24_75b<T> {  }
extension T24_75b: P24_75x where T: Comparable { init(n01: (Self, Int)) { fatalError() } }
final class T24_75c: P24_75x { init(n01: (Self, Int)) { fatalError() } }  // ! type 'inference.T24_75c' does not conform to protocol 'P24_75x': nothing witnesses 'init(n01:)'
protocol P24_102x { associatedtype E: Equatable where E == Int; subscript(i00 i: E) -> [String: E] { get }; func f01(_ x: (Self, Int)) -> Int }
extension P24_102x where E == Int { subscript(i00 i: E) -> [String: E] { fatalError() } }
protocol P24_102y { init(n10: String); func g11<T: Equatable>(_ x: T, _ y: @escaping (Self) -> Int) -> T }
extension P24_102y { init(n10: String) { fatalError() } }
enum T24_102a<T> { init(n10: String) { fatalError() }; func g11<T: Equatable>(_ x: T, _ y: @escaping (Self) -> Int) -> T { fatalError() } }
extension T24_102a: P24_102y where T: Hashable {  }
class T24_102b<T: Equatable> {  }
extension T24_102b: P24_102x { func f01(_ x: (Self, Int)) -> Int { fatalError() } }  // ! type 'inference.T24_102b<A>' does not conform to protocol 'P24_102x': nothing witnesses 'f01(_:)'
final class T24_102c<T: Equatable, U>: P24_102x { func f01(_ x: (Self, Int)) -> Int { fatalError() } }  // ! type 'inference.T24_102c<A, B>' does not conform to protocol 'P24_102x': nothing witnesses 'f01(_:)'
protocol P30_26x { init(n00: (Self, Int)); func f01(_ x: @escaping (Int) -> Int) -> (String) -> Int; subscript(i02 i: String) -> Int { get } }
extension P30_26x { func f01(_ x: @escaping (Int) -> Int) -> (String) -> Int { fatalError() } }
protocol P30_26y: P30_26x where B == Int { associatedtype B = Int; func f10(a: [Self], b: Self); subscript(i11 i: Int) -> [String: Self] { get }; static func +++ (a: Self, b: Self) -> Int; subscript(i13 i: (B, Int)) -> [String: B] { get } }
extension P30_26y where B == Int { subscript(i11 i: Int) -> [String: Self] { fatalError() } }
final class T30_26a { subscript(i02 i: String) -> Int { fatalError() }; func f01(_ x: @escaping (Int) -> Int) -> (String) -> Int { fatalError() }; init(n00: (Self, Int)) { fatalError() } }
extension T30_26a: P30_26x {  }  // ! type 'inference.T30_26a' does not conform to protocol 'P30_26x': nothing witnesses 'init(n00:)'
protocol P34_44x { associatedtype E: Hashable; static func s00(_ x: (Self, Int)) -> [E]; func f01(_ x: E) -> (Int, Int); init(n02: (Self, Int)); var v03: Self { get } }
enum T34_44a: P34_44x { static func s00(_ x: (Self, Int)) -> [[Int]] { fatalError() }; init(n02: (Self, Int)) { fatalError() }; var v03: Self { fatalError() }; func f01(_ x: [Int]) -> (Int, Int) { fatalError() } }
struct T34_44b: P34_44x { init(n02: (Self, Int)) { fatalError() }; static func s00(_ x: (Self, Int)) -> [Int] { fatalError() }; func f01(_ x: Int) -> (Int, Int) { fatalError() }; var v03: Self { fatalError() } }
class T34_44c<T: Equatable>: P34_44x { func f01(_ x: [String: Int]) -> (Int, Int) { fatalError() }; static func s00(_ x: (Self, Int)) -> [Int] { fatalError() }; var v03: Self { fatalError() }; required init(n02: (T34_44c<T>, Int)) { fatalError() }; func f01(_ x: Int) -> (Int, Int) { fatalError() } }  // ! type 'inference.T34_44c<A>' does not conform to protocol 'P34_44x': nothing witnesses 's00(_:)'
// Hand-written
protocol T5PA { associatedtype A; var v: A { get } }
extension T5PA where A == Int { var v: A { 0 } }
struct T5SA: T5PA {}
protocol T5PB { associatedtype A; func v() -> A }
extension T5PB where A == Int { func v() -> A { 0 } }
struct T5SB: T5PB {}  // ! type 'inference.T5SB' does not conform to protocol 'T5PB': can't infer 'A' | type 'inference.T5SB' does not conform to protocol 'T5PB': nothing witnesses 'v()'
protocol T5PC { associatedtype A; subscript(i: Int) -> A { get } }
extension T5PC where A == Int { subscript(i: Int) -> A { 0 } }
struct T5SC: T5PC {}  // ! type 'inference.T5SC' does not conform to protocol 'T5PC': can't infer 'A' | type 'inference.T5SC' does not conform to protocol 'T5PC': nothing witnesses 'subscript(_:)'
protocol T5PD { associatedtype A; subscript(i: A) -> Int { get } }
extension T5PD where A == Int { subscript(i: A) -> Int { 0 } }
struct T5SD: T5PD {}  // ! type 'inference.T5SD' does not conform to protocol 'T5PD': can't infer 'A' | type 'inference.T5SD' does not conform to protocol 'T5PD': nothing witnesses 'subscript(_:)'
protocol T5PE { associatedtype A; var v: [String: A] { get } }
extension T5PE where A == Int { var v: [String: A] { [:] } }
struct T5SE: T5PE {}
protocol T5PF { associatedtype A; init(_ a: A) }
extension T5PF where A == Int { init(_ a: A) { fatalError() } }
struct T5SF: T5PF {}  // ! type 'inference.T5SF' does not conform to protocol 'T5PF': can't infer 'A' | type 'inference.T5SF' does not conform to protocol 'T5PF': nothing witnesses 'init(_:)'
protocol T5PG { associatedtype A; func v() -> [A] }
extension T5PG where A == Int { func v() -> [A] { [] } }
struct T5SG: T5PG {}  // ! type 'inference.T5SG' does not conform to protocol 'T5PG': can't infer 'A' | type 'inference.T5SG' does not conform to protocol 'T5PG': nothing witnesses 'v()'
protocol T5PH { associatedtype A; func v() -> A }
extension T5PH where A == Int { func v() -> Self.A { 0 } }
struct T5SH: T5PH {}  // ! type 'inference.T5SH' does not conform to protocol 'T5PH': can't infer 'A' | type 'inference.T5SH' does not conform to protocol 'T5PH': nothing witnesses 'v()'
protocol T5PI { associatedtype A; func v() -> [A] }
extension T5PI where A == Int { func v() -> Array<A> { [] } }
struct T5SI: T5PI {}  // ! type 'inference.T5SI' does not conform to protocol 'T5PI': can't infer 'A' | type 'inference.T5SI' does not conform to protocol 'T5PI': nothing witnesses 'v()'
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
final class T6A1: T6P1 { func f(_ x: (Self, Int)) {} }  // ! type 'inference.T6A1' does not conform to protocol 'T6P1': nothing witnesses 'f(_:)'
final class T6A2: T6P1 { func f(_ x: (T6A2, Int)) {} }
protocol T6P2 { func f(_ x: (Self) -> Int) }
final class T6B1: T6P2 { func f(_ x: (Self) -> Int) {} }
final class T6B2: T6P2 { func f(_ x: (T6B2) -> Int) {} }
protocol T6P3 { func f(_ x: () -> Self) }
final class T6C1: T6P3 { func f(_ x: () -> Self) {} }  // ! type 'inference.T6C1' does not conform to protocol 'T6P3': nothing witnesses 'f(_:)'
final class T6C2: T6P3 { func f(_ x: () -> T6C2) {} }
protocol T6P4 { func f(_ x: (Int) -> [Self]) }
final class T6D1: T6P4 { func f(_ x: (Int) -> [Self]) {} }  // ! type 'inference.T6D1' does not conform to protocol 'T6P4': nothing witnesses 'f(_:)'
protocol T6P5 { func f() -> Self }
final class T6E1: T6P5 { func f() -> Self { self } }
class T6E2: T6P5 { func f() -> Self { self } }
final class T6E3: T6P5 { func f() -> T6E3 { self } }
protocol T6P6 { func f() -> Self? }
final class T6F1: T6P6 { func f() -> Self? { self } }
class T6F2: T6P6 { func f() -> Self? { self } }
protocol T6P7 { associatedtype T; func f(_ x: T); func g() -> T }
final class T6G1: T6P7 { func f(_ x: (Self, Int)) {}; func g() -> (T6G1, Int) { fatalError() } }  // ! type 'inference.T6G1' does not conform to protocol 'T6P7': can't infer 'T' | type 'inference.T6G1' does not conform to protocol 'T6P7': nothing witnesses 'f(_:)' | type 'inference.T6G1' does not conform to protocol 'T6P7': nothing witnesses 'g()'
final class T6G2: T6P7 { func f(_ x: (Self, Int)) {}; func g() -> (T6G2, Int) { fatalError() }; typealias T = (T6G2, Int) }  // ! type 'inference.T6G2' does not conform to protocol 'T6P7': nothing witnesses 'f(_:)'
protocol T6P8 { associatedtype T; func g() -> T }
final class T6H1: T6P8 { func g() -> Self { self } }  // ! type 'inference.T6H1' does not conform to protocol 'T6P8': can't infer 'T' | type 'inference.T6H1' does not conform to protocol 'T6P8': nothing witnesses 'g()'
class T6H2: T6P8 { func g() -> Self { self } }  // ! type 'inference.T6H2' does not conform to protocol 'T6P8': can't infer 'T' | type 'inference.T6H2' does not conform to protocol 'T6P8': nothing witnesses 'g()'
protocol T6P9 { init(_ x: (Self, Int)?) }
final class T6I1: T6P9 { init(_ x: (Self, Int)?) { fatalError() } }  // ! type 'inference.T6I1' does not conform to protocol 'T6P9': nothing witnesses 'init(_:)'
final class T6I2: T6P9 { init(_ x: (T6I2, Int)?) { fatalError() } }
class T7A1 { func f(_ x: (Self, Int)) {}; func g(_ x: (Self) -> Int) {}; func h(_ x: () -> Self) {}; func i() -> Self { self }; func j(_ x: (T7A1, Int)) {}; func k(_ x: (Self, Int)) {} ; func l(_ x: (Int) -> [Self]) {}; func m(_ x: ([Self]) -> Int) {} }
class T7A2: T7A1 { override func f(_ x: (Self, Int)) {}; override func g(_ x: (Self) -> Int) {}; override func h(_ x: () -> Self) {}; override func i() -> Self { self }; override func l(_ x: (Int) -> [Self]) {}; override func m(_ x: ([Self]) -> Int) {} }  // ! 'f(_:)' does not override any member of its superclass | 'g(_:)' does not override any member of its superclass | 'h(_:)' does not override any member of its superclass | 'l(_:)' does not override any member of its superclass | 'm(_:)' does not override any member of its superclass
class T7A3: T7A1 { override func j(_ x: (Self, Int)) {} }  // ! 'j(_:)' does not override any member of its superclass
class T7A4: T7A1 { override func k(_ x: (T7A1, Int)) {} }  // ! 'k(_:)' does not override any member of its superclass
class T7A5: T7A1 { override func k(_ x: (T7A5, Int)) {} }  // ! 'k(_:)' does not override any member of its superclass
protocol T7P1 { func f(_ x: ([Self]) -> Int); func g(_ x: (Self?) -> Int) }
final class T7B1: T7P1 { func f(_ x: ([Self]) -> Int) {}; func g(_ x: (Self?) -> Int) {} }
class T7B2 { func f(_ x: (Self, Int)) {}; func f(_ x: (T7B2, Int)) {} }
class T7B3 { func f(_ x: (Self, Int)) {}; func f(_ x: (Self, Int)) {} }  // ! invalid redeclaration of 'f(_:)'
protocol T7P2 { associatedtype T; var g: T { get } }
class T7B4: T7P2 { var g: Self { self } }  // ! type 'inference.T7B4' does not conform to protocol 'T7P2': can't infer 'T' | type 'inference.T7B4' does not conform to protocol 'T7P2': nothing witnesses 'g'
protocol T7P3 { associatedtype T; func g() -> T? }
class T7B5: T7P3 { func g() -> Self? { self } }  // ! type 'inference.T7B5' does not conform to protocol 'T7P3': can't infer 'T' | type 'inference.T7B5' does not conform to protocol 'T7P3': nothing witnesses 'g()'
protocol T7P4 { associatedtype T; func g(_ x: (T) -> Int) }
class T7B6: T7P4 { func g(_ x: (Self) -> Int) { } }  // ! type 'inference.T7B6' does not conform to protocol 'T7P4': can't infer 'T' | type 'inference.T7B6' does not conform to protocol 'T7P4': nothing witnesses 'g(_:)'
protocol T7P5 { associatedtype T; func g() -> T; func h() -> T }
class T7B7: T7P5 { func g() -> Self { self }; func h() -> T7B7 { self } }  // ! type 'inference.T7B7' does not conform to protocol 'T7P5': can't infer 'T' | type 'inference.T7B7' does not conform to protocol 'T7P5': nothing witnesses 'g()' | type 'inference.T7B7' does not conform to protocol 'T7P5': nothing witnesses 'h()'
class T7B8: T7P5 { func g() -> Self { self }; func h() -> T7B8 { self }; typealias T = T7B8 }
class T7B9<T> { }
protocol T7P6 { associatedtype T; func g() -> (T, Int) }
extension T7P6 { func g() -> (Self, Int) { fatalError() } }
class T7C1: T7P6 { }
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
struct U10X3: U10Sr, U10It { func nx() -> Int? { nil } }  // ! type 'inference.U10X3' does not conform to protocol 'U10Sr': 'J' could be more than one type
struct U11W1: Collection { var startIndex: Int { 0 }; var endIndex: Int { 0 }; func index(after i: Int) -> Int { i }; subscript(i: Int) -> UInt8 { 0 } }
struct U11W2: Collection { typealias SubSequence = Slice<U11W2>; typealias Indices = Range<Int>;  typealias Element = UInt8; typealias Index = Int; var startIndex: Int { 0 }; var endIndex: Int { 0 }; func index(after i: Int) -> Int { i }; subscript(i: Int) -> UInt8 { 0 } }  // ! type 'inference.U11W2' does not conform to protocol 'Collection': nothing witnesses 'indices'
struct U11W3: Collection { typealias Element = UInt8; var startIndex: Int { 0 }; var endIndex: Int { 0 }; func index(after i: Int) -> Int { i }; subscript(i: Int) -> UInt8 { 0 }; subscript(i: Range<Int>) -> Slice<U11W3> { Slice(base: self, bounds: i) } }
protocol U12It { associatedtype El; func nx() -> El? }
struct U12IJ: U12It { func nx() -> Int? { nil } }
protocol U12Sr { associatedtype J: U12It; func mj() -> J }
extension U12Sr where Self.J == Self { func mj() -> Self { self } }
extension U12Sr where J == U12IJ { func mj() -> U12IJ { U12IJ() } }
struct U12X3: U12Sr, U12It { func nx() -> Int? { nil } }  // ! type 'inference.U12X3' does not conform to protocol 'U12Sr': 'J' could be more than one type
protocol U12Ss { associatedtype J; func mj() -> J }
extension U12Ss where J == Int { func mj() -> Int { 0 } }
extension U12Ss where J == Bool { func mj() -> Bool { true } }
struct U12X4: U12Ss { }  // ! type 'inference.U12X4' does not conform to protocol 'U12Ss': 'J' could be more than one type
protocol U12St { associatedtype J; func mj() -> J }
extension U12St where Self.J == Self { func mj() -> Self { self } }
extension U12St where J == Bool { func mj() -> Bool { true } }
struct U12X5: U12St { }  // ! type 'inference.U12X5' does not conform to protocol 'U12St': 'J' could be more than one type
protocol U12Su { associatedtype J; func mj() -> J }
extension U12Su where J == [Int] { func mj() -> [Int] { [] } }
extension U12Su { func mj() -> Bool { true } }
struct U12X6: U12Su { }
extension U12It { func mj() -> Self { self } }
struct U12X7: U12Sr, U12It { func nx() -> Int? { nil } }  // ! type 'inference.U12X7' does not conform to protocol 'U12Sr': 'J' could be more than one type
// An associated type that a protocol only inherits, from two: the one that a member of it
// names is inferred first, and without what the other could say.
protocol U13V { associatedtype N; static func nv(_ x: Self) -> N }
protocol U13N { associatedtype N }
protocol U13Vn: U13V, U13N { func nm(_ a: [N]) }
struct U13X1: U13Vn { static func nv(_ x: U13X1) -> String { "" }; func nm(_ a: [String]) { } }  // ! type 'inference.U13X1' does not conform to protocol 'U13N': can't infer 'N' | type 'inference.U13X1' does not conform to protocol 'U13Vn': nothing witnesses 'nm(_:)'
struct U13X2: U13Vn, U13V { static func nv(_ x: U13X2) -> String { "" }; func nm(_ a: [String]) { } }  // ! type 'inference.U13X2' does not conform to protocol 'U13N': can't infer 'N' | type 'inference.U13X2' does not conform to protocol 'U13Vn': nothing witnesses 'nm(_:)'
struct U13X3: U13V, U13Vn { static func nv(_ x: U13X3) -> String { "" }; func nm(_ a: [String]) { } }
protocol U13Al: U13V, U13N { typealias L = [N]; func nm(_ a: L) }
struct U13X4: U13Al { static func nv(_ x: U13X4) -> String { "" }; func nm(_ a: [String]) { } }  // ! type 'inference.U13X4' does not conform to protocol 'U13Al': nothing witnesses 'nm(_:)' | type 'inference.U13X4' does not conform to protocol 'U13N': can't infer 'N'
protocol U13Se: U13N, U13V { func nm(_ a: [Self.N]) }
struct U13X5: U13Se { static func nv(_ x: U13X5) -> String { "" }; func nm(_ a: [String]) { } }  // ! type 'inference.U13X5' does not conform to protocol 'U13N': can't infer 'N' | type 'inference.U13X5' does not conform to protocol 'U13Se': nothing witnesses 'nm(_:)'
protocol U13Wh: U13N, U13V where N: Equatable { }
struct U13X6: U13Wh { static func nv(_ x: U13X6) -> String { "" } }  // ! type 'inference.U13X6' does not conform to protocol 'U13N': can't infer 'N'
protocol U13No: U13V, U13N { }
struct U13X7: U13No { static func nv(_ x: U13X7) -> String { "" } }
// In which order they are inferred, and what is known by then.
protocol U14C0 { associatedtype A }
protocol U14H0: U14C0 { associatedtype A; func va() -> A }
protocol U14Z0: U14C0, U14H0 { }
struct U14T0: U14Z0 { func va() -> String { fatalError() } }  // ! type 'inference.U14T0' does not conform to protocol 'U14C0': can't infer 'A' | type 'inference.U14T0' does not conform to protocol 'U14H0': nothing witnesses 'va()'
protocol U14C4 { associatedtype A; func va() -> A }
protocol U14H4: U14C4 { associatedtype A }
protocol U14Z4: U14C4, U14H4 { func ua(_ x: A) }
struct U14T4: U14Z4 { func va() -> String { fatalError() }; func ua(_ x: String) { } }  // ! type 'inference.U14T4' does not conform to protocol 'U14C4': nothing witnesses 'va()' | type 'inference.U14T4' does not conform to protocol 'U14H4': can't infer 'A' | type 'inference.U14T4' does not conform to protocol 'U14Z4': nothing witnesses 'ua(_:)'
protocol U14C8 { associatedtype A; associatedtype B; func vb() -> B }
protocol U14B8: U14C8 { associatedtype A; func va() -> A }
protocol U14Z8: U14B8 { func ub(_ x: Self.B) }
struct U14T8: U14Z8 { func va() -> String { fatalError() }; func vb() -> String { fatalError() }; func ub(_ x: String) { } }  // ! type 'inference.U14T8' does not conform to protocol 'U14B8': nothing witnesses 'va()' | type 'inference.U14T8' does not conform to protocol 'U14C8': can't infer 'A' | type 'inference.U14T8' does not conform to protocol 'U14C8': nothing witnesses 'vb()' | type 'inference.U14T8' does not conform to protocol 'U14Z8': nothing witnesses 'ub(_:)'
protocol U14E9 { associatedtype A }
protocol U14Z9: U14E9 { associatedtype A; func ua(_ x: A) }
struct U14T9: U14E9, U14Z9 { func ua(_ x: String) { } }  // ! type 'inference.U14T9' does not conform to protocol 'U14E9': can't infer 'A' | type 'inference.U14T9' does not conform to protocol 'U14Z9': nothing witnesses 'ua(_:)'
protocol U14P10 where A == String { associatedtype A }
protocol U14Z10: U14P10 { func ua(_ x: A); associatedtype A }
struct U14T10: U14Z10 { func ua(_ x: String) { } }  // ! type 'inference.U14T10' does not conform to protocol 'U14Z10': can't infer 'A'
protocol U14F12 where A == B { associatedtype A; associatedtype B }
protocol U14Z12: U14F12 { associatedtype B; func ua(_ x: A) }
struct U14T12: U14Z12 { func ua(_ x: Int) { } }  // ! type 'inference.U14T12' does not conform to protocol 'U14F12': can't infer 'A' | type 'inference.U14T12' does not conform to protocol 'U14Z12': can't infer 'B' | type 'inference.U14T12' does not conform to protocol 'U14Z12': nothing witnesses 'ua(_:)'
protocol U14F14 { associatedtype A; associatedtype B; func vb() -> B }
protocol U14H14 where A == B { associatedtype A; associatedtype B }
struct U14T14: U14F14, U14H14 { func vb() -> String { "" } }  // ! type 'inference.U14T14' does not conform to protocol 'U14F14': can't infer 'A' | type 'inference.U14T14' does not conform to protocol 'U14F14': nothing witnesses 'vb()' | type 'inference.U14T14' does not conform to protocol 'U14H14': can't infer 'A'
protocol U15A { associatedtype A; func va() -> A }
protocol U15F { associatedtype A }
protocol U15E: U15A { associatedtype B = Bool }
protocol U15Z1: U15A, U15F, U15E { func ua(_ x: [A]) }
struct U15T1: U15Z1 { func va() -> Bool { fatalError() }; func ua(_ x: [Bool]) { } }  // ! type 'inference.U15T1' does not conform to protocol 'U15F': can't infer 'A'
protocol U15Z2: U15A, U15F, U15E { func ub(_ x: B) }
struct U15T2: U15Z2 { func va() -> Bool { fatalError() }; func ub(_ x: Bool) { } }
protocol U15Z3: U15F, U15A, U15E { }
struct U15T3: U15Z3 { func va() -> Bool { fatalError() } }  // ! type 'inference.U15T3' does not conform to protocol 'U15F': can't infer 'A'
