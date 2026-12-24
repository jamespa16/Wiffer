protocol P {}
class C0 { func gf() -> Self { self }; func go() -> Self? { self }; var v: Self { self }; func gt() -> (Self, Int) { (self, 1) }; class func gc() -> Self { fatalError() }; func ga() -> [Self] { [] } }  // ! covariant 'Self' or 'Self?' can only appear at the top level of method result type | covariant 'Self' or 'Self?' can only appear at the top level of method result type
class C1: C0 { override func gf() -> C1 { self } }  // ! cannot override a Self return type with a non-Self return type
class C2: C0 { override func go() -> C2? { self } }  // ! cannot override a Self return type with a non-Self return type
class C3: C0 { override var v: C3 { self } }  // ! cannot override a Self return type with a non-Self return type
class C5: C0 { override class func gc() -> C5 { fatalError() } }  // ! cannot override a Self return type with a non-Self return type
final class C7: C0 { override func gf() -> C7 { self } }
final class C8: C0 { override func gf() -> Self { self } }
final class D3: C0 { override var v: D3 { self } }
class D4: C0 { override func gf() -> Self { self }; override var v: Self { self } }
class D5: C0 { override func go() -> Self { self } }
class D6 { func k() -> D6 { self } }
class D7: D6 { override func k() -> Self { self } }
class D8: D7 { override func k() -> D8 { self } }  // ! cannot override a Self return type with a non-Self return type
class D9: D6 { override func k() -> D9 { self } }
