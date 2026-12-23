// main
// Local functions with the name of a variable that is declared after them, outside of functions.
let mode = 1
if mode == 1 {
    let fd = mode
    func create(_ r: Int) -> Int { r + fd }
    let r = create(2)
    _ = create(r)
}
switch mode {
case 1:
    let fd = mode
    var count = 0
    func add(_ r: Int) { count += r + fd }
    var r = 2
    add(r)
    r = count
    add(r)
default: break
}
