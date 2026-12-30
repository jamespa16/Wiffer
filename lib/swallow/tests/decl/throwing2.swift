protocol Shape { var area: Double { get }; mutating func grow(by: Double) }
struct Sq: Shape { var s: Double; var area: Double { s * s }; mutating func grow(by k: Double) { s *= k } }
struct Er: Error { var code: Int }; enum E2: Error { case a, b(Int) }
func t1() throws -> Int { 1 }; func t2() throws(Er) -> Int { throw Er(code: 1) }; func t3() throws(E2) {}
func ap<T, F: Error>(_ f: () throws(F) -> T) throws(F) -> T { try f() }; func re<T>(_ f: () throws -> T) rethrows -> T { try f() }
func a1() { t1() }  // ! call can throw but is not marked with 'try'
func a2() { let x = t1(); _ = try? t1(); try! t1() }  // ! call can throw but is not marked with 'try'
func a3() throws(Er) { try t1() }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'throwing2.Er'
func a4() throws(Er) { try t2(); try t3() }  // ! thrown expression type 'throwing2.E2' cannot be converted to error type 'throwing2.Er'
func a5() throws(E2) { do { try t2() } catch { throw error } }  // ! cannot convert value of type 'throwing2.Er' to thrown error type 'throwing2.E2'
func a6() { do { try t2() } catch { print(error.code) }; do { try t3() } catch { print(error.code) } }  // ! value of type 'throwing2.E2' has no member 'code'
func a7() { do { try t2() } catch let e as E2 { _ = e } }  // ! errors thrown from here are not handled because the enclosing catch is not exhaustive
func a8() { do { try t3() } catch .a { } catch .b(let n) { let _: String = n } }  // ! cannot convert value of type 'Swift.Int' to specified type 'Swift.String'
func a9() { do { try t3() } catch .a { } }  // ! errors thrown from here are not handled because the enclosing catch is not exhaustive
func b1() { do { try t1() } catch is Er { } }  // ! errors thrown from here are not handled because the enclosing catch is not exhaustive
func b2() throws { try ap(t1); try ap(t2) }
func b3() throws(Er) { _ = try ap(t2); _ = try ap(t1) }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'throwing2.Er'
func b4() { _ = ap { 1 }; _ = ap { try t2() } }  // ! call can throw but is not marked with 'try'
func b5() { _ = re { 1 }; _ = re { try t1() } }  // ! call can throw but is not marked with 'try'
func b6() throws { let f: () throws(Er) -> Int = t1; let g: () throws -> Int = t2; let h: () -> Int = t2; _ = (f, g, h) }  // ! cannot convert value of type '() throws -> Swift.Int' to specified type '() throws(throwing2.Er) -> Swift.Int' | cannot convert value of type '() throws(throwing2.Er) -> Swift.Int' to specified type '() -> Swift.Int'
func b7() throws(Er) { throw E2.a }  // ! cannot convert value of type 'throwing2.E2' to thrown error type 'throwing2.Er'
func b8() throws(Er) { let c = { throw Er(code: 1) }; try c() }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'throwing2.Er'
func b9() throws(Int) {}  // ! thrown type 'Swift.Int' does not conform to the 'Error' protocol
func c1() { throw Er(code: 1) }  // ! errors thrown from here are not handled
func c2() { defer { try t1() }; let f = { try t1() }; f() }  // ! errors cannot be thrown out of a defer body
func c3() throws { let x = try t1() + t1(); let y = t1() + (try t1()); _ = (x, y) }  // ! call can throw but is not marked with 'try'
func c4() throws { _ = [try t1(), t1()]; _ = "\(t1())"; _ = try "\(t1())" }  // ! call can throw but is not marked with 'try' | call can throw but is not marked with 'try'
func c5(_ x: Int = try! t1(), _ y: Int = t1()) {}  // ! call can throw but is not marked with 'try'
func c6() { let x = try? t2(); let _: Int = x; let _: Int? = try? t2() }  // ! cannot convert value of type 'Swift.Int?' to specified type 'Swift.Int'
func c7() { guard let x = try? t1() else { }; _ = x }
func c8(_ s: Shape) { s.grow(by: 1) }  // ! cannot use mutating member on immutable value: 's' is a 'let' constant
func c9(_ s: inout any Shape) { s.grow(by: 1); s.area = 2; let q: Sq = s; _ = q }  // ! cannot assign to property: 'area' is a get-only property | cannot convert value of type 'throwing2.Shape' to specified type 'throwing2.Sq'
func d1() { var s: any Shape = Sq(s: 1); s = 1; s = Sq(s: 2); (s as! Sq).s = 1 }  // ! cannot assign value of type 'Swift.Int' to type 'Swift.Double' | cannot assign value of type 'Swift.Int' to type 'throwing2.Shape'
func d2(_ l: [any Shape]) -> Double { l.map(\.area).reduce(0, +) + l.map { $0.s }.first! }  // ! no way to call this with arguments of type ((_) -> _)
func d3(_ l: [Sq]) { let m: [any Shape] = l; let n: [Sq] = m; _ = n }  // ! cannot convert value of type '[throwing2.Shape]' to specified type '[throwing2.Sq]'
func d4() { let f: (any Shape) -> Double = \.area; let g: (Sq) -> Int = \.area; _ = (f, g) }  // ! key path value type 'Swift.Double' cannot be converted to contextual type 'Swift.Int'
func d5() -> any Shape { 1 }  // ! cannot convert value of type 'Swift.Int' to return type 'throwing2.Shape'
func d6() -> some Shape { if true { return Sq(s: 1) }; return 1 }  // ! return type of 'd6()' requires that 'Swift.Int' conform to 'throwing2.Shape'
func d7() { while 1 {}; repeat {} while "a"; if nil {} }  // ! cannot convert value of type '<<error type>>' to condition type 'Swift.Bool' | cannot convert value of type 'Swift.Int' to condition type 'Swift.Bool' | cannot convert value of type 'Swift.String' to condition type 'Swift.Bool'
func d8() { let x = 5; switch x { case 1...3: break; case "a": break; default: break }; switch x { case ..<1: break } }  // ! expression pattern of type 'Swift.String' cannot match values of type 'Swift.Int'
func d9() { return 1 }  // ! cannot convert value of type 'Swift.Int' to return type '()'
func e1() -> Int { return }  // ! non-void function should return a value
func e2() -> Int { return "a" }  // ! cannot convert value of type 'Swift.String' to return type 'Swift.Int'
func e3() { break; continue; fallthrough }  // ! 'continue' is only allowed inside a loop | 'fallthrough' is only allowed inside a switch | unlabeled 'break' is only allowed inside a loop or switch, a labeled break is required to exit an if or do
func e4() { a: for _ in 0..<1 { b: for _ in 0..<1 { continue c }; break b } }  // ! cannot find label 'b' in scope | cannot find label 'c' in scope
func e5() { let (x, x) = (1, 2); let y = y; _ = y }  // ! cannot find 'y' in scope | invalid redeclaration of 'x'
func e6() { print(zz); let zz = 1; _ = zz }  // ! cannot find 'zz' in scope
func e7() { let a: Int = 1, a = 2 }  // ! invalid redeclaration of 'a'
func e8(_ a: Int, _ a: Int) { func in1() {}; func in1() {} }  // ! invalid redeclaration of 'a' | invalid redeclaration of 'in1()'
