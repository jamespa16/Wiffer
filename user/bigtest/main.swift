// /bin/bigtest: what a compiler asks of a machine (SH11). Run by the
// harness's `selfhost` section, `floats` in every run; every kind prints one line ending in "ok".
//   bigtest bss            writes and reads a 128 MiB .bss, sparsely then whole
//   bigtest stack <MiB>    recurses that deep (needs a PT_GNU_STACK that size)
//   bigtest args <n>       runs itself with n arguments; the child checks them
//   bigtest read <file>    reads a file to the end, 64 KiB at a time
//   bigtest floats         Double("2.5"), Float("2.5") and strides (floats.swift)

let blockSize = 64 * 1024

func fail(_ message: String) -> Never {
    print("bigtest: \(message)")
    Process.exit(1)
}

/// The i-th argument of `args`: 5 to 29 bytes that depend on i.
func argument(_ i: Int) -> String {
    "a\(i)-" + String(repeating: "x", count: i * 7 % 25)
}

/// At least 1 KiB of stack per level; the sum proves each frame survived.
@inline(never) func descend(_ level: Int, _ last: Int, _ lowest: inout UInt) -> Int {
    var frame = InlineArray<128, Int>(repeating: level)
    frame[level & 127] &+= 1
    let sum = withUnsafeMutablePointer(to: &frame) { p -> Int in
        lowest = min(lowest, UInt(bitPattern: p))
        return level == last ? 0 : descend(level + 1, last, &lowest)
    }
    return sum &+ frame[level & 127] &- frame[(level + 1) & 127]
}

let args = Process.args
guard args.count >= 2 else { fail("usage: bigtest bss | stack <MiB> | args <n> | read <file> | floats") }
let number = args.count > 2 ? Int(args[2]) ?? -1 : -1

switch args[1] {
case "bss":
    withUnsafeMutableBytes(of: &bigTable) { raw in
        let words = raw.bindMemory(to: Int.self)
        for i in stride(from: 0, to: words.count, by: 1 << 20) {
            if words[i] != 0 { fail(".bss isn't zero at \(i)") }
            words[i] = i + 1
        }
        var sum = 0
        for w in words { sum &+= w }
        print("bss: \(raw.count >> 20) MiB, sum \(sum) ok")
    }
case "stack":
    guard number > 0, number <= 4096 else { fail("bad size") }
    var lowest = UInt.max
    let levels = number << 10
    let sum = descend(1, levels, &lowest)
    let depth = UInt(UserLayout.stackTop) - lowest
    guard sum == levels, depth >= UInt(number) << 20 else { fail("stack: sum \(sum), depth \(depth)") }
    print("stack: \(depth >> 20) MiB deep, \(levels) levels ok")
case "args":
    guard number > 0 else { fail("bad count") }
    var list = ["/bin/bigtest", "check", "\(number)"]
    for i in 0..<number { list.append(argument(i)) }
    do throws(SysError) {
        let pid = try Process.spawn("/bin/bigtest", args: list)
        let status = try Process.waitpid(pid).status
        guard status == 0 else { fail("args: child exited with \(status)") }
    } catch { fail("args: \(errnoMessage(error.errno))") }
case "check": // the child of `args`
    guard args.count == number + 3 else { fail("got \(args.count) arguments") }
    var bytes = 0
    for i in 0..<number {
        guard args[i + 3] == argument(i) else { fail("argument \(i) is '\(args[i + 3])'") }
        bytes += args[i + 3].utf8.count + 1
    }
    print("args: \(number) arguments, \(bytes) bytes ok")
case "read":
    guard args.count == 3 else { fail("read what?") }
    do throws(SysError) {
        let file = try File.open(args[2])
        let size = Int(try file.stat().size)
        let started = Time.now
        var buffer = [UInt64](repeating: 0, count: blockSize / 8)
        var total = 0, marks = 0, hash: UInt64 = 0
        while true {
            let n = buffer.withUnsafeMutableBytes { file.read(into: $0) }
            _ = try checked(n)
            if n == 0 { break }
            // Mostly zeros: note each word that isn't, and where it is.
            for i in 0..<((n + 7) / 8) where buffer[i] != 0 {
                marks += 1
                hash = (hash ^ buffer[i] ^ UInt64(total + 8 * i)) &* 0x100_0000_01B3
            }
            total += n
        }
        file.close()
        guard total == size else { fail("read \(total) of \(size) bytes") }
        print("read: \(total) bytes, \(marks) marks, hash \(hash), \(Time.now - started) ms ok")
    } catch { fail("read: \(errnoMessage(error.errno))") }
case "floats": checkFloats()
default: fail("unknown kind '\(args[1])'")
}
