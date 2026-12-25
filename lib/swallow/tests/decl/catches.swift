// What a do and its clauses throw again, by type.

// MARK: tc1
enum Tc1F: Error { case x, y(Int) }
struct Tc1H: Error { }
func tc1_a1() { do { } catch Tc1F.x { } }
func tc1_a2() throws { do { } catch Tc1F.x { } }
func tc1_a3() { do { } catch { } }
func tc1_a4() { do { } catch Tc1F.x { } catch { } }
func tc1_a5(_ b: Bool) { do { } catch where b { } }
func tc1_a6(_ b: Bool) throws(Tc1H) { do { } catch where b { } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'catches.Tc1H'
func tc1_a7(_ b: Bool) throws(Tc1F) { do { } catch Tc1F.x { } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'catches.Tc1F'
func tc1_a8(_ b: Bool) throws(Tc1H) { do throws(Tc1H) { do { } catch where b { } } catch where b { } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'catches.Tc1H'
func tc1_a9(_ b: Bool) { do { do { } catch where b { } } catch { _ = error } }
func tc1_b1(_ b: Bool) { do throws(Tc1H) { do { } catch where b { } } catch { _ = error } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'catches.Tc1H'
func tc1_b2(_ b: Bool) { do throws(Tc1H) { } catch where b { } }
func tc1_b3(_ b: Bool) { do throws(Tc1H) { } catch { } }
func tc1_b4(_ b: Bool) { do throws(Tc1F) { } catch Tc1F.x { } }
func tc1_b5(_ b: Bool) { do throws(Tc1F) { } catch .x { } catch .y { } }
func tc1_b6(_ b: Bool) { do { } catch is Tc1H { } catch let e as Tc1F { _ = e } catch let e { _ = e } }
func tc1_b7(_ b: Bool) { let f = { do { } catch Tc1F.x { } }; f() }
func tc1_b8(_ b: Bool) { let f = { do { } catch where b { } }; f() }
func tc1_b9(_ b: Bool) { let f = { do { } catch where b { }; return 1 }; _ = f() }
func tc1_c1(_ b: Bool, _ an: Any) throws { do { _ = 1 } catch where b { if b, let v5 = an as? Int { } } }
func tc1_c2(_ b: Bool, _ an: Any) throws { do { do { var v3 = !b } } catch where b { if b, let v5 = an as? Int { } } }
func tc1_c3(_ b: Bool, _ an: Any) throws { do throws(Tc1H) { do { var v3 = !b } } catch where b { if b, let v5 = an as? Int { } } }
func tc1_c4(_ b: Bool, _ an: Any) throws { do throws(Tc1H) { } catch where b { } }
func tc1_c5(_ b: Bool, _ an: Any) throws { do throws(Tc1H) { } catch where b { if case .x = .y(1) { } } }  // ! pattern cannot match values of type '<<error type>>'
enum Tc1N: Int { case a, b }
func tc1_c6(_ b: Bool, _ an: Any) throws { if case Tc1N.b = .b, let v5 = an as? Int { } }
func tc1_c7(_ b: Bool, _ an: Any) throws { if case Tc1N.b = .b { } }
func tc1_c8(_ b: Bool, _ an: Any) throws { if case .b = Tc1N.b { }; switch Tc1N.b { case .b: break; default: break } }
func tc1_c9(_ b: Bool) { if case Optional.some(1) = .none { }; if case 1 = .max { }; if case .some(1) = nil as Int? { }; if case Tc1N? .some(.b) = .none { } }  // ! pattern cannot match values of type '<<error type>>' | pattern cannot match values of type '<<error type>>'
func tc1_d1(_ b: Bool) { if case is Int = 1 as Any { }; if case (Tc1N.a, 1) = (.b, 1) { }; if case let x as Tc1N = .b as Any { }; for case Tc1N.b in [.a, .b] { } }  // ! pattern cannot match values of type '<<error type>>'

// MARK: tc2
enum Tc2F: Error { case x, y(Int) }
struct Tc2H: Error { }
func tc2_a1(_ b: Bool) throws(Tc2H) { do { } catch where b { } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'catches.Tc2H'
func tc2_a2(_ b: Bool) throws(Tc2H) { do { _ = 1 } catch is Tc2F { } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'catches.Tc2H'
func tc2_a3(_ b: Bool) throws(Tc2H) { do { do { } catch is Tc2F { } } catch { } }
func tc2_a4(_ b: Bool) throws(Tc2H) { do { do { } catch is Tc2F { } } catch is Tc2F { } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'catches.Tc2H'
func tc2_a5(_ b: Bool) throws(Tc2H) { do { } }
func tc2_a6(_ b: Bool) throws(Tc2H) { let f = { () throws(Tc2H) in do { } catch where b { } }; try f() }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'catches.Tc2H'
func tc2_a7(_ b: Bool) { let f = { () in do { } catch where b { } }; f() }
func tc2_a8(_ b: Bool) { do { do { } catch where b { } } catch { let e: Never = error } }  // ! cannot convert value of type 'Swift.Error' to specified type 'Swift.Never'
func tc2_a9(_ b: Bool) { do { do { } catch where b { } } catch { let e: any Error = error } }
func tc2_b1(_ b: Bool) { do throws(Tc2H) { do { } catch { } } catch { } }
func tc2_b2(_ b: Bool) { do throws(Tc2H) { do throws(Tc2F) { } catch where b { } } catch { } }  // ! thrown expression type 'catches.Tc2F' cannot be converted to error type 'catches.Tc2H'
func tc2_b3(_ b: Bool) { do throws(Tc2H) { do throws(Tc2H) { } catch where b { } } catch { } }
func tc2_b4(_ b: Bool) throws(Never) { do { } catch where b { } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'Swift.Never'
func tc2_b5(_ b: Bool) throws(any Error) { do { } catch where b { } }
func tc2_b6(_ b: Bool) { do throws(Never) { do { } catch where b { } } catch { } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'Swift.Never'
func tc2_b7<E: Error>(_ b: Bool, _ e: E) throws(E) { do { } catch where b { } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'A'
func tc2_b8(_ b: Bool) { try? { () throws(Tc2H) in do { } catch where b { } }() }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'catches.Tc2H'
func tc2_b9(_ b: Bool) { defer { do { } catch where b { } } }
func tc2_c1(_ b: Bool) throws(Tc2H) { do throws(Tc2H) { } catch where b { } }
func tc2_c2(_ b: Bool) throws(Tc2H) { do throws(Tc2F) { } catch where b { } }  // ! thrown expression type 'catches.Tc2F' cannot be converted to error type 'catches.Tc2H'
func tc2_c3(_ b: Bool) { do throws(Tc2F) { } catch where b { } }
func tc2_c4(_ b: Bool) throws(Tc2H) { do { throw Tc2H() } catch where b { } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'catches.Tc2H'
func tc2_c5(_ b: Bool) throws(Tc2H) { if b { do { throw Tc2H() } catch where b { } } else { do { } catch where b { } } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'catches.Tc2H' | thrown expression type 'Swift.Error' cannot be converted to error type 'catches.Tc2H'
func tc2_c6(_ b: Bool) throws(Tc2H) { do { do { } catch where b { }; throw Tc2H() } catch where b { } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'catches.Tc2H'
func tc2_c7(_ b: Bool) throws(Tc2H) { do { do { } catch where b { throw Tc2H() } } catch where b { } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'catches.Tc2H'
var tc2_g1: Int { get throws(Tc2H) { do { } catch is Tc2H { }; return 1 } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'catches.Tc2H'
struct Tc2Z { init(_ b: Bool) throws(Tc2H) { do { } catch where b { } } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'catches.Tc2H'

// MARK: tc3
enum Tc3F: Error { case x, y(Int) }
struct Tc3H: Error { }
func tc3_hh() throws(Tc3H) { }
func tc3_ff() throws(Tc3F) { }
func tc3_gg() throws { }
func tc3_a1(_ b: Bool) { do { do { } catch where b { }; try tc3_hh() } catch { } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'catches.Tc3H'
func tc3_a2(_ b: Bool) { do { do { try tc3_ff() } catch where b { }; try tc3_hh() } catch { } }
func tc3_a3(_ b: Bool) { do { do { try tc3_hh() } catch where b { }; try tc3_hh() } catch { } }
func tc3_a4(_ b: Bool) { do { do throws(Tc3F) { } catch where b { }; try tc3_hh() } catch { let e: Tc3H = error } }  // ! thrown expression type 'catches.Tc3F' cannot be converted to error type 'catches.Tc3H'
func tc3_a5(_ b: Bool) { do { do throws(Tc3F) { } catch where b { }; try tc3_hh() } catch { } }  // ! thrown expression type 'catches.Tc3F' cannot be converted to error type 'catches.Tc3H'
func tc3_a6(_ b: Bool) throws(Tc3H) { do { try tc3_hh() } catch where b { try tc3_hh() } }
func tc3_a7(_ b: Bool) throws(Tc3H) { do { try tc3_ff() } catch where b { try tc3_hh() } }  // ! thrown expression type 'catches.Tc3F' cannot be converted to error type 'catches.Tc3H'
func tc3_a8(_ b: Bool) throws(Tc3H) { do { try tc3_hh() } catch where b { try tc3_ff() } }  // ! thrown expression type 'catches.Tc3F' cannot be converted to error type 'catches.Tc3H'
func tc3_a9(_ b: Bool) throws(Tc3H) { do throws(Tc3H) { try tc3_ff() } catch where b { } }  // ! thrown expression type 'catches.Tc3F' cannot be converted to error type 'catches.Tc3H'
func tc3_b1(_ b: Bool) throws(Tc3H) { do { try tc3_hh(); try tc3_ff() } catch where b { } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'catches.Tc3H'
func tc3_b2(_ b: Bool) throws(Tc3H) { do { do { try tc3_gg() } catch where b { } } catch where b { } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'catches.Tc3H'
func tc3_b3(_ b: Bool) throws(Tc3H) { do { do { try tc3_gg() } catch where b { } } catch is Tc3H { } catch { } }
func tc3_b4(_ b: Bool) throws(Tc3H) { do { do { } catch where b { } } catch { throw Tc3H() } }
func tc3_b5(_ b: Bool) { do { do { } catch is Tc3F { }; try tc3_ff() } catch .x { } catch .y { } }  // ! errors thrown from here are not handled because the enclosing catch is not exhaustive
func tc3_b6(_ b: Bool) { let f = { do { } catch is Tc3F { }; try tc3_hh() }; try? f() }
func tc3_b7(_ b: Bool) { let f: () throws(Tc3H) -> Void = { do { } catch is Tc3F { } }; try? f() }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'catches.Tc3H'
func tc3_b8(_ b: Bool) { let f: () throws(Tc3H) -> Void = { do { try tc3_hh() } catch where b { } }; try? f() }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'catches.Tc3H'
func tc3_b9(_ b: Bool) { let f: () throws(Tc3H) -> Void = { do { try tc3_ff() } catch where b { } }; try? f() }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'catches.Tc3H'
func tc3_c1(_ b: Bool) { let f: () -> Void = { do { } catch where b { } }; f() }
func tc3_c2(_ b: Bool) { let f: () -> Void = { do { try tc3_hh() } catch where b { } }; f() }  // ! cannot convert value of type '() throws -> ()' to specified type '() -> ()'
func tc3_c3(_ b: Bool) { defer { do { } catch where b { } } }
func tc3_c4(_ b: Bool) throws(Tc3H) { defer { do { } catch where b { } } }
func tc3_c5(_ b: Bool) throws(Tc3H) { func l() { do { } catch where b { } }; func m() throws(Tc3F) { do { } catch where b { } } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'catches.Tc3F'
func tc3_c6(_ b: Bool) throws(Tc3H) {
  do {
    try tc3_ff()
  } catch where b {
    try tc3_hh()
  }  // ! thrown expression type 'catches.Tc3F' cannot be converted to error type 'catches.Tc3H'
}
func tc3_c7(_ b: Bool) throws(Tc3H) {
  do {
    try tc3_hh()
    do {
    } catch where b {
    }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'catches.Tc3H'
  } catch where b {
  }
}
func tc3_c8(_ b: Bool) rethrows { do { } catch where b { } }  // ! 'rethrows' function must take a throwing function argument
func tc3_c9(_ b: Bool, _ f: () throws -> Void) rethrows { do { } catch where b { } }
func tc3_d1<E: Error>(_ b: Bool, _ f: () throws(E) -> Void) throws(E) { do { try f() } catch where b { } }
func tc3_d2<E: Error>(_ b: Bool, _ f: () throws(E) -> Void) throws(E) { do { } catch where b { } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'A'
