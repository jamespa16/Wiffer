// Values that are known to be of a class only by `AnyObject` beside a protocol.
protocol Named { var name: Int { get }; func me() -> Self; static var k: Int { get } }
class K {}
final class T: Named { var name = 3; func me() -> T { self }; static var k: Int { 1 }; init() {} }
func object(_ x: T) -> any AnyObject & Named { x }
func c1(_ a: any AnyObject & Named) -> Int { a.name }
func two<U: AnyObject & Named>(_ t: U) -> Int { t.name }
func c4(_ a: any AnyObject & Named) -> Int { two(a) }
func c5(_ a: any AnyObject & Named) -> Bool { a === a }
func c6(_ a: any AnyObject & Named) -> Int { type(of: a).k }
func c8(_ a: [any AnyObject & Named]) -> [Int] { a.map { $0.name } }
func c9(_ a: any AnyObject & Named) -> () -> Int { { [weak a] in a?.name ?? 0 } }
func d1(_ a: any K & Named) -> Int { a.name }
func d3(_ a: some AnyObject & Named) -> Bool { a === a && two(a) == 3 }
