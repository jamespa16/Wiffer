// Local functions with default arguments and captures.
final class Realm { var count = 1; func note(_ n: Int) {} }
func outer(_ r: Realm, _ name: String?) -> String {
    let seen = name
    func prefix(_ s: String, _ size: Int = -1) -> String {
        if let c = seen { return c + (size >= 0 ? s : "") }
        return s
    }
    return prefix("a") + prefix("b", 2)
}
func joined(_ r: Realm) -> Int {
    func part(_ q: Realm, by step: Int = 2, _ more: [Int] = []) -> Int {
        let n = q.count
        defer { q.note(n) }
        if more.isEmpty { return part(q, by: step, [1]) }
        return n + step + r.count
    }
    let f = { part(r) }
    return part(r, by: 3) + f()
}
struct Box { var a: Int; func each() -> Int { func one(_ n: Int = 1) -> Int { a + n }; return one() + one(2) } }
