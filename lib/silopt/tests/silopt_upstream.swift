// Upstream's test/SILOptimizer (vendor/swift-tests): reads the RUN lines of the .sil files,
// runs the passes that they name on what lib/silload makes of the file, checks the result
// with the verifiers, and compares what lib/silload prints with the file's FileCheck lines.
//
//   SILOPT_ROOT=dir      other files than vendor/swift-tests/SILOptimizer
//   SILOPT_ONLY=name     only files whose name contains it; prints what happens to each run
//                        and what is diagnosed
//   SILOPT_PRINT=1       and the module afterwards
//   SILOPT_ORACLE=path   runs upstream's sil-opt with the same command, loads what it
//                        prints, and compares the functions with ours; SDKROOT for files
//                        that import Foundation
//   SILOPT_RUN='-pass …' runs this on every file in place of its RUN lines, for the comparison
//                        with SILOPT_ORACLE; the file's own features and options of types stay
//   SILOPT_PRINTED=1     the files are swiftc's output: the names of functions in comments count
//   SILOPT_NAMES=1       with SILOPT_ORACLE: prints lines for upstream-names.txt

/// The module as `sil-opt` prints it.
private func stPrint(_ l: SldLoader, _ items: [StxItem], types: Bool, debugInfo: Bool = false, _ names: [String: StUpstreamName] = [:]) -> [UInt8] {
    let p = SldPrinter(l)
    p.printsTypes = types
    let text = p.text(debugInfo: debugInfo, declarations: items.filter { i in
        switch i { case .declaration, .imports: return true; default: return false }
    })
    // What upstream has and our printer leaves out: the names of functions as comments
    // (which upstream demangles) and `[opaque]`.
    var r: [UInt8] = []
    for line in text.split(separator: 10, omittingEmptySubsequences: false) {
        var out = Array(line)
        if out.starts(with: "sil ".utf8), let at = out.firstIndex(of: UInt8(ascii: "@")), let end = stFind(" : ", in: out), end > at {
            r += Array("// ".utf8) + out[(at + 1) ..< end] + [10]
            if !l.module.hasLoweredAddresses, out.last == UInt8(ascii: "{"), stFind("[opaque]", in: out) == nil, let o = stFind("[ossa] ", in: out) {
                out.insert(contentsOf: "[opaque] ".utf8, at: o + 7)
            }
        } else if let f = stFind("function_ref @", in: out), stFind(" = ", in: out) != nil {
            let word = out[..<f].lastIndex(of: 32).map { $0 + 1 } ?? 0      // `dynamic_function_ref`
            r += Array("  // ".utf8) + out[word ..< (f + 13)] + out[(f + 14)...].prefix { $0 != 32 } + [10]
        }
        r += out
        r.append(10)
    }
    return names.isEmpty ? r : stRename(r, names)
}

/// upstream-names.txt: our name of a specialised function, upstream's and how that is
/// demangled in comments, with tabs between them. The names stand for the same body: the
/// comparison with upstream's sil-opt has made the file.
struct StUpstreamName { var symbol: String, comment: String }
private func stReadNames(_ t: Tests) -> [String: StUpstreamName] {
    var r: [String: StUpstreamName] = [:]
    for l in (t.readFile("lib/silopt/tests/upstream-names.txt") ?? []).split(separator: 10) where l.first != UInt8(ascii: "#") {
        let w = l.split(separator: 9, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
        if w.count == 3 { r[w[0]] = StUpstreamName(symbol: w[1], comment: w[2]) }
    }
    return r
}
private func stRename(_ text: [UInt8], _ names: [String: StUpstreamName]) -> [UInt8] {
    var r: [UInt8] = []
    for line in text.split(separator: 10, omittingEmptySubsequences: false) {
        let isComment = stFind("//", in: Array(line.prefix(8))) != nil && !line.starts(with: "} //".utf8)
        var i = line.startIndex
        while i < line.endIndex {
            guard line[i] == UInt8(ascii: "$") else { r.append(line[i]); i += 1; continue }
            var j = i + 1
            while j < line.endIndex, stIsWord(line[j]) { j += 1 }
            let word = String(decoding: line[i ..< j], as: UTF8.self)
            if let n = names[word] { r += Array((isComment ? n.comment : n.symbol).utf8) } else { r += line[i ..< j] }
            i = j
        }
        r.append(10)
    }
    r.removeLast()
    return r
}

/// One RUN line with sil-opt in it.
struct StUpstreamRun {
    var line = 0
    var passes: [String] = []
    var options = SoptOptions()
    var check: StFileCheck.Options? = nil
    var printsTypes = false, printsDebugInfo = false
    /// `-parse-incomplete-ossa`: the passes have to complete the lifetimes.
    var incompleteLifetimes = false
    var opaqueValues = false, wholeModule = false
    var features: [BridgedFeature] = []
    /// The program's variables have declarations (SldLoader.declaresVariables).
    var declaresVariables = false
    /// The file says that its SIL is not valid before the passes.
    var moduleName = "main"
    var verifiesInput = true
    /// `-verify`: the diagnostics are those that the file expects.
    var verifiesDiagnostics = false
    /// Where the file's declarations are.
    var declarationLines: [Int] = []
    /// The words after sil-opt.
    var arguments: [String] = []
    /// Why it can't be run here; the group in the report.
    var reason: String? = nil

    /// The words of a shell command; quotes are only removed.
    static func words(_ s: String) -> [String] {
        var r: [String] = [], word: [UInt8] = [], quote: UInt8 = 0, inWord = false
        for c in s.utf8 {
            if quote != 0 { if c == quote { quote = 0 } else { word.append(c) }; continue }
            if c == UInt8(ascii: "'") || c == UInt8(ascii: "\"") { quote = c; inWord = true; continue }
            if c == 32 || c == 9 {
                if inWord { r.append(String(decoding: word, as: UTF8.self)) }
                word = []; inWord = false
                continue
            }
            if c == UInt8(ascii: "|") {
                if inWord { r.append(String(decoding: word, as: UTF8.self)) }
                r.append("|")
                word = []; inWord = false
                continue
            }
            word.append(c); inWord = true
        }
        if inWord { r.append(String(decoding: word, as: UTF8.self)) }
        return r
    }

    /// Features that the passes and the types ask for.
    private mutating func feature(_ name: String) {
        switch name {
        case "Embedded": features.append(.Embedded)
        case "Lifetimes": features.append(.Lifetimes)
        case "LifetimeDependence": features.append(.LifetimeDependence)
        case "AddressableTypes": features.append(.AddressableTypes)
        case "AddressableParameters": features.append(.AddressableParameters)
        case "RawLayout": features.append(.RawLayout)
        case "CoroutineAccessors": features.append(.CoroutineAccessors)
        case "MoveOnlyPartialReinitialization": features.append(.MoveOnlyPartialReinitialization)
        case "MutateAndConsumeInDeinit": features.append(.MutateAndConsumeInDeinit)
        case "ConsumeSelfInDeinit": features.append(.ConsumeSelfInDeinit)
        case "StaticExclusiveOnly": features.append(.StaticExclusiveOnly)
        default: break
        }
    }
    /// `name=value`, and whether it is this flag.
    private static func value(_ flag: String, _ name: String) -> String? {
        flag.hasPrefix(name + "=") ? String(flag.dropFirst(name.utf8.count + 1)) : nil
    }

    init(_ command: String, line: Int, _ known: Set<String>, _ features: String?) {
        self.line = line
        options.verifyEach = true
        let all = StUpstreamRun.words(command)
        var parts: [[String]] = [[]]
        for w in all { if w == "|" { parts.append([]) } else { parts[parts.count - 1].append(w) } }
        // `env NAME=value`: about the tool's own libraries.
        if parts[0].first == "env" { parts[0] = Array(parts[0].dropFirst().drop { !$0.hasPrefix("%") }) }
        guard let tool = parts[0].first, tool == "%target-sil-opt" || tool == "%sil-opt" else {
            reason = "not a plain sil-opt command: " + (parts[0].first ?? "nothing")
            return
        }
        if let features { reason = "REQUIRES " + features; return }
        if parts.count > 2 || all.contains("&&") || all.contains(">") || all.contains("2>") { reason = "more than one tool or output"; return }
        var i = 1, others: [String] = []
        let args = parts[0]
        arguments = Array(args.dropFirst())
        options.optimizeForSize = false
        while i < args.count {
            var a = args[i]
            i += 1
            if !a.hasPrefix("-") { if a != "%s" && a != "%/s" && a != "2>&1" && a != "/dev/null" && a != "<" { reason = "input " + a }; continue }
            while a.hasPrefix("-") { a = String(a.dropFirst()) }
            if a.isEmpty { continue }
            if known.contains(a) || a == "test-runner" { passes.append(a); continue }
            if let v = StUpstreamRun.value(a, "simplify-instruction") { options.simplifyOnly += v.split(separator: ",").map { String($0) }; continue }
            if let v = StUpstreamRun.value(a, "sil-disable-pass") { options.disabledPasses.append(v == "SILCombine" ? "sil-combine" : v); continue }
            if let v = StUpstreamRun.value(a, "assert-conf-id"), let n = Int(v) {
                options.assertConfiguration = BridgedPassContext.AssertConfiguration(rawValue: n) ?? .DisableReplacement
                continue
            }
            if let v = StUpstreamRun.value(a, "sil-opt-pass-count") {
                let n = v.split(separator: ".").map { Int($0) ?? 0 }
                options.maxPasses = n.first ?? 0
                if n.count > 1 { options.maxSubpasses = n[1] }
                continue
            }
            if a.hasPrefix("save-optimization-record-path=") { continue }
            // Not here, and nothing that these files check needs it.
            if a == "sil-partial-specialization" { continue }
            switch a {
            case "wmo": wholeModule = true
            case "enable-sil-verify-all", "sil-verify-all", "O", "Osize", "move-only-diagnostics-silently-emit-diagnostics",
                 "enable-experimental-move-only": continue
            case "Onone": options.preservesDebugInfo = true
            case "sil-disable-copy-elimination-of-copyable-closure-capture=true": options.keepsClosureCopies = true
            case "module-name": if i < args.count { moduleName = args[i] }; i += 1; continue
            case "I", "enable-upcoming-feature": i += 1; continue
            case "o" where i < args.count && args[i] == "/dev/null": i += 1; continue
            case "enable-experimental-feature": if i < args.count { feature(args[i]) }; i += 1; continue
            case "sil-disable-input-verify": verifiesInput = false; continue
            case "enforce-exclusivity=none": options.enforcesDynamicExclusivity = false; options.enforcesStaticExclusivity = false
            case "enforce-exclusivity=unchecked": options.enforcesDynamicExclusivity = false
            case "enforce-exclusivity=checked": options.enforcesDynamicExclusivity = true
            // The functions of the files that say so are in the order of their names already.
            case "emit-sorted-sil": continue
            case "disable-availability-checking", "enable-objc-interop", "disable-objc-interop": continue
            case "parse-serialized-sil", "enable-copy-propagation=requested-passes-only", "opt-mode=speed": continue
            case "opt-mode=size": options.optimizeForSize = true
            case "sil-print-types": printsTypes = true
            case "sil-print-debuginfo": printsDebugInfo = true
            case "parse-incomplete-ossa": incompleteLifetimes = true; verifiesInput = false
            case "opt-mode": if i < args.count { options.preservesDebugInfo = args[i] == "none" }; i += 1
            case "enable-sil-opaque-values": opaqueValues = true
            case "opt-mode=none": options.preservesDebugInfo = true
            case "remove-runtime-asserts": options.removeRuntimeAsserts = true
            case "sil-lower-agg-instrs-expand-all": options.expandsAllAggregates = true
            case "enable-expand-all", "enable-lexical-lifetimes", "enable-lexical-lifetimes=true", "enable-loop-arc=0", "enable-loop-arc=1": continue
            case "mergeable-traps": options.enableMergeableTraps = true
            case "disable-aggressive-reg2mem": options.useAggressiveReg2MemForCodeSize = false
            case let x where x.hasPrefix("module-name="): moduleName = String(x.dropFirst("module-name=".utf8.count))
            case let x where x.hasPrefix("enable-experimental-feature="): feature(String(x.dropFirst("enable-experimental-feature=".utf8.count)))
            case "verify": verifiesDiagnostics = true
            default: others.append(a)
            }
        }
        // The most telling reason: a pass that isn't here, then an option.
        if let p = others.first(where: { stUpstreamPasses.contains($0) }) { reason = "a pass in C++: " + p; return }
        if passes.contains("test-runner") { reason = "test-runner"; return }
        if reason != nil { return }
        if let o = others.first { reason = "option -" + o; return }
        if passes.isEmpty { reason = "no pass"; return }
        if parts.count == 2 { filecheck(parts[1]) }
    }

    private mutating func filecheck(_ words: [String]) {
        guard let tool = words.first, tool == "%FileCheck" || tool == "FileCheck" else { reason = "more than one tool or output"; return }
        var o = StFileCheck.Options(), prefixes: [String] = [], i = 1
        while i < words.count {
            var a = words[i]
            i += 1
            if !a.hasPrefix("-") { if a != "%s" { reason = "patterns from " + a }; continue }
            while a.hasPrefix("-") { a = String(a.dropFirst()) }
            var v = ""
            if let e = a.utf8.firstIndex(of: UInt8(ascii: "=")) { v = String(a[a.utf8.index(after: e)...]); a = String(a[..<e]) }
            else if a.hasSuffix("prefix") || a.hasSuffix("prefixes") || a == "implicit-check-not", i < words.count { v = words[i]; i += 1 }
            switch a {
            case "check-prefix", "check-prefixes": prefixes += v.split(separator: ",").map { String($0) }
            case "implicit-check-not": o.implicitNot.append(v)
            case "enable-var-scope": o.varScope = true
            case "allow-empty": o.allowEmpty = true
            case "match-full-lines": o.matchFullLines = true
            case "strict-whitespace": o.strictWhitespace = true
            default: reason = "FileCheck option -" + a
            }
        }
        if !prefixes.isEmpty { o.prefixes = prefixes }
        check = o
    }

    /// All runs of a file.
    static func read(_ text: [UInt8], _ known: Set<String>) -> [StUpstreamRun] {
        var commands: [(String, Int)] = [], open = "", openLine = 0, features: String? = nil
        for (n, l) in text.split(separator: 10, omittingEmptySubsequences: false).enumerated() {
            func rest(_ key: StaticString) -> String? {
                let k = UnsafeBufferPointer(start: key.utf8Start, count: key.utf8CodeUnitCount)
                if l.count < k.count { return nil }
                for i in l.startIndex ... l.endIndex - k.count where l[i] == k[0] && l[i ..< i + k.count].elementsEqual(k) {
                    return String(decoding: l[(i + k.count)...], as: UTF8.self)
                }
                return nil
            }
            if let r = rest("REQUIRES:") {
                for w in r.split(whereSeparator: { $0 == " " || $0 == "," }) where !stProvides(String(w)) && features == nil { features = String(w) }
            }
            guard let r = rest("RUN:") else { continue }
            if open.isEmpty { openLine = n + 1 }
            if r.utf8.last == UInt8(ascii: "\\") { open += String(r.dropLast()) + " " } else {
                commands.append((open + r, openLine))
                open = ""
            }
        }
        if let own = getenv("SILOPT_RUN") {
            var command = "%target-sil-opt %s -enable-sil-verify-all " + String(cString: own), i = 0
            let w = commands.first { ntHas($0.0, "sil-opt") }.map { words($0.0) } ?? []
            while i < w.count {
                if i + 1 < w.count, w[i] == "-enable-experimental-feature" || w[i] == "-module-name" || w[i] == "-enable-upcoming-feature" { command += " \(w[i]) \(w[i + 1])"; i += 1 }
                else if w[i] == "-enable-sil-opaque-values" || w[i] == "-enable-objc-interop" || w[i] == "-wmo" || w[i].hasPrefix("-module-name=") { command += " " + w[i] }
                i += 1
            }
            commands = [(command, 0)]
        }
        return commands.map {
            var r = StUpstreamRun($0.0, line: $0.1, known, features)
            r.options.hoistsDestroysOverBarriers = true
            return r
        }
    }
}

/// What lit's features mean here: SIL is the same on all of these.
private func stProvides(_ f: String) -> Bool {
    f.hasPrefix("swift_feature_") || f == "PTRSIZE=64" || f == "concurrency" || f == "asserts" || f == "swift_in_compiler"
        || f == "OS=macosx" || f == "objc_interop" || f == "synchronization" || f == "no_asan" || f == "objc_codegen" || f == "CPU=x86_64" || f == "CPU=arm64" || f == "||"
}

struct StUpstreamResults {
    var files = 0, runs = 0, applicable = 0, loaded = 0, clean = 0, compared = 0, matched = 0
    /// Runs that aren't made, by reason; and what went wrong in the others.
    var skipped: [String: Int] = [:]
    var failures: [(run: String, what: String)] = []
    var clock = 0
    /// Functions that upstream's sil-opt leaves the same as we do, and the others.
    var same = 0, different = 0
}

@inline(never)
func stLoad(_ library: StxTypeTable, _ items: [StxItem], _ run: StUpstreamRun, _ body: (SldLoader, SldError?) -> ()) {
    stLoadAll(library, items, run) { body($0, $1.first) }
}
@inline(never) func stLoadAll(_ library: StxTypeTable, _ items: [StxItem], _ run: StUpstreamRun, _ body: (SldLoader, [SldError]) -> ()) {
    let types = StxTypeTable(copying: library)
    var n = 0
    for i in items {
        guard case .declaration(let d) = i else { continue }
        types.add(d, line: n < run.declarationLines.count ? run.declarationLines[n] : 0)
        n += 1
    }
    let l = SldLoader(types, moduleName: run.moduleName)
    if run.opaqueValues { l.module.hasLoweredAddresses = false }
    l.module.isWholeModule = run.wholeModule
    l.module.ast.features = run.features
    l.declaresVariables = run.declaresVariables
    let errors = l.load(items)
    l.declaresVariables = false
    body(l, errors)
    withExtendedLifetime(l) {}
}

/// The functions' bodies by name, as text. The names of new functions, which are not
/// upstream's (sopt_mangle.swift), are left out of the text, and those functions are named
/// by it.
func stBodies(_ l: SldLoader, _ input: Set<String>) -> [String: String] { stBodiesAndNames(l, input).bodies }
/// `names`: of the new functions with this text.
func stBodiesAndNames(_ l: SldLoader, _ input: Set<String>) -> (bodies: [String: String], names: [String: [String]]) {
    var r: [String: String] = [:], names: [String: [String]] = [:]
    let m = l.module, printer = SldPrinter(l)
    printer.printsTypes = true
    printer.printsOwnership = true
    func comparable(_ text: [UInt8]) -> String {
        var out: [UInt8] = [], i = 0, opened: [String] = []
        while i < text.count {
            guard text[i] == UInt8(ascii: "@") else { out.append(text[i]); i += 1; continue }
            var j = i + 1
            while j < text.count, stIsWord(text[j]) || text[j] == UInt8(ascii: "$") || text[j] == UInt8(ascii: ".") || text[j] == UInt8(ascii: "-") { j += 1 }
            let word = String(decoding: text[(i + 1) ..< j], as: UTF8.self)
            if word == "opened" || word == "pack_element", let k = text[j...].firstIndex(of: UInt8(ascii: ")")) {
                // Environments are numbered in the order of their appearance.
                let id = String(decoding: text[j ... k], as: UTF8.self)
                if !opened.contains(id) { opened.append(id) }
                out += Array("@\(word)(\(opened.firstIndex(of: id)!))".utf8)
                i = k + 1
                continue
            }
            let isNew = !input.contains(word) && m.function(named: word) != nil
            out += isNew ? Array("@new".utf8) : Array(text[i ..< j])
            i = j
        }
        return stComparable(out)
    }
    for f in m.functions where f.isDefinition {
        let name = f.name.string, body = comparable(printer.text(f, comments: false))
        r[input.contains(name) ? name : "new: " + body] = body
        if !input.contains(name) { names[body, default: []].append(name) }
    }
    // Tables by their first line, without the module: sil-opt calls each one `main`.
    printer.each(debugInfo: false) { i in
        switch i { case .vtable, .witnessTable: break; default: return }
        let p = StxPrinter(l.ctx)
        p.comments = false
        p.print(i)
        let t = comparable(p.out.bytes), first = t.prefix { $0 != "\n" }
        let words = first.split(separator: " ", omittingEmptySubsequences: false)
        var key = "", isModule = false
        for w in words { if isModule { isModule = false } else if w == "module" { isModule = true } else { key += w + " " } }
        // A method's type is the declaration's, which our text may not have.
        var text = key
        for line in t.dropFirst(first.count).split(separator: "\n") {
            let parts = line.split(separator: "@", maxSplits: 1)
            text += "\n" + (parts.count == 2 && parts[0].contains("#") ? parts[0].prefix { $0 != ":" } + ": @" + line.reversed().prefix { $0 != "@" }.reversed() : line)
        }
        r[key] = text
    }
    return (r, names)
}
/// The corpus: our functions of the library come from text, upstream's from its module.
nonisolated(unsafe) var stLibraryMarks = false

/// Without what the two runs may differ in: the comment with the function's name at the
/// end, `[opaque]`, which follows from an option, a method's own type, and an alloc_stack's,
/// which reading upstream's output drops.
private func stComparable(_ text: [UInt8]) -> String {
    var r: [UInt8] = []
    // What marks a function as from the library.
    func withoutMarks(_ l: [UInt8]) -> [UInt8] {
        if !stLibraryMarks || !l.starts(with: "sil ".utf8) { return l }
        var l = l
        if let i = stFind("sil non_abi ", in: l) { l.replaceSubrange(i + 4 ..< i + 11, with: "shared".utf8) }
        for w in [" [canonical]", " [stage=canonical]", " public_external", " hidden_external", " shared_external"] {
            if let i = stFind(w, in: l) { l.removeSubrange(i ..< i + w.utf8.count) }
        }
        return l
    }
    for line in text.split(separator: 10, omittingEmptySubsequences: false) {
        var l = withoutMarks(Array(line))
        // Effects.
        if stLibraryMarks, l.starts(with: "[%".utf8) || l.starts(with: "[global: ".utf8) { continue }
        if l.starts(with: "} //".utf8) { r += Array("}\n".utf8); continue }
        // `witness_method $T, #P.f : <Self> (Self) -> () : $...`: the text may leave out the method's own type.
        if stFind("_method ", in: l) != nil, let h = stFind(", #", in: l), let a = l[(h + 2)...].firstIndex(of: 32), l[a...].starts(with: " : ".utf8), l[a + 3] != UInt8(ascii: "$") {
            // Up to `, %1 : $T`, `, $T` or ` : $T` outside of parentheses.
            var depth = 0, b = a + 3
            while b < l.count {
                if l[b] == UInt8(ascii: "(") { depth += 1 } else if l[b] == UInt8(ascii: ")") { depth -= 1 }
                if depth == 0, l[b...].starts(with: ", %".utf8) || l[b...].starts(with: ", $".utf8) || l[b...].starts(with: " : $".utf8) { break }
                b += 1
            }
            l.removeSubrange(a ..< b)
        }
        if stFind("= open_pack_element ", in: l) != nil, let i = stFind(", id ", in: l) { l.removeSubrange(i...) }
        if stFind("= alloc_stack ", in: l) != nil, let t = stFind(", type $", in: l), stFind(String(decoding: l[(t + 7)...], as: UTF8.self) + ",", in: l) != nil {
            r += l[..<t]
        } else if l.starts(with: "sil ".utf8), let o = stFind(" [opaque]", in: l) { r += l[..<o]; r += l[(o + 9)...] }
        else { r += l }
        r.append(10)
    }
    return String(decoding: r, as: UTF8.self)
}
private func stFind(_ s: String, in l: [UInt8]) -> Int? {
    let w = Array(s.utf8)
    if w.isEmpty { return 0 }
    if w.count > l.count { return nil }
    for i in 0 ... l.count - w.count where l[i...].starts(with: w) { return i }
    return nil
}
private func stIsWord(_ c: UInt8) -> Bool {
    c >= 0x30 && c <= 0x39 || c >= 0x41 && c <= 0x5a || c >= 0x61 && c <= 0x7a || c == UInt8(ascii: "_") || c >= 0x80
}

/// What upstream's sil-opt makes of the file with the same options.
@inline(never)
func stOracle(_ tool: String, _ path: String, _ run: StUpstreamRun, _ library: StxTypeTable, _ input: Set<String>) -> (functions: [String: String], problem: String, names: [String: [String]], comments: [String: String]) {
    var command = "'\(tool)'"
    for a in run.arguments where a != "2>&1" && a != "<" && !a.hasPrefix("-save-optimization-record") { command += " '" + (a == "%s" || a == "%/s" ? path : a) + "'" }
    // Types and ownership of all values: a wrong one can hide in the plain text.
    if run.options.optimizeForSize && !run.arguments.contains("-opt-mode=size") { command += " -opt-mode=size" }
    for a in ["-sil-print-types", "-sil-print-ownership"] where !run.arguments.contains(a) { command += " " + a }
    if let sdk = getenv("SDKROOT") { command += " -sdk '\(String(cString: sdk))'" }
    guard let f = host_popen(command + " 2>/dev/null") else { return ([:], "can't run it", [:], [:]) }
    var text: [UInt8] = [], buffer = [UInt8](repeating: 0, count: 65536)
    while true {
        let n = buffer.withUnsafeMutableBytes { fread($0.baseAddress, 1, 65536, f) }
        if n <= 0 { break }
        text.append(contentsOf: buffer[0 ..< n])
    }
    if host_pclose(f) != 0 { return ([:], "sil-opt fails", [:], [:]) }
    var items: [StxItem] = []
    let reader = StxReader(library.ctx, text, mode: getenv("SILOPT_PRINTED") != nil ? .printed : .source)
    do { while let i = try reader.next() { items.append(i) } } catch { return ([:], "siltext: \(error.message)", [:], [:]) }
    var r: (bodies: [String: String], names: [String: [String]]) = ([:], [:]), problem = ""
    stLoad(library, items, run) { l, e in
        if let e { problem = "load: \(e.message)" }
        r = stBodiesAndNames(l, input)
    }
    // A function's name is demangled in the first of the comments before it.
    var comments: [String: String] = [:], last: [UInt8] = []
    if getenv("SILOPT_NAMES") != nil {
        for line in text.split(separator: 10) {
            if line.starts(with: "sil ".utf8), last.starts(with: "// ".utf8), let a = line.firstIndex(of: UInt8(ascii: "@")) {
                comments[String(decoding: line[(a + 1)...].prefix { stIsWord($0) || $0 == UInt8(ascii: "$") }, as: UTF8.self)] = String(decoding: last.dropFirst(3), as: UTF8.self)
            }
            if !(line.starts(with: "// ".utf8) && last.starts(with: "// ".utf8)) { last = Array(line) }
        }
    }
    return (r.bodies, problem, r.names, comments)
}

/// Compares the diagnostics with the file's `expected-error {{text}}` comments, as
/// lib/Frontend/DiagnosticVerifier.cpp does: `@+1`, `@-1` and `@7` are other lines, a number
/// or `+` or `*` before the braces is how often. Fix-its and columns aren't compared.
func stCheckDiagnostics(_ text: [UInt8], _ diagnosed: [NsilDiagnostic]) -> String? {
    struct Expected { var severity: NsilDiagID.Severity, line: Int, message: [UInt8], count: ClosedRange<Int> }
    var expected: [Expected] = []
    let kinds: [(String, NsilDiagID.Severity)] = [("expected-error", .error), ("expected-warning", .warning), ("expected-note", .note), ("expected-remark", .remark)]
    for (n, l) in text.split(separator: 10, omittingEmptySubsequences: false).enumerated() {
        var rest = Array(l)
        while let (at, name, severity) = kinds.compactMap({ k in stFind(k.0, in: rest).map { ($0, k.0, k.1) } }).min(by: { $0.0 < $1.0 }) {
            rest.removeSubrange(..<(at + name.utf8.count))
            guard let open = stFind("{{", in: rest), let close = stFind("}}", in: Array(rest[(open + 2)...])) else { break }
            var line = n + 1, count = 1 ... 1
            for w in rest[..<open].split(separator: 32) {
                var s = String(decoding: w, as: UTF8.self)
                if s.hasPrefix("@") {
                    s = String(s.dropFirst().prefix { $0 != ":" })
                    let v = Int(s) ?? 0
                    line = s.hasPrefix("+") || s.hasPrefix("-") ? line + v : v
                } else if s == "+" { count = 1 ... Int.max } else if s == "*" { count = 0 ... Int.max } else if let v = Int(s) { count = v ... v }
                else { return "line \(n + 1): can't read \(s)" }
            }
            expected.append(Expected(severity: severity, line: line, message: Array(rest[(open + 2) ..< (open + 2 + close)]), count: count))
            rest.removeSubrange(..<(open + 2 + close))
        }
    }
    var left = diagnosed
    for e in expected {
        var found = 0
        while found < e.count.upperBound, let i = left.firstIndex(where: {
            $0.id.severity == e.severity && Int($0.location.position) == e.line
                && (e.message.isEmpty || stFind(String(decoding: e.message, as: UTF8.self), in: Array($0.message.utf8)) != nil)
        }) { left.remove(at: i); found += 1 }
        if !e.count.contains(found) {
            let here = left.first { Int($0.location.position) == e.line }.map { ", but: " + $0.message } ?? ""
            return "line \(e.line): expected '\(String(decoding: e.message, as: UTF8.self))'" + here
        }
    }
    return left.first.map { "line \($0.location.position): unexpected '\($0.message)'" }
}

/// Files with SIL that isn't valid upstream either: borrowed-from instructions are missing or
/// incomplete, and `sil-opt -enable-sil-verify-all` without a pass stops at them with the
/// same message as we do. Upstream's tests don't notice, because sil-opt verifies only after
/// a pass, and these passes repair it. Only the check of the input is left out.
let stInvalidInputs = ["copy-sinking.sil", "cse_ossa.sil",
    // A guaranteed phi is used after the reborrow of what it belongs to has ended.
    "dead_code_elimination_nontrivial_ossa.sil",
    // Blocks that can't be reached, which simplify-cfg is there to remove.
    "simplify_cfg_args_ossa.sil", "simplify_cfg_stress_ossa.sil", "simplify_cfg_ossa.sil"]
/// Single functions that aren't valid, before the passes or after them; the rest of their files
/// is checked. lib/silload's tests have the same ones.
let stInvalidFunctions = [
    // The macOS library's array buffer has other fields than ours.
    ("cse_ossa_nontrivial.sil", "test_rauwfailsandthensucceeds"), ("escape_effects_objc.sil", "array_adopt_storage"),
    // Returns a Wrapper for a Klass; upstream doesn't check return_borrow.
    ("escape_effects.sil", "borrow_accessor2"),
]

/// Loads the file and runs one RUN line's passes. The errors.
func stRunUpstream(_ library: StxTypeTable, _ items: [StxItem], _ run: StUpstreamRun, _ text: [UInt8], _ path: String, _ r: inout StUpstreamResults, _ verbose: Bool, _ names: [String: StUpstreamName]) -> String {
    var result = "", s = r
    stLoad(library, items, run) { l, e in
        if let e { result = "load: \(e.message) in \(l.ctx.string(e.item))"; return }
        s.loaded += 1
        var input: Set<String> = []
        for f in l.module.functions { input.insert(f.name.string) }
        var options = run.options
        if let f = l.module.functions.first(where: { _ in true }) { options.typeLayout = { stLayout($0.type, f) } }
        let m = SoptPassManager(l.module, options)
        func isUnknown(_ e: SoptError) -> Bool { !stInvalidFunctions.contains { path.hasSuffix("/" + $0.0) && $0.1 == e.function } }
        if run.verifiesInput && !stInvalidInputs.contains(where: { path.hasSuffix("/" + $0) }) {
            m.verifyModule()
            if let e = m.errors.first(where: isUnknown) { result = "input: \(e.message) in \(e.function)"; return }
            m.clearErrors()
        }
        if verbose { m.willRun = { n, f in print("    \(n) \(f?.name.string ?? "")") } }
        if run.incompleteLifetimes { for f in l.module.functions where f.hasOwnership { f.bridged.obj.getAs(NsilFunctionNode.self).needCompleteLifetimes = true } }
        var diagnosed: [NsilDiagnostic] = []
        l.module.ast.diagnosticHandler = { d in
            diagnosed.append(d)
            if !verbose { return }
            let at = d.filePosition.map { "\(String($0.path)):\($0.line):\($0.column)" } ?? "\(d.location.position)"
            print("    \(at): \(d.id.severity == .error ? "error" : d.id.severity == .note ? "note" : "warning"): \(d.message)")
        }
        let start = clock()
        for u in m.run(named: run.passes) { result = "no pass " + u; return }
        s.clock += Int(clock() - start)
        if verbose && getenv("SILOPT_PRINT") != nil { print(String(decoding: stPrint(l, items, types: run.printsTypes, debugInfo: run.printsDebugInfo), as: UTF8.self)) }
        if let e = m.errors.first(where: isUnknown) { result = "after \(e.pass): \(e.message) in \(e.function)"; return }
        if run.verifiesDiagnostics, let e = stCheckDiagnostics(text, diagnosed) { result = "-verify: " + e; return }
        s.clean += 1
        if let tool = getenv("SILOPT_ORACLE") {
            let theirs = stOracle(String(cString: tool), path, run, library, input), (ours, newNames) = stBodiesAndNames(l, input)
            if theirs.functions.isEmpty { result = "oracle: " + theirs.problem }
            if getenv("SILOPT_NAMES") != nil {
                for (body, n) in newNames where n.count == theirs.names[body]?.count {
                    for (a, b) in zip(n, theirs.names[body]!) { print("name: \(a)\t\(b)\t\(theirs.comments[b] ?? b)") }
                }
            }
            for (name, text) in theirs.functions.sorted(by: { $0.key < $1.key }) {
                if ours[name] == text { s.same += 1; continue }
                s.different += 1
                result = "differs from upstream: " + (name.hasPrefix("new: ") ? "a new function" : name)
                if verbose { print("    different: \(name.hasPrefix("new: ") ? "a new function" : name)"); if getenv("SILOPT_PRINT") != nil { print("--- upstream\n\(text)\n--- ours\n\(ours[name] ?? "nothing")") } }
            }
            for (name, text) in ours where theirs.functions[name] == nil && !theirs.functions.isEmpty {
                result = "differs from upstream: a function that is not there"
                if verbose { print("    only here: \(input.contains(name) ? name : "a new function")"); if getenv("SILOPT_PRINT") != nil { print(text) } }
            }
        }
        if let options = run.check {
            s.compared += 1
            if let e = StFileCheck(text, options).run(stPrint(l, items, types: run.printsTypes, debugInfo: run.printsDebugInfo, names)) { result = "FileCheck: " + e; return }
            s.matched += 1
        }
    }
    r = s
    return result
}

func stTestUpstream(_ t: Tests) {
    t.section("vendor/swift-tests/SILOptimizer")
    guard let header = t.readFile("lib/silload/fixtures/Swift.decls") else { return }
    let root = getenv("SILOPT_ROOT").map { String(cString: $0) } ?? "vendor/swift-tests/SILOptimizer"
    let only = getenv("SILOPT_ONLY").map { String(cString: $0) }
    var known: Set<String> = []
    for p in soptAllPasses() { known.insert(p.name) }
    func library() -> StxTypeTable {
        let table = StxTypeTable(StxContext())
        table.add(header)
        table.addShims()
        // Upstream's tests are for the macOS library, whose Array has this; ours doesn't.
        table.add(Array("struct _ArrayBuffer<Element> { @_hasStorage var _storage: _BridgeStorage<__ContiguousArrayStorageBase> }\n".utf8))
        table.endLibrary()
        return table
    }
    var r = StUpstreamResults(), types = library()
    let names = stReadNames(t)
    // `path:run ok`, or `path:run -reason`; the reasons are explained in the file.
    var floor: [String: String] = [:], isListed = only == nil && getenv("SILOPT_ROOT") == nil && getenv("SILOPT_ORACLE") == nil
    if isListed, let f = t.readFile("lib/silopt/tests/upstream-floor.txt") {
        for l in f.split(separator: 10) where l.first != UInt8(ascii: "#") {
            let w = l.split(separator: 32).map { String(decoding: $0, as: UTF8.self) }
            if w.count == 2 { floor[w[0]] = w[1] }
        }
    } else { isListed = false }
    for (i, p) in stLines("find '\(root)' -name '*.sil' | sort").enumerated() {
        let name = String(p.split(separator: "/").last!)
        if let only, !ntHas(name, only) { continue }
        if i % 100 == 99 { types = library() }
        guard let text = t.readFile(p) else { continue }
        r.files += 1
        for var run in StUpstreamRun.read(text, known) {
            r.runs += 1
            if let why = run.reason {
                r.skipped[why, default: 0] += 1
                if only != nil { print("  \(name):\(run.line): skipped: \(why)") }
                continue
            }
            r.applicable += 1
            host_guard_label("silopt: \(name):\(run.line)")
            var items: [StxItem] = [], what = ""
            let reader = StxReader(types.ctx, text, mode: getenv("SILOPT_PRINTED") != nil ? .printed : .source)
            reader.recordsLines = true
            do { while let i = try reader.next() { items.append(i) } } catch { what = "siltext: \(error.message)" }
            run.declarationLines = reader.declarationLines
            if what.isEmpty { what = stRunUpstream(types, items, run, text, p, &r, only != nil, names) }
            if !what.isEmpty { r.failures.append(("\(name):\(run.line)", what)) }
            if isListed {
                let id = String(p.dropFirst(root.utf8.count + 1)) + ":\(run.line)", listed = floor.removeValue(forKey: id)
                if listed == nil { t.check(false, "upstream-floor.txt has no line \(id) \(what.isEmpty ? "ok" : "(\(what))")") }
                else if listed == "ok" { t.check(what.isEmpty, "\(id): \(what)") }
                else { t.check(!what.isEmpty, "\(id) is ok now: say so in upstream-floor.txt") }
            }
            if only != nil { print("  \(name):\(run.line): \(what.isEmpty ? "ok" : what)") }
        }
    }
    print("  \(r.files) files, \(r.runs) runs, \(r.applicable) applicable, \(r.loaded) loaded, \(r.clean) verified, \(r.matched) of \(r.compared) compared match, \(r.same) functions as upstream's and \(r.different) not; passes \(r.clock / 1000) ms")
    if only != nil { return }
    for k in floor.keys.sorted(by: { $0 < $1 }) { t.check(false, "\(k) in upstream-floor.txt is not run any more") }
    for f in r.failures { print("  \(f.run): \(f.what)") }
    for (k, n) in r.skipped.sorted(by: { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }) { print("  skipped \(n): \(k)") }
}

func stLines(_ command: String) -> [String] {
    guard let f = host_popen(command) else { return [] }
    defer { _ = host_pclose(f) }
    var out: [UInt8] = [], buffer = [UInt8](repeating: 0, count: 65536)
    while true {
        let n = buffer.withUnsafeMutableBytes { fread($0.baseAddress, 1, 65536, f) }
        if n <= 0 { break }
        out.append(contentsOf: buffer[0 ..< n])
    }
    return out.split(separator: 10).map { String(decoding: $0, as: UTF8.self) }
}

/// The names of all of upstream's passes (include/swift/SILOptimizer/PassManager/Passes.def).
let stUpstreamPasses: Set<String> = {
    var r: Set<String> = []
    for n in stUpstreamPassNames { r.insert(String(BridgedStringRef(n))) }
    return r
}()
private let stUpstreamPassNames: [StaticString] = [
    "access-enforcement-dom", "access-enforcement-opts", "access-enforcement-release", "access-enforcement-selection",
    "access-enforcement-wmo", "access-marker-elim", "access-path-verification", "access-storage-analysis-dump",
    "access-storage-dump", "access-summary-dump", "address-lowering", "alloc-stack-hoisting", "allocbox-to-stack",
    "arc-sequence-opts", "array-count-propagation", "array-property-opt", "assembly-vision-remark-generator", "async-demotion",
    "autodiff-closure-specialization", "basic-callee-printer", "basic-instruction-property-dump", "bcopts",
    "boolean-literal-folding", "bug-reducer-tester", "caller-analysis-printer", "capture-promotion", "check-sil-skipping",
    "class-destroy-devirtualizer", "cleanup-debug-steps", "closure-lifetime-fixup", "closure-specialization", "cmo",
    "code-sinking", "common-subexpression-elimination", "compute-dominance-info", "compute-escape-effects", "compute-loop-info",
    "compute-side-effects", "cond-fail-optimization", "condition-forwarding", "conformance-check-optimization",
    "constant-capture-propagation", "copy-propagation", "copy-sinking", "copy-to-borrow-optimization", "cow-opts",
    "cowarray-opt", "dataflow-diagnostics", "dce", "dead-access-scope-elimination", "dead-arg-signature-opt",
    "dead-debug-variable-elimination", "dead-object-elimination", "dead-store-elimination", "deadobject-elim", "definite-init",
    "deinit-devirtualizer", "destroy-addr-hoisting", "destroy-hoisting", "devirtualizer", "diagnose-infinite-recursion",
    "diagnose-invalid-escaping-captures", "diagnose-lifetime-issues", "diagnose-static-exclusivity",
    "diagnose-unknown-const-values", "diagnose-unreachable", "diagnostic-constant-propagation",
    "differentiability-witness-devirtualizer", "differentiation", "eager-specializer", "early-codemotion", "early-inline",
    "early-redundant-load-elimination", "early-sroa", "embedded-exported-prespecializer", "embedded-swift-diagnostics",
    "embedded-witness-call-specialization", "existential-specializer", "flow-isolation", "for-each-loop-unroll",
    "function-order-printer", "function-signature-opts", "function-stack-protection", 
    "global-property-opt", "high-level-common-subexpression-elimination", "implicit-destroy-checker",
    "initialize-static-globals", "inline", "inline-always-inlining", "inst-count", "irgen-prepare", "iv-info-printer",
    "jumpthread-simplify-cfg", "kill-invalid-debug-values", "late-codemotion", "late-deadfuncelim", "late-onone-simplification",
    "late-release-hoisting", "let-properties-opt", "let-property-lowering", "lifetime-dependence-diagnostics",
    "lifetime-dependence-insertion", "lifetime-dependence-scope-fixup", "lifetime-resolution", "lifetime-resolution-diagnose",
    "loadable-address", "loop-canonicalizer", "loop-info-printer", "loop-invariant-code-motion", "loop-region-view-text",
    "loop-rotate", "loop-unroll", "lower-aggregate-instrs", "lower-hop-to-actor", "lower-tuple-addr-constructor",
    "mandatory-allocbox-to-stack", "mandatory-arc-opts", "mandatory-copy-propagation", "mandatory-dead-object-elimination",
    "mandatory-destroy-hoisting", "mandatory-inlining", "mandatory-linker", "mandatory-performance-optimizations",
    "mandatory-redundant-load-elimination", "mandatory-temp-lvalue-elimination", "mandatory-temp-rvalue-elimination",
    "mark-never-written-mutable-closure-boxes-as-immutable", "merge-borrow-scopes", "merge-cond_fails", "module-printer",
    "move-cond-fail-to-preds", "named-return-value-optimization", "nested-semantic-function-check", "noreturn-folding",
    "objc-bridging-opt", "object-outliner", "onone-prespecializer", "onone-simplification", "optimize-hop-to-executor",
    "os-log-optimization", "outliner", "ownership-dumper", "ownership-model-eliminator",
    "ownership-verifier-textual-error-dumper", "pack-metadata-marker-inserter", "pack-specialization", "pack-type-elimination",
    "partial-apply-simplification", "performance-constant-propagation", "performance-diagnostics", "performance-linker",
    "phi-expansion", "preserve-always-emit-conformance-metadata", "raw-sil-inst-lowering", "rc-id-dumper",
    "read-only-global-variables", "redundant-load-elimination", "redundant-phi-elimination",
    "region-analysis-invalidation-transform", "release-devirtualizer", "release-hoisting", "remove-redundant-overflow-checks",
    "remove-silgen-lifetimes", "retain-sinking", "semantic-arc-opts", "send-non-sendable", "serialize-sil",
    "sil-assume-single-threaded", "sil-combine", "sil-consume-operator-copyable-addresses-checker",
    "sil-consume-operator-copyable-values-checker", "sil-deadfuncelim", "sil-debuginfo-gen",
    "sil-diagnose-unnecessary-preconcurrency-imports", "sil-diagnostic-dead-function-elim", "sil-epilogue-arc-dumper",
    "sil-epilogue-retain-release-dumper", "sil-lexical-lifetime-eliminator", "sil-move-only-address-checker",
    "sil-move-only-borrow-to-destructure", "sil-move-only-checker", "sil-move-only-object-checker",
    "sil-move-only-temp-allocation-from-let-tester", "sil-move-only-type-eliminator", "sil-moved-async-var-dbginfo-propagator",
    "sil-reference-binding-transform", "sil-thunk-lowering", "silgen-cleanup", "simplification", "simplify-bb-args",
    "simplify-cfg", "sroa", "sroa-bb-args", "stack-promotion", "stack-protection", "string-optimization",
    "strip-object-headers", "temp-lvalue-elimination", "temp-rvalue-elimination", "test-constant-evaluable-subset",
    "test-constant-evaluator", "test-function-uses", "test-runner", "trivial-ownership-elimination", "use-prespecialized",
    "view-cfg", "yield-once-check",
]
