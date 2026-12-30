// wiffer-as: the host driver for lib/asm (SELF_HOST_ROADMAP.md SH2), over
// libc. The command line is asm_command.swift's, which /bin/wiffer-as shares.
// `WIFFER_ASM=swallow ./build.sh` builds it and assembles cpu.S, font.S and
// libwiffer's .S files with it instead of clang. Embedded Swift for the host,
// built like the host tests (hosttest/host.h for stdio).

/// nil if it isn't there or can't be read to its end.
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
    return ferror(f) == 0 ? out : nil
}

private func writeAll(_ path: String, _ bytes: [UInt8]) -> Bool {
    guard let f = fopen(path, "wb") else { return false }
    let n = bytes.withUnsafeBytes { fwrite($0.baseAddress, 1, bytes.count, f) }
    return fclose(f) == 0 && n == bytes.count
}

@_cdecl("main")
func wifferAsMain(_ argc: Int32, _ argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> Int32 {
    var args: [String] = []
    for i in 1..<max(1, Int(argc)) {
        if let p = argv[i] { args.append(String(cString: p)) }
    }
    return asmCommand(args, read: readAll, write: writeAll)
}
