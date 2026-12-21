// lib/wld: a static ELF64 x86-64 linker (SELF_HOST_ROADMAP SH3).
//
//   var o = WLDOptions()
//   o.script = try wldParseScript(scriptBytes)    // nil: a default layout
//   o.gcSections = true
//   o.noSIMDSymbols = ["kernel_main", "*kernelEntry*"]
//   let out = try wldLink([WLDInput(name: "a.o", bytes: ...), ...], o)
//   out.bytes          // the executable
//   out.symbols["x"]   // global symbol addresses
//   out.warnings
//
// What it does: objects and ar archives (members pulled in for undefined
// symbols), COMDAT groups, global/weak/common resolution, --gc-sections,
// the linker-script subset in wld_script.swift (orphan sections go after
// the last output section of the same kind), the R_X86_64_* relocations
// clang and swiftc emit for static code (GOTPCRELX relaxed to lea/call/jmp,
// a .got for the rest), __start_/__stop_ symbols, PT_GNU_STACK (with
// `stackSize`), the undefined-symbol check and the no-SIMD check on entry
// points. No shared objects, no TLS, no dynamic relocations.

struct WLDInput {
    var name: String
    var bytes: [UInt8]
    init(name: String, bytes: [UInt8]) { self.name = name; self.bytes = bytes }
}

struct WLDOptions {
    var script: WLDScript? = nil
    /// Overrides the script's ENTRY.
    var entry: String? = nil
    var gcSections = false
    var maxPageSize: UInt64 = 0x1000
    /// -z stack-size: emit PT_GNU_STACK with this p_memsz.
    var stackSize: UInt64? = nil
    /// Glob patterns of functions that must contain no SIMD instructions
    /// (the kernel's pre-SSE entry points). An exact name that matches no
    /// symbol is an error.
    var noSIMDSymbols: [String] = []
    /// Base address of the default layout (no script).
    var defaultBase: UInt64 = 0x200000
    /// Write .symtab/.strtab.
    var emitSymbols = true
    init() {}
}

struct WLDOutSectionInfo {
    var name: String
    var address: UInt64
    var size: UInt64
    var offset: UInt64
    var flags: UInt64
    var nobits: Bool
}

struct WLDSegmentInfo {
    var type: UInt32
    var flags: UInt32
    var offset: UInt64
    var vaddr: UInt64
    var filesz: UInt64
    var memsz: UInt64
    var align: UInt64
}

struct WLDOutput {
    var bytes: [UInt8] = []
    var entry: UInt64 = 0
    var sections: [WLDOutSectionInfo] = []
    var segments: [WLDSegmentInfo] = []
    /// Defined global symbols (and linker-defined ones) and their values.
    var symbols: [String: UInt64] = [:]
    var warnings: [String] = []
    var gotEntries = 0
    var relaxedGOT = 0
}

func wldLink(_ inputs: [WLDInput], _ options: WLDOptions) throws(WLDError) -> WLDOutput {
    let l = WLDLinker(options)
    return try l.run(inputs)
}

// MARK: Internal state

private struct WLDGlobal {
    var name: String
    /// -1 undefined, -2 linker-defined (value), else object index.
    var obj: Int = -1
    var sym: Int = 0
    var weakDef = false
    var strongRef = false
    var isCommon = false
    var commonSize: UInt64 = 0
    var commonAlign: UInt64 = 1
    var value: UInt64 = 0
    /// First object that referenced it (for messages).
    var refBy = -1
    var gotIndex = -1
}

private final class WLDLoaded {
    let obj: WLDObject
    var symGlobal: [Int32]
    var live: [Bool]
    var discarded: [Bool]
    var outSec: [Int32]
    var outOff: [UInt64]
    var relas: [[WLDRela]?]
    var localGot: [Int: Int] = [:]
    init(_ o: WLDObject) {
        obj = o
        symGlobal = [Int32](repeating: -1, count: o.symbols.count)
        live = [Bool](repeating: false, count: o.sections.count)
        discarded = [Bool](repeating: false, count: o.sections.count)
        outSec = [Int32](repeating: -1, count: o.sections.count)
        outOff = [UInt64](repeating: 0, count: o.sections.count)
        relas = [[WLDRela]?](repeating: nil, count: o.sections.count)
    }
}

private enum WLDOutItem {
    case input(Int, Int)             // object, section
    case assign(String, WLDExpr)
}

private struct WLDOutSection {
    var name: String
    var address: WLDExpr?
    var alignExpr: WLDExpr?
    var phdrNames: [String]
    var items: [WLDOutItem] = []
    var flags: UInt64 = 0
    var align: UInt64 = 1
    var nobits = true
    var hasInputs = false
    var addr: UInt64 = 0
    var size: UInt64 = 0
    var fileOff: UInt64 = 0
    var segment = -1
    var shndx: UInt32 = 0
}

private enum WLDLayoutItem {
    case assign(String, WLDExpr, provide: Bool)
    case section(Int)
}

private final class WLDLinker {
    let opt: WLDOptions
    var script: WLDScript
    var objs: [WLDLoaded] = []
    var globals: [WLDGlobal] = []
    var globalIndex: [String: Int] = [:]
    var groups: Set<String> = []
    var warnings: [String] = []
    var internalObj = -1
    var gotSection = -1           // section index in the internal object
    var gotCount = 0
    var relaxed = 0
    var outs: [WLDOutSection] = []
    var layout: [WLDLayoutItem] = []
    var discardSpecs: [WLDInputSpec] = []
    var scriptSymbols: [String: UInt64] = [:]
    var gotAddr: UInt64 = 0
    var needGOTSymbol = false

    init(_ o: WLDOptions) {
        opt = o
        script = o.script ?? WLDLinker.defaultScript(o)
    }

    static func defaultScript(_ o: WLDOptions) -> WLDScript {
        var s = WLDScript()
        s.entry = "_start"
        s.hasSections = true
        s.phdrs = [WLDPhdr(name: "text", type: WLDELF.ptLoad, flags: 5),
                   WLDPhdr(name: "rodata", type: WLDELF.ptLoad, flags: 4),
                   WLDPhdr(name: "data", type: WLDELF.ptLoad, flags: 6),
                   WLDPhdr(name: "stack", type: WLDELF.ptGNUStack, flags: 6)]
        let page = WLDExpr(ops: [.constant("MAXPAGESIZE"), .call("ALIGN", 1)])
        func out(_ n: String, _ pats: [String], _ ph: [String]) -> WLDCommand {
            .output(WLDOutputDesc(name: n, address: nil, align: nil,
                                  items: [.input(WLDInputSpec(keep: false, filePattern: "*", sectionPatterns: pats))],
                                  phdrs: ph))
        }
        s.commands = [
            .assign(".", .number(o.defaultBase), provide: false),
            out(".text", [".text", ".text.*"], ["text"]),
            .assign(".", page, provide: false),
            out(".rodata", [".rodata", ".rodata.*"], ["rodata"]),
            .assign(".", page, provide: false),
            out(".data", [".data", ".data.*", ".data.rel.ro", ".data.rel.ro.*", ".got", ".got.*"], ["data"]),
            out(".bss", [".bss", ".bss.*", "COMMON"], []),
            out("/DISCARD/", [".eh_frame*", ".note", ".note.*", ".comment"], []),
        ]
        return s
    }

    func run(_ inputs: [WLDInput]) throws(WLDError) -> WLDOutput {
        try load(inputs)
        try makeCommons()
        defineLinkerSymbols()
        try markLive()
        try scanGOT()
        try checkUndefined()
        try buildOutputSections()
        try assignAddresses()
        return try write()
    }

    // MARK: Loading and resolution

    func load(_ inputs: [WLDInput]) throws(WLDError) {
        var lazy: [WLDObject] = []
        for input in inputs {
            if wldIsArchive(input.bytes) {
                for m in try wldParseArchive(name: input.name, bytes: input.bytes) {
                    lazy.append(try wldParseObject(name: m.name, bytes: m.bytes))
                }
            } else {
                try add(try wldParseObject(name: input.name, bytes: input.bytes))
            }
        }
        guard !lazy.isEmpty else { return }
        var lazyIndex: [String: Int] = [:]
        for (k, o) in lazy.enumerated() {
            for s in o.symbols.dropFirst(o.firstGlobal) where s.binding != WLDELF.stbLocal && !s.isUndefined && !s.isCommon {
                if lazyIndex[s.name] == nil { lazyIndex[s.name] = k }
            }
        }
        var loaded = [Bool](repeating: false, count: lazy.count)
        var g = 0
        while g < globals.count {
            if globals[g].obj == -1 && !globals[g].isCommon && globals[g].strongRef,
               let k = lazyIndex[globals[g].name], !loaded[k] {
                loaded[k] = true
                try add(lazy[k])
            }
            g += 1
        }
    }

    func globalFor(_ name: String) -> Int {
        if let g = globalIndex[name] { return g }
        globals.append(WLDGlobal(name: name))
        globalIndex[name] = globals.count - 1
        return globals.count - 1
    }

    func add(_ o: WLDObject) throws(WLDError) {
        guard objs.count < 1 << 20 else { throw WLDError("too many input objects") }
        let L = WLDLoaded(o)
        let oi = objs.count
        objs.append(L)
        for grp in o.groups {
            if groups.contains(grp.signature) {
                for m in grp.members { L.discarded[m] = true }
            } else {
                groups.insert(grp.signature)
            }
        }
        for (i, s) in o.sections.enumerated() where s.flags & WLDELF.shfExclude != 0 { L.discarded[i] = true }
        for i in 0..<o.symbols.count {
            let s = o.symbols[i]
            if s.binding == WLDELF.stbLocal { continue }
            guard s.binding == WLDELF.stbGlobal || s.binding == WLDELF.stbWeak else {
                throw WLDError("\(o.name): symbol \(s.name): unsupported binding \(s.binding)")
            }
            if s.name.isEmpty { continue }
            if s.type == WLDELF.sttTLS { throw WLDError("\(o.name): \(s.name): TLS is not supported") }
            let g = globalFor(s.name)
            L.symGlobal[i] = Int32(g)
            let weak = s.binding == WLDELF.stbWeak
            var defined = !s.isUndefined
            if defined && !s.isCommon && s.shndx != WLDELF.shnAbs && L.discarded[Int(s.shndx)] { defined = false }
            if !defined {
                if !weak { globals[g].strongRef = true }
                if globals[g].refBy < 0 { globals[g].refBy = oi }
                continue
            }
            if s.isCommon {
                if globals[g].obj >= 0 || globals[g].obj == -2 { continue }   // a definition wins
                globals[g].isCommon = true
                globals[g].commonSize = max(globals[g].commonSize, s.size)
                let a = max(s.value, 1)
                guard a & (a - 1) == 0, a <= 1 << 32 else { throw WLDError("\(o.name): \(s.name): bad common alignment") }
                globals[g].commonAlign = max(globals[g].commonAlign, a)
                continue
            }
            if globals[g].obj >= 0 {
                if globals[g].weakDef && !weak {
                    globals[g].obj = oi; globals[g].sym = i; globals[g].weakDef = false
                } else if !globals[g].weakDef && !weak {
                    throw WLDError("duplicate symbol: \(s.name)\n>>> defined in \(objs[globals[g].obj].obj.name)\n>>> defined in \(o.name)")
                }
                continue
            }
            globals[g].obj = oi
            globals[g].sym = i
            globals[g].weakDef = weak
            globals[g].isCommon = false
        }
    }

    /// The internal object: COMMON symbols and the .got.
    func internalObject() -> WLDLoaded {
        if internalObj >= 0 { return objs[internalObj] }
        let o = WLDObject(name: "<internal>", bytes: [])
        o.symbols.append(WLDInputSymbol(name: "", value: 0, size: 0, info: 0, other: 0, shndx: 0))
        o.sections.append(WLDInputSection(name: "", type: 0, flags: 0, offset: 0, size: 0, align: 1,
                                          link: 0, info: 0, entsize: 0))
        o.firstGlobal = 1
        internalObj = objs.count
        objs.append(WLDLoaded(o))
        return objs[internalObj]
    }

    func addInternalSection(_ s: WLDInputSection) -> Int {
        let L = internalObject()
        L.obj.sections.append(s)
        L.live.append(false)
        L.discarded.append(false)
        L.outSec.append(-1)
        L.outOff.append(0)
        L.relas.append(nil)
        return L.obj.sections.count - 1
    }

    func makeCommons() throws(WLDError) {
        for g in 0..<globals.count where globals[g].isCommon && globals[g].obj == -1 {
            let sec = addInternalSection(WLDInputSection(name: "COMMON", type: WLDELF.shtNobits,
                                                         flags: WLDELF.shfAlloc | WLDELF.shfWrite, offset: 0,
                                                         size: globals[g].commonSize, align: globals[g].commonAlign,
                                                         link: 0, info: 0, entsize: 0))
            let L = objs[internalObj]
            L.obj.symbols.append(WLDInputSymbol(name: globals[g].name, value: 0, size: globals[g].commonSize,
                                                info: WLDELF.stbGlobal << 4 | WLDELF.sttObject, other: 0,
                                                shndx: UInt32(sec)))
            L.symGlobal.append(Int32(g))
            globals[g].obj = internalObj
            globals[g].sym = L.obj.symbols.count - 1
        }
    }

    /// __start_X / __stop_X, _GLOBAL_OFFSET_TABLE_, and script symbols.
    func defineLinkerSymbols() {
        for g in 0..<globals.count where globals[g].obj == -1 {
            let n = globals[g].name
            if n.hasPrefix("__start_") || n.hasPrefix("__stop_") || n == "_GLOBAL_OFFSET_TABLE_" {
                globals[g].obj = -2
                if n == "_GLOBAL_OFFSET_TABLE_" { needGOTSymbol = true }
            }
        }
        func define(_ name: String, provide: Bool) {
            if name == "." { return }
            if let g = globalIndex[name] {
                if globals[g].obj == -1 { globals[g].obj = -2; globals[g].isCommon = false }
                else if !provide && globals[g].obj >= 0 { globals[g].obj = -2 }   // the script overrides
            } else if !provide {
                let g = globalFor(name)
                globals[g].obj = -2
            }
        }
        for c in script.commands {
            switch c {
            case .assign(let n, _, let p): define(n, provide: p)
            case .output(let d):
                for it in d.items { if case .assign(let n, _) = it { define(n, provide: false) } }
            }
        }
    }

    // MARK: Liveness

    func isLayoutSection(_ s: WLDInputSection) -> Bool {
        guard s.flags & WLDELF.shfAlloc != 0 else { return false }
        switch s.type {
        case WLDELF.shtGroup, WLDELF.shtRela, WLDELF.shtRel, WLDELF.shtSymtab, WLDELF.shtStrtab,
             WLDELF.shtSymtabShndx, WLDELF.shtNull: return false
        default: return true
        }
    }

    func relocs(_ o: Int, _ s: Int) throws(WLDError) -> [WLDRela] {
        if let r = objs[o].relas[s] { return r }
        let r = try objs[o].obj.relocations(for: s)
        objs[o].relas[s] = r
        return r
    }

    /// (object, section) defining symbol `si` of object `o`, if in a section.
    func definingSection(_ o: Int, _ si: Int) -> (Int, Int)? {
        let L = objs[o]
        let g = L.symGlobal[si]
        if g >= 0 {
            let G = globals[Int(g)]
            guard G.obj >= 0 else { return nil }
            let s = objs[G.obj].obj.symbols[G.sym]
            if s.isUndefined || s.isCommon || s.shndx == WLDELF.shnAbs { return nil }
            return (G.obj, Int(s.shndx))
        }
        let s = L.obj.symbols[si]
        if s.isUndefined || s.isCommon || s.shndx == WLDELF.shnAbs { return nil }
        return (o, Int(s.shndx))
    }

    func matches(_ spec: WLDInputSpec, _ o: Int, _ s: Int) -> Bool {
        let name = objs[o].obj.sections[s].name
        if spec.filePattern != "*" && !wldGlob(spec.filePattern, objs[o].obj.name) { return false }
        for p in spec.sectionPatterns where wldGlob(p, name) { return true }
        return false
    }

    func markLive() throws(WLDError) {
        // Which sections /DISCARD/ takes (they are never live).
        for c in script.commands {
            if case .output(let d) = c, d.name == "/DISCARD/" {
                for it in d.items { if case .input(let spec) = it { discardSpecs.append(spec) } }
            }
        }
        for o in 0..<objs.count {
            let L = objs[o]
            for s in 0..<L.obj.sections.count where !L.discarded[s] && isLayoutSection(L.obj.sections[s]) {
                for spec in discardSpecs where matches(spec, o, s) { L.discarded[s] = true; break }
            }
        }
        var work: [(Int, Int)] = []
        func mark(_ o: Int, _ s: Int) {
            let L = objs[o]
            guard s > 0, s < L.live.count, !L.live[s], !L.discarded[s], isLayoutSection(L.obj.sections[s]) else { return }
            L.live[s] = true
            work.append((o, s))
        }
        if !opt.gcSections {
            for o in 0..<objs.count { for s in 0..<objs[o].obj.sections.count { mark(o, s) } }
            work.removeAll()
            return
        }
        // Roots.
        var keepSpecs: [WLDInputSpec] = []
        for c in script.commands {
            if case .output(let d) = c, d.name != "/DISCARD/" {
                for it in d.items { if case .input(let spec) = it, spec.keep { keepSpecs.append(spec) } }
            }
        }
        var startStop: Set<String> = []
        for G in globals where G.obj == -2 {
            if G.name.hasPrefix("__start_") { startStop.insert(String(G.name.dropFirst(8))) }
            if G.name.hasPrefix("__stop_") { startStop.insert(String(G.name.dropFirst(7))) }
        }
        // LINK_ORDER dependents, per object.
        var dependents: [[Int: [Int]]] = []
        for o in 0..<objs.count {
            let L = objs[o]
            var d: [Int: [Int]] = [:]
            for s in 0..<L.obj.sections.count {
                let sec = L.obj.sections[s]
                if !isLayoutSection(sec) { continue }
                if sec.flags & WLDELF.shfLinkOrder != 0 && sec.link > 0 { d[Int(sec.link), default: []].append(s) }
                if sec.flags & WLDELF.shfGNURetain != 0 || sec.type == WLDELF.shtInitArray ||
                    sec.type == WLDELF.shtFiniArray || sec.type == WLDELF.shtPreinitArray ||
                    startStop.contains(sec.name) {
                    if sec.flags & WLDELF.shfLinkOrder == 0 { mark(o, s) }
                    continue
                }
                for spec in keepSpecs where matches(spec, o, s) { mark(o, s); break }
            }
            dependents.append(d)
        }
        var rootNames: [String] = []
        if let e = opt.entry ?? script.entry { rootNames.append(e) }
        for c in script.commands {
            switch c {
            case .assign(_, let e, _): for op in e.ops { if case .symbol(let n) = op { rootNames.append(n) } }
            case .output(let d):
                for it in d.items {
                    if case .assign(_, let e) = it { for op in e.ops { if case .symbol(let n) = op { rootNames.append(n) } } }
                }
            }
        }
        for n in rootNames {
            if let g = globalIndex[n], globals[g].obj >= 0 {
                let G = globals[g]
                let s = objs[G.obj].obj.symbols[G.sym]
                if !s.isUndefined && s.shndx != WLDELF.shnAbs && !s.isCommon { mark(G.obj, Int(s.shndx)) }
            }
        }
        while let (o, s) = work.popLast() {
            if let deps = dependents[o][s] { for d in deps { mark(o, d) } }
            for r in try relocs(o, s) {
                if let (to, ts) = definingSection(o, Int(r.symbol)) { mark(to, ts) }
            }
        }
    }

    // MARK: GOT

    func relaxable(_ o: Int, _ s: Int, _ r: WLDRela) -> Bool {
        guard r.type == WLDReloc.gotpcrelx || r.type == WLDReloc.rexGotpcrelx, r.addend == -4 else { return false }
        let sec = objs[o].obj.sections[s]
        guard sec.size >= 4, r.offset >= 2, r.offset <= sec.size - 4, sec.type != WLDELF.shtNobits else { return false }
        let b = objs[o].obj.bytes
        let at = sec.offset + Int(r.offset)
        let op = b[at - 2], modrm = b[at - 1]
        // The target must be a real address in the image.
        let L = objs[o]
        let g = L.symGlobal[Int(r.symbol)]
        if g >= 0 {
            let G = globals[Int(g)]
            if G.obj == -1 { return false }
            if G.obj >= 0 {
                let sym = objs[G.obj].obj.symbols[G.sym]
                if sym.shndx == WLDELF.shnAbs { return false }
            }
        } else {
            let sym = L.obj.symbols[Int(r.symbol)]
            if sym.isUndefined || sym.shndx == WLDELF.shnAbs { return false }
        }
        if op == 0x8b { return true }
        if r.type == WLDReloc.gotpcrelx && op == 0xff && (modrm == 0x15 || modrm == 0x25) { return true }
        return false
    }

    func scanGOT() throws(WLDError) {
        var keys: [Int] = []   // >= 0 global index; < 0: -(1 + (obj << 32 | sym))
        var seen: Set<Int> = []
        for o in 0..<objs.count {
            let L = objs[o]
            for s in 0..<L.obj.sections.count where L.live[s] {
                for r in try relocs(o, s) {
                    switch r.type {
                    case WLDReloc.gotpc32, WLDReloc.gotoff64: needGOTSymbol = true
                    case WLDReloc.gotpcrel, WLDReloc.gotpcrelx, WLDReloc.rexGotpcrelx:
                        if relaxable(o, s, r) { continue }
                        let g = L.symGlobal[Int(r.symbol)]
                        let key = g >= 0 ? Int(g) : -(1 + (o << 32 | Int(r.symbol)))
                        if !seen.contains(key) { seen.insert(key); keys.append(key) }
                    default: break
                    }
                }
            }
        }
        guard !keys.isEmpty || needGOTSymbol else { return }
        for (i, k) in keys.enumerated() {
            if k >= 0 { globals[k].gotIndex = i } else {
                let v = -(k + 1)
                objs[v >> 32].localGot[v & 0xffff_ffff] = i
            }
        }
        gotCount = keys.count
        gotSection = addInternalSection(WLDInputSection(name: ".got", type: WLDELF.shtProgbits,
                                                        flags: WLDELF.shfAlloc | WLDELF.shfWrite, offset: 0,
                                                        size: UInt64(max(keys.count, 1) * 8), align: 8,
                                                        link: 0, info: 0, entsize: 8))
        objs[internalObj].live[gotSection] = true
        gotKeys = keys
    }
    var gotKeys: [Int] = []

    // MARK: Undefined symbols

    func checkUndefined() throws(WLDError) {
        var missing: [String] = []
        var reported: Set<Int> = []
        for o in 0..<objs.count {
            let L = objs[o]
            for s in 0..<L.obj.sections.count where L.live[s] {
                for r in try relocs(o, s) {
                    let g = L.symGlobal[Int(r.symbol)]
                    guard g >= 0 else {
                        let sym = L.obj.symbols[Int(r.symbol)]
                        if sym.isUndefined && r.symbol != 0 {
                            throw WLDError("\(L.obj.name): relocation against undefined local symbol \(sym.name)")
                        }
                        continue
                    }
                    let G = globals[Int(g)]
                    if G.obj != -1 || reported.contains(Int(g)) { continue }
                    let sym = L.obj.symbols[Int(r.symbol)]
                    if sym.binding == WLDELF.stbWeak && !G.strongRef { continue }
                    reported.insert(Int(g))
                    if missing.count < 50 { missing.append("undefined symbol: \(G.name)\n>>> referenced by \(L.obj.name):(\(L.obj.sections[s].name))") }
                }
            }
        }
        if !missing.isEmpty { throw WLDError(missing.joined(separator: "\n")) }
        if let e = opt.entry ?? script.entry {
            if let g = globalIndex[e], globals[g].obj != -1 {} else {
                warnings.append("cannot find entry symbol \(e); not setting start address")
            }
        }
    }

    // MARK: Layout

    func sectionClass(_ flags: UInt64, _ nobits: Bool) -> Int {
        if flags & WLDELF.shfExecInstr != 0 { return 1 }
        if flags & WLDELF.shfWrite == 0 { return 2 }
        return nobits ? 4 : 3
    }

    func buildOutputSections() throws(WLDError) {
        var byName: [String: Int] = [:]
        for c in script.commands {
            switch c {
            case .assign(let n, let e, let p): layout.append(.assign(n, e, provide: p))
            case .output(let d):
                if d.name == "/DISCARD/" { continue }
                if let k = byName[d.name] { layout.append(.section(k)); continue }
                outs.append(WLDOutSection(name: d.name, address: d.address, alignExpr: d.align, phdrNames: d.phdrs))
                byName[d.name] = outs.count - 1
                layout.append(.section(outs.count - 1))
            }
        }
        // Assign inputs: per output section, per item, inputs in order; first match wins.
        var claimed: [[Bool]] = objs.map { [Bool](repeating: false, count: $0.obj.sections.count) }
        for c in script.commands {
            guard case .output(let d) = c, d.name != "/DISCARD/" else { continue }
            guard let oi = byName[d.name] else { continue }
            for it in d.items {
                switch it {
                case .assign(let n, let e): outs[oi].items.append(.assign(n, e))
                case .input(let spec):
                    for o in 0..<objs.count {
                        let L = objs[o]
                        for s in 0..<L.obj.sections.count where L.live[s] && !claimed[o][s] && matches(spec, o, s) {
                            claimed[o][s] = true
                            outs[oi].items.append(.input(o, s))
                        }
                    }
                }
            }
        }
        // Orphans: grouped by name, placed after the last section of their kind.
        var orphanOut: [String: Int] = [:]
        for o in 0..<objs.count {
            let L = objs[o]
            for s in 0..<L.obj.sections.count where L.live[s] && !claimed[o][s] {
                let sec = L.obj.sections[s]
                if let oi = orphanOut[sec.name] { outs[oi].items.append(.input(o, s)); continue }
                let cls = sectionClass(sec.flags, sec.type == WLDELF.shtNobits)
                var after = -1
                for (li, item) in layout.enumerated() {
                    guard case .section(let x) = item else { continue }
                    var f: UInt64 = 0, nb = true, any = false
                    for it in outs[x].items {
                        if case .input(let io, let isec) = it {
                            any = true
                            f |= objs[io].obj.sections[isec].flags
                            if objs[io].obj.sections[isec].type != WLDELF.shtNobits { nb = false }
                        }
                    }
                    if !any { continue }
                    let c2 = sectionClass(f, nb)
                    if c2 == cls || (cls == 3 && c2 == 4 && after < 0) { after = li }
                    if cls == 4 && c2 == 3 && after < 0 { after = li }
                }
                if after < 0 {
                    for (li, item) in layout.enumerated() { if case .section = item { after = li } }
                }
                outs.append(WLDOutSection(name: sec.name, address: nil, alignExpr: nil, phdrNames: []))
                let oi = outs.count - 1
                outs[oi].items.append(.input(o, s))
                orphanOut[sec.name] = oi
                if after < 0 { layout.append(.section(oi)) } else { layout.insert(.section(oi), at: after + 1) }
                warnings.append("orphan section \(sec.name) from \(L.obj.name) placed after the last section of its kind")
            }
        }
        for i in 0..<outs.count {
            for it in outs[i].items {
                guard case .input(let o, let s) = it else { continue }
                let sec = objs[o].obj.sections[s]
                outs[i].hasInputs = true
                outs[i].flags |= sec.flags & (WLDELF.shfAlloc | WLDELF.shfWrite | WLDELF.shfExecInstr)
                outs[i].align = max(outs[i].align, sec.align)
                if sec.type != WLDELF.shtNobits { outs[i].nobits = false }
                objs[o].outSec[s] = Int32(i)
            }
        }
    }

    var segs: [WLDSegmentInfo] = []
    var segOfPhdr: [Int] = []

    func exprContext(_ dot: UInt64) -> WLDExprContext {
        var c = WLDExprContext()
        c.dot = dot
        c.maxPageSize = opt.maxPageSize
        c.commonPageSize = opt.maxPageSize
        c.sizeofHeaders = UInt64(64 + 56 * phdrCount())
        c.symbols = scriptSymbols
        return c
    }

    func phdrCount() -> Int {
        if script.phdrs.isEmpty { return autoSegments }
        let hasStack = script.phdrs.contains { $0.type == WLDELF.ptGNUStack }
        return script.phdrs.count + (opt.stackSize != nil && !hasStack ? 1 : 0)
    }
    var autoSegments = 0

    func assignAddresses() throws(WLDError) {
        // Guess the auto-segment count for SIZEOF_HEADERS: one per kind change.
        if script.phdrs.isEmpty {
            var last = -1, n = 0
            for item in layout {
                guard case .section(let x) = item, outs[x].hasInputs else { continue }
                let c = sectionClass(outs[x].flags, outs[x].nobits)
                let cc = c == 4 ? 3 : c
                if cc != last { n += 1; last = cc }
            }
            autoSegments = n + 1  // + PT_GNU_STACK
        }
        var dot: UInt64 = 0
        for item in layout {
            switch item {
            case .assign(let n, let e, let provide):
                let v = try e.evaluate(exprContext(dot))
                if n == "." { dot = v } else {
                    if provide, let g = globalIndex[n], globals[g].obj != -2 { continue }
                    if provide && globalIndex[n] == nil { continue }
                    scriptSymbols[n] = v
                }
            case .section(let x):
                if let a = outs[x].address { dot = try a.evaluate(exprContext(dot)) }
                var align = outs[x].align
                if let ae = outs[x].alignExpr {
                    let a = try ae.evaluate(exprContext(dot))
                    guard a & (a &- 1) == 0 else { throw WLDError("\(outs[x].name): alignment is not a power of two") }
                    align = max(align, a)
                }
                if outs[x].hasInputs { dot = wldAlignUp(dot, align) }
                let start = dot
                outs[x].addr = start
                for it in outs[x].items {
                    switch it {
                    case .assign(let n, let e):
                        let v = try e.evaluate(exprContext(dot))
                        if n == "." {
                            guard v >= start else { throw WLDError("\(outs[x].name): '.' moved backward") }
                            dot = v
                        } else { scriptSymbols[n] = v }
                    case .input(let o, let s):
                        let sec = objs[o].obj.sections[s]
                        dot = wldAlignUp(dot, sec.align)
                        objs[o].outOff[s] = dot &- start
                        let (e, ov) = dot.addingReportingOverflow(sec.size)
                        guard !ov else { throw WLDError("\(outs[x].name): address overflow") }
                        dot = e
                    }
                }
                outs[x].size = dot &- start
                outs[x].align = align
            }
        }
        // Segments.
        var phdrIndex: [String: Int] = [:]
        for (i, p) in script.phdrs.enumerated() { phdrIndex[p.name] = i }
        var order: [Int] = []
        for item in layout { if case .section(let x) = item { order.append(x) } }
        if !script.phdrs.isEmpty {
            let stack = opt.stackSize ?? 0
            segs = script.phdrs.map {
                WLDSegmentInfo(type: $0.type, flags: $0.flags ?? ($0.type == WLDELF.ptGNUStack ? WLDELF.pfR | WLDELF.pfW : 0),
                               offset: 0, vaddr: 0, filesz: 0, memsz: $0.type == WLDELF.ptGNUStack ? stack : 0,
                               align: $0.type == WLDELF.ptLoad ? opt.maxPageSize : ($0.type == WLDELF.ptGNUStack ? 16 : 1))
            }
            segOfPhdr = script.phdrs.map { $0.flags == nil ? 1 : 0 }   // 1: flags computed
            var current = -1
            for x in order {
                if let n = outs[x].phdrNames.first {
                    guard let p = phdrIndex[n] else { throw WLDError("section \(outs[x].name) assigned to unknown program header \(n)") }
                    current = p
                }
                guard outs[x].hasInputs && outs[x].flags & WLDELF.shfAlloc != 0 else { continue }
                guard current >= 0 else { throw WLDError("section \(outs[x].name) has no program header") }
                outs[x].segment = current
            }
            if let ss = opt.stackSize, !script.phdrs.contains(where: { $0.type == WLDELF.ptGNUStack }) {
                segs.append(WLDSegmentInfo(type: WLDELF.ptGNUStack, flags: WLDELF.pfR | WLDELF.pfW, offset: 0, vaddr: 0,
                                           filesz: 0, memsz: ss, align: 1))
                segOfPhdr.append(0)
            }
        } else {
            var last = -1
            for x in order {
                guard outs[x].hasInputs && outs[x].flags & WLDELF.shfAlloc != 0 else { continue }
                let c = sectionClass(outs[x].flags, outs[x].nobits)
                let cc = c == 4 ? 3 : c
                if cc != last {
                    segs.append(WLDSegmentInfo(type: WLDELF.ptLoad, flags: 0, offset: 0, vaddr: 0, filesz: 0, memsz: 0,
                                               align: opt.maxPageSize))
                    segOfPhdr.append(1)
                    last = cc
                }
                outs[x].segment = segs.count - 1
            }
            segs.append(WLDSegmentInfo(type: WLDELF.ptGNUStack, flags: WLDELF.pfR | WLDELF.pfW, offset: 0, vaddr: 0,
                                       filesz: 0, memsz: opt.stackSize ?? 0, align: 16))
            segOfPhdr.append(0)
            autoSegments = segs.count
        }
        // File offsets, in layout order.
        let page = max(opt.maxPageSize, 1)
        var cur = UInt64(64 + 56 * segs.count)
        var started = [Bool](repeating: false, count: segs.count)
        var segEnd = [UInt64](repeating: 0, count: segs.count)
        for x in order {
            guard outs[x].hasInputs else { continue }
            let p = outs[x].segment
            if p < 0 { continue }
            if !started[p] {
                started[p] = true
                // offset ≡ vaddr (mod page)
                let want = outs[x].addr % page
                var off = cur - cur % page + want
                if off < cur { off += page }
                segs[p].offset = off
                segs[p].vaddr = outs[x].addr
                cur = off   // even for a NOBITS-only segment, so p_offset stays inside the file
                if segOfPhdr[p] == 1 { segs[p].flags = WLDELF.pfR }
            }
            guard outs[x].addr >= segs[p].vaddr else { throw WLDError("section \(outs[x].name) is below the start of its segment") }
            let (end, endOver) = outs[x].addr.addingReportingOverflow(outs[x].size)
            guard !endOver else { throw WLDError("section \(outs[x].name) wraps the address space") }
            let rel = end - segs[p].vaddr
            if !outs[x].nobits {
                guard rel <= UInt64(WLDLimits.maxOutputBytes) else { throw WLDError("output file too large") }
            }
            outs[x].fileOff = segs[p].offset &+ (outs[x].addr - segs[p].vaddr)
            segs[p].memsz = max(segs[p].memsz, rel)
            if !outs[x].nobits {
                segs[p].filesz = max(segs[p].filesz, rel)
                segEnd[p] = segs[p].offset + segs[p].filesz
                cur = max(cur, segEnd[p])
            }
            if segOfPhdr[p] == 1 {
                if outs[x].flags & WLDELF.shfWrite != 0 { segs[p].flags |= WLDELF.pfW }
                if outs[x].flags & WLDELF.shfExecInstr != 0 { segs[p].flags |= WLDELF.pfX }
            }
            guard cur <= UInt64(WLDLimits.maxOutputBytes) else { throw WLDError("output file too large") }
        }
        // Empty PT_LOADs are dropped (as lld does).
        var kept: [WLDSegmentInfo] = []
        var remap = [Int](repeating: -1, count: segs.count)
        for p in 0..<segs.count where segs[p].type != WLDELF.ptLoad || started[p] {
            remap[p] = kept.count
            kept.append(segs[p])
        }
        for x in 0..<outs.count where outs[x].segment >= 0 { outs[x].segment = remap[outs[x].segment] }
        segs = kept
        fileDataEnd = cur
        // Symbols the linker defines.
        if gotSection >= 0 {
            let G = objs[internalObj]
            let oi = Int(G.outSec[gotSection])
            gotAddr = oi >= 0 ? outs[oi].addr + G.outOff[gotSection] : 0
        }
        for g in 0..<globals.count where globals[g].obj == -2 {
            let n = globals[g].name
            if let v = scriptSymbols[n] { globals[g].value = v; continue }
            if n == "_GLOBAL_OFFSET_TABLE_" { globals[g].value = gotAddr; continue }
            var secName = ""
            var stop = false
            if n.hasPrefix("__start_") { secName = String(n.dropFirst(8)) }
            else if n.hasPrefix("__stop_") { secName = String(n.dropFirst(7)); stop = true }
            var found = false
            for o in outs where o.name == secName {
                globals[g].value = stop ? o.addr + o.size : o.addr
                found = true
                break
            }
            if !found { globals[g].value = 0 }
        }
    }
    var fileDataEnd: UInt64 = 0

    // MARK: Addresses

    func sectionAddress(_ o: Int, _ s: Int) throws(WLDError) -> UInt64 {
        let L = objs[o]
        guard s >= 0, s < L.outSec.count else { throw WLDError("\(L.obj.name): section index \(s) out of range") }
        let x = Int(L.outSec[s])
        guard x >= 0 else {
            let name = L.obj.sections[s].name
            if L.discarded[s] { throw WLDError("\(L.obj.name): reference to discarded section \(name)") }
            throw WLDError("\(L.obj.name): reference to section \(name) that is not in the output")
        }
        return outs[x].addr &+ L.outOff[s]
    }

    func symbolValue(_ o: Int, _ si: Int) throws(WLDError) -> UInt64 {
        let L = objs[o]
        let g = L.symGlobal[si]
        if g >= 0 {
            let G = globals[Int(g)]
            if G.obj == -2 { return G.value }
            if G.obj == -1 { return 0 }   // undefined weak
            return try plainValue(G.obj, G.sym)
        }
        return try plainValue(o, si)
    }

    func plainValue(_ o: Int, _ si: Int) throws(WLDError) -> UInt64 {
        let s = objs[o].obj.symbols[si]
        if s.isUndefined { return 0 }
        if s.shndx == WLDELF.shnAbs { return s.value }
        return try sectionAddress(o, Int(s.shndx)) &+ s.value
    }

    func symbolSize(_ o: Int, _ si: Int) -> UInt64 {
        let g = objs[o].symGlobal[si]
        if g >= 0 {
            let G = globals[Int(g)]
            if G.obj >= 0 { return objs[G.obj].obj.symbols[G.sym].size }
            return 0
        }
        return objs[o].obj.symbols[si].size
    }

    func gotSlot(_ o: Int, _ si: Int) -> Int? {
        let g = objs[o].symGlobal[si]
        if g >= 0 { return globals[Int(g)].gotIndex >= 0 ? globals[Int(g)].gotIndex : nil }
        return objs[o].localGot[si]
    }

    // MARK: Output

    func write() throws(WLDError) -> WLDOutput {
        var result = WLDOutput()
        // Section header string table and symbol table.
        var shstr: [UInt8] = [0]
        func addStr(_ t: inout [UInt8], _ s: String) -> UInt32 {
            let off = UInt32(t.count)
            t.append(contentsOf: Array(s.utf8))
            t.append(0)
            return off
        }
        var order: [Int] = []
        for item in layout { if case .section(let x) = item, outs[x].hasInputs { order.append(x) } }
        var shNames: [UInt32] = []
        for (i, x) in order.enumerated() {
            outs[x].shndx = UInt32(i + 1)
            shNames.append(addStr(&shstr, outs[x].name))
        }
        var strtab: [UInt8] = [0]
        var symtab: [UInt8] = [UInt8](repeating: 0, count: 24)
        var nLocal = 1
        func putSym(_ name: String, _ info: UInt8, _ shndx: UInt32, _ value: UInt64, _ size: UInt64) {
            let n = addStr(&strtab, name)
            var e = [UInt8](repeating: 0, count: 24)
            wldPut32(&e, 0, n)
            e[4] = info
            wldPut16(&e, 6, UInt16(truncatingIfNeeded: shndx))
            wldPut64(&e, 8, value)
            wldPut64(&e, 16, size)
            symtab.append(contentsOf: e)
        }
        func shndxOf(_ o: Int, _ s: WLDInputSymbol) -> UInt32 {
            if s.shndx == WLDELF.shnAbs { return WLDELF.shnAbs }
            let x = Int(objs[o].outSec[Int(s.shndx)])
            return x >= 0 && outs[x].hasInputs ? outs[x].shndx : WLDELF.shnAbs
        }
        if opt.emitSymbols {
            for o in 0..<objs.count {
                let L = objs[o]
                for si in 1..<max(1, L.obj.symbols.count) where L.symGlobal[si] < 0 {
                    let s = L.obj.symbols[si]
                    if s.name.isEmpty || s.type == WLDELF.sttSection || s.type == WLDELF.sttFile || s.isUndefined { continue }
                    if s.name.hasPrefix(".L") { continue }
                    if s.shndx != WLDELF.shnAbs && (Int(s.shndx) >= L.live.count || !L.live[Int(s.shndx)]) { continue }
                    putSym(s.name, s.info, shndxOf(o, s), try plainValue(o, si), s.size)
                    nLocal += 1
                }
            }
        }
        for G in globals where G.obj != -1 {
            var value: UInt64 = 0, size: UInt64 = 0, info: UInt8 = WLDELF.stbGlobal << 4, shndx = WLDELF.shnAbs
            if G.obj == -2 {
                value = G.value
            } else {
                let s = objs[G.obj].obj.symbols[G.sym]
                if s.shndx != WLDELF.shnAbs && !objs[G.obj].live[Int(s.shndx)] { continue }
                value = try plainValue(G.obj, G.sym)
                size = s.size
                info = s.info
                shndx = shndxOf(G.obj, s)
            }
            result.symbols[G.name] = value
            if opt.emitSymbols { putSym(G.name, info, shndx, value, size) }
        }
        let nShdr = order.count + 1 + (opt.emitSymbols ? 2 : 0) + 1
        let symtabName = addStr(&shstr, ".symtab")
        let strtabName = addStr(&shstr, ".strtab")
        let shstrName = addStr(&shstr, ".shstrtab")

        var off = wldAlignUp(fileDataEnd, 8)
        let symOff = off
        if opt.emitSymbols { off += UInt64(symtab.count) }
        let strOff = off
        if opt.emitSymbols { off += UInt64(strtab.count) }
        let shstrOff = off
        off += UInt64(shstr.count)
        off = wldAlignUp(off, 8)
        let shOff = off
        off += UInt64(nShdr * 64)
        guard off <= UInt64(WLDLimits.maxOutputBytes) else { throw WLDError("output file too large") }
        var out = [UInt8](repeating: 0, count: Int(off))

        // Executable sections are padded with int3.
        for x in order where outs[x].flags & WLDELF.shfExecInstr != 0 && !outs[x].nobits && outs[x].segment >= 0 {
            let a = Int(outs[x].fileOff), n = Int(outs[x].size)
            guard a >= 0, a + n <= out.count else { continue }
            for k in a..<(a + n) { out[k] = 0xcc }
        }
        // Section contents.
        for o in 0..<objs.count {
            let L = objs[o]
            if o == internalObj { continue }
            for s in 0..<L.obj.sections.count where L.live[s] {
                let sec = L.obj.sections[s]
                let x = Int(L.outSec[s])
                guard x >= 0, sec.type != WLDELF.shtNobits else { continue }
                guard outs[x].segment >= 0 || outs[x].flags & WLDELF.shfAlloc == 0 else { continue }
                if outs[x].nobits { continue }
                let dst = Int(outs[x].fileOff + L.outOff[s])
                let n = Int(sec.size)
                guard dst >= 0, dst + n <= out.count, sec.offset + n <= L.obj.bytes.count else {
                    throw WLDError("\(L.obj.name): \(sec.name) does not fit the output")
                }
                if n > 0 {
                    out.withUnsafeMutableBufferPointer { ob in
                        L.obj.bytes.withUnsafeBufferPointer { ib in
                            for k in 0..<n { ob[dst + k] = ib[sec.offset + k] }
                        }
                    }
                }
            }
        }
        // GOT contents.
        if gotSection >= 0 {
            let G = objs[internalObj]
            let x = Int(G.outSec[gotSection])
            if x >= 0 {
                let base = Int(outs[x].fileOff + G.outOff[gotSection])
                for (i, k) in gotKeys.enumerated() {
                    var v: UInt64 = 0
                    if k >= 0 {
                        let GL = globals[k]
                        if GL.obj == -2 { v = GL.value } else if GL.obj >= 0 { v = try plainValue(GL.obj, GL.sym) }
                    } else {
                        let kv = -(k + 1)
                        v = try plainValue(kv >> 32, kv & 0xffff_ffff)
                    }
                    wldPut64(&out, base + i * 8, v)
                }
            }
        }
        // Relocations.
        for o in 0..<objs.count {
            let L = objs[o]
            for s in 0..<L.obj.sections.count where L.live[s] {
                let rs = try relocs(o, s)
                if rs.isEmpty { continue }
                let sec = L.obj.sections[s]
                let x = Int(L.outSec[s])
                guard x >= 0 else { continue }
                if sec.type == WLDELF.shtNobits { throw WLDError("\(L.obj.name): relocations in NOBITS section \(sec.name)") }
                let secAddr = outs[x].addr &+ L.outOff[s]
                let secFile = Int(outs[x].fileOff + L.outOff[s])
                for r in rs {
                    try apply(r, o, s, secAddr, secFile, &out)
                }
            }
        }
        result.relaxedGOT = relaxed
        result.gotEntries = gotCount

        // Entry and the no-SIMD check.
        var entry: UInt64 = 0
        if let e = opt.entry ?? script.entry, let g = globalIndex[e], globals[g].obj != -1 {
            let G = globals[g]
            entry = G.obj == -2 ? G.value : try plainValue(G.obj, G.sym)
        }
        try checkNoSIMD(out)

        // ELF header.
        let ident: [UInt8] = [0x7f, 0x45, 0x4c, 0x46, 2, 1, 1, 0]
        for (i, v) in ident.enumerated() { out[i] = v }
        wldPut16(&out, 16, WLDELF.etExec)
        wldPut16(&out, 18, WLDELF.emX8664)
        wldPut32(&out, 20, 1)
        wldPut64(&out, 24, entry)
        wldPut64(&out, 32, 64)
        wldPut64(&out, 40, shOff)
        wldPut16(&out, 52, 64)
        wldPut16(&out, 54, 56)
        wldPut16(&out, 56, UInt16(segs.count))
        wldPut16(&out, 58, 64)
        wldPut16(&out, 60, UInt16(nShdr))
        wldPut16(&out, 62, UInt16(nShdr - 1))
        for (i, p) in segs.enumerated() {
            let h = 64 + i * 56
            wldPut32(&out, h, p.type)
            wldPut32(&out, h + 4, p.flags)
            wldPut64(&out, h + 8, p.offset)
            wldPut64(&out, h + 16, p.vaddr)
            wldPut64(&out, h + 24, p.vaddr)
            wldPut64(&out, h + 32, p.filesz)
            wldPut64(&out, h + 40, p.memsz)
            wldPut64(&out, h + 48, p.align)
        }
        // Tables.
        if opt.emitSymbols {
            for (i, v) in symtab.enumerated() { out[Int(symOff) + i] = v }
            for (i, v) in strtab.enumerated() { out[Int(strOff) + i] = v }
        }
        for (i, v) in shstr.enumerated() { out[Int(shstrOff) + i] = v }
        func shdr(_ i: Int, _ name: UInt32, _ type: UInt32, _ flags: UInt64, _ addr: UInt64, _ off: UInt64,
                  _ size: UInt64, _ link: UInt32, _ info: UInt32, _ align: UInt64, _ entsize: UInt64) {
            let h = Int(shOff) + i * 64
            wldPut32(&out, h, name)
            wldPut32(&out, h + 4, type)
            wldPut64(&out, h + 8, flags)
            wldPut64(&out, h + 16, addr)
            wldPut64(&out, h + 24, off)
            wldPut64(&out, h + 32, size)
            wldPut32(&out, h + 40, link)
            wldPut32(&out, h + 44, info)
            wldPut64(&out, h + 48, align)
            wldPut64(&out, h + 56, entsize)
        }
        for (i, x) in order.enumerated() {
            let os = outs[x]
            shdr(i + 1, shNames[i], os.nobits ? WLDELF.shtNobits : WLDELF.shtProgbits, os.flags, os.addr,
                 os.fileOff, os.size, 0, 0, os.align, 0)
            result.sections.append(WLDOutSectionInfo(name: os.name, address: os.addr, size: os.size, offset: os.fileOff,
                                                     flags: os.flags, nobits: os.nobits))
        }
        var idx = order.count + 1
        if opt.emitSymbols {
            shdr(idx, symtabName, WLDELF.shtSymtab, 0, 0, symOff, UInt64(symtab.count), UInt32(idx + 1),
                 UInt32(nLocal), 8, 24)
            shdr(idx + 1, strtabName, WLDELF.shtStrtab, 0, 0, strOff, UInt64(strtab.count), 0, 0, 1, 0)
            idx += 2
        }
        shdr(idx, shstrName, WLDELF.shtStrtab, 0, 0, shstrOff, UInt64(shstr.count), 0, 0, 1, 0)

        result.bytes = out
        result.entry = entry
        result.segments = segs
        result.warnings = warnings
        return result
    }

    func apply(_ r: WLDRela, _ o: Int, _ s: Int, _ secAddr: UInt64, _ secFile: Int, _ out: inout [UInt8]) throws(WLDError) {
        let L = objs[o]
        let sec = L.obj.sections[s]
        let t = r.type
        if t == WLDReloc.none { return }
        let width: UInt64
        switch t {
        case WLDReloc.r64, WLDReloc.pc64, WLDReloc.gotoff64, WLDReloc.size64: width = 8
        case WLDReloc.r16, WLDReloc.pc16: width = 2
        case WLDReloc.r8, WLDReloc.pc8: width = 1
        default: width = 4
        }
        guard r.offset <= sec.size, sec.size - r.offset >= width else {
            throw WLDError("\(L.obj.name):(\(sec.name)+0x\(wldHex(r.offset))): relocation out of range")
        }
        let symName = L.obj.symbols[Int(r.symbol)].name
        let S = try symbolValue(o, Int(r.symbol))
        let A = UInt64(bitPattern: r.addend)
        let P = secAddr &+ r.offset
        let at = secFile + Int(r.offset)
        func where_() -> String {
            "\(L.obj.name):(\(sec.name)+0x\(wldHex(r.offset))): \(WLDReloc.name(t)) against \(symName.isEmpty ? "section" : symName)"
        }
        func s32(_ v: UInt64) throws(WLDError) {
            let i = Int64(bitPattern: v)
            guard i >= Int64(Int32.min) && i <= Int64(Int32.max) else {
                throw WLDError("\(where_()): value 0x\(wldHex(v)) out of range for a signed 32-bit field")
            }
            wldPut32(&out, at, UInt32(truncatingIfNeeded: v))
        }
        switch t {
        case WLDReloc.r64: wldPut64(&out, at, S &+ A)
        case WLDReloc.pc64: wldPut64(&out, at, S &+ A &- P)
        case WLDReloc.pc32, WLDReloc.plt32: try s32(S &+ A &- P)
        case WLDReloc.r32:
            let v = S &+ A
            guard v <= 0xffff_ffff else { throw WLDError("\(where_()): value 0x\(wldHex(v)) out of range for an unsigned 32-bit field") }
            wldPut32(&out, at, UInt32(v))
        case WLDReloc.r32s: try s32(S &+ A)
        case WLDReloc.r16, WLDReloc.pc16:
            let v = t == WLDReloc.r16 ? S &+ A : S &+ A &- P
            let i = Int64(bitPattern: v)
            guard i >= -32768 && i <= 65535 else { throw WLDError("\(where_()): out of range for a 16-bit field") }
            wldPut16(&out, at, UInt16(truncatingIfNeeded: v))
        case WLDReloc.r8, WLDReloc.pc8:
            let v = t == WLDReloc.r8 ? S &+ A : S &+ A &- P
            let i = Int64(bitPattern: v)
            guard i >= -128 && i <= 255 else { throw WLDError("\(where_()): out of range for an 8-bit field") }
            out[at] = UInt8(truncatingIfNeeded: v)
        case WLDReloc.size32: try s32(symbolSize(o, Int(r.symbol)) &+ A)
        case WLDReloc.size64: wldPut64(&out, at, symbolSize(o, Int(r.symbol)) &+ A)
        case WLDReloc.gotpc32: try s32(gotAddr &+ A &- P)
        case WLDReloc.gotoff64: wldPut64(&out, at, S &+ A &- gotAddr)
        case WLDReloc.gotpcrel, WLDReloc.gotpcrelx, WLDReloc.rexGotpcrelx:
            if let slot = gotSlot(o, Int(r.symbol)), !relaxable(o, s, r) {
                try s32(gotAddr &+ UInt64(slot * 8) &+ A &- P)
                return
            }
            guard relaxable(o, s, r), at >= 2 else { throw WLDError("\(where_()): no GOT entry") }
            let op = out[at - 2], modrm = out[at - 1]
            if op == 0x8b {
                out[at - 2] = 0x8d                       // mov foo@GOTPCREL(%rip) -> lea foo(%rip)
                try s32(S &+ A &- P)
            } else if modrm == 0x15 {
                out[at - 2] = 0x67; out[at - 1] = 0xe8   // call *foo@GOTPCREL(%rip) -> addr32 call foo
                try s32(S &+ A &- P)
            } else {
                out[at - 2] = 0xe9                       // jmp *foo@GOTPCREL(%rip) -> jmp foo; nop
                guard at + 3 < out.count else { throw WLDError("\(where_()): bad jmp relaxation") }
                let v = S &+ A &- P &+ 1
                let i = Int64(bitPattern: v)
                guard i >= Int64(Int32.min) && i <= Int64(Int32.max) else { throw WLDError("\(where_()): out of range") }
                wldPut32(&out, at - 1, UInt32(truncatingIfNeeded: v))
                out[at + 3] = 0x90
            }
            relaxed += 1
        default:
            throw WLDError("\(where_()): unsupported relocation")
        }
    }

    func checkNoSIMD(_ out: [UInt8]) throws(WLDError) {
        guard !opt.noSIMDSymbols.isEmpty else { return }
        var hit = [Bool](repeating: false, count: opt.noSIMDSymbols.count)
        var problems: [String] = []
        func check(_ name: String, _ o: Int, _ si: Int) throws(WLDError) {
            var any = false
            for (k, p) in opt.noSIMDSymbols.enumerated() where wldGlob(p, name) { hit[k] = true; any = true }
            guard any else { return }
            let s = objs[o].obj.symbols[si]
            guard !s.isUndefined, s.shndx != WLDELF.shnAbs, Int(s.shndx) < objs[o].live.count,
                  objs[o].live[Int(s.shndx)] else { return }
            let x = Int(objs[o].outSec[Int(s.shndx)])
            guard x >= 0, !outs[x].nobits else { return }
            // Code only: functions, or untyped labels in executable sections.
            let exec = objs[o].obj.sections[Int(s.shndx)].flags & WLDELF.shfExecInstr != 0
            guard s.type == WLDELF.sttFunc || (s.type == WLDELF.sttNotype && exec) else { return }
            guard s.size > 0 else { problems.append("\(name): no symbol size, cannot check for SIMD"); return }
            let at = outs[x].fileOff &+ objs[o].outOff[Int(s.shndx)] &+ s.value
            guard at < UInt64(out.count), s.size <= UInt64(out.count) - at else {
                problems.append("\(name): outside its section, cannot check for SIMD"); return
            }
            let start = Int(at), n = Int(s.size)
            let code = Array(out[start..<(start + n)])
            switch wldFindSIMD(code) {
            case .clean: break
            case .simd(let off):
                problems.append("SIMD instruction in \(name)+0x\(wldHex(UInt64(off))) (runs before SSE is enabled)")
            case .undecodable(let off):
                problems.append("\(name)+0x\(wldHex(UInt64(off))): instruction not decodable by the SIMD check")
            }
        }
        for o in 0..<objs.count {
            let L = objs[o]
            for si in 0..<L.obj.symbols.count {
                let s = L.obj.symbols[si]
                if s.name.isEmpty || s.type == WLDELF.sttSection || s.type == WLDELF.sttFile { continue }
                let g = L.symGlobal[si]
                if g >= 0 && !(globals[Int(g)].obj == o && globals[Int(g)].sym == si) { continue }
                try check(s.name, o, si)
            }
        }
        for (k, p) in opt.noSIMDSymbols.enumerated() where !hit[k] {
            if !p.utf8.contains(0x2a) && !p.utf8.contains(0x3f) { problems.append("no-SIMD check: no symbol \(p)") }
        }
        if !problems.isEmpty { throw WLDError(problems.joined(separator: "\n")) }
    }
}

// MARK: Little-endian writes and hex

@inline(__always)
func wldPut16(_ b: inout [UInt8], _ off: Int, _ v: UInt16) {
    b[off] = UInt8(truncatingIfNeeded: v)
    b[off + 1] = UInt8(truncatingIfNeeded: v >> 8)
}

@inline(__always)
func wldPut32(_ b: inout [UInt8], _ off: Int, _ v: UInt32) {
    for k in 0..<4 { b[off + k] = UInt8(truncatingIfNeeded: v >> (8 * UInt32(k))) }
}

@inline(__always)
func wldPut64(_ b: inout [UInt8], _ off: Int, _ v: UInt64) {
    for k in 0..<8 { b[off + k] = UInt8(truncatingIfNeeded: v >> (8 * UInt64(k))) }
}

func wldHex(_ v: UInt64) -> String {
    if v == 0 { return "0" }
    let d: [UInt8] = Array("0123456789abcdef".utf8)
    var s: [UInt8] = []
    var x = v
    while x > 0 { s.append(d[Int(x & 15)]); x >>= 4 }
    return String(decoding: s.reversed(), as: UTF8.self)
}
