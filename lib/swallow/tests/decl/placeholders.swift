struct GE<T>: Error {}
func a1() { _ = { () throws(GE) in throw GE<Int>() } }  // ! reference to generic type 'GE' requires arguments in <...> | this expression has no valid type
func a2() { _ = { () throws(GE) in } }  // ! reference to generic type 'GE' requires arguments in <...> | this expression has no valid type
func a3() { _ = { () throws(_) in } }  // ! a type placeholder is not allowed here | this expression has no valid type
func a4() { do throws(GE) { throw GE<Int>() } catch { _ = error } }  // ! reference to generic type 'GE' requires arguments in <...>
func a5() { do throws(GE<_>) { throw GE<Int>() } catch { _ = error } }  // ! a type placeholder is not allowed here
func a6() { do throws(_) { throw GE<Int>() } catch { _ = error } }  // ! a type placeholder is not allowed here
func a7() { let c: () throws(GE<_>) -> Void = { () throws(GE<Int>) in }; _ = c }
func a8() { let c: () throws(_) -> Void = { () throws(GE<Int>) in }; _ = c }  // ! thrown type 'Swift._' does not conform to the 'Error' protocol
struct N {}
extension Array where Element: Equatable { struct S1 {} }
extension Array where Element == Int { struct S2 {}; static func st() {} }
func b1() { _ = Array<N>.S1() }  // ! type 'placeholders.N' does not conform to protocol 'Equatable'
func b2() { _ = [N].S1() }  // ! type 'placeholders.N' does not conform to protocol 'Equatable'
func b3() { _ = [N].S2() }  // ! 'Array' requires the types 'placeholders.N' and 'Swift.Int' be equivalent
func b4() { _ = [N].S2.self }  // ! 'Array' requires the types 'placeholders.N' and 'Swift.Int' be equivalent
func b5() { let _: [N].S2 }  // ! 'Array' requires the types 'placeholders.N' and 'Swift.Int' be equivalent
func b6() { [N].st() }  // ! type '[placeholders.N]' has no member 'st'
func b7() { _ = [Int].S1(); _ = [Int].S2() }
func b8() { _ = ([N]).S1() }  // ! type 'placeholders.N' does not conform to protocol 'Equatable'
