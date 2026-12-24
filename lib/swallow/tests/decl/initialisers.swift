class A { init() {}; init(a: Int) {}; convenience init(b: Int) { self.init() } }
class B1: A { override init() { super.init() }; init(c: Int) { self.init() } }  // ! designated initializer for 'B1' cannot delegate (with 'self.init'); did you mean this to be a convenience initializer?
class B2: A { convenience init(c: Int) { super.init() } }  // ! convenience initializer for 'B2' must delegate (with 'self.init') rather than chaining to a superclass initializer (with 'super.init')
class B3: A { init(c: Int) { super.init(); self.init() } }  // ! initializer cannot both delegate ('self.init') and chain to a superclass initializer ('super.init') | no way to call this with arguments of type ()
class B4: A { convenience init(c: Int) { if c > 0 { self.init() } else { super.init() } } }  // ! initializer cannot both delegate ('self.init') and chain to a superclass initializer ('super.init')
class B5: A { init(c: Int) { super.init(b: 1) } }  // ! must call a designated initializer of the superclass 'initialisers.A'
class B6: A { convenience init(c: Int) {} }
class B7: A { init(c: Int) { defer { super.init() } } }  // ! initializer chaining ('super.init') cannot be nested in another expression
class B8: A { convenience init(c: Int) { let f = { self.init() }; f() } }  // ! initializer delegation ('self.init') cannot be nested in another expression
struct S1 { init() {}; init(a: Int) { self.init(); func g() { self.init() } } }  // ! value of type 'initialisers.S1' has no member 'init'
class C1 { init() throws {} }
class C2: C1 { init(a: Int) {} }  // ! missing call to superclass's initializer; 'super.init' is a throwing initializer and requires either an explicit call or that this initializer is also marked as 'throws'
class C3: C1 { override init() {} }  // ! missing call to superclass's initializer; 'super.init' is a throwing initializer and requires either an explicit call or that this initializer is also marked as 'throws'
class C4: C1 { init(a: Int) throws {} }
class D1 { init?() { return nil } }
class D2: D1 { init(a: Int) {} }
class D3: D1 { override init() { super.init()! } }
class D4: D1 { override init() { super.init() } }  // ! a non-failable initializer cannot delegate to failable initializer 'init()' written with 'init?'
class D5: D1 { init(b: Int) { _ = super.init() } }  // ! a non-failable initializer cannot delegate to failable initializer 'init()' written with 'init?' | initializer chaining ('super.init') cannot be nested in another expression
class E1 { private init() {}; init(a: Int) {} }
class E2 { init(a: Int) {} }
class E3: E2 { override init(a: Int) { } }
class E4: E2 { init(b: Int) { super.init(a: b); super.init(a: b) } }
class E5: E2 { init(b: Int) { (super.init(a: b)) } }
class E6: E2 { init(b: Int) { super.init(c: b) } }  // ! designated initializer for 'E6' cannot delegate (with 'self.init'); did you mean this to be a convenience initializer? | no way to call this with arguments of type (Swift.Int)
class E7: E2 { func f() { super.init(a: 1) } }  // ! 'super.init' cannot be called outside of an initializer
class E8: E2 { init(b: Int) { let x = super.init(a: b); _ = x } }  // ! initializer chaining ('super.init') cannot be nested in another expression
class E9: E2 { init(b: Int) { super.f(); super.init(a: b) } }  // ! value of type '_' has no member 'f'
class F1 { init() { super.init() } }  // ! 'super' members cannot be referenced in a root class | designated initializer for 'F1' cannot delegate (with 'self.init'); did you mean this to be a convenience initializer?
struct F2 { init() { super.init() } }  // ! 'super' members cannot be referenced in a root class
extension A { convenience init(d: Int) { super.init() }; convenience init(e: Int) { self.init(b: e) }; init(f: Int) { self.init() } }  // ! 'super' members cannot be referenced in a root class | designated initializer cannot be declared in an extension of 'A'; did you mean this to be a convenience initializer?
class F3: A { convenience init(z: Int) { self.init(z: z, y: 1) }; convenience init(z: Int, y: Int) { A() } }
class F4: A { required init(q: Int) { self.init() } }  // ! designated initializer for 'F4' cannot delegate (with 'self.init'); did you mean this to be a convenience initializer? | no way to call this with arguments of type ()
