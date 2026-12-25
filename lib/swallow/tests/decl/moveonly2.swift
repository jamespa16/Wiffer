struct NC: ~Copyable { var a = 1; let b = S(); deinit {}; consuming func eat() {}; borrowing func look() {}; mutating func mu() {} }
struct S { var a = 1 }
enum NE: ~Copyable { case x(NC), y }
struct Box<T: ~Copyable>: ~Copyable { var t: T; init(_ t: consuming T) { self.t = t }; consuming func take() -> T { t }; borrowing func with<R>(_ f: (borrowing T) -> R) -> R { f(t) } }
func eat(_ x: consuming NC) {}; func look(_ x: borrowing NC) {}; func mu(_ x: inout NC) {}
func a1(_ x: NC) {}  // ! parameter of noncopyable type 'moveonly2.NC' must specify ownership
func a2(_ x: borrowing NC) { x.mu() }  // ! cannot use mutating member on immutable value: 'x' is a 'let' constant
func a3(_ x: borrowing NC) { x.a = 1; mu(&x) }  // ! cannot assign to property: 'x' is a 'let' constant | cannot pass immutable value as inout argument: 'x' is a 'let' constant
func a4() { let x = NC(); x.mu(); x.a = 2 }  // ! cannot assign to property: 'x' is a 'let' constant | cannot use mutating member on immutable value: 'x' is a 'let' constant
func a5() { let x: Any = NC(); _ = x }  // ! cannot convert value of type 'moveonly2.NC' to specified type 'Any'
func a6() { let x = [NC()]; _ = x }  // ! this expression has no valid type
func a7() { let x: NC? = NC(); _ = consume x }
func a8<T>(_ t: T) {}; func a9() { a8(NC()) }  // ! no way to call this with arguments of type (moveonly2.NC)
func b1() { let f = { (x: NC) in }; _ = f }  // ! parameter of noncopyable type 'moveonly2.NC' must specify ownership
func b2() { let b = Box(NC()); b.with { $0.mu() } }  // ! no way to call this with arguments of type ((_) -> _)
func b3() { let b = Box(NC()); b.with { look($0) }; eat(b.take()) }
func b4() { let b = Box<NC>(1); _ = b }  // ! no way to call this with arguments of type (Swift.Int)
func b5(_ e: consuming NE) { switch e { case .x(let n): eat(n); case .y: break } }
func b6(_ e: borrowing NE) { switch e { case .x(let n): look(n); case .y: break } }
func b7() { let x = NC(); let y = copy x; _ = y }  // ! 'copy' cannot be applied to noncopyable types
func b8() { let x = NC(); if x == x {} }  // ! operator '==' cannot be applied to operands of type 'moveonly2.NC' and 'moveonly2.NC'
func b9() { let x = (NC(), 1); _ = x }  // ! tuple with noncopyable element type 'moveonly2.NC' is not supported
struct H { var n: NC }  // ! stored property 'n' of 'Copyable'-conforming struct 'H' has non-'Copyable' type 'moveonly2.NC'
class K { var n = NC(); let m = NC() }
func c1(_ k: K) { look(k.n); mu(&k.n); mu(&k.m); k.n = NC() }  // ! cannot pass immutable value as inout argument: 'm' is a 'let' constant
func c2(_ x: any ~Copyable) {}  // ! parameter of noncopyable type 'any Any<Self: ~Swift.Copyable>' must specify ownership
func c3<T: ~Copyable>(_ x: T) {}  // ! parameter of noncopyable type 'A' must specify ownership
func c4<T: ~Copyable>(_ x: borrowing T) -> T { x as T }
protocol PN: ~Copyable { func g(); consuming func h() }
extension NC: PN { func g() {}; consuming func h() {} }
func c5<T: PN & ~Copyable>(_ x: consuming T) { x.g(); x.h() }
func c6<T: PN>(_ x: T) { x.g(); x.h() }
func c7() { c6(NC()); c5(NC()) }  // ! no way to call this with arguments of type (moveonly2.NC)
func c8() { let x: any PN = NC(); _ = x }  // ! cannot convert value of type 'moveonly2.NC' to specified type 'moveonly2.PN'
func c9() { let x: any PN & ~Copyable = NC(); x.g() }
func d1() { let x = NC(); discard x }  // ! 'discard' statement cannot appear in a function outside a type
extension S { consuming func dd() { discard self } }  // ! 'discard' statement can only appear in noncopyable type's member
func d2() { let c = { [x = NC()] in look(x) }; c() }
func d3() { print(NC()) }  // ! no way to call this with arguments of type (moveonly2.NC)
func d4(_ x: consuming S) { let y = x; let z = x; _ = (y, z) }
func d5(_ x: borrowing S) { let y = x; _ = y; let z = copy x; _ = z }
func d6() { let o: Optional<NC> = nil; if let o { look(o) } }
func d7() { for x in [NC()] { look(x) } }  // ! this expression has no valid type
func d8() { var x = NC(); var y = NC(); swap(&x, &y); x = NC() }
func d9() { let u = UnsafeMutablePointer<NC>.allocate(capacity: 1); u.initialize(to: NC()); look(u.pointee); mu(&u.pointee); let z = u.move(); _ = consume z }
