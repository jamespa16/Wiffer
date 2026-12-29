// wld: the host driver for lib/wld (SELF_HOST_ROADMAP SH3), over libc. The
// command line is wld_command.swift's, which /bin/wld shares. build.sh builds
// it (build/tools/wld) and links WIFFER_LINKER=wld builds with it.

/// nil if it isn't there or can't be read to its end.
private func wldHostRead(_ path: String) -> [UInt8]? {
    guard let f = fopen(path, "rb") else { return nil }
    defer { fclose(f) }
    var out: [UInt8] = []
    var buf = [UInt8](repeating: 0, count: 1 << 20)
    while true {
        let n = buf.withUnsafeMutableBytes { fread($0.baseAddress, 1, 1 << 20, f) }
        if n <= 0 { break }
        out.append(contentsOf: buf[0..<n])
    }
    return ferror(f) == 0 ? out : nil
}

private func wldHostWrite(_ path: String, _ bytes: [UInt8]) -> Bool {
    guard let f = fopen(path, "wb") else { return false }
    let n = bytes.withUnsafeBytes { fwrite($0.baseAddress, 1, bytes.count, f) }
    let closed = fclose(f) == 0
    _ = chmod(path, 0o755)
    return closed && n == bytes.count
}

@_cdecl("main")
func wldMain(_ argc: Int32, _ argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> Int32 {
    var args: [String] = []
    for i in 1..<max(1, Int(argc)) {
        if let p = argv[i] { args.append(String(cString: p)) }
    }
    return wldCommand(args, read: wldHostRead, write: wldHostWrite)
}
