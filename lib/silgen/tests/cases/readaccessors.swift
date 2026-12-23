// _read and _modify of members, elements and what is computed.
struct M { var d: [Double]; var e: [String]; var f: (Int, String)
 subscript(i: Int) -> Double { _read { yield d[i] } }
 subscript(a i: Int) -> String { _read { yield e[i] } }
 subscript(b i: Int) -> String { _read { yield e[i] + "" } }
 subscript(d i: Int) -> String { _read { let s = e[i]; yield s } }
 subscript(e i: Int) -> [String] { _read { yield e } _modify { yield &e } }
 var g: Int { _read { yield d.count } }
 var h: Double { _read { yield d[d.count - 1] * 2 } }
 var i: String? { _read { yield e.first } }
}
