// Constant folding for diagnostics: the numbers of sopt_mand_numbers.swift against the host's,
// and what diagnostic-constant-propagation and diagnose-unreachable say when the client's AST
// answers (upstream's files test what they do without one).

private struct StRandom {
    var x: UInt64 = 0x9e37_79b9_7f4a_7c15
    mutating func next() -> UInt64 { x ^= x << 13; x ^= x >> 7; x ^= x << 17; return x }
    /// Often close to where a format's range or precision ends.
    mutating func bits() -> UInt64 {
        let r = next()
        switch next() % 6 {
        case 0: return r
        case 1: return r & 0x800f_ffff_ffff_ffff | (0x380 - 30 + next() % 40) << 52
        case 2: return r & 0x800f_ffff_ffff_ffff | (0x47f - 4 + next() % 8) << 52
        case 3: return r & 0xfff0_0000_7000_0000 & ~(1 << 62) | 0x380 << 52
        case 4: return r & 0x800f_ffff_e000_0000 | (0x3ff + next() % 70) << 52 | 1 << 28
        default: return r & 0xbfff_ffff_ffff_ffff
        }
    }
}

private func stTestNumbers(_ t: Tests) {
    var g = StRandom(), wrong = [0, 0, 0, 0, 0, 0, 0, 0]
    t.section("folding: floating point against the host's")
    for _ in 0..<40_000 {
        let p = g.bits(), d = Double(bitPattern: p), x = SoptFloat(width: 64, UInt128(p))!
        if d.isNaN { continue }
        let (f, status) = x.converted(to: 32), native = Float(d)
        if f.bits != UInt128(native.bitPattern) || status.inexact != (Double(native) != d) { wrong[0] += 1 }
        if status.overflow != (native.isInfinite && !d.isInfinite) || status.underflow != (abs(native) < .leastNormalMagnitude && Double(native) != d) { wrong[1] += 1 }
        if x.rounded.bits != UInt128(d.rounded(.toNearestOrEven).bitPattern) { wrong[2] += 1 }
        let whole = x.integer(width: 32, signed: true)
        if whole.map({ Int($0.signed) }) != (abs(d) < 1e15 ? Int32(exactly: d.rounded(.towardZero)).map { Int($0) } : nil) { wrong[3] += 1 }
        // Through 80 bits and back nothing is lost.
        let long = x.converted(to: 80)
        if long.1.inexact || long.0.converted(to: 64).0.bits != x.bits { wrong[4] += 1 }
        let q = g.bits(), e = Double(bitPattern: q), y = SoptFloat(width: 64, UInt128(q))!
        if !e.isNaN && (SoptFloat.isLess(x, y) != (d < e) || SoptFloat.isEqual(x, y) != (d == e)) { wrong[5] += 1 }
        let n = Int64(bitPattern: g.next() >> (g.next() % 64)), i = SoptLiteral(words: [UInt(bitPattern: Int(n))])
        if SoptFloat.converting(i, width: 32).0.bits != UInt128(Float(n).bitPattern) { wrong[6] += 1 }
        if SoptFloat.converting(i, width: 64).0.bits != UInt128(Double(n).bitPattern) { wrong[7] += 1 }
    }
    t.equal(wrong.map { String($0) }.joined(separator: " "), "0 0 0 0 0 0 0 0", "conversions, rounding, comparisons")
    func text(_ d: Double) -> String { SoptFloat(width: 64, UInt128(d.bitPattern))!.text() }
    t.equal([text(-129), text(-0.0), text(3e9), text(9223372036854775808), text(0.1), text(0.0001), text(1.5e-7), text(123456.75), text(1e300),
             text(5e-324)].joined(separator: " "),
            "-129 -0 3.0E+9 9.2233720368547758E+18 0.10000000000000001 1.0E-4 1.4999999999999999E-7 123456.75 1.0000000000000001E+300 4.9406564584124654E-324", "text")

    t.section("folding: integers of more than 64 bits")
    var bad = 0
    for _ in 0..<20_000 {
        let a = (UInt128(g.next()) << 64) >> UInt128(g.next() % 128) | UInt128(g.next() >> (g.next() % 64)), b = UInt128(g.next()) << UInt128(g.next() % 128) | UInt128(g.next() & 1)
        let x = SoptWide(a, 128), y = SoptWide(b, 128)
        let (m, o) = x.multiplied(y, signed: false)
        if m.bits != a &* b { bad += 1 }
        if b != 0 {
            let (q, r, _) = x.divided(by: y, signed: false)
            // q * y + r == x, and nothing got lost.
            if r.bits >= b || q.multiplied(y, signed: false).1 || q.bits &* b &+ r.bits != a { bad += 1 }
            if a != 0 && !o && x.multiplied(y, signed: false).0.divided(by: y, signed: false).0.bits != a { bad += 1 }
        }
        let (s, so) = x.adding(y, signed: true), (d, od) = x.subtracting(y, signed: true)
        let n = x.signed.addingReportingOverflow(y.signed), k = x.signed.subtractingReportingOverflow(y.signed)
        if s.signed != n.partialValue || so != n.overflow || d.signed != k.partialValue || od != k.overflow { bad += 1 }
    }
    t.equal(bad, 0, "128 bits")
    let small = SoptWide(0x80, 8), one = SoptWide(0xff, 8)
    t.check(small.divided(by: one, signed: true).2 && small.multiplied(one, signed: true).1 && !small.multiplied(SoptWide(1, 8), signed: true).1, "-128 by -1")
    let large = SoptLiteral(words: [0, 0, 1]), negative = SoptLiteral(words: [0, .max])
    t.equal(large.text, "340282366920938463463374607431768211456", "2^128")
    t.equal(negative.text, "-18446744073709551616", "-2^64")
    t.equal("\(large.width) \(negative.width) \(SoptLiteral(words: [127]).width) \(SoptLiteral(words: [128]).width)", "130 65 8 9", "widths")
    t.check(large.truncated(to: 128, signed: false).1 && !SoptLiteral(words: [.max, .max, 0]).truncated(to: 128, signed: false).1
            && SoptLiteral(words: [.max, .max, 0]).truncated(to: 128, signed: true).1 && !negative.truncated(to: 65, signed: true).1
            && negative.truncated(to: 64, signed: true).1, "what fits")
}

func stTestFolding(_ t: Tests) {
    stTestNumbers(t)
    guard let header = t.readFile("lib/silload/fixtures/Swift.decls") else { return }
    let library = StxTypeTable(StxContext())
    library.add(header); library.addShims(); library.endLibrary()
    /// `line: message`, in order. `nodes`: what is at a line.
    func said(_ sil: String, _ passes: [String], _ nodes: [Int: NsilSourceNode]) -> String {
        var r: [String] = []
        stMandatory(t, library, "import Builtin\nimport Swift\n" + sil, passes, prepare: { l in
            l.module.ast.diagnosticHandler = { r.append("\($0.location.position): \($0.message)") }
            l.module.ast.sourceNode = { nodes[Int(truncatingIfNeeded: $0.getSourceLocation().position)] }
        }) { _ in }
        return r.joined(separator: " | ")
    }

    t.section("folding: messages name the user's types")
    var plus = NsilSourceNode(.call, type: "Int8"), call = NsilSourceNode(.call, type: "UInt8"), literal = NsilSourceNode(.literal, type: "Float")
    plus.argumentTypes = ["Int8", "Int8"]
    call.argumentTypes = ["Int"]
    literal.text = "16777217"
    literal.isImplicitConversion = true
    let arithmetic = """
    sil [ossa] @f : $@convention(thin) () -> () {
    bb0:
      %0 = integer_literal $Builtin.Int8, 100
      %1 = integer_literal $Builtin.Int1, -1
      %2 = builtin "sadd_with_overflow_Int8"(%0, %0, %1) : $(Builtin.Int8, Builtin.Int1)
      %3 = integer_literal $Builtin.Int64, 300
      %4 = builtin "s_to_u_checked_trunc_Int64_Int8"(%3) : $(Builtin.Int8, Builtin.Int1)
      %5 = integer_literal $Builtin.IntLiteral, 16777217
      %6 = builtin "itofp_with_overflow_IntLiteral_FPIEEE32"(%5) : $Builtin.FPIEEE32
      %7 = integer_literal $Builtin.IntLiteral, -1
      %8 = builtin "s_to_u_checked_trunc_IntLiteral_Int8"(%7) : $(Builtin.Int8, Builtin.Int1)
      fix_lifetime %2
      fix_lifetime %4
      fix_lifetime %6
      fix_lifetime %8
      %13 = tuple ()
      return %13
    }
    """
    let constants = ["diagnostic-constant-propagation"]
    t.equal(said(arithmetic, constants, [7: plus, 9: call, 11: literal, 13: NsilSourceNode(.literal, type: "UInt8")]),
            "13: negative integer '-1' overflows when stored into unsigned type 'UInt8' | 11: '16777217' is not exactly representable as 'Float'; it becomes '16777216' | "
            + "9: integer overflows when converted from 'Int' to 'UInt8' | 7: arithmetic operation '100 + 100' (on type 'Int8') results in an overflow", "with an AST")
    t.equal(said(arithmetic, constants, [:]),
            "13: integer literal '-1' overflows when stored into unsigned 'Builtin.Int8' | 9: integer overflows when converted from signed 'Builtin.Int64' to unsigned 'Builtin.Int8' | "
            + "7: arithmetic operation '100 + 100' (on signed 8-bit integer type) results in an overflow", "without")

    // swiftc says so as well, although the branch never runs: with -Onone if the callee is
    // transparent, with -Osize for any that is inlined.
    t.section("a shift by too much where it never runs")
    func shifting(_ attribute: String, by n: Int) -> String {
        """
        sil \(attribute)[ossa] @shift : $@convention(thin) (Builtin.Int64, Builtin.Int64) -> Builtin.Int64 {
        bb0(%0 : $Builtin.Int64, %1 : $Builtin.Int64):
          %2 = integer_literal $Builtin.Int64, 64
          %3 = builtin "cmp_slt_Int64"(%1, %2) : $Builtin.Int1
          cond_br %3, bb1, bb2
        bb1:
          %5 = builtin "shl_Int64"(%0, %1) : $Builtin.Int64
          br bb3(%5)
        bb2:
          %7 = integer_literal $Builtin.Int64, 0
          br bb3(%7)
        bb3(%9 : $Builtin.Int64):
          return %9
        }
        sil [ossa] @f : $@convention(thin) () -> Builtin.Int64 {
        bb0:
          %0 = integer_literal $Builtin.Int64, 5
          %1 = integer_literal $Builtin.Int64, \(n)
          %2 = function_ref @shift : $@convention(thin) (Builtin.Int64, Builtin.Int64) -> Builtin.Int64
          %3 = apply %2(%0, %1) : $@convention(thin) (Builtin.Int64, Builtin.Int64) -> Builtin.Int64
          return %3
        }
        """
    }
    let tooFar = "20: shift amount is greater than or equal to type size in bits"
    for (attribute, passes, name) in [("[transparent] ", ["mandatory-inlining", "diagnostic-constant-propagation"], "-Onone, transparent"),
                                      ("", ["mandatory-inlining", "diagnostic-constant-propagation"], "-Onone"), ("", ["inline", "performance-constant-propagation"], "-Osize")] {
        t.equal(said(shifting(attribute, by: 70), passes, [:]), name == "-Onone" ? "" : tooFar, name)
        t.equal(said(shifting(attribute, by: 63), passes, [:]), "", name + ", not too far")
    }

    t.section("diagnose-unreachable: conditions and casts")
    let branch = """
    sil @g : $@convention(thin) () -> ()
    sil [ossa] @f : $@convention(thin) () -> () {
    bb0:
      %0 = integer_literal $Builtin.Int1, 0
      cond_br %0, bb1, bb2
    bb1:
      %2 = function_ref @g : $@convention(thin) () -> ()
      %3 = apply %2() : $@convention(thin) () -> ()
      br bb2
    bb2:
      %5 = tuple ()
      return %5
    }
    """
    t.equal(said(branch, ["diagnose-unreachable"], [:]), "9: will never be executed | 7: condition always evaluates to false", "a condition")
    t.equal(said(branch, ["diagnose-unreachable"], [7: NsilSourceNode(.statementCondition)]), "", "#available")

    t.section("dataflow-diagnostics: a missing return")
    let end = """
    sil [ossa] @f : $@convention(thin) () -> Builtin.Int1 {
    bb0:
      cond_br undef, bb1, bb2
    bb1:
      return undef : $Builtin.Int1
    bb2:
      unreachable
    }
    """
    var node = NsilSourceNode(.functionEnd, type: "Int")
    t.equal(said(end, ["dataflow-diagnostics"], [9: node]), "9: missing return in closure expected to return 'Int'", "a closure")
    node.text = "global function"
    t.equal(said(end, ["dataflow-diagnostics"], [9: node]), "9: missing return in global function expected to return 'Int'", "a function")
    t.equal(said(end, ["dataflow-diagnostics"], [:]), "", "any other unreachable")
}
