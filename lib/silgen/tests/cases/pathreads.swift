// What is read through a key path: values, places, results of accessors.
func a<T, U>(_ x: T, _ k: KeyPath<T, U>) -> U { x[keyPath: k] }
func b<T, U>(_ x: T, _ k: WritableKeyPath<T, U>) -> U { x[keyPath: k] }
func c<T, U>(_ f: () -> T, _ k: KeyPath<T, U>) -> U { f()[keyPath: k] }
struct R<T> { let g: () -> T; var v: T { g() }; var w: T; func d<U>(_ k: KeyPath<T, U>) -> U { v[keyPath: k] }; func e<U>(_ k: KeyPath<T, U>) -> U { w[keyPath: k] }; func f<U>(_ k: KeyPath<T, U>) -> () -> U { { v[keyPath: k] } }; func h<U>(_ k: KeyPath<T, U>) -> () -> U { { w[keyPath: k] } } }
func j<U>(_ s: String, _ k: KeyPath<String, U>) -> () -> U { { s[keyPath: k] } }
func l<T>(_ s: T, _ k: KeyPath<T, String>) -> () -> String { { s[keyPath: k] } }
func n<T, U>(_ s: T, _ k: WritableKeyPath<T, U>) -> () -> U { { s[keyPath: k] } }
struct Q<T> { let g: () -> T; var v: T { get { g() } nonmutating set {} }; func f<U>(_ k: WritableKeyPath<T, U>) -> () -> U { { v[keyPath: k] } }; func e<U>(_ k: WritableKeyPath<T, U>) -> U { v[keyPath: k] } }
func wa<T, U>(_ x: T, _ k: WritableKeyPath<T, U>) -> U { var y = x; y[keyPath: k] = y[keyPath: k]; return y[keyPath: k] }
struct WQ<T> { let g: () -> T; var v: T { get { g() } nonmutating set {} }; var w: T; var u: T { get { w } set { w = newValue } }; func e<U>(_ k: WritableKeyPath<T, U>) -> U { v[keyPath: k] }; func f<U>(_ k: WritableKeyPath<T, U>) -> U { u[keyPath: k] }; mutating func h<U>(_ k: WritableKeyPath<T, U>) -> U { u[keyPath: k] }; mutating func i<U>(_ k: WritableKeyPath<T, U>) -> U { w[keyPath: k] } }
func wb<T: AnyObject, U>(_ x: T, _ k: ReferenceWritableKeyPath<T, U>) -> U { x[keyPath: k] }
func wc(_ q: WQ<Int>, _ k: WritableKeyPath<Int, String>) -> String { q.v[keyPath: k] }
func wd(_ q: WQ<[Int]>) -> Int { q.v[0] }
