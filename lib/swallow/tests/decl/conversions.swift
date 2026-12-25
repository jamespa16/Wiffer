// What converts to what: wrong uses, one a line.
class CvA { init() { } }
protocol CvP { }
protocol CvQ { init() }
class CvB: CvA, CvP { }
func cvPointer(_ p: UnsafePointer<Int>) { }
func cvLater(_ p: @autoclosure () -> UnsafePointer<Int>) { }
func cvAny(_ f: () -> Void) { let a: Any = f; _ = a }  // ! cannot convert value of type '() -> ()' to specified type 'Any'
prefix operator <~>
prefix func <~> (_ p: UnsafePointer<Int>) { }
infix operator <+~>
func <+~> (_ a: Int, _ p: UnsafePointer<Int>) { }
func cv1() { let a: any CvP = (1, 2); _ = a }  // ! cannot convert value of type '(Swift.Int, Swift.Int)' to specified type 'conversions.CvP'
func cv2() { let a: any CvP = { 1 }; _ = a }  // ! cannot convert value of type '() -> Swift.Int' to specified type 'conversions.CvP'
func cv3() { let a: any Equatable = [CvA()]; _ = a }  // ! cannot convert value of type '[conversions.CvA]' to specified type 'Swift.Equatable'
func cv4() { _ = (any CvQ).init() }  // ! type 'conversions.CvQ' has no member 'init'
func cv5() { _ = (any CvA & CvP).init() }  // ! type 'conversions.CvA & conversions.CvP' has no member 'init'
func cv6(_ a: [Int]) { <~>a }  // ! operator '<~>' cannot be applied to an operand of type '[Swift.Int]'
func cv7(_ a: [Int]) { cvLater(a) }  // ! no way to call this with arguments of type ([Swift.Int])
func cv8(_ a: [Int]) { 1 <+~> a }  // ! operator '<+~>' cannot be applied to operands of type 'Swift.Int' and '[Swift.Int]'
func cv9(_ i: inout Int) { _ = &i + 1 }  // ! operator '+' cannot be applied to operands of type 'Swift.Int' and 'Swift.Int'
func cv10(_ f: @escaping () -> Void) { let g: () -> Void = { f }; _ = g }  // ! function is unused
func cv11() { let f = { x in let y = x; _ = y }; _ = f }  // ! pattern cannot match values of type '(<<error type>>) -> ()'
func cv12(_ a: inout [Int]) { let p: UnsafePointer<Int> = &a; _ = p }  // ! '&' may only be used to pass an argument to an inout parameter
func cv13(_ a: [Int]?) { cvPointer(a) }  // ! no way to call this with arguments of type ([Swift.Int]?)
func cv14(_ b: Bool, _ a: CvB) { let x: CvB = b ? a : CvA(); _ = x }  // ! cannot convert value of type 'conversions.CvA' to specified type 'conversions.CvB'
func cv15(_ a: CvB?) { _ = a?.self }  // ! optional chain has no effect, expression already produces 'conversions.CvB?'
func cv16(_ a: inout CvB?) { _ = a? }  // ! optional chain has no effect, expression already produces 'conversions.CvB?'
func cv17(_ a: inout CvB?) { a? = CvB() }
