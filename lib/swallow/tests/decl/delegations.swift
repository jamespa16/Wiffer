class Z { init(a: Int) {}; convenience init() { (self.init)(a: 1) } }  // ! cannot reference 'self.init' initializer delegation as function value
struct Z6 { init() {}; init(x: Int) { (self.init)() }; init(y: Int) { self = Z6.init() }; init(z: Int) { let f = Self.init(x:); self = f(1) } }  // ! cannot reference 'self.init' initializer delegation as function value
class Z7: Z { override init(a: Int) { let f = super.init(a:); f(1) } }  // ! cannot reference 'super.init(a:)' initializer delegation as function value
class Z8: Z { override init(a: Int) { (super.init)(a: 1) } }  // ! cannot reference 'super.init' initializer delegation as function value
struct Z9 { let s: Z6; init() { s = Z6(); _ = type(of: s).init(x:) } }
