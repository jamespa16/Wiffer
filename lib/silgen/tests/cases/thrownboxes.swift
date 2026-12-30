// An error of a concrete type that a call leaves in memory, thrown on as an `any Error`:
// swiftc makes room for the box before it takes the error.
enum Bad: Error { case plain, text(String) }
final class Keep { var n = 0 }
struct Two: Error { var a: Keep; var b: String }

func pass<T, E: Error>(_ body: () throws(E) -> T) throws(E) -> T { try body() }
func hand<T>(_ v: T) throws(Bad) -> T { v }
func give<T>(_ v: T) throws -> T { v }

func toCaller(_ k: Keep) throws -> Keep { try pass { () throws(Bad) -> Keep in try hand(k) } }
func generic<X>(_ x: X) throws -> X { try pass { () throws(Bad) -> X in try hand(x) } }
func structure(_ k: Keep) throws -> Int { try pass { () throws(Two) -> Int in throw Two(a: k, b: "b") } }
func same(_ k: Keep) throws(Bad) -> Keep { try pass { () throws(Bad) -> Keep in try hand(k) } }
func caught(_ k: Keep) -> Int {
    do {
        let l = try pass { () throws(Bad) -> Keep in try hand(k) }
        _ = try give(l)
        return l.n
    } catch { return 0 }
}
func caughtOnly(_ k: Keep) -> Int {
    do { return try pass { () throws(Bad) -> Keep in try hand(k) }.n } catch { if case .text = error { return 1 }; return 0 }
}
func forced(_ k: Keep) -> Keep? { try? pass { () throws(Bad) -> Keep in try hand(k) } }
func into<E: Error>(_ e: E.Type, _ k: Keep) throws -> Keep { try pass { () throws(E) -> Keep in k } }

// One of a type that nobody knows stays in memory.
func called<E: Error>(_ e: E, _ body: () throws(E) -> Int) throws -> Int { try body() }
func known<E: Error>(_ e: E, _ body: () throws(E) -> Int) -> Int {
    do {
        if e is Bad { throw Bad.plain }
        return try body()
    } catch { return 0 }
}
func onlyThat<E: Error>(_ e: E, _ body: () throws(E) -> Int) -> E? { do { _ = try body(); return nil } catch { return error } }
func turned<E: Error>(_ e: E, _ body: () throws(E) -> Int) throws(Bad) { do { _ = try body() } catch { throw .text("t") } }
struct Holder<E: Error> {
    var run: () throws(E) -> Keep
    func get() throws -> Keep { try run() }
    var kept: Keep { get throws { try pass(run) } }
    init(_ r: @escaping () throws(E) -> Keep) throws { run = r; _ = try r() }
}
