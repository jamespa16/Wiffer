protocol P { associatedtype T; var o: T? { get set }; var a: [T] { get set } }
struct A: P { var o: Int?; var a: [Int] }
protocol PN: ~Copyable { associatedtype T: ~Copyable; var o: T? { get set }; var v: T { get set } }
struct N: ~Copyable { var x = 0 }
struct B: PN, ~Copyable { var o: N?; var v: N }
struct C: PN { var o: Int?; var v: Int }
