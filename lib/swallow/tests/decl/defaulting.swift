class Th { required init() {} }
func s1<T: Th>(_ type: T.Type = Th.self, _ p: (T) -> Void = { _ in }) -> T { type.init() }  // ! cannot convert value of type 'defaulting.Th.Type' to default argument type 'A.Type'
func s2<T: Th>(_ type: T.Type = Th.self, _ p: (T) -> Void) -> T { type.init() }  // ! cannot convert value of type 'defaulting.Th.Type' to default argument type 'A.Type'
func s3<T: Th>(_ type: T.Type = Th.self, _ p: T) -> T { type.init() }  // ! cannot convert value of type 'defaulting.Th.Type' to default argument type 'A.Type'
func s4<T: Th>(_ type: T.Type = Th.self, _ p: T? = nil) -> T { type.init() }  // ! cannot convert value of type 'defaulting.Th.Type' to default argument type 'A.Type'
func s5<T: Th>(_ type: T.Type = Th.self, _ p: () -> T) -> T { type.init() }  // ! cannot convert value of type 'defaulting.Th.Type' to default argument type 'A.Type'
func s6<T: Th>(_ p: (T) -> Void = { _ in }, _ q: Int = 1) {}
func s7<T: Collection>(_ p: T = [1], _ q: (T.Element) -> Void = { _ in }) {}
func a1() { let x = s1(); _ = x; _ = s2 { _ in }; _ = s4() }
