// Protocols with associated types that encode and decode bytes, errors with values.
protocol Codec { associatedtype V; static func dec(_ b: ArraySlice<UInt8>) throws -> (V, Int); func enc(_ v: V, into: inout [UInt8]) }
enum CErr: Error, Equatable { case short(need: Int, have: Int), bad }
struct U16: Codec { static func dec(_ b: ArraySlice<UInt8>) throws -> (UInt16, Int) { guard b.count >= 2 else { throw CErr.short(need: 2, have: b.count) }; let i = b.startIndex; return (UInt16(b[i]) << 8 | UInt16(b[i + 1]), 2) }; func enc(_ v: UInt16, into o: inout [UInt8]) { o += [UInt8(v >> 8), UInt8(truncatingIfNeeded: v)] } }
struct Many<C: Codec>: Codec { let c: C; static func dec(_ b: ArraySlice<UInt8>) throws -> ([C.V], Int) { var o: [C.V] = [], at = b.startIndex; while at < b.endIndex { let (v, n) = try C.dec(b[at...]); o.append(v); at += n }; return (o, at - b.startIndex) }; func enc(_ v: [C.V], into o: inout [UInt8]) { v.forEach { c.enc($0, into: &o) } } }
func a(_ b: [UInt8]) -> [UInt16] { do { return try Many<U16>.dec(b[...]).0 } catch let e as CErr where e == .bad { return [] } catch CErr.short(let n, _) { return [UInt16(n)] } catch { return [1] } }
func b() -> [UInt8] { var o = [UInt8](); Many(c: U16()).enc([1, 0x203], into: &o); return o }
func c<S: Sequence>(_ s: S) -> [S.Element: Int] where S.Element: Hashable { var d: [S.Element: Int] = [:]; for x in s { d[x, default: 0] += 1 }; return d }
func d(_ s: String) -> [(key: Character, value: Int)] { c(s).sorted { ($0.value, $1.key) > ($1.value, $0.key) } }
