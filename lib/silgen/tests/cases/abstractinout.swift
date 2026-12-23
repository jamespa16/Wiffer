// Places passed as `inout` in another abstraction, whole tuples and optionals.
struct S { var n = 1 }
func set<T>(_ x: inout T, _ y: T) { x = y }
func set1<T>(_ x: inout T) { }
func b1(_ y: S.Type) { var z: (S.Type, Int) = (y, 1); set1(&z) }
func b2(_ y: S.Type) { var z: (S.Type, Int) = (y, 1); set1(&z.0) }
func b3(_ y: S.Type) { let z: (S.Type, Int) = (y, 1); var k = z; set(&k, z) }
func b4(_ y: S.Type) { var w: S.Type? = y; set1(&w); set1(&w!); w = y; w = nil }
func b5(_ y: @escaping (Int) -> Int) { var z = (y, 1); set1(&z); set(&z, z); set1(&z.0) }
func b6(_ y: @escaping (Int) -> Int) { var z: ((Int) -> Int, S)? = (y, S()); set1(&z); set(&z!, z!); set1(&z!.0) }
