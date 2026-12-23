// one part of a call's tuple, tested and bound
final class W { var n = 0; func close() {} }
func open(_ s: String) -> (window: W?, message: String) { (nil, s) }
func open2(_ s: String) -> (W, message: String) { (W(), s) }
struct T { mutating func check(_ s: String, _ b: Bool) { } }
func g1(_ t: inout T) { guard let w = open("a").window else { t.check("no", false); return }; w.n = 1 }
func g2(_ t: inout T) { if let w = open("a").window { w.n = 1 } else { t.check("x", open("b").message == "a") } }
func g3(_ t: inout T) { t.check("a", open("a").window == nil && open("b").window != nil); t.check(open("c").message, open("d").window?.n == 1) }
func g4(_ t: inout T) { guard let w = open("a").window, let x = open(open("b").message).window else { t.check("no", false); return }; w.n = x.n; w.close() }
func g5(_ t: inout T) { let m = open("a").message; let v = open("a").window; open2("a").0.close(); if let v { v.n = m.count } }
