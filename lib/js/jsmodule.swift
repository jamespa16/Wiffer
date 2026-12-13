// ES modules (ROADMAP Phase 9E item 5): module records, loading through a
// host callback, linking, evaluation with top-level await, namespace
// objects, dynamic import() and import.meta. lib/js does no I/O.
//
// ============================================================ host API
//
//   realm.moduleLoader = { (realm: JSRealm, specifier: String, referrer: String) -> JSModuleLoadResult in
//       // resolve `specifier` against `referrer` (the importing module's
//       // url, or the script name for import() in a classic script) and
//       // return .source(url: canonicalURL, bytes: utf8) or .error(message)
//   }
//       Called synchronously while a module graph is loaded. The url is the
//       module's identity: the same url always yields the same module
//       record (the source is not asked for again). An .error becomes a
//       TypeError for the importer (a rejected import() promise, or an
//       .exception from evaluateModule). A host that fetches over the
//       network can pre-fetch a graph with realm.moduleRequests(source:)
//       and answer from its cache.
//   realm.evaluateModule(source:name:) -> JSCompletion
//       Run `source` as the root module with url `name` (dependencies via
//       moduleLoader). Load, parse and link errors are .exception
//       (SyntaxError for parse, unresolvable imports and ambiguous star
//       exports; TypeError from the loader). Otherwise .normal(promise):
//       the evaluation promise, settled once the graph (including
//       top-level await) has run: drain realm.runJobs() and read
//       realm.promiseState/promiseResult. A module that throws without
//       awaiting is reported at once as .exception.
//   realm.importModule(_ specifier:, referrer:) -> JSCompletion
//       The same for a module named through the loader.
//   realm.moduleNamespace(url:) -> JSValue?   a loaded module's namespace
//       object (created on demand; unrooted)
//   realm.moduleRequests(source:) -> [String]?   the specifiers a module
//       source imports, in order (nil on a syntax error); no evaluation
//   realm.importMetaHook: ((JSRealm, String, JSValue) -> Void)?
//       HostGetImportMetaProperties: called with (url, meta object) when a
//       module is linked; `import.meta.url` is already set to the url.
//   realm.moduleRequestLoader = { (realm, request: JSModuleRequest, referrer) in ... }
//       T7: used instead of moduleLoader when set. The request carries the
//       import attributes (request.type: "json", "text", "bytes" or nil
//       for JavaScript). The engine rejects other attribute keys (a
//       SyntaxError for a static import, a TypeError for import()) and
//       other types (TypeError) before asking; the host may refuse a type
//       (an .error, e.g. a MIME check). The module map key is (url, type):
//       a JSON, text or bytes module is a synthetic module whose default
//       export is JSON.parse of the text, the text, or a Uint8Array over an
//       immutable ArrayBuffer. A JSON syntax error is a SyntaxError at load.
//       .moduleSource(url:className:) answers with a module that has a
//       source-phase object (an %AbstractModuleSource% instance).
//   .pending (from either loader): the module is being fetched. An
//       import() parks (its promise stays pending; the loader is asked
//       again later) until the host calls realm.resumePendingImports(),
//       which re-queues every parked import() to load its graph again from
//       the start (modules already returned are in the module map). Hosts
//       that fetch asynchronously answer .pending, start the fetch, and
//       resume when it settles. realm.pendingImportCount;
//       realm.cancelPendingImports(). Elsewhere .pending is a TypeError.
//   realm.moduleRequestList(source:) -> [JSModuleRequest]?   with attributes
//   realm.abstractModuleSource   %AbstractModuleSource% (not a global)
//
// import() (in scripts and modules) returns a promise and loads, links
// and evaluates in a job, then resolves to the namespace object. Its second
// argument's `with` attributes are read synchronously. import.defer() resolves
// to the deferred namespace once the module's async dependencies have run;
// import.source() to the module's source object (a SyntaxError for
// JavaScript modules, which have none).
//
// T7 semantics: `import defer * as ns` links the module but evaluates only
// its asynchronous transitive dependencies (GatherAsynchronousTransitive-
// Dependencies) with the importer; the deferred namespace (@@toStringTag
// "Deferred Module") evaluates it synchronously on the first access to a
// string key other than "then" (EvaluateModuleSync: a TypeError when the
// module or a dependency is evaluating or has top-level await). Namespaces
// are exotic objects (kind .moduleNamespace, a JSExoticHandler) with the
// spec's internal methods over a per-module export table. `import source
// x` binds GetModuleSource of the module; its dependencies are not loaded,
// linked or evaluated.
//
// =========================================================== internals
//
// A module body compiles (JSCompiler.compileModule) into two closures over
// the module environment (a heap env made from the module scope info, all
// top-level bindings in it): `init` instantiates the hoisted functions at
// link time (so cycles can call them early) and `body` runs the rest as an
// async-function-like frame (genKind module: top-level await suspends
// it; its promise settles when it completes). An imported binding's env
// slot holds an import record (internal object, flag user2: slot 0 the
// exporting module's env, internalInt the slot) or a namespace object; the
// getModuleBinding instruction dereferences it (TDZ included). A re-export
// of a namespace (or source) import is an indirect export (so two modules
// re-exporting it are not ambiguous). Evaluation
// follows the spec's InnerModuleEvaluation with the async-module
// algorithms (pending dependency counts, async parents, execution order).

public enum JSModuleLoadResult {
    case source(url: String, bytes: [UInt8])
    case error(String)
    /// T7: a module that has a source-phase object (`import source x`):
    /// an instance of %AbstractModuleSource% whose @@toStringTag is
    /// `className`. It has no exports and evaluates to nothing.
    case moduleSource(url: String, className: String)
    /// The module is not available yet (the host started fetching it).
    /// Only meaningful while an import() loads its graph: the import is
    /// parked (its promise stays pending) until the host calls
    /// realm.resumePendingImports(), which retries it from the start.
    /// Anywhere else (evaluateModule, importModule) it is a TypeError.
    case pending
}

public typealias JSModuleLoader = (_ realm: JSRealm, _ specifier: String, _ referrer: String) -> JSModuleLoadResult

/// T7: one import attribute (`with { type: "json" }`).
public struct JSImportAttribute {
    public var key: String
    public var value: String
    public init(key: String, value: String) { self.key = key; self.value = value }
}

/// T7: a ModuleRequest Record: the specifier, its attributes (sorted by
/// key) and the import phase (JSImportPhase: evaluation, defer, source).
public struct JSModuleRequest {
    public var specifier: String
    public var attributes: [JSImportAttribute] = []
    var phase: UInt8 = JSImportPhase.evaluation
    public init(specifier: String, attributes: [JSImportAttribute] = []) {
        self.specifier = specifier
        self.attributes = attributes
    }
    /// The `type` attribute (nil: a JavaScript module).
    public var type: String? {
        for a in attributes where a.key == "type" { return a.value }
        return nil
    }
    public var isDeferred: Bool { phase == JSImportPhase.defer_ }
    public var isSourcePhase: Bool { phase == JSImportPhase.source }
    func sameKey(_ o: JSModuleRequest) -> Bool {
        if specifier != o.specifier || attributes.count != o.attributes.count || phase != o.phase { return false }
        for (a, b) in zip(attributes, o.attributes) where a.key != b.key || a.value != b.value { return false }
        return true
    }
}

/// T7: the loader hook with the request's attributes. When set it is used
/// instead of moduleLoader; the module's identity is (url, type).
public typealias JSModuleRequestLoader = (_ realm: JSRealm, _ request: JSModuleRequest, _ referrer: String) -> JSModuleLoadResult

/// What the compiler learns about a module's imports and exports.
struct JSModuleInfo {
    var requests: [JSModuleRequest] = []
    /// importName nil: a namespace import (or, for a source-phase request,
    /// the module source).
    var imports: [(request: Int, importName: String?, slot: Int)] = []
    var localExports: [(name: String, slot: Int)] = []
    /// importName nil: `export * as name from`, or a re-export of a
    /// namespace (or source) import, which the request's phase tells apart.
    var indirectExports: [(name: String, request: Int, importName: String?)] = []
    var starExports: [Int] = []
    var metaSlot = -1
    var hasTLA = false
}

enum JSModuleStatus {
    static let new = 0, linking = 1, linked = 2, evaluating = 3, evaluatingAsync = 4, evaluated = 5
}

final class JSModuleRecord {
    let url: String
    var info: JSModuleInfo
    var status = JSModuleStatus.new
    var bodyCode: JSValue = .undefined
    var initCode: JSValue = .undefined
    var scopeInfo: JSValue = .undefined
    var env: JSValue = .undefined
    var body: JSValue = .undefined
    var namespace: JSValue = .undefined
    var topPromise: JSValue = .undefined
    var error: JSValue = .undefined
    var hasError = false
    var requested: [Int] = []
    var dfsIndex = 0, dfsAncestor = 0, cycleRoot = -1
    var asyncEvaluation = false
    var asyncOrder = 0
    var pendingDeps = 0
    var asyncParents: [Int] = []
    // T7: synthetic modules (JSON, text, bytes): the default export's value
    // is set when the module is linked, and the body is not run.
    var synthetic = false
    var syntheticValue: JSValue = .undefined
    // T7: source-phase imports. A module the host made with .moduleSource
    // has a class name; GetModuleSource of any other module is a SyntaxError.
    var sourceClassName: String? = nil
    var sourceObject: JSValue = .undefined
    // T7: import defer.
    var deferredNamespace: JSValue = .undefined
    // The namespace's export table (both namespaces): names in code unit
    // order, their pinned keys, the resolutions, and a key-bits lookup.
    var nsReady = false
    var nsKeys: [JSPropertyKey] = []
    var nsResolutions: [JSExportResolution] = []
    var nsLookup: [UInt64: Int] = [:]

    init(url: String, info: JSModuleInfo) {
        self.url = url
        self.info = info
    }

    func mark(_ h: JSHeap) {
        for v in [bodyCode, initCode, scopeInfo, env, body, namespace, topPromise, error, syntheticValue, sourceObject, deferredNamespace] {
            h.markValue(v)
        }
    }
}

enum JSExportResolution {
    case binding(Int, Int)
    case namespace(Int)
    case deferredNamespace(Int)
    case source(Int)
    case notFound
    case ambiguous

    func same(_ o: JSExportResolution) -> Bool {
        switch (self, o) {
        case (.binding(let a, let b), .binding(let c, let d)): return a == c && b == d
        case (.namespace(let a), .namespace(let c)): return a == c
        case (.deferredNamespace(let a), .deferredNamespace(let c)): return a == c
        case (.source(let a), .source(let c)): return a == c
        default: return false
        }
    }
    var resolved: Bool {
        switch self {
        case .notFound, .ambiguous: return false
        default: return true
        }
    }
}

// MARK: Compiler

extension JSCompiler {
    static func compileModule(_ ast: JSAST, realm: JSRealm, source: JSScriptSource)
        throws(JSCompileError) -> (JSCode, JSCode, JSModuleInfo, JSValue) {
        let sa = JSScopeAnalysis(ast: ast)
        sa.run(evalCode: false, strict: true, module: true)
        let c = JSCompiler(ast: ast, analysis: sa, realm: realm, source: source)
        return try c.compileModuleTop()
    }

    func moduleSlot(_ name: Int32) throws(JSCompileError) -> Int {
        guard let b = sa.scopes[0].names[name], sa.bindings[Int(b)].inEnv else { throw internalError("module binding") }
        return Int(sa.bindings[Int(b)].slot)
    }

    func compileModuleTop() throws(JSCompileError) -> (JSCode, JSCode, JSModuleInfo, JSValue) {
        let top: Int32 = 0
        let rn = ast[ast.root]
        let stmts = ast.list(rn.a, rn.b)
        let info0 = scopeInfo(top)
        // init: the hoisted function declarations.
        fs = JSFuncState()
        fs.code.kind = .function
        fs.code.strict = true
        fs.code.source = source
        fs.code.sourceEnd = UInt32(truncatingIfNeeded: ast.source.count)
        fs.fnScope = top
        fs.scope = top
        var decls: [Int32] = []
        var anonDefault: Int32 = -1
        for s in stmts {
            let n = ast[s]
            switch n.kind {
            case .function: decls.append(s)
            case .exportNamed where n.a >= 0 && ast.kind(n.a) == .function: decls.append(n.a)
            case .exportDefault where n.flags & JSNodeFlags.expression == 0 && ast.kind(n.a) == .function:
                if ast[n.a].a >= 0 { decls.append(n.a) } else { anonDefault = n.a }
            default: break
            }
        }
        try hoistFunctions(decls[...], scope: top)
        if anonDefault >= 0 {
            let code = try compileFunction(anonDefault, name: atomValue("default"))
            try emitU32(.closure, addConst(code.codeObject), 1)
            guard let b = sa.scopes[0].names[JSPseudoName.moduleDefault] else { throw internalError("default binding") }
            try emitPutBinding(b, initialize: true)
        }
        try emit(.retUndefined, 0)
        let initCode = try finishFunction(name: .string(0), nameHint: nil)
        // body
        fs = JSFuncState()
        fs.code.kind = .function
        fs.code.strict = true
        fs.code.genKind = JSGenKind.module
        fs.genKind = JSGenKind.module
        fs.code.source = source
        fs.code.sourceEnd = UInt32(truncatingIfNeeded: ast.source.count)
        fs.fnScope = top
        fs.scope = top
        computeBlockEnvs(top)
        try emit(.generatorStart, 0)
        try emitPseudoPrologue(top)
        try emitStatements(stmts)
        try emit(.retUndefined, 0)
        let body = try finishFunction(name: .string(0), nameHint: nil)
        var info = try moduleInfo(stmts)
        info.hasTLA = moduleHasTLA
        return (body, initCode, info, info0)
    }

    /// import / export statements in the body.
    func emitModuleStatement(_ n: Int32) throws(JSCompileError) {
        let node = ast[n]
        switch node.kind {
        case .exportNamed:
            if node.a >= 0 { try emitStatement(node.a) }
        case .exportDefault:
            let v = node.a
            let isDecl = node.flags & JSNodeFlags.expression == 0
            let vk = ast.kind(v)
            if isDecl && vk == .function { return }
            if isDecl && vk == .classNode && ast[v].a >= 0 {
                try emitClass(v, nameHint: nil)
                try emitDeclInit(ast[v].a)
                return
            }
            try emitExpr(v, nameHint: atomValue("default"))
            guard let b = sa.scopes[0].names[JSPseudoName.moduleDefault] else { throw internalError("default binding") }
            try emitPutBinding(b, initialize: true)
        default:
            break
        }
    }

    func moduleInfo(_ stmts: ArraySlice<Int32>) throws(JSCompileError) -> JSModuleInfo {
        var info = JSModuleInfo()
        func req(_ stmt: Int32, _ id: Int32, _ phase: UInt8) -> Int {
            let r = jsModuleRequest(ast, stmt, id, phase)
            for (i, e) in info.requests.enumerated() where e.sameKey(r) { return i }
            info.requests.append(r)
            return info.requests.count - 1
        }
        var importLocals: [Int32: (Int, String?)] = [:]
        for s in stmts {
            let n = ast[s]
            switch n.kind {
            case .importDecl:
                let r = req(s, n.a, n.op)
                for sp in ast.list(n.b, n.c) {
                    let sn = ast[sp]
                    var local: Int32 = -1
                    var name: String? = nil
                    switch sn.kind {
                    case .importSpec: local = sn.b; name = ast.text(sn.a)
                    case .importDefault: local = sn.a; name = n.op == JSImportPhase.source ? nil : "default"
                    default: local = sn.a
                    }
                    guard local >= 0 else { continue }
                    let id = ast[local].a
                    info.imports.append((r, name, try moduleSlot(id)))
                    importLocals[id] = (r, name)
                }
            case .exportNamed where n.d >= 0: _ = req(s, n.d, JSImportPhase.evaluation)
            case .exportAll: _ = req(s, n.a, JSImportPhase.evaluation)
            default: break
            }
        }
        for s in stmts {
            let n = ast[s]
            switch n.kind {
            case .exportNamed:
                if n.a >= 0 {
                    let d = ast[n.a]
                    var names: [(Int32, Int32)] = []
                    if d.kind == .varDecl {
                        for dc in ast.list(d.a, d.b) { sa.patternNames(ast[dc].a, &names) }
                    } else if d.a >= 0 {
                        names.append((ast[d.a].a, d.a))
                    }
                    for (id, _) in names { info.localExports.append((ast.text(id), try moduleSlot(id))) }
                } else if n.d >= 0 {
                    let r = req(s, n.d, JSImportPhase.evaluation)
                    for sp in ast.list(n.b, n.c) {
                        let sn = ast[sp]
                        info.indirectExports.append((ast.text(sn.b), r, ast.text(sn.a)))
                    }
                } else {
                    for sp in ast.list(n.b, n.c) {
                        let sn = ast[sp]
                        if let (r, nm) = importLocals[sn.a] {
                            // A re-export of an import: indirect, so two
                            // modules re-exporting it resolve to the same
                            // binding (a namespace or source when nm is nil).
                            info.indirectExports.append((ast.text(sn.b), r, nm))
                        } else {
                            info.localExports.append((ast.text(sn.b), try moduleSlot(sn.a)))
                        }
                    }
                }
            case .exportDefault:
                let v = n.a
                if n.flags & JSNodeFlags.expression == 0 && (ast.kind(v) == .function || ast.kind(v) == .classNode) && ast[v].a >= 0 {
                    info.localExports.append(("default", try moduleSlot(ast[ast[v].a].a)))
                } else {
                    info.localExports.append(("default", try moduleSlot(JSPseudoName.moduleDefault)))
                }
            case .exportAll:
                let r = req(s, n.a, JSImportPhase.evaluation)
                if n.b >= 0 { info.indirectExports.append((ast.text(n.b), r, nil)) } else { info.starExports.append(r) }
            default: break
            }
        }
        if let b = sa.scopes[0].names[JSPseudoName.importMeta], sa.bindings[Int(b)].inEnv {
            info.metaSlot = Int(sa.bindings[Int(b)].slot)
        }
        return info
    }
}

/// The ModuleRequest of a module statement (specifier string id `id`):
/// its `with` attributes sorted by key (code units), and its phase.
func jsModuleRequest(_ ast: JSAST, _ stmt: Int32, _ id: Int32, _ phase: UInt8) -> JSModuleRequest {
    var r = JSModuleRequest(specifier: ast.text(id))
    r.phase = phase
    if let w = ast.withClauses[stmt] {
        let wn = ast[w]
        for a in ast.list(wn.a, wn.b) {
            r.attributes.append(JSImportAttribute(key: ast.text(ast[a].a), value: ast.text(ast[a].b)))
        }
        r.attributes.sort { Array($0.key.utf16).lexicographicallyPrecedes(Array($1.key.utf16)) }
    }
    return r
}

// MARK: Runtime

extension JSRealm {
    public var moduleLoader: JSModuleLoader? {
        get { es.moduleLoader }
        set { es.moduleLoader = newValue }
    }
    /// T7: the loader with attributes (preferred over moduleLoader).
    public var moduleRequestLoader: JSModuleRequestLoader? {
        get { es.moduleRequestLoader }
        set { es.moduleRequestLoader = newValue }
    }
    public var importMetaHook: ((JSRealm, String, JSValue) -> Void)? {
        get { es.importMetaHook }
        set { es.importMetaHook = newValue }
    }
    /// %AbstractModuleSource% (not a global; test262 reaches it through
    /// `$262.AbstractModuleSource`).
    public var abstractModuleSource: JSValue { intrinsic(.abstractModuleSourceConstructor) }

    func moduleRec(_ i: Int) -> JSModuleRecord { es.moduleRecords[i] }

    /// The specifiers a module source imports (nil on a syntax error).
    public func moduleRequests(source: [UInt8]) -> [String]? {
        guard let list = moduleRequestList(source: source) else { return nil }
        var out: [String] = []
        for r in list where !out.contains(r.specifier) { out.append(r.specifier) }
        return out
    }

    /// T7: a module source's requests with their attributes, in order.
    public func moduleRequestList(source: [UInt8]) -> [JSModuleRequest]? {
        guard let ast = try? jsParse(source, JSParseOptions(module: true, strict: true, limits: limits)) else { return nil }
        var out: [JSModuleRequest] = []
        let rn = ast[ast.root]
        for s in ast.list(rn.a, rn.b) {
            let n = ast[s]
            var id: Int32 = -1
            var phase = JSImportPhase.evaluation
            switch n.kind {
            case .importDecl: id = n.a; phase = n.op
            case .exportNamed: id = n.d
            case .exportAll: id = n.a
            default: break
            }
            if id >= 0 {
                let r = jsModuleRequest(ast, s, id, phase)
                if !out.contains(where: { $0.sameKey(r) }) { out.append(r) }
            }
        }
        return out
    }

    /// T8: the module map is per realm ([[LoadedModules]]): another
    /// realm's keys carry its id.
    @inline(__always) func moduleMapKey(_ k: String) -> String {
        realmID == 0 ? k : "\u{1}" + String(realmID) + "\u{1}" + k
    }

    /// Parse and compile a module; returns its index (no dependencies yet).
    /// `key` is its module map key (the url, plus the type of a non-JS module).
    func registerModule(url: String, bytes: [UInt8], key: String? = nil) throws(JSThrow) -> Int {
        let mapKey = moduleMapKey(key ?? url)
        if let i = es.moduleMap[mapKey] { return i }
        let ast: JSAST
        do throws(JSSyntaxError) {
            ast = try jsParse(bytes, JSParseOptions(module: true, strict: true, limits: limits))
        } catch {
            exception = makeError(.syntaxError, error.message)
            trace = [JSTraceEntry(name: "", location: url + ":" + String(error.line) + ":" + String(error.column))]
            throw JSThrow()
        }
        let src = JSScriptSource(name: url, source: bytes)
        let depth = heap.rootDepth
        defer { heap.popRoots(to: depth) }
        let compiled: (JSCode, JSCode, JSModuleInfo, JSValue)
        do throws(JSCompileError) {
            compiled = try JSCompiler.compileModule(ast, realm: self, source: src)
        } catch {
            exception = makeError(.syntaxError, error.message)
            let (l, c) = src.lineMap.location(error.offset)
            trace = [JSTraceEntry(name: "", location: url + ":" + String(l) + ":" + String(c))]
            throw JSThrow()
        }
        let rec = JSModuleRecord(url: url, info: compiled.2)
        rec.bodyCode = compiled.0.codeObject
        rec.initCode = compiled.1.codeObject
        rec.scopeInfo = compiled.3
        let idx = es.moduleRecords.count
        es.moduleRecords.append(rec)
        es.moduleMap[mapKey] = idx
        let h = heap.newObject(proto: .null, kind: .internalObject)
        heap.setInternalInt(h, Int64(idx))
        es.modules.append(h)
        return idx
    }

    /// T7: CreateDefaultExportSyntheticModule (JSON, text and bytes modules),
    /// or (value nil) a module with no exports for a host module source.
    func registerSyntheticModule(url: String, key: String, value: JSValue?) throws(JSThrow) -> Int {
        let r = heap.root(value ?? .undefined)
        defer { heap.popRoots(to: r.slot) }
        let source = value == nil ? "" : "let d; export { d as default };"
        let i = try registerModule(url: url, bytes: Array(source.utf8), key: key)
        let rec = moduleRec(i)
        rec.synthetic = true
        rec.syntheticValue = value ?? .undefined
        return i
    }

    /// A module's source text as a string (a UTF-8 BOM is dropped).
    func moduleText(_ bytes: [UInt8]) -> JSValue {
        var b = bytes[...]
        if b.count >= 3 && b[b.startIndex] == 0xEF && b[b.startIndex + 1] == 0xBB && b[b.startIndex + 2] == 0xBF { b = b.dropFirst(3) }
        return heap.newString(String(decoding: b, as: UTF8.self))
    }

    /// HostLoadImportedModule through the embedder's loader. The module map
    /// key is the url for JavaScript, the url and type otherwise.
    func hostLoadModule(_ req: JSModuleRequest, referrer: String) throws(JSThrow) -> Int {
        for a in req.attributes where a.key != "type" {
            throw throwSyntaxError("Import attribute '" + a.key + "' is not supported")
        }
        let type = req.type
        if let t = type, t != "json" && t != "text" && t != "bytes" {
            throw throwTypeError("Module type '" + t + "' is not supported")
        }
        let result: JSModuleLoadResult
        if let rl = es.moduleRequestLoader {
            result = rl(self, req, referrer)
        } else if let loader = es.moduleLoader {
            result = loader(self, req.specifier, referrer)
        } else {
            throw throwTypeError("Cannot load module '" + req.specifier + "': no module loader")
        }
        switch result {
        case .error(let m): throw throwTypeError(m)
        case .pending:
            es.loadPending = true
            throw throwTypeError("Module '" + req.specifier + "' is not loaded yet")
        case .moduleSource(let url, let className):
            let key = url + "\u{0}source"
            if let i = es.moduleMap[moduleMapKey(key)] { return i }
            let i = try registerSyntheticModule(url: url, key: key, value: nil)
            moduleRec(i).sourceClassName = className
            return i
        case .source(let url, let bytes):
            guard let t = type else {
                if let i = es.moduleMap[moduleMapKey(url)] { return i }
                return try registerModule(url: url, bytes: bytes)
            }
            let key = url + "\u{0}" + t
            if let i = es.moduleMap[moduleMapKey(key)] { return i }
            let depth = heap.rootDepth
            defer { heap.popRoots(to: depth) }
            let value: JSValue
            switch t {
            case "json":
                // ParseJSONModule: JSON.parse of the source text.
                let text = moduleText(bytes)
                _ = heap.root(text)
                var p = JSJSONParser(realm: self, units: heap.stringUnits(text))
                value = try p.parseTop()
            case "text":
                value = moduleText(bytes)
            default:
                // bytes: a Uint8Array over an immutable ArrayBuffer.
                let buf = try newArrayBuffer(bytes: bytes)
                _ = heap.root(buf)
                heap.setFlags(buf, heap.flags(buf).union(.user2))
                value = makeTypedArray(proto: intrinsic(.uint8ArrayPrototype), type: .uint8, buffer: buf, offset: 0, length: bytes.count)
            }
            _ = heap.root(value)
            return try registerSyntheticModule(url: url, key: key, value: value)
        }
    }

    /// Load every module the graph from `root` needs. A module reached only
    /// through a source-phase import is loaded but its imports are not.
    func loadModuleGraph(_ root: Int) throws(JSThrow) {
        var work = [root]
        var seen: Set<Int> = [root]
        while let m = work.popLast() {
            let rec = moduleRec(m)
            if rec.requested.count != rec.info.requests.count {
                var reqs: [Int] = []
                for r in rec.info.requests { reqs.append(try hostLoadModule(r, referrer: rec.url)) }
                rec.requested = reqs
            }
            for (i, r) in rec.requested.enumerated() where !rec.info.requests[i].isSourcePhase && seen.insert(r).inserted { work.append(r) }
            if seen.count > 100_000 { throw throwRangeError("Too many modules") }
        }
    }

    // MARK: Linking

    func resolveExport(_ m: Int, _ name: String, _ set: inout [(Int, String)], depth: Int = 0) -> JSExportResolution {
        if depth > 1000 { return .notFound }
        for (a, b) in set where a == m && b == name { return .notFound }
        set.append((m, name))
        let rec = moduleRec(m)
        for e in rec.info.localExports where e.name == name { return .binding(m, e.slot) }
        for e in rec.info.indirectExports where e.name == name {
            guard e.request < rec.requested.count else { return .notFound }
            let target = rec.requested[e.request]
            guard let imp = e.importName else {
                switch rec.info.requests[e.request].phase {
                case JSImportPhase.defer_: return .deferredNamespace(target)
                case JSImportPhase.source: return .source(target)
                default: return .namespace(target)
                }
            }
            return resolveExport(target, imp, &set, depth: depth + 1)
        }
        if name == "default" { return .notFound }
        var star: JSExportResolution = .notFound
        for r in rec.info.starExports where r < rec.requested.count {
            let res = resolveExport(rec.requested[r], name, &set, depth: depth + 1)
            switch res {
            case .ambiguous: return .ambiguous
            case .notFound: continue
            default:
                if case .notFound = star { star = res } else if !star.same(res) { return .ambiguous }
            }
        }
        return star
    }

    func exportedNames(_ m: Int, _ visited: inout Set<Int>) -> [String] {
        if !visited.insert(m).inserted { return [] }
        let rec = moduleRec(m)
        var out: [String] = []
        for e in rec.info.localExports { out.append(e.name) }
        for e in rec.info.indirectExports { out.append(e.name) }
        for r in rec.info.starExports where r < rec.requested.count {
            for n in exportedNames(rec.requested[r], &visited) where n != "default" && !out.contains(n) { out.append(n) }
        }
        return out
    }

    /// The namespace export table: the unambiguous exported names, sorted.
    func namespaceTable(_ m: Int) {
        let rec = moduleRec(m)
        if rec.nsReady { return }
        var visited = Set<Int>()
        var entries: [(String, JSExportResolution)] = []
        for n in exportedNames(m, &visited) {
            var set: [(Int, String)] = []
            let res = resolveExport(m, n, &set)
            if res.resolved { entries.append((n, res)) }
        }
        entries.sort { Array($0.0.utf16).lexicographicallyPrecedes(Array($1.0.utf16)) }
        rec.nsKeys = []
        rec.nsResolutions = []
        rec.nsLookup = [:]
        for (n, res) in entries {
            var k = heap.key(n)
            if k.isString { k = .atom(heap.pinAtom(.string(k.handle)).handle) }
            rec.nsLookup[k.bits] = rec.nsKeys.count
            rec.nsKeys.append(k)
            rec.nsResolutions.append(res)
        }
        rec.nsReady = true
    }

    /// GetModuleNamespace(module, phase): a module namespace exotic object
    /// (flag user0: [[Deferred]]; internalInt: the module).
    func moduleNamespaceObject(_ m: Int, deferred: Bool = false) throws(JSThrow) -> JSValue {
        let rec = moduleRec(m)
        if deferred ? rec.deferredNamespace.isObject : rec.namespace.isObject { return deferred ? rec.deferredNamespace : rec.namespace }
        namespaceTable(m)
        if es.namespaceHandler < 0 { es.namespaceHandler = registerExoticHandler(makeNamespaceHandler()) }
        let ns = heap.newObject(proto: .null, kind: .moduleNamespace, flags: deferred ? [.extensible, .user0] : [.extensible])
        heap.setInternalInt(ns, Int64(m))
        if deferred { rec.deferredNamespace = ns } else { rec.namespace = ns }
        _ = heap.defineOwnProperty(ns, .symbol(heap.symbolsWellKnown.toStringTag.handle), .data(string(deferred ? "Deferred Module" : "Module"), []))
        _ = heap.preventExtensions(ns)
        makeExotic(ns, handler: es.namespaceHandler)
        return ns
    }

    public func moduleNamespace(url: String) -> JSValue? {
        guard let i = es.moduleMap[moduleMapKey(url)], moduleRec(i).status >= JSModuleStatus.linked else { return nil }
        return try? moduleNamespaceObject(i)
    }

    /// GetModuleSource: the host's module source object, else a SyntaxError.
    func moduleSourceObject(_ m: Int) throws(JSThrow) -> JSValue {
        let rec = moduleRec(m)
        guard let name = rec.sourceClassName else {
            throw throwSyntaxError("Source phase import is not available for module '" + rec.url + "'")
        }
        if rec.sourceObject.isObject { return rec.sourceObject }
        var proto = es.moduleSourcePrototypes[name] ?? .undefined
        if !proto.isObject {
            proto = heap.newObject(proto: intrinsic(.abstractModuleSourcePrototype))
            es.moduleSourcePrototypes[name] = proto
        }
        let o = heap.newObject(proto: proto, kind: .moduleSource)
        let r = heap.root(o)
        heap.setSlots(o, [string(name)])
        heap.popRoots(to: r.slot)
        rec.sourceObject = o
        return o
    }

    /// The value a namespace entry or an import resolves to, other than a
    /// binding: a namespace, a deferred namespace or a module source.
    func resolutionObject(_ res: JSExportResolution) throws(JSThrow) -> JSValue? {
        switch res {
        case .namespace(let mi): return try moduleNamespaceObject(mi)
        case .deferredNamespace(let mi): return try moduleNamespaceObject(mi, deferred: true)
        case .source(let mi): return try moduleSourceObject(mi)
        default: return nil
        }
    }

    // MARK: Namespace exotic objects

    func nsIsSymbolLike(_ o: JSValue, _ k: JSPropertyKey) -> Bool {
        k.isSymbol || (heap.flags(o).contains(.user0) && k == heap.names.then)
    }

    /// GetModuleExportsList: a deferred namespace evaluates its module.
    func nsExports(_ o: JSValue) throws(JSThrow) -> JSModuleRecord {
        let m = Int(heap.internalInt(o))
        if heap.flags(o).contains(.user0) { try evaluateModuleSync(m) }
        return moduleRec(m)
    }

    /// The value of export `i` ([[Get]] steps 4-13).
    func nsValue(_ rec: JSModuleRecord, _ i: Int, _ k: JSPropertyKey) throws(JSThrow) -> JSValue {
        let res = rec.nsResolutions[i]
        if let v = try resolutionObject(res) { return v }
        guard case .binding(let mi, let slot) = res else { return .undefined }
        let env = moduleRec(mi).env
        let v = env.isObject ? heap.slot(env, slot) : JSValue.hole
        if v.isHole { throw throwReferenceError("Cannot access '" + keyDisplay(k) + "' before initialization") }
        return v
    }

    func nsGetOwn(_ o: JSValue, _ k: JSPropertyKey) throws(JSThrow) -> JSProperty? {
        if nsIsSymbolLike(o, k) { return nil }
        let rec = try nsExports(o)
        guard let i = rec.nsLookup[k.bits] else { return nil }
        return .data(try nsValue(rec, i, k), [.writable, .enumerable])
    }

    func makeNamespaceHandler() -> JSExoticHandler {
        var h = JSExoticHandler()
        h.getOwnProperty = { (realm: JSRealm, o: JSValue, k: JSPropertyKey) throws(JSThrow) -> JSProperty? in
            try realm.nsGetOwn(o, k)
        }
        h.defineOwnProperty = { (realm: JSRealm, o: JSValue, k: JSPropertyKey, d: JSPropertyDescriptor) throws(JSThrow) -> Bool? in
            if realm.nsIsSymbolLike(o, k) { return nil }
            guard let cur = try realm.nsGetOwn(o, k) else { return false }
            if d.configurable == true || d.enumerable == false || d.isAccessorDescriptor || d.writable == false { return false }
            if let v = d.value { return realm.heap.sameValue(v, cur.value) }
            return true
        }
        h.deleteProperty = { (realm: JSRealm, o: JSValue, k: JSPropertyKey) throws(JSThrow) -> Bool? in
            if realm.nsIsSymbolLike(o, k) { return nil }
            return try realm.nsExports(o).nsLookup[k.bits] == nil
        }
        h.ownKeys = { (realm: JSRealm, o: JSValue) throws(JSThrow) -> [JSPropertyKey] in
            let rec = try realm.nsExports(o)
            if realm.heap.flags(o).contains(.user0) { return rec.nsKeys.filter { $0 != realm.heap.names.then } }
            return rec.nsKeys
        }
        h.has = { (realm: JSRealm, o: JSValue, k: JSPropertyKey) throws(JSThrow) -> Bool? in
            if realm.nsIsSymbolLike(o, k) { return nil }
            return try realm.nsExports(o).nsLookup[k.bits] != nil
        }
        h.get = { (realm: JSRealm, o: JSValue, k: JSPropertyKey, receiver: JSValue) throws(JSThrow) -> JSValue? in
            if realm.nsIsSymbolLike(o, k) { return nil }
            let rec = try realm.nsExports(o)
            guard let i = rec.nsLookup[k.bits] else { return .undefined }
            return try realm.nsValue(rec, i, k)
        }
        h.set = { (realm: JSRealm, o: JSValue, k: JSPropertyKey, v: JSValue, receiver: JSValue) throws(JSThrow) -> Bool? in
            false
        }
        h.setPrototypeOf = { (realm: JSRealm, o: JSValue, p: JSValue) throws(JSThrow) -> Bool? in
            p.isNull
        }
        h.preventExtensions = { (realm: JSRealm, o: JSValue) throws(JSThrow) -> Bool? in
            true
        }
        return h
    }

    func linkModule(_ root: Int) throws(JSThrow) {
        guard moduleRec(root).status == JSModuleStatus.new else { return }
        var list: [Int] = []
        var work = [root]
        var seen: Set<Int> = [root]
        while let m = work.popLast() {
            list.append(m)
            let rec = moduleRec(m)
            for (i, r) in rec.requested.enumerated() where !rec.info.requests[i].isSourcePhase && moduleRec(r).status == JSModuleStatus.new && seen.insert(r).inserted {
                work.append(r)
            }
        }
        do throws(JSThrow) {
            for m in list {
                let rec = moduleRec(m)
                rec.status = JSModuleStatus.linking
                rec.env = newEnvironment(parent: .undefined, info: rec.scopeInfo)
                if rec.info.metaSlot >= 0 {
                    let meta = heap.newObject(proto: .null)
                    heap.setSlot(rec.env, rec.info.metaSlot, meta)
                    _ = heap.createDataProperty(meta, heap.key("url"), string(rec.url))
                    es.importMetaHook?(self, rec.url, meta)
                }
            }
            for m in list {
                let rec = moduleRec(m)
                for imp in rec.info.imports {
                    guard imp.request < rec.requested.count else { throw throwSyntaxError("module request missing") }
                    let target = rec.requested[imp.request]
                    var value: JSValue
                    if let name = imp.importName {
                        var set: [(Int, String)] = []
                        let res = resolveExport(target, name, &set)
                        switch res {
                        case .binding(let mi, let slot):
                            let ir = heap.newObject(proto: .null, kind: .internalObject, flags: [.user2])
                            heap.setSlots(ir, [moduleRec(mi).env])
                            heap.setInternalInt(ir, Int64(slot))
                            value = ir
                        case .ambiguous:
                            throw throwSyntaxError("The requested module '" + rec.info.requests[imp.request].specifier + "' contains conflicting star exports for name '" + name + "'")
                        case .notFound:
                            throw throwSyntaxError("The requested module '" + rec.info.requests[imp.request].specifier + "' does not provide an export named '" + name + "'")
                        default:
                            value = try resolutionObject(res) ?? .undefined
                        }
                    } else {
                        switch rec.info.requests[imp.request].phase {
                        case JSImportPhase.source: value = try moduleSourceObject(target)
                        case JSImportPhase.defer_: value = try moduleNamespaceObject(target, deferred: true)
                        default: value = try moduleNamespaceObject(target)
                        }
                    }
                    heap.setSlot(rec.env, imp.slot, value)
                }
                // Indirect exports must resolve too.
                for e in rec.info.indirectExports where e.importName != nil {
                    var set: [(Int, String)] = []
                    if !resolveExport(m, e.name, &set).resolved {
                        throw throwSyntaxError("The requested module '" + rec.info.requests[e.request].specifier + "' does not provide an export named '" + (e.importName ?? "") + "'")
                    }
                }
            }
            for m in list {
                let rec = moduleRec(m)
                guard let ic = code(ofCodeObject: rec.initCode), let bc = code(ofCodeObject: rec.bodyCode) else {
                    throw throwTypeError("module code missing")
                }
                if rec.synthetic, let s = rec.info.localExports.first?.slot { heap.setSlot(rec.env, s, rec.syntheticValue) }
                let initFn = makeClosure(ic, env: rec.env)
                let r = heap.root(initFn)
                rec.body = makeClosure(bc, env: rec.env)
                _ = try call(initFn, this: .undefined, args: [])
                heap.popRoots(to: r.slot)
            }
        } catch {
            for m in list {
                let rec = moduleRec(m)
                rec.status = JSModuleStatus.new
                rec.env = .undefined
                rec.namespace = .undefined
                rec.deferredNamespace = .undefined
                rec.nsReady = false
                rec.body = .undefined
            }
            throw error
        }
        for m in list { moduleRec(m).status = JSModuleStatus.linked }
    }

    // MARK: Evaluation

    /// Evaluate(): the module's evaluation promise.
    func evaluateModuleRecord(_ root: Int) throws(JSThrow) -> JSValue {
        var m = root
        let st = moduleRec(m).status
        if (st == JSModuleStatus.evaluatingAsync || st == JSModuleStatus.evaluated) && moduleRec(m).cycleRoot >= 0 {
            m = moduleRec(m).cycleRoot
        }
        let rec = moduleRec(m)
        if rec.topPromise.isObject { return rec.topPromise }
        let p = newPromise()
        rec.topPromise = p
        var stack: [Int] = []
        do throws(JSThrow) {
            _ = try innerModuleEvaluation(m, &stack, 0, depth: 0)
            if !rec.asyncEvaluation { try resolvePromise(p, .undefined) }
        } catch {
            if heap.termination != nil { throw error }
            let e = takeException()
            let r = heap.root(e)
            defer { heap.popRoots(to: r.slot) }
            for s in stack {
                let sr = moduleRec(s)
                sr.status = JSModuleStatus.evaluated
                sr.hasError = true
                sr.error = e
            }
            rec.status = JSModuleStatus.evaluated
            rec.hasError = true
            rec.error = e
            rejectPromise(p, e)
        }
        return p
    }

    /// IsModuleSCCEvaluated.
    func moduleSCCEvaluated(_ m: Int) -> Bool {
        let rec = moduleRec(m)
        if rec.cycleRoot >= 0 { return moduleRec(rec.cycleRoot).status == JSModuleStatus.evaluated }
        return rec.status == JSModuleStatus.evaluated
    }

    /// GatherAsynchronousTransitiveDependencies: the first modules with
    /// top-level await on each path, in depth-first order (iterative).
    func gatherAsyncDependencies(_ root: Int) -> [Int] {
        var result: [Int] = []
        var seen = Set<Int>()
        var stack: [(m: Int, next: Int)] = []
        func enter(_ m: Int) {
            if !seen.insert(m).inserted { return }
            let rec = moduleRec(m)
            if rec.status == JSModuleStatus.evaluating || moduleSCCEvaluated(m) { return }
            if rec.info.hasTLA {
                if !result.contains(m) { result.append(m) }
                return
            }
            stack.append((m, 0))
        }
        enter(root)
        while let top = stack.last {
            let rec = moduleRec(top.m)
            if top.next >= rec.requested.count { stack.removeLast(); continue }
            stack[stack.count - 1].next += 1
            if rec.info.requests[top.next].isSourcePhase { continue }
            enter(rec.requested[top.next])
        }
        return result
    }

    /// ReadyForSyncExecution (iterative).
    func readyForSyncExecution(_ root: Int) -> Bool {
        var seen = Set<Int>()
        var work = [root]
        while let m = work.popLast() {
            if !seen.insert(m).inserted { continue }
            if moduleSCCEvaluated(m) { continue }
            let rec = moduleRec(m)
            if rec.status == JSModuleStatus.evaluating || rec.status == JSModuleStatus.evaluatingAsync { return false }
            if rec.info.hasTLA { return false }
            for (i, r) in rec.requested.enumerated() where !rec.info.requests[i].isSourcePhase { work.append(r) }
        }
        return true
    }

    /// EvaluateModuleSync: run a deferred module now (TypeError if it, or
    /// a dependency, is evaluating or needs top-level await).
    func evaluateModuleSync(_ m: Int) throws(JSThrow) {
        if !readyForSyncExecution(m) {
            throw throwTypeError("Module '" + moduleRec(m).url + "' cannot be evaluated synchronously")
        }
        let p = try evaluateModuleRecord(m)
        if heap.internalInt(p) & 3 == 2 {
            if heap.internalInt(p) & 8 == 0 {
                heap.setInternalInt(p, heap.internalInt(p) | 8)
                trackRejection(p, .handle)
            }
            throw throwValue(heap.slot(p, 0))
        }
    }

    func innerModuleEvaluation(_ m: Int, _ stack: inout [Int], _ indexIn: Int, depth: Int) throws(JSThrow) -> Int {
        var index = indexIn
        let rec = moduleRec(m)
        if rec.status == JSModuleStatus.evaluatingAsync || rec.status == JSModuleStatus.evaluated {
            if rec.hasError { throw throwValue(rec.error) }
            return index
        }
        if rec.status == JSModuleStatus.evaluating { return index }
        if depth > 2000 { throw throwRangeError("Module graph too deep") }
        rec.status = JSModuleStatus.evaluating
        rec.dfsIndex = index
        rec.dfsAncestor = index
        rec.pendingDeps = 0
        index += 1
        // T7: a deferred import evaluates only its module's async
        // dependencies; a source-phase import evaluates nothing.
        var evaluationList: [Int] = []
        for (i, r) in rec.requested.enumerated() {
            switch rec.info.requests[i].phase {
            case JSImportPhase.source: continue
            case JSImportPhase.defer_:
                for a in gatherAsyncDependencies(r) where !evaluationList.contains(a) { evaluationList.append(a) }
            default:
                if !evaluationList.contains(r) { evaluationList.append(r) }
            }
        }
        stack.append(m)
        for r0 in evaluationList {
            index = try innerModuleEvaluation(r0, &stack, index, depth: depth + 1)
            var r = r0
            let req = moduleRec(r)
            if req.status == JSModuleStatus.evaluating {
                rec.dfsAncestor = min(rec.dfsAncestor, req.dfsAncestor)
            } else {
                if req.cycleRoot >= 0 { r = req.cycleRoot }
                if moduleRec(r).hasError { throw throwValue(moduleRec(r).error) }
            }
            if moduleRec(r).asyncEvaluation {
                rec.pendingDeps += 1
                moduleRec(r).asyncParents.append(m)
            }
        }
        if rec.pendingDeps > 0 || rec.info.hasTLA {
            rec.asyncEvaluation = true
            es.asyncOrder += 1
            rec.asyncOrder = es.asyncOrder
            if rec.pendingDeps == 0 { try executeModuleAsync(m) }
        } else {
            try executeModuleSync(m)
        }
        if rec.dfsAncestor == rec.dfsIndex {
            while let s = stack.popLast() {
                let sr = moduleRec(s)
                sr.status = sr.asyncEvaluation ? JSModuleStatus.evaluatingAsync : JSModuleStatus.evaluated
                sr.cycleRoot = m
                if s == m { break }
            }
        }
        return index
    }

    func executeModuleSync(_ m: Int) throws(JSThrow) {
        if moduleRec(m).synthetic { return }
        let p = try call(moduleRec(m).body, this: .undefined, args: [])
        guard isPromise(p) else { return }
        heap.setInternalInt(p, heap.internalInt(p) | 8)
        if heap.internalInt(p) & 3 == 2 { throw throwValue(heap.slot(p, 0)) }
    }

    func executeModuleAsync(_ m: Int) throws(JSThrow) {
        let p = try call(moduleRec(m).body, this: .undefined, args: [])
        guard isPromise(p) else { return }
        let r = heap.root(p)
        defer { heap.popRoots(to: r.slot) }
        performPromiseThen(p, es.modules[m], .undefined,
                           JSCapability(promise: .undefined, resolve: .undefined, reject: .undefined), type: 4)
    }

    /// Reaction type 4: an async module finished, or a promise a dynamic
    /// import waits on settled (flag user3: [module handle, promise];
    /// internalInt: promises still pending * 2, plus 1 for a deferred
    /// namespace).
    func moduleReaction(_ h: JSValue, _ v: JSValue, rejected: Bool) throws(JSThrow) {
        if heap.flags(h).contains(.user3) {
            let m = Int(heap.internalInt(heap.slot(h, 0)))
            let p = heap.slot(h, 1)
            if rejected { rejectPromise(p, v); return }
            let state = heap.internalInt(h)
            let pending = state >> 1
            if pending > 1 { heap.setInternalInt(h, state - 2); return }
            heap.setInternalInt(h, state & 1)
            do throws(JSThrow) {
                try resolvePromise(p, try moduleNamespaceObject(m, deferred: state & 1 != 0))
            } catch {
                if heap.termination != nil { throw error }
                rejectPromise(p, takeException())
            }
            return
        }
        let m = Int(heap.internalInt(h))
        guard m >= 0 && m < es.moduleRecords.count else { return }
        if rejected { asyncModuleRejected(m, v) } else { try asyncModuleFulfilled(m) }
    }

    func asyncModuleFulfilled(_ m: Int) throws(JSThrow) {
        let rec = moduleRec(m)
        if rec.status == JSModuleStatus.evaluated { return }
        rec.asyncEvaluation = false
        rec.status = JSModuleStatus.evaluated
        if rec.topPromise.isObject { try resolvePromise(rec.topPromise, .undefined) }
        var list: [Int] = []
        gatherAvailableAncestors(m, &list)
        list.sort { moduleRec($0).asyncOrder < moduleRec($1).asyncOrder }
        for p in list {
            let pr = moduleRec(p)
            if pr.status == JSModuleStatus.evaluated && pr.hasError { continue }
            if pr.info.hasTLA {
                try executeModuleAsync(p)
            } else {
                do throws(JSThrow) {
                    try executeModuleSync(p)
                } catch {
                    if heap.termination != nil { throw error }
                    asyncModuleRejected(p, takeException())
                    continue
                }
                pr.asyncEvaluation = false
                pr.status = JSModuleStatus.evaluated
                if pr.topPromise.isObject { try resolvePromise(pr.topPromise, .undefined) }
            }
        }
    }

    func gatherAvailableAncestors(_ m: Int, _ list: inout [Int]) {
        for p in moduleRec(m).asyncParents {
            let pr = moduleRec(p)
            let root = pr.cycleRoot >= 0 ? pr.cycleRoot : p
            if list.contains(p) || moduleRec(root).hasError { continue }
            pr.pendingDeps -= 1
            if pr.pendingDeps == 0 {
                list.append(p)
                if !pr.info.hasTLA { gatherAvailableAncestors(p, &list) }
            }
        }
    }

    /// AsyncModuleExecutionRejected: the module's own capability is
    /// rejected before its async parents' (leaf-to-root order).
    func asyncModuleRejected(_ m: Int, _ e: JSValue) {
        let rec = moduleRec(m)
        if rec.status == JSModuleStatus.evaluated && rec.hasError { return }
        rec.hasError = true
        rec.error = e
        rec.status = JSModuleStatus.evaluated
        rec.asyncEvaluation = false
        if rec.topPromise.isObject { rejectPromise(rec.topPromise, e) }
        for p in rec.asyncParents { asyncModuleRejected(p, e) }
    }

    func moduleBodyFinished(_ g: JSValue, ok: Bool, _ v: JSValue) throws(JSThrow) {}

    // MARK: Entry points

    func runModule(_ load: () throws(JSThrow) -> Int) -> JSCompletion {
        let outer = nativeDepth == 0 && frames.isEmpty
        if outer { stackFloor = jsVMStackFloor(limits) }
        let depth = heap.rootDepth
        defer { heap.popRoots(to: depth) }
        do throws(JSThrow) {
            let m = try load()
            try loadModuleGraph(m)
            try linkModule(m)
            let p = try evaluateModuleRecord(m)
            if heap.internalInt(p) & 3 == 2 {
                heap.setInternalInt(p, heap.internalInt(p) | 8)
                if let i = es.pendingRejections.firstIndex(of: p) { es.pendingRejections.remove(at: i) }
                throw throwValue(heap.slot(p, 0))
            }
            if outer && heap.termination == .interrupted { heap.clearTermination() }
            return .normal(p)
        } catch {
            return finishCompletion(outer: outer)
        }
    }

    public func evaluateModule(source: [UInt8], name: String) -> JSCompletion {
        runModule { () throws(JSThrow) -> Int in try self.registerModule(url: name, bytes: source) }
    }

    public func evaluateModule(source: String, name: String) -> JSCompletion {
        evaluateModule(source: Array(source.utf8), name: name)
    }

    public func importModule(_ specifier: String, referrer: String = "") -> JSCompletion {
        runModule { () throws(JSThrow) -> Int in try self.hostLoadModule(JSModuleRequest(specifier: specifier), referrer: referrer) }
    }

    /// The most import() calls that may wait on .pending loads at once
    /// (more reject with a TypeError).
    static let maxParkedImports = 10_000

    /// import() calls parked on a .pending load.
    public var pendingImportCount: Int { es.parkedImports.count }

    /// Queue every parked import() again (as jobs; run them with runJobs or
    /// a microtask checkpoint). Call when modules the host answered .pending
    /// for have arrived or failed; an import still missing a module parks
    /// again.
    public func resumePendingImports() {
        if es.parkedImports.isEmpty { return }
        let list = es.parkedImports
        es.parkedImports = []
        es.jobs.append(contentsOf: list)
    }

    /// Drop parked import() calls (their promises stay pending forever).
    public func cancelPendingImports() { es.parkedImports = [] }

    /// import(specifier, options) / import.defer / import.source: a promise;
    /// the loading happens in a job. The options' `with` attributes are read
    /// now (EvaluateImportCall), and a bad one rejects with a TypeError.
    func dynamicImport(_ specifier: JSValue, _ options: JSValue, phase: UInt8, referrer: String) throws(JSThrow) -> JSValue {
        let depth = heap.rootDepth
        defer { heap.popRoots(to: depth) }
        _ = heap.root(specifier)
        _ = heap.root(options)
        let p = newPromise()
        _ = heap.root(p)
        do throws(JSThrow) {
            let s = try toStringValue(specifier)
            _ = heap.root(s)
            var slots: [JSValue] = [string(referrer)]
            _ = heap.root(slots[0])
            if !options.isUndefined {
                guard options.isObject else { throw throwTypeError("The second argument of import() must be an object") }
                let w = try getV(options, heap.key("with"))
                _ = heap.root(w)
                if !w.isUndefined {
                    guard w.isObject else { throw throwTypeError("The 'with' option of import() must be an object") }
                    var entries: [(JSValue, JSValue)] = []
                    for k in try objOwnKeys(w) where k.isString || k.isIndex {
                        guard let d = try objGetOwnProperty(w, k), d.enumerable else { continue }
                        let v = try objGet(w, k, receiver: w)
                        let kv = heap.keyValue(k)
                        _ = heap.root(kv)
                        _ = heap.root(v)
                        entries.append((kv, v))
                    }
                    var attrs: [JSImportAttribute] = []
                    for (k, v) in entries {
                        guard v.isString else { throw throwTypeError("Import attribute values must be strings") }
                        attrs.append(JSImportAttribute(key: heap.swiftString(k), value: heap.swiftString(v)))
                    }
                    for a in attrs where a.key != "type" {
                        throw throwTypeError("Import attribute '" + a.key + "' is not supported")
                    }
                    attrs.sort { Array($0.key.utf16).lexicographicallyPrecedes(Array($1.key.utf16)) }
                    for a in attrs {
                        let kv = string(a.key)
                        _ = heap.root(kv)
                        let vv = string(a.value)
                        _ = heap.root(vv)
                        slots.append(kv)
                        slots.append(vv)
                    }
                }
            }
            let req = heap.newObject(proto: .null, kind: .internalObject)
            heap.setSlots(req, slots)
            heap.setInternalInt(req, Int64(phase))
            enqueue(JSJob(kind: 5, a: p, b: s, c: req))
        } catch {
            if heap.termination != nil { throw error }
            rejectPromise(p, takeException())
        }
        return p
    }

    func continueDynamicImport(_ p: JSValue, _ spec: JSValue, _ reqObj: JSValue) throws(JSThrow) {
        do throws(JSThrow) {
            var req = JSModuleRequest(specifier: heap.swiftString(spec))
            req.phase = UInt8(truncatingIfNeeded: heap.internalInt(reqObj))
            let n = heap.slotCount(reqObj)
            var i = 1
            while i + 1 < n {
                req.attributes.append(JSImportAttribute(key: heap.swiftString(heap.slot(reqObj, i)), value: heap.swiftString(heap.slot(reqObj, i + 1))))
                i += 2
            }
            // Load the graph. A host answer of .pending parks the import
            // (retried by resumePendingImports) instead of rejecting.
            es.loadPending = false
            let m: Int
            do throws(JSThrow) {
                m = try hostLoadModule(req, referrer: heap.swiftString(heap.slot(reqObj, 0)))
                if !req.isSourcePhase { try loadModuleGraph(m) }
            } catch {
                if heap.termination == nil && es.loadPending {
                    es.loadPending = false
                    _ = takeException()
                    if es.parkedImports.count >= JSRealm.maxParkedImports {
                        throw throwTypeError("Too many pending import() calls")
                    }
                    var j = JSJob(kind: 5, a: p, b: spec, c: reqObj)
                    j.realm = UInt16(truncatingIfNeeded: realmID)
                    es.parkedImports.append(j)
                    return
                }
                throw error
            }
            if req.isSourcePhase {
                try resolvePromise(p, try moduleSourceObject(m))
                return
            }
            try linkModule(m)
            let depth = heap.rootDepth
            defer { heap.popRoots(to: depth) }
            var waits: [JSValue] = []
            if req.isDeferred {
                for d in gatherAsyncDependencies(m) {
                    let ep = try evaluateModuleRecord(d)
                    _ = heap.root(ep)
                    waits.append(ep)
                }
                if waits.isEmpty {
                    try resolvePromise(p, try moduleNamespaceObject(m, deferred: true))
                    return
                }
            } else {
                let ep = try evaluateModuleRecord(m)
                _ = heap.root(ep)
                waits.append(ep)
            }
            let cont = heap.newObject(proto: .null, kind: .internalObject, flags: [.user3])
            heap.setSlots(cont, [es.modules[m], p])
            heap.setInternalInt(cont, Int64(waits.count * 2 + (req.isDeferred ? 1 : 0)))
            _ = heap.root(cont)
            for ep in waits {
                performPromiseThen(ep, cont, .undefined,
                                   JSCapability(promise: .undefined, resolve: .undefined, reject: .undefined), type: 4)
            }
        } catch {
            if heap.termination != nil { throw error }
            rejectPromise(p, takeException())
        }
    }
}

func jsInstallModules(_ realm: JSRealm) {
    let heap = realm.heap
    // %AbstractModuleSource%: a constructor that always throws, and a
    // prototype whose @@toStringTag getter reads [[ModuleSourceClassName]].
    let proto = heap.newObject(proto: realm.objectPrototype)
    let r = heap.root(proto)
    defer { heap.popRoots(to: r.slot) }
    realm.setIntrinsic(.abstractModuleSourcePrototype, proto)
    let ctor = realm.newNativeFunction(realm.registerNative("AbstractModuleSource", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        throw realm.throwTypeError("Abstract class AbstractModuleSource not directly constructable")
    }, constructor: true)
    _ = heap.root(ctor)
    _ = heap.defineOwnProperty(ctor, heap.names.prototype, .data(proto, []))
    _ = heap.defineOwnProperty(proto, heap.names.constructor, .data(ctor, [.writable, .configurable]))
    realm.setIntrinsic(.abstractModuleSourceConstructor, ctor)
    realm.defineGetter(proto, "[Symbol.toStringTag]", key: .symbol(heap.symbolsWellKnown.toStringTag.handle)) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = args.this
        guard o.isObject, realm.heap.kind(o) == .moduleSource else { return .undefined }
        return realm.heap.slot(o, 0)
    }
}
