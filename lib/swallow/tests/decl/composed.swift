// What `any C & P` conforms to: nothing that only C does.
class CmB: Hashable { static func == (a: CmB, b: CmB) -> Bool { a === b }; func hash(into h: inout Hasher) { } }
class CmE: Error { }
protocol CmQ { }
class CmD: CmQ { }
struct CmW<T: Hashable> { }
struct CmWE<T: Error> { }
struct CmWQ<T: CmQ> { }
func cm1(_ a: CmW<any CmB & Sendable>) { }
func cm2(_ a: CmW<any CmB & CmQ>) { }  // ! type 'main.CmB & main.CmQ' does not conform to protocol 'Hashable'
func cm3(_ a: CmWE<any CmE & CmQ>) { }  // ! type 'main.CmE & main.CmQ' does not conform to protocol 'Error'
func cm4(_ a: CmWQ<any CmD & CmQ>) { }  // ! type 'main.CmD & main.CmQ' does not conform to protocol 'CmQ'
func cm5(_ a: CmWE<any Error & CmQ>) { }  // ! type 'Swift.Error & main.CmQ' does not conform to protocol 'Error'
func cm6(_ a: CmWE<any Error & Sendable>) { }
func cm7(_ a: Set<any CmB & CmQ>) { }  // ! type 'main.CmB & main.CmQ' does not conform to protocol 'Hashable'
func cm8<T: Hashable>(_ a: [T], _ b: T) { }
func cm9(_ a: [any CmB & CmQ], _ b: any CmB & CmQ) { cm8(a, b) }
