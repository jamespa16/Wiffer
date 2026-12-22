enum J0: Hashable { case a(Int), b, c(String), d(x: Int, y: Int) }
struct J1 { enum J: Hashable { case a(Int), b, c(String) } }
struct J2<T> { enum J: Hashable { case a(Int), b, c(String), d(x: Int, y: Int) } }
enum J3<T: Hashable>: Hashable { case a(Int), b, c(T), d(x: Int, y: [T]) }
func f() { enum J: Hashable { case a(Int), b }; _ = J.a(1) == J.b }
