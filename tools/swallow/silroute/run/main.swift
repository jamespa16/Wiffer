// slwrun: runs a Wiffer /bin program (a static ELF) in lib/codegen's x86-64 interpreter,
// with just enough of the kernel: write, map, exit. It is how silroute's programs are
// compared with swiftc's (answers.sh). The interpreter is stricter than a CPU: undefined
// flags, memory below rsp and misaligned calls are errors. --foreign allows what another
// compiler's code does that ours must not (XMachine.foreign).
//
// What the program writes to fd 1 and 2 goes to stdout, then one line says how it ended.
//
// --linux: a static Linux program instead (tools/swallow/embedded), linked at 0x400000. Its
// fds 1 and 2 are ours, and so is its exit status; 132 is a trap (SIGILL's), 1 with a
// message on stderr whatever the interpreter can't do.

private let memorySize = 256 << 20, stackSize = 1 << 20

private func say(_ s: String, _ to: UnsafeMutablePointer<FILE>? = slwStdout()) { var b = Array(s.utf8); b.append(10); _ = b.withUnsafeBytes { fwrite($0.baseAddress, 1, b.count, to) } }

@_cdecl("main")
func slwRunMain(_ argc: Int32, _ argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> Int32 {
    var args: [String] = []
    for k in 1 ..< max(1, Int(argc)) { if let p = argv[k] { args.append(String(cString: p)) } }
    var foreign = false, linux = false
    while let a = args.first, a == "--foreign" || a == "--linux" { if a == "--linux" { linux = true } else { foreign = true }; args.removeFirst() }
    let imageBase: UInt64 = linux ? 0x400000 : 0x100_0000_0000
    guard let path = args.first, let elf = hostReadFile(path), elf.count > 64 else { print("usage: slwrun [--linux] [--foreign] <program> [argument...]"); return 2 }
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
    /// What is written to an fd.
    func output(_ m: XMachine, _ fd: UInt64, _ from: UInt64, _ n: UInt64) {
        var bytes: [UInt8] = []
        for k in 0 ..< n { bytes.append(UInt8(truncatingIfNeeded: m.read(from &+ k, 1))); if m.stop != .running { return } }
        _ = bytes.withUnsafeBytes { fwrite($0.baseAddress, 1, bytes.count, linux && fd == 2 ? slwStderr() : slwStdout()) }
        m.r[0] = n
    }
    func map(_ m: XMachine, _ length: UInt64) {
        if length > UInt64(memorySize) || next + (length + 4095) & ~4095 > m.stackLow { m.r[0] = UInt64(bitPattern: -12); return }
        m.r[0] = next; next += (length + 4095) & ~4095
    }
    var random: UInt64 = 0x9e37_79b9_7f4a_7c15
    if linux { m.onSyscall = { m in
        let a = m.r[7], b = m.r[6], c = m.r[2]
        switch m.r[0] {
        case 1: output(m, a, b, c)
        case 9: map(m, b)
        case 11: m.r[0] = 0
        case 60, 231: ended = a & 0xff; m.stop = .returned
        case 318:
            for k in 0 ..< min(b, 1 << 20) {
                random ^= random << 13; random ^= random >> 7; random ^= random << 17
                m.write(a &+ k, 1, random >> 32 & 0xff)
                if m.stop != .running { return }
            }
            m.r[0] = min(b, 1 << 20)
        default:
            if !unknown.contains(m.r[0]) { unknown.append(m.r[0]) }
            m.r[0] = UInt64(bitPattern: -38)
        }
    } } else { m.onSyscall = { m in
        let a = m.r[7], b = m.r[6], c = m.r[2]
        switch m.r[0] {
        case 0: ended = a; m.stop = .returned
        case 2: output(m, 1, a, b)
        case 23: output(m, a, b, c)
        case 3: m.r[0] = 1
        case 10: map(m, b)
        case 11, 12: m.r[0] = 0
        default:
            if !unknown.contains(m.r[0]) { unknown.append(m.r[0]) }
            m.r[0] = UInt64(bitPattern: -38)
        }
    } }
    m.stop = .running
    let s = m.go(entry, limit: 2_000_000_000)
    for n in unknown { say("[system call \(n) is not known here]", linux ? slwStderr() : slwStdout()) }
    if linux, let ended { return Int32(ended) }
    if let ended { say("[exit \(Int64(bitPattern: ended))]"); return 0 }
    switch s {
    case .trapped:
        if !linux { say("[trap]") }
        // Where, and what called it: words on the stack that can be return addresses.
        var where_ = "trap at " + hex64(m.rip) + ", stack:", sp = m.r[4], n = 0
        while sp < imageBase + UInt64(memorySize) - 8192 && n < 12 {
            let w = m.read(sp, 8); sp += 8
            if w > imageBase && w < imageBase + 16 << 20 { where_ += " " + hex64(w); n += 1 }
        }
        var b = Array(where_.utf8); b.append(10)
        _ = b.withUnsafeBytes { fwrite($0.baseAddress, 1, b.count, slwStderr()) }
        if linux { return 132 }
    case .stepLimit: say("[too long]", linux ? slwStderr() : slwStdout()); return 1
    case .error(let e): say("[error: \(e)]", linux ? slwStderr() : slwStdout()); return 1
    default: say("[stopped]"); return 1
    }
    return 0
}
