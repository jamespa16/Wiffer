class C { deinit { } }
func a1() { let t = (a: 1, b: 2); t.c }  // ! value of type '(a: Swift.Int, b: Swift.Int)' has no member 'c'
func a2(_ t: (a: Int, b: Int)) { t.c }  // ! value of type '(a: Swift.Int, b: Swift.Int)' has no member 'c'
func a3(_ t: (a: Int, b: Int)) { _ = t.c }  // ! value of type '(a: Swift.Int, b: Swift.Int)' has no member 'c'
func a4() { let d = { [weak x = 1] in x }; _ = d }  // ! 'weak' may only be applied to class and class-bound protocol types, not 'Swift.Int'
func a5() { let n = 1; let d = { [unowned n] in n }; _ = d; weak var w = 1; _ = w; unowned let u = C(); _ = u }  // ! 'unowned' may only be applied to class and class-bound protocol types, not 'Swift.Int' | 'weak' may only be applied to class and class-bound protocol types, not 'Swift.Int'
func a6(_ c: C) { c.deinit(); let f = c.deinit; _ = f; C.deinit }  // ! function is unused
func a7<T>(_ t: T) { _ = { [weak t] in t } }  // ! 'weak' may only be applied to class and class-bound protocol types, not 'A'
func a8<T: AnyObject>(_ t: T, _ o: C?, _ p: any Error, _ q: AnyObject) { _ = { [weak t, weak o, weak q] in _ = t; _ = o; _ = q }; _ = { [weak p] in _ = p }; _ = { [unowned o] in _ = o } }  // ! 'weak' may only be applied to class and class-bound protocol types, not 'Swift.Error'
