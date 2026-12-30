protocol H { func st(_ s: String) -> K?; func rd(_ s: String) -> [UInt8]? }
struct K { var kind: E; var target: String?; var mode = 1 }
enum E { case file, directory, other }
struct SH { mutating func update(_ a: [UInt8]) {} }
func walk<X: H>(_ h: X, _ s: String, _ f: (String) -> Void) { f(s) }
func t1<X: H>(_ host: X, _ p: String) { var h = SH(); walk(host, p) { path in let link = host.st(path); if let t = link?.target { h.update(Array(t.utf8)) }; h.update([0]) } }
func t2<X: H>(_ host: X, _ p: String) { var h = SH(); walk(host, p) { path in let link = host.st(path); if let l = link { h.update(Array("\(l.mode)".utf8)); h.update([0]) }; h.update([0]) } }
func t3<X: H>(_ host: X, _ p: String) { var h = SH(); walk(host, p) { path in let link = host.st(path); if let l = link { h.update([0]) }; switch host.st(path)?.kind { case .file?: h.update(host.rd(path) ?? []); default: h.update([1]) }; h.update([0]) } }
func t4<X: H>(_ host: X, _ p: String) { var h = SH(); walk(host, p) { path in let link = host.st(path); if let t = link?.target { h.update([1]) }; switch host.st(path)?.kind { case .file?: h.update([2]); case .directory?: h.update([2]); default: h.update([1]) }; h.update([0]) } }
func u1<X: H>(_ host: X, _ p: String) { var h = SH(); walk(host, p) { path in let link = host.st(path); if let l = link { h.update([0]) }; if let t = link?.target { h.update([1]) }; h.update([0]) } }
func u2<X: H>(_ host: X, _ p: String) { var h = SH(); walk(host, p) { path in let link = host.st(path); switch host.st(path)?.kind { case .file?: h.update([1]); h.update(host.rd(path) ?? []); case .directory?: h.update([3]); default: h.update([1]) }; h.update([0]) } }
func u3<X: H>(_ host: X, _ p: String) { var h = SH(); walk(host, p) { path in
  h.update([0])
  let link = host.st(path); 
  if let l = link { h.update(Array("\(l.mode)".utf8)); h.update([0]) }
  if let t = link?.target { h.update(Array("link\0\(t)\0".utf8)) }
  switch host.st(path)?.kind { 
  case .file?: h.update([1]); h.update(host.rd(path) ?? [])
  case .directory?: h.update([3])
  default: h.update([1])
  }
  h.update([0]) } }
