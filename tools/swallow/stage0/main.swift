// Stage-0 driver (SELF_HOST_ROADMAP.md SH0): reads Swift file paths from
// stdin, one per line; parses each with the vendored SwiftParser (compiled as
// one Embedded module with SwiftSyntax) and checks that (a) there are no
// syntax errors and (b) printing the tree gives back the source byte for
// byte. Prints a summary; exit status 1 on any failure.

struct ByteSink: TextOutputStream {
  var bytes: [UInt8] = []
  mutating func write(_ s: String) { bytes.append(contentsOf: Array(s.utf8)) }
}

func readFile(_ path: String) -> [UInt8]? {
  guard let f = fopen(path, "rb") else { return nil }
  var out: [UInt8] = []
  var buf = [UInt8](repeating: 0, count: 65536)
  while true {
    let n = fread(&buf, 1, 65536, f)
    if n <= 0 { break }
    out.append(contentsOf: buf[0..<Int(n)])
  }
  fclose(f)
  return out
}

func readLine() -> String? {
  var bytes: [UInt8] = []
  while true {
    let c = getchar()
    if c < 0 { return bytes.isEmpty ? nil : String(decoding: bytes, as: UTF8.self) }
    if c == 10 { return String(decoding: bytes, as: UTF8.self) }
    bytes.append(UInt8(truncatingIfNeeded: c))
  }
}

func hasError(_ node: Syntax) -> Bool {
  // Iterative walk: no recursion on input depth.
  var stack: [Syntax] = [node]
  while let n = stack.popLast() {
    if n.hasError { return true }
    if n.kind == .missing { return true }
    for c in n.children(viewMode: .sourceAccurate) { stack.append(c) }
    if stack.count > 1_000_000 { return true }
  }
  return false
}

var files = 0, bytes = 0, bad = 0
while let path = readLine() {
  guard path != "", let src = readFile(path) else { continue }
  files += 1
  bytes += src.count
  let tree = src.withUnsafeBufferPointer { Parser.parse(source: $0) }
  var ok = true
  if tree.hasError { ok = false; puts("FAIL syntax error: " + path) }
  var printed = ByteSink()
  printed.bytes.reserveCapacity(src.count)
  tree.write(to: &printed)
  if printed.bytes != src { ok = false; puts("FAIL round trip differs: " + path) }
  if !ok { bad += 1 }
}
puts("stage0: parsed \(files) files, \(bytes) bytes, \(bad) failures")
exit(bad == 0 && files > 0 ? 0 : 1)
