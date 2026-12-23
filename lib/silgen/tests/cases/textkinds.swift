// Characters, substrings, interpolation of our own, multi-line literals.
func a(_ s: String) -> [String: Int] { var d: [String: Int] = [:]; for w in s.split(separator: " ") { d[String(w), default: 0] += 1 }; return d }
func b(_ s: String) -> String { var o = ""; for (i, c) in s.enumerated() { if i % 2 == 0 { o += c.uppercased() } else { o.append(c) } }; return o + String(s.reversed()) }
func c(_ s: String) -> Int? { guard let i = s.firstIndex(of: ":") else { return nil }; let k = s[..<i], v = s[s.index(after: i)...]; return k == "n" ? Int(v) : k.count }
func d(_ s: Substring) -> (Character, Int)? { guard let f = s.first, f.isLetter || f == "_" else { return nil }; var n = 0; for u in s.unicodeScalars { n = n &* 31 &+ Int(u.value) }; return (f, n) }
func e(_ x: Double, _ n: Int) -> String { let i = Int(x), f = Int((x - Double(i)) * 100); return "\(i).\(f < 10 ? "0" : "")\(f) \(n, h: 2)" }
extension DefaultStringInterpolation { mutating func appendInterpolation(_ n: Int, h: Int) { let s = String(n, radix: 16); appendLiteral(String(repeating: "0", count: max(0, h - s.count))); appendInterpolation(s) } }
func f(_ s: String) -> Bool { s.hasPrefix("a") && !s.hasSuffix("b") || s.contains { $0 == "c" } || s < "d" }
func g(_ s: inout String) { s.insert("x", at: s.startIndex); s.removeLast(); s.append(contentsOf: "yz"); s.replaceSubrange(s.startIndex..<s.index(s.startIndex, offsetBy: 1), with: "__") }
let multi = """
  a "quoted"
    b \(1 + 1)\t\u{41}
  """
func h(_ c: Character) -> Int { switch c { case "0"..."9": Int(c.asciiValue! - 48); case "a", "A": 10; case let x where x.isWhitespace: -1; default: -2 } }
func i(_ s: String) -> [UInt8] { Array(s.utf8.prefix { $0 != 0 }) + s.utf8CString.map { UInt8(bitPattern: $0) } }
