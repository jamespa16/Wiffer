// main
// observed properties, tuples of C functions
public struct Q1 { public var w = 1 { willSet { n = 2 } didSet { n = 3 } }; public var o = 1 { didSet { n = oldValue } }; public var a = 1 { willSet { n = newValue } }; var n = 0 }
struct Q2 { var w = 1 { willSet { n = 2 } didSet { n = 3 } }; var o = 1 { didSet { n = oldValue } }; var a = 1 { willSet { n = newValue } }; var s = 1 { didSet { n = 4 } }; var n = 0 }
final class Q3 { var w = 1 { willSet { n = 2 } didSet { n = 3 } }; var o = 1 { didSet { n = oldValue } }; var a = 1 { willSet { n = newValue } }; var s = 1 { didSet { n = 4 } }; var n = 0 }
let hs: (@convention(c) (Int32) -> Int32, Int) = ({ $0 &+ 1 }, 3)
let hq: ((Int32) -> Int32, Int) = ({ $0 &+ 1 }, 3)
func loc() { let hs: (@convention(c) (Int32) -> Int32, Int) = ({ $0 &+ 1 }, 3); _ = hs.0(1); let q: (Int, @convention(c) (Int32) -> Int32); q = (3, { $0 &+ 2 }); _ = q.1(3) }
