// The manifests, in exactly build.sh's order: which sources and flags a
// user program is compiled from. The files are untrusted input: size limits,
// no way out of the tree, and an error instead of a loop on circular DEPS.

enum BuildLimit {
    static let manifestBytes = 64 << 10
    static let words = 4096
    static let libs = 1024
    static let sources = 65536
    /// Children at once (the kernel's maxChildren).
    static let jobs = 64
}

struct BuildProgram {
    var name: String
    /// user/<name>, or buildStage1's
    var directory: String
    /// The libs it uses, dependencies first.
    var libs: [String]
    var sources: [String]
    /// lib/<l>/FLAGS of its libs, and the files they came from.
    var flags: [String]
    var flagFiles: [String]
}

/// A manifest's words, as an unquoted $(cat file) splits them. Wildcards are
/// left alone (BuildTree.expand); control characters, quotes, backslashes and
/// bytes that aren't UTF-8 are refused: they'd never be meant.
func buildWords(_ bytes: [UInt8], _ path: String) throws(BuildError) -> [String] {
    guard bytes.count <= BuildLimit.manifestBytes else { throw BuildError(message: "\(path): too long") }
    var words: [String] = []
    var start = 0
    for i in 0...bytes.count {
        let b: UInt8 = i < bytes.count ? bytes[i] : 0x0A
        if b == 0x20 || b == 0x09 || b == 0x0A {
            if i > start {
                let word = String(decoding: bytes[start..<i], as: UTF8.self)
                guard word.utf8.elementsEqual(bytes[start..<i]) else { throw BuildError(message: "\(path): not UTF-8") }
                guard words.count < BuildLimit.words else { throw BuildError(message: "\(path): too many words") }
                words.append(word)
            }
            start = i + 1
        } else if b < 0x20 || b == 0x7F || b == 0x22 || b == 0x27 || b == 0x5C {
            throw BuildError(message: "\(path): unexpected character 0x\(buildHex([b]))")
        }
    }
    return words
}

/// Whether the `[` at `at` begins a set we know, and where its `]` is: bytes and ranges, after a
/// `!` those that don't match. No classes ([:alpha:]), no `]` or `[` among the members.
private func buildSetEnd(_ p: [UInt8], _ at: Int) -> Int? {
    let from = at + 1 < p.count && p[at + 1] == 0x21 ? at + 2 : at + 1
    var i = from
    while i < p.count && p[i] != 0x5D {
        if p[i] == 0x5B || p[i] == 0x2F { return nil }
        i += 1
    }
    return i < p.count && i > from && p[from] != 0x5E ? i : nil
}

/// Every `[` of a pattern begins a set that buildMatches knows.
func buildSetsAreKnown(_ pattern: String) -> Bool {
    let p = Array(pattern.utf8)
    var i = 0
    while i < p.count {
        if p[i] == 0x5B {
            guard let end = buildSetEnd(p, i) else { return false }
            i = end
        }
        i += 1
    }
    return true
}

func buildIsPattern(_ s: some StringProtocol) -> Bool { s.utf8.contains { $0 == 0x2A || $0 == 0x3F || $0 == 0x5B } }

/// `*`, `?` and `[A-Q]`, `[!u]` (one byte, as in the C locale) against a file name.
func buildMatches(_ name: String, _ pattern: String) -> Bool {
    let n = Array(name.utf8), p = Array(pattern.utf8)
    var i = 0, j = 0, star = -1, mark = 0
    while i < n.count {
        if j < p.count && p[j] == 0x2A {
            star = j; mark = i; j += 1
        } else if j < p.count, p[j] == 0x5B, let end = buildSetEnd(p, j) {
            let isNot = p[j + 1] == 0x21
            var k = isNot ? j + 2 : j + 1, isIn = false
            while k < end {
                if k + 2 < end && p[k + 1] == 0x2D {
                    isIn = isIn || n[i] >= p[k] && n[i] <= p[k + 2]
                    k += 3
                } else {
                    isIn = isIn || n[i] == p[k]
                    k += 1
                }
            }
            if isIn != isNot {
                i += 1; j = end + 1
            } else if star >= 0 {
                mark += 1; i = mark; j = star + 1
            } else {
                return false
            }
        } else if j < p.count && (p[j] == 0x3F || p[j] == n[i]) {
            i += 1; j += 1
        } else if star >= 0 {
            mark += 1; i = mark; j = star + 1
        } else {
            return false
        }
    }
    while j < p.count && p[j] == 0x2A { j += 1 }
    return j == p.count
}

/// The source tree, with directory listings and manifests read once.
final class BuildTree<H: BuildHost> {
    let host: H
    private var listings: [String: [String]] = [:]
    private var manifests: [String: [String]] = [:]

    init(_ host: H) { self.host = host }

    private func names(_ directory: String) -> [String] {
        if let l = listings[directory] { return l }
        let l = host.list(directory.isEmpty ? "." : directory) ?? []
        listings[directory] = l
        return l
    }

    /// A manifest's words, or nil if there's no such file.
    func words(_ path: String) throws(BuildError) -> [String]? {
        if let w = manifests[path] { return w }
        guard let s = host.stat(path), s.kind == .file else { return nil }
        guard s.size <= BuildLimit.manifestBytes else { throw BuildError(message: "\(path): too long") }
        guard let bytes = host.read(path) else { throw BuildError(message: "\(path): can't read it") }
        let w = try buildWords(bytes, path)
        manifests[path] = w
        return w
    }

    /// The paths a shell pattern matches, in byte order of the whole path
    /// (as bash sorts them). Hidden names only match a pattern with a dot.
    func glob(_ pattern: String) throws(BuildError) -> [String] {
        var found = [""]
        let parts = pattern.split(separator: "/")
        for (k, part) in parts.enumerated() {
            let wild = buildIsPattern(part)
            var next: [String] = []
            for base in found {
                let prefix = base.isEmpty ? "" : base + "/"
                if !wild {
                    if host.stat(prefix + part) != nil { next.append(prefix + part) }
                    continue
                }
                for name in names(base) {
                    if name.utf8.first == 0x2E && part.utf8.first != 0x2E { continue }
                    guard buildMatches(name, String(part)) else { continue }
                    if k < parts.count - 1 && !host.isDirectory(prefix + name) { continue }
                    guard next.count < BuildLimit.sources else { throw BuildError(message: "\(pattern): too many files") }
                    next.append(prefix + name)
                }
            }
            found = next
        }
        return found.sorted(by: buildPrecedes)
    }

    /// Like glob, but matching nothing is an error.
    func files(_ pattern: String) throws(BuildError) -> [String] {
        let f = try glob(pattern)
        guard !f.isEmpty else { throw BuildError(message: "no such file: \(pattern)") }
        return f
    }

    /// The files a word of a SRCS list names: a path in the tree, or a glob.
    func expand(_ word: String, from list: String) throws(BuildError) -> [String] {
        guard word.utf8.first != 0x2F, !word.split(separator: "/").contains("..") else {
            throw BuildError(message: "\(list): \(word) is outside the tree")
        }
        guard buildSetsAreKnown(word) else { throw BuildError(message: "\(list): \(word): a [...] that isn't a plain set") }
        let f = try glob(word)
        guard !f.isEmpty else { throw BuildError(message: "\(list): no such file: \(word)") }
        // The word itself, not our tidied path: bash keeps `a//b` too.
        return f.count == 1 && !buildIsPattern(word) ? [word] : f
    }

    /// `roots` and everything they need, dependencies first, each once
    /// (build.sh's user_lib_visit, with an explicit stack).
    func libOrder(_ roots: [String], from list: String) throws(BuildError) -> [String] {
        var order: [String] = []
        var state: [String: Bool] = [:] // false: on the stack; true: placed
        var stack: [(lib: String, deps: [String], next: Int)] = []
        func enter(_ lib: String, _ list: String) throws(BuildError) {
            if let placed = state[lib] {
                if placed { return }
                throw BuildError(message: "\(list): \(lib) depends on itself")
            }
            guard !lib.utf8.contains(0x2F), lib != ".", lib != "..", host.isDirectory("lib/" + lib) else {
                throw BuildError(message: "\(list): no such lib: \(lib)")
            }
            guard state.count < BuildLimit.libs else { throw BuildError(message: "\(list): too many libs") }
            state[lib] = false
            stack.append((lib, try words("lib/\(lib)/DEPS") ?? [], 0))
        }
        for root in roots {
            try enter(root, list)
            while let top = stack.last {
                if top.next < top.deps.count {
                    stack[stack.count - 1].next += 1
                    try enter(top.deps[top.next], "lib/\(top.lib)/DEPS")
                } else {
                    order.append(top.lib)
                    state[top.lib] = true
                    stack.removeLast()
                }
            }
        }
        return order
    }

    /// user/*/ with a main.swift, but libwiffer, in the order of the glob
    /// user/*/ (so a-b comes before a: "a-b/" < "a/").
    func programNames() throws(BuildError) -> [String] {
        guard host.isDirectory("user/libwiffer") else {
            throw BuildError(message: "this isn't a Wiffer source tree (no user/libwiffer here)")
        }
        var out: [String] = []
        for name in names("user") where name != "libwiffer" && name.utf8.first != 0x2E {
            if host.isFile("user/\(name)/main.swift") { out.append(name) }
        }
        return out.sorted { buildPrecedes($0 + "/", $1 + "/") }
    }

    /// `directory`: another one than user/<name>.
    func program(_ name: String, in directory: String? = nil) throws(BuildError) -> BuildProgram {
        let dir = directory ?? "user/" + name
        let libs = try libOrder(try words(dir + "/LIBS") ?? [], from: dir + "/LIBS")
        var sources = try files(dir + "/*.swift")
        sources += try files("user/libwiffer/*.swift")
        sources += try files("abi/*.swift")
        sources += try files("heap.swift")
        for l in libs { sources += try glob("lib/\(l)/*.swift") }
        // SRCS and USERSRCS: only what isn't listed already.
        var seen = Set(sources)
        func add(_ list: String) throws(BuildError) {
            for word in try words(list) ?? [] {
                for f in try expand(word, from: list) where seen.insert(f).inserted {
                    guard sources.count < BuildLimit.sources else { throw BuildError(message: "\(list): too many files") }
                    sources.append(f)
                }
            }
        }
        for l in libs {
            try add("lib/\(l)/SRCS")
            try add("lib/\(l)/USERSRCS")
        }
        var flags: [String] = [], flagFiles: [String] = []
        for l in libs {
            guard let w = try words("lib/\(l)/FLAGS") else { continue }
            flags += w
            flagFiles.append("lib/\(l)/FLAGS")
        }
        try add(dir + "/SRCS")
        return BuildProgram(name: name, directory: dir, libs: libs, sources: sources, flags: flags, flagFiles: flagFiles)
    }
}
