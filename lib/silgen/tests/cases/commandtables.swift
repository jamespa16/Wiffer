// Tuples and optionals of functions as elements of literals.
struct Op { typealias F = (Int, Int) -> Int; static let all: [(name: String, f: F)] = [("add", { $0 + $1 }), ("sub", { $0 - $1 }), ("xor", { $0 ^ $1 }), ("min", { min($0, $1) })]; static let map: [String: F] = Dictionary(uniqueKeysWithValues: all.map { ($0.name, $0.f) }); static let d: [String: (pri: Int, f: F)] = ["+": (1, { $0 + $1 }), "*": (2, { $0 * $1 })] }
struct Cmd { let n: String, h: String, run: (inout Sh, [Substring]) throws -> Int }
struct Sh { var env: [String: String] = [:], out: [String] = [], jobs: [(id: Int, c: String)] = []; static let cmds: [Cmd] = [Cmd(n: "echo", h: "") { s, a in s.out.append(a.joined(separator: " ")); return 0 }, Cmd(n: "set", h: "k v") { s, a in guard a.count == 2 else { throw E.usage("set") }; s.env[String(a[0])] = String(a[1]); return 0 }, .init(n: "fail", h: "", run: { _, _ in 1 })]
 enum E: Error { case usage(String), unknown(Substring) }
 mutating func exec(_ l: String) throws -> Int { var a = l.split(separator: " "); for i in a.indices where a[i].first == "$" { a[i] = env[String(a[i].dropFirst())].map { $0[...] } ?? "" }; guard !a.isEmpty else { return 0 }; let n = a.removeFirst(); guard let c = Self.cmds.first(where: { $0.n == n }) else { throw E.unknown(n) }; return try c.run(&self, a) }
 mutating func run(_ s: String) -> [Int] { s.split(separator: ";").map { l in do { return try exec(String(l)) } catch E.usage(let u) { out.append("usage: " + u + " " + (Self.cmds.first { $0.n == u }?.h ?? "")); return 2 } catch { return 127 } } } }
func a() -> [Int] { var s = Sh(); return s.run("echo hi;set a b;echo $a;set;x;fail") + [s.out.count] }
func b(_ x: Int) -> Int { Op.all.reduce(x) { $1.f($0, 3) } + (Op.map["add"]?(1, 2) ?? 0) + (Op.d["*"]?.f(2, 3) ?? 0) }
func c(_ f: @escaping () -> Int) -> [(() -> Int)?] { [f, nil, { 1 }] }
func d(_ f: @escaping () -> Int) -> [((() -> Int), k: Int)?] { [(f, 1), nil, (f, k: 2)] }
func e(_ f: [(Int, (Int) -> Int)]) -> [(Int, (Int) -> Int)] { f + [(1, f[0].1), f[0]] }
