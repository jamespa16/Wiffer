// Constant folding of builtins (lib/SILOptimizer/Utils/ConstantFolding.cpp,
// constantFoldBuiltin without diagnostics) for integers of up to 64 bits and for
// Float32 and Float64 literals.

private struct SoptInteger {
  let width: Int
  let bits: UInt64            // zero-extended
  init(_ v: Int, _ width: Int) { self.width = width; bits = UInt64(bitPattern: Int64(v)) & SoptInteger.mask(width) }
  init(bits: UInt64, _ width: Int) { self.width = width; self.bits = bits & SoptInteger.mask(width) }
  static func mask(_ w: Int) -> UInt64 { w >= 64 ? .max : (1 << UInt64(w)) - 1 }
  var signed: Int { Int(truncatingIfNeeded: Int64(bitPattern: bits << UInt64(64 - width)) >> Int64(64 - width)) }
  var maxSigned: UInt64 { SoptInteger.mask(width) >> 1 }
}

/// The width of a builtin integer type that can be folded, or nil.
private func soptWidth(_ t: BridgedType) -> Int? {
  let n = t.ast.node
  switch n.kind {
  case .builtinInteger: return n.a >= 1 && n.a <= 64 ? n.a : nil
  case .builtinWord: return 64
  default: return nil
  }
}

private func soptInteger(_ v: Value) -> SoptInteger? {
  guard let l = v as? IntegerLiteralInst, let w = soptWidth(l.type.bridged), let x = l.value else { return nil }
  return SoptInteger(x, w)
}

extension BridgedPassContext {
  public func constantFoldBuiltin(_ builtin: BridgedInstruction) -> OptionalBridgedValue {
    OptionalBridgedValue(obj: fold(builtin.getAs(BuiltinInst.self))?.bridged.obj)
  }

  private func fold(_ b: BuiltinInst) -> Value? {
    let id = b.id, builder = Builder(before: b, FunctionPassContext(_bridged: context.bridged))
    func integer(_ bits: UInt64, _ type: Type? = nil) -> Value? {
      let t = type ?? b.type
      guard let w = soptWidth(t.bridged) else { return nil }
      return builder.bridged.createIntegerLiteral(t.bridged, SoptInteger(bits: bits, w).signed, true)
        .getAs(IntegerLiteralInst.self)
    }
    func flag(_ x: Bool) -> Value? { integer(x ? 1 : 0) }
    /// (value, overflow)
    func withFlag(_ bits: UInt64, _ overflow: Bool) -> Value? {
      guard b.type.isTuple, b.type.tupleElements.count == 2,
            let v = integer(bits, b.type.tupleElements[0]), let f = integer(overflow ? 1 : 0, b.type.tupleElements[1])
      else { return nil }
      return builder.createTuple(type: b.type, elements: [v, f])
    }
    let arguments = b.arguments
    let x = arguments.count > 0 ? soptInteger(arguments[0]) : nil
    let y = arguments.count > 1 ? soptInteger(arguments[1]) : nil

    switch id {
    case .Expect:
      return x == nil ? nil : arguments[0]
    case .None where soptHasPrefix(b, "int_expect"):
      return x == nil ? nil : arguments[0]
    case .None where soptHasPrefix(b, "int_ctlz"):
      return x.flatMap { x in integer(UInt64(x.bits.leadingZeroBitCount - (64 - x.width))) }
    case .None where soptHasPrefix(b, "int_cttz"):
      return x.flatMap { x in integer(UInt64(min(x.bits.trailingZeroBitCount, x.width))) }

    case .SAddOver, .UAddOver, .SSubOver, .USubOver, .SMulOver, .UMulOver:
      guard let x, let y, x.width == y.width else { return nil }
      let mask = SoptInteger.mask(x.width)
      switch id {
      case .UAddOver:
        let (r, o) = x.bits.addingReportingOverflow(y.bits)
        return withFlag(r, o || r > mask)
      case .USubOver: return withFlag(x.bits &- y.bits, x.bits < y.bits)
      case .UMulOver:
        let (r, o) = x.bits.multipliedReportingOverflow(by: y.bits)
        return withFlag(r, o || r > mask)
      default:
        let (r, o) = id == .SAddOver ? x.signed.addingReportingOverflow(y.signed)
          : id == .SSubOver ? x.signed.subtractingReportingOverflow(y.signed)
          : x.signed.multipliedReportingOverflow(by: y.signed)
        return withFlag(UInt64(bitPattern: Int64(r)), o || SoptInteger(r, x.width).signed != r)
      }

    case .Add, .Sub, .Mul, .And, .Or, .Xor, .Shl, .LShr, .AShr:
      guard let x, let y else { return nil }
      if id == .Shl || id == .LShr || id == .AShr, y.bits >= UInt64(x.width) { return nil }
      switch id {
      case .Add: return integer(x.bits &+ y.bits)
      case .Sub: return integer(x.bits &- y.bits)
      case .Mul: return integer(x.bits &* y.bits)
      case .And: return integer(x.bits & y.bits)
      case .Or: return integer(x.bits | y.bits)
      case .Xor: return integer(x.bits ^ y.bits)
      case .Shl: return integer(x.bits << y.bits)
      case .LShr: return integer(x.bits >> y.bits)
      default: return integer(UInt64(bitPattern: Int64(x.signed) >> Int64(y.bits)))
      }

    case .SDiv, .SRem, .UDiv, .URem:
      guard let x, let y, y.bits != 0 else { return nil }
      switch id {
      case .UDiv: return integer(x.bits / y.bits)
      case .URem: return integer(x.bits % y.bits)
      default:
        if y.signed == -1 && x.bits == x.maxSigned + 1 { return nil }       // overflow
        let r = id == .SDiv ? x.signed / y.signed : x.signed % y.signed
        return integer(UInt64(bitPattern: Int64(r)))
      }

    case .ICMP_EQ, .ICMP_NE, .ICMP_SLT, .ICMP_SGT, .ICMP_SLE, .ICMP_SGE, .ICMP_ULT, .ICMP_UGT, .ICMP_ULE, .ICMP_UGE:
      if let x, let y {
        switch id {
        case .ICMP_EQ: return flag(x.bits == y.bits)
        case .ICMP_NE: return flag(x.bits != y.bits)
        case .ICMP_SLT: return flag(x.signed < y.signed)
        case .ICMP_SGT: return flag(x.signed > y.signed)
        case .ICMP_SLE: return flag(x.signed <= y.signed)
        case .ICMP_SGE: return flag(x.signed >= y.signed)
        case .ICMP_ULT: return flag(x.bits < y.bits)
        case .ICMP_UGT: return flag(x.bits > y.bits)
        case .ICMP_ULE: return flag(x.bits <= y.bits)
        default: return flag(x.bits >= y.bits)
        }
      }
      return foldComparison(id, arguments[0], arguments[1], x, y).flatMap { flag($0) }

    case .Trunc, .TruncOrBitCast, .ZExt, .ZExtOrBitCast:
      return x.flatMap { x in integer(x.bits) }
    case .SExt, .SExtOrBitCast:
      return x.flatMap { x in integer(UInt64(bitPattern: Int64(x.signed))) }

    case .SToSCheckedTrunc, .UToUCheckedTrunc, .SToUCheckedTrunc, .UToSCheckedTrunc:
      guard b.type.isTuple, let to = soptWidth(b.type.tupleElements[0].bridged), let l = arguments[0] as? IntegerLiteralInst,
            let v = l.value else { return nil }
      let toSigned = id == .SToSCheckedTrunc || id == .UToSCheckedTrunc
      let r: SoptInteger
      if let x {
        let fromSigned = id == .SToSCheckedTrunc || id == .SToUCheckedTrunc
        r = fromSigned ? SoptInteger(x.signed, to) : SoptInteger(bits: x.bits, to)
        // The value has to survive.
        let isNegative = fromSigned && x.signed < 0
        if toSigned ? (r.signed < 0) != isNegative || (isNegative ? r.signed != x.signed : UInt64(r.signed) != x.bits)
          : isNegative || r.bits != x.bits { return nil }
      } else {
        if l.type.bridged.ast.node.kind != .builtinIntegerLiteral { return nil }
        r = SoptInteger(v, to)
        if toSigned ? r.signed != v : v < 0 || r.bits != UInt64(v) { return nil }
      }
      return withFlag(r.bits, false)

    case .AssumeNonNegative:
      guard let x, x.signed >= 0 else { return nil }
      return arguments[0]

    default: return foldFloat(b, id, builder)
    }
  }

  /// Comparisons that one constant decides.
  private func foldComparison(_ id: BuiltinInst.ID, _ a: Value, _ b: Value, _ x: SoptInteger?, _ y: SoptInteger?) -> Bool? {
    func isNonNegative(_ v: Value) -> Bool { (v as? BuiltinInst)?.id == .AssumeNonNegative }
    // Written with the constant on the right.
    var id = id, other = a, k = y
    if k == nil {
      guard x != nil else { return nil }
      k = x
      other = b
      switch id {
      case .ICMP_SLT: id = .ICMP_SGT
      case .ICMP_SGT: id = .ICMP_SLT
      case .ICMP_SLE: id = .ICMP_SGE
      case .ICMP_SGE: id = .ICMP_SLE
      case .ICMP_ULT: id = .ICMP_UGT
      case .ICMP_UGT: id = .ICMP_ULT
      case .ICMP_ULE: id = .ICMP_UGE
      case .ICMP_UGE: id = .ICMP_ULE
      default: return nil
      }
    }
    guard let k else { return nil }
    if k.bits == 0 {
      switch id {
      case .ICMP_ULT: return false
      case .ICMP_UGE: return true
      case .ICMP_SLT where isNonNegative(other): return false
      case .ICMP_SGE where isNonNegative(other): return true
      default: return nil
      }
    }
    if k.bits == k.maxSigned {
      if id == .ICMP_SGT { return false }
      if id == .ICMP_SLE { return true }
      // Something shifted right by at least one bit.
      if let s = other as? BuiltinInst, s.id == .LShr, let n = soptInteger(s.arguments[1]), n.signed > 0 {
        if id == .ICMP_UGT { return false }
        if id == .ICMP_ULE { return true }
      }
    }
    return nil
  }

  private func foldFloat(_ b: BuiltinInst, _ id: BuiltinInst.ID, _ builder: Builder) -> Value? {
    guard b.arguments.count >= 2, let l = b.arguments[0] as? FloatLiteralInst, let r = b.arguments[1] as? FloatLiteralInst,
          l.type == r.type else { return nil }
    let width = l.type.bridged.ast.node.a
    guard l.type.bridged.ast.node.kind == .builtinFloat, width == 32 || width == 64,
          let i = l.bits, let j = r.bits else { return nil }
    let p = UInt64(bitPattern: Int64(i)), q = UInt64(bitPattern: Int64(j))
    // Every Float32 is exactly a Float64, so comparing those is the same.
    let x = width == 64 ? Double(bitPattern: p) : Double(Float(bitPattern: UInt32(truncatingIfNeeded: p)))
    let y = width == 64 ? Double(bitPattern: q) : Double(Float(bitPattern: UInt32(truncatingIfNeeded: q)))
    let ordered = !x.isNaN && !y.isNaN
    let result: Bool
    switch id {
    case .FCMP_OEQ: result = ordered && x == y
    case .FCMP_OGT: result = ordered && x > y
    case .FCMP_OGE: result = ordered && x >= y
    case .FCMP_OLT: result = ordered && x < y
    case .FCMP_OLE: result = ordered && x <= y
    case .FCMP_ONE: result = ordered && x != y
    case .FCMP_ORD: result = ordered
    case .FCMP_UEQ: result = !ordered || x == y
    case .FCMP_UGT: result = !ordered || x > y
    case .FCMP_UGE: result = !ordered || x >= y
    case .FCMP_ULT: result = !ordered || x < y
    case .FCMP_ULE: result = !ordered || x <= y
    case .FCMP_UNE: result = !ordered || x != y
    case .FCMP_UNO: result = !ordered
    default: return nil
    }
    return builder.bridged.createIntegerLiteral(b.type.bridged, result ? 1 : 0, false).getAs(IntegerLiteralInst.self)
  }
}

private func soptHasPrefix(_ b: BuiltinInst, _ prefix: StaticString) -> Bool {
  let name = b.bridged.node.payloadText
  if name.count < prefix.utf8CodeUnitCount { return false }
  for i in 0 ..< prefix.utf8CodeUnitCount where name.data![i] != prefix.utf8Start[i] { return false }
  return true
}
