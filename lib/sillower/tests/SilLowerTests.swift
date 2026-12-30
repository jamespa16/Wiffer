// Programs that swiftc turned into SIL (fixtures/gen.sh), lowered, linked by lib/wld and run
// in lib/codegen's interpreter: they must say what swiftc's own build of them says.
// Then what is an error, and mutants, which must never trap.

let pageAt: UInt64 = 0x1_0080_0000        // fixtures/prelude.swift
let programBase: UInt64 = 0x1_0000_0000

/// A SIL text through the loader and the lowering of `roots` (nil: what a program is linked from).
struct Lowered {
    var errors: [SldError] = []
    var invalid: [String] = []
    var problems: [SlwProblem] = []
    var object: [UInt8]? = nil
    var failure = ""
    var functions = 0
}

/// The standard library's types, for all texts read with this context.
final class Library {
    let ctx = StxContext()
    let types: StxTypeTable
    init(_ text: [UInt8]) {
        types = StxTypeTable(ctx)
        types.add(text)
        types.addShims()
        types.endLibrary()
    }
}

@inline(never) func lowerText(_ library: Library, _ text: [UInt8], _ mode: StxMode, all: Bool = false, verify: Bool = true, drops: Bool = false, _ options: SlwOptions = SlwOptions()) -> Lowered {
    var r = Lowered()
    let reader = StxReader(library.ctx, text, mode: mode)
    var items: [StxItem] = []
    do throws(StxError) { while let i = try reader.next() { items.append(i) } } catch { r.failure = "siltext: \(error.message)"; return r }
    let types = StxTypeTable(copying: library.types)
    for i in items { if case .declaration(let d) = i { types.add(d) } }
    let l = SldLoader(types)
    r.errors = l.load(items)
    if verify {
        let context = NsilContext(l.module)
        for f in l.module.functions where slwHasBody(f) {
            for e in sldVerify(f, context, limit: 3) { r.invalid.append(f.name.string + ": " + e.text) }
        }
    }
    do {
        let m = SlwModule(l.module, SlwLayouts(l.ast), options)
        if drops { m.dropBody = { l.module.eraseBody($0) } }
        m.lower(roots: l.module.functions.filter { all ? slwHasBody($0) : m.isRoot($0) })
        r.problems = m.problems
        r.functions = m.functionCount
        do throws(SlwError) { r.object = try m.finish() } catch { r.failure = error.message }
    }
    withExtendedLifetime(l) {}
    return r
}

/// What the program writes to its page, and how it ends.
func runProgram(_ object: [UInt8]) -> (String, XStop) {
    var o = WLDOptions()
    o.entry = "main"; o.gcSections = true; o.defaultBase = programBase
    let image: WLDOutput
    do throws(WLDError) { image = try wldLink([WLDInput(name: "program.o", bytes: object)], o) } catch { return ("", .error("link: " + error.message)) }
    guard let main = image.symbols["main"] else { return ("", .error("no main")) }
    let m = XMachine(base: programBase, size: 32 << 20, stack: 1 << 20)
    guard m.loadELF(image.bytes) else { return ("", .error("no program")) }
    m.write(pageAt + 8, 8, 1)                   // argc
    m.r[4] = m.stackHigh - 64
    let stop = m.call(main, limit: 400_000_000)
    // Whatever rsp is now, the page may be read.
    m.r[4] = m.stackLow
    var out: [UInt8] = []
    let n = m.mem.loadUnaligned(fromByteOffset: Int(pageAt - programBase), as: UInt64.self)
    for k in 0 ..< min(n, 100_000) { out.append(m.mem.load(fromByteOffset: Int(pageAt - programBase + 16 + k), as: UInt8.self)) }
    return (String(decoding: out, as: UTF8.self), stop)
}

func programTests(_ t: Tests, _ library: Library) {
    t.section("programs against swiftc")
    for (name, end) in [("flow", XStop.trapped), ("layouts", XStop.returned), ("numbers", .trapped), ("objects", .returned), ("values", .returned), ("existentials", .returned), ("structs", .returned), ("paths", .returned)] {
        guard let want = t.readFile("lib/sillower/fixtures/\(name).txt") else { continue }
        for (level, words, inlines) in [("Onone", false, false), ("Onone", false, true), ("Osize", false, false), ("Osize", true, false), ("Osize", false, true)] {
            let what = name + " -" + level + (words ? ", copying words" : "") + (inlines ? ", inlining" : "")
            guard let sil = t.readFile("lib/sillower/fixtures/\(name).\(level).sil") else { continue }
            var options = SlwOptions()
            options.copiesWords = words; options.codegen.inline = inlines
            let r = lowerText(library, sil, .printed, options)
            t.check(r.errors.isEmpty, what + ": loads", r.errors.first?.message ?? "")
            t.check(r.invalid.isEmpty, what + ": is valid SIL", r.invalid.first ?? "")
            guard let object = r.object else { t.check(false, what + ": lowers", r.failure); continue }
            let (out, stop) = runProgram(object)
            t.check(stop == end, what + ": how it ends", describe(stop))
            t.equal(out, String(decoding: want, as: UTF8.self), what + ": what it says")
        }
    }
}

func describe(_ s: XStop) -> String {
    switch s {
    case .running: return "running"
    case .returned: return "returned"
    case .trapped: return "trapped"
    case .stepLimit: return "too long"
    case .error(let e): return e
    }
}

/// Functions for a layout are found by its identity, long after their code was written: no
/// other layout may ever have the same.
func identityTests(_ t: Tests, _ library: Library) {
    t.section("a destroyer for each layout")
    let l = SldLoader(StxTypeTable(copying: library.types)), layouts = SlwLayouts(l.ast), m = SlwModule(l.module, layouts)
    var symbols: [Int32: Int] = [:], counters: Set<Int32> = [], isWrong = false, isShared = true
    do throws(SlwError) {
        for round in 0 ..< 2 {
            for words in 0 ..< 64 {
                let s = try m.boxMetadata(try layouts.context([SlwLayout](repeating: layouts.word, count: words) + [layouts.heapPointer]))
                if round == 0 { if symbols[s] != nil { isWrong = true }; symbols[s] = words } else if symbols[s] != words { isShared = false }
                // Of an enum that nothing else keeps.
                counters.insert(m.counter(.destroy, SlwLayout(.record([]), size: words, align: 1, spare: SlwBits()), inMemory: true))
                // As when they have been written.
                m.helpers.removeAll()
            }
        }
    } catch { t.check(false, "contexts", error.message) }
    t.check(!isWrong && symbols.count == 64, "contexts that differ", "\(symbols.count) of 64")
    t.check(isShared, "equal contexts share one")
    t.equal(counters.count, 128, "layouts that nothing else keeps")
    withExtendedLifetime(l) {}
}

/// The same input gives the same bytes, wherever its objects are in memory.
func repeatTests(_ t: Tests, _ library: Library) {
    t.section("the same twice")
    // Each method is only found once all before it is written, and has a box and closures of
    // its own kind: the layouts of the ones before may be gone by then.
    let n = 24, kinds = ["Builtin.Int64", "Builtin.Int32", "Builtin.Int16", "Builtin.Int8", "Builtin.FPIEEE64", "Builtin.FPIEEE32"]
    var sil = "sil_stage canonical\nimport Builtin\nimport Swift\nimport SwiftShims\nclass C {\n"
    for k in 0 ... n { sil += "  func m\(k)()\n" }
    sil += "  init()\n}\n"
    for k in 0 ..< n {
        // Of the kind z a closure captures k + 1 values, and then the object.
        var body = "  %1 = alloc_box ${ var (" + String(repeating: "Builtin.Int32, ", count: k + 1) + "C, C) }\n", next = 2
        for (z, kind) in kinds.enumerated() {
            let type = "$@convention(thin) (" + String(repeating: kind + ", ", count: k + 1) + "@guaranteed C) -> ()"
            sil += "sil hidden @c\(k)_\(z) : \(type) {\nbb0("
            for i in 0 ... k { sil += "%\(i) : $\(kind), " }
            sil += "%\(k + 1) : $C):\n  %\(k + 2) = tuple ()\n  return %\(k + 2)\n}\n"
            body += "  %\(next) = \(z < 4 ? "integer" : "float")_literal $\(kind), \(z < 4 ? "1" : "0x0")\n  strong_retain %0\n"
            body += "  %\(next + 2) = function_ref @c\(k)_\(z) : \(type)\n  %\(next + 3) = partial_apply [callee_guaranteed] %\(next + 2)("
            body += String(repeating: "%\(next), ", count: k + 1) + "%0) : \(type)\n  strong_release %\(next + 3)\n"
            next += 5
        }
        sil += "sil hidden @m\(k) : $@convention(method) (@guaranteed C) -> () {\nbb0(%0 : $C):\n" + body + "  strong_release %1\n"
        sil += "  %\(next + 1) = class_method %0, #C.m\(k + 1) : (C) -> () -> (), $@convention(method) (@guaranteed C) -> ()\n"
        sil += "  %\(next + 2) = apply %\(next + 1)(%0) : $@convention(method) (@guaranteed C) -> ()\n  %\(next + 3) = tuple ()\n  return %\(next + 3)\n}\n"
    }
    sil += "sil hidden @m\(n) : $@convention(method) (@guaranteed C) -> () {\nbb0(%0 : $C):\n  %1 = tuple ()\n  return %1\n}\n"
    sil += "sil [used] @main : $@convention(thin) () -> () {\nbb0:\n  %0 = alloc_ref $C\n"
    sil += "  %1 = class_method %0, #C.m0 : (C) -> () -> (), $@convention(method) (@guaranteed C) -> ()\n"
    sil += "  %2 = apply %1(%0) : $@convention(method) (@guaranteed C) -> ()\n  strong_release %0\n  %4 = tuple ()\n  return %4\n}\n"
    sil += "sil hidden @d : $@convention(method) (@owned C) -> () {\nbb0(%0 : $C):\n  dealloc_ref %0\n  %2 = tuple ()\n  return %2\n}\nsil_vtable C {\n"
    for k in 0 ... n { sil += "  #C.m\(k): (C) -> () -> () : @m\(k)\n" }
    sil += "  #C.deinit!deallocator: @d\n}\n"
    var texts: [(String, [UInt8], StxMode)] = [("boxes and closures", Array(sil.utf8), .source)]
    // A function with the name of an instruction of bridge.h, called before and after its own code is written.
    var named = "sil_stage canonical\nimport Builtin\nimport Swift\nimport SwiftShims\nsil hidden [noinline] @wm_cli : $@convention(thin) () -> () {\nbb0:\n  %0 = tuple ()\n  return %0\n}\n"
    for k in 0 ... 3 {
        named += "sil \(k == 0 ? "[used]" : "hidden [noinline]") @\(k == 0 ? "main" : "f\(k)") : $@convention(thin) () -> () {\nbb0:\n"
        for (i, callee) in ["f\(k + 1)", "wm_cli"].enumerated() where i == 1 || k < 3 { named += "  %\(2 * i) = function_ref @\(callee) : $@convention(thin) () -> ()\n  %\(2 * i + 1) = apply %\(2 * i)() : $@convention(thin) () -> ()\n" }
        named += "  %4 = tuple ()\n  return %4\n}\n"
    }
    texts.append(("a function called like an instruction", Array(named.utf8), .source))
    for name in ["objects", "existentials", "flow", "layouts", "values", "paths"] {
        if let b = t.readFile("lib/sillower/fixtures/\(name).Osize.sil") { texts.append((name, b, .printed)) }
    }
    var kept: [[UInt8]] = []
    for (n0, (name, text, mode)) in texts.enumerated() {
        let first = lowerText(library, text, mode)
        t.check(first.object != nil, name + ": lowers", first.errors.first?.message ?? first.failure)
        t.check(lowerText(library, text, mode, drops: true).object == first.object, name + ": the same bytes without the bodies that are done")
        for round in 1 ... 3 {
            // Other addresses, and holes of the sizes that objects have.
            for k in 0 ..< 4000 { kept.append([UInt8](repeating: 0, count: 16 + (k * round * 37) % 700)) }
            var j = 0
            kept.removeAll { _ in j += 1; return j % (round + 1) == 0 }
            t.check(lowerText(library, text, mode).object == first.object, name + ": the same bytes", "time \(round + 1)")
        }
        if n0 == 0, let object = first.object {
            // The numbers of the destroyers: one for each kind of box and of closure.
            var names: Set<Int> = []
            let mark = Array(".Lslw.unbox.".utf8)
            for i in 0 ..< max(0, object.count - mark.count) where object[i] == mark[0] && object[i + 6] == mark[6] && object[i ..< i + mark.count].elementsEqual(mark) {
                var x = 0, k = i + mark.count
                while k < object.count, object[k] >= 0x30, object[k] <= 0x39, x < 10_000 { x = 10 * x + Int(object[k] - 0x30); k += 1 }
                names.insert(x)
            }
            t.equal(names.count, (kinds.count + 1) * n, name + ": destroyers")
        }
    }
}

/// What isn't there yet is an error with its name.
func errorTests(_ t: Tests, _ library: Library) {
    t.section("errors")
    let start = "sil_stage canonical\nimport Builtin\nimport Swift\nimport SwiftShims\nclass C { init() }\n"
    func f(_ body: String, _ type: String = "() -> ()", _ arguments: String = "") -> String {
        start + "sil @f : $@convention(thin) " + type + " {\nbb0" + (arguments.isEmpty ? "" : "(" + arguments + ")") + ":\n" + body + "\n}\n"
    }
    func raw(_ what: String) -> String {
        let all = f("  %0 = alloc_stack $R\n  dealloc_stack %0\n  %2 = tuple ()\n  return %2")
        return start + "@_rawLayout(" + what + ") struct R : ~Copyable { }\n" + String(all.dropFirst(start.count))
    }
    /// A class method called by the name `method`: D's table has it as the one that it overrides.
    func method(_ name: String, _ entries: String) -> String {
        "sil_stage canonical\nimport Builtin\nimport Swift\nimport SwiftShims\nclass C { init(); func m(); func n() }\nclass D : C { override func m(); func n(_ x: Builtin.Int64) }\n"
            + "sil @f : $@convention(thin) (@guaranteed D) -> () {\nbb0(%0 : $D):\n  %1 = class_method %0, #\(name) : (D) -> () -> (), $@convention(method) (@guaranteed D) -> ()\n"
            + "  %2 = apply %1(%0) : $@convention(method) (@guaranteed D) -> ()\n  return %2\n}\n"
            + "sil @g : $@convention(method) (@guaranteed D) -> () {\nbb0(%0 : $D):\n  %1 = tuple ()\n  return %1\n}\n"
            + "sil @d : $@convention(method) (@owned D) -> () {\nbb0(%0 : $D):\n  dealloc_ref %0\n  %2 = tuple ()\n  return %2\n}\n"
            + "sil_vtable D {\n\(entries)  #D.deinit!deallocator: @d\n}\n"
    }
    /// The same among overloads; `second` is the type of the other one's implementation.
    func overload(_ entries: String, second: String = "(Builtin.Int64, @guaranteed D) -> ()") -> String {
        let all = method("D.m", entries).split(separator: "\n", omittingEmptySubsequences: false).map { line in
            line.hasPrefix("class C ") ? "class C { init(); func m(); func m(_ x: Builtin.Int64) }"
                : line.hasPrefix("class D ") ? "class D : C { override func m(); override func m(_ x: Builtin.Int64) }" : String(line)
        }.joined(separator: "\n")
        let n = second.hasPrefix("(Builtin") ? 1 : 0
        return all + "sil @h : $@convention(method) \(second) {\nbb0(" + (n == 1 ? "%0 : $Builtin.Int64, " : "") + "%\(n) : $D):\n  %\(n + 1) = tuple ()\n  return %\(n + 1)\n}\n"
    }
    /// A requirement that is generic over a class, of a protocol for classes or for all types.
    func requirement(_ bound: String, _ convention: String, _ opened: String) -> String {
        "sil_stage canonical\nimport Builtin\nimport Swift\nimport SwiftShims\nprotocol V : AnyObject { }\nprotocol P\(bound) { func f<T>(_ t: T) where T : V }\n"
            + "sil @f : $@convention(thin) (@guaranteed any V, \(convention) any P) -> () {\nbb0(%0 : $any V, %1 : $\(bound.isEmpty ? "*" : "")any P):\n  %2 = open_existential_ref %0 to $@opened(1, any V) Self\n  %3 = \(opened) %1 to $\(bound.isEmpty ? "*" : "")@opened(2, any P) Self\n"
            + "  %4 = witness_method $@opened(2, any P) Self, #P.f : <Self where Self : P><T where T : V> (Self) -> (T) -> (), %3 : $\(bound.isEmpty ? "*" : "")@opened(2, any P) Self : $@convention(witness_method: P) <τ_0_0 where τ_0_0 : P><τ_1_0 where τ_1_0 : V> (@guaranteed τ_1_0, \(convention) τ_0_0) -> ()\n"
            + "  %5 = apply %4<@opened(2, any P) Self, @opened(1, any V) Self>(%2, %3) : $@convention(witness_method: P) <τ_0_0 where τ_0_0 : P><τ_1_0 where τ_1_0 : V> (@guaranteed τ_1_0, \(convention) τ_0_0) -> ()\n  %6 = tuple ()\n  return %6\n}\n"
            + "struct S : P { func f<T>(_ t: T) where T : V }\nfinal class K : P { init(); func f<T>(_ t: T) where T : V }\nsil_witness_table \(bound.isEmpty ? "S" : "K"): P module m {\n  method #P.f: <Self where Self : P><T where T : V> (Self) -> (T) -> () : nil\n}\nfinal class Z : V { init() }\nsil_witness_table Z: V module m {\n}\n"
    }
    func path(_ pattern: String) -> String {
        "sil_stage canonical\nimport Builtin\nimport Swift\nimport SwiftShims\nstruct S { var a: Int }\n"
            + "sil @f : $@convention(thin) () -> () {\nbb0:\n  %0 = keypath $WritableKeyPath<S, Int>, (root $S; \(pattern))\n  strong_release %0\n  %2 = tuple ()\n  return %2\n}\n"
    }
    let cases: [(String, String)] = [
        (method("D.m", "  #C.m: (C) -> () -> () : @g [override]\n"), ""),
        (method("D.m", ""), "f: class_method: a method that isn't in the sil_vtable of D"),
        (method("D.m", "  #C.n: (C) -> () -> () : @g [override]\n"), "f: class_method: a method that isn't in the sil_vtable of D"),
        // Overloads: the type of the implementation says which one is overridden.
        (overload("  #C.m: (C) -> () -> () : @g [override]\n  #C.m: (C) -> (Builtin.Int64) -> () : @h [override]\n"), ""),
        (overload("  #C.m: (C) -> () -> () : @g [override]\n  #C.n: (C) -> () -> () : @h [override]\n", second: "(@guaranteed D) -> ()"), ""),
        (overload("  #C.m: (C) -> (Builtin.Int64) -> () : @h [override]\n  #C.m: (C) -> (Builtin.Int64) -> () : @h [override]\n"), "f: class_method: a method that isn't in the sil_vtable of D"),
        // Labels would tell these apart, but SIL text doesn't have them.
        (overload("  #D.m: (D) -> () -> () : @g\n  #D.m: (D) -> () -> () : @h\n", second: "(@guaranteed D) -> ()"), "f: class_method: a method that could be several in the sil_vtable of D"),
        (overload("  #C.m: (C) -> () -> () : @g [override]\n  #C.m: (C) -> (Builtin.Int64) -> () : @h [override]\n", second: "(@guaranteed D) -> ()"), "f: class_method: a method that could be several in the sil_vtable of D"),
        // A witness that wants to be told what T is; the caller can't know that it does if the
        // protocol isn't for classes only.
        (requirement(" : AnyObject", "@guaranteed", "open_existential_ref"), ""),
        (requirement("", "@in_guaranteed", "open_existential_addr immutable_access"), "f: apply: a requirement that is generic itself, of a protocol that isn't for classes"),
        (f("  %1 = tuple ()\n  return %1", "<T> (@guaranteed T) -> ()", "%0 : $T"), "f: a generic function type: @convention(thin) <τ_0_0> (@guaranteed τ_0_0) -> ()"),
        (path("stored_property #S.a : $Int"), "f: keypath: no sil_vtable for WritableKeyPath<S, Int>"),
        (path("optional_force : $Int"), "f: keypath: not an optional: S"),
        (path("tuple_element #0 : $Int"), "f: keypath: S is not a tuple"),
        (raw("size: 12, alignment: 4"), ""),
        (raw("size: 0, alignment: 1"), ""),
        (raw("like: Int32"), ""),
        (raw("size: 12, alignment: 3"), "f: alloc_stack: the raw layout of R is not known"),
        (f("  %0 = tuple ()\n  return %0"), ""),
        (f("  unreachable"), ""),
        (f("  %0 = tuple ()"), "f: a block that ends without a terminator"),
        (f("  strong_retain %0\n  %2 = tuple ()\n  return %2", "(@guaranteed C) -> ()", "%0 : $C"), ""),
        (f("  %0 = alloc_ref $C\n  %1 = tuple ()\n  return %1"), "f: alloc_ref: no sil_vtable for C"),
        (f("  %1 = builtin \"nonsense\"(%0) : $Builtin.Int64\n  %2 = tuple ()\n  return %2", "(Builtin.Int64) -> ()", "%0 : $Builtin.Int64"), "f: builtin: nonsense: not supported"),
    ]
    for (sil, want) in cases {
        let r = lowerText(library, Array(sil.utf8), .source, all: true)
        t.check(r.errors.isEmpty, "loads", r.errors.first?.message ?? "")
        t.equal(r.failure, want, "error")
        t.check((r.object != nil) == want.isEmpty, "an object only without errors")
    }
}

/// Metadata lies in the high half in the kernel, where bits are set that are spare in other
/// programs: an enum that would keep its tag there is an error, by name.
func highMetadataTests(_ t: Tests, _ library: Library) {
    t.section("enums of metatypes in the kernel")
    let types = """
        sil_stage canonical
        import Builtin
        import Swift
        import SwiftShims
        class C { init() }
        protocol P : AnyObject { }
        struct S { var a: Int8; var t: C.Type }
        struct W { var n: Int; var t: C.Type }
        enum Two { case a(C.Type); case b(C.Type) }
        enum Inside { case a(S); case b(S); case none }
        enum Beside { case a(C, C.Type); case b(C, C.Type) }
        enum Mixed { case a(C.Type); case b(C) }
        enum Generic<T> { case a(T.Type); case b(T.Type) }
        enum Plain<T> { case a(T); case b(T) }
        enum Around { case a(Two); case none }
        enum Tables { case a(any P); case b(any P) }
        enum One { case a(C.Type); case b; case c }
        enum Longer { case a(W); case b(Int) }
        enum Word { case a(C.Type); case b(Int) }

        """
    let kernel = "keeps its tag in a metatype's or witness table's bits, which are set in the kernel"
    // The type; which enum the kernel's options have an error for.
    let cases: [(String, String)] = [
        ("Two", "Two"), ("Inside", "Inside"), ("Beside", "Beside"), ("Mixed", "Mixed"), ("Generic<Int>", "Generic<Int>"),
        ("Longer", "Longer"), ("Around", "Two"), ("Tables", "Tables"), ("Optional<Two>", "Two"),
        ("Optional<Optional<Optional<Int.Type>>>", ""), ("Optional<S>", ""), ("One", ""), ("Word", ""), ("Plain<C.Type>", ""),
    ]
    for (type, bad) in cases {
        let text = types + "sil @f : $@convention(thin) () -> () {\nbb0:\n  %0 = alloc_stack $\(type)\n  dealloc_stack %0\n  %2 = tuple ()\n  return %2\n}\n"
        for options in [SlwOptions(), .kernel] {
            let r = lowerText(library, Array(text.utf8), .source, all: true, options), isKernel = options.dataAlias != 0
            t.equal(r.errors.first?.message ?? r.invalid.first ?? "", "", type + " loads")
            t.equal(r.failure, !isKernel || bad.isEmpty ? "" : "f: alloc_stack: the enum " + bad + " " + kernel, type + (isKernel ? " in the kernel" : ""))
        }
    }
}

/// The functions of bridge.h: an instruction where they are called (memmove is two of
/// them a byte), a function only if there are branches in them or it is a value.
func machineTests(_ t: Tests, _ library: Library) {
    t.section("bridge.h")
    func program(read type: String, _ body: String) -> String {
        """
        sil_stage canonical
        import Builtin
        import Swift
        import SwiftShims
        sil shared [asmname "wm_mmio_read8"] [clang wm_mmio_read8] @r : $@convention(c) (Optional<UnsafeRawPointer>) -> \(type)
        sil shared [asmname "wm_mmio_write8"] [clang wm_mmio_write8] @w : $@convention(c) (Optional<UnsafeMutableRawPointer>, \(type)) -> ()
        sil shared [asmname "wm_rdseed"] [clang wm_rdseed] @s : $@convention(c) (Optional<UnsafeMutablePointer<UInt64>>) -> Int32
        sil @f : $@convention(thin) (Optional<UnsafeRawPointer>, Optional<UnsafeMutableRawPointer>, Optional<UnsafeMutablePointer<UInt64>>) -> () {
        bb0(%0 : $Optional<UnsafeRawPointer>, %1 : $Optional<UnsafeMutableRawPointer>, %2 : $Optional<UnsafeMutablePointer<UInt64>>):
        \(body)
          %9 = tuple ()
          return %9
        }

        """
    }
    let copy = """
          %3 = function_ref @r : $@convention(c) (Optional<UnsafeRawPointer>) -> TYPE
          %4 = apply %3(%0) : $@convention(c) (Optional<UnsafeRawPointer>) -> TYPE
          %5 = function_ref @w : $@convention(c) (Optional<UnsafeMutableRawPointer>, TYPE) -> ()
          %6 = apply %5(%1, %4) : $@convention(c) (Optional<UnsafeMutableRawPointer>, TYPE) -> ()
        """
    let seed = """
          %3 = function_ref @s : $@convention(c) (Optional<UnsafeMutablePointer<UInt64>>) -> Int32
          %4 = apply %3(%2) : $@convention(c) (Optional<UnsafeMutablePointer<UInt64>>) -> Int32
        """
    func typed(_ s: String, _ type: String) -> String {
        s.split(separator: "\n").map { l in
            guard let r = l.utf8.firstIndex(of: UInt8(ascii: "T")), l[r...].utf8.starts(with: "TYPE".utf8) else { return String(l) }
            return String(l[..<r]) + type + String(l[l.utf8.index(r, offsetBy: 4)...])
        }.joined(separator: "\n")
    }
    func has(_ object: [UInt8]?, _ name: String) -> Bool {
        guard let o = object else { return false }
        let n = Array(name.utf8)
        return o.count >= n.count && (0 ... o.count - n.count).contains { o[$0] == n[0] && o[$0 ..< $0 + n.count].elementsEqual(n) }
    }
    let r = lowerText(library, Array(program(read: "UInt8", typed(copy, "UInt8")).utf8), .source, all: true)
    t.equal(r.errors.first?.message ?? r.failure, "", "a byte copied")
    t.check(r.object != nil && r.functions == 1 && !has(r.object, "wm_"), "no function and no call for an instruction")
    let s = lowerText(library, Array(program(read: "UInt8", seed).utf8), .source, all: true)
    t.equal(s.errors.first?.message ?? s.failure, "", "a random number")
    t.check(s.functions == 2 && has(s.object, "wm_rdseed"), "a function where there are branches")
    let w = lowerText(library, Array(program(read: "UInt16", typed(copy, "UInt16")).utf8), .source, all: true)
    t.equal(w.failure, "f: apply: another declaration than bridge.h has", "another declaration")
}

/// Key path accessors called by their names, as when a key path is a literal: they have the
/// words for captured arguments that SIL doesn't show.
func accessorTests(_ t: Tests, _ library: Library) {
    t.section("key path accessors called directly")
    func program(_ want: Int) -> String {
        let int = "Builtin.Int64", get = "$@convention(keypath_accessor_getter) (@in_guaranteed Builtin.Int64) -> @out Builtin.Int64"
        let set = "$@convention(keypath_accessor_setter) (@in_guaranteed Builtin.Int64, @inout Builtin.Int64) -> ()"
        let put = "$@convention(keypath_accessor_setter) (@in_guaranteed Builtin.Int64, @inout Builtin.Int64, @in_guaranteed Builtin.Int64) -> ()"
        func sum(_ a: String, _ b: String) -> String { "builtin \"add_Int64\"(\(a), \(b)) : $Builtin.Int64" }
        return """
        sil_stage canonical
        import Builtin
        import Swift
        import SwiftShims
        sil @get : \(get) {
        bb0(%0 : $*\(int), %1 : $*\(int)):
          %2 = load %1
          %3 = integer_literal $\(int), 1
          %4 = \(sum("%2", "%3"))
          store %4 to %0
          %6 = tuple ()
          return %6
        }
        sil @set : \(set) {
        bb0(%0 : $*\(int), %1 : $*\(int)):
          %2 = load %0
          store %2 to %1
          %4 = tuple ()
          return %4
        }
        sil @put : \(put) {
        bb0(%0 : $*\(int), %1 : $*\(int), %2 : $*\(int)):
          %3 = load %0
          %4 = load %2
          %5 = \(sum("%3", "%4"))
          store %5 to %1
          %7 = tuple ()
          return %7
        }
        sil @main : $@convention(thin) () -> () {
        bb0:
          %0 = alloc_stack $\(int)
          %1 = alloc_stack $\(int)
          %2 = integer_literal $\(int), 40
          store %2 to %0
          %4 = function_ref @set : \(set)
          %5 = apply %4(%0, %1) : \(set)
          %6 = function_ref @put : \(put)
          %7 = apply %6(%1, %1, %0) : \(put)
          %8 = function_ref @get : \(get)
          %9 = apply %8(%0, %1) : \(get)
          %10 = load %0
          %11 = integer_literal $\(int), \(want)
          %12 = builtin "cmp_ne_Int64"(%10, %11) : $Builtin.Int1
          cond_fail %12, "wrong"
          dealloc_stack %1
          dealloc_stack %0
          %16 = tuple ()
          return %16
        }

        """
    }
    for (want, end) in [(81, XStop.returned), (82, .trapped)] {
        let r = lowerText(library, Array(program(want).utf8), .source, all: true)
        t.equal(r.errors.first?.message ?? r.invalid.first ?? r.failure, "", "lowers")
        guard let o = r.object else { continue }
        let stop = runProgram(o).1
        t.check(stop == end, "40 + 40 + 1 is \(want)", describe(stop))
    }
}

/// What the optimizer leaves none of, but -Onone does: switch_value, the builtin
/// COWBufferForReading and mark_dependence_addr.
func unoptimizedTests(_ t: Tests, _ library: Library) {
    t.section("instructions that only -Onone leaves")
    let start = "sil_stage canonical\nimport Builtin\nimport Swift\nimport SwiftShims\nclass C { init() }\n"
    /// Says by a digit in `cases` which way each of `values` goes; the default is the last way.
    func choice(_ type: String, _ literals: [String], hasDefault: Bool, _ values: [(String, Int)]) -> String {
        let n = literals.count, ways = n + (hasDefault ? 1 : 0)
        var s = start + "sil @choose : $@convention(thin) (\(type)) -> Builtin.Int64 {\nbb0(%0 : $\(type)):\n"
        for (k, l) in literals.enumerated() { s += "  %\(k + 1) = integer_literal $\(type), \(l)\n" }
        s += "  switch_value %0"
        for k in 0 ..< n { s += ", case %\(k + 1): bb\(k + 1)" }
        s += (hasDefault ? ", default bb\(n + 1)" : "") + "\n"
        for k in 0 ..< ways { s += "bb\(k + 1):\n  %\(n + 1 + k) = integer_literal $Builtin.Int64, \(k)\n  br bb\(ways + 1)(%\(n + 1 + k))\n" }
        s += "bb\(ways + 1)(%\(n + ways + 1) : $Builtin.Int64):\n  return %\(n + ways + 1)\n}\n"
        s += "sil @main : $@convention(thin) () -> () {\nbb0:\n  %0 = function_ref @choose : $@convention(thin) (\(type)) -> Builtin.Int64\n"
        var r = 1
        for (v, way) in values {
            s += "  %\(r) = integer_literal $\(type), \(v)\n  %\(r + 1) = apply %0(%\(r)) : $@convention(thin) (\(type)) -> Builtin.Int64\n"
            s += "  %\(r + 2) = integer_literal $Builtin.Int64, \(way)\n  %\(r + 3) = builtin \"cmp_ne_Int64\"(%\(r + 1), %\(r + 2)) : $Builtin.Int1\n  cond_fail %\(r + 3), \"wrong\"\n"
            r += 5
        }
        return s + "  %\(r) = tuple ()\n  return %\(r)\n}\n"
    }
    func ends(_ sil: String, _ want: XStop, _ what: String) {
        for inlines in [false, true] {
            var options = SlwOptions()
            options.codegen.inline = inlines
            let r = lowerText(library, Array(sil.utf8), .source, all: true, options)
            t.equal(r.errors.first?.message ?? r.invalid.first ?? r.failure, "", what + " lowers")
            guard let o = r.object else { continue }
            let stop = runProgram(o).1
            t.check(stop == want, what, describe(stop))
        }
    }
    let some = ["3", "-1", "70000", "4", "5", "6", "-2147483648"]
    let ways = [("3", 0), ("-1", 1), ("70000", 2), ("4", 3), ("5", 4), ("6", 5), ("-2147483648", 6), ("0", 7), ("7", 7), ("2147483647", 7)]
    ends(choice("Builtin.Int32", some, hasDefault: true, ways), .returned, "seven numbers and a default")
    ends(choice("Builtin.Int32", some, hasDefault: true, [("5", 5)]), .trapped, "another way is noticed")
    ends(choice("Builtin.Int64", ["-1", "4294967295"], hasDefault: true, [("-1", 0), ("4294967295", 1), ("0", 2)]), .returned, "64 bits")
    ends(choice("Builtin.Int8", ["-128", "127", "0"], hasDefault: true, [("-128", 0), ("127", 1), ("0", 2), ("-1", 3)]), .returned, "8 bits")
    ends(choice("Builtin.Int1", ["-1", "0"], hasDefault: false, [("-1", 0), ("0", 1)]), .returned, "both of a bit, without a default")
    ends(choice("Builtin.Int1", ["-1"], hasDefault: true, [("-1", 0), ("0", 1)]), .returned, "one case and a default")
    ends(choice("Builtin.Int21", ["-1", "65"], hasDefault: true, [("-1", 0), ("65", 1), ("66", 2)]), .returned, "21 bits")
    let wide = lowerText(library, Array(choice("Builtin.Int128", ["1"], hasDefault: true, []).utf8), .source, all: true)
    t.equal(wide.errors.first?.message ?? wide.failure, "choose: switch_value: a value of one scalar was expected", "128 bits")

    for (offset, end) in [(0, XStop.returned), (8, .trapped)] {
        ends(start + """
        sil @main : $@convention(thin) () -> () {
        bb0:
          %0 = alloc_stack $Builtin.Int64
          %1 = address_to_pointer %0 to $Builtin.RawPointer
          %2 = raw_pointer_to_ref %1 to $C
          %3 = builtin "COWBufferForReading"<C>(%2) : $C
          mark_dependence_addr %0 on %3
          %5 = ref_to_raw_pointer %3 to $Builtin.RawPointer
          %6 = integer_literal $Builtin.Word, \(offset)
          %7 = index_raw_pointer %5, %6
          %8 = builtin "cmp_eq_RawPointer"(%1, %7) : $Builtin.Int1
          %9 = integer_literal $Builtin.Int1, -1
          %10 = builtin "xor_Int1"(%8, %9) : $Builtin.Int1
          cond_fail %10, "another object"
          dealloc_stack %0
          %13 = tuple ()
          return %13
        }

        """, end, "a buffer for reading is the buffer, and \(offset)")
    }
}

/// One word in place of another of its kind: most of these load.
func swapped(_ s: [UInt8], _ count: Int, _ rng: inout TestRandom) -> [UInt8] {
    var words: [Range<Int>] = [], i = 0
    func isWord(_ c: UInt8) -> Bool { c >= 0x30 && c <= 0x39 || c >= 0x41 && c <= 0x5a || c >= 0x61 && c <= 0x7a || c == 0x5f }
    while i < s.count {
        let from = i
        if s[i] == 0x25 || s[i] == 0x24 || s[i] == 0x40 || s[i] == 0x23 { i += 1 }
        while i < s.count && isWord(s[i]) { i += 1 }
        if i > from { words.append(from ..< i) } else { i += 1 }
    }
    var changes: [(at: Range<Int>, with: Range<Int>)] = []
    for _ in 0 ..< count {
        let k = rng.below(words.count), a = words[k]
        // From nearby: a value of another function is never defined.
        for _ in 0 ..< 40 {
            let b = words[max(0, min(words.count - 1, k + rng.below(120) - 60))]
            if s[a.lowerBound] == s[b.lowerBound] && !s[a].elementsEqual(s[b]) { changes.append((a, b)); break }
        }
    }
    changes.sort { $0.at.lowerBound < $1.at.lowerBound }
    var out: [UInt8] = [], from = 0
    out.reserveCapacity(s.count + 1000)
    for c in changes where c.at.lowerBound >= from {
        out += s[from ..< c.at.lowerBound]; out += s[c.with]
        from = c.at.upperBound
    }
    return out + s[from...]
}

/// The text up to its first function, then each function.
func splitFunctions(_ sil: [UInt8]) -> [[UInt8]] {
    let mark = Array("\nsil ".utf8)
    var out: [[UInt8]] = [], from = 0, i = 0
    while i + 5 < sil.count {
        if sil[i] == 10 && sil[i ..< i + 5].elementsEqual(mark) { out.append(Array(sil[from ... i])); from = i + 1 }
        i += 1
    }
    return out + [Array(sil[from...])]
}

func mutants(_ t: Tests, _ text: [UInt8]) {
    t.section("mutants")
    var library = Library(text), rng = TestRandom(seed: 0x51_10e4)
    var changed = 0, lowered = 0, refused = 0, unloaded = 0, causes: [String: Int] = [:]
    func parses(_ f: [UInt8]) -> Bool {
        let r = StxReader(library.ctx, f, mode: .source)
        do { while try r.next() != nil {} } catch { return false }
        return true
    }
    for name in ["values.Onone", "values.Osize", "numbers.Osize", "paths.Osize"] {
        guard let sil = t.readFile("lib/sillower/fixtures/\(name).sil") else { continue }
        let parts = splitFunctions(sil)
        for k in 0 ..< 40 {
            if k % 10 == 9 { library = Library(text) }
            // The declarations stay, and a function with a syntax error stays as it was: one
            // would keep the whole text from being read.
            var m = parts[0]
            for f in parts[1...] {
                let x = f.count > 200 ? swapped(f, 1 + rng.below(3), &rng) : f
                if x != f && parses(x) { m += x; changed += 1 } else { m += f }
            }
            let r = lowerText(library, m, .source, all: true, verify: false)
            lowered += r.functions; refused += r.problems.count; unloaded += r.errors.count
            for p in r.problems { causes[p.message, default: 0] += 1 }
        }
    }
    print("  \(changed) functions changed: \(unloaded) not loaded; \(lowered) lowered, \(refused) refused in \(causes.count) ways")
    t.check(changed >= 1500 && lowered >= 3000 && refused >= 300, "the mutants get to the lowering")
}

func libTests(_ t: Tests) {
    guard let text = t.readFile("lib/silload/fixtures/Swift.decls") else { return }
    let library = Library(text)
    errorTests(t, library)
    highMetadataTests(t, library)
    identityTests(t, library)
    repeatTests(t, library)
    machineTests(t, library)
    accessorTests(t, library)
    unoptimizedTests(t, library)
    programTests(t, library)
    mutants(t, text)
}
