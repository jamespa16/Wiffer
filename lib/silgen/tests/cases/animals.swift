// existentials, opaque results, metatypes, primary associated types, generics over functions
protocol Animal { static var legs: Int { get }; var name: String { get set }; init(name: String); mutating func rename(_ s: String) -> String; func same(as o: Self) -> Bool; associatedtype Food: Equatable = Int; func eats(_ f: Food) -> Bool; var food: Food { get } }
extension Animal { mutating func rename(_ s: String) -> String { defer { name = s }; return name }; func same(as o: Self) -> Bool { name == o.name && type(of: self).legs == Self.legs }; static func pair(_ a: String, _ b: String = "b") -> (Self, Self) { (Self(name: a), .init(name: b)) } }
struct Cat: Animal { static let legs = 4; var name: String; func eats(_ f: Int) -> Bool { f > 1 }; var food: Int { name.utf8.count } }
final class Dog: Animal { static var legs: Int { 4 }; var name: String { didSet { log += 1 } }; var log = 0; init(name: String) { self.name = name }; func eats(_ f: String) -> Bool { f == name }; var food: String { name } }
func feed(_ a: any Animal) -> Bool { func go<A: Animal>(_ a: A) -> Bool { a.eats(a.food) && a.same(as: a) }; return go(a) }
func rename(_ a: inout any Animal, _ s: String) -> String { let o = a.rename(s); a.name += "!"; return o + a.name }
func make(_ k: Int) -> any Animal { let t: any Animal.Type = k > 1 ? Cat.self : Dog.self; return t.init(name: "\(t.legs)") }
func zoo() -> [any Animal] { var z: [any Animal] = [Cat(name: "a"), Dog(name: "b"), Cat(name: "3")]; for i in z.indices { _ = z[i].rename("n\(i)"); z[i].name.append("x") }; z.sort { $0.name < $1.name }; if let c = z.first as? Cat { z.append(c) }; z.removeAll { feed($0) == false }; let (x, y) = Dog.pair("p"); x.name = y.name; return z + [x, y].filter { $0 !== x || $0.log > 0 } }
func total(_ z: [any Animal]) -> Int { var t = 0; for case let d as Dog in z { t += d.log }; for a in z where a is Cat { t += type(of: a).legs }; return z.reduce(t) { $0 + $1.name.utf8.count } }
struct Wrapper<A: Animal>: Animal where A.Food == Int { var a: A; static var legs: Int { A.legs + 1 }; init(name: String) { a = A(name: name) }; var name: String { get { a.name } set { a.name = newValue } }; func eats(_ f: Int) -> Bool { a.eats(f) }; var food: Int { a.food } }
func deep(_ x: Any) -> String { switch x { case let i as Int where i > 3: "big"; case is Int: "int"; case let s as String: s; case let (a, b) as (Int, String): "\(a)" + b; case let a as any Animal: a.name; case let f as (Int) -> Int: "\(f(2))"; case let o as Int?: "\(o ?? 0)"; default: "?" } }
func types(_ x: any Animal) -> (Bool, Any.Type) { (type(of: x) == Cat.self, type(of: x)) }
typealias Op<T> = (T, T) -> T
func fold<T, C: Collection>(_ c: C, _ z: T, _ f: Op<T>) -> T where C.Element == T { c.isEmpty ? z : f(fold(c.dropFirst(), z, f), c[c.startIndex]) }
let table: [String: Op<Int>] = ["+": (+), "-": { $0 - $1 }, "m": max]
func calc(_ s: String, _ a: Int, _ b: Int) -> Int? { guard let f = table[s] else { return nil }; return fold([a, b], 0, f) }
