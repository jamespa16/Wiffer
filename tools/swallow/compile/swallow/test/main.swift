// The contract of the driver's system functions (../../../silroute/hostfiles and ../platform.swift):
// run.sh compiles this with each and compares what they say. Arguments: a folder, a file,
// and `nostack` where the stack isn't like Wiffer's.

func sysMain(_ arguments: [String]) {
    let folder = arguments[1], path = arguments[2]
    func hash(_ b: some Sequence<UInt8>, _ from: UInt64 = 5381) -> UInt64 { b.reduce(from) { $0 &* 33 &+ UInt64($1) } }
    print("missing file: \(hostReadFile("/no/such/file") == nil), stream: \(HostStream("/no/such/file") == nil)")
    print("a folder is no file: \(hostReadFile(folder) == nil)")
    if let s = HostStream(folder) {
        var b: [UInt8] = [0]
        let n = b.withUnsafeMutableBytes { s.read(into: $0) }
        print("nor as a stream: \(n == 0 && !s.close())")
    } else { print("nor as a stream: true") }
    let all = hostReadFile(path) ?? []
    print("file: \(all.count) bytes, \(hash(all))")
    if let s = HostStream(path) {
        var b = [UInt8](repeating: 0, count: 1000), n = 0, h: UInt64 = 5381
        while true {
            let k = b.withUnsafeMutableBytes { s.read(into: $0) }
            if k == 0 { break }
            h = hash(b[0 ..< k], h); n += k
        }
        print("stream: \(n) bytes, \(h), \(s.close())")
    }
    print("writes to a folder that isn't there: \(hostWriteFile("/no/such/folder/x", [1]))")
    print("a setting nobody made: \(hostSetting("SWALLOW_NOBODY") == nil)")
    let t = hostMicros(), m = hostPeakMemory()
    print("time and memory go up: \(hostMicros() >= t && t >= 0 && hostPeakMemory() >= m && m >= 0)")
    hostFlush()
    if arguments.count > 3 { return }
    // About 1 KB for a level, 4 MB in all.
    func deep(_ n: Int) -> Int {
        var a = InlineArray<128, Int>(repeating: n)
        a[n & 127] += 1
        return n == 0 ? a[0] : deep(n - 1) + a[n & 63]
    }
    var sum = 0
    let used = hostRunWithStack(8 << 20, measured: true) { sum = deep(4000) }
    print("stack: \(sum), of 8 MB used 4 to 8: \(used.map { $0 >= 4_096_000 && $0 <= 8 << 20 } ?? false)")
    print("not measured: \(hostRunWithStack(8 << 20, measured: false) { sum += 1 } ?? -1), \(sum)")
}

#if HOST
var arguments: [String] = []
for k in 0 ..< Int(CommandLine.argc) { arguments.append(String(cString: CommandLine.unsafeArgv[k]!)) }
sysMain(arguments)
#else
sysMain(Process.args)
#endif
