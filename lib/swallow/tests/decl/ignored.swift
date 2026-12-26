func r7<T>(_ f: () -> T) -> T { f() }
func a(_ b: Bool) { r7 { if b { 1 } else { { } } } }  // ! function is unused
func c(_ b: Bool) { r7 { if b { 1 } else { a } } }  // ! function is unused
func d(_ b: Bool) { r7 { if b { a } else { a } } }  // ! function is unused
func e(_ b: Bool) { r7 { if b { a } else { } } }  // ! function is unused
