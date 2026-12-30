// Integers of up to 64 bits, as the optimizer's passes look at them. Folding of builtins is in
// sopt_mand_fold.swift.

struct SoptInteger {
  let width: Int
  let bits: UInt64            // zero-extended
  init(_ v: Int, _ width: Int) { self.width = width; bits = UInt64(bitPattern: Int64(v)) & SoptInteger.mask(width) }
  init(bits: UInt64, _ width: Int) { self.width = width; self.bits = bits & SoptInteger.mask(width) }
  static func mask(_ w: Int) -> UInt64 { w >= 64 ? .max : (1 << UInt64(w)) - 1 }
  var signed: Int { Int(truncatingIfNeeded: Int64(bitPattern: bits << UInt64(64 - width)) >> Int64(64 - width)) }
  var maxSigned: UInt64 { SoptInteger.mask(width) >> 1 }
}

/// The width of a builtin integer type that can be folded, or nil.
func soptWidth(_ t: BridgedType) -> Int? {
  let n = t.ast.node
  switch n.kind {
  case .builtinInteger: return n.a >= 1 && n.a <= 64 ? n.a : nil
  case .builtinWord: return 64
  default: return nil
  }
}
