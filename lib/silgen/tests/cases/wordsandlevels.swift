// Interpolation, ranges, and strings taken apart.
struct V: CustomStringConvertible { var x = 1, y = 2; var description: String { "(\(x), \(y))" } }
enum Level: Int, CaseIterable, Comparable { case low = 1, mid = 5, high; static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }; var name: String { switch self { case .low: "l"; case .mid: "m"; case .high: "h" } } }
enum Word: String { case yes, no = "NO", maybe }
func a(_ v: V, _ l: Level) -> String { "v=\(v) l=\(l.name) \(l.rawValue + 1)\(v.x > 1 ? "+" : "-")\n\("a" + "b")" }
func b(_ s: String) -> [String] { s.split(separator: ",", omittingEmptySubsequences: false).map { p in String(p.drop { $0 == " " }) } }
func c(_ s: String) -> Int? { guard let i = s.firstIndex(of: "="), i > s.startIndex else { return nil }; let k = s[..<i], v = s[s.index(after: i)...]; return k == "n" ? Int(v) : v.isEmpty ? nil : v.count }
func d(_ l: Level?) -> String { switch l { case .low?: "a"; case .some(let x) where x > .low: x.name; case nil: "n"; default: "" } }
func e() -> [Level] { Level.allCases.filter { $0 >= .mid }.sorted(by: >) }
func f(_ w: String) -> Int { switch Word(rawValue: w) { case .yes: 1; case .no: 2; case .maybe?: 3; case nil: Word.no.rawValue.count } }
func g(_ c: Character, _ u: Unicode.Scalar) -> Bool { c.isNumber || c == "x" || ("a"..."z").contains(c) || (0x30...0x39) ~= u.value }
func h(_ n: Int) -> Int { switch n { case ..<0: -1; case 0: 0; case 1...9, 20: 1; case let x where x.isMultiple(of: 7): 7; case 100...: 3; default: 2 } }
func i(_ a: ArraySlice<UInt8>) -> UInt32 { a.prefix(4).enumerated().reduce(0) { $0 | UInt32($1.element) << (8 * UInt32($1.offset)) } }
func j(_ s: Substring) -> String { var o = ""; for (n, c) in s.utf8.enumerated() where c != 32 { o.unicodeScalars.append(Unicode.Scalar(c)); if n & 1 == 0 { o += "." } }; return o }
