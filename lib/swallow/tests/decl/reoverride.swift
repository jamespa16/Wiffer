class B { func a(_ f: () throws -> Void) rethrows { try f() }; init(_ f: () throws -> Void) rethrows { try f() }; func b(_ f: () throws -> Void) throws { try f() } }
class D1: B { override func a(_ f: () throws -> Void) throws { } }  // ! override of 'rethrows' method should also be 'rethrows'
class D2: B { override func a(_ f: () throws -> Void) { } }
class D3: B { override func a(_ f: () throws -> Void) rethrows { try super.a(f) } }
class D4: B { override init(_ f: () throws -> Void) throws { try super.init(f) } }  // ! override of 'rethrows' initializer should also be 'rethrows'
class D5: B { override func b(_ f: () throws -> Void) rethrows { try f() } }
class D6: B { convenience override init(_ f: () throws -> Void) throws { try self.init { try f() } } }  // ! override of 'rethrows' initializer should also be 'rethrows'
