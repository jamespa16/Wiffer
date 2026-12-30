protocol PP {}; class Ba<T>: PP {}; class Ot {}
protocol P5 where Self: Ot {}; protocol P6 {}; protocol P7: Ot {}
class Me: PP {}
func ac<T>(_: Ba<T>) {}
func ac<T>(_: Ba<T> & PP) {}  // ! invalid redeclaration of 'ac(_:)'
func ad(_: Me) {}
func ad(_: Me & PP) {}  // ! invalid redeclaration of 'ad(_:)'
func ae(_: Me) {}
func ae(_: Me & AnyObject) {}  // ! invalid redeclaration of 'ae(_:)'
func iv(_: P5 & P6 & Ot) {}
func iv(_: P5 & P6) {}  // ! invalid redeclaration of 'iv(_:)'
func iw(_: P7) {}
func iw(_: P7 & Ot) {}
func ix(_: P5) {}
func ix(_: P5 & AnyObject) {}
func iy(_: [Me]) {}
func iy(_: [Me & PP]) {}  // ! invalid redeclaration of 'iy(_:)'
func iz() -> Me { Me() }
func iz() -> Me & PP { Me() }  // ! invalid redeclaration of 'iz()'
protocol Q1 {}; protocol Q2: Q1 {}
func ja(_: Q2) {}
func ja(_: Q2 & Q1) {}  // ! invalid redeclaration of 'ja(_:)'
let x: any Me & PP = Me()
let y: Me = x
func z1(_ a: any P7 & Ot) -> any P7 { a }
func z2(_ a: any P7) -> any P7 & Ot { a }
