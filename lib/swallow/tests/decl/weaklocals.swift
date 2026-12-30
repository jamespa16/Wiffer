class C { }
func a1() { weak var x: C = C(); _ = x }  // ! 'weak' variable should have optional type 'weaklocals.C?'
func a2() { weak var x: C? = C(); _ = x }
func a3() { weak var x = C(); _ = x }
func a4() { weak var x: Int? = 1; _ = x }  // ! 'weak' may only be applied to class and class-bound protocol types, not 'Swift.Int'
func a5() { unowned var x: Int = 1; _ = x }  // ! 'unowned' may only be applied to class and class-bound protocol types, not 'Swift.Int'
func a6() { unowned let x: C = C(); _ = x }
func a7() { weak var x: C! = C(); _ = x }
func a8() { unowned let x = C(); _ = x }
func a9() { unowned let x: C? = C(); _ = x }
func b1<T>(_ t: T) { weak var x: T? = t; _ = x }  // ! 'weak' may only be applied to class and class-bound protocol types, not 'A'
func b2<T: AnyObject>(_ t: T) { weak var x: T? = t; unowned let y = t; unowned(unsafe) let z: T = t; _ = (x, y, z) }
func b3() { weak var x = 1; _ = x }  // ! 'weak' may only be applied to class and class-bound protocol types, not 'Swift.Int'
func b4() { weak let x: C? = C(); _ = x }
func b5() { weak var (x, y): (C?, C?) = (C(), C()); _ = (x, y) }
func b6() { weak var x: C?, y: C; _ = x }  // ! 'weak' variable should have optional type 'weaklocals.C?'
