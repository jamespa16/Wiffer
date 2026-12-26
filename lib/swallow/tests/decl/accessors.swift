struct S { var z: Int { get { 0 } set { } } }; var z: Int = 0
final class C3278 { var z: Int = 0; let v3278: Int {  } }  // ! 'let' declarations cannot be computed properties
final class C3285 { var z: Int = 0; var v3285: Int { set { } } }  // ! variable with a 'set' must also have a getter
final class C3288 { var z: Int = 0; subscript(i3288 i: Int) -> Int { set { } } }  // ! subscript with a 'set' must also have a getter
final class C3294 { var z: Int = 0; let v3294: Int { willSet { } } }  // ! 'let' declarations cannot be observing properties | class 'C3294' has no initializers
final class C3296 { var z: Int = 0; subscript(i3296 i: Int) -> Int { willSet { } } }  // ! 'willSet' is not allowed in subscripts
final class C3305 { var z: Int = 0; var v3305: Int { _modify { yield &z } } }  // ! variable with a '_modify' must also have a getter
final class C3308 { var z: Int = 0; subscript(i3308 i: Int) -> Int { _modify { yield &z } } }  // ! subscript with a '_modify' must also have a getter
final class C3313 { var z: Int = 0; var v3313: Int { set throws { } } }  // ! 'set' accessor cannot have specifier 'throws' or 'async' | variable with a 'set' must also have a getter
final class C3325 { var z: Int = 0; var v3325: Int { unsafeMutableAddress { fatalError() } } }  // ! variable with a 'unsafeMutableAddress' must also have a getter
final class C3326 { var z: Int = 0; let v3326: Int { unsafeMutableAddress { fatalError() } } }  // ! 'let' declarations cannot be computed properties | variable with a 'unsafeMutableAddress' must also have a getter
final class C3328 { var z: Int = 0; subscript(i3328 i: Int) -> Int { unsafeMutableAddress { fatalError() } } }  // ! subscript with a 'unsafeMutableAddress' must also have a getter
final class C3333 { var z: Int = 0; var v3333: Int { get(v) { 0 } } }  // ! unexpected code '(v)' in accessor
final class C3341 { var z: Int = 0; var v3341: Int { set } }  // ! expected '{' to start the definition of 'set' | variable with a 'set' must also have a getter
final class C3349 { var z: Int = 0; var v3349: Int { get { 0 }; set { } } }  // ! unexpected code '; set { }' in variable
final class C3279 { var z: Int = 0; var v3279: Int = 0 {  } }  // ! variable with getter/setter cannot have an initial value
final class C3317 { var z: Int = 0; var v3317: Int { mutating get { 0 } } }  // ! 'mutating' is not valid on methods in classes
final class C3321 { var z: Int = 0; var v3321: Int { nonmutating set { } } }  // ! 'nonmutating' is not valid on methods in classes | variable with a 'set' must also have a getter
final class C4138 { var z: Int = 0; var v4138: Int { foo { }; get throws { 0 } } }  // ! cannot find 'foo' in scope | expected '->' in variable | unexpected operator
final class C4135 { var z: Int = 0; var v4135: Int { foo { }; _modify { yield &z } } }  // ! '&' may only be used to pass an argument to an inout parameter | cannot find '_modify' in scope | cannot find 'foo' in scope
/*5065*/ var v5065: Int { willSet { } }  // ! global 'var' declaration requires an initializer expression or an explicitly stated getter
/*5066*/ let v5066: Int { willSet { } }  // ! 'let' declarations cannot be observing properties | global 'let' declaration requires an initializer expression or an explicitly stated getter
protocol C4169 { var v4169: Int { get { 0 } } }  // ! protocol property must not have a body for its 'get'
protocol C4173 { var v4173: Int { set { } } }  // ! protocol property must not have a body for its 'set' | variable with a 'set' must also have a getter
protocol C4177 { var v4177: Int { set(v) { } } }  // ! protocol property must not have a body for its 'set' | variable with a 'set' must also have a getter
