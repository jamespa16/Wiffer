// `wbuild install` on the kernel's own FAT32, on a disk that loses power: cut
// after every single sector write of an install, an entry of the boot menu
// must still boot a kernel known to work with its own rootfs, and running the
// command again must finish the job.

/// A disk in memory whose power goes after a number of sector writes.
final class BuildCutDisk: BlockDevice {
    /// What reads see, and what has surely reached the disk (up to the last flush).
    var sectors: [UInt64: [UInt8]] = [:]
    private var durable: [UInt64: [UInt8]] = [:]
    private var pending: [(UInt64, [UInt8])] = []
    var writesLeft = Int.max

    init(_ sectors: [UInt64: [UInt8]] = [:]) {
        self.sectors = sectors
        durable = sectors
        super.init(name: "cut", sectorCount: 69_632) // just over FAT32's minimum
    }

    override func readSectors(_ lba: UInt64, count: Int, into buf: UnsafeMutableRawBufferPointer) throws(BlockError) {
        for s in 0..<count {
            let data = sectors[lba + UInt64(s)]
            for i in 0..<sectorSize { buf[s * sectorSize + i] = data?[i] ?? 0 }
        }
    }

    override func writeSectors(_ lba: UInt64, count: Int, from buf: UnsafeRawBufferPointer) throws(BlockError) {
        for s in 0..<count {
            guard writesLeft > 0 else { throw .io }
            writesLeft -= 1
            let data = Array(buf[(s * sectorSize)..<((s + 1) * sectorSize)])
            sectors[lba + UInt64(s)] = data
            pending.append((lba + UInt64(s), data))
        }
    }

    override func flush() throws(BlockError) {
        guard writesLeft > 0 else { throw .io }
        durable = sectors
        pending = []
    }

    /// The disk after the cut, if it wrote in any order it liked since the last flush.
    func shuffled(_ rng: inout TestRandom) -> [UInt64: [UInt8]] {
        var out = durable
        for (lba, data) in pending where rng.below(2) == 0 { out[lba] = data }
        return out
    }
}

/// /boot is a FAT32 volume, everything else is a tree in memory.
final class BuildBootHost: BuildHost {
    var volume: FATVolume
    var files: [String: [UInt8]] = [:]
    var booted: BuildBootPair?
    var text = ""
    /// Bytes it says are free, if not the truth.
    var room: Int?

    init(_ volume: FATVolume) { self.volume = volume }

    private func onBoot(_ path: String) -> [String]? {
        path == "/boot" ? [] : path.hasPrefix("/boot/") ? path.dropFirst(6).split(separator: "/").map { String($0) } : nil
    }

    var bootDirectory: String? { "/boot" }
    func stat(_ path: String) -> BuildStat? {
        guard let at = onBoot(path) else { return files[path].map { BuildStat(kind: .file, size: $0.count) } }
        guard let name = at.last else { return BuildStat(kind: .directory, size: 0) }
        guard let e = (try? volume.list(Array(at.dropLast())))?.first(where: { fatNamesMatch($0.name, name) }) else { return nil }
        return BuildStat(kind: e.isDirectory ? .directory : .file, size: e.size)
    }
    func read(_ path: String) -> [UInt8]? {
        if let at = onBoot(path) { return try? volume.read(at) }
        return files[path]
    }
    /// As a program's open and close do it: an empty file, then its contents.
    func write(_ path: String, _ bytes: [UInt8]) -> Bool {
        guard let at = onBoot(path) else { files[path] = bytes; return true }
        if stat(path) == nil, (try? volume.write(at, [])) == nil { return false }
        return (try? volume.write(at, bytes)) != nil
    }
    func removeFile(_ path: String) -> Bool {
        guard let at = onBoot(path) else { files[path] = nil; return true }
        return (try? volume.remove(at)) != nil
    }
    func rename(_ from: String, _ to: String) -> Bool {
        guard let a = onBoot(from), let b = onBoot(to) else { return false }
        return (try? volume.rename(a, to: b)) != nil
    }
    func sync() -> Bool { (try? volume.sync()) != nil }
    func freeSpace(_ path: String) -> Int? { room ?? volume.freeClusters * volume.clusterSize }
    func running() -> BuildBootPair? { booted }

    func linkStat(_ path: String) -> BuildLinkStat? { nil }
    func list(_ path: String) -> [String]? { nil }
    func makeDirectory(_ path: String) -> Bool { false }
    func spawn(_ argv: [String], stdout: String, stderr: String) -> Int? { nil }
    func waitAny() -> BuildExit? { nil }
    func milliseconds() -> Int { 0 }
    func output(_ bytes: [UInt8]) { text += String(decoding: bytes, as: UTF8.self) }
    func errorOutput(_ bytes: [UInt8]) { text += String(decoding: bytes, as: UTF8.self) }
    func upstream(versions: Bool) -> BuildUpstream? { nil }

    func said(_ s: String) -> Bool { buildFind(s, in: text.utf8) != nil }
    func command(_ words: [String]) -> Bool {
        text = ""
        var o = BuildOptions(toolset: .swallow)
        guard (try? o.parse(words)) != nil else { return false }
        return buildMain(self, o) == 0
    }
}

/// A small ELF kernel; `mark` tells one from another.
func buildTestKernel(_ mark: UInt8, size: Int = 1300) -> [UInt8] {
    var b = [UInt8](repeating: mark, count: size)
    func put(_ at: Int, _ n: Int, _ v: UInt64) { for i in 0..<n { b[at + i] = UInt8(truncatingIfNeeded: v >> UInt64(8 * i)) } }
    for i in 0..<120 { b[i] = 0 }
    for (i, x) in [0x7F, 0x45, 0x4C, 0x46, 2, 1, 1].enumerated() { b[i] = UInt8(x) }
    put(16, 2, 2); put(18, 2, 62); put(20, 4, 1)
    put(24, 8, 0xFFFF_FFFF_8000_0100) // entry
    put(32, 8, 64) // program headers
    put(52, 2, 64); put(54, 2, 56); put(56, 2, 1)
    put(64, 4, 1); put(68, 4, 5) // PT_LOAD, r-x
    put(80, 8, 0xFFFF_FFFF_8000_0000)
    put(96, 8, UInt64(size)); put(104, 8, UInt64(size) + 4096)
    return b
}

func buildTestRootfs(_ mark: UInt8) -> [UInt8] {
    let body = [UInt8](repeating: mark, count: 700)
    guard let dir = try? buildTarHeader("etc/", size: 0, mode: 0o755), let head = try? buildTarHeader("etc/mark", size: 700, mode: 0o644) else { return [] }
    return dir + head + body + [UInt8](repeating: 0, count: 1024 - 700 + 1024)
}

/// Build number `mark`.
struct BuildTestPair {
    var kernel: [UInt8]
    var rootfs: [UInt8]
    var pair: BuildBootPair
    init(_ mark: UInt8) {
        kernel = buildTestKernel(mark)
        rootfs = buildTestRootfs(mark)
        pair = BuildBootPair(kernel: buildBootFile(kernel), rootfs: buildBootFile(rootfs))
    }
}

let buildTestMenu = "/wiffer\n path: boot():/kernel.elf\n/wiffer-previous\n path: boot():/kernel.elf.prev\n module_path: boot():/rootfs.tar.prev\n"

/// A formatted disk with these files at /boot.
func buildBootDisk(_ files: [(String, [UInt8])]) -> [UInt64: [UInt8]] {
    let d = BuildCutDisk()
    guard (try? FATVolume.format(d, label: "BOOT")) != nil, let v = try? FATVolume.mount(d), (try? v.mkdir(["limine"])) != nil,
          (try? v.write(["limine", "limine.conf"], Array(buildTestMenu.utf8))) != nil else { return [:] }
    for (name, bytes) in files where (try? v.write([name], bytes)) == nil { return [:] }
    try? v.sync()
    return d.sectors
}

func buildInstallTests(_ t: Tests) {
    let a = BuildTestPair(0xA1), b = BuildTestPair(0xB2), c = BuildTestPair(0xC3), p = BuildTestPair(0x99)
    func pairFiles(_ x: BuildTestPair, _ suffix: String = "") -> [(String, [UInt8])] {
        [("kernel.elf" + suffix, x.kernel), ("rootfs.tar" + suffix, x.rootfs)]
    }
    func host(_ sectors: [UInt64: [UInt8]], building: BuildTestPair? = nil, booted: BuildTestPair? = nil) -> (BuildBootHost, BuildCutDisk)? {
        let d = BuildCutDisk(sectors)
        guard let v = try? FATVolume.mount(d) else { return nil }
        let h = BuildBootHost(v)
        if let building { h.files["build/kernel.elf"] = building.kernel; h.files["build/rootfs.tar"] = building.rootfs }
        h.booted = booted?.pair
        return (h, d)
    }
    /// What a menu entry finds: a whole pair of one build, nothing it could
    /// start (a file is missing or the kernel is empty: Limine refuses), or a
    /// mixture.
    enum Entry: Equatable { case boots(BuildBootPair), fails, mixed }
    let builds = [a.pair, b.pair, c.pair, p.pair]
    func entry(_ h: BuildBootHost, _ suffix: String = "") -> Entry {
        guard let k = h.read("/boot/kernel.elf" + suffix), let r = h.read("/boot/rootfs.tar" + suffix), !k.isEmpty else { return .fails }
        let found = BuildBootPair(kernel: buildBootFile(k), rootfs: buildBootFile(r))
        return builds.contains(found) ? .boots(found) : .mixed
    }
    func names(_ h: BuildBootHost) -> [String] {
        ((try? h.volume.list([])) ?? []).map { $0.name }.sorted { buildPrecedes($0, $1) }
    }
    let whole = ["kernel.elf", "kernel.elf.prev", "limine", "rootfs.tar", "rootfs.tar.prev"]

    t.section("install: what is checked")
    t.check(buildKernelProblem(a.kernel) == nil, "a kernel", buildKernelProblem(a.kernel) ?? "")
    if let real = t.readFileIfPresent("build/kernel.elf") { t.check(buildKernelProblem(real) == nil, "the real kernel", buildKernelProblem(real) ?? "") }
    if let real = t.readFileIfPresent("build/rootfs.tar") { t.check(buildArchiveProblem(real) == nil, "the real rootfs", buildArchiveProblem(real) ?? "") }
    if let real = t.readFileIfPresent("build/user/hello") {
        t.equal(buildKernelProblem(real) ?? "", "not a kernel (linked at the wrong address)", "a program isn't a kernel")
    }
    func changed(_ at: Int, _ value: UInt8) -> [UInt8] { var k = a.kernel; k[at] = value; return k }
    for (what, k) in [("empty", []), ("text", Array("hello".utf8)), ("cut short", Array(a.kernel.dropLast())), ("32 bits", changed(4, 1)),
                      ("arm64", changed(18, 183)), ("an object file", changed(16, 1)), ("no headers", changed(56, 0)),
                      ("headers outside", changed(33, 0xFF)), ("no code at the entry", changed(68, 4)), ("no segment", changed(64, 2)),
                      ("entry outside", changed(26, 1)), ("file size over memory size", changed(105, 1))] {
        t.check(buildKernelProblem(k) != nil, "a bad kernel: \(what)")
    }
    t.check(buildArchiveProblem(a.rootfs) == nil, "an archive", buildArchiveProblem(a.rootfs) ?? "")
    var damaged = a.rootfs
    damaged[600] ^= 1
    for (what, r) in [("empty", []), ("only the end", [UInt8](repeating: 0, count: 1024)), ("cut in a file", Array(a.rootfs.prefix(1600))),
                      ("no end", Array(a.rootfs.prefix(2048))), ("text", [UInt8](repeating: 0x41, count: 1024)), ("damaged", damaged)] {
        t.check(buildArchiveProblem(r) != nil, "a bad archive: \(what)")
    }
    t.fuzz("kernels", seeds: [a.kernel], iterations: 5000) { _ = buildKernelProblem($0) }
    t.fuzz("archives", seeds: [a.rootfs, buildTestRootfs(1)], iterations: 5000) { _ = buildArchiveProblem($0) }

    t.section("install: refusals")
    let disk = buildBootDisk(pairFiles(a) + pairFiles(p, ".prev"))
    func refused(_ want: String, _ label: String, words: [String] = ["install"], on sectors: [UInt64: [UInt8]]? = nil, _ change: (BuildBootHost) -> Void) {
        guard let (h, d) = host(sectors ?? disk, building: b, booted: a) else { return t.check(false, label) }
        change(h)
        let written = d.sectorsWritten
        t.check(!h.command(words) && h.said(want), label, h.text)
        t.check(d.sectorsWritten == written, "\(label): nothing is written")
    }
    refused("build/kernel.elf: not built", "no kernel") { $0.files["build/kernel.elf"] = nil }
    refused("build/rootfs.tar: not built", "no rootfs") { $0.files["build/rootfs.tar"] = nil }
    refused("build/kernel.elf: a segment is outside", "a kernel cut short") { $0.files["build/kernel.elf"]?.removeLast() }
    refused("build/rootfs.tar: the archive is cut", "a rootfs cut short") { $0.files["build/rootfs.tar"] = Array(b.rootfs.prefix(1536)) }
    func manifest(_ x: BuildTestPair, _ y: BuildTestPair) -> [UInt8] {
        Array("\(x.pair.kernel.hash)  build/kernel.elf\n\(y.pair.rootfs.hash)  build/rootfs.tar\n".utf8)
    }
    refused("build/rootfs.tar isn't the file build/manifest.sha256 describes", "not the manifest's") { $0.files["build/manifest.sha256"] = manifest(b, a) }
    refused("build/kernel.elf isn't in build/manifest.sha256", "not in the manifest") { $0.files["build/manifest.sha256"] = [] }
    refused("/boot is too small", "no room at all") { $0.room = 0 }
    refused("/boot is too small", "no room for the copy") { $0.room = b.kernel.count + b.rootfs.count + 2 * 65536 }
    refused("can't read /boot/limine/limine.conf", "no menu", on: buildBootDisk([])) { _ = $0.removeFile("/boot/limine/limine.conf") }
    refused("has no entry that boots kernel.elf.prev", "a menu with one entry") { _ = $0.write("/boot/limine/limine.conf", Array("/wiffer\n".utf8)) }
    refused("no whole previous pair", "nothing to go back to", words: ["install", "--previous"], on: buildBootDisk(pairFiles(a))) { _ in }
    refused("no whole previous pair", "half a pair to go back to", words: ["install", "--previous"]) { _ = $0.removeFile("/boot/rootfs.tar.prev") }
    let memory = buildSmallTree()
    var o = BuildOptions(toolset: .swallow)
    o.words = ["install"]
    t.check(buildMain(memory, o) == 1 && buildFind("inside Wiffer", in: memory.errors.utf8) != nil, "the build host doesn't install", memory.errors)
    var other = BuildOptions(toolset: .swallow)
    t.check((try? other.parse(["verify", "--previous"])) == nil, "--previous only goes with install")

    t.section("install: which pair is kept")
    /// Install `building` over (installed, previous) with `booted` running.
    func kept(_ installed: BuildTestPair?, _ previous: BuildTestPair?, booted: BuildTestPair?, _ building: BuildTestPair,
              want: BuildTestPair?, says: String, _ label: String) {
        let files = (installed.map { pairFiles($0) } ?? []) + (previous.map { pairFiles($0, ".prev") } ?? [])
        guard let (h, _) = host(buildBootDisk(files), building: building, booted: booted) else { return t.check(false, label) }
        h.files["build/manifest.sha256"] = manifest(building, building)
        t.check(h.command(["install"]) && h.said(says), label, h.text)
        t.check(entry(h) == .boots(building.pair) && entry(h, ".prev") == (want.map { .boots($0.pair) } ?? .fails), "\(label): the pairs", h.text)
        t.check(h.volume.check().isEmpty, "\(label): fsck")
    }
    kept(a, nil, booted: a, b, want: a, says: "installed kernel \(b.pair.kernel.hash.prefix(12))", "a first install keeps the running pair")
    kept(a, p, booted: a, b, want: a, says: "boots what was installed until now", "the running pair replaces the one before it")
    kept(b, a, booted: a, c, want: a, says: "isn't known to boot. It is replaced for good", "a second install without a reboot keeps the running pair")
    kept(b, a, booted: b, c, want: b, says: "boots what was installed until now", "a second install after a reboot keeps that")
    kept(b, a, booted: p, c, want: a, says: "which isn't running either", "neither pair is running")
    kept(b, a, booted: nil, c, want: a, says: "isn't known to boot", "the running system is unknown")
    kept(a, nil, booted: nil, b, want: a, says: "the installed one isn't known to boot", "an unknown pair is better than none")
    kept(nil, a, booted: a, b, want: a, says: "as before", "half a pair installed")
    kept(nil, nil, booted: nil, b, want: nil, says: "until this ends, no entry boots", "an empty partition")
    kept(a, a, booted: a, b, want: a, says: "installed", "both pairs the same")
    kept(b, a, booted: a, b, want: a, says: "is installed already", "the same build twice")

    t.section("install: power cuts")
    /// Cut `words` after every sector write. `good`: what is known to boot
    /// before (one of them must be bootable after); `ends`: what the entries
    /// boot when it's done, also after a second try.
    func cuts(_ words: [String], _ installed: BuildTestPair?, _ previous: BuildTestPair?, booted: BuildTestPair, _ building: BuildTestPair,
              good: [BuildTestPair], ends: (BuildTestPair, BuildTestPair), leftovers: Bool = false, _ label: String) {
        var files = (installed.map { pairFiles($0) } ?? []) + (previous.map { pairFiles($0, ".prev") } ?? [])
        if leftovers { files += [("kernel.new", p.kernel), ("rootfs.new", c.rootfs), ("rootfs.old", a.rootfs)] }
        let start = buildBootDisk(files)
        guard let (probe, probeDisk) = host(start, building: building, booted: booted) else { return t.check(false, label) }
        let done: [Entry] = [.boots(ends.0.pair), .boots(ends.1.pair)]
        t.check(probe.command(words) && [entry(probe), entry(probe, ".prev")] == done && names(probe) == whole, "\(label): uncut", probe.text)
        let writes = Int(probeDisk.sectorsWritten)
        t.check(writes > 30, "\(label): writes something", "\(writes)")
        var rng = TestRandom(seed: 0x12)
        var states: [String: Int] = [:]
        for shuffle in [false, true] {
            for cut in 0..<writes {
                guard let (h, d) = host(start, building: building, booted: booted) else { return t.check(false, label) }
                d.writesLeft = cut
                _ = h.command(words)
                let at = "\(label): cut after \(cut) of \(writes)" + (shuffle ? ", in any order" : "")
                guard let (after, _) = host(shuffle ? d.shuffled(&rng) : d.sectors, building: building) else { t.check(false, "\(at): mounts"); continue }
                let now = [entry(after), entry(after, ".prev")]
                guard let boots = good.first(where: { now.contains(.boots($0.pair)) }), !now.contains(.mixed) else {
                    t.check(false, "\(at): a known pair boots, and no mixture", h.text)
                    continue
                }
                if shuffle { continue } // (The kernel's FAT32 counts on ordered writes for the rest.)
                states[now[0] == .fails ? "previous" : now[1] == .fails ? "wiffer" : "both", default: 0] += 1
                let problems = after.volume.check().filter { !$0.hasPrefix("lost clusters") && !$0.hasPrefix("FSInfo free count") }
                t.check(problems.isEmpty, "\(at): fsck", problems.first ?? "")
                // Boot what still boots, and do it again.
                after.booted = boots.pair
                let again = after.command(words)
                let ended = [entry(after), entry(after, ".prev")]
                // (Cut at the very end, a second exchange goes back.)
                let ok = again && (ended == done || words.count > 1 && now == done && ended == done.reversed())
                t.check(ok && names(after) == whole, "\(at): the next try", after.text)
            }
        }
        t.check(states["previous", default: 0] > 0 && states["both", default: 0] > 0, "\(label): cut in every state")
        print("  \(label): \(writes) writes; bootable after a cut: wiffer \(states["wiffer", default: 0]), "
              + "wiffer-previous \(states["previous", default: 0]), both \(states["both", default: 0])")
    }
    cuts(["install"], a, p, booted: a, b, good: [a], ends: (b, a), "install")
    cuts(["install"], a, nil, booted: a, b, good: [a], ends: (b, a), "the first install")
    cuts(["install"], b, a, booted: a, c, good: [a], ends: (c, a), "install again without a reboot")
    cuts(["install"], a, p, booted: a, b, good: [a], ends: (b, a), leftovers: true, "install after an earlier cut")
    cuts(["install", "--previous"], b, a, booted: a, c, good: [a], ends: (a, b), "back to the previous pair")
    cuts(["install", "--previous"], b, a, booted: b, c, good: [a, b], ends: (a, b), "back while the installed one runs")

    t.section("install: there and back")
    if let (h, _) = host(buildBootDisk(pairFiles(a)), building: b, booted: a) {
        t.check(h.command(["install"]) && h.command(["install", "--previous"]) && h.said("which isn't known to boot")
                && entry(h) == .boots(a.pair) && entry(h, ".prev") == .boots(b.pair), "back", h.text)
        t.check(h.command(["install", "--previous"]) && entry(h) == .boots(b.pair) && entry(h, ".prev") == .boots(a.pair), "and forth", h.text)
        t.check(names(h) == whole && h.volume.check().isEmpty, "nothing left over")
    }
}
