// Tuple parameters that initialisers pass on.
class E<T> { init(_ x: T) {}; init(two x: T, _ y: T) {} }
func same<T>(_ x: T) -> T { x }
func plain(_ x: (Int, String)) {}
class G: E<(Int, String)> { init(a x: (Int, String)) { super.init(x) }; init(b x: (Int, String)) { _ = same(x); super.init(two: x, x) }; init(c x: (Int, String)) { plain(x); let y = x; _ = y; super.init((x.0, x.1)) } }
class J: E<String> { init(a x: String) { super.init(x) }; init(b x: String) { _ = same(x); super.init(two: x, x) }; init(c x: __owned (Int, String)) { super.init(x.1) } }
struct R { var a: (Int, String); init(_ x: (Int, String)) { a = x }; init(b x: (Int, String)) { _ = same(x); a = same(x) }; init(c x: (Int, String)) { plain(x); a = (x.0, x.1) } }
