final class K { var a = [1]; func f() -> Int { 1 }
  subscript(i: Int, by k: Int = 2, s: String = "x") -> Int { get { a[i * k] } set { a[i * k] = newValue } }
  subscript(d d: String, i: Int...) -> String { _read { yield d } _modify { var s = d; yield &s } }
  subscript<T>(t: T, line: Int = #line, name: StaticString = #function, all: [T] = []) -> T { get { t } set { a.append(line) } }
  subscript(p p: Int? = nil) -> S { get { S() } set { a = [p ?? 0] } } }
struct S { var n = 0, s = ""; subscript(k k: String = "k", j: Int = 1) -> Int { get { n } set { n = newValue } }; static subscript(x: Int = 3) -> Int { x } }
func g() -> Int { 1 }
func a(_ k: K, _ s: inout S) -> Int { k[1] = g(); k[k.f(), by: 1] += k[2, by: 1]; k[0, by: g()] = k[1, by: 3]; s[] = k.f(); s[k: "z"] += s[2]; return s[] + S[] }
func b(_ k: K, _ s: inout S) -> String { k[d: "e", 1, 2] += k[d: "f"]; k[d: ""] = "v"; k[3, by: 4] = 4; k["s"].append("t"); k[p: 1].n = 2; k[p: nil][] += 1; k[d: "g", 3].append("u"); swap(&k[1, by: 2], &s[]); return k["q"] + k[d: s.s] }
func c(_ k: K?) -> Int? { k?[1] = 2; k?[p: 3].s = "s"; return k?[p: 2][k: "a"] }
