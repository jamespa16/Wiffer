// The host's side of what isn't files: see files.swift.

/// A setting from outside of the command line: an environment variable.
func hostSetting(_ name: String) -> String? { getenv(name).map { String(cString: $0) } }

/// Microseconds of processor time, for differences.
func hostMicros() -> Int { Int(clock()) }

/// The most memory so far, in bytes.
func hostPeakMemory() -> Int {
    var u = rusage()
    getrusage(RUSAGE_SELF, &u)
    #if os(Linux)
    return Int(u.ru_maxrss) << 10
    #else
    return Int(u.ru_maxrss)
    #endif
}

/// Messages so far are out, even if the process dies now.
func hostFlush() { fflush(nil) }

private var hostBody: (() -> Void)? = nil

/// Runs `body` with this much stack. The result: how much of it was used, 0 unless `measured`;
/// nil if there is no such stack, and `body` didn't run.
func hostRunWithStack(_ bytes: Int, measured: Bool, _ body: @escaping () -> Void) -> Int? {
    hostBody = body
    defer { hostBody = nil }
    var used = 0
    let status = withUnsafeMutablePointer(to: &used) { host_run_measuring_stack(bytes, { _ in hostBody?(); return nil }, nil, measured ? $0 : nil) }
    return status == 0 ? used : nil
}
