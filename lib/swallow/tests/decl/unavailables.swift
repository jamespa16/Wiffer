class SB { var n = 1 }; protocol CB: SB {}; class SI: SB, CB {}
func mc<T: SB>(_ t: T) {}; func ma<T: SB>(_ t: [T]) {}; func mo<T: SB>(_ t: T?) {}; func mp<T: SB>(_ t: T, _ u: T) {}
struct GC<T: SB> { let t: T }; typealias TC<T: SB> = [T]
func a1(_ x: any CB) { mc(x) }  // ! 'mc' requires that 'unavailables.CB' inherit from 'AnyObject'
func a2(_ x: any CB) { ma([x]) }  // ! 'ma' requires that 'unavailables.CB' inherit from 'AnyObject'
func a3(_ x: any CB) { mo(x) }  // ! 'mo' requires that 'unavailables.CB' inherit from 'AnyObject'
func a4(_ x: any CB) { mp(x, x) }  // ! 'mp' requires that 'unavailables.CB' inherit from 'AnyObject'
func a5(_ x: any CB) { _ = GC(t: x) }  // ! 'init' requires that 'unavailables.CB' inherit from 'AnyObject'
func a6(_ x: any CB) { let y: GC<any CB>? = nil; _ = y }  // ! 'GC' requires that 'unavailables.CB' inherit from 'unavailables.SB'
func a7(_ x: any SB & CB) { ma([x]) }  // ! 'ma' requires that 'unavailables.SB & unavailables.CB' inherit from 'AnyObject'
func a8(_ x: any CB) { let y: TC<any CB>? = nil; _ = y }  // ! 'TC' requires that 'unavailables.CB' inherit from 'unavailables.SB'
func a9(_ x: any SB & Sendable) { ma([x]) }  // ! type of expression is ambiguous without a type annotation
extension SB { func me<U: SB>(_ u: [U]) {}; static func + <U: SB>(a: SB, b: [U]) {} }
func b1(_ x: any CB) { x.me([x]) }  // ! 'me' requires that 'unavailables.CB' inherit from 'AnyObject'
func b2(_ x: any CB) { x + [x] }  // ! '+' requires that 'unavailables.CB' inherit from 'AnyObject'
func b3(_ x: any CB) { mp(x, SI()) }  // ! 'mp' requires that 'unavailables.CB' inherit from 'AnyObject'
struct US { func makeIterator() -> AnyIterator<Int> { AnyIterator { nil } } }
@available(*, unavailable) extension US: Sequence {}
func c1(_ s: US) { for x in s { _ = x } }  // ! for-in loop requires 'unavailables.US' to conform to 'Sequence', which is unavailable
func c2(_ s: US) { _ = s.map { $0 } }  // ! conformance of 'unavailables.US' to 'Sequence' is unavailable
func c3(_ s: US) { let y: any Sequence = s; _ = y }
func ts<T: Sequence>(_ t: T) {}
func c4(_ s: US) { ts(s) }  // ! conformance of 'unavailables.US' to 'Sequence' is unavailable
func c5(_ s: US) -> some Sequence { s }  // ! conformance of 'unavailables.US' to 'Sequence' is unavailable
struct UE {}; @available(*, unavailable) extension UE: Error {}; @available(*, unavailable) extension UE: Equatable { static func == (a: UE, b: UE) -> Bool { true } }
func c6() throws { throw UE() }
func c7(_ e: UE) { let y: any Error = e; _ = y }
func c8(_ e: UE) { _ = [e] == [e] }  // ! conformance of 'unavailables.UE' to 'Equatable' is unavailable
func c9(_ e: any Error) { _ = e as? UE; _ = e is UE }
struct UH {}; @available(*, unavailable) extension UH: Hashable {}
func d1(_ e: UH) { _ = [e: 1] }  // ! conformance of 'unavailables.UH' to 'Hashable' is unavailable
func d2(_ e: UH) { let s: Set<UH> = []; _ = s }  // ! conformance of 'unavailables.UH' to 'Hashable' is unavailable
func d3(_ x: UH) { switch x { case x: break; default: break } }  // ! conformance of 'unavailables.UH' to 'Equatable' is unavailable
struct UL {}; @available(*, unavailable) extension UL: ExpressibleByIntegerLiteral { init(integerLiteral: Int) {} }
func d4() { let x: UL = 1; _ = x }  // ! conformance of 'unavailables.UL' to 'ExpressibleByIntegerLiteral' is unavailable
func d5() { let x: [any Error] = [UE()]; _ = x }
@available(*, unavailable) func d6(_ s: US) { for x in s { _ = x }; ts(s) }
