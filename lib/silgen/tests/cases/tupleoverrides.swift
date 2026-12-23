typealias Fn = (Int) -> Int
class E<T> { func m(_ x: T, _ y: T?) -> T { x }; func n(_ x: inout T, _ y: inout T?) {}; func o(_ g: (T) -> T) {}; func p(_ g: (T?) -> T?) {} }
class H1: E<(Int, Fn)> { override func m(_ x: (Int, Fn), _ y: (Int, Fn)?) -> (Int, Fn) { x } }
class H2: E<(Int, Fn)> { override func n(_ x: inout (Int, Fn), _ y: inout (Int, Fn)?) {} }
class H3: E<(Int, Fn)> { override func o(_ g: ((Int, Fn)) -> (Int, Fn)) {} }
class H4: E<(Int, Fn)> { override func p(_ g: ((Int, Fn)?) -> (Int, Fn)?) {} }
class H5: E<(Int, String)> { override func o(_ g: ((Int, String)) -> (Int, String)) {}; override func p(_ g: ((Int, String)?) -> (Int, String)?) {} }
