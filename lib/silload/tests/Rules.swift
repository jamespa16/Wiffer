// NativeSIL's rules about instructions against upstream's answers for the same functions
// (fixtures/rules.txt, from tools/swallow/gen_silrules.py).

struct RuleBook {
    /// `file function` to the codes of its instructions.
    var functions: [String: [UInt16]] = [:]
    var rules: [String] = []
    var instructions = 0, checked = 0, bodies = 0
    var different: [String: (count: Int, example: String)] = [:]
    /// Functions with another number of instructions here.
    var otherLength: [String] = []

    init?(_ text: [UInt8]) {
        var ids: [String: UInt16] = [:], file = ""
        for line in text.split(separator: 10) where line.first != 0x23 {
            let first = line.prefix(2)
            if first.elementsEqual([0x3d, 0x20]) {
                let parts = line.split(separator: 0x20).map { String(decoding: $0, as: UTF8.self) }
                if parts.count != 3 { return nil }
                ids[parts[1]] = UInt16(rules.count); rules.append(parts[2]); continue
            }
            if first.elementsEqual([0x40, 0x20]) { file = String(decoding: line.dropFirst(2), as: UTF8.self); continue }
            guard let space = line.lastIndex(of: 0x20) else { return nil }      // a selector has some, too
            let name = String(decoding: line[..<space], as: UTF8.self), text = String(decoding: line[(space + 1)...], as: UTF8.self)
            // A code is a character, or `~` and one, or `~~` and two.
            var codes: [UInt16] = [], code = ""
            var need = 0
            for c in text.unicodeScalars {
                code.unicodeScalars.append(c)
                if c == "~" { need += 1; continue }
                if need > 1 { need = 1; continue }
                guard let id = ids[code] else { return nil }
                codes.append(id); code = ""; need = 0
            }
            functions[file + " " + name] = codes
            instructions += codes.count
        }
    }
}

nonisolated(unsafe) var ruleBook: RuleBook? = nil

private func letter(_ o: BridgedValue.Ownership?) -> Unicode.Scalar {
    switch o { case nil: return "a"; case .None?: return "n"; case .Owned?: return "o"; case .Guaranteed?: return "g"; case .Unowned?: return "u" }
}

/// In the form of the generator: `memory release operands : results`.
func ruleText(_ instruction: Instruction) -> String {
    let i = instruction.bridged
    var s = String.UnicodeScalarView()
    switch i.getMemBehavior() {
    case .None: s.append("n"); case .MayRead: s.append("r"); case .MayWrite: s.append("w")
    case .MayReadWrite: s.append("b"); case .MayHaveSideEffects: s.append("s")
    }
    // Upstream prints its table, which mayRelease() refines.
    s.append(i.kind.mayRelease ? "r" : "-")
    for o in instruction.operands {
        let c = nsilConstraint(nsilOperandOwnership(o.bridged)), l = letter(c.kind)
        s.append(c.endsLifetime ? Unicode.Scalar(l.value - 32)! : l)
    }
    s.append(":")
    // `thunk` has one, which the vendored class doesn't know.
    if i.kind == .thunkInst { s.append(letter(BridgedValue(obj: i.obj).getOwnership())) }
    for r in instruction.results { s.append(letter(r.bridged.getOwnership())) }
    return String(s)
}

func checkRules(_ f: Function, _ file: String, _ name: String) {
    guard let want = ruleBook?.functions[file + " " + name] else { return }
    ruleBook!.bodies += 1
    var n = 0
    for b in f.blocks { for i in b.instructions {
        defer { n += 1 }
        if n >= want.count { continue }
        let have = ruleText(i), rule = ruleBook!.rules[Int(want[n])]
        ruleBook!.checked += 1
        if have != rule {
            ruleBook!.different["\(i.bridged.kind.name): \(have), upstream \(rule)", default: (0, "\(file) @\(name) #\(n)")].count += 1
        }
    } }
    if n != want.count { ruleBook!.otherLength.append("\(file) \(name): \(n), upstream \(want.count)") }
}

/// What is known to be different, and why.
let differentRules: [(rule: String, place: String)] = [
    // The test writes `struct S { @Box var x: Int? }` and leaves out the stored `_x: Box<Int?>`
    // that the compiler makes and that a real module's text has. S is trivial without it.
    ("apply: sraa:n, upstream sraa:o", "raw_sil_inst_lowering.sil @test_delegating_init"),
    ("return: n-n:, upstream n-O:", "raw_sil_inst_lowering.sil @test_delegating_init"),
]

/// Checks, and forgets what was compared since the last time.
func finishRules(_ t: Tests, _ what: String, bodies: Int, instructions: Int, except: [(rule: String, place: String)] = []) {
    reportRules()
    guard let b = ruleBook else { return }
    var different = b.different
    for (rule, place) in except {
        let d = different.removeValue(forKey: rule)
        t.check(d != nil && d!.count == 1 && d!.example.hasPrefix(place), "a known difference is still there", rule)
    }
    t.equal(different.count, 0, "\(what): instructions with other rules than upstream's")
    t.equal(b.otherLength.count, 0, "\(what): functions with other instructions than upstream's")
    t.equal(b.bodies, bodies, "\(what): functions compared")
    t.equal(b.checked, instructions, "\(what): instructions compared")
    ruleBook!.different = [:]; ruleBook!.otherLength = []; ruleBook!.checked = 0; ruleBook!.bodies = 0
}

func reportRules() {
    guard let b = ruleBook else { return }
    print("  rules: \(b.checked) instructions in \(b.bodies) functions compared with upstream's answers")
    printCauses("different rules", b.different, limit: getenv("SILLOAD_VERBOSE") != nil ? 1000 : 40)
    for o in b.otherLength { print("    other length: \(o)") }
}
