// A SIL module into one lib/codegen module: which functions and globals are wanted, under
// which symbols, and their code and data.

extension SlwError { init(_ e: CgError) { self.init(e.message) } }

@inline(__always) func cg<T>(_ body: () throws(CgError) -> T) throws(SlwError) -> T {
    do throws(CgError) { return try body() } catch { throw SlwError(error) }
}

struct SlwOptions {
    var codegen = CgOptions()
    /// The IR's verifier stays on: it is what finds SIL whose definitions don't dominate
    /// their uses.
    /// What is added to the addresses of string literals and static objects: the kernel's
    /// are used through another mapping of its image, because Swift keeps tags in the high
    /// bits (build.sh, FrameAllocator.mapLowerHalf). Metadata and witness tables aren't: what
    /// would keep a tag in their addresses is an error (SlwLayouts.metadataIsHigh).
    var dataAlias: Int64 = 0
    /// Symbols of functions that run before SSE is on, or without saving it: a name, or
    /// `*part*` for all that have it in them. wld checks the same list (`--no-simd`).
    var noSIMD: [String] = []
    /// Elements that need no counting are copied by a loop over words, not by memmove: the
    /// kernel's copies a byte at a time.
    var copiesWords = false
    /// The program has other objects with Swift code: what is public is lowered and can be
    /// called from them, and what they may have a copy of is weak.
    var separate = false
    /// Fill `SlwModule.boxes`.
    var listsBoxes = false
    /// Without `optimized`, functions stay as they are in the source: nothing is inlined.
    init(optimized: Bool = true) { codegen.check = true; codegen.inline = optimized }

    /// What Wiffer's kernel needs. Its entry points are build.sh's.
    static var kernel: SlwOptions {
        var o = SlwOptions()
        o.dataAlias = 0x8000_0000_0000
        o.copiesWords = true
        o.noSIMD = ["kernel_main", "ap_entry", "*kernelEntry*", "*apEnterStack*"]
        return o
    }
}

/// Something that couldn't be lowered, and in which function or global.
struct SlwProblem {
    var item: String
    var message: String
}

final class SlwModule {
    unowned(unsafe) let sil: NsilModule
    let layouts: SlwLayouts
    let module: CgModule
    let code: CgFunction
    private(set) var problems: [SlwProblem] = []
    /// Functions and globals lowered.
    private(set) var helperCount = 0
    private(set) var functionCount = 0, globalCount = 0
    let dataAlias: Int64
    private let noSIMD: [[UInt8]]
    let copiesWords: Bool, separate: Bool
    /// The largest stack frames, largest first.
    private(set) var largestFrames: [(bytes: Int, item: String)] = []

    var signatures: [UnsafeMutableRawPointer: SlwSignature] = [:]
    /// By symbol: the function with a body behind it, if there is one.
    private var bodies: [String: Function] = [:]
    private var functionSymbols: [SwiftObject: Int32] = [:]
    private var wanted: Set<Int32> = []
    private var functionQueue: [Function] = []
    private var globalQueue: [GlobalVariable] = []
    private var shims: [(name: String, function: Function)] = []
    private var strings: [[UInt8]: Int32] = [:]
    /// Code that belongs to no SIL function.
    var helpers: [(symbol: Int32, helper: SlwHelper)] = []
    /// The layouts whose identity is a key in `counters`, `boxMetadata` or `witnessesByLayout`:
    /// if one went away, another one could be at its address and get its functions.
    var keyLayouts: [SlwLayout] = []
    let listsBoxes: Bool
    /// Each allocation of a box or a closure's context: function, metadata, size, and what
    /// has to be released (tools/swallow/silroute/boxes.py compares that with the code).
    var boxes: [String] = []
    var counters: [SlwCountKey: Int32] = [:]
    var forwarders: [SlwForwarderKey: Int32] = [:]
    var vtables: [UInt: NsilVTable]? = nil
    var classMetadata: [UInt: Int32] = [:]
    var boxMetadata: [SlwBoxKey: Int32] = [:]
    /// Into `typeList`.
    var typeMetadata: [UInt: Int] = [:]
    var typeList: [SlwTypeMetadata] = []
    var witnessesByLayout: [SlwBoxKey: Int32] = [:]
    /// The value witnesses of a class instance, once some class's are wanted; -1.
    var referenceWitnesses: Int32 = -1
    /// By protocol; and the symbols by conformance.
    var requirementLists: [UInt: [BridgedWitnessTableEntry]] = [:]
    var wantedEntries: [UInt: Set<Int>] = [:]
    var witnessSymbols: [UnsafeMutableRawPointer: Int32] = [:]
    var witnessTables: [SlwWitnessTable] = []
    var existentialHelpers: Set<Int32> = []
    var keyPathCount = 0, argumentHelpers = 0
    /// KeyPath.swift goes through types as pointers: it copies and destroys values of them and
    /// asks for the cases of an Optional. All metadata must be able to answer.
    var walksKeyPaths = false
    var metadataList: [SlwMetadata] = []
    var methodSlots: [UInt: SlwSlots] = [:]
    /// Per class of `metadataList`: the code of each slot, -1 for a method it hasn't.
    var methodsDone: [[Int32]] = []
    var builtins: [String: CgBuiltin?] = [:]

    /// Bodies one at a time, when they don't all fit: `loadBody` is called before one is
    /// lowered (false: it can't be loaded) and `dropBody` after.
    var loadBody: ((Function) -> Bool)? = nil
    var dropBody: ((Function) -> Void)? = nil
    /// Those that `dropBody` had after they were there from the start: they still count as
    /// functions with a body, or what refers to them would depend on which came first.
    private var dropped: Set<SwiftObject> = []
    func hasBody(_ f: Function) -> Bool { slwHasBody(f) || dropped.contains(SwiftObject(f)) }

    /// `defined`: the functions that have a body, or get one by `loadBody`; nil: those that
    /// have one now.
    init(_ sil: NsilModule, _ layouts: SlwLayouts, _ options: SlwOptions = SlwOptions(), defined: [Function]? = nil) {
        self.sil = sil; self.layouts = layouts
        dataAlias = options.dataAlias
        layouts.metadataIsHigh = options.dataAlias != 0
        listsBoxes = options.listsBoxes
        noSIMD = options.noSIMD.map { Array($0.utf8) }
        copiesWords = options.copiesWords
        separate = options.separate
        module = CgModule(options.codegen)
        code = CgFunction(module)
        for f in defined ?? sil.functions.filter({ slwHasBody($0) }) { bodies[SlwModule.symbolName(f)] = f }
        module.emitted = { [unowned(unsafe) self] in self.note($0) }
    }

    func body(ofSymbol name: String) -> Function? { bodies[name] }

    func problem(_ item: String, _ message: String) { problems.append(SlwProblem(item: item, message: message)) }

    // MARK: Names

    /// What stands in `[name "..."]` among the attributes that NativeSIL only keeps.
    static func attribute(_ name: StaticString, _ list: [BridgedStringRef]) -> String? {
        for a in list {
            let s = Array(UnsafeBufferPointer(start: a.data, count: a.count))
            let n = name.utf8CodeUnitCount
            var at = s.first == 0x5b ? 1 : 0
            guard s.count > at + n, (0 ..< n).allSatisfy({ s[at + $0] == name.utf8Start[$0] }) else { continue }
            at += n
            while at < s.count && (s[at] == 0x20 || s[at] == 0x22) { at += 1 }
            var end = at
            while end < s.count && s[end] != 0x22 && s[end] != 0x5d { end += 1 }
            return String(decoding: s[at ..< end], as: UTF8.self)
        }
        return nil
    }

    static func symbolName(_ f: Function) -> String {
        attribute("asmname", f.nsilOtherAttributes) ?? f.name.string
    }

    /// Other objects may call it by its name.
    private static func isPublic(_ f: Function) -> Bool {
        attribute("asmname", f.nsilOtherAttributes) != nil || f.name.string == "main"
    }

    /// Without `separate` only what has a C name can be seen from other objects.
    private func linkage(_ l: Linkage, _ name: String, isPublic: Bool) -> CgLinkage {
        if !separate { return isPublic ? .external : .internal }
        // Each object has its own copy of what it uses of the standard library.
        for p: StaticString in ["$es", "$eS", "swift_", "_swift_"] where name.utf8.starts(with: UnsafeBufferPointer(start: p.utf8Start, count: p.utf8CodeUnitCount)) { return .weak }
        switch l {
        // Also what the other object has specialized or deserialized as well.
        case .public, .publicNonABI, .package, .packageNonABI: return isPublic ? .external : .weak
        case .shared: return .weakHidden
        case .publicExternal, .packageExternal, .hiddenExternal: return .weak
        case .hidden, .private: return isPublic ? .external : .internal
        }
    }

    /// The symbol of a function that is going to be used.
    func symbol(_ f: Function) throws(SlwError) -> Int32 {
        let key = SwiftObject(f)
        if let s = functionSymbols[key] { return s }
        let name = SlwModule.symbolName(f), body = bodies[name]
        let s = module.symbol(name, body.map { linkage($0.linkage, name, isPublic: SlwModule.isPublic($0)) } ?? .external)
        functionSymbols[key] = s
        if let body {
            // A caller with a declaration of its own must agree on how to call it.
            if body !== f {
                let a = try signature(f.loweredFunctionType.rawType.bridged), b = try signature(body.loweredFunctionType.rawType.bridged)
                if a.isC != b.isC || a.arguments.count != b.arguments.count || a.hidden.count != b.hidden.count { throw SlwError("two different declarations of " + name) }
            }
            if wanted.insert(s).inserted { functionQueue.append(body) }
        } else if let shim = SlwModule.attribute("clang", f.nsilOtherAttributes) {
            module.setLinkage(s, .internal)
            if wanted.insert(s).inserted { shims.append((shim, f)) }
        }
        return s
    }

    func symbol(_ g: GlobalVariable) throws(SlwError) -> Int32 {
        let key = SwiftObject(g)
        if let s = functionSymbols[key] { return s }
        let name = SlwModule.attribute("asmname", g.nsilOtherAttributes) ?? g.name.string
        let isPublic = SlwModule.attribute("asmname", g.nsilOtherAttributes) != nil || g.isDefinedExternally
        let s = module.symbol(name, linkage(g.linkage, name, isPublic: isPublic))
        functionSymbols[key] = s
        if wanted.insert(s).inserted { globalQueue.append(g) }
        return s
    }

    /// The bytes with a zero behind them.
    func string(_ bytes: [UInt8]) throws(SlwError) -> Int32 {
        if let s = strings[bytes] { return s }
        let s = module.symbol(".Lslw.str.\(strings.count)", .internal)
        strings[bytes] = s
        try cg { () throws(CgError) in try self.module.define(CgData(symbol: s, bytes: bytes + [0], align: 1, writable: false)) }
        return s
    }

    // MARK: Running

    func runsWithoutSIMD(_ symbol: String) -> Bool {
        if noSIMD.isEmpty { return false }
        let s = Array(symbol.utf8)
        return noSIMD.contains { p in
            guard p.count > 2, p.first == 0x2a, p.last == 0x2a else { return p == s }
            let part = p[1 ..< p.count - 1]
            return s.count >= part.count && (0 ... s.count - part.count).contains { s[$0 ..< $0 + part.count].elementsEqual(part) }
        }
    }

    private func note(_ f: CgFunction) {
        let bytes = module.stats.frameBytes - frameBytes
        frameBytes += bytes
        if largestFrames.count < 12 || bytes > largestFrames.last!.bytes {
            let k = largestFrames.firstIndex { $0.bytes < bytes } ?? largestFrames.count
            largestFrames.insert((bytes, module.symbols[Int(f.symbol)].name), at: k)
            if largestFrames.count > 12 { largestFrames.removeLast() }
        }
    }
    private var frameBytes = 0

    private func compile() throws(SlwError) {
        try cg { () throws(CgError) in try module.compile(code) }
    }

    /// What a program is linked from: `main`, whatever has a C name, and what is `@used`.
    func isRoot(_ f: Function) -> Bool {
        bodies[SlwModule.symbolName(f)] === f && (SlwModule.isPublic(f) || (separate && f.linkage == .public && !f.isGeneric) || f.nsilFlags.contains(.markedAsUsed))
    }

    /// Lowers the roots and all they lead to. A function that can't be lowered is in
    /// `problems`, and there is no object then.
    func lower(roots: [Function]) {
        // Metadata of other objects must do for all.
        walksKeyPaths = separate
        for f in sil.functions where !walksKeyPaths {
            if let s = SlwModule.attribute("clang", f.nsilOtherAttributes), s.hasSuffix("_enum_tag_single_payload") || s.hasPrefix("_swift_embedded_kp_") { walksKeyPaths = true }
        }
        for f in roots { attempt(SlwModule.symbolName(f)) { () throws(SlwError) in _ = try symbol(f) } }
        while true {
            if let f = functionQueue.popLast() {
                let name = SlwModule.symbolName(f)
                attempt(name) { () throws(SlwError) in
                    if let loadBody, !loadBody(f) { throw SlwError("the body can't be loaded") }
                    defer { if let dropBody { if loadBody == nil { dropped.insert(SwiftObject(f)) }; dropBody(f) } }
                    let l = try SlwFunctionLowering(self, f)
                    try l.run()
                    try compile()
                    functionCount += 1
                }
            } else if let (name, f) = shims.popLast() {
                attempt(name) { () throws(SlwError) in
                    try lowerShim(name, f)
                    try compile()
                    functionCount += 1
                }
            } else if let (s, h) = helpers.popLast() {
                attempt(module.symbols[Int(s)].name) { () throws(SlwError) in
                    try SlwFunctionLowering(self).run(h, s)
                    try compile()
                    helperCount += 1
                }
            } else if let g = globalQueue.popLast() {
                attempt(g.name.string) { () throws(SlwError) in try lowerGlobal(g); globalCount += 1 }
            } else {
                var isNew = false
                attempt("class metadata") { () throws(SlwError) in isNew = try requestMethods() }
                attempt("witness tables") { () throws(SlwError) in if try requestWitnesses() { isNew = true } }
                if !isNew { break }
            }
        }
        attempt("class metadata") { () throws(SlwError) in try writeMetadata() }
        attempt("witness tables") { () throws(SlwError) in try writeWitnessTables() }
        attempt("type metadata") { () throws(SlwError) in try writeTypeMetadata() }
    }

    private func attempt(_ item: String, _ body: () throws(SlwError) -> Void) {
        do throws(SlwError) { try body() } catch { problem(item, error.message) }
    }

    func finish() throws(SlwError) -> [UInt8] {
        if let p = problems.first { throw SlwError(p.item + ": " + p.message) }
        return try cg { () throws(CgError) in try module.finish() }
    }
    /// After finish(): functions that are in the object only as parts of their callers.
    /// References in code that the back end proved unreachable, or passed to a function that
    /// was inlined and doesn't use them: caller, tab, what it referred to.
    var unreached: [String] {
        module.unreached.compactMap { r in
            let to = module.symbols[Int(r.to)].name
            return to.hasPrefix(".L") ? nil : module.symbols[Int(r.from)].name + "\t" + to
        }
    }
    var inlinedAway: [String] { (module.inliner.dropped + module.inliner.unused).map { module.symbols[Int($0)].name } }
}

func slwHasBody(_ f: Function) -> Bool { f.firstBlock != nil }
