// What _read lends: values, places, parts.
func g() -> [Int] { [] }
func gg<T>(_ x: T) -> T { x }
struct P<T> { var d: [Int: [Int]] = [:]; var q: [Int]?; var s = [1]; let t: T; var u: T?
 var a: [Int] { _read { yield g() } }
 var b: [Int] { _read { yield d[1]! } }
 var c: [Int] { _read { yield q ?? [] } }
 var e: [Int] { _read { yield s.isEmpty ? s : [2] } }
 var f: [Int] { _read { yield q! } }
 var h: T { _read { yield gg(t) } }
 var i: T { _read { yield u! } }
 var j: [Int]? { _read { yield d[1] } }
 var k: [Int]? { _read { yield s } }
 var o: Int { _read { yield d[1]![0] } }
 var p: String { _read { yield "a\(s.count)" } } }
