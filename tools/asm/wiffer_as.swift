// wiffer-as: a host command-line driver for lib/asm (SELF_HOST_ROADMAP.md
// SH2). `WIFFER_ASM=swallow ./build.sh` builds it and assembles cpu.S,
// font.S and libwiffer's .S files with it instead of clang.
//
//   wiffer-as [-o out.o] [clang-style flags, ignored] input.S
//
// .incbin paths are read relative to the current directory (build.sh runs
// from the repository root, as clang does). Embedded Swift for the host,
// built like the host tests (hosttest/host.h for stdio).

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

private func writeAll(_ path: String, _ bytes: [UInt8]) -> Bool {
    guard let f = fopen(path, "wb") else { return false }
    let n = bytes.withUnsafeBytes { fwrite($0.baseAddress, 1, bytes.count, f) }
    return fclose(f) == 0 && n == bytes.count
}

@_cdecl("main")
func wifferAsMain(_ argc: Int32, _ argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> Int32 {
    var input: String? = nil
    var output = "a.out"
    var args: [String] = []
    if argc > 1 {
        for k in 1..<Int(argc) {
            if let p = argv[k] { args.append(String(cString: p)) }
        }
    }
    var i = 0
    while i < args.count {
        let a = args[i]
        if a == "-o" && i + 1 < args.count { output = args[i + 1]; i += 2; continue }
        if a == "-target" && i + 1 < args.count { i += 2; continue }
        if a == "-c" || (a.hasPrefix("-") && a.count > 1) { i += 1; continue }   // -mcmodel etc.: no effect on assembly
        input = a
        i += 1
    }
    guard let path = input else {
        print("usage: wiffer-as [-o out.o] input.S")
        return 2
    }
    guard let src = readAll(path) else {
        print("wiffer-as: can't read \(path)")
        return 1
    }
    do {
        let obj = try asmAssemble(src, include: { readAll($0) })
        if !writeAll(output, obj) {
            print("wiffer-as: can't write \(output)")
            return 1
        }
    } catch {
        print("\(path):\(error.line): error: \(error.message)")
        return 1
    }
    return 0
}
