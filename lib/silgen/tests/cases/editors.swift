// a small text editor, a tokenizer with a state machine, a B-tree, an event loop
struct Tok: Equatable { enum Kind: UInt8 { case id, num, op, str, eof }; var kind: Kind; var range: Range<Int>; var text: Substring.UTF8View? = nil; static func == (a: Tok, b: Tok) -> Bool { (a.kind, a.range) == (b.kind, b.range) } }
struct Lexer: Sequence, IteratorProtocol { let src: [UInt8]; private(set) var i = 0; private var done = false; init(_ s: some StringProtocol) { src = .init(s.utf8) }
    static let ops: Set<UInt8> = Set("+-*/()=".utf8)
    mutating func next() -> Tok? { while i < src.count, src[i] == 32 || src[i] == 10 { i &+= 1 }; guard i < src.count else { if done { return nil }; done = true; return Tok(kind: .eof, range: i..<i) }; let s = i; let k: Tok.Kind
        switch src[i] { case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "_"): repeat { i += 1 } while i < src.count && (src[i] | 0x20 >= 97 || src[i] == 95); k = .id
        case let c where Self.ops.contains(c): i += 1; k = .op
        case 34: i += 1; while i < src.count, src[i] != 34 { i += src[i] == 92 ? 2 : 1 }; i = Swift.min(i + 1, src.count); k = .str
        case 48...57: while i < src.count, (48...57) ~= src[i] { i += 1 }; k = .num
        default: i += 1; return next() }
        return Tok(kind: k, range: s..<i) } }
final class BTree<K: Comparable, V> { final class Node { var keys: [K] = [], vals: [V] = [], kids: [Node] = []; var isLeaf: Bool { kids.isEmpty }; func find(_ k: K) -> (Int, Bool) { var lo = 0, hi = keys.count; while lo < hi { let m = (lo + hi) >> 1; if keys[m] == k { return (m, true) }; if keys[m] < k { lo = m + 1 } else { hi = m } }; return (lo, false) }
        func split() -> (K, V, Node) { let m = keys.count / 2, r = Node(); r.keys = Array(keys[(m + 1)...]); r.vals = Array(vals[(m + 1)...]); if !isLeaf { r.kids = Array(kids[(m + 1)...]); kids.removeSubrange((m + 1)...) }; let k = keys[m], v = vals[m]; keys.removeSubrange(m...); vals.removeSubrange(m...); return (k, v, r) } }
    private var root = Node(); private(set) var count = 0; let order: Int; init(order: Int = 4) { self.order = order }
    subscript(k: K) -> V? { get { var n = root; while true { let (i, hit) = n.find(k); if hit { return n.vals[i] }; if n.isLeaf { return nil }; n = n.kids[i] } } set { guard let newValue else { return }; if let (k, v, r) = insert(k, newValue, root) { let n = Node(); n.keys = [k]; n.vals = [v]; n.kids = [root, r]; root = n } } }
    private func insert(_ k: K, _ v: V, _ n: Node) -> (K, V, Node)? { let (i, hit) = n.find(k); if hit { n.vals[i] = v; return nil }; if n.isLeaf { n.keys.insert(k, at: i); n.vals.insert(v, at: i); count += 1 } else if let (k, v, r) = insert(k, v, n.kids[i]) { n.keys.insert(k, at: i); n.vals.insert(v, at: i); n.kids.insert(r, at: i + 1) }; return n.keys.count > order ? n.split() : nil }
    func each(_ f: (K, V) throws -> Bool) rethrows { func go(_ n: Node) throws -> Bool { for i in 0...n.keys.count { if !n.isLeaf, try !go(n.kids[i]) { return false }; if i < n.keys.count, try !f(n.keys[i], n.vals[i]) { return false } }; return true }; do { _ = try go(root) } catch { fatalError() } } }
struct Editor { var lines: [[UInt8]] = [[]], cur = (row: 0, col: 0), undo: [(Editor) -> Editor] = []; var line: [UInt8] { get { lines[cur.row] } _modify { yield &lines[cur.row] } }
    enum Key { case char(UInt8), left, right, enter, back, undo, move(by: (Int, Int)) }
    mutating func press(_ k: Key) { let old = (lines, cur); defer { if cur.row >= lines.count { cur.row = lines.count - 1 } }; switch k { case .char(let c): line.insert(c, at: cur.col); cur.col += 1; case .left where cur.col > 0: cur.col -= 1; case .right where cur.col < line.count: cur.col += 1; case .left, .right: break
        case .enter: let rest = Array(line[cur.col...]); line.removeSubrange(cur.col...); lines.insert(rest, at: cur.row + 1); cur = (cur.row + 1, 0)
        case .back: guard cur.col > 0 || cur.row > 0 else { return }; if cur.col > 0 { cur.col -= 1; line.remove(at: cur.col) } else { let l = lines.remove(at: cur.row); cur.row -= 1; cur.col = line.count; line += l }
        case .undo: if let u = undo.popLast() { self = u(self) }; return
        case .move(by: let (dr, dc)): cur = (Swift.max(0, cur.row + dr), Swift.max(0, cur.col + dc)); return }
        undo.append { e in var e = e; (e.lines, e.cur) = old; return e } } }
func run(_ s: String) -> Int { let t = BTree<Int, String>(); for (i, tok) in Lexer(s).enumerated() where tok.kind != .op { t[tok.range.lowerBound] = "\(tok.kind.rawValue)" + (tok == Tok(kind: .id, range: 0..<i) ? "!" : "") }; var e = Editor(); for c in s.utf8 { e.press(c == 10 ? .enter : .char(c)) }; e.press(.back); e.press(.undo); e.press(.move(by: (-1, 2))); var n = e.lines.count; t.each { k, v in n += k + v.utf8.count; return n < 100 }; return n + (t[3]?.utf8.count ?? t.count) }
