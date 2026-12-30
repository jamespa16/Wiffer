// Errors, limits, comments that lie, function types, type tables, mutants.

func bytes(_ s: String) -> [UInt8] { Array(s.utf8) }

/// The first error in a text.
func firstError(_ text: String, mode: StxMode = .source, limits: StxLimits? = nil) -> StxError? {
    let ctx = StxContext(), text = bytes(text)
    var at = 0
    let r = StxReader(ctx, mode: mode, limits: limits ?? StxLimits()) { out in
        let n = min(out.count, text.count - at)
        for i in 0..<n { out[i] = text[at + i] }
        at += n
        return n
    }
    do { while try r.next() != nil {} } catch { return error }
    return nil
}

func errorCases(_ t: Tests) {
    t.section("errors")
    func expect(_ label: String, _ text: String, _ line: Int, _ column: Int, _ message: String, _ limits: StxLimits? = nil) {
        guard let e = firstError(text, limits: limits) else { t.check(false, label, "no error"); return }
        t.equal("\(e.line):\(e.column): \(e.message)", "\(line):\(column): \(message)", label)
    }
    let head = "sil @f : $@convention(thin) () -> () {\nbb0:\n"
    for (label, text, line, column, message) in errorTable(head) { expect(label, text, line, column, message) }

    t.section("limits")
    let deep = "sil @f : $" + String(repeating: "(", count: 5000) + "Int" + String(repeating: ")", count: 5000) + "\n"
    t.equal(firstError(deep).map { "\($0.message)" } ?? "none", "type nested too deeply", "5000 parentheses")
    let options = "sil @f : $" + String(repeating: "Optional<", count: 900) + "Int" + String(repeating: ">", count: 900) + "\n"
    t.check(firstError(options) == nil, "900 levels are fine", firstError(options).map { "\($0.message)" } ?? "")
    var l = StxLimits(); l.instructions = 3
    t.equal(firstError(head + "  %0 = tuple ()\n  %1 = tuple ()\n  %2 = tuple ()\n  return %2 : $()\n}\n", limits: l).map { "\($0.message)" } ?? "none", "too many instructions", "instructions")
    l = StxLimits(); l.blocks = 1
    t.equal(firstError(head + "  br bb1\nbb1:\n  unreachable\n}\n", limits: l).map { "\($0.message)" } ?? "none", "too many blocks", "blocks")
    l = StxLimits(); l.itemBytes = 100
    t.equal(firstError(head + String(repeating: "  %0 = tuple ()\n", count: 20_000) + "}\n", limits: l).map { "\($0.message)" } ?? "none", "item too long", "item size")
    l = StxLimits(); l.names = 70
    t.check(firstError(head + "  %a = tuple ()\n  %b = tuple ()\n  return %b : $()\n}\n", limits: l) != nil, "names")
}

/// The comments upstream derives are recomputed, so a wrong one must show.
func commentCases(_ t: Tests) {
    t.section("derived comments")
    let good = """
    // f
    sil @f : $@convention(thin) (Builtin.Int1) -> () {
    // %0                                             // user: %1
    bb0(%0 : $Builtin.Int1):
      cond_br %0, bb1, bb2                            // id: %1

    bb1:                                              // Preds: bb0
      br bb2                                          // id: %2

    bb2:                                              // Preds: bb1 bb0
      %3 = tuple ()                                   // user: %4
      return %3                                       // id: %4
    } // end sil function 'f'




    """
    func differs(_ text: String) -> Bool {
        let s = roundTrip(StxContext(), bytes(text))
        return s.error != nil || s.differentItems > 0
    }
    t.check(!differs(good), "the original round-trips")
    for (from, to, label) in [("// user: %1", "// user: %2", "wrong user"), ("// user: %4", "// users: %4, %2", "a user too many"),
                              ("  // user: %1", "", "user missing"), ("Preds: bb0", "Preds: bb2", "wrong predecessor"),
                              ("Preds: bb1 bb0", "Preds: bb1", "predecessor missing"), ("// id: %2", "// id: %9", "wrong id"),
                              ("function 'f'", "function 'g'", "wrong end")] {
        t.check(replacing(good, from, to) != good && differs(replacing(good, from, to)), label)
    }
}

func replacing(_ s: String, _ from: String, _ to: String) -> String {
    let b = bytes(s), f = bytes(from)
    var i = 0
    while i + f.count <= b.count {
        if b[i..<(i + f.count)].elementsEqual(f) { return String(decoding: b[..<i] + bytes(to) + b[(i + f.count)...], as: UTF8.self) }
        i += 1
    }
    return s
}

/// The type of the first function in a text.
func functionTypeOf(_ ctx: StxContext, _ type: String) -> StxFunctionType? {
    let r = StxReader(ctx, bytes("sil @f : $\(type)\n"), mode: .source)
    while let i = try? r.next() { if case .function(let f) = i { return ctx.functionType(f.type) } }
    return nil
}

func functionTypes(_ t: Tests) {
    t.section("function types")
    let ctx = StxContext()
    func show(_ p: StxParameter) -> String {
        "\(StxConvention.names[Int(p.convention.rawValue)]) \(ctx.text(p.type))" + p.attributes.map { " [\(ctx.string($0))]" }.joined()
    }
    func describe(_ s: String) -> String {
        guard let f = functionTypeOf(ctx, s) else { return "none" }
        return "\(ctx.string(f.convention))|\(ctx.string(f.callee))|" + f.attributes.map { ctx.string($0) }.joined(separator: ",") + "|"
            + f.parameters.map(show).joined(separator: ",") + "|" + f.yields.map(show).joined(separator: ",") + "|"
            + f.results.map(show).joined(separator: ",") + "|" + (f.error.map(show) ?? "")
    }
    t.equal(describe("@convention(thin) (Int, @guaranteed C, @in_guaranteed T, @inout Int) -> (@out T, @owned C, @error any Error)"),
            "thin||| Int,guaranteed C,in_guaranteed T,inout Int||out T,owned C|error any Error", "parameters, results, error")
    t.equal(describe("@noescape @callee_guaranteed () -> ()"), "|callee_guaranteed|noescape||||", "closure")
    t.equal(describe("@yield_once @convention(method) (@guaranteed C) -> @yields @inout Int"),
            "method||yield_once|guaranteed C|inout Int||", "coroutine")
    t.equal(describe("@convention(witness_method: P) <T where T : P> (@in_guaranteed T) -> Bool"),
            "witness_method|||in_guaranteed T|| Bool|", "witness method")
    t.equal(describe("@convention(thin) () -> (a: Int, b: Bool)"), "thin||||| (a: Int, b: Bool)|", "one result with labels")
    t.equal(describe("@convention(thin) (@in C) -> @lifetime(copy 0) (@out T, @error_indirect E)"), "thin|||in C||out T|error_indirect E", "a lifetime in front of all results")
    t.equal(describe("@yield_once @convention(thin) () -> @yields (Int, Bool)"), "thin||yield_once|| (Int, Bool)||", "one yield that is a tuple")
    let s = functionTypeOf(ctx, "@callee_guaranteed @substituted <A> (@in_guaranteed A) -> @out A for <Int>")
    t.equal(s?.substitutions.map { ctx.text($0) }.joined(separator: ",") ?? "", "Int", "substitutions")
    t.check(s.map { !$0.substitutedSignature.isNone && $0.signature.isNone } ?? false, "substituted signature")
    t.check(functionTypeOf(ctx, "Int") == nil, "not a function")
    t.equal(describe("@convention(method) (@noescape @guaranteed @callee_guaranteed () -> (), @in_constant T) -> @lifetime(borrow 0) @yields @guaranteed N"),
            "method|||guaranteed @noescape @callee_guaranteed () -> (),in T|guaranteed N [lifetime]||", "attributes in another order, an old name")
}

func typeTableCases(_ t: Tests) {
    t.section("type table")
    let ctx = StxContext(), table = StxTypeTable(ctx)
    let header = """
    @frozen public enum Optional<Wrapped> where Wrapped : ~Copyable, Wrapped : ~Escapable {
      case none
      case some(Wrapped)
    }

    @frozen public struct Int {
      @_hasStorage var _value: Builtin.Int64 { get set }
      var doubled: Int { get }
    }

    class Node {
      @_hasStorage final let id: Int { get }
      @_hasStorage weak final var parent: @sil_weak Node? { get set }
      deinit
    }

    struct Pair<A, B> {
      @_hasStorage var a: A { get set }
      @_hasStorage var b: B? { get set }
      @_hasStorage static var count: Node { get set }
      struct Inner {
        @_hasStorage var both: (A, B) { get set }
      }
      typealias Swapped = Pair<B, A>
    }

    struct Raw {
      @_hasStorage unowned(unsafe) var node: @sil_unmanaged Node { get set }
    }

    indirect enum Tree {
      case leaf, node(Tree, Tree)
    }

    enum Flat {
      case a, b(Int), c(x: Int, y: Int)
    }

    struct Handle : ~Copyable {
      @_hasStorage let fd: Int { get }
    }

    extension Pair {
      enum Side { case left, right }
      enum Other {
        case only
      }
    }

    typealias OrderedPair<T> = Pair<T, T> where T : Comparable

    extension OrderedPair {
      struct Range {
        @_hasStorage let low: A { get }
      }
    }

    """
    table.add(bytes(header))
    func type(_ s: String) -> StxType {
        let r = StxReader(ctx, bytes("sil_global @g : $\(s)\n"), mode: .source)
        while let i = try? r.next() { if case .global(let g) = i { return g.type.type } }
        return .none
    }
    t.equal(table.unread, 0, "every line read")
    func show(_ s: String) -> String {
        guard let m = table.members(table.canonical(type(s))) else { return "none" }
        return (m.fields.map { "\(ctx.string($0.name)): \(ctx.text($0.type))" }
                + m.cases.map { ctx.string($0.name) + ($0.payload.isNone ? "" : " \(ctx.text($0.payload))") }).joined(separator: "; ")
    }
    t.equal(show("Pair<Int, Node>"), "a: Int; b: Optional<Node>", "generic fields")
    t.equal(show("Pair<Int, Node>.Inner"), "both: (Int, Node)", "nested in a generic type")
    t.equal(show("Pair<Int, Node>.Swapped"), "a: Node; b: Optional<Int>", "typealias")
    t.equal(show("Int?"), "none; some Int", "sugar")
    t.equal(show("Flat"), "a; b Int; c (x: Int, y: Int)", "cases")
    t.equal(show("Pair<Int, Int>.Other"), "only", "nested in an extension")
    t.equal(show("Pair<Int, Int>.Range"), "low: Int", "nested in an extension of a typealias")
    for (s, want) in [("Int", StxTriviality.trivial), ("Pair<Int, Int>", .trivial), ("Pair<Int, Node>", .nontrivial), ("Node", .nontrivial),
                      ("Raw", .trivial), ("Tree", .nontrivial), ("Flat", .trivial), ("Handle", .nontrivial), ("(Int, Node?)", .nontrivial),
                      ("@convention(thin) (Node) -> ()", .trivial), ("@callee_guaranteed () -> ()", .nontrivial),
                      ("@noescape @callee_guaranteed () -> ()", .trivial), ("any P", .nontrivial), ("Missing", .unknown),
                      ("Pair<Int, Missing>", .unknown), ("Builtin.NativeObject", .nontrivial), ("@thin Int.Type", .trivial)] {
        t.check(table.triviality(type(s)) == want, "triviality of \(s)")
    }
}

/// What a header says besides layouts: signatures, conformances, associated types.
func declarationCases(_ t: Tests) {
    t.section("declarations")
    let ctx = StxContext(), table = StxTypeTable(ctx)
    table.add(bytes("""
    public protocol Seq<Element> {
      associatedtype Element where Self.Element == Self.Iter.Element
      associatedtype Iter : IterP, ~Copyable = Default<Self>
    }

    protocol Coll : Seq where Self.Sub : Coll, Self.Sub == Self.Sub.Sub {
      associatedtype Sub : Seq = Slice<Self> where Self.Sub : Q
    }

    public class List<T, let N : Int> : Base<T>, @unchecked P & Q where T : Coll, T.Sub == Int {
    }

    struct Box<T> : ~Copyable where T : ~Copyable {
    }

    extension Box : Copyable where T : Copyable {
    }

    extension Later : P {
    }

    enum Spaced {
      case one (Int), two, three(Int)
    }

    @objc protocol Remote {
    }

    """))
    func text(_ l: [StxType]) -> String { l.map { ctx.text($0) }.joined(separator: "; ") }
    func clause(_ c: StxType) -> String { text(ctx.elems(c).map { $0.type }) }
    func decl(_ n: String) -> StxTypeDecl { table.decls[table.index(ctx.intern(n))] }
    t.equal(table.unread, 0, "every line read")
    t.equal(decl("Spaced").cases.map { ctx.string($0.name) + ctx.text($0.payload) }.joined(separator: " "), "one(Int) two three(Int)", "a payload after a blank")
    t.check(decl("Remote").isObjC && !decl("Seq").isObjC, "@objc protocol")
    let seq = decl("Seq").associatedTypes, coll = decl("Coll"), list = decl("List")
    t.equal(seq.map { ctx.string($0.name) + ": " + text($0.inherited) + " = " + ctx.text($0.defaultType) + " where " + clause($0.requirements) }.joined(separator: " | "),
            "Element:  =  where Self.Element == Self.Iter.Element | Iter: IterP; ~Copyable = Default<Self> where ", "associated types")
    t.equal(text(coll.inherited) + " where " + clause(coll.requirements), "Seq where Self.Sub : Coll; Self.Sub == Self.Sub.Sub", "a protocol's requirements")
    t.equal(clause(coll.associatedTypes[0].requirements), "Self.Sub : Q", "of an associated type with a default")
    t.equal(ctx.text(list.signature) + " " + text(list.inherited) + " where " + clause(list.requirements),
            "<T, let N : Int> Base<T>; P; Q where T : Coll; T.Sub == Int", "a class")
    t.equal(table.conformances.map { ctx.text($0.type) + "(\($0.decl < 0 ? "later" : "known")): " + ctx.text($0.protocol) + " where " + clause($0.requirements) }.joined(separator: " | "),
            "Box(known): Copyable where T : Copyable | Later(later): P where ", "extensions")
}

/// Hand-written SIL: Swift source, where nothing says which properties are stored.
func sourceDeclarationCases(_ t: Tests) {
    t.section("declarations in source")
    let ctx = StxContext(), table = StxTypeTable(ctx)
    table.add(bytes("""
    struct S { var x: Int; let a, b: C } // one line
    class C { init() {} ; deinit { print("}") } }
    final class D : C {
      weak var up: D?        /* { */
      var n: Int = 5
      var twice: Int { return n * 2 }
      var watched: Int { didSet { n = 1 } }
      func f() -> Int { if n == 1 { return 2 }; return 3 }
      var last: Int
    }
    protocol P { associatedtype A : Q; var p: Int { get }; func g() }
    enum E { indirect case a(E), b; case c }
    struct Outer
    {
      struct Inner { var i: Int }
      static var shared: Int
      var inner: Inner
    }
    struct I { var c = C(); let i = Outer.Inner(i: 1), n = -7
      var d = 1.5; var t = true; var f = { 1 }; var s = "a" }

    """))
    func show(_ n: String) -> String {
        let i = table.index(ctx.intern(n))
        if i < 0 { return "none" }
        let d = table.decls[i]
        return (d.fields.map { ($0.isStatic ? "static " : "") + ctx.string($0.name) + ": " + ctx.text($0.type) } + d.cases.map { ctx.string($0.name) + ctx.text($0.payload) }
                + d.associatedTypes.map { ctx.string($0.name) }).joined(separator: "; ")
    }
    t.equal(table.unread, 0, "everything read")
    t.equal(show("S"), "x: Int; a: C; b: C", "S")
    t.check(show("C") == "" && table.decls[table.index(ctx.intern("C"))].hasDeinit, "C")
    t.equal(show("D"), "up: D?; n: Int; watched: Int; last: Int", "D")
    t.equal(show("P"), "A", "P")
    t.equal(show("E"), "a(E); b; c", "E")
    let access = StxTypeTable(ctx)
    access.add(bytes("public protocol A {}\n@usableFromInline\ninternal struct B {}\nopen class C { public private(set) var x: Int; fileprivate enum D {} }\nstruct E {}\n"))
    t.equal(access.decls.map { ctx.string($0.path) + " \($0.access.rawValue)" }.joined(separator: " "), "A 4 B 4 C 5 C.D 1 E 2", "access levels")
    let more = StxTypeTable(ctx)
    more.add(bytes("""
    enum E { case run([String], stdout: String? = nil), pair(Int = f(1, [2: 3]), String = "),"), box(Box<Int, C> = Box<Int, C>(a < b, { $0 })); case none }
    enum F { case open(Int = (1; case after }
    @frozen @_alignment(16) public struct V { @_hasStorage var x: Int { get } }
    struct W {}

    """))
    t.equal(more.decls.first.map { $0.cases.map { ctx.string($0.name) + ctx.text($0.payload) }.joined(separator: "; ") } ?? "",
            "run([String], stdout: String?); pair(Int, String); box(Box<Int, C>); none", "default values of payloads")
    t.check(more.unread > 0, "one without an end is reported")
    t.equal(more.decls.filter { $0.kind == .struct }.map { "\(ctx.string($0.path)) \($0.alignment)" }.joined(separator: " "), "V 16 W 0", "@_alignment")
    let raw = StxTypeTable(ctx)
    raw.add(bytes("""
    @_rawLayout(size: 4, alignment: 8)
    struct A: ~Copyable {}
    @frozen @_rawLayout(like: T.Rep) public struct B<T> : ~Copyable where T : Q {}
    @_rawLayout(likeArrayOf: Box<T, Int>, count: N, movesAsLike) struct C<T, let N : Int> : ~Copyable {}
    @_rawLayout(likeArrayOf: Int, count: 2) struct D: ~Copyable {}
    @_rawLayout(like) struct Bad {}
    struct E {}

    """))
    t.equal(raw.decls.map { d in
        ctx.string(d.path) + (d.rawLayout.map { " \($0.size) \($0.alignment) \($0.like.isNone ? "-" : ctx.text($0.like)) \($0.count.isNone ? "-" : ctx.text($0.count)) \($0.movesAsLike)" } ?? "")
    }.joined(separator: "; "), "A 4 8 - - false; B 0 0 T.Rep - false; C 0 0 Box<T, Int> N true; D 0 0 Int 2 false; E", "@_rawLayout")
    t.equal(raw.unread, 1, "one that says nothing")
    t.equal(show("I"), "c: C; i: Outer.Inner; d: Double; t: Bool; s: String", "types of initial values")
    t.equal(show("Outer") + " " + show("Outer.Inner"), "static shared: Int; inner: Inner i: Int", "nested")
}

func shadowCases(_ t: Tests) {
    t.section("names declared twice")
    let ctx = StxContext(), table = StxTypeTable(ctx)
    let cell = ctx.internType(.name, name: ctx.intern("Cell"))
    table.add(bytes("struct Cell {\n  @_hasStorage var object: Builtin.NativeObject { get }\n}\nstruct Other {\n}\n"))
    table.endLibrary()
    table.add(bytes("struct Cell {\n  @_hasStorage var glyph: Builtin.Int8 { get }\n}\n"))
    t.equal(ctx.string(table.members(cell)?.fields.first?.name ?? .none), "glyph", "the program's type hides the library's")
    t.check(table.triviality(cell) == .trivial && table.shadowed.count == 1 && table.duplicates == 0, "and it is reported")
    table.add(bytes("typealias Other = Cell\n"))
    t.check(table.canonical(ctx.internType(.name, name: ctx.intern("Other"))) == cell, "a program's typealias hides a library type")
    table.add(bytes("struct Cell {\n}\n"))
    t.equal(table.duplicates, 1, "two in one module are counted")
}

/// The file cut into items, as fuzzer seeds.
func seeds(_ text: [UInt8]) -> [[UInt8]] {
    var out: [[UInt8]] = [], start = 0, i = 0
    while i + 1 < text.count {
        if text[i] == 10 && text[i + 1] == 10 && i - start > 200 {
            out.append(Array(text[start...i + 1])); start = i + 2
        }
        i += 1
    }
    return out.filter { $0.count < 20000 }
}

func fuzz(_ t: Tests, _ texts: [[UInt8]]) {
    t.section("mutants")
    let all = texts.flatMap(seeds)
    var parsed = 0, runs = 0
    for (name, mode) in [("printed", StxMode.printed), ("source", .source)] {
        t.fuzz(name, seeds: all, iterations: 30_000) { m in
            runs += 1
            let ctx = StxContext()
            var limits = StxLimits()
            limits.itemBytes = 1 << 20; limits.instructions = 10_000; limits.names = 100_000; limits.types = 100_000
            var at = 0
            let r = StxReader(ctx, mode: mode, limits: limits) { out in
                let n = min(out.count, m.count - at)
                for i in 0..<n { out[i] = m[at + i] }
                at += n
                return n
            }
            let printer = StxPrinter(ctx), table = StxTypeTable(ctx)
            do {
                while let i = try r.next() {
                    printer.print(i)
                    if case .declaration(let d) = i { table.add(d) }
                    if case .function(let f) = i { _ = ctx.functionType(f.type); _ = table.triviality(f.type) }
                }
                parsed += 1
            } catch {}
        }
    }
    print("  \(all.count) seeds, \(runs) inputs, \(parsed) of them parse")
}
