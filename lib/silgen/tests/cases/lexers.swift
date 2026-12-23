// A lexer over a string, characters, enums with raw values.
struct Tok: Equatable { enum Kind: UInt8, CaseIterable { case num = 1, plus, end }; var kind: Kind; var text: Substring }
struct Lexer: IteratorProtocol, Sequence { let s: String; var i: String.Index; init(_ s: String) { self.s = s; i = s.startIndex }
 mutating func next() -> Tok? { while i < s.endIndex, s[i] == " " { i = s.index(after: i) }; guard i < s.endIndex else { return nil }; let b = i; if s[i].isNumber { while i < s.endIndex, s[i].isNumber { s.formIndex(after: &i) }; return Tok(kind: .num, text: s[b..<i]) }; i = s.index(i, offsetBy: 1); return Tok(kind: .plus, text: s[b..<i]) } }
func a(_ s: String) -> Int { Lexer(s).filter { $0.kind == .num }.compactMap { Int($0.text) }.reduce(into: 0) { $0 += $1 } }
func b(_ s: StaticString, _ u: [UInt8]) -> Bool { u.elementsEqual(UnsafeBufferPointer(start: s.utf8Start, count: s.utf8CodeUnitCount)) && String(decoding: u, as: UTF8.self) == "\(s)" }
func c(_ k: Tok.Kind?) -> Int { Tok.Kind.allCases.firstIndex { $0 == k } ?? Int(Tok.Kind(rawValue: 9)?.rawValue ?? 0) }
func d(_ c: Character, _ u: Unicode.Scalar) -> Bool { c == "é" || "a"..."z" ~= c || u.value == 0x41 || c.unicodeScalars.contains(u) }
func e(_ s: String) -> [String] { s.split(separator: ",", omittingEmptySubsequences: false).map(String.init).sorted(by: >) + [s.lowercased(), String(s.reversed()), String(repeating: "x", count: 3)] }
