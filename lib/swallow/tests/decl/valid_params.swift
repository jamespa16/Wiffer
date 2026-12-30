struct G<K: Hashable> { var k: K; var s: Set<K>; init(k: K) { self.k = k; s = [k] } }
extension G where K == Int {
  func a() -> Set<Int> { let x: Set<K> = [1]; return x }
  func b() -> Int { let y: K = 1; return y }
  func c() -> [K] { let y: [K] = [1, k]; return y }
  func d() -> K? { let y: K? = 1; return y }
  func e() -> (K, K) { return (1, k + 1) }
  func f(_ x: K) -> Int { x + k }
  func g() -> Set<K> { s.union([1, 2]) }
  func h() -> [K: K] { [1: 2] }
  func i() -> Int { let f = { (x: K) -> K in x + 1 }; return f(k) + f(3) }
  func j() -> K { K(5) + K.max }
  func l() -> [K] { [K](repeating: 0, count: 2) + Array<K>() + (1...3).map { $0 } }
  init() { self.init(k: 1); s = [2]; k = 7 }
  func m() -> Bool { (k as Any) is K }
}
func n<T: Collection>(_ t: T) -> Int where T.Element == Int { let y: T.Element = 1; let z: [T.Element] = [1, y]; var s: Set<T.Element> = [2]; s.insert(y); return z[0] + (t.first ?? 0) + s.count }
extension Dictionary where Key == String, Value == Int { func o() -> [Key: Value] { var d: [Key: Value] = ["a": 1]; d["b"] = 2; let e: Set<Key> = ["x"]; let f: [(Key, Value)] = [("a", 1)]; _ = (e, f); return d } }
extension Set where Element == Int { func p() -> Set<Element> { let x: Set<Element> = [1]; let y: Set = [2]; return x.union(y).union(self) } }
