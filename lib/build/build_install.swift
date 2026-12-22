// `wbuild install`: put build/kernel.elf and build/rootfs.tar on the boot
// partition, keeping the pair that is known to work; `wbuild install
// --previous` makes the kept pair the default again.
//
// Limine boots a kernel with its rootfs, two files that no single write can
// replace together. limine.conf (tools/selfhost/mkimage.py) has two entries:
//
//     wiffer            kernel.elf        rootfs.tar        (the default)
//     wiffer-previous   kernel.elf.prev   rootfs.tar.prev
//
// So one entry's pair stays whole while the other's changes, and an entry
// under change has no kernel until its rootfs is there: it can fail to boot,
// but never boots a kernel with another build's rootfs. Below, A is the
// installed pair, P the previous one, B the new one; "-" is a missing file.
// A power cut leaves the state before or after the step it hits, or the new
// file there but empty (Limine refuses an empty kernel): Wiffer's FAT32 writes
// a file's contents before its entry points to them, and has one operation on
// the disk before it starts the next.
//
//     install                          kernel.elf  rootfs.tar  .prev kernel  .prev rootfs   boots
//     0                                A           A           P             P              both
//     1  write rootfs.new, kernel.new  A           A           P             P              both
//     2  remove kernel.elf.prev        A           A           -             P              wiffer
//     3  remove rootfs.tar.prev        A           A           -             -              wiffer
//     4  write rootfs.tar.prev         A           A           -             A              wiffer
//     5  write kernel.elf.prev         A           A           A             A              both (A)
//     6  remove kernel.elf             -           A           A             A              previous
//     7  remove rootfs.tar             -           -           A             A              previous
//     8  rootfs.new -> rootfs.tar      -           B           A             A              previous
//     9  kernel.new -> kernel.elf      B           B           A             A              both
//
// Steps 2 to 5 are left out when the .prev pair is to be kept: if A never
// booted (the running system is not A), copying it over P would lose the
// last pair known to work. If there is no whole .prev pair, A is kept
// whether it booted or not. Each case is reported.
//
//     install --previous               kernel.elf  rootfs.tar  .prev kernel  .prev rootfs   boots
//     0                                A           A           P             P              both
//     1  write rootfs.new, kernel.new  A           A           P             P              both
//     2  kernel.elf -> kernel.old      -           A           P             P              previous
//     3  rootfs.tar -> rootfs.old      -           -           P             P              previous
//     4  rootfs.new -> rootfs.tar      -           P           P             P              previous
//     5  kernel.new -> kernel.elf      P           P           P             P              both (P)
//     6  remove kernel.elf.prev        P           P           -             P              wiffer
//     7  remove rootfs.tar.prev        P           P           -             -              wiffer
//     8  write rootfs.tar.prev         P           P           -             A              wiffer
//     9  write kernel.elf.prev         P           P           A             A              both
//     10 remove kernel.old, rootfs.old
//
// After a cut, running the command again finishes the job or starts it over.
//
// The .new and .old names fit FAT's 8.3 form, so a rename between them and
// the installed names rewrites one directory sector. A .prev name doesn't
// fit: renaming to one adds a second name and then deletes the first, and a
// cut in between leaves two names for the same clusters. So those files are
// always written, never renamed.

/// The boot partition's directory in Wiffer (BuildHost.bootDirectory).
let buildBootDirectory = "/boot"

struct BuildBootFile: Equatable {
    var size: Int
    /// SHA-256, in hex.
    var hash: String
}

/// A kernel and the rootfs it was built with.
struct BuildBootPair: Equatable {
    var kernel: BuildBootFile
    var rootfs: BuildBootFile

    /// For messages.
    var name: String { "kernel \(kernel.hash.prefix(12)) with rootfs \(rootfs.hash.prefix(12))" }
}

/// The two names of a pair in the boot directory.
struct BuildPairNames {
    var kernel: String
    var rootfs: String

    static let current = BuildPairNames(kernel: "kernel.elf", rootfs: "rootfs.tar")
    static let previous = BuildPairNames(kernel: "kernel.elf.prev", rootfs: "rootfs.tar.prev")
    static let new = BuildPairNames(kernel: "kernel.new", rootfs: "rootfs.new")
    static let old = BuildPairNames(kernel: "kernel.old", rootfs: "rootfs.old")
}

func buildBootFile(_ bytes: [UInt8]) -> BuildBootFile {
    BuildBootFile(size: bytes.count, hash: buildHex(SHA256.hash(bytes)))
}

// MARK: Checks

/// Why `b` can't be a kernel for Limine, or nil. It is only ever run by the
/// bootloader, which has no way back, so be strict.
func buildKernelProblem(_ b: [UInt8]) -> String? {
    func word(_ at: Int, _ n: Int) -> UInt64 {
        var v: UInt64 = 0
        for i in 0..<n { v |= UInt64(b[at + i]) << UInt64(8 * i) }
        return v
    }
    guard b.count >= 64, b[0] == 0x7F, b[1] == 0x45, b[2] == 0x4C, b[3] == 0x46 else { return "not an ELF file" }
    guard b[4] == 2, b[5] == 1, word(18, 2) == 62 else { return "not a little-endian ELF64 for x86-64" }
    guard word(16, 2) == 2 || word(16, 2) == 3 else { return "not an executable" }
    let entry = word(24, 8), table = word(32, 8), count = Int(word(56, 2))
    guard word(54, 2) == 56, count >= 1, count <= 64, table <= UInt64(b.count),
          UInt64(b.count) - table >= UInt64(count * 56) else { return "bad program headers" }
    var loads = 0, entered = false
    for i in 0..<count {
        let h = Int(table) + i * 56
        guard word(h, 4) == 1 else { continue } // PT_LOAD
        let offset = word(h + 8, 8), start = word(h + 16, 8), inFile = word(h + 32, 8), size = word(h + 40, 8)
        guard offset <= UInt64(b.count), inFile <= UInt64(b.count) - offset else { return "a segment is outside the file (cut short?)" }
        guard inFile <= size, size <= 1 << 30 else { return "a segment has a bad size" }
        // Limine wants the image in the top 2 GiB; programs are linked low.
        guard start >= 0xFFFF_FFFF_8000_0000, size <= UInt64.max - start else { return "not a kernel (linked at the wrong address)" }
        loads += 1
        if word(h + 4, 4) & 1 != 0, entry >= start, entry - start < inFile { entered = true }
    }
    guard loads > 0 else { return "nothing to load" }
    return entered ? nil : "the entry point isn't in an executable segment"
}

/// Why `b` isn't a whole ustar archive, or nil.
func buildArchiveProblem(_ b: [UInt8]) -> String? {
    var at = 0, files = 0
    while true {
        guard b.count - at >= buildTarBlock else { return at == 0 ? "not a ustar archive" : "the archive is cut short" }
        let h = b[at..<(at + buildTarBlock)]
        if h.allSatisfy({ $0 == 0 }) { return files > 0 ? nil : "the archive is empty" }
        func octal(_ from: Int, _ width: Int) -> Int? {
            var v = 0, digits = 0
            for x in h[(at + from)..<(at + from + width)] {
                if x >= 0x30 && x <= 0x37 { v = v << 3 | Int(x - 0x30); digits += 1 } // at most 12 digits
                else if digits > 0 && (x == 0 || x == 0x20) { break }
                else if x != 0x20 { return nil }
            }
            return digits > 0 ? v : nil
        }
        guard h[(at + 257)..<(at + 262)].elementsEqual("ustar".utf8) else { return at == 0 ? "not a ustar archive" : "a damaged archive" }
        var sum = 8 * 0x20
        for (i, x) in h.enumerated() where i < 148 || i >= 156 { sum += Int(x) }
        guard octal(148, 8) == sum, let size = octal(124, 12) else { return "a damaged archive" }
        if h[at + 156] == 0x30 || h[at + 156] == 0 { files += 1 }
        let blocks = (size + buildTarBlock - 1) / buildTarBlock
        at += buildTarBlock
        guard blocks <= (b.count - at) / buildTarBlock else { return "the archive is cut short" }
        at += blocks * buildTarBlock
    }
}

// MARK: The installer

struct BuildInstaller<H: BuildHost> {
    let host: H
    let boot: String

    private func path(_ name: String) -> String { boot + "/" + name }
    private func says(_ line: String) { host.say("install: " + line) }

    /// The pair under these names, if both files are there, with something in them.
    private func pair(_ n: BuildPairNames) -> BuildBootPair? {
        guard let (k, r) = contents(n) else { return nil }
        return BuildBootPair(kernel: buildBootFile(k), rootfs: buildBootFile(r))
    }

    private func contents(_ n: BuildPairNames) -> (kernel: [UInt8], rootfs: [UInt8])? {
        guard host.isFile(path(n.kernel)), host.isFile(path(n.rootfs)),
              let k = host.read(path(n.kernel)), let r = host.read(path(n.rootfs)), !k.isEmpty, !r.isEmpty else { return nil }
        return (k, r)
    }

    private func sizes(_ n: BuildPairNames) -> [Int] {
        [host.stat(path(n.kernel))?.size ?? 0, host.stat(path(n.rootfs))?.size ?? 0]
    }

    // One change each, on the disk before the next one starts.

    private func synced(_ what: String) throws(BuildError) {
        guard host.sync() else { throw BuildError(message: "\(what): the disk reports an error") }
    }

    private func remove(_ name: String) throws(BuildError) {
        guard host.stat(path(name)) != nil else { return }
        says("remove \(name)")
        guard host.removeFile(path(name)) else { throw BuildError(message: "can't remove \(path(name))") }
        try synced("remove \(name)")
    }

    private func rename(_ from: String, _ to: String) throws(BuildError) {
        says("\(from) -> \(to)")
        guard host.rename(path(from), path(to)) else { throw BuildError(message: "can't rename \(path(from)) to \(to)") }
        try synced("\(from) -> \(to)")
    }

    private func write(_ name: String, _ bytes: [UInt8]) throws(BuildError) {
        says("write \(name) (\(bytes.count) bytes)")
        guard host.write(path(name), bytes) else { throw BuildError(message: "can't write \(path(name))") }
        try synced("write \(name)")
        guard host.read(path(name)) == bytes else { throw BuildError(message: "\(path(name)) doesn't read back as written") }
    }

    /// A pair under two names: the rootfs first, so that whoever finds the
    /// kernel finds its rootfs too.
    private func write(_ n: BuildPairNames, _ kernel: [UInt8], _ rootfs: [UInt8]) throws(BuildError) {
        try write(n.rootfs, rootfs)
        try write(n.kernel, kernel)
    }

    /// And its opposite.
    private func remove(_ n: BuildPairNames) throws(BuildError) {
        try remove(n.kernel)
        try remove(n.rootfs)
    }

    private func rename(_ a: BuildPairNames, _ b: BuildPairNames) throws(BuildError) {
        try rename(a.rootfs, b.rootfs)
        try rename(a.kernel, b.kernel)
    }

    /// `needed` bytes on top of what is there, after `freed` more are free.
    private func space(_ needed: [Int], freed: [Int] = []) throws(BuildError) {
        guard let free = host.freeSpace(boot) else { throw BuildError(message: "can't tell how much room \(boot) has") }
        // Whole clusters: at most 64 KiB each. Freed files count for less.
        var want = 0, have = free
        for n in needed { want += n + 65536 }
        for n in freed { have += n }
        if want > have {
            throw BuildError(message: "\(boot) is too small: \((want + 1 << 20 - 1) >> 20) MiB needed, \(have >> 20) MiB free")
        }
    }

    /// Both entries must be in the boot menu, or a cut could leave nothing to choose.
    private func checkMenu() throws(BuildError) {
        guard host.isDirectory(boot) else {
            throw BuildError(message: "no boot partition at \(boot) (./run.sh --selfhost has one)")
        }
        let conf = path("limine/limine.conf")
        guard host.isFile(conf), let bytes = host.read(conf), bytes.count <= 1 << 20 else { throw BuildError(message: "can't read \(conf)") }
        for n in [BuildPairNames.previous.kernel, BuildPairNames.previous.rootfs] where buildFind(n, in: bytes) == nil {
            throw BuildError(message: "\(conf) has no entry that boots \(n) (tools/selfhost/mkimage.py writes one)")
        }
    }

    /// What is about to be installed: the files of the build, checked.
    private func product(_ path: String, _ manifest: [BuildHashLine]?, _ problem: ([UInt8]) -> String?) throws(BuildError)
        -> (bytes: [UInt8], file: BuildBootFile) {
        guard host.isFile(path), let bytes = host.read(path) else { throw BuildError(message: "\(path): not built") }
        if let p = problem(bytes) { throw BuildError(message: "\(path): \(p)") }
        let file = buildBootFile(bytes)
        if let manifest {
            guard let line = manifest.first(where: { $0.path == path }) else {
                throw BuildError(message: "\(path) isn't in build/manifest.sha256 (`wbuild manifest` writes it)")
            }
            guard line.hash == file.hash else {
                throw BuildError(message: "\(path) isn't the file build/manifest.sha256 describes (`wbuild manifest` writes it anew)")
            }
        }
        return (bytes, file)
    }

    func install() throws(BuildError) {
        let manifestPath = "build/manifest.sha256"
        var manifest: [BuildHashLine]? = nil
        if host.stat(manifestPath) != nil {
            guard let bytes = host.read(manifestPath) else { throw BuildError(message: "can't read \(manifestPath)") }
            manifest = try buildParseManifest(bytes, manifestPath)
        }
        let kernel = try product("build/kernel.elf", manifest, buildKernelProblem)
        let rootfs = try product("build/rootfs.tar", manifest, buildArchiveProblem)
        let new = BuildBootPair(kernel: kernel.file, rootfs: rootfs.file)
        try checkMenu()

        let current = pair(.current), previous = pair(.previous), running = host.running()
        if current == new {
            try remove(.new)
            try remove(.old)
            says("\(new.name) is installed already")
            return
        }

        // Which pair does `wiffer-previous` boot from now on?
        var keep = false
        var note = "`wiffer-previous` boots what was installed until now (\(current?.name ?? "nothing"))"
        if let current {
            if let previous, running != current {
                keep = true
                if previous != current {
                    says("the installed \(current.name) isn't the running system, so it isn't known to boot. It is replaced for "
                         + "good, and `wiffer-previous` stays \(previous.name)"
                         + (running == previous ? ", which is running" : ", which isn't running either"))
                }
                note = "`wiffer-previous` boots \(previous.name), as before"
            } else if previous == current {
                keep = true
            } else if running != current {
                says("no whole previous pair, and the installed one isn't known to boot; it is kept as `wiffer-previous`")
            }
        } else if let previous {
            keep = true
            note = "`wiffer-previous` boots \(previous.name), as before"
        } else {
            keep = true
            says("nothing whole is installed: until this ends, no entry boots")
            note = "there is no `wiffer-previous`: it needs an install over a whole pair"
        }

        try remove(.new)
        try remove(.old)
        try space([kernel.bytes.count, rootfs.bytes.count])
        if !keep, let current {
            try space([kernel.bytes.count, rootfs.bytes.count, current.kernel.size, current.rootfs.size], freed: sizes(.previous))
        }
        try write(.new, kernel.bytes, rootfs.bytes)
        if !keep {
            guard let (k, r) = contents(.current) else { throw BuildError(message: "can't read the installed pair again") }
            try remove(.previous)
            try write(.previous, k, r)
        }
        try remove(.current)
        try rename(.new, .current)
        says("installed \(new.name); `reboot` starts it")
        says(note)
    }

    /// Exchange the two pairs.
    func swap() throws(BuildError) {
        try checkMenu()
        let current = pair(.current)
        guard let previous = pair(.previous) else {
            // A cut in steps 6 to 9: the pair for it is still set aside.
            guard let current, let (k, r) = contents(.old) else { throw BuildError(message: "no whole previous pair in \(boot)") }
            return try finish(current, k, r)
        }
        if let current, current == previous {
            if let (k, r) = contents(.old) { return try finish(current, k, r) } // a cut after step 5
            says("both entries boot \(previous.name) already")
            return
        }
        // A cut in steps 2 to 4 left the installed kernel, and maybe its
        // rootfs, set aside; go on from there.
        let resuming = current == nil && host.stat(path(BuildPairNames.current.kernel)) == nil && host.isFile(path(BuildPairNames.old.kernel))
        if !resuming {
            try remove(.old)
        } else if host.stat(path(BuildPairNames.old.rootfs)) == nil, host.isFile(path(BuildPairNames.current.rootfs)) {
            try rename(BuildPairNames.current.rootfs, BuildPairNames.old.rootfs)
        }
        try remove(.new)
        try space([previous.kernel.size, previous.rootfs.size])
        guard let (k, r) = contents(.previous) else { throw BuildError(message: "can't read the previous pair again") }
        try write(.new, k, r)
        if current != nil {
            try rename(BuildPairNames.current.kernel, BuildPairNames.old.kernel)
            try rename(BuildPairNames.current.rootfs, BuildPairNames.old.rootfs)
        }
        try remove(.current)
        try rename(.new, .current)
        if let (k, r) = contents(.old) { return try finish(previous, k, r) }
        says("installed \(previous.name) again; `reboot` starts it")
        says("nothing whole was installed before, so `wiffer-previous` boots the same")
    }

    /// Steps 6 to 10: the pair set aside, read already, becomes the previous one.
    private func finish(_ installed: BuildBootPair, _ kernel: [UInt8], _ rootfs: [UInt8]) throws(BuildError) {
        let old = BuildBootPair(kernel: buildBootFile(kernel), rootfs: buildBootFile(rootfs))
        try space([kernel.count, rootfs.count], freed: sizes(.previous))
        try remove(.previous)
        try write(.previous, kernel, rootfs)
        try remove(.old)
        says("installed \(installed.name) again; `reboot` starts it")
        says("`wiffer-previous` boots \(old.name)" + (old == host.running() ? "" : ", which isn't known to boot"))
    }
}

func buildInstall<H: BuildHost>(_ host: H, previous: Bool) throws(BuildError) -> Bool {
    guard let boot = host.bootDirectory else {
        throw BuildError(message: "install works inside Wiffer; on the build host, tools/selfhost/mkimage.py puts build/ on the disk")
    }
    let installer = BuildInstaller(host: host, boot: boot)
    if previous { try installer.swap() } else { try installer.install() }
    return true
}
