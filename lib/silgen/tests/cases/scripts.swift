// main
// a program's main file: local functions that use variables, closures over them
struct Info { var w = 0, h = 0 }
enum Fault: Error { case bad(Int), worse }
func call(_ a: Int, _ b: Int) throws(Fault) -> Int { if a < 0 { throw .bad(a) }; return a + b }
let words = ["a", "bb", "ccc"]
if words.count > 1 && words[1] == "bb" {
    var failed = 0
    func expect(_ what: String, _ r: Int, _ e: Int) { if r != -e { print("bad \(what) \(r)"); failed += 1 } }
    var info = Info()
    let title = words[0]
    withUnsafeMutablePointer(to: &info) { p in
        expect("one", p.pointee.w, 3)
        expect(title, p.pointee.h, title.utf8.count)
    }
    withUnsafeMutablePointer(to: &info) { p in p.pointee.w += failed; failed += 1 }
    let twice = { expect("twice", failed, 2) }
    twice(); twice()
    print("\(failed) failed")
}
func parse(_ s: String) -> Int? { var n = 0; for c in s.utf8 { guard c >= 48, c < 58 else { return nil }; n = n * 10 + Int(c - 48) }; return n }
guard let count = parse("12") else { fatalError("no count") }
var total = count
func more(_ n: Int) { total += n * count }
for i in 0..<count where i % 2 == 0 { more(i); defer { total -= 1 }; if i > 6 { break } }
let table = words.map { (name: $0, size: $0.utf8.count + count) }
for (name, size) in table { print("\(name)=\(size)") }
do { print(try call(1, 2)); print(try call(-1, 2)) } catch .bad(let n) { print("bad \(n)"); total = n } catch { print("worse") }
switch (total, table.first?.size) { case (0..., let s?) where s > count: print("some \(s)"); case (_, nil): print("nil"); default: print(total) }
var stack: [() -> Int] = []
for k in 1...3 { var own = k; stack.append { own += count; return own * total } }
while let f = stack.popLast() { print(f()) }
var late = words.reduce(0) { $0 + $1.utf8.count }
print(late)
