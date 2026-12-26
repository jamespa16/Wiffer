// Initialisers that a class inherits from a generic superclass whose parameters are tuples in it.
// (Those of classes that are generic themselves: tools/swallow/silroute/answers/inheritedlevels.swift.)
class Two<A, B> {
    var a: A, b: B
    init(_ a: A, _ b: B) { self.a = a; self.b = b }
    init?(maybe a: A?, _ b: B) { guard let a else { return nil }; self.a = a; self.b = b }
}
class Whole<A, B> {
    var a: A, b: B
    init(both: (A, B), times n: Int) { a = both.0; b = both.1 }
}
class Plain: Two<Int, String> {}
class Bytes: Two<(UInt8, UInt8), [UInt8]> {}
class Strings: Two<(String, String), (String, Int)> {}
class Texts: Whole<String, (Int, [String])> {}
func make(_ s: String) -> (Bytes, Strings, Bytes?) { (Bytes((1, 2), [3]), Strings((s, s), (s, 1)), Bytes(maybe: nil, [1])) }
func whole(_ s: String) -> Texts { Texts(both: (s, (1, [s])), times: 5) }
