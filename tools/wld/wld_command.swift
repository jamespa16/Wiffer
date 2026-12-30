// wld's command line, for both drivers: tools/wld/main.swift (the build host)
// and user/wld (Wiffer). They supply the files. The options are the ld.lld
// subset build.sh uses; ones that change nothing for wld are accepted and
// ignored.
//
//   wld [-T script] [-o out] [-e sym] [--gc-sections] [-z max-page-size=N]
//       [-z stack-size=N] [--no-simd=pat,...] [--no-symbols] [-q] inputs...
//
// Ignored: -nostdlib, -static, -z norelro, --build-id=none, --lto-O*,
// -mllvm <arg>.

func wldParseNumber(_ s: String) -> UInt64? {
    var t = Substring(s)
    var base: UInt64 = 10
    if t.hasPrefix("0x") || t.hasPrefix("0X") { t = t.dropFirst(2); base = 16 }
    guard !t.isEmpty else { return nil }
    var v: UInt64 = 0
    for c in t.utf8 {
        let d: UInt64
        if c >= 0x30 && c <= 0x39 { d = UInt64(c - 0x30) }
        else if base == 16 && c >= 0x61 && c <= 0x66 { d = UInt64(c - 0x61 + 10) }
        else if base == 16 && c >= 0x41 && c <= 0x46 { d = UInt64(c - 0x41 + 10) }
        else { return nil }
        let (m, o1) = v.multipliedReportingOverflow(by: base)
        let (a, o2) = m.addingReportingOverflow(d)
        if o1 || o2 { return nil }
        v = a
    }
    return v
}

/// `args` without the program's name. `read`: a whole file, or nil; `write`:
/// a program, whole, or false. The exit status, after a message if it isn't 0.
func wldCommand(_ args: [String], read: (String) -> [UInt8]?, write: (String, [UInt8]) -> Bool) -> Int32 {
    do throws(WLDError) {
        try wldLinkCommand(args, read: read, write: write)
        return 0
    } catch {
        print("wld: error: \(error.message)")
        return 1
    }
}

private func wldLinkCommand(_ args: [String], read: (String) -> [UInt8]?, write: (String, [UInt8]) -> Bool) throws(WLDError) {
    var opt = WLDOptions()
    var output = "a.out"
    var scriptPath: String? = nil
    var inputs: [WLDInput] = []
    var quiet = false
    var i = 0
    func next() throws(WLDError) -> String {
        i += 1
        guard i < args.count else { throw WLDError("missing argument after \(args[i - 1])") }
        return args[i]
    }
    func zOption(_ z: String) throws(WLDError) {
        if z.hasPrefix("max-page-size=") {
            guard let v = wldParseNumber(String(z.dropFirst(14))), v > 0, v & (v - 1) == 0 else { throw WLDError("bad -z \(z)") }
            opt.maxPageSize = v
        } else if z.hasPrefix("stack-size=") {
            guard let v = wldParseNumber(String(z.dropFirst(11))) else { throw WLDError("bad -z \(z)") }
            opt.stackSize = v
        } else if z == "norelro" || z == "noexecstack" || z.hasPrefix("common-page-size=") {
        } else { throw WLDError("unsupported -z \(z)") }
    }
    while i < args.count {
        let a = args[i]
        if a == "-o" { output = try next() }
        else if a == "-T" { scriptPath = try next() }
        else if a.hasPrefix("-T") && a.utf8.count > 2 { scriptPath = String(a.dropFirst(2)) }
        else if a == "-e" || a == "--entry" { opt.entry = try next() }
        else if a.hasPrefix("--entry=") { opt.entry = String(a.dropFirst(8)) }
        else if a == "--gc-sections" { opt.gcSections = true }
        else if a == "--no-gc-sections" { opt.gcSections = false }
        else if a == "-z" { try zOption(try next()) }
        else if a.hasPrefix("-z") && a.utf8.count > 2 { try zOption(String(a.dropFirst(2))) }
        else if a.hasPrefix("--no-simd=") {
            for p in a.dropFirst(10).split(separator: ",") where !p.isEmpty { opt.noSIMDSymbols.append(String(p)) }
        }
        else if a == "--no-symbols" || a == "-s" || a == "--strip-all" { opt.emitSymbols = false }
        else if a == "-q" { quiet = true }
        else if a == "-mllvm" { _ = try next() }
        else if a == "-nostdlib" || a == "-static" || a.hasPrefix("--build-id") || a.hasPrefix("--lto-") { }
        else if a.hasPrefix("-") { throw WLDError("unsupported option \(a)") }
        else {
            guard let b = read(a) else { throw WLDError("cannot open \(a)") }
            inputs.append(WLDInput(name: a, bytes: b))
        }
        i += 1
    }
    if let sp = scriptPath {
        guard let sb = read(sp) else { throw WLDError("cannot open linker script \(sp)") }
        do throws(WLDError) {
            opt.script = try wldParseScript(sb)
        } catch {
            throw WLDError("\(sp): \(error.message)")
        }
    }
    guard !inputs.isEmpty else { throw WLDError("no input files") }
    let out = try wldLink(inputs, opt)
    if !quiet { for w in out.warnings { print("wld: warning: \(w)") } }
    guard write(output, out.bytes) else { throw WLDError("cannot write \(output)") }
}
