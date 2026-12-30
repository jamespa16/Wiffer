class B { init(a: String) {}; init(c: consuming String) {}; init(b: borrowing String) {}; init(o: __owned String) {}
  func a(_ x: String) {}; func c(_ x: consuming String) {}; func b(_ x: borrowing String) {}; func o(_ x: __owned String) {}; func s(_ x: __shared String) {} }
class D1: B { override init(a: consuming String) { super.init(a: "") } }
class D2: B { override init(c: String) { super.init(a: "") } }
class D3: B { override init(b: String) { super.init(a: "") } }  // ! 'init(b:)' does not override any member of its superclass
class D4: B { override init(o: String) { super.init(a: "") } }
class D5: B { override init(a: borrowing String) { super.init(a: "") } }  // ! 'init(a:)' does not override any member of its superclass
class D6: B { override init(c: borrowing String) { super.init(a: "") } }  // ! 'init(c:)' does not override any member of its superclass
class D7: B { override init(a: __owned String) { super.init(a: "") } }
class E1: B { override func a(_ x: borrowing String) {} }
class E2: B { override func a(_ x: consuming String) {} }  // ! 'a(_:)' does not override any member of its superclass
class E3: B { override func c(_ x: String) {} }  // ! 'c(_:)' does not override any member of its superclass
class E4: B { override func b(_ x: String) {} }
class E5: B { override func o(_ x: String) {} }  // ! 'o(_:)' does not override any member of its superclass
class E6: B { override func s(_ x: String) {} }
class E7: B { override func a(_ x: __shared String) {} }
class E8: B { override func c(_ x: __owned String) {} }
class E9: B { override func c(_ x: borrowing String) {} }  // ! 'c(_:)' does not override any member of its superclass
