struct E1: Error { var n = 0 }
struct N { var id = 0; static let none = N(); var isEmpty: Bool { id == 0 } }
final class K { static let rows: [Int] = [1]; static func ok(_ x: Int) -> Bool { x > 0 }
    var sum = 0
    func build() { for r in Self.rows { sum += r }; if Self.ok(Self.rows.count) { sum = 1 } } }
struct D { enum Kind { case a, b }
    var k: Kind; var list: [(name: N, inh: [N], def: Q?, reqs: [Int])] = []; var cases: [C] = []; var has = false }
struct C { var name: N; var ind = false; var payload: Q? = nil }
func wh(_ q: Q, close: UInt8 = 0) throws(E1) -> [Int] { if q.c == close { throw E1() }; return [] }
final class Q {
    var c: UInt8 = 0, skips = false, pos = 0
    var decls: [D] = []
    var aliases: [Int: (parameters: [Int], type: N, isLibrary: Bool)] = [:]
    func word() throws(E1) -> N { if c == 0 { throw E1() }; return N(id: Int(c)) }
    func type() throws(E1) -> Q { if c == 0 { throw E1() }; return self }
    func accept(_ x: UInt8) -> Bool { c == x }
    func ident() -> Bool { c > 9 }
    func ext(_ t: Int) -> Int {
        var t = t
        for _ in 0 ..< 8 {
            guard decls.isEmpty, let a = aliases[t], !a.type.isEmpty else { break }
            t = a.type.id == 3 ? a.type.id : a.parameters.count
        }
        return t
    }
    func m1(_ scopes: inout [(decl: Int, path: N)]) {
        let outer = scopes.last?.path ?? .none
        let decl = scopes.last?.decl ?? -1
        if !scopes.isEmpty && outer.isEmpty { return }
        c = UInt8(decl + 1)
    }
    func m2(_ decl: Int, _ q: Q) throws(E1) {
        guard decl >= 0 && decls[decl].k != .a else { return }
        let name = try word()
        let def = q.accept(0x3d) ? try q.type() : Q?.none
        decls[decl].list.append((name, [name], def, try wh(q, close: 10)))
    }
    func m3(_ decl: Int, _ q: Q) throws(E1) {
        repeat {
            var c = C(name: try q.word(), ind: skips || decl > 2)
            if q.c == 0x28 {
                q.skips = true
                defer { q.skips = false }
                c.payload = try q.type()
            }
            decls[decl].cases.append(c)
        } while q.accept(0x2c)
    }
    func m4(_ p: UnsafePointer<UInt8>) throws(E1) {
        while true {
            let start = pos
            while ident() { pos += 1 }
            if pos == start { return }
            let word = UnsafeBufferPointer(start: p + start, count: pos - start)
            func isWord(_ s: StaticString) -> Bool { word.count == s.utf8CodeUnitCount && word.elementsEqual(UnsafeBufferPointer(start: s.utf8Start, count: s.utf8CodeUnitCount)) }
            if isWord("static") { skips = true; continue }
            let kind: D.Kind
            if isWord("struct") { kind = .a }
            else if isWord("class") || isWord("actor") {
                if accept(3) || accept(4) { skips = true; continue }
                kind = .b
            } else if isWord("ext") { skips = false; return }
            else { return }
            decls.append(D(k: kind))
        }
    }
    func m5(_ scopes: inout [(decl: Int, path: N)]) throws(E1) {
        scopes.append((-1, try word()))
        let decl = scopes[scopes.count - 1].path.id
        scopes[scopes.count - 1].decl = decl
        var params: [N] = []
        if c == 3 { params = [try word()] }
        c = UInt8(params.count)
    }
}
struct Ctx { subscript(_ n: N) -> D.Kind { n.id > 0 ? .a : .b }; subscript(_ s: String) -> Int { s.utf8.count }; func f(_ s: String) -> Int { 1 } }
func idx(_ c: Ctx, _ d: [Int: (parameters: [Int], type: N, name: String)], _ t: Int) -> N {
    guard let a = d[t] else { return N() }
    if c[a.type] == .a, c[a.name] > c.f(a.name) { return a.type }
    return c[a.type] == .b ? a.type : N(id: 7)
}
class Dy { class var v: Int { 1 }; static let w = 3; func f() -> Int { type(of: self).v + type(of: self).w + Self.v } }
