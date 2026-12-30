// The ustar writer for rootfs.tar. The same files give the same bytes on any
// machine: entries in byte order, every time 0, owner root, permissions by
// kind (0755 for directories and bin/, 0644 for the rest) and no names from
// the host. ustar.swift (the kernel) and tar(1) read it.

/// A file or directory tree and where it goes in the archive ("." the root).
struct BuildTarPart {
    var name: String
    var path: String
}

struct BuildTarEntry {
    /// No leading slash; directories end in one.
    var name: String
    /// The file to read (unused for a directory).
    var path = ""

    var isDirectory: Bool { name.utf8.last == 0x2F }
}

let buildTarBlock = 512

/// A 512-byte header. Throws if the name can't be split into ustar's
/// prefix (155 bytes) and name (100).
func buildTarHeader(_ name: String, size: Int, mode: Int) throws(BuildError) -> [UInt8] {
    let bytes = Array(name.utf8)
    var split = 0 // bytes in the prefix; a slash follows it
    if bytes.count > 100 {
        // The shortest prefix whose rest fits; the rest can't be empty.
        guard let cut = bytes.indices.first(where: {
            bytes[$0] == 0x2F && $0 > 0 && bytes.count - $0 - 1 <= 100 && $0 + 1 < bytes.count
        }), cut <= 155 else {
            throw BuildError(message: "\(name): too long for a ustar archive")
        }
        split = cut
    }
    guard !bytes.isEmpty, !bytes.contains(0) else { throw BuildError(message: "bad file name in an archive") }
    guard size >= 0, size < 1 << 33 else { throw BuildError(message: "\(name): too big for a ustar archive") }

    var h = [UInt8](repeating: 0, count: buildTarBlock)
    func put(_ at: Int, _ b: ArraySlice<UInt8>) { for (i, x) in b.enumerated() { h[at + i] = x } }
    /// `width` - 1 octal digits and a NUL.
    func octal(_ at: Int, _ width: Int, _ value: Int) {
        var v = value
        for i in stride(from: width - 2, through: 0, by: -1) { h[at + i] = 0x30 + UInt8(v & 7); v >>= 3 }
    }
    put(0, bytes[(split == 0 ? 0 : split + 1)...])
    octal(100, 8, mode)
    octal(108, 8, 0) // uid
    octal(116, 8, 0) // gid
    octal(124, 12, size)
    octal(136, 12, 0) // mtime
    h[156] = bytes[bytes.count - 1] == 0x2F ? 0x35 : 0x30
    put(257, Array("ustar\u{0}00".utf8)[...])
    put(265, Array("root".utf8)[...])
    put(297, Array("root".utf8)[...])
    octal(329, 8, 0) // device numbers
    octal(337, 8, 0)
    put(345, bytes[0..<split])
    var sum = 8 * 0x20 // the checksum field counts as spaces
    for b in h { sum += Int(b) }
    octal(148, 7, sum) // six digits, NUL, space
    h[155] = 0x20
    return h
}

/// Everything the parts name, in the archive's order: byte order of the full
/// names, so a directory ("a/") comes before what's in it ("a/b").
func buildTarEntries<H: BuildHost>(_ host: H, _ parts: [BuildTarPart]) throws(BuildError) -> [BuildTarEntry] {
    var entries: [String: String] = [:]
    func addDirectories(above name: String) {
        var at = name
        while let up = buildParent(at) { entries[up + "/"] = ""; at = up }
    }
    for part in parts {
        let root = buildNormalPath(part.path), base = buildNormalPath(part.name)
        guard base.utf8.first != 0x2F, !base.split(separator: "/").contains("..") else {
            throw BuildError(message: "\(part.name): outside the archive")
        }
        guard host.stat(root) != nil else { throw BuildError(message: "no such file: \(part.path)") }
        var bad: String? = nil
        buildWalk(host, root) { path in
            let rest = path == root ? "" : root == "." ? path : String(path.dropFirst(root.count + (root == "/" ? 0 : 1)))
            let name = base == "." ? rest : rest.isEmpty ? base : base + "/" + rest
            // Finder's and tar's droppings, wherever they are.
            let last = name.split(separator: "/").last ?? ""
            if last == ".DS_Store" || last.hasPrefix("._") { return }
            switch host.stat(path)?.kind {
            case .directory?: if !name.isEmpty { entries[name + "/"] = "" }
            case .file?:
                if name.isEmpty { bad = path } else { entries[name] = path }
            default: bad = path
            }
            addDirectories(above: name)
        }
        if let bad { throw BuildError(message: "\(bad): can't be archived") }
    }
    return entries.map { BuildTarEntry(name: $0.key, path: $0.value) }.sorted { buildPrecedes($0.name, $1.name) }
}

/// The whole archive, with tar's two zero blocks at the end.
func buildTar<H: BuildHost>(_ host: H, _ parts: [BuildTarPart]) throws(BuildError) -> [UInt8] {
    var out: [UInt8] = []
    for e in try buildTarEntries(host, parts) {
        if e.isDirectory {
            out += try buildTarHeader(e.name, size: 0, mode: 0o755)
            continue
        }
        guard let bytes = host.read(e.path) else { throw BuildError(message: "can't read \(e.path)") }
        out += try buildTarHeader(e.name, size: bytes.count, mode: e.name.hasPrefix("bin/") ? 0o755 : 0o644)
        out += bytes
        let over = bytes.count % buildTarBlock
        if over != 0 { out += [UInt8](repeating: 0, count: buildTarBlock - over) }
    }
    out += [UInt8](repeating: 0, count: 2 * buildTarBlock)
    return out
}
