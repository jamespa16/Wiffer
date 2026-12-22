// swallow: a host command-line driver for lib/swallow (SELF_HOST_ROADMAP.md SH4).
// Built by tools/swallow/driver/build-driver.sh to build/tools/swallow.
//
//   swallow parse [--dump] [--time] <files>
//       Parses each file and checks that the tree prints back exactly.
//       --dump prints the tree.
//   swallow check-syntax [--target wiffer|linux-raw] [-D name] [--resolved] [--time]
//                        [--module name] <files>
//       The whole front end: `#if` resolved, operators folded, diagnostics printed.
//       --module starts a new module (the first is `main`), which sees the
//       operators of the ones before it. Without a module called Swift, the stdlib's
//       operators are built in. --resolved prints the resulting source.
//
// `@list` stands for the files named in `list`, one a line. Exits 1 if any file has
// an error or can't be read, 2 for bad arguments.
//
// Embedded Swift for the host, built like the host tests (hosttest/host.h for stdio).

private func readAll(_ path: String) -> [UInt8]? {
    guard let f = fopen(path, "rb") else { return nil }
    defer { fclose(f) }
    var out: [UInt8] = []
    var buf = [UInt8](repeating: 0, count: 65536)
    while true {
        let n = buf.withUnsafeMutableBytes { fread($0.baseAddress, 1, 65536, f) }
        if n <= 0 { break }
        out.append(contentsOf: buf[0..<n])
    }
    return out
}

private func usage() -> Int32 {
    print("usage: swallow parse [--dump] [--time] <files | @list>")
    print("       swallow check-syntax [--target wiffer|linux-raw] [-D name] [--resolved] [--time] [--module name] <files | @list> ...")
    return 2
}

@_cdecl("main")
func swallowMain(_ argc: Int32, _ argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> Int32 {
    var args: [String] = []
    if argc > 1 {
        for k in 1..<Int(argc) {
            if let p = argv[k] { args.append(String(cString: p)) }
        }
    }
    guard let command = args.first, command == "parse" || command == "check-syntax" else { return usage() }
    let check = command == "check-syntax"

    var modules: [(name: String, paths: [String])] = [("main", [])]
    var target = SwlTarget.wiffer
    var conditions: Set<String> = []
    var dump = false, resolved = false, time = false
    var i = 1
    while i < args.count {
        let a = args[i]
        i += 1
        switch a {
        case "--dump" where !check: dump = true
        case "--resolved" where check: resolved = true
        case "--time": time = true
        case "--target" where check, "-D" where check, "--module" where check:
            guard i < args.count else { return usage() }
            let value = args[i]
            i += 1
            if a == "-D" { conditions.insert(value); continue }
            if a == "--module" {
                if modules.count == 1, modules[0].paths.isEmpty { modules = [] }
                modules.append((value, []))
                continue
            }
            switch value {
            case "wiffer": target = .wiffer
            case "linux-raw": target = .linuxRaw
            default: return usage()
            }
        default:
            if a.utf8.first == UInt8(ascii: "@") {
                let list = String(a.dropFirst())
                guard let bytes = readAll(list) else { print("swallow: can't read \(list)"); return 1 }
                for line in bytes.split(separator: 10) { modules[modules.count - 1].paths.append(String(decoding: line, as: UTF8.self)) }
            } else if a.utf8.first == UInt8(ascii: "-") {
                return usage()
            } else {
                modules[modules.count - 1].paths.append(a)
            }
        }
    }
    guard modules.contains(where: { !$0.paths.isEmpty }) else { return usage() }

    var failed = false
    var fileCount = 0, byteCount = 0
    let start = clock()
    func sources(_ paths: [String]) -> [SwlSource] {
        var out: [SwlSource] = []
        for path in paths {
            guard let bytes = readAll(path) else {
                print("swallow: can't read \(path)")
                failed = true
                continue
            }
            fileCount += 1
            byteCount += bytes.count
            out.append(SwlSource(path: path, bytes: bytes))
        }
        return out
    }
    let configuration = SwlBuildConfiguration(target: target, conditions: conditions)

    if check {
        let front = SwlFrontEnd(configuration: configuration, standardOperators: !modules.contains { $0.name == "Swift" })
        for module in modules { front.addModule(module.name, sources(module.paths)) }
        for diagnostic in front.diagnostics { print(front.format(diagnostic)) }
        if front.hasErrors { failed = true }
        if resolved {
            for file in front.files { print(file.resolved.description, terminator: "") }
        }
    } else {
        // One file at a time: nothing is kept.
        for path in modules[0].paths {
            for source in sources([path]) {
                let front = SwlFrontEnd(configuration: configuration, standardOperators: true)
                let file = front.parseOnly(source)
                if !file.roundTrips { print("\(path): does not print back as it was") }
                if file.isOverLimit { print(front.format(file.diagnostics[0])) }
                if !file.roundTrips || file.isOverLimit { failed = true; continue }
                if dump { print(file.tree.debugDescription) }
                if file.tree.hasError { print("\(path): has syntax errors (swallow check-syntax prints them)"); failed = true }
            }
        }
    }
    if time {
        let ms = Int(clock() - start) / (Int(CLOCKS_PER_SEC) / 1000)
        print("\(fileCount) files, \(byteCount) bytes, \(ms) ms")
    }
    return failed ? 1 : 0
}
