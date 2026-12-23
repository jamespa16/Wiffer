// `discard self`: what is in it goes, but its deinit doesn't run.
struct Handle: ~Copyable {
    var number: Int
    consuming func close() -> Int {
        let n = number
        discard self
        return n
    }
    consuming func give(_ keep: Bool) throws(Lost) -> Int {
        if keep { let n = number; discard self; return n }
        throw Lost()
    }
    deinit { closed(number) }
}
struct Lost: Error {}
func closed(_ n: Int) {}
