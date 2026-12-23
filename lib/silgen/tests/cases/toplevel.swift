// main
var a = { 1 }()
let b = [1].map { $0 + a }
func f() -> Int { a }
if a > 2 { a = f() }
let c: () -> Int = { a + b.count }
for i in 0..<3 { let d = { i + 1 }; a += d() }
defer { a = 9 }
var k: Int
k = 4
let (p, q) = (a, c())
a = p + q + k
do { let z = 4; func g() -> Int { z + a }; a = g() }
