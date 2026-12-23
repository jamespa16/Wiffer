// Constant folding of builtins, with the errors and warnings about what comes out
// (lib/SILOptimizer/Utils/ConstantFolding.cpp).
//
// Not folded: integers of more than 128 bits (literals may have any size), floating point
// numbers of 128 bits, and arithmetic on those of 80.

extension BridgedPassContext {
  public func constantFoldBuiltin(_ builtin: BridgedInstruction) -> OptionalBridgedValue {
    var f = SoptFolder(FunctionPassContext(_bridged: context.bridged), diagnoses: false)
    return OptionalBridgedValue(obj: f.fold(builtin.getAs(BuiltinInst.self))?.bridged.obj)
  }
}

extension Type {
  /// The number of bits of an integer that can be folded.
  fileprivate var soptIntegerWidth: Int? {
    let n = bridged.ast.node
    switch n.kind {
    case .builtinInteger: return n.a >= 1 && n.a <= 128 ? n.a : nil
    case .builtinWord: return 64
    default: return nil
    }
  }
  fileprivate var soptIsIntegerLiteral: Bool { bridged.ast.node.kind == .builtinIntegerLiteral }
  fileprivate var soptFloatWidth: Int? {
    let n = bridged.ast.node
    return n.kind == .builtinFloat && n.a <= 80 ? n.a : nil
  }
  fileprivate var soptQuoted: String { "'\(rawType)'" }
}

extension IntegerLiteralInst {
  var soptLiteral: SoptLiteral {
    if let v = value { return SoptLiteral(words: [UInt(bitPattern: v)]) }
    return SoptLiteral(words: bridged.node.detail!.words)
  }
  /// If the type has a width.
  var soptBits: SoptWide? { type.soptIntegerWidth.map { soptLiteral.truncated(to: $0, signed: true).0 } }
}

extension FloatLiteralInst {
  var soptValue: SoptFloat? {
    guard let w = type.soptFloatWidth else { return nil }
    let d = bridged.node.detail?.words ?? []
    if d.count > 1 { return SoptFloat(width: w, UInt128(d[1]) << 64 | UInt128(d[0])) }
    return SoptFloat(width: w, UInt128(UInt(bitPattern: bits ?? 0)))
  }
}

struct SoptFolder {
  let c: FunctionPassContext
  let diagnoses: Bool
  /// The last one resulted in an error or a warning.
  var isReported = false

  init(_ c: FunctionPassContext, diagnoses: Bool) { self.c = c; self.diagnoses = diagnoses }

  private mutating func report(_ id: NsilDiagID, _ arguments: [String] = [], at i: Instruction) {
    i.parentFunction.soptDiagnose(id, arguments, at: i.location)
    isReported = true
  }
  private func source(_ i: Instruction) -> NsilSourceNode? { i.parentFunction.soptSourceNode(i.location) }

  // MARK: Results

  private func make(_ x: SoptWide, _ t: Type, _ i: Instruction) -> Value? {
    guard let w = t.soptIntegerWidth else { return nil }
    let b = Builder(before: i, c).bridged
    if w <= 64 { return b.createIntegerLiteral(t.bridged, Int(truncatingIfNeeded: SoptWide(x.bits, w).signed), true).getAs(IntegerLiteralInst.self) }
    let v = SoptWide(x.bits, w).signed
    return b.createIntegerLiteral(t.bridged, words: [UInt(truncatingIfNeeded: v), UInt(truncatingIfNeeded: v >> 64)]).getAs(IntegerLiteralInst.self)
  }
  private func make(_ x: SoptFloat, _ i: BuiltinInst) -> Value {
    Builder(before: i, c).bridged.createFloatLiteral(i.type.bridged, bits: x.bits).getAs(FloatLiteralInst.self)
  }
  private func flag(_ x: Bool, _ i: BuiltinInst) -> Value? { make(SoptWide(x ? 1 : 0, 1), i.type, i) }
  private func withFlag(_ x: SoptWide, _ overflow: Bool, _ i: BuiltinInst) -> Value? {
    guard i.type.isTuple, i.type.tupleElements.count == 2,
          let v = make(x, i.type.tupleElements[0], i), let f = make(SoptWide(overflow ? 1 : 0, 1), i.type.tupleElements[1], i) else { return nil }
    return Builder(before: i, c).createTuple(type: i.type, elements: [v, f])
  }

  // MARK: Builtins

  mutating func fold(_ b: BuiltinInst) -> Value? {
    isReported = false
    let id = b.id, a = b.arguments
    let l = a.count > 0 ? a[0] as? IntegerLiteralInst : nil, r = a.count > 1 ? a[1] as? IntegerLiteralInst : nil
    let x = l?.soptBits, y = r?.soptBits

    switch id {
    case .None: return foldIntrinsic(b, x, y)
    case .Expect: return l
    case .SAddOver, .UAddOver, .SSubOver, .USubOver, .SMulOver, .UMulOver:
      guard let x, let y, x.width == y.width else { return nil }
      let reports = a.count > 2 && (a[2] as? IntegerLiteralInst)?.value.map { $0 & 1 != 0 } ?? false
      return foldWithOverflow(b, id, x, y, reports: reports)

    case .Add, .Sub, .Mul, .And, .Or, .Xor, .Shl, .LShr, .AShr:
      guard let x, let y else { return nil }
      if id == .Shl || id == .LShr || id == .AShr, y.bits >= UInt128(x.width) {
        // Not only if `diagnoses`: upstream says so in the performance passes, too, and even if
        // the shift is in a branch that never runs. It takes Builtin.shl itself to see that:
        // the standard library's operators are made so that they never shift too far.
        report(.shifting_all_significant_bits, at: r!)
        return nil
      }
      let v: UInt128
      switch id {
      case .Add: v = x.bits &+ y.bits
      case .Sub: v = x.bits &- y.bits
      case .Mul: v = x.multiplied(y, signed: false).0.bits
      case .And: v = x.bits & y.bits
      case .Or: v = x.bits | y.bits
      case .Xor: v = x.bits ^ y.bits
      case .Shl: v = x.bits << y.bits
      case .LShr: v = x.bits >> y.bits
      default: v = UInt128(truncatingIfNeeded: x.signed >> Int128(y.bits))
      }
      return make(SoptWide(v, x.width), b.type, b)

    case .SDiv, .SRem, .UDiv, .URem:
      guard let y else { return nil }
      if y.bits == 0 {
        if diagnoses { report(.division_by_zero, at: b) }
        return nil
      }
      guard let x else { return nil }
      let isRemainder = id == .SRem || id == .URem
      let (quotient, remainder, overflow) = x.divided(by: y, signed: id == .SDiv || id == .SRem)
      if overflow {
        if diagnoses { report(.division_overflow, [x.text(signed: true), isRemainder ? "%" : "/", y.text(signed: true)], at: b) }
        return nil
      }
      return make(isRemainder ? remainder : quotient, b.type, b)

    case .ICMP_EQ, .ICMP_NE, .ICMP_SLT, .ICMP_SGT, .ICMP_SLE, .ICMP_SGE, .ICMP_ULT, .ICMP_UGT, .ICMP_ULE, .ICMP_UGE:
      return foldComparison(id, a[0], a[1], x, y).flatMap { flag($0, b) }

    case .FCMP_OEQ, .FCMP_OGT, .FCMP_OGE, .FCMP_OLT, .FCMP_OLE, .FCMP_ONE, .FCMP_ORD,
         .FCMP_UEQ, .FCMP_UGT, .FCMP_UGE, .FCMP_ULT, .FCMP_ULE, .FCMP_UNE, .FCMP_UNO:
      return foldComparison(id, (a[0] as? FloatLiteralInst)?.soptValue, (a[1] as? FloatLiteralInst)?.soptValue).flatMap { flag($0, b) }

    case .FAdd, .FAddRelaxed, .FSub, .FSubRelaxed, .FMul, .FMulRelaxed, .FDiv:
      guard let x = (a[0] as? FloatLiteralInst)?.soptValue, let y = (a[1] as? FloatLiteralInst)?.soptValue else { return nil }
      let op: SoptFloat.Operation
      switch id {
      case .FAdd, .FAddRelaxed: op = .add
      case .FSub, .FSubRelaxed: op = .subtract
      case .FDiv: op = .divide
      default: op = .multiply
      }
      return SoptFloat.compute(op, x, y).map { make($0, b) }

    case .Trunc, .TruncOrBitCast, .ZExt, .ZExtOrBitCast: return x.flatMap { make($0, b.type, b) }
    case .SExt, .SExtOrBitCast: return x.flatMap { make(SoptWide(UInt128(truncatingIfNeeded: $0.signed), 128), b.type, b) }
    case .SToSCheckedTrunc, .UToUCheckedTrunc, .SToUCheckedTrunc, .UToSCheckedTrunc: return l.flatMap { foldCheckedTruncation(b, id, $0) }

    case .SIToFP:
      guard let x, let w = b.type.soptFloatWidth else { return nil }
      return make(SoptFloat.rounding(x.magnitude, 0, isNegative: x.isNegative, width: w).0, b)
    case .BitCast:
      if let x { return b.type.soptFloatWidth.flatMap { SoptFloat(width: $0, x.bits) }.map { make($0, b) } }
      return (a[0] as? FloatLiteralInst)?.soptValue.flatMap { make(SoptWide($0.bits, $0.width), b.type, b) }
    case .IntToFPWithOverflow: return l.flatMap { foldLiteralToFloat(b, $0) }
    case .FPTrunc: return (a[0] as? FloatLiteralInst).flatMap { foldTruncation(b, $0) }
    case .FPToSI, .FPToUI: return (a[0] as? FloatLiteralInst).flatMap { foldFloatToInteger(b, $0, signed: id == .FPToSI) }

    case .IntToPtr, .PtrToInt:
      guard let p = a[0] as? BuiltinInst, p.id == (id == .IntToPtr ? .PtrToInt : .IntToPtr), p.arguments[0].type == b.type else { return nil }
      return p.arguments[0]

    case .AssumeNonNegative:
      guard let x else { return nil }
      if x.isNegative && diagnoses { report(.wrong_non_negative_assumption, [x.text(signed: true)], at: b) }
      return l
    default: return nil
    }
  }

  /// Builtins with the name of an LLVM intrinsic.
  private mutating func foldIntrinsic(_ b: BuiltinInst, _ x: SoptWide?, _ y: SoptWide?) -> Value? {
    let name = b.bridged.node.payloadText
    func isNamed(_ s: StaticString) -> Bool {
      if name.count < s.utf8CodeUnitCount { return false }
      for i in 0 ..< s.utf8CodeUnitCount where name.data![i] != s.utf8Start[i] { return false }
      return true
    }
    if !isNamed("int_") { return nil }
    if isNamed("int_expect") { return x == nil ? nil : b.arguments[0] }
    if isNamed("int_ctlz"), let x { return make(SoptWide(UInt128(x.bits.leadingZeroBitCount - (128 - x.width)), x.width), b.type, b) }
    if isNamed("int_cttz"), let x { return make(SoptWide(UInt128(min(x.bits.trailingZeroBitCount, x.width)), x.width), b.type, b) }
    if isNamed("int_rint"), let v = (b.arguments[0] as? FloatLiteralInst)?.soptValue { return make(v.rounded, b) }
    guard let x, let y, x.width == y.width else { return nil }
    if isNamed("int_sadd_with_overflow") { return foldWithOverflow(b, .SAddOver, x, y, reports: false) }
    if isNamed("int_uadd_with_overflow") { return foldWithOverflow(b, .UAddOver, x, y, reports: false) }
    if isNamed("int_ssub_with_overflow") { return foldWithOverflow(b, .SSubOver, x, y, reports: false) }
    if isNamed("int_usub_with_overflow") { return foldWithOverflow(b, .USubOver, x, y, reports: false) }
    if isNamed("int_smul_with_overflow") { return foldWithOverflow(b, .SMulOver, x, y, reports: false) }
    if isNamed("int_umul_with_overflow") { return foldWithOverflow(b, .UMulOver, x, y, reports: false) }
    return nil
  }

  private mutating func foldWithOverflow(_ b: BuiltinInst, _ id: BuiltinInst.ID, _ x: SoptWide, _ y: SoptWide, reports: Bool) -> Value? {
    let signed = id == .SAddOver || id == .SSubOver || id == .SMulOver, op: String
    let (r, overflow): (SoptWide, Bool)
    switch id {
    case .SAddOver, .UAddOver: op = "+"; (r, overflow) = x.adding(y, signed: signed)
    case .SSubOver, .USubOver: op = "-"; (r, overflow) = x.subtracting(y, signed: signed)
    default: op = "*"; (r, overflow) = x.multiplied(y, signed: signed)
    }
    if diagnoses && overflow && reports {
      // What a specialization computes may not happen in the function that was written.
      if b.parentFunction.isSpecialization { return nil }
      // `+`, `+=` and the like have two arguments of the type that the user works with.
      let types = source(b)?.argumentTypes ?? []
      if types.count == 2 && types[0] == types[1] {
        report(.arithmetic_operation_overflow, [x.text(signed: signed), op, y.text(signed: signed), "'" + types[1] + "'"], at: b)
      } else {
        report(.arithmetic_operation_overflow_generic_type, [x.text(signed: signed), op, y.text(signed: signed), String(signed), String(x.width)], at: b)
      }
    }
    return withFlag(r, overflow, b)
  }

  /// One constant may be enough.
  private func foldComparison(_ id: BuiltinInst.ID, _ a: Value, _ b: Value, _ x: SoptWide?, _ y: SoptWide?) -> Bool? {
    if let x, let y {
      switch id {
      case .ICMP_EQ: return x.bits == y.bits
      case .ICMP_NE: return x.bits != y.bits
      case .ICMP_SLT: return x.signed < y.signed
      case .ICMP_SGT: return x.signed > y.signed
      case .ICMP_SLE: return x.signed <= y.signed
      case .ICMP_SGE: return x.signed >= y.signed
      case .ICMP_ULT: return x.bits < y.bits
      case .ICMP_UGT: return x.bits > y.bits
      case .ICMP_ULE: return x.bits <= y.bits
      default: return x.bits >= y.bits
      }
    }
    // Written with the constant on the right.
    var id = id
    if x != nil {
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
    guard let k = x ?? y else { return nil }
    return decide(id, k, (x != nil ? b : a) as? BuiltinInst)
  }

  private func decide(_ id: BuiltinInst.ID, _ k: SoptWide, _ other: BuiltinInst?) -> Bool? {
    if k.bits == 0 {
      switch id {
      case .ICMP_ULT: return false
      case .ICMP_UGE: return true
      case .ICMP_SLT where other?.id == .AssumeNonNegative: return false
      case .ICMP_SGE where other?.id == .AssumeNonNegative: return true
      default: return nil
      }
    }
    if !k.isLargestSigned { return nil }
    switch id {
    case .ICMP_SGT: return false
    case .ICMP_SLE: return true
    // Something shifted right by at least one bit.
    case .ICMP_UGT, .ICMP_ULE:
      guard let other, other.id == .LShr, let n = (other.arguments[1] as? IntegerLiteralInst)?.soptBits, n.signed > 0 else { return nil }
      return id == .ICMP_ULE
    default: return nil
    }
  }

  private func foldComparison(_ id: BuiltinInst.ID, _ x: SoptFloat?, _ y: SoptFloat?) -> Bool? {
    if x?.isNaN ?? false || y?.isNaN ?? false {
      switch id {
      case .FCMP_OEQ, .FCMP_OGT, .FCMP_OGE, .FCMP_OLT, .FCMP_OLE, .FCMP_ONE: return false
      case .FCMP_UEQ, .FCMP_UGT, .FCMP_UGE, .FCMP_ULT, .FCMP_ULE, .FCMP_UNE: return true
      default: return x == nil || y == nil ? nil : id == .FCMP_UNO
      }
    }
    guard let x, let y else { return nil }
    switch id {
    case .FCMP_OEQ, .FCMP_UEQ: return SoptFloat.isEqual(x, y)
    case .FCMP_OGT, .FCMP_UGT: return SoptFloat.isLess(y, x)
    case .FCMP_OGE, .FCMP_UGE: return !SoptFloat.isLess(x, y)
    case .FCMP_OLT, .FCMP_ULT: return SoptFloat.isLess(x, y)
    case .FCMP_OLE, .FCMP_ULE: return !SoptFloat.isLess(y, x)
    case .FCMP_ONE, .FCMP_UNE: return !SoptFloat.isEqual(x, y)
    default: return id == .FCMP_ORD
    }
  }

  // MARK: Conversions

  private mutating func foldCheckedTruncation(_ b: BuiltinInst, _ id: BuiltinInst.ID, _ l: IntegerLiteralInst) -> Value? {
    guard b.type.isTuple, let to = b.type.tupleElements[0].soptIntegerWidth else { return nil }
    let toSigned = id == .SToSCheckedTrunc || id == .UToSCheckedTrunc, fromSigned = id == .SToSCheckedTrunc || id == .SToUCheckedTrunc
    let r: SoptWide, overflow: Bool, value = l.soptLiteral
    if l.type.soptIsIntegerLiteral { (r, overflow) = value.truncated(to: to, signed: toSigned) } else {
      guard let x = l.soptBits else { return nil }
      (r, overflow) = SoptWide.number(fromSigned && x.isNegative, fromSigned ? x.magnitude : x.bits, to, signed: toSigned)
    }
    if !overflow { return withFlag(r, false, b) }
    if !diagnoses { return nil }

    let node = source(b), type = b.type.tupleElements[0].soptQuoted, isLiteral = l.type.soptIsIntegerLiteral
    var from: String? = nil, user: String? = nil
    if let node {
      if node.kind == .call {
        if node.argumentTypes.count == 1 { from = "'" + node.argumentTypes[0] + "'"; user = "'" + node.type + "'" }
      } else if !node.type.isEmpty { user = "'" + node.type + "'" }
    }
    if !b.location.bridged.getSourceLocation().isValid() {
      if isLiteral { report(.integer_literal_overflow_warn, [user ?? type], at: b) }
      else { report(.integer_conversion_overflow_warn, [from ?? l.type.soptQuoted, user ?? type], at: b) }
    } else if isLiteral {
      if let user {
        report(!toSigned && value.isNegative ? .negative_integer_literal_overflow_unsigned : .integer_literal_overflow, [user, value.text], at: b)
      } else { report(.integer_literal_overflow_builtin_types, [String(toSigned), type, value.text], at: b) }
    } else if let from, let user { report(.integer_conversion_overflow, [from, user], at: b) }
    else { report(.integer_conversion_overflow_builtin_types, [String(fromSigned), l.type.soptQuoted, String(toSigned), type], at: b) }
    return nil
  }

  /// As it is in the source, if that is known.
  private func text(_ l: FloatLiteralInst) -> String? {
    guard let n = source(l), n.kind == .literal else { return nil }
    return n.text
  }

  private mutating func foldFloatToInteger(_ b: BuiltinInst, _ l: FloatLiteralInst, signed: Bool) -> Value? {
    guard let x = l.soptValue, let w = b.type.soptIntegerWidth else { return nil }
    let isWrong = !signed && x.isNegative && !x.isZero
    if !isWrong, let r = x.integer(width: w, signed: signed) { return make(r, b.type, b) }
    if diagnoses {
      let call = source(b).flatMap { $0.kind == .call ? $0 : nil }, type = call.map { "'" + $0.type + "'" } ?? b.type.soptQuoted
      if isWrong { report(.negative_fp_literal_overflow_unsigned, [text(l) ?? x.text(), type, String(call == nil)], at: b) }
      else { report(.float_to_int_overflow, [text(l) ?? x.text(), type, String(call?.isImplicit ?? false)], at: b) }
    }
    return nil
  }

  private func isExplicit(_ n: NsilSourceNode?) -> Bool { !(n?.isImplicitConversion ?? false) }
  private func userType(_ n: NsilSourceNode?, _ b: BuiltinInst, _ t: Type) -> String {
    if let n, n.kind == .call || n.kind == .literal { return "'" + n.type + "'" }
    return t.soptQuoted
  }

  private mutating func foldLiteralToFloat(_ b: BuiltinInst, _ l: IntegerLiteralInst) -> Value? {
    let t = b.type.isTuple ? b.type.tupleElements[0] : b.type
    guard let w = t.soptFloatWidth else { return nil }
    let value = l.soptLiteral, (r, status) = SoptFloat.converting(value, width: w)
    if diagnoses && (status.overflow || status.inexact) {
      let node = source(b)
      if status.overflow { report(.integer_literal_overflow, [userType(node, b, t), value.text], at: b) }
      else if !isExplicit(node) { report(.warning_int_to_fp_inexact, [userType(node, b, t), value.text, r.text(digits: value.width, padding: value.width)], at: b) }
    }
    return status.overflow ? nil : make(r, b)
  }

  private mutating func foldTruncation(_ b: BuiltinInst, _ l: FloatLiteralInst) -> Value? {
    guard let x = l.soptValue, let w = b.type.soptFloatWidth else { return nil }
    let (r, status) = x.converted(to: w)
    if diagnoses {
      let node = source(b)
      if !isExplicit(node) {
        let text = text(l) ?? ""
        let isHex = (status.inexact || status.overflow || status.underflow) && text.utf8.starts(with: "0x".utf8)
        if status.overflow || isHex || losesToTininess(x, r) {
          report(status.overflow ? .warning_float_trunc_overflow : isHex ? .warning_float_trunc_hex_inexact : .warning_float_trunc_underflow,
                 [text, userType(node, b, b.type), String(r.isNegative)], at: b)
        }
      }
    }
    return status.underflow || r.isDenormal ? nil : make(r, b)
  }

  /// isLossyUnderflow: more is lost than the shorter significand explains. `r`: the format.
  private func losesToTininess(_ x: SoptFloat, _ r: SoptFloat) -> Bool {
    if x.isNaN || x.isZero || x.isInfinite || x.width <= r.width { return false }
    if x.isDenormal { return true }
    let e = x.logarithm
    if e >= r.minExponent { return false }
    if e < r.minExponent - (r.precision - 1) { return true }
    let drop = x.precision - r.precision, lost = r.minExponent - e + 1
    return (x.fraction >> UInt64(drop)) & (lost > 63 ? .max : (1 << UInt64(lost)) - 1) != 0
  }
}
