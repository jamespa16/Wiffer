struct N: ~Copyable { var x = 1; deinit { } 
  consuming func a() { func l() { discard self }; l() }  // ! 'discard' statement cannot appear in a function outside a type
  consuming func b() { do { discard self } }
  consuming func c() { let n = N(); discard n }  // ! you can only discard 'self'
  consuming func d(self me: Int) { discard me }  // ! you can only discard 'self'
  consuming func e() { let o = self; discard o }  // ! you can only discard 'self'
  __consuming func f() { discard self }
  var g: Int { consuming get { discard self; return 1 } }
  var h: Int { discard self; return 1 }  // ! 'discard' statement can only appear in consuming instance method
  consuming func i<T>(_ t: T) { discard self }
}
struct M: ~Copyable { var x = 1; deinit { discard self } }  // ! 'discard' statement cannot appear in static method, initializer or deinitializer
enum E: ~Copyable { case a; consuming func a() { discard self } }  // ! 'discard' has no effect for type 'E' unless it has a deinitializer
protocol P: ~Copyable { }
extension P where Self: ~Copyable { consuming func z() { discard self } }  // ! 'discard' has no effect for type 'P' unless it has a deinitializer
struct Q { let c = { discard self } }  // ! 'discard' statement cannot appear in closure | cannot find 'self' in scope
