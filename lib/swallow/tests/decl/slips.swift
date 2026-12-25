// MARK: an
protocol AnP { }
protocol AnQ1: any AnP { }  // ! inheritance from non-protocol, non-class type 'slips.AnP'
struct AnS: any AnP { }  // ! inheritance from non-protocol type 'slips.AnP'
class AnC: any AnP { }  // ! inheritance from non-protocol, non-class type 'slips.AnP'
enum AnE: any AnP { }  // ! raw type 'slips.AnP' is not expressible by a string, integer, or floating-point literal
class AnD: AnC, any AnP { }  // ! inheritance from non-protocol, non-class type 'slips.AnP'
func an_f<T: any AnP>(_: T) { }  // ! type 'A' constrained to non-protocol, non-class type 'slips.AnP'
func an_g<T>(_: T) where T: any AnP { }  // ! type 'A' constrained to non-protocol, non-class type 'slips.AnP'
protocol AnR { associatedtype A: any AnP }  // ! inheritance from non-protocol, non-class type 'slips.AnP'
extension AnS: any AnP { }  // ! inheritance from non-protocol type 'slips.AnP' | redundant conformance of 'AnS' to protocol 'AnP'
extension Int: any AnP { }  // ! inheritance from non-protocol type 'slips.AnP'
struct AnS2: some AnP { }  // ! 'some' types are only permitted in parameters, results and variables
// MARK: ao
func ao_f1() async { }  // ! '_Concurrency' module not imported, required for async
func ao_f2(_ g: () async -> Void) { }  // ! '_Concurrency' module not imported, required for async
let ao_c3 = { () async in }  // ! '_Concurrency' module not imported, required for async
struct AoS { init() async { }; var x: Int { get async { 1 } }; subscript(i: Int) -> Int { get async { 1 } } }  // ! '_Concurrency' module not imported, required for async | '_Concurrency' module not imported, required for async | '_Concurrency' module not imported, required for async
protocol AoP { func a() async; var y: Int { get async } }  // ! '_Concurrency' module not imported, required for async | '_Concurrency' module not imported, required for async
typealias AoA = () async -> Int  // ! '_Concurrency' module not imported, required for async
func ao_f4() { func g() async { } }  // ! '_Concurrency' module not imported, required for async
func ao_f5() { let g: () async -> Void = { }; _ = g }  // ! '_Concurrency' module not imported, required for async
func ao_f6(_ x: Int) -> Int { await x }  // ! 'await' is not supported: Wiffer has no concurrency
func ao_f7() { async let x = 1 }  // ! 'async' cannot be used on a local variable
@MainActor func f8() { }  // ! unknown attribute 'MainActor'
actor AoAc { }  // ! actors are not supported: Wiffer has no concurrency
func ao_f9(_ x: @Sendable () -> Void) { }
func ao_h1(_ s: [Int]) { for await x in s { _ = x } }  // ! 'for await' needs the '_Concurrency' module
@globalActor struct GA { static let shared = 1 }  // ! missing 'Actor' declaration, probably because the '_Concurrency' module was not imported
nonisolated func h2() { }
func ao_h3(_ x: sending Int) { }
func ao_h4(_ x: isolated Int) { }  // ! 'isolated' is not supported: Wiffer has no concurrency
// MARK: ap
enum ApE: Error { case a(Int), b, c(x: Int), d(Int, y: Int), e((Int, Int)), f(x: (Int, Int)) }
func ap_p1(_ e: ApE) -> Int { if case .a(b: let k) = e { k } else { 0 } }
func ap_p2(_ e: ApE) -> Int { if case .a(b: 1) = e { 1 } else { 0 } }
func ap_p3(_ e: ApE) -> Int { if case .c(z: let k) = e { k } else { 0 } }  // ! tuple pattern element label 'z' must be 'x'
func ap_p4(_ e: ApE) -> Int { if case .c(let k) = e { k } else { 0 } }
func ap_p5(_ e: ApE) -> Int { if case .d(z: let k, y: _) = e { k } else { 0 } }  // ! tuple pattern element label 'z' must be ''
func ap_p6(_ e: ApE) -> Int { if case .d(let k, z: _) = e { k } else { 0 } }  // ! tuple pattern element label 'z' must be 'y'
func ap_p7(_ e: ApE) -> Int { if case .e(b: let k) = e { k.0 } else { 0 } }
func ap_p8(_ e: ApE) -> Int { if case let .a(b: k) = e { k } else { 0 } }
func ap_p9(_ e: Int?) -> Int { if case .some(b: let k) = e { k } else { 0 } }
func ap_q1(_ e: Int) -> Int { if case (b: let k) = e { k } else { 0 } }  // ! tuple pattern cannot match values of the non-tuple type 'Swift.Int'
func ap_q2(_ e: ApE) -> Int { if case .f(z: let k) = e { k.0 } else { 0 } }  // ! tuple pattern element label 'z' must be 'x'
func ap_q3(_ e: ApE) -> Int { if case .f(x: (let k, _)) = e { k } else { 0 } }
func ap_q4(_ e: ApE) -> Int { if case .e(b: (let k, _)) = e { k } else { 0 } }
func ap_q5(_ e: ApE) -> Int { if case .a((b: let k)) = e { k } else { 0 } }
func ap_r1(_ x: Int) { _ = (_, 1) }  // ! '_' can only appear in a pattern or on the left side of an assignment
func ap_r2(_ x: Int) { var a = 1; (a, _) = (1, 2); (_) = 1; ((_, a)) = (1, 2); _ = a }  // ! cannot assign value of type '(Swift.Int, Swift.Int)' to type '(_, inout Swift.Int)'
func ap_r3(_ x: Int) { ap_r3(_) }  // ! '_' can only appear in a pattern or on the left side of an assignment
func ap_r4(_ x: Int) { let y = _; _ = y }  // ! '_' can only appear in a pattern or on the left side of an assignment
func ap_r5(_ x: Int) { _ += 1 }  // ! '_' can only appear in a pattern or on the left side of an assignment
func ap_r6(_ x: Int) -> Int { _ }  // ! '_' can only appear in a pattern or on the left side of an assignment
func ap_r7(_ x: Int) { _ = [_] }  // ! expected member name or initializer call after type name | failed to produce a type for this expression
func ap_r8(_ x: Int?) { (_)! = 1; _.y = 2; _ == 1 }  // ! '_' can only appear in a pattern or on the left side of an assignment | '_' can only appear in a pattern or on the left side of an assignment | '_' can only appear in a pattern or on the left side of an assignment
func ap_r9(_ x: Int) { if case _ = x { }; _ = { _ = 1 }; (_: Int) = 1 }  // ! cannot create a single-element tuple with an element label
func ap_s1(_ x: inout [Int]) { [_] = [1]; _[0] = 1; ap_s1(&_) }  // ! '_' can only appear in a pattern or on the left side of an assignment | '_' can only appear in a pattern or on the left side of an assignment | cannot assign value of type '[Swift.Int]' to type '_' | expected member name or initializer call after type name
func ap_s2(_ x: Int) { _ = _ = 1 }
// MARK: as
func as_f(_ x: Int) -> Int { x }
func as_g(b: Int) { }
func as_h<T>(_ x: T) -> T { x }
func as_a1() { let x: Int = (b: 1); _ = x }  // ! cannot create a single-element tuple with an element label
func as_a2() { _ = as_f((b: 1)) }  // ! cannot create a single-element tuple with an element label
func as_a3() -> Int { 1 + (b: 2) }  // ! cannot create a single-element tuple with an element label
func as_a4() -> Int { return (b: 1) }  // ! cannot create a single-element tuple with an element label
func as_a5() { _ = (b: 1) }  // ! cannot create a single-element tuple with an element label
func as_a6() { let x = (b: 1); _ = x }  // ! cannot create a single-element tuple with an element label
func as_a7() { as_g((b: 1)) }  // ! cannot create a single-element tuple with an element label
func as_a8() { _ = as_h((b: 1)) }  // ! cannot create a single-element tuple with an element label
func as_a9() { let x: Any = (b: 1); _ = x }  // ! cannot create a single-element tuple with an element label
func as_b1() -> Int { (b: 1) + (b: 2) }  // ! cannot create a single-element tuple with an element label | cannot create a single-element tuple with an element label
func as_b2() -> Bool { !(b: true) }  // ! cannot create a single-element tuple with an element label
func as_b3() -> Int { -(b: 2) }  // ! cannot create a single-element tuple with an element label
func as_b4(_ x: Int?) -> Int { x ?? (b: 1) }  // ! cannot create a single-element tuple with an element label
func as_b5(_ x: Bool) -> Int { x ? (b: 1) : 2 }  // ! cannot create a single-element tuple with an element label
func as_b6() -> [Int] { [(b: 1)] }  // ! cannot create a single-element tuple with an element label
func as_b7() { var x = 1; x = (b: 2); x += (b: 3); _ = x }  // ! cannot create a single-element tuple with an element label | cannot create a single-element tuple with an element label
func as_b8() { if (b: true) { } }  // ! cannot create a single-element tuple with an element label
func as_b9() -> Int { (b: 1).b }  // ! cannot create a single-element tuple with an element label
func as_c1() -> Int { (b: [1, 2]).count }  // ! cannot create a single-element tuple with an element label
func as_c2(_ a: [Int]) -> Int { a[(b: 1)] }  // ! cannot create a single-element tuple with an element label
func as_c3() { switch (b: 1) { case 1: break; default: break } }  // ! cannot create a single-element tuple with an element label
func as_c4() { for _ in (b: [1]) { } }  // ! cannot create a single-element tuple with an element label
func as_c5() { let (b: x) = 1; _ = x }  // ! tuple pattern cannot match values of the non-tuple type 'Swift.Int'
func as_c6() { let _: (b: Int) = 1 }  // ! cannot create a single-element tuple with an element label
func as_c7() -> (b: Int) { 1 }  // ! cannot create a single-element tuple with an element label
// MARK: at
protocol AtP { }
class AtK { }
class AtA: inout AtK { }  // ! 'inout' may only be used on parameters
struct AtB: inout AtP { }  // ! 'inout' may only be used on parameters
class AtC: borrowing AtK { }  // ! 'borrowing' may only be used on parameters
func at_f<T: inout AtP>(_: T) { }  // ! expected '>' to end generic parameter clause | expected '{' in body of function declaration | expected inherited type in generic parameter | expected parameter clause in function signature | generic parameter 'T' is not used in function signature | global 'var' declaration requires an initializer expression or an explicitly stated getter | invalid redeclaration of 'AtP' | type annotation missing for 'AtP' | type is not supported | unexpected code '>(_: T) { }' in source file
func at_g<T>(_: T) where T: inout AtP { }  // ! 'inout' may only be used on parameters
func at_h<T>(_: T) where T == inout Int { }  // ! 'inout' may only be used on parameters
protocol AtQ: inout AtP { associatedtype A: inout AtP; associatedtype AtB = inout Int }  // ! 'inout' may only be used on parameters | 'inout' may only be used on parameters | 'inout' may only be used on parameters
typealias AtZ = inout Int  // ! 'inout' may only be used on parameters
func at_i() { let x: inout Int = 1; _ = x as inout Int; _ = [inout Int]() }  // ! 'inout' may only be used on parameters | 'inout' may only be used on parameters | 'inout' may only be used on parameters
struct AtD { var x: inout Int; func at_f() -> inout Int { 1 } }  // ! 'inout' may only be used on parameters | 'inout' may only be used on parameters
extension AtK: @escaping AtP { }  // ! '@escaping' cannot be used in an inheritance clause
class AtE: AtK, sending AtP { }  // ! 'sending' may only be used on parameters
struct AtF: isolated AtP { }  // ! 'isolated' may only be used on parameters
struct AtG: @autoclosure AtP { }  // ! '@autoclosure' cannot be used in an inheritance clause
enum AtH: inout Int { case a }  // ! 'inout' may only be used on parameters
// MARK: au
struct AuBad { }
struct AuHs<T: Hashable> { init() { } }
func au_a() { _ = (() throws(AuBad) -> Void).self }  // ! thrown type 'slips.AuBad' does not conform to the 'Error' protocol
func au_b() { let f: () throws(AuBad) -> Void = { }; _ = f }  // ! thrown type 'slips.AuBad' does not conform to the 'Error' protocol
func au_c() { let f = { () throws(AuBad) in }; _ = f }  // ! this expression has no valid type | thrown type 'slips.AuBad' does not conform to the 'Error' protocol
func au_d() { func g() throws(AuBad) { } }  // ! thrown type 'slips.AuBad' does not conform to the 'Error' protocol
func au_e() { do throws(AuBad) { } catch { } }  // ! thrown type 'slips.AuBad' does not conform to the 'Error' protocol
func au_f() { _ = 1 as! () throws(AuBad) -> Void }  // ! thrown type 'slips.AuBad' does not conform to the 'Error' protocol
func au_g<T>(_ t: T) { let f: () throws(T) -> Void = { }; _ = f }  // ! thrown type 'A' does not conform to the 'Error' protocol
func au_h<T>(_ t: T) { _ = AuHs<T>() ; let x: AuHs<AuBad>? = nil; _ = x; _ = AuHs<AuBad>.self }  // ! type 'A' does not conform to protocol 'Hashable' | type 'slips.AuBad' does not conform to protocol 'Hashable'
func au_i() { _ = [AuBad: Int]() ; _ = Set<AuBad>.self }  // ! type 'slips.AuBad' does not conform to protocol 'Hashable'
func au_j() { typealias Q = AuHs<AuBad>; struct L { var x: AuHs<AuBad> } }  // ! type 'slips.AuBad' does not conform to protocol 'Hashable' | type 'slips.AuBad' does not conform to protocol 'Hashable'
func au_k() { let c = { (x: AuHs<AuBad>) -> AuHs<AuBad>? in nil }; _ = c }  // ! type 'slips.AuBad' does not conform to protocol 'Hashable'
func au_l(_ x: Any) { if x is AuHs<AuBad> { }; if let y = x as? Set<AuBad> { _ = y } }  // ! type 'slips.AuBad' does not conform to protocol 'Hashable' | type 'slips.AuBad' does not conform to protocol 'Hashable'
// MARK: ba
func ba_gen<T: Comparable>(_ a: [T]) -> some RandomAccessCollection<T> { a.sorted() }
func ba_same<T>(_ a: T, _ b: T) -> Bool { true }
struct BaGx<T> { let t: T; func o() -> some Collection<T> { [t] }; var p: some Equatable { 1 }; static func q<U>(_ u: U) -> (some Equatable, some Collection<U>) { (1, [u]) } }
func ba_t8() { _ = ba_gen([1])[0] + 1 }  // ! no subscript of '<<opaque return type of slips.ba_gen>>.0' takes arguments of type (Swift.Int)
func ba_u5() { _ = ba_same(ba_gen([1]), ba_gen(["a"])) }  // ! no way to call this with arguments of type (<<opaque return type of slips.ba_gen>>.0, <<opaque return type of slips.ba_gen>>.0)
func ba_u7() { _ = BaGx(t: 1).p == BaGx(t: "a").p }  // ! operator '==' cannot be applied to operands of type '<<opaque return type of slips.BaGx.p>>.0' and '<<opaque return type of slips.BaGx.p>>.0'
func ba_u6b() { _ = BaGx<Int>.q(1).0 == BaGx<Int>.q("a").0 }  // ! operator '==' cannot be applied to operands of type '<<opaque return type of slips.BaGx.q>>.0' and '<<opaque return type of slips.BaGx.q>>.0'
