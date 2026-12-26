protocol Shape { associatedtype Unit: BinaryFloatingPoint; var area: Unit { get }; static var name: String { get }; func scaled(_ k: Unit) -> Self }
extension Shape { func doubled() -> Self { scaled(2) }; var info: String { "\(Self.name)" } }
struct Sq: Shape { var s: Double; var area: Double { s * s }; static let name = "sq"; func scaled(_ k: Double) -> Sq { .init(s: s * k) } }
struct Ci<T: BinaryFloatingPoint>: Shape { var r: T; var area: T { r * r * 3 }; static var name: String { "ci" }; func scaled(_ k: T) -> Self { Self(r: r * k) } }
func biggest<S: Shape>(_ xs: [S]) -> S? where S.Unit == Double { xs.max { $0.area < $1.area } }
func area(of s: some Shape) -> Int { Int(s.area.rounded(.up)) }
struct Stack<Element> { private var items: [Element] = []; var isEmpty: Bool { items.isEmpty }
    mutating func push(_ e: Element) { items.append(e) }
    @discardableResult mutating func pop() -> Element? { items.popLast() }
    func makeIterator() -> AnyIterator<Element> { var i = items.count; return AnyIterator { i -= 1; return i >= 0 ? self.items[i] : nil } } }
extension Stack: Sequence {}
extension Stack: ExpressibleByArrayLiteral { init(arrayLiteral xs: Element...) { items = xs } }
extension Stack: Equatable where Element: Equatable {}
infix operator |>: AdditionPrecedence
func |> <A, B>(a: A, f: (A) throws -> B) rethrows -> B { try f(a) }
prefix operator √
prefix func √ (x: Double) -> Double { x.squareRoot() }
struct Reader { var bytes: ArraySlice<UInt8>
    enum Fail: Error { case short(need: Int, have: Int), bad }
    mutating func take(_ n: Int) throws(Fail) -> ArraySlice<UInt8> { guard bytes.count >= n else { throw .short(need: n, have: bytes.count) }; defer { bytes = bytes.dropFirst(n) }; return bytes.prefix(n) }
    mutating func int<T: FixedWidthInteger>(_: T.Type = T.self) throws(Fail) -> T { try take(MemoryLayout<T>.size).reduce(0) { $0 << 8 | T(truncatingIfNeeded: $1) } }
    mutating func string() throws(Fail) -> String { let n = Int(try int(UInt16.self)); guard let s = String(validating: try take(n), as: UTF8.self) else { throw Fail.bad }; return s } }
enum Token: Equatable { case int(Int), id(Substring), sym(Character), end }
struct Lexer { let src: String; var at: String.Index; init(_ s: String) { src = s; at = s.startIndex }
    mutating func next() -> Token { while at < src.endIndex, src[at].isWhitespace { src.formIndex(after: &at) }
        guard at < src.endIndex else { return .end }
        let start = at
        func scan(_ ok: (Character) -> Bool) -> Substring { while at < src.endIndex, ok(src[at]) { at = src.index(after: at) }; return src[start..<at] }
        switch src[at] { case "0"..."9": return .int(scan(\.isNumber).reduce(0) { $0 * 10 + ($1.wholeNumberValue ?? 0) })
        case let c where c.isLetter || c == "_": return .id(scan { $0.isLetter || $0.isNumber || $0 == "_" })
        case let c: at = src.index(after: at); return .sym(c) } } }
func go() throws {
    var s: Stack = [1, 2, 3]; s.push(4); s.pop(); let same = s == [1, 2, 3]
    let list = s.map { $0 * 2 }.filter { $0 % 4 != 0 }.reversed() as [Int]
    let q = 16.0 |> { √$0 } |> Int.init |> { [$0, $0 + 1] }
    let b = biggest([Sq(s: 1), Sq(s: 3)])?.doubled().info ?? "none"
    var r = Reader(bytes: [0, 2, 104, 105, 1][...]); let str = try r.string(); let n = try r.int() as UInt8
    do { _ = try r.int(UInt32.self) } catch .short(let need, _) where need > 3 { } catch { throw error }
    var lx = Lexer("ab + 12"); var toks: [Token] = []; repeat { toks.append(lx.next()) } while toks.last != .end
    let grouped = Dictionary(grouping: toks) { t -> Int in switch t { case .int: 0; case .id, .sym: 1; case .end: 2 } }.mapValues(\.count)
    let sorted = grouped.sorted(by: { $0.key < $1.key }).map(\.value); let (lo, hi) = (sorted.min()!, sorted.max()!)
    let tuple = zip(sorted, list).enumerated().map { i, p in i * p.0 + p.1 }.reduce(0, &+)
    let nested = (0..<3).flatMap { i in (0..<i).map { j in (i, j) } }.first { $0 == (2, 1) }
    _ = (same, list, q, b, str, n, lo, hi); print("\(tuple) \(nested?.0 ?? 0) \(area(of: Ci(r: Float(2))))")
}
public struct Color: Hashable, Sendable { public var r, g, b, a: UInt8
    public init(_ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8 = 255) { self.r = r; self.g = g; self.b = b; self.a = a }
    public init?(hex s: Substring) { let d = s.compactMap(\.hexDigitValue); guard d.count == s.count else { return nil }
        switch d.count { case 3: self.init(UInt8(d[0] * 17), UInt8(d[1] * 17), UInt8(d[2] * 17)); case 6, 8: func b(_ i: Int) -> UInt8 { UInt8(d[i * 2] << 4 | d[i * 2 + 1]) }; self.init(b(0), b(1), b(2), d.count == 8 ? b(3) : 0xff); default: return nil } }
    var argb: UInt32 { [a, r, g, b].reduce(0) { $0 << 8 | UInt32($1) } }
    static func mix(_ x: Color, _ y: Color, _ t: Float) -> Color { func m(_ p: KeyPath<Color, UInt8>) -> UInt8 { UInt8((Float(x[keyPath: p]) * (1 - t) + Float(y[keyPath: p]) * t).rounded()) }; return Color(m(\.r), m(\.g), m(\.b), m(\.a)) } }
struct Rect: Equatable { var x = 0, y = 0, w = 0, h = 0; var isEmpty: Bool { w <= 0 || h <= 0 }; var maxX: Int { x + w }; var maxY: Int { y + h }
    func intersection(_ o: Rect) -> Rect? { let x0 = max(x, o.x), y0 = max(y, o.y); let r = Rect(x: x0, y: y0, w: min(maxX, o.maxX) - x0, h: min(maxY, o.maxY) - y0); return r.isEmpty ? nil : r }
    static func | (a: Rect, b: Rect) -> Rect { a.isEmpty ? b : b.isEmpty ? a : { let x = min(a.x, b.x), y = min(a.y, b.y); return Rect(x: x, y: y, w: max(a.maxX, b.maxX) - x, h: max(a.maxY, b.maxY) - y) }() }
    func inset(by d: Int...) -> Rect { let (t, r, b, l) = switch d.count { case 1: (d[0], d[0], d[0], d[0]); case 2: (d[0], d[1], d[0], d[1]); case 4: (d[0], d[1], d[2], d[3]); default: (0, 0, 0, 0) }; return .init(x: x + l, y: y + t, w: w - l - r, h: h - t - b) } }
final class Bitmap { let width, height: Int; private let px: UnsafeMutablePointer<UInt32>
    init(width: Int, height: Int, fill: Color = .init(0, 0, 0)) { (self.width, self.height) = (width, height); px = .allocate(capacity: width * height); px.initialize(repeating: fill.argb, count: width * height) }
    deinit { px.deinitialize(count: width * height); px.deallocate() }
    func fill(_ r: Rect, _ c: Color) { guard let r = r.intersection(Rect(w: width, h: height)) else { return }; for y in r.y..<r.maxY { let row = px + y * width; for x in r.x..<r.maxX { row[x] = c.argb } } }
    func withRow<R>(_ y: Int, _ f: (UnsafeMutableBufferPointer<UInt32>) throws -> R) rethrows -> R { try f(.init(start: px + y * width, count: width)) }
    lazy var checksum: UInt32 = (0..<width * height).reduce(into: 5381) { $0 = $0 &* 33 ^ px[$1] } }
class View { var frame: Rect { didSet { if frame != oldValue { needsLayout = true } } }; fileprivate(set) var subviews: [View] = []; unowned(unsafe) var superview: View?; var needsLayout = true; var background: Color?; var onClick: ((View, _ at: (x: Int, y: Int)) -> Bool)?
    init(frame: Rect = Rect()) { self.frame = frame }
    func add(_ vs: View...) -> Self { for v in vs where v !== self { v.superview = self; subviews.append(v) }; return self }
    func hit(_ x: Int, _ y: Int) -> View? { guard 0..<frame.w ~= x, 0..<frame.h ~= y else { return nil }; for v in subviews.reversed() { if let h = v.hit(x - v.frame.x, y - v.frame.y) { return h } }; return self }
    func layout() { needsLayout = false; subviews.filter(\.needsLayout).forEach { $0.layout() } }
    func draw(in b: Bitmap, at o: (x: Int, y: Int) = (0, 0)) { let r = Rect(x: o.x + frame.x, y: o.y + frame.y, w: frame.w, h: frame.h); background.map { b.fill(r, $0) }; subviews.forEach { $0.draw(in: b, at: (r.x, r.y)) } } }
class VStack: View { var spacing: Int; init(spacing: Int = 4, _ content: [View]) { self.spacing = spacing; super.init(); _ = content.reduce(self as View) { $0.add($1) } }
    override func layout() { var y = 0; for v in subviews { v.frame = Rect(x: 0, y: y, w: frame.w, h: v.frame.h); y += v.frame.h + spacing }; super.layout() } }
extension View { func ancestors() -> some Sequence<View> { sequence(first: self, next: { $0.superview }) }; func first<V: View>(_: V.Type, where p: (V) -> Bool = { _ in true }) -> V? { for v in subviews { if let v = v as? V, p(v) { return v }; if let d = v.first(V.self, where: p) { return d } }; return nil } }
struct Style { var props: [Prop: Value] = [:]; enum Prop: String { case color, width, margin }; enum Value { case color(Color), px(Double), auto, list([Value]) }
    subscript<T>(_ p: Prop, _ f: (Value) -> T?) -> T? { props[p].flatMap(f) }; mutating func merge(_ o: Style) { props.merge(o.props) { _, new in new } }
    static func parse(_ s: String) -> Style { var out = Style(); for d in s.split(separator: ";") { let kv = d.split(separator: ":", maxSplits: 1); guard kv.count == 2, let p = Prop(rawValue: String(kv[0].filter { !$0.isWhitespace })) else { continue }; out.props[p] = value(kv[1]) }; return out }
    private static func value(_ s: Substring) -> Value { let parts = s.split(separator: " "); if parts.count > 1 { return .list(parts.map(value)) }; let t = parts.first ?? ""; if t == "auto" { return .auto }; if t.first == "#", let c = Color(hex: t.dropFirst()) { return .color(c) }; return .px(Double(Int(t.prefix { $0.isNumber }) ?? 0)) } }
func demo() -> String {
    var clicks: [String] = []; let a = View(frame: Rect(h: 10)), b = View(frame: .init(h: 20)); a.background = Color(255, 0, 0); b.onClick = { [weak a] v, at in clicks.append("\(at.x),\(at.y) \(a === v)"); return true }
    let root = VStack([a, b]); root.frame = Rect(w: 50, h: 60); root.layout(); let bmp = Bitmap(width: 64, height: 64); root.draw(in: bmp)
    if let v = root.hit(3, 20), let f = v.onClick, f(v, (x: 3, y: 6)) { clicks.append("\(v.ancestors().map(\.frame.h))") }
    var s = Style.parse("color: #f80; width: 12px; margin: 1px auto"); s.merge(.parse("width:auto")); let c = s[.color] { if case .color(let c) = $0 { c } else { nil } }, isAuto = if case .auto? = s.props[.width] { true } else { false }
    let mid = Color.mix(c ?? .init(0, 0, 0), .init(255, 255, 255), 0.5); let red = bmp.withRow(2) { r in r.lazy.filter { $0 == a.background?.argb }.count }
    return "\(clicks) \(mid.argb) \(isAuto) \(red) \(root.first(View.self) { $0.frame.h == 20 } === b) \((a.frame | b.frame).inset(by: 1, 2))" }
