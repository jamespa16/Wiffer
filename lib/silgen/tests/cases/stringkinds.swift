// Strings: interpolated, raw, over lines, substrings and characters.
func a(_ s: String) -> String { var o = ""; for c in s where c != " " { o.append(c) }; return "\(o)-\(s.count) \(1.5 > 1)" + #"raw\#(o)"# + """
  multi
    line \(s)
  """ }
func b(_ s: Substring) -> Int { guard let i = s.firstIndex(of: "x"), i != s.endIndex else { return -1 }; defer { print("d") }; return s[..<i].utf8.count }
func c(_ c: Character) -> Bool { c.isLetter || ("a"..."z").contains(c) }
func d(_ x: Int) -> StaticString { x > 1 ? "a" : "b" }
func e() -> [UInt8] { Array("abc".utf8) + [UInt8(ascii: "x")] }
