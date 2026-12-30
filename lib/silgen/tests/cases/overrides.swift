// overrides whose type differs: other throws, optionals, a superclass as the parameter
enum Oops: Error { case a(Int) }
class S0 { func n(_ x: Int) throws(Oops) -> UInt64 { throw .a(x) }; func m(_ x: Int) throws -> Int { x }; func v() throws {}; func o() -> S0? { nil }; func i(_ x: Int) -> Int? { x }; func p(_ s: S1) {}; init() throws(Oops) {}; init(_ i: Int) throws {} }
class S1: S0 { override func n(_ x: Int) -> UInt64 { 1 }; override func m(_ x: Int) -> Int { 2 }; override func v() {}; override func o() -> S1 { self }; override func i(_ x: Int?) -> Int { 1 }; override func p(_ s: S0) {}; override init(_ i: Int) throws { try super.init(i) } }
final class S2: S1 { override func n(_ x: Int) -> UInt64 { 3 }; override func m(_ x: Int) -> Int { 4 }; override func i(_ x: Int?) -> Int { 2 } }
class S3: S1 { override func n(_ x: Int) -> UInt64 { 3 } }
class Bx<T> { func f(_ t: T) throws -> T { t }; func g(_ t: T) -> T? { t } }
class By: Bx<Int> { override func f(_ t: Int) -> Int { 1 }; override func g(_ t: Int) -> Int? { 1 } }
class Bz<U>: Bx<[U]> { override func f(_ t: [U]) -> [U] { t }; override func g(_ t: [U]) -> [U] { t } }

func u(_ a: S0) throws -> UInt64 { try a.n(1) }
func w(_ a: S0, _ d: S3) throws -> Int { d.v(); _ = d.o(); return try a.m(1) }
func q(_ a: Bx<Int>, _ b: By, _ c: Bz<Int>) throws -> Int { _ = b.f(1); _ = c.g([2]); return try a.f(1) }
