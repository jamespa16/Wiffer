func f1<T>(c: T, d: () -> Int = { 5 }) {}
func f2<T>(c: T, d: () -> Int) {}
func f3<T>(c: T) {}
func f4(c: Any, d: () -> Int = { 5 }) {}
func f5(c: Any) {}
func f6(c: Any?, d: () -> Int = { 5 }) {}
func f7<T>(c: T?, d: (() -> Int)? = nil) {}
func f8(c: Any = 1, d: () -> Int) {}
func f9<T>(c: T, d: Int = 1) {}
func a1() { f1 { 1 } }  // ! no way to call this with arguments of type (() -> Swift.Int)
func a2() { f2 { 1 } d: { 2 } }  // ! no way to call this with arguments of type (() -> Swift.Int, () -> Swift.Int)
func a3() { f3 { 1 } }
func a4() { f4 { 1 } }  // ! no way to call this with arguments of type (() -> Swift.Int)
func a5() { f5 { 1 } }
func a6() { f6 { 1 } }  // ! no way to call this with arguments of type (() -> Swift.Int)
func a7() { f7 { 1 } }  // ! no way to call this with arguments of type (() -> Swift.Int)
func a8() { f8 { 1 } }
func a9() { f9 { 1 } }
