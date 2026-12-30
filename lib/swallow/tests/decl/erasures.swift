protocol P: ~Copyable { func f() }
protocol R { }
protocol PE: ~Escapable { }
func w1(_ p: any P) { }
func w2(_ p: Any) { }
func w3(_ p: borrowing any P & ~Copyable) { }
func w4(_ p: borrowing any ~Copyable) { }
func w5<T>(_ p: T) { }
func w6(_ p: any PE & ~Escapable) { }
func a1(_ p: consuming any P & ~Copyable) { w1(p) }  // ! no way to call this with arguments of type (any erasures.P<Self: ~Swift.Copyable>)
func a2(_ p: consuming any P & ~Copyable) { w2(p) }  // ! no way to call this with arguments of type (any erasures.P<Self: ~Swift.Copyable>)
func a3(_ p: consuming any P & ~Copyable) { w3(p) }
func a4(_ p: consuming any P & ~Copyable) { w4(p) }  // ! implicit conversion to 'any Any<Self: ~Swift.Copyable>' is consuming
func a5(_ p: consuming any P & ~Copyable) { w5(p) }  // ! no way to call this with arguments of type (any erasures.P<Self: ~Swift.Copyable>)
func a6(_ p: any P) { w3(p); w4(p); w2(p); w5(p) }
func a7(_ p: consuming any P & ~Copyable) { let q: any P = p; _ = q }  // ! cannot convert value of type 'any erasures.P<Self: ~Swift.Copyable>' to specified type 'erasures.P'
func a8(_ p: consuming any P & ~Copyable) { let q: (any P)? = p; _ = q }  // ! cannot convert value of type 'any erasures.P<Self: ~Swift.Copyable>' to specified type 'erasures.P?'
func a9(_ p: consuming (any P & ~Copyable)?) { let q: (any P)? = p; _ = q }  // ! cannot convert value of type 'any erasures.P<Self: ~Swift.Copyable>?' to specified type 'erasures.P?'
func b2(_ f: @escaping (borrowing any P & ~Copyable) -> Void) -> (any P) -> Void { f }
func b3(_ f: @escaping () -> any P & ~Copyable) -> () -> any P { f }  // ! cannot convert value of type '() -> any erasures.P<Self: ~Swift.Copyable>' to return type '() -> erasures.P'
func b4(_ p: consuming any P & ~Copyable) -> Any? { p as Any }  // ! cannot convert value of type '<<error type>>' to return type 'Any?'
func b5(_ p: consuming any P & ~Copyable) -> any P { p as! any P }  // ! noncopyable types cannot be conditionally cast
func b6(_ p: borrowing any P & ~Copyable) { [p].isEmpty }  // ! this expression has no valid type
func b7(_ p: borrowing any P & ~Copyable) { let c = { p.f() }; c() }
func b8(_ p: any PE & ~Escapable) { let q: any PE = p; _ = q; w6(p) }  // ! cannot convert value of type 'any erasures.PE<Self: ~Swift.Escapable>' to specified type 'erasures.PE'
func b9(_ b: Bool, _ p: consuming any P & ~Copyable, _ q: any P) { w3(b ? q : q); w1(b ? q : p) }  // ! no way to call this with arguments of type (any erasures.P<Self: ~Swift.Copyable>)
