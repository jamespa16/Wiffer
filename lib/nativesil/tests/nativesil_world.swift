// The module that hand-built tests use, and helpers to fill it. lib/silopt's tests use it, too.

/// The module must outlive every reference to something in it: a release of a node after
/// its module has gone touches freed memory. So the world belongs to the caller.
@inline(never) func ntRun(_ t: Tests, _ test: (Tests, NtWorld) -> Void) {
    let w = NtWorld()
    test(t, w)
    withExtendedLifetime(w) {}
}

/// struct Int { var _value: Builtin.Int64 }, enum Optional<T>, class C { x: Int; next: Optional<C> },
/// class D: C, struct Pair { a: C; b: Int }, protocol P.
final class NtWorld {
    let main: ModuleDecl
    let int, optC, pair, bool: Type
    let c, d: Type
    let i1, i64: Type
    let pairDecl: StructDecl, classDecl: ClassDecl, subDecl: ClassDecl, protoDecl: ProtocolDecl
    let optionalDecl: EnumDecl
    // Last, because fields are released in order: the others live in these.
    let module: NsilModule
    let ast: NsilASTContext

    init() {
        ast = NsilASTContext()
        let swiftModule = ast.makeModule("Swift")
        main = ast.makeModule("main")
        let b64 = ast.builtinInteger(width: 64), b1 = ast.builtinInteger(width: 1)
        i64 = BridgedType(b64).type
        i1 = BridgedType(b1).type
        let intDecl = ast.makeStruct("Int", in: swiftModule)
        _ = intDecl.nsilSetFields([("_value", b64, false)])
        let boolDecl = ast.makeStruct("Bool", in: swiftModule)
        _ = boolDecl.nsilSetFields([("_value", b1, false)])
        let param = ast.genericParam(depth: 0, index: 0)
        optionalDecl = ast.makeEnum("Optional", in: swiftModule, ast.genericSignature([param]))
        _ = optionalDecl.nsilSetCases([("none", nil), ("some", param)])
        protoDecl = ast.makeProtocol("P", in: main)
        classDecl = ast.makeClass("C", in: main)
        let cType = ast.nominalType(classDecl), intType = ast.nominalType(intDecl)
        let optType = ast.nominalType(optionalDecl, [cType])
        _ = classDecl.nsilSetFields([("x", intType, false), ("next", optType, false)])
        subDecl = ast.makeClass("D", in: main, superclass: cType)
        _ = subDecl.nsilSetFields([("y", intType, true)])
        pairDecl = ast.makeStruct("Pair", in: main)
        _ = pairDecl.nsilSetFields([("a", cType, false), ("b", intType, false)])
        int = BridgedType(intType).type
        bool = BridgedType(ast.nominalType(boolDecl)).type
        optC = BridgedType(optType).type
        c = BridgedType(cType).type
        d = BridgedType(ast.nominalType(subDecl)).type
        pair = BridgedType(ast.nominalType(pairDecl)).type
        module = NsilModule(ast, swiftModule: main)
    }

    func functionType(_ parameters: [(Type, BridgedArgumentConvention)], _ results: [(Type, BridgedResultConvention)],
                      error: Type? = nil, _ configure: (NsilFunctionInfo) -> Void = { _ in }) -> BridgedASTType {
        let f = NsilFunctionInfo()
        f.representation = .Thin
        f.parameters = parameters.map { BridgedParameterInfo($0.0.bridged.getCanType(), $0.1) }
        f.results = results.map { BridgedResultInfo($0.0.bridged.getCanType(), $0.1) }
        f.errorResult = error.map { BridgedResultInfo($0.bridged.getCanType(), .Owned) }
        configure(f)
        return ast.silFunctionType(f)
    }

    /// A function with an entry block that has the arguments of its type.
    func function(_ name: String, _ parameters: [(Type, BridgedArgumentConvention)], _ results: [(Type, BridgedResultConvention)] = [],
                  error: Type? = nil, _ configure: (NsilFunctionInfo) -> Void = { _ in }) -> NtFunction {
        let f = module.makeFunction(name, functionType(parameters, results, error: error, configure))!
        return NtFunction(self, f)
    }
    var empty: Type { BridgedType(ast.tupleType([])).type }
}

final class NtFunction {
    let world: NtWorld
    let f: Function
    let native: NsilContext
    let context: NsilPassContext
    let entry: BasicBlock

    init(_ w: NtWorld, _ f: Function) {
        world = w
        self.f = f
        native = NsilContext(w.module, function: f)
        context = NsilPassContext(native)
        entry = f.appendNewBlock(context)
        for type in nsilArgumentTypes(f.bridged.node.nsilType, w.module.hasLoweredAddresses) { _ = entry.addFunctionArgument(type: type.type, context) }
    }
    func args(_ i: Int) -> Value { entry.arguments[i] }
    func block() -> BasicBlock { f.appendNewBlock(context) }
    func at(_ b: BasicBlock) -> Builder { Builder(atEndOf: b, location: f.location, context) }
    var b: Builder { at(entry) }
    /// `return ()`
    func ret(_ block: BasicBlock? = nil) {
        let b = at(block ?? entry)
        _ = b.createReturn(of: b.createTuple(type: world.empty, elements: []))
    }
    /// The verifier's errors, joined.
    func verify() -> String {
        world.module.verifierErrors = []
        nsilVerify(f, native)
        var r = ""
        for e in world.module.verifierErrors { r += (r.isEmpty ? "" : "; ") + e.message }
        world.module.verifierErrors = []
        return r
    }
    /// The block's instruction kinds.
    func kinds(_ block: BasicBlock) -> String {
        var r = ""
        for i in block.instructions { r += (r.isEmpty ? "" : " ") + String(BridgedStringRef(i.bridged.kind.name)) }
        return r
    }
}

func ntCount<S: Sequence>(_ s: S) -> Int { var n = 0; for _ in s { n += 1 }; return n }

extension Builder {
    /// The vendored Builder has no ref_element_addr: nothing upstream creates one in Swift.
    func createRefElementAddrForTest(_ object: Value, fieldIndex: Int, _ w: NtWorld) -> RefElementAddrInst {
        let type = w.classDecl.nsilFields[fieldIndex].nsilInterfaceType
        var s = NsilInstSpec(.refElementAddrInst)
        s.operands = [object]; s.types = [BridgedType(type, isAddress: true)]; s.small = fieldIndex
        return ntAppend(w, s) as! RefElementAddrInst
    }
    func ntAppend(_ w: NtWorld, _ s: NsilInstSpec) -> Instruction {
        guard case .atEndOf(let block) = insertionPoint else { fatalError("the builder is not at the end of a block") }
        return w.module.append(s, to: block)!
    }
}

/// Whether `s` contains `x`.
func ntHas(_ s: String, _ x: String) -> Bool {
    let a = Array(s.utf8), b = Array(x.utf8)
    if b.count > a.count { return false }
    for i in 0 ... a.count - b.count where a[i ..< i + b.count].elementsEqual(b) { return true }
    return false
}
