// Writes through optional chains with indices that are copied for each way out.
func a<T: Equatable>(_ x: T, _ o0: [(T, Int)]) -> Bool { var o = o0; o.append(o0[0]); return o.last?.0 == x }
func b(_ o0: [(String, Int)]) -> Bool { var o = o0; o.append(o0[0]); return o.last?.0 == "a" }
func c<T: Equatable>(_ x: T, _ o0: [(T, Int)]) -> T? { var o = o0; o.append(o0[0]); return o.last?.0 }
func d<T: Equatable>(_ x: T, _ o: [(T, Int)]) -> T? { o.last?.0 }
struct Tr { var r = [1]; subscript(k: String) -> Int? { get { r.first } set { if let newValue { r = [newValue] } } }; subscript(i i: Int) -> [Int]? { get { r } set { } }; var p: Int? { get { 1 } set {} } }
func e() -> Int { var t = Tr(); t["q"]? += 1; return 1 }
func f() { var t = Tr(); t[i: 1]?.append(2); t.p? += 1; t["a"]! += 2 }
func g(_ s: String, _ t: inout Tr) { t[s]? += 1; t[s + "a"]! += 2 }
