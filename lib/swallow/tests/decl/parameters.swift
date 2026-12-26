// Declarations that are wrong, each on its line
enum C6061 { case a(a b: Int, c b: Int) }  // ! enum case cannot have keyword arguments | enum case cannot have keyword arguments | invalid redeclaration of 'b'
protocol C6102 { func f(a: Int... = 1) }  // ! variadic parameter cannot have a default value
func f6153(a: consuming inout Int) { }  // ! parameter may have at most one of the 'inout', 'borrowing', or 'consuming' specifiers
func f6193(a: Int, b) { }  // ! expected ':' and type in parameter | type is not supported
func f6049(a: Int, a: Int) { }  // ! invalid redeclaration of 'a'
struct C6076 { subscript(a: Int..., b: Int) -> Int { 0 } }  // ! a parameter following a variadic parameter requires a label
enum C6077 { case a(a: Int..., b: Int) }  // ! unexpected code '..., b: Int' in parameter clause
func f6097(a: Int... = 1) { }  // ! variadic parameter cannot have a default value
func f6105(a: inout Int = 1) { }  // ! cannot provide default value to inout parameter 'a'
struct C6108 { subscript(a: inout Int = 1) -> Int { 0 } }  // ! 'inout' may only be used on function or initializer parameters
func f6113(a: inout Int...) { }  // ! 'inout' must not be used on variadic parameters
func f6137(a: Int = b, b: Int = 1) { }  // ! cannot find 'b' in scope
func f6161(a: @escaping Int) { }  // ! '@escaping' only applies to function types
enum C6173 { case a(a: @escaping () -> Void) }  // ! '@escaping' may only be used in function parameter position
func f6177(a: @autoclosure Int) { }  // ! '@autoclosure' only applies to function types
enum C6213 { case a(a: some Equatable) }  // ! 'some' types are only permitted in parameters, results and variables
func f6217(a: Self) { }  // ! 'Self' is only available in a type
enum C6221 { case a(a: Self) }  // ! recursive enum 'C6221' is not marked 'indirect'
class C6223 { func f(a: Self) { }; init() { } }  // ! covariant 'Self' or 'Self?' can only appear as the type of a property, subscript or method result; did you mean 'C6223'?
func f6224() { func g(a: Self) { } }  // ! 'Self' is only available in a type
func f6265(inout a: Int) { }  // ! 'inout' before a parameter name is not allowed
func f6249(a: @escaping (() -> Void)?) { }  // ! closure is already escaping in optional type argument
func f6281(a: (Int, inout Int)) { }  // ! 'inout' may only be used on parameters
func f6297<T>() { fatalError() }  // ! generic parameter 'T' is not used in function signature
func f6355<T: Int>(_ a: T) { fatalError() }  // ! type 'A' constrained to non-protocol, non-class type 'Swift.Int'
func f6367<T: Sequence>(_ a: T) where T.Foo == Int { fatalError() }  // ! 'Foo' is not a member type of type 'A'
func f6379<T>(_ a: T?) where T: ~Copyable { fatalError() }  // ! parameter of noncopyable type 'A?' must specify ownership
