func a(_ f: (Int!) -> Void) {}  // ! using '!' is not allowed here; perhaps '?' was intended?
func b(_ f: () -> Int!) {}  // ! using '!' is not allowed here; perhaps '?' was intended?
var c: ((Int!) -> Void)? = nil  // ! using '!' is not allowed here; perhaps '?' was intended?
var d: () -> Int! = { 1 }  // ! using '!' is not allowed here; perhaps '?' was intended?
func e(_ f: ((Int!) -> Void)) {}  // ! using '!' is not allowed here; perhaps '?' was intended?
let f = { (a: Int!) -> Int! in a }  // ! using '!' is not allowed here; perhaps '?' was intended?
func g(_ f: (inout Int!) -> Void) {}  // ! using '!' is not allowed here; perhaps '?' was intended?
func h(_ f: (Int, (Int!) -> Void) -> Void) {}  // ! using '!' is not allowed here; perhaps '?' was intended?
func i(_ f: @thin () -> Void) {}  // ! unknown attribute 'thin'
func j(_ f: @noescape () -> Void) {}  // ! unknown attribute 'noescape'
func k(_ f: @thick () -> Void) {}  // ! unknown attribute 'thick'
func l(_ f: Int.Type.Protocol, _ g: Int.Protocol, _ h: Any.Protocol, _ i: Equatable.Type) {}  // ! cannot use 'Protocol' with non-protocol type 'Swift.Int' | cannot use 'Protocol' with non-protocol type 'Swift.Int.Type'
