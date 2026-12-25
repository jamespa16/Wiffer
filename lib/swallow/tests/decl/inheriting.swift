class Ed { init(_ r: Int, _ t: some Sequence<UInt8>) {}; init<S: Sequence>(g: S) where S.Element == Int {}; init<T>(h: T) {}; init(s: some Sequence) {}; init(e: some Equatable) {} }
class In: Ed { }
class Io: In { convenience init(x: Int) { self.init(1, [UInt8]()) } }
func a1() { _ = Ed(1, [1, 2]) }
func a2() { _ = In(1, [1, 2]) }
func a3() { _ = In(g: [1, 2]) }
func a4() { _ = In(h: 1) }
func a5() { _ = In(s: [1]) }
func a6() { _ = In(e: 1) }
func a7(_ x: [UInt8]) { _ = In(1, x); _ = Io(1, x) }
struct Pi { var end: Int; var c: Int }
final class Do { var text = Pi(end: 1, c: 2); var sel: Range<Int>?
  func b1() { if let s = sel, s.upperBound > text.c { sel = nil } }
  func b2(_ o: Range<Int>?) { sel = o.flatMap { $0.upperBound <= text.c ? $0 : nil } }
  func b3(_ e: Range<Int>) -> Int { guard e.upperBound <= text.end else { return e.upperBound }; return 1 }
}
struct Ix: Comparable, Strideable { var o: Int; static func < (l: Ix, r: Ix) -> Bool { l.o < r.o }; func distance(to x: Ix) -> Int { x.o - o }; func advanced(by n: Int) -> Ix { Ix(o: o + n) } }
func b4(_ a: Ix, _ b: Ix) -> Bool { a <= b }
func b5(_ a: Ix, _ b: Ix) -> Int { guard a <= b else { return 1 }; return 2 }
func b6(_ a: Range<Ix>, _ b: Ix) -> Int { guard a.upperBound <= b else { return a.upperBound.o }; return 2 }
