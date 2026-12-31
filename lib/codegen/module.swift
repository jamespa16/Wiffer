// lib/codegen: the module: symbols, signatures, static data, and the object.

struct CgError: Error {
    var message: String
    init(_ message: String) { self.message = message }
}

/// Instructions beyond baseline x86-64 that may be used.
struct CgFeatures {
    var popcnt = false, lzcnt = false, bmi = false, sse41 = false
}

struct CgOptions {
    var features = CgFeatures()
    /// Keep rbp as a frame pointer everywhere (backtraces).
    var framePointers = false
    /// Functions that use their frame more often than this address it from rbp, though that
    /// leaves the allocator a register less.
    var frameBaseUses = 60
    /// One ud2 per trapif instead of one per function, so that the address
    /// says which check failed. CgModule.trapSites lists them.
    var separateTraps = false
    /// Equal ends of blocks are kept once (lib/asm/tails.swift).
    var mergeTails = true
    /// A function that is the same as one before it is a second name for that.
    var mergeFunctions = true
    /// Run optimizer.swift's passes.
    var optimize = true
    /// Put functions into their callers (inline.swift): nothing is compiled before finish().
    var inline = false
    var inlineLimits = CgInlineLimits()
    /// Run cgVerify on every function, and the allocation checker.
    var check = false
    init(check: Bool = false) { self.check = check }
}

enum CgLinkage: UInt8 { case external, hidden, `internal`, weak, weakHidden }

/// The function `from` refers to the symbol `to`.
struct CgReference { var from: Int32, to: Int32 }

struct CgSymbol {
    var name: String
    var object: Int32
    var defined = false
    var linkage = CgLinkage.external
}

/// A pointer-sized or 32-bit PC-relative fixup in static data.
struct CgDataReloc {
    enum Kind: UInt8 { case abs64, pc32 }
    var offset: Int
    var symbol: Int32
    var addend: Int64 = 0
    var kind: Kind = .abs64
}

struct CgData {
    var symbol: Int32
    var bytes: [UInt8] = []
    /// Total size; what is past `bytes` is zero.
    var size = 0
    var align = 8
    var relocs: [CgDataReloc] = []
    var writable = true
    /// Nil: .rodata.<name>, .data.<name> or, if all zero, .bss.<name>.
    var section: String? = nil
    /// @used: --gc-sections keeps it.
    var retain = false
}

struct CgTrapSite { var symbol: Int32; var offset: Int32; var inst: Int32 }

/// Totals over the functions compiled so far.
struct CgStats {
    var functions = 0, irInsts = 0, machineInsts = 0, codeBytes = 0
    var virtualRegisters = 0, segments = 0
    var spilledValues = 0, reloads = 0, moves = 0, rematerialised = 0
    var frameBytes = 0
    /// Functions whose frame isn't made at the entry, and the returns written twice for that.
    var lateFrames = 0, copiedReturns = 0
    /// Unconditional jumps to what was written before them; loops' tests written twice, moves put in front of a condition.
    var jumpsBack = 0, turnedTests = 0, hoistedMoves = 0
    var inlinedCalls = 0
    var mergedFunctions = 0, mergedBytes = 0
}

final class CgModule {
    var options: CgOptions
    private(set) var signatures: [CgSignature] = []
    private(set) var symbols: [CgSymbol] = []
    private var symbolIndex: [String: Int32] = [:]
    let object = AsmObjectWriter()
    var trapSites: [CgTrapSite] = []
    var stats = CgStats()
    private var constantPool: [CgPoolKey: Int32] = [:]
    private var constants: [(key: CgPoolKey, symbol: Int32)] = []
    private(set) lazy var compiler = CgCompiler(self)
    private(set) lazy var optimizer = CgOptimizer(self)
    /// References that went away because the optimizer proved that the code with them is
    /// never reached, or because the inliner found that the function they were passed to
    /// doesn't use them; whoever checks an object against its source needs them.
    var unreached: [CgReference] = []
    private(set) lazy var inliner = CgInliner(self)
    private lazy var merger = CgStoreMerger()
    private(set) lazy var fills = CgFillLoops()
    private(set) lazy var hoister = CgHoister()

    init(_ options: CgOptions = CgOptions()) { self.options = options }

    // MARK: Signatures and symbols

    func signature(_ s: CgSignature) throws(CgError) -> Int32 {
        if !s.valid { throw CgError("signature: results don't fit registers, or not possible in this convention") }
        if signatures.count >= 1 << 30 { throw CgError("too many signatures") }
        signatures.append(s)
        return Int32(signatures.count - 1)
    }

    /// C signatures for runtime routines, shared.
    func libcallSignature(_ params: [CgType], _ results: [CgType]) throws(CgError) -> Int32 {
        for s in libcalls {
            let g = signatures[Int(s)]
            if g.results == results && g.params.count == params.count {
                var same = true
                for k in 0..<params.count where g.params[k].type != params[k] { same = false }
                if same { return s }
            }
        }
        let s = try signature(CgSignature(.c, params.map { CgParam($0) }, results))
        libcalls.append(s)
        return s
    }
    private var libcalls: [Int32] = []

    /// The 128-bit division routine and its signature; finish() adds it.
    func wideDivision() throws(CgError) -> (Int32, Int32) {
        if divider.symbol < 0 {
            let four = [CgType](repeating: .i64, count: 4)
            divider.sig = try signature(CgSignature(.swallow, four.map { CgParam($0) }, four))
            divider.symbol = symbol("cg.udivmod128", .internal)
        }
        return (divider.symbol, divider.sig)
    }
    var usesWideDivision: Bool { divider.symbol >= 0 }
    private var divider: (symbol: Int32, sig: Int32) = (-1, -1)

    /// The symbol with this name; created undefined the first time.
    func symbol(_ name: String, _ linkage: CgLinkage = .external) -> Int32 {
        if let s = symbolIndex[name] { return s }
        return newSymbol(name, linkage)
    }
    private func newSymbol(_ name: String, _ linkage: CgLinkage) -> Int32 {
        let (b, v) = CgModule.binding(linkage)
        let o = object.symbol(name, bind: b, visibility: v)
        symbols.append(CgSymbol(name: name, object: o, linkage: linkage))
        let s = Int32(symbols.count - 1)
        symbolIndex[name] = s
        return s
    }
    private static func binding(_ l: CgLinkage) -> (AsmBind, UInt8) {
        switch l {
        case .external: return (.global, 0)
        case .hidden: return (.global, 2)
        case .internal: return (.local, 0)
        case .weak: return (.weak, 0)
        case .weakHidden: return (.weak, 2)
        }
    }
    /// Change a symbol's linkage, e.g. when its definition turns up after a use.
    func setLinkage(_ s: Int32, _ linkage: CgLinkage) {
        let (b, v) = CgModule.binding(linkage)
        object.setBinding(symbols[Int(s)].object, b, visibility: v)
        symbols[Int(s)].linkage = linkage
    }
    func markDefined(_ s: Int32) throws(CgError) {
        if symbols[Int(s)].defined { throw CgError("symbol defined twice: \(symbols[Int(s)].name)") }
        symbols[Int(s)].defined = true
    }

    // MARK: Data

    func define(_ d: CgData) throws(CgError) {
        try markDefined(d.symbol)
        let name = symbols[Int(d.symbol)].name, obj = symbols[Int(d.symbol)].object
        let size = max(d.size, d.bytes.count)
        guard d.align > 0 && d.align & (d.align - 1) == 0 && d.align <= 1 << 20 else { throw CgError("bad alignment for \(name)") }
        var zero = d.relocs.isEmpty
        if zero { for b in d.bytes where b != 0 { zero = false; break } }
        var flags = asmSHF_ALLOC | (d.writable ? asmSHF_WRITE : 0)
        if d.retain { flags |= asmSHF_GNU_RETAIN }
        let s: Int32
        let nobits = d.section == nil && zero && d.writable
        if let sec = d.section {
            s = object.section(sec, type: asmSHT_PROGBITS, flags: flags, align: d.align)
        } else {
            s = object.section(prefix: nobits ? ".bss." : d.writable ? ".data." : ".rodata.", symbol: obj, name: name,
                               type: nobits ? asmSHT_NOBITS : asmSHT_PROGBITS, flags: flags, align: d.align)
        }
        if nobits { object.reserve(s, zeros: size) } else {
            object.append(s, d.bytes)
            object.reserve(s, zeros: size - d.bytes.count)
        }
        for r in d.relocs {
            let n = r.kind == .abs64 ? 8 : 4
            guard r.offset >= 0, r.offset + n <= size, r.symbol >= 0, Int(r.symbol) < symbols.count else {
                throw CgError("bad relocation in \(name)")
            }
            if options.inline { inliner.take(address: r.symbol) }
            object.reloc(s, offset: r.offset, type: r.kind == .abs64 ? asmR_X86_64_64 : asmR_X86_64_PC32,
                         symbol: symbols[Int(r.symbol)].object, addend: r.addend)
        }
        object.define(obj, section: s, value: 0, size: UInt64(size), type: asmSTT_OBJECT)
    }

    /// A read-only constant of 4, 8 or 16 bytes, shared; written by finish().
    func constant(_ lo: UInt64, _ hi: UInt64 = 0, size: Int) -> Int32 {
        let k = CgPoolKey(lo: lo, hi: hi, size: size)
        if let s = constantPool[k] { return s }
        let s = newSymbol(".Lcg.const.\(constants.count)", .internal)
        constantPool[k] = s
        constants.append((k, s))
        return s
    }

    /// The symbol of read-only data with these contents, shared.
    func table(_ bytes: [UInt8], align: Int) throws(CgError) -> Int32 {
        if let s = tables[bytes] { return s }
        let s = newSymbol(".Lcg.table.\(tables.count)", .internal)
        tables[bytes] = s
        try define(CgData(symbol: s, bytes: bytes, align: 16, writable: false))
        return s
    }
    private var tables: [[UInt8]: Int32] = [:]

    // MARK: Code

    /// Compile a finished function into the object. The function can be
    /// reset and reused afterwards.
    func compile(_ f: CgFunction) throws(CgError) {
        if options.check { try cgVerify(f) }
        if !options.optimize { try emit(f); return }
        let g = try optimizer.run(f)
        merger.run(g)
        if options.check { do throws(CgError) { try cgVerify(g) } catch { throw CgError("after the optimizer: " + error.message) } }
        if options.inline { inliner.add(g) } else { try emit(g) }
    }
    /// Compile it as it is.
    func emit(_ f: CgFunction) throws(CgError) {
        if options.optimize {
            fills.run(f)
            if options.check { do throws(CgError) { try cgVerify(f) } catch { throw CgError("after the fills: " + error.message) } }
            hoister.run(f)
            if options.check { do throws(CgError) { try cgVerify(f) } catch { throw CgError("in front of the loops: " + error.message) } }
        }
        try compiler.compile(f)
        emitted?(f)
    }
    /// Called with every function once its code is there.
    var emitted: ((CgFunction) -> Void)? = nil

    /// The object file (ELF64 relocatable, for wld or lld).
    func finish() throws(CgError) -> [UInt8] {
        if !inliner.isEmpty { try inliner.finish() }
        if divider.symbol >= 0 && !symbols[Int(divider.symbol)].defined {
            let f = CgFunction(self)
            f.begin(symbol: divider.symbol, sig: divider.sig)
            f.noSSE = true
            cgBuildWideDivision(f)
            try emit(f)
        }
        for (k, s) in constants {
            var b: [UInt8] = []
            for i in 0..<min(k.size, 8) { b.append(UInt8(truncatingIfNeeded: k.lo >> UInt64(8 * i))) }
            if k.size == 16 { for i in 0..<8 { b.append(UInt8(truncatingIfNeeded: k.hi >> UInt64(8 * i))) } }
            let sec = object.section(".rodata.cst\(k.size)", type: asmSHT_PROGBITS, flags: asmSHF_ALLOC | asmSHF_MERGE,
                                     align: k.size, entsize: k.size)
            object.append(sec, b)
            object.define(symbols[Int(s)].object, section: sec, value: 0, size: UInt64(k.size), type: asmSTT_OBJECT)
        }
        constants = []
        return object.finish()
    }
}

struct CgPoolKey: Hashable {
    var lo: UInt64, hi: UInt64, size: Int
}
