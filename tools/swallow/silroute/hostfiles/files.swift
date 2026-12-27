// What the tools here need of the system they run on, for the host: this file and system.swift.
// tools/swallow/compile/swallow/platform.swift has the same functions for Wiffer. A file that isn't
// there, or that can't be read to its end, is never a shorter file. (hosttest/harness.swift has
// hostReadFile and hostWriteFile for tests.)

/// A file from front to back; one whose name ends in .zst as `zstd -dc` prints it.
final class HostStream {
    private let file: UnsafeMutablePointer<FILE>, isPacked: Bool

    init?(_ path: String) {
        isPacked = path.hasSuffix(".zst")
        // In quotes, for the shell: a quote ends them, stands for itself, and begins them again.
        let quoted = "'" + path.split(separator: "'", omittingEmptySubsequences: false).joined(separator: "'\\''") + "'"
        guard let f = isPacked ? host_popen("zstd -dc -- " + quoted) : fopen(path, "rb") else { return nil }
        file = f
    }

    /// How many bytes came, 0 at the end. After an error 0, too: `close` says which it was.
    func read(into buffer: UnsafeMutableRawBufferPointer) -> Int { Int(fread(buffer.baseAddress, 1, buffer.count, file)) }

    /// Once, and last: whether nothing went wrong.
    func close() -> Bool {
        let isGood = ferror(file) == 0
        return (isPacked ? host_pclose(file) : fclose(file)) == 0 && isGood
    }
}

func hostReadFile(_ path: String) -> [UInt8]? {
    guard let f = fopen(path, "rb") else { return nil }
    defer { fclose(f) }
    var out: [UInt8] = []
    var buf = [UInt8](repeating: 0, count: 1 << 20)
    while true {
        let n = buf.withUnsafeMutableBytes { fread($0.baseAddress, 1, $0.count, f) }
        if n <= 0 { break }
        out.append(contentsOf: buf[0 ..< n])
    }
    return ferror(f) == 0 ? out : nil
}

func hostWriteFile(_ path: String, _ bytes: [UInt8]) -> Bool {
    guard let f = fopen(path, "wb") else { return false }
    let n = bytes.withUnsafeBytes { fwrite($0.baseAddress, 1, bytes.count, f) }
    return fclose(f) == 0 && n == bytes.count
}
