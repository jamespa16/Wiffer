enum B: Error { case a, b(Int) }
func t17() throws { }
func t11() throws(B) { }
func e1() { let f: () throws(B) -> Int = { try t17(); return 1 }; _ = f }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'throwers.B'
func e1_s0() { 
  let f: () throws(B) -> Int = { try t17(); return 1 } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'throwers.B'
func e1_s1() { let f: () throws(B) -> Int = { try t17(); return 1 }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'throwers.B'
  _ = f }
func e2() { let f: () throws(B) -> Void = { try t17() }; _ = f }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'throwers.B'
func e2_s0() { 
  let f: () throws(B) -> Void = { try t17() } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'throwers.B'
func e2_s1() { let f: () throws(B) -> Void = { try t17() }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'throwers.B'
  _ = f }
func e3() { let f: () throws(B) -> Void = { try t11() }; _ = f }
func e3_s0() { 
  let f: () throws(B) -> Void = { try t11() } }
func e3_s1() { let f: () throws(B) -> Void = { try t11() }
  _ = f }
func e4() { let f: () throws(B) -> Void = { throw B.a }; _ = f }
func e4_s0() { 
  let f: () throws(B) -> Void = { throw B.a } }
func e4_s1() { let f: () throws(B) -> Void = { throw B.a }
  _ = f }
func e5() { let f: () throws(B) -> Void = { throw 1 }; _ = f }  // ! this expression has no valid type
func e5_s0() { 
  let f: () throws(B) -> Void = { throw 1 } }  // ! this expression has no valid type
func e5_s1() { let f: () throws(B) -> Void = { throw 1 }  // ! this expression has no valid type
  _ = f }
func e6() { let f = { () throws(B) in try t17() }; _ = f }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'throwers.B'
func e6_s0() { 
  let f = { () throws(B) in try t17() } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'throwers.B'
func e6_s1() { let f = { () throws(B) in try t17() }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'throwers.B'
  _ = f }
func e7() { let f: () -> Void = { try t11() }; _ = f }  // ! cannot convert value of type '() throws -> ()' to specified type '() -> ()'
func e7_s0() { 
  let f: () -> Void = { try t11() } }  // ! cannot convert value of type '() throws -> ()' to specified type '() -> ()'
func e7_s1() { let f: () -> Void = { try t11() }  // ! cannot convert value of type '() throws -> ()' to specified type '() -> ()'
  _ = f }
func e8(_ f: () throws(B) -> Void) { e8 { try t17() }; e8 { try t11(); try t17() }; e8 { do { try t17() } catch { } }; e8 { do { try t17() } catch { throw error } } }  // ! no way to call this with arguments of type (() throws -> ()) | no way to call this with arguments of type (() throws -> ()) | no way to call this with arguments of type (() throws -> ())
func e8_s0(_ f: () throws(B) -> Void) { 
  e8 { try t17() } }  // ! no way to call this with arguments of type (() throws -> ())
func e8_s1(_ f: () throws(B) -> Void) { 
  e8 { try t11(); try t17() } }  // ! no way to call this with arguments of type (() throws -> ())
func e8_s2(_ f: () throws(B) -> Void) { 
  e8 { do { try t17() } catch { } } }
func e8_s3(_ f: () throws(B) -> Void) { 
  e8 { do { try t17() } catch { throw error } } }  // ! no way to call this with arguments of type (() throws -> ())
func e9<E: Error>(_ f: () throws(E) -> Void) throws(E) { try e9 { () throws(E) in try t17() }; try e9 { try t17() }; try f() }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'A' | thrown expression type 'Swift.Error' cannot be converted to error type 'A'
func e9_s0<E: Error>(_ f: () throws(E) -> Void) throws(E) { 
  try e9 { () throws(E) in try t17() } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'A'
func e9_s1<E: Error>(_ f: () throws(E) -> Void) throws(E) { 
  try e9 { try t17() } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'A'
func e9_s2<E: Error>(_ f: () throws(E) -> Void) throws(E) { 
  try f() }
func f1() throws(B) { try e9 { try t11() }; try e9 { try t17() }; try e9 { throw B.a } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'throwers.B' | thrown expression type 'Swift.Error' cannot be converted to error type 'throwers.B' | thrown expression type 'Swift.Error' cannot be converted to error type 'throwers.B'
func f1_s0() throws(B) { 
  try e9 { try t11() } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'throwers.B'
func f1_s1() throws(B) { 
  try e9 { try t17() } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'throwers.B'
func f1_s2() throws(B) { 
  try e9 { throw B.a } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'throwers.B'
func f2() throws(B) { let f: () throws -> Void = { try t17() }; try f() }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'throwers.B'
func f2_s0() throws(B) { 
  let f: () throws -> Void = { try t17() } }
func f2_s1() throws(B) { let f: () throws -> Void = { try t17() }
  try f() }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'throwers.B'
func f3() -> () throws(B) -> Int { { try t17(); return 1 } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'throwers.B'
func f4() { let f: () throws(B) -> Int = { if true { try t17() }; return 1 }; _ = f; let g: () throws(B) -> Int = { try t11(); return 1 }; _ = g }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'throwers.B'
func f4_s0() { 
  let f: () throws(B) -> Int = { if true { try t17() }; return 1 } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'throwers.B'
func f4_s1() { let f: () throws(B) -> Int = { if true { try t17() }; return 1 }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'throwers.B'
  _ = f }
func f4_s2() { let f: () throws(B) -> Int = { if true { try t17() }; return 1 }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'throwers.B'
  let g: () throws(B) -> Int = { try t11(); return 1 } }
func f4_s3() { let f: () throws(B) -> Int = { if true { try t17() }; return 1 }; let g: () throws(B) -> Int = { try t11(); return 1 }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'throwers.B'
  _ = g }
