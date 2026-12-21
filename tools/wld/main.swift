// wld: the host driver for lib/wld (SELF_HOST_ROADMAP SH3). build.sh builds
// it (build/tools/wld) and links WIFFER_LINKER=wld builds with it. The
// options are the ld.lld subset build.sh uses; ones that change nothing for
// wld are accepted and ignored.
//
//   wld [-T script] [-o out] [-e sym] [--gc-sections] [-z max-page-size=N]
//       [-z stack-size=N] [--no-simd=pat,...] [--no-symbols] [-q] inputs...
//
// Ignored: -nostdlib, -static, -z norelro, --build-id=none, --lto-O*,
// -mllvm <arg>.

func wldHostRead(_ path: String) -> [UInt8]? {
    guard let f = fopen(path, "rb") else { return nil }
    defer { fclose(f) }
    var out: [UInt8] = []
    var buf = [UInt8](repeating: 0, count: 1 << 20)
    while true {
        let n = buf.withUnsafeMutableBytes { fread($0.baseAddress, 1, 1 << 20, f) }
        if n <= 0 { break }
        out.append(contentsOf: buf[0..<n])
    }
    return out
}

func wldHostWrite(_ path: String, _ bytes: [UInt8]) -> Bool {
    guard let f = fopen(path, "wb") else { return false }
    let n = bytes.withUnsafeBytes { fwrite($0.baseAddress, 1, bytes.count, f) }
    fclose(f)
    _ = chmod(path, 0o755)
    return n == bytes.count
}

func wldHostFail(_ m: String) -> Never {
    print("wld: error: \(m)")
    exit(1)
}

func wldParseNumber(_ s: String) -> UInt64? {
    var t = Substring(s)
    var base: UInt64 = 10
    if t.hasPrefix("0x") || t.hasPrefix("0X") { t = t.dropFirst(2); base = 16 }
    guard !t.isEmpty else { return nil }
    var v: UInt64 = 0
    for c in t.utf8 {
        var d: UInt64
        if c >= 0x30 && c <= 0x39 { d = UInt64(c - 0x30) }
        else if base == 16 && c >= 0x61 && c <= 0x66 { d = UInt64(c - 0x61 + 10) }
        else if base == 16 && c >= 0x41 && c <= 0x46 { d = UInt64(c - 0x41 + 10) }
        else { return nil }
        let (m, o1) = v.multipliedReportingOverflow(by: base)
        let (a, o2) = m.addingReportingOverflow(d)
        if o1 || o2 { return nil }
        v = a
        d = 0
    }
    return v
}

@_cdecl("main")
func wldMain(_ argc: Int32, _ argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> Int32 {
    var args: [String] = []
    for i in 1..<max(1, Int(argc)) {
        if let p = argv[i] { args.append(String(cString: p)) }
    }
    var opt = WLDOptions()
    var output = "a.out"
    var scriptPath: String? = nil
    var inputs: [WLDInput] = []
    var quiet = false
    var i = 0
    func next() -> String {
        i += 1
        guard i < args.count else { wldHostFail("missing argument after \(args[i - 1])") }
        return args[i]
    }
    func zOption(_ z: String) {
        if z.hasPrefix("max-page-size=") {
            guard let v = wldParseNumber(String(z.dropFirst(14))), v > 0, v & (v - 1) == 0 else { wldHostFail("bad -z \(z)") }
            opt.maxPageSize = v
        } else if z.hasPrefix("stack-size=") {
            guard let v = wldParseNumber(String(z.dropFirst(11))) else { wldHostFail("bad -z \(z)") }
            opt.stackSize = v
        } else if z == "norelro" || z == "noexecstack" || z.hasPrefix("common-page-size=") {
        } else { wldHostFail("unsupported -z \(z)") }
    }
    while i < args.count {
        let a = args[i]
        if a == "-o" { output = next() }
        else if a == "-T" { scriptPath = next() }
        else if a.hasPrefix("-T") && a.count > 2 { scriptPath = String(a.dropFirst(2)) }
        else if a == "-e" || a == "--entry" { opt.entry = next() }
        else if a.hasPrefix("--entry=") { opt.entry = String(a.dropFirst(8)) }
        else if a == "--gc-sections" { opt.gcSections = true }
        else if a == "--no-gc-sections" { opt.gcSections = false }
        else if a == "-z" { zOption(next()) }
        else if a.hasPrefix("-z") && a.count > 2 { zOption(String(a.dropFirst(2))) }
        else if a.hasPrefix("--no-simd=") {
            for p in a.dropFirst(10).split(separator: ",") where !p.isEmpty { opt.noSIMDSymbols.append(String(p)) }
        }
        else if a == "--no-symbols" || a == "-s" || a == "--strip-all" { opt.emitSymbols = false }
        else if a == "-q" { quiet = true }
        else if a == "-mllvm" { _ = next() }
        else if a == "-nostdlib" || a == "-static" || a.hasPrefix("--build-id") || a.hasPrefix("--lto-") { }
        else if a.hasPrefix("-") { wldHostFail("unsupported option \(a)") }
        else {
            guard let b = wldHostRead(a) else { wldHostFail("cannot open \(a)") }
            inputs.append(WLDInput(name: a, bytes: b))
        }
        i += 1
    }
    if let sp = scriptPath {
        guard let sb = wldHostRead(sp) else { wldHostFail("cannot open linker script \(sp)") }
        do throws(WLDError) {
            opt.script = try wldParseScript(sb)
        } catch {
            wldHostFail("\(sp): \(error.message)")
        }
    }
    guard !inputs.isEmpty else { wldHostFail("no input files") }
    do throws(WLDError) {
        let out = try wldLink(inputs, opt)
        if !quiet { for w in out.warnings { print("wld: warning: \(w)") } }
        guard wldHostWrite(output, out.bytes) else { wldHostFail("cannot write \(output)") }
    } catch {
        wldHostFail(error.message)
    }
    return 0
}
