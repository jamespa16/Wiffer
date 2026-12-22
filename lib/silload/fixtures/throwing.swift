// Typed errors in functions that a type parameter stands for, and what a declaration can say:
// default values in payloads, an alignment.

enum Oops: Error { case bad(Int) }

func call(_ s: (Int) throws(Oops) -> UInt64) -> UInt64 { do throws(Oops) { return try s(3) } catch { return 0 } }
func mapped(_ s: ((Int) throws(Oops) -> UInt64)?) -> UInt64? { s.map { call($0) } }
func never(_ s: ((Int) throws(Never) -> UInt64)?) -> UInt64? { s.map { $0(1) } }
func parts(_ s: ((Int, String) throws(Oops) -> (Int, String))?) -> Bool { s.map { (try? $0(1, "")) == nil } ?? false }
func nothing(_ s: ((String) throws(Oops) -> Void)?) -> Bool { s.map { (try? $0("")) == nil } ?? false }
func generic<E: Error>(_ s: ((Int) throws(E) -> UInt64)?) -> Bool { s.map { (try? $0(1)) == nil } ?? false }

struct Holder<T> { var f: T }
struct Thrower<T, E: Error> { var f: (T) throws(E) -> T }
func fields(_ a: Holder<(Int) throws(Oops) -> String>, _ b: Thrower<Int, Oops>) -> Bool { (try? a.f(1)) == nil && (try? b.f(2)) == nil }
func list() -> [(Int) throws(Oops) -> Int] {
    func f(_ x: Int) throws(Oops) -> Int { if x == 0 { throw .bad(1) }; return x }
    return [f]
}

enum Command {
    case run([String], stdout: String? = nil, _ m: [Int: (Int, Int)] = [1: (2, 3)], end: UInt8 = UInt8("),".utf8.count))
    case none
}
func command(_ c: Command) -> Int {
    switch c {
    case .run(let a, let b, _, let end): return a.count + (b == nil ? 0 : 1) + Int(end)
    case .none: return 0
    }
}
func run() -> Command { .run(["a"]) }

@_alignment(16) struct Aligned { var a: Int }
func aligned(_ a: Aligned) -> Int { a.a }
