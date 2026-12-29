// `wbuild manifest` writes the SHA-256 of every product, in sha256sum's
// format ("<64 hex digits>  <path>"); `wbuild verify` compares them, e.g. with
// the manifest of a build made on another machine.

struct BuildHashLine: Equatable {
    var hash: String
    var path: String
}

func buildParseManifest(_ bytes: [UInt8], _ name: String) throws(BuildError) -> [BuildHashLine] {
    guard bytes.count <= 4 << 20 else { throw BuildError(message: "\(name): too long") }
    var out: [BuildHashLine] = []
    var seen = Set<String>()
    var number = 0
    for line in bytes.split(separator: 0x0A, omittingEmptySubsequences: false) {
        number += 1
        if line.isEmpty { continue }
        let b = Array(line)
        // Two spaces, or (sha256sum's binary mode) a space and a star.
        guard b.count > 66, b[64] == 0x20, b[65] == 0x20 || b[65] == 0x2A,
              b[0..<64].allSatisfy({ ($0 >= 0x30 && $0 <= 0x39) || ($0 >= 0x61 && $0 <= 0x66) }) else {
            throw BuildError(message: "\(name):\(number): not \"<sha256>  <path>\"")
        }
        let path = String(decoding: b[66...], as: UTF8.self)
        guard path.utf8.first != 0x2F, !path.split(separator: "/").contains("..") else {
            throw BuildError(message: "\(name):\(number): \(path) is outside the tree")
        }
        guard seen.insert(path).inserted else { throw BuildError(message: "\(name):\(number): \(path) is listed twice") }
        out.append(BuildHashLine(hash: String(decoding: b[0..<64], as: UTF8.self), path: path))
    }
    return out
}

func buildManifestText<H: BuildHost>(_ host: H, _ products: [String]) throws(BuildError) -> String {
    var out = ""
    for p in products {
        guard host.isFile(p), let bytes = host.read(p) else { throw BuildError(message: "\(p) isn't built") }
        out += buildHex(SHA256.hash(bytes)) + "  " + p + "\n"
    }
    return out
}

/// Report every difference; true if there are none. A product the manifest
/// doesn't list counts as one. `only`: nothing but the products is compared,
/// whatever else the manifest has.
func buildVerify<H: BuildHost>(_ host: H, _ manifest: [BuildHashLine], products: [String], only: Bool) -> Bool {
    var bad = 0, compared = 0
    let wanted = Set(products)
    for line in manifest {
        if !wanted.contains(line.path) {
            if only { continue }
            // Only --stage1 makes it; without, rootfs.tar has the one that is running.
            if line.path == "build/user/" + buildStage1.name {
                host.say("not compared: \(line.path) (it takes --stage1)")
                continue
            }
        }
        compared += 1
        guard host.isFile(line.path), let bytes = host.read(line.path) else {
            host.say("MISSING: " + line.path)
            bad += 1
            continue
        }
        if buildHex(SHA256.hash(bytes)) != line.hash {
            host.say("DIFFERS: " + line.path)
            bad += 1
        }
    }
    let listed = Set(manifest.map { $0.path })
    for p in products where !listed.contains(p) {
        host.say("NOT IN THE MANIFEST: " + p)
        compared += 1
        bad += 1
    }
    host.say(bad == 0 ? "verify: \(compared) files are identical" : "verify: \(bad) of \(compared) files are not the same")
    return bad == 0
}
