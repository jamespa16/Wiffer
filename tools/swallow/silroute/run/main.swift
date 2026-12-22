// slwrun: runs a Wiffer /bin program (a static ELF) in lib/codegen's x86-64 interpreter,
// with just enough of the kernel: write, map, exit. It is how silroute's programs are
// compared with swiftc's (answers.sh). The interpreter is stricter than a CPU: undefined
// flags, memory below rsp and misaligned calls are errors. --foreign allows what another
// compiler's code does that ours must not (XMachine.foreign).
//
// What the program writes to fd 1 and 2 goes to stdout, then one line says how it ended.

private let imageBase: UInt64 = 0x100_0000_0000, memorySize = 256 << 20, stackSize = 1 << 20

private func say(_ s: String) { var b = Array(s.utf8); b.append(10); _ = b.withUnsafeBytes { fwrite($0.baseAddress, 1, b.count, slwStdout()) } }

@_cdecl("main")
func slwRunMain(_ argc: Int32, _ argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> Int32 {
    var args: [String] = []
    for k in 1 ..< max(1, Int(argc)) { if let p = argv[k] { args.append(String(cString: p)) } }
    let foreign = args.first == "--foreign"
    if foreign { args.removeFirst() }
    guard let path = args.first, let elf = hostReadFile(path), elf.count > 64 else { print("usage: slwrun [--foreign] <program> [argument...]"); return 2 }
    let m = XMachine(base: imageBase, size: memorySize, stack: stackSize)
    m.foreign = foreign
    guard m.loadELF(elf) else { print("slwrun: not a program"); return 2 }
    var entry: UInt64 = 0
    for k in 0 ..< 8 { entry |= UInt64(elf[24 + k]) << UInt64(8 * k) }

    // argc, argv..., 0, envp's 0, auxv's 0 0; the strings above them.
    var at = imageBase + UInt64(memorySize) - 4096, strings: [UInt64] = []
    for a in args {
        strings.append(at)
        for c in Array(a.utf8) + [0] { m.write(at, 1, UInt64(c)); at += 1 }
    }
    var sp = imageBase + UInt64(memorySize) - 8192
    m.r[4] = sp
    for v in [UInt64(args.count)] + strings + [0, 0, 0, 0] { m.write(sp, 8, v); sp += 8 }

    var next = imageBase + UInt64(memorySize / 4), ended: UInt64? = nil, unknown: [UInt64] = []
    m.onSyscall = { m in
        let a = m.r[7], b = m.r[6], c = m.r[2]
        switch m.r[0] {
        case 0: ended = a; m.stop = .returned
        case 2, 23:
            let (from, n) = m.r[0] == 2 ? (a, b) : (b, c)
            var bytes: [UInt8] = []
            for k in 0 ..< n { bytes.append(UInt8(truncatingIfNeeded: m.read(from &+ k, 1))); if m.stop != .running { return } }
            _ = bytes.withUnsafeBytes { fwrite($0.baseAddress, 1, bytes.count, slwStdout()) }
            m.r[0] = n
        case 3: m.r[0] = 1
        case 10:
            let n = (b + 4095) & ~4095
            if next + n > m.stackLow { m.r[0] = UInt64(bitPattern: -12); return }
            m.r[0] = next; next += n
        case 11, 12: m.r[0] = 0
        default:
            if !unknown.contains(m.r[0]) { unknown.append(m.r[0]) }
            m.r[0] = UInt64(bitPattern: -38)
        }
    }
    m.stop = .running
    let s = m.go(entry, limit: 2_000_000_000)
    for n in unknown { say("[system call \(n) is not known here]") }
    if let ended { say("[exit \(Int64(bitPattern: ended))]"); return 0 }
    switch s {
    case .trapped:
        say("[trap]")
        // Where, and what called it: words on the stack that can be return addresses.
        var where_ = "trap at " + hex64(m.rip) + ", stack:", sp = m.r[4], n = 0
        while sp < imageBase + UInt64(memorySize) - 8192 && n < 12 {
            let w = m.read(sp, 8); sp += 8
            if w > imageBase && w < imageBase + 16 << 20 { where_ += " " + hex64(w); n += 1 }
        }
        var b = Array(where_.utf8); b.append(10)
        _ = b.withUnsafeBytes { fwrite($0.baseAddress, 1, b.count, slwStderr()) }
    case .stepLimit: say("[too long]"); return 1
    case .error(let e): say("[error: \(e)]"); return 1
    default: say("[stopped]"); return 1
    }
    return 0
}
