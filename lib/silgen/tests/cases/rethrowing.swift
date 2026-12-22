enum IE: Error { case mal, b }
typealias P = UnsafeMutableBufferPointer<Int>
func px2(_ p: Int) throws(IE) { throw .b }
func g<R, E: Error>(_ f: (inout P) throws(E) -> R) throws(E) -> R { var p = P(start: nil, count: 0); return try f(&p) }
func h<R, E: Error>(_ f: (P) throws(E) -> R) throws(E) -> R { let p = P(start: nil, count: 0); return try f(p) }
func d1() throws(IE) { try g { (out: inout P) throws(IE) in try px2(1) } }
func d2() throws(IE) { try h { (out: P) throws(IE) in try px2(1) } }
func d3() throws(IE) { try h { (out) throws(IE) in try px2(1) } }
func d4() throws(IE) { try h { (out: P) throws(IE) -> Void in try px2(1) } }
func d5() throws(IE) { try h { (out) throws(IE) -> Int in try px2(1); return 1 } }
func d6() throws(IE) -> Int { try h { (out) throws(IE) -> Int in try px2(1); return 1 } }
func d7() throws(IE) -> Int { let x = try h { (out) throws(IE) -> Int in try px2(1); return 1 }; return x }
func d8() throws(IE) { let c = { (o: P) throws(IE) in try px2(1) }; try h(c) }
