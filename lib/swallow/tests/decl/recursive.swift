protocol HP { var x: Int { get } }
extension Int: HP { var x: Int { 1 } }
func a1(_ x: some HP) -> some HP { if x.x == 1 { return a1(x) }; return a1(x) }  // ! 'a1(_:)' declares an opaque return type, but has no return statements in its body from which to infer an underlying type
func a2() -> some HP { a2() }  // ! 'a2()' declares an opaque return type, but has no return statements in its body from which to infer an underlying type
func a3() -> some HP { if true { return a3() }; return 1 }
func a4() -> some HP { return a4() }  // ! 'a4()' declares an opaque return type, but has no return statements in its body from which to infer an underlying type
func a5(_ x: some HP) -> some HP { a5(x) }  // ! 'a5(_:)' declares an opaque return type, but has no return statements in its body from which to infer an underlying type
func a6<T: HP>(_ x: T) -> some HP { if x.x == 1 { return a6(1) }; return a6(x) }  // ! the opaque return type was inferred as '<<opaque return type of recursive.a6>>.0', which defines the opaque type in terms of itself
func a7() -> [some HP] { a7() }  // ! 'a7()' declares an opaque return type, but has no return statements in its body from which to infer an underlying type
func a8() -> [some HP] { [a8()[0]] }  // ! 'a8()' declares an opaque return type, but has no return statements in its body from which to infer an underlying type
