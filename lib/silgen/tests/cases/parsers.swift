// A JSON parser with typed throws.
struct JSON { enum V { case null, bool(Bool), num(Double), str(String), arr([V]), obj([(String, V)]) }; enum E: Error { case at(Int, String) }
 var s: [UInt8], i = 0; init(_ t: String) { s = Array(t.utf8) }
 mutating func ws() { while i < s.count, s[i] == 32 || s[i] == 10 { i += 1 } }
 mutating func eat(_ c: UInt8) throws(E) { ws(); guard i < s.count, s[i] == c else { throw .at(i, "want \(Character(UnicodeScalar(c)))") }; i += 1 }
 mutating func val() throws(E) -> V { ws(); guard i < s.count else { throw .at(i, "end") }; switch s[i] { case UInt8(ascii: "n"): i += 4; return .null; case UInt8(ascii: "t"), UInt8(ascii: "f"): defer { i += s[i] == 116 ? 4 : 5 }; return .bool(s[i] == 116); case UInt8(ascii: "\""): return .str(try str()); case UInt8(ascii: "["): return try arr(); case UInt8(ascii: "{"): return .obj(try obj()); case let c where c == 45 || (48...57).contains(c): return num(); default: throw .at(i, "?") } }
 mutating func str() throws(E) -> String { try eat(34); let b = i; while i < s.count, s[i] != 34 { i += 1 }; guard i < s.count else { throw .at(b, "open") }; defer { i += 1 }; return String(decoding: s[b..<i], as: UTF8.self) }
 mutating func arr() throws(E) -> V { try eat(91); var o: [V] = []; ws(); if s[i] == 93 { i += 1; return .arr(o) }; repeat { o.append(try val()); ws() } while next(44); try eat(93); return .arr(o) }
 mutating func obj() throws(E) -> [(String, V)] { try eat(123); var o: [(String, V)] = []; repeat { let k = try str(); try eat(58); o.append((k, try val())); ws() } while next(44); try eat(125); return o }
 mutating func next(_ c: UInt8) -> Bool { if i < s.count, s[i] == c { i += 1; return true }; return false }
 mutating func num() -> V { var v = 0.0, n = false; if s[i] == 45 { n = true; i += 1 }; while i < s.count, case 48...57 = s[i] { v = v * 10 + Double(s[i] - 48); i += 1 }; return .num(n ? -v : v) } }
extension JSON.V { subscript(k: String) -> JSON.V? { guard case .obj(let o) = self else { return nil }; return o.first { $0.0 == k }?.1 }; var count: Int { switch self { case .arr(let a): a.count; case .obj(let o): o.count; default: 0 } } }
func a(_ t: String) -> Int { var j = JSON(t); do { let v = try j.val(); return v["a"]?["b"]?.count ?? v.count } catch { switch error { case .at(let i, _): return i } } }
