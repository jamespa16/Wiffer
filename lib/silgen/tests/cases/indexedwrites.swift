// The same with generic and several indices.
struct Tr<K> { var r = [1]; var kk: K; subscript(k: K) -> [Int]? { get { r } set { if let newValue { r = newValue } } }; subscript(a: String, b: [Int], c: Int) -> [Int]? { get { r } set { } } }
func e<K>(_ t: inout Tr<K>, _ k: K, _ o: String) { t[k]?.append(1); t[o, [1], 2]?.append(1); t[o + "", t.r, 3]?[1] += 1 }
