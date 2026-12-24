// UI, drivers, protocols with state.
protocol View: AnyObject { associatedtype Model; var model: Model { get set }; var frame: Rect { get }; func draw(in c: inout Canvas); func hit(_ p: Point) -> Bool }
extension View { func hit(_ p: Point) -> Bool { frame.contains(p) }; func with(_ f: (inout Model) -> Void) -> Self { f(&model); return self } }
struct Point: Equatable { var x = 0, y = 0; static func + (a: Point, b: Point) -> Point { .init(x: a.x + b.x, y: a.y + b.y) }; static prefix func - (a: Point) -> Point { Point(x: -a.x, y: -a.y) }; static func += (a: inout Point, b: Point) { a = a + b } }
struct Rect: Equatable { var origin = Point(); var size: (w: Int, h: Int) { didSet { size.w = max(0, size.w) } }
  static func == (a: Rect, b: Rect) -> Bool { a.origin == b.origin && a.size == b.size }
  var center: Point { get { origin + Point(x: size.w / 2, y: size.h >> 1) } set { origin += newValue + -center } }
  func contains(_ p: Point) -> Bool { origin.x..<(origin.x + size.w) ~= p.x && (origin.y..<origin.y + size.h).contains(p.y) }
  func inset(by d: Int = 1) -> Rect? { let r = Rect(origin: origin + .init(x: d, y: d), size: (size.w - 2 * d, size.h - 2 * d)); return r.size.w > 0 && r.size.h > 0 ? r : nil } }
struct Canvas { private(set) var px: [UInt32]; let w: Int; var clip: Rect?; init(w: Int, h: Int) { (self.w, px) = (w, Array(repeating: 0xff00_0000, count: w * h)) }
  mutating func fill(_ r: Rect, _ color: UInt32, blend: ((UInt32, UInt32) -> UInt32)? = nil) { let h = px.count / w; for y in max(r.origin.y, 0)..<min(r.origin.y + r.size.h, h) { for x in max(r.origin.x, 0)..<min(r.origin.x + r.size.w, w) where clip?.contains(Point(x: x, y: y)) ?? true { px[y * w + x] = blend?(px[y * w + x], color) ?? color } } }
  mutating func clipped<R>(to r: Rect, _ f: (inout Canvas) -> R) -> R { let old = clip; clip = r; defer { clip = old }; return f(&self) } }
class Widget<M>: View { var model: M { didSet { dirty = true } }; var frame: Rect; fileprivate(set) var dirty = true; var kids: [any View] = []; var onClick: ((Widget<M>, Point) -> Void)?; private weak var _dummy: AnyObject?
  init(_ m: M, _ f: Rect) { model = m; frame = f }; convenience init(_ m: M) { self.init(m, Rect(size: (10, 10))) }
  func draw(in c: inout Canvas) { c.fill(frame, 0xffff_ffff) { a, b in (a >> 1 & 0x7f7f_7f7f) &+ (b >> 1 & 0x7f7f_7f7f) }; for k in kids { c.clipped(to: frame) { k.draw(in: &$0) } }; dirty = false }
  func click(_ p: Point) -> Bool { guard hit(p) else { return false }; if let onClick { onClick(self, p) } else { kids.lazy.reversed().first { $0.hit(p) }?.poke() }; return true } }
extension View { func poke() {}; var typeName: Int { MemoryLayout<Model>.size } }
final class Slider: Widget<Double> { var range: ClosedRange<Double> = 0...1; override var model: Double { get { super.model } set { super.model = min(max(newValue, range.lowerBound), range.upperBound) } }
  override func draw(in c: inout Canvas) { super.draw(in: &c); var knob = frame; knob.size.w = Int(Double(frame.size.w) * (model - range.lowerBound) / (range.upperBound - range.lowerBound)); c.fill(knob, .max) } }
struct Regs { let base: UInt; subscript<T: FixedWidthInteger>(_ off: UInt, as _: T.Type = UInt32.self) -> T { get { UnsafePointer<T>(bitPattern: base + off)!.pointee } nonmutating set { UnsafeMutablePointer<T>(bitPattern: base + off)!.pointee = newValue } }
  func bit(_ off: UInt, _ n: Int) -> Bool { self[off] & (1 as UInt32) << n != 0 }; func wait(_ off: UInt, for f: (UInt32) -> Bool, tries: Int = 1_000) -> Bool { for _ in 0..<tries { if f(self[off]) { return true } }; return false } }
struct Ring<T> { private var a: [T?]; private var head = 0, n = 0; init(_ cap: Int) { a = .init(repeating: nil, count: cap) }; var isFull: Bool { n == a.count }
  mutating func push(_ x: T) -> Bool { if isFull { return false }; a[(head + n) % a.count] = x; n += 1; return true }
  mutating func pop() -> T? { guard n > 0 else { return nil }; defer { (head, n) = ((head + 1) % a.count, n - 1) }; return a[head].take() } }
extension Ring: Sequence { func makeIterator() -> AnyIterator<T> { var i = 0; return AnyIterator { [self] in guard i < n else { return nil }; defer { i += 1 }; return a[(head + i) % a.count] } } }
func scene(_ log: @escaping (String) -> Void) -> [Widget<Int>] { let ws = (0..<3).map { i in Widget(i, Rect(origin: .init(x: i * 10), size: (w: 8, h: 8))) }
  for (i, w) in ws.enumerated() { w.onClick = { [weak w] me, p in guard let w, me === w else { return }; w.model += 1; log("\(i): \(w.model) at \(p.x),\(p.y)") }; w.kids += [Slider(0.5), Widget("t", w.frame.inset() ?? w.frame)] as [any View] }
  ws.first?.with { $0 *= 2 }.kids.removeAll { ($0 as? Slider)?.range.contains(2) == false }; ws[1].frame.center.x += 5; ws[0].frame.size = (3, 4); return ws.sorted { ($0.model, $0.frame.origin.x) > ($1.model, $1.frame.origin.x) } }
