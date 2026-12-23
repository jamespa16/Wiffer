// Which of several witness thunks from SIL text implements `init(truncatingIfNeeded:)`. The
// text of a witness table has no argument labels, but the thunks' mangled names do.

/// The identifiers in a mangled name (docs/ABI/Mangling.rst, "Identifiers"), decoded.
func soptMangledIdentifiers(_ name: BridgedStringRef) -> [[UInt8]] {
  let s = Array(UnsafeBufferPointer(start: name.data, count: name.count))
  var out: [[UInt8]] = [], words: [[UInt8]] = [], i = 0
  func isDigit(_ c: UInt8) -> Bool { c >= 0x30 && c <= 0x39 }
  func isUpper(_ c: UInt8) -> Bool { c >= 0x41 && c <= 0x5a }
  func isLower(_ c: UInt8) -> Bool { c >= 0x61 && c <= 0x7a }
  /// The length at `i`, or nil if it says more than there is.
  func number() -> Int? {
    var n = 0
    while i < s.count, isDigit(s[i]) {
      n = n * 10 + Int(s[i] - 0x30)
      i += 1
      if n > s.count { return nil }
    }
    return n
  }
  /// Words of two bytes and more, which later identifiers may refer to: at most 26.
  func addWords(_ part: ArraySlice<UInt8>) {
    var start: Int? = nil
    for k in part.startIndex ... part.endIndex {
      let c = k < part.endIndex ? part[k] : 0, before = k > part.startIndex ? part[k - 1] : 0
      let ends = c == 0x5f || c == 0 || !isUpper(before) && isUpper(c)
      if let from = start, ends {
        if k - from >= 2 && words.count < 26 { words.append(Array(part[from ..< k])) }
        start = nil
      }
      if start == nil && c != 0 && c != 0x5f && !isDigit(c) { start = k }
    }
  }
  while i < s.count {
    guard isDigit(s[i]) else { i += 1; continue }
    var id: [UInt8] = []
    if s[i] != 0x30 {
      guard let n = number(), n <= s.count - i else { return out }
      addWords(s[i ..< i + n])
      id = Array(s[i ..< i + n])
      i += n
    } else {
      i += 1
      if i < s.count, s[i] == 0x30 { return out }     // Punycode: no label of ours
      // Words, the last of them in upper case, and then more letters unless it is `0`.
      var isLast = false
      while !isLast, i < s.count, isLower(s[i]) || isUpper(s[i]) {
        while !isLast, i < s.count, isLower(s[i]) || isUpper(s[i]) {
          isLast = isUpper(s[i])
          let w = Int(s[i] - (isLast ? 0x41 : 0x61))
          guard w < words.count else { return out }
          id += words[w]
          i += 1
        }
        guard i < s.count, isDigit(s[i]) else { break }
        if s[i] == 0x30 { i += 1; break }
        guard let n = number(), n <= s.count - i else { return out }
        addWords(s[i ..< i + n])
        id += s[i ..< i + n]
        i += n
      }
    }
    out.append(id)
  }
  return out
}

/// The one of `all`, witnesses of requirements with one name and type, that has the labels of
/// `fullName`. Nil if that isn't certain.
func soptWitnessWithLabels(_ all: [BridgedFunction], _ fullName: BridgedStringRef) -> BridgedFunction? {
  if fullName.isEmpty { return nil }
  let name = Array(UnsafeBufferPointer(start: fullName.data, count: fullName.count))
  guard let open = name.firstIndex(of: 0x28) else { return nil }
  let labels = name[(open + 1)...].split(separator: 0x3a).filter { $0.count > 1 || $0.first != 0x5f && $0.first != 0x29 }
  var best: BridgedFunction? = nil, least = Int.max
  for w in all {
    var rest = soptMangledIdentifiers(w.getName())
    var hasAll = true
    for l in labels {
      if let i = rest.lastIndex(where: { $0.elementsEqual(l) }) { rest.remove(at: i) } else { hasAll = false }
    }
    if !hasAll { continue }
    // Their types are the same, so an identifier more is another label.
    if rest.count < least { best = w; least = rest.count } else if rest.count == least { best = nil }
  }
  return best
}
