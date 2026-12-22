// BuildHost for macOS and Linux: the host wbuild's (main.swift) and lib/build's
// tests' (lib/build/TESTSRCS), which subclass it to collect the output.

class WBuildHost: BuildHost {
    func stat(_ path: String) -> BuildStat? {
        var size = 0
        switch wb_stat(path, &size) {
        case 1: return BuildStat(kind: .file, size: size)
        case 2: return BuildStat(kind: .directory, size: 0)
        case 3: return BuildStat(kind: .other, size: 0)
        default: return nil
        }
    }

    func linkStat(_ path: String) -> BuildLinkStat? {
        var target = [CChar](repeating: 0, count: 4096)
        let mode = target.withUnsafeMutableBufferPointer { wb_lstat(path, $0.baseAddress!, $0.count) }
        guard mode >= 0 else { return nil }
        let text = target.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
        return BuildLinkStat(mode: Int(mode), target: text.isEmpty ? nil : text)
    }

    func list(_ path: String) -> [String]? {
        guard let d = wb_opendir(path) else { return nil }
        defer { wb_closedir(d) }
        var out: [String] = []
        while let name = wb_readdir(d) {
            let s = String(cString: name)
            if s != "." && s != ".." { out.append(s) }
        }
        return out
    }

    func read(_ path: String) -> [UInt8]? {
        guard isFile(path), let f = fopen(path, "rb") else { return nil }
        defer { fclose(f) }
        return Self.drain(f)
    }

    func write(_ path: String, _ bytes: [UInt8]) -> Bool {
        guard let f = fopen(path, "wb") else { return false }
        let n = bytes.withUnsafeBytes { fwrite($0.baseAddress, 1, bytes.count, f) }
        return fclose(f) == 0 && n == bytes.count
    }

    func makeDirectory(_ path: String) -> Bool { wb_mkdir(path) == 0 || isDirectory(path) }

    func removeFile(_ path: String) -> Bool { wb_unlink(path) == 0 || stat(path) == nil }

    func spawn(_ argv: [String], stdout: String, stderr: String) -> Int? {
        var c: [UnsafeMutablePointer<CChar>?] = argv.map { strdup($0) }
        c.append(nil)
        defer { for p in c { free(p) } }
        let pid = c.withUnsafeBufferPointer { wb_spawn($0.baseAddress!, stdout, stderr) }
        return pid > 0 ? Int(pid) : nil
    }

    func waitAny() -> BuildExit? {
        var status: Int32 = 0
        let pid = wb_wait(&status)
        return pid > 0 ? BuildExit(token: Int(pid), status: Int(status)) : nil
    }

    func milliseconds() -> Int { wb_millis() }
    func output(_ bytes: [UInt8]) { bytes.withUnsafeBytes { wb_put($0.baseAddress, $0.count, 0) } }
    func errorOutput(_ bytes: [UInt8]) { bytes.withUnsafeBytes { wb_put($0.baseAddress, $0.count, 1) } }

    /// What build.sh finds out at its start, with the same commands.
    func upstream(versions: Bool) -> BuildUpstream? {
        var up = BuildUpstream()
        let info = Self.shell("swiftc -print-target-info -target x86_64-unknown-none-elf")
        guard let resources = Self.field(info, "runtimeResourcePath") else { return nil }
        up.resources = resources
        let own = Self.shell("swiftc -print-target-info")
        if let r = Self.field(own, "runtimeResourcePath"), var triple = Self.field(own, "unversionedTriple") {
            // arm64-apple-macosx -> arm64-apple-macos
            if let vendor = buildFind("-apple-", in: triple.utf8) { triple = String(triple.prefix(vendor)) + "-apple-macos" }
            up.hostEmbedded = r + "/embedded/" + triple
        }
        if let l = Self.environment("LIMINE_SHARE"), !l.isEmpty {
            up.limineShare = l
        } else {
            up.limineShare = Self.shell("""
                if command -v brew >/dev/null; then echo "$(brew --prefix limine)/share/limine"
                else echo "$(dirname "$(dirname "$(readlink -f "$(command -v limine)")")")/share/limine"; fi
                """)
        }
        guard versions else { return up }
        up.versions = Self.shell("for tool in swiftc clang ld.lld; do command -v \"$tool\"; \"$tool\" --version; done")
        up.bsdtar = Self.shell("command -v bsdtar")
        up.xorriso = Self.shell("command -v xorriso")
        up.limine = Self.shell("command -v limine")
        return up
    }

    static func environment(_ name: String) -> String? { getenv(name).map { String(cString: $0) } }

    /// `$(command)`: its output without the newlines at the end.
    static func shell(_ command: String) -> String {
        guard let f = wb_popen(command) else { return "" }
        var out = drain(f)
        _ = wb_pclose(f)
        while out.last == 0x0A { out.removeLast() }
        return String(decoding: out, as: UTF8.self)
    }

    /// The first `"name": "value"` in swiftc's JSON.
    private static func field(_ json: String, _ name: String) -> String? {
        let key = "\"" + name + "\": \""
        guard let at = buildFind(key, in: json.utf8) else { return nil }
        return String(decoding: json.utf8.dropFirst(at + key.utf8.count).prefix { $0 != 0x22 }, as: UTF8.self)
    }

    private static func drain(_ f: UnsafeMutablePointer<FILE>) -> [UInt8] {
        var out: [UInt8] = []
        var buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            let n = buffer.withUnsafeMutableBytes { fread($0.baseAddress, 1, 65536, f) }
            if n <= 0 { return out }
            out.append(contentsOf: buffer[0..<Int(n)])
        }
    }
}
