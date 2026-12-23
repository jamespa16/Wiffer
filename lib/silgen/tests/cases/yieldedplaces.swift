// Places behind ! that are yielded.
struct P { var o: [Int?] = []; var q: Int? = 1; var d: [Int: [Int]] = [:]
 subscript(i: Int) -> Int { get { o[i]! } _modify { yield &o[i]! } }
 var a: Int { get { q! } _modify { yield &(q!) } }
 var b: Int { get { 1 } _modify { if o.isEmpty { yield &q! } else { yield &o[0]! } } }
 var c: Int { get { 1 } _modify { yield &d[1]![0] } }
 var e: [Int] { _read { yield d[1]! } _modify { yield &self.d[2]! } } }
func f(_ p: inout P) { swap(&p.q!, &p.o[0]!); p.d[1]![0] += 1; p.q! += 1 }
