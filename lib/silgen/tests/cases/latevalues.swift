// Local functions with the name of a variable that is declared after them, in values and
// default arguments.
struct A {
    var g: () -> Int = {
        let fd = 1
        func create(_ r: Int) -> Int { r + fd }
        let r = create(2)
        return create(r)
    }
}
let global: () -> Int = {
    let fd = 1
    func create(_ r: Int) -> Int { r + fd }
    let r = create(2)
    return create(r)
}
func d(_ f: () -> Int = { let fd = 1; func create(_ r: Int) -> Int { r + fd }; let r = create(2); return create(r) }) -> Int { f() }
