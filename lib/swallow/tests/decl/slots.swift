var g = 1
var h = 2
func a1() { &g += 1 }  // ! operator '+=' cannot be applied to operands of type 'Swift.Int' and 'Swift.Int'
func a2() { _ = &g + 1 }  // ! operator '+' cannot be applied to operands of type 'Swift.Int' and 'Swift.Int'
func a3() { g += &h }  // ! operator '+=' cannot be applied to operands of type 'Swift.Int' and 'Swift.Int'
func a4(_ p: UnsafePointer<Int>) { _ = (&g) == p }  // ! '&' may only be used to pass an argument to an inout parameter
func a5(_ b: Bool) { _ = b ? &g : &h }  // ! '&' may only be used to pass an argument to an inout parameter | '&' may only be used to pass an argument to an inout parameter
func a6(_ p: UnsafePointer<Int>?) { _ = &g == p }
func a7(_ p: UnsafeRawPointer) { _ = p == &g }
func a8(_ p: UnsafePointer<Int>?) { _ = p ?? &g }  // ! failed to produce a type for this expression
let i = 1
func a9(_ p: UnsafePointer<Int>) { _ = &i == p }  // ! cannot pass immutable value as inout argument: 'i' is a 'let' constant
func b1(_ p: UnsafePointer<Int>) { var a = [1, 2]; _ = &a == p; _ = p <= &a; _ = a }
infix operator <>
func <>(_ a: inout Int, _ b: inout Int) { }
func b2() { &g <> &h; g <> h }  // ! operator '<>' cannot be applied to operands of type 'Swift.Int' and 'Swift.Int'
func b3() { g <> &h }  // ! operator '<>' cannot be applied to operands of type 'Swift.Int' and 'Swift.Int'
func b4(_ p: UnsafePointer<Int>) { &g = p }  // ! '&' may only be used to pass an argument to an inout parameter
func b5(_ p: UnsafePointer<Int>) { _ = &g as UnsafePointer<Int> }  // ! '&' may only be used to pass an argument to an inout parameter
func b6(_ p: UnsafePointer<Int>) { _ = &g == nil }  // ! failed to produce a type for this expression
