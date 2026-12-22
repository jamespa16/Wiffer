// Phase 6C1: loading static x86-64 ELF executables into an address space.
//
// Only ET_EXEC, EM_X86_64, 64-bit little-endian, with every PT_LOAD inside
// user space (PML4 slots 1-254) and none both writable and executable (W^X).
// No PT_INTERP or PT_DYNAMIC. Each segment's pages get fresh zeroed frames
// (owned by the space) with the segment's own permissions, and its file
// bytes are copied in through the identity map; the rest is .bss. Two
// segments may not share a page (user/user.ld page-aligns them). The file
// is untrusted: every offset and size is checked before use.
//
// SH11: the file is read as it is loaded (ExecFile), 64 KiB at a time from a
// disk, so it is never in memory twice; .bss pages past the last file byte
// are left to demand faults; PT_GNU_STACK's size is the stack's.

/// Why exec failed.
enum ExecError: Error {
    case notFound
    case notExecutable(StaticString)
    case noMemory
    case tooManyArguments
    /// The disk failed (or the volume is damaged) while it was read.
    case ioError

    var message: String {
        switch self {
        case .notFound: return "no such file"
        case .notExecutable(let why): return "not an executable: \(why)"
        case .noMemory: return "out of memory"
        case .tooManyArguments: return "argument list too long"
        case .ioError: return "I/O error"
        }
    }
}

/// A user memory region: [start, end), page-aligned, with MapProt bits.
/// Absent pages inside one are allocated (zeroed) on first touch.
struct MemoryRegion: Equatable {
    var start: UInt
    var end: UInt
    var prot: UInt64

    /// Page flags for this region's pages.
    var flags: PageFlags { regionFlags(prot) }
}

func regionFlags(_ prot: UInt64) -> PageFlags {
    var f: PageFlags = [.user, .owned]
    if prot & MapProt.write != 0 { f.insert(.write) }
    if prot & MapProt.exec == 0 { f.insert(.noExec) }
    return f
}

/// What the stack's auxv and the entry need.
struct LoadedImage {
    var entry: UInt64 = 0
    var phdr: UInt64 = 0
    var phnum: UInt64 = 0
    /// Bytes of stack to reserve.
    var stackSize = UserLayout.stackSize
    var regions: [MemoryRegion] = []
}

/// SH11: an executable being loaded. A RAM file's bytes are shared with its
/// node (no copy); a mounted one's are read from the disk when asked for,
/// its clusters kept while this is open. Any CPU.
final class ExecFile {
    let size: Int
    private let bytes: [UInt8]
    private var node: FSNode?
    private var disk: FATFile?

    init(_ bytes: [UInt8]) {
        self.bytes = bytes
        size = bytes.count
    }

    /// The file at `path`, or nil. On CPU 0. (Not a failable init: in
    /// Embedded Swift those leak the object when they fail.)
    static func open(_ path: String, cwd: String, in fs: FileSystem = vfs) -> ExecFile? {
        diskOperationLock.acquire()
        defer { diskOperationLock.release() }
        guard let n = try? fs.lookup(path, cwd: cwd), !n.isDirectory else { return nil }
        return ExecFile(n)
    }

    private init(_ n: FSNode) {
        size = n.size
        bytes = n.contents
        if let d = n.disk {
            n.openRead()
            node = n
            disk = FATFile(d.volume, d.extent)
        }
    }

    /// Call when done with it.
    func close() {
        guard let n = node else { return }
        node = nil
        disk = nil
        onCPU0 { n.closeRead() }
    }

    static let pieceBytes = 64 * 1024

    /// Pass the `count` bytes at `offset` to `body`, in order, in pieces with
    /// their distance from `offset`. False if the range isn't in the file, a
    /// read fails or `body` says so.
    func read(_ offset: Int, _ count: Int, _ body: (Int, UnsafeRawBufferPointer) -> Bool) -> Bool {
        guard offset >= 0, count >= 0, offset <= size, count <= size - offset else { return false }
        guard count > 0 else { return true }
        guard let disk else {
            return bytes.withUnsafeBytes { body(0, UnsafeRawBufferPointer(rebasing: $0[offset..<(offset + count)])) }
        }
        var piece = [UInt8](repeating: 0, count: min(count, ExecFile.pieceBytes))
        var done = 0
        while done < count {
            // Pieces end on 64 KiB of the file, for the block cache.
            let n = min(count - done, ExecFile.pieceBytes - (offset + done) % ExecFile.pieceBytes)
            let ok = piece.withUnsafeMutableBytes { buf -> Bool in
                let part = UnsafeMutableRawBufferPointer(rebasing: buf[0..<n])
                let loaded = onCPU0 { () -> Bool in
                    do throws(FATError) { try disk.volume.read(disk, at: offset + done, into: part); return true } catch { return false }
                }
                return loaded && body(done, UnsafeRawBufferPointer(part))
            }
            guard ok else { return false }
            done += n
        }
        return true
    }

    /// `count` bytes at `offset`, or nil.
    func bytes(_ offset: Int, _ count: Int) -> [UInt8]? {
        var out: [UInt8] = []
        guard read(offset, count, { _, piece in out.append(contentsOf: piece); return true }) else { return nil }
        return out
    }
}

/// Little-endian reads; the caller checked `o + size <= b.count`.
@inline(__always) func le(_ b: [UInt8], _ o: Int, _ size: Int) -> UInt64 {
    var v: UInt64 = 0
    for i in (0..<size).reversed() { v = v << 8 | UInt64(b[o + i]) }
    return v
}

let elfMaxFile = 1 << 30
let elfMaxPhnum = 64
let elfGNUStack: UInt64 = 0x6474_E551
/// Segments end below any stack (with its arguments and guard).
let elfImageEnd = UInt(UserLayout.stackTop - UserLayout.maxStackSize - (4 << 20))

/// Map `pages` zeroed, owned frames at `virt` with `flags`. False (with
/// what was mapped left to the space's deinit) when memory runs out: user
/// memory leaves memoryReserveFrames free, and one space owns at most
/// processFrameLimit frames (heap.swift).
func mapZeroed(_ space: AddressSpace, _ virt: UInt, pages: Int, flags: PageFlags) -> Bool {
    guard pages >= 0, space.ownedFrames + space.tableFrames <= processFrameLimit - pages else { return false }
    for i in 0..<pages {
        guard let f = pmm.allocate(count: 1, keeping: memoryReserveFrames) else { return false }
        UnsafeMutableRawPointer(bitPattern: f)!.initializeMemory(as: UInt8.self, repeating: 0, count: frameSize)
        guard space.map(virt + UInt(i) * pageSize, f, flags: flags) else {
            pmm.free(f)
            return false
        }
    }
    return true
}

func loadELF(_ bytes: [UInt8], into space: AddressSpace) throws(ExecError) -> LoadedImage {
    try loadELF(ExecFile(bytes), into: space)
}

func loadELF(_ source: ExecFile, into space: AddressSpace) throws(ExecError) -> LoadedImage {
    guard source.size >= 64, source.size <= elfMaxFile else { throw .notExecutable("bad size") }
    guard let file = source.bytes(0, 64) else { throw .ioError }
    guard file[0] == 0x7F, file[1] == 0x45, file[2] == 0x4C, file[3] == 0x46 else { throw .notExecutable("no ELF magic") }
    guard file[4] == 2, file[5] == 1, file[6] == 1 else { throw .notExecutable("not 64-bit little-endian ELF") }
    guard le(file, 16, 2) == 2 else { throw .notExecutable("not ET_EXEC") }
    guard le(file, 18, 2) == 62 else { throw .notExecutable("not x86-64") }
    let entry = le(file, 24, 8)
    let phoff = le(file, 32, 8)
    let phentsize = le(file, 54, 2)
    let phnum = le(file, 56, 2)
    guard phentsize == 56, phnum >= 1, phnum <= UInt64(elfMaxPhnum),
          phoff <= UInt64(source.size), UInt64(source.size) - phoff >= phnum * 56 else {
        throw .notExecutable("bad program headers")
    }
    guard let headers = source.bytes(Int(phoff), Int(phnum) * 56) else { throw .ioError }
    var image = LoadedImage()
    image.entry = entry
    image.phnum = phnum
    var entryOK = false
    var phdrFromLoad: UInt64 = 0
    for k in 0..<Int(phnum) {
        let h = k * 56
        let type = le(headers, h, 4)
        let flags = le(headers, h + 4, 4)
        let offset = le(headers, h + 8, 8)
        let vaddr = le(headers, h + 16, 8)
        let filesz = le(headers, h + 32, 8)
        let memsz = le(headers, h + 40, 8)
        switch type {
        case 3, 2: throw .notExecutable("dynamically linked") // PT_INTERP, PT_DYNAMIC
        case 6: image.phdr = vaddr // PT_PHDR
        case elfGNUStack: // its flags don't matter: a stack is never executable
            image.stackSize = (min(max(memsz, UserLayout.stackSize), UserLayout.maxStackSize) + UInt64(pageSize) - 1)
                & ~UInt64(pageSize - 1)
        case 1: break // PT_LOAD, below
        default: continue
        }
        guard type == 1, memsz > 0 else { continue }
        guard filesz <= memsz, offset <= UInt64(source.size), UInt64(source.size) - offset >= filesz else {
            throw .notExecutable("segment outside the file")
        }
        guard vaddr <= UInt64(UInt.max) - memsz, isUserRange(UInt(vaddr), UInt(memsz)) else {
            throw .notExecutable("segment outside user space")
        }
        let w = flags & 2 != 0, x = flags & 1 != 0
        guard !(w && x) else { throw .notExecutable("segment both writable and executable") }
        let start = UInt(vaddr) & ~(pageSize - 1)
        let end = (UInt(vaddr + memsz) + pageSize - 1) & ~(pageSize - 1)
        guard end <= elfImageEnd else { throw .notExecutable("segment where the stack goes") }
        guard Int((end - start) / pageSize) <= processFrameLimit else { throw .noMemory }
        for r in image.regions where r.start < end && start < r.end { throw .notExecutable("segments share a page") }
        let prot = MapProt.read | (w ? MapProt.write : 0) | (x ? MapProt.exec : 0)
        if filesz > 0 { // the pages with file bytes; .bss past them comes on demand
            let fileEnd = (UInt(vaddr + filesz) + pageSize - 1) & ~(pageSize - 1)
            guard mapZeroed(space, start, pages: Int((fileEnd - start) / pageSize), flags: regionFlags(prot)) else {
                throw .noMemory
            }
            // (The pages are mapped, so writing them can't fail.)
            guard source.read(Int(offset), Int(filesz), { at, piece in space.write(UInt(vaddr) + UInt(at), piece) }) else {
                throw .ioError
            }
        }
        image.regions.append(MemoryRegion(start: start, end: end, prot: prot))
        if x && entry >= vaddr && entry < vaddr + memsz { entryOK = true }
        if phoff >= offset && phoff - offset < filesz { phdrFromLoad = vaddr + (phoff - offset) }
    }
    guard !image.regions.isEmpty else { throw .notExecutable("nothing to load") }
    guard entryOK else { throw .notExecutable("entry point outside the code") }
    if image.phdr == 0 { image.phdr = phdrFromLoad }
    return image
}

/// Lay out the initial stack (SysV): argc, argv pointers, NULL, an empty
/// envp (NULL), auxv pairs, then the argument strings above. Maps the pages
/// it uses; the rest of the stack region is allocated on demand. Returns
/// the initial rsp (16-byte aligned, pointing at argc). What it wrote is at
/// most 2 MiB of strings and 256 KiB of pointers; `stackRegionFor` allows for it.
func buildInitialStack(_ space: AddressSpace, argv: [String], image: LoadedImage) throws(ExecError) -> UInt64 {
    guard argv.count <= UserLayout.maxArgs else { throw .tooManyArguments }
    var strings: [UInt8] = []
    var offsets: [Int] = []
    offsets.reserveCapacity(argv.count)
    for a in argv {
        offsets.append(strings.count)
        strings.append(contentsOf: a.utf8)
        strings.append(0)
        guard strings.count <= UserLayout.maxArgBytes else { throw .tooManyArguments }
    }
    let top = UInt(UserLayout.stackTop)
    let stringsAt = (top - UInt(strings.count)) & ~15
    var words: [UInt64] = []
    words.reserveCapacity(argv.count + 16)
    words.append(UInt64(argv.count))
    for o in offsets { words.append(UInt64(stringsAt) + UInt64(o)) }
    words.append(0) // argv end
    words.append(0) // envp end
    let aux: [(UInt64, UInt64)] = [(AuxKey.phdr, image.phdr), (AuxKey.phent, 56), (AuxKey.phnum, image.phnum),
                                   (AuxKey.pagesz, UInt64(pageSize)), (AuxKey.entry, image.entry), (AuxKey.null, 0)]
    for (k, v) in aux { words.append(k); words.append(v) }
    let sp = (stringsAt - UInt(words.count * 8)) & ~15
    let first = sp & ~(pageSize - 1)
    guard mapZeroed(space, first, pages: Int((top - first) / pageSize),
                    flags: regionFlags(MapProt.read | MapProt.write)) else { throw .noMemory }
    let ok = words.withUnsafeBytes { space.write(sp, $0) } && strings.withUnsafeBytes { space.write(stringsAt, $0) }
    guard ok else { throw .noMemory }
    return UInt64(sp)
}

/// The stack's region for an initial rsp of `sp`: the image's stack size,
/// plus what the arguments take beyond argBytesInStack.
func stackRegionFor(_ image: LoadedImage, sp: UInt64) -> MemoryRegion {
    let used = UserLayout.stackTop - sp
    let extra = used > UserLayout.argBytesInStack ? used - UserLayout.argBytesInStack : 0
    let size = (image.stackSize + extra + UInt64(pageSize) - 1) & ~UInt64(pageSize - 1)
    return MemoryRegion(start: UInt(UserLayout.stackTop - size), end: UInt(UserLayout.stackTop),
                        prot: MapProt.read | MapProt.write)
}
