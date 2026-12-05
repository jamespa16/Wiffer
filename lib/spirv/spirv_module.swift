// SPIR-V module builder (SPIR-V 1.3, for the Vulkan 1.1 environment).
//
//     let m = SPVModule()
//     m.addCapability(.shader)
//     let void = m.typeVoid()
//     let f = m.function(returnType: void, params: [])
//     _ = f.startBlock(); f.returnVoid(); f.end()
//     m.addEntryPoint(.glCompute, f.id, "main", interface: [])
//     m.addExecutionMode(f.id, .localSize, [1, 1, 1])
//     let words = try m.finish()           // [UInt32]; spvBytes(words) for bytes
//
// Types and constants are deduplicated (structs are not: each call makes a
// new one, because decorations attach to the struct). Instructions go out in
// the logical layout order whatever order you call things in.

struct SPVCacheEntry { var key: [UInt32]; var id: UInt32 }

final class SPVModule {
    private(set) var bound: UInt32 = 1
    private var capList: [UInt32] = []
    private var capabilities: [UInt32] = []
    private var imports: [UInt32] = []
    private var memoryModel: [UInt32] = []
    private var entryPoints: [UInt32] = []
    private var execModes: [UInt32] = []
    private var debug: [UInt32] = []
    private var annotations: [UInt32] = []
    private(set) var globals: [UInt32] = []
    private var functions: [UInt32] = []
    private var cache: [SPVCacheEntry] = []
    private var glslId: UInt32 = 0
    fileprivate var openFunctions = 0
    fileprivate var failed: SPVError? = nil

    init() {
        put(&memoryModel, .memoryModel, [0, 1])   // Logical, GLSL450
    }

    func newId() -> UInt32 { let i = bound; bound &+= 1; return i }

    /// Append one instruction (word count and opcode in the first word).
    func put(_ out: inout [UInt32], _ op: SPVOp, _ operands: [UInt32]) {
        let wc = operands.count + 1
        if wc > 0xFFFF { if failed == nil { failed = .instructionTooLong }; return }
        out.append(UInt32(wc) << 16 | op.rawValue)
        out.append(contentsOf: operands)
    }

    /// A literal string: UTF-8, NUL-terminated, padded to words.
    static func stringWords(_ s: String) -> [UInt32] {
        var out: [UInt32] = []
        var cur: UInt32 = 0, n: UInt32 = 0
        for b in s.utf8 {
            cur |= UInt32(b) << (8 * n); n += 1
            if n == 4 { out.append(cur); cur = 0; n = 0 }
        }
        out.append(cur)   // holds the terminating NUL (and the tail bytes)
        return out
    }

    // MARK: header sections

    func addCapability(_ c: SPVCapability) {
        if capList.contains(c.rawValue) { return }
        capList.append(c.rawValue)
        put(&capabilities, .capability, [c.rawValue])
    }

    /// The id of `OpExtInstImport "GLSL.std.450"` (imported on first use).
    func glsl() -> UInt32 {
        if glslId == 0 {
            glslId = newId()
            put(&imports, .extInstImport, [glslId] + SPVModule.stringWords("GLSL.std.450"))
        }
        return glslId
    }

    /// Interface: the Input and Output variables the entry point uses (1.3).
    func addEntryPoint(_ model: SPVExecutionModel, _ function: UInt32, _ name: String, interface: [UInt32]) {
        put(&entryPoints, .entryPoint, [model.rawValue, function] + SPVModule.stringWords(name) + interface)
    }

    func addExecutionMode(_ function: UInt32, _ mode: SPVExecutionMode, _ literals: [UInt32] = []) {
        put(&execModes, .executionMode, [function, mode.rawValue] + literals)
    }

    func setName(_ id: UInt32, _ name: String) {
        put(&debug, .name, [id] + SPVModule.stringWords(name))
    }

    func setMemberName(_ id: UInt32, _ member: Int, _ name: String) {
        put(&debug, .memberName, [id, UInt32(truncatingIfNeeded: member)] + SPVModule.stringWords(name))
    }

    // MARK: decorations

    func decorate(_ id: UInt32, _ d: SPVDecoration, _ literals: [UInt32] = []) {
        put(&annotations, .decorate, [id, d.rawValue] + literals)
    }

    func memberDecorate(_ structId: UInt32, _ member: Int, _ d: SPVDecoration, _ literals: [UInt32] = []) {
        put(&annotations, .memberDecorate, [structId, UInt32(truncatingIfNeeded: member), d.rawValue] + literals)
    }

    func decorateBuiltIn(_ id: UInt32, _ b: SPVBuiltIn) { decorate(id, .builtIn, [b.rawValue]) }
    func decorateLocation(_ id: UInt32, _ location: UInt32) { decorate(id, .location, [location]) }
    func decorateBinding(_ id: UInt32, set: UInt32, binding: UInt32) {
        decorate(id, .descriptorSet, [set]); decorate(id, .binding, [binding])
    }
    /// Offset decorations for members 0..<offsets.count, and Block.
    func decorateBlock(_ structId: UInt32, offsets: [UInt32]) {
        decorate(structId, .block)
        for (i, o) in offsets.enumerated() { memberDecorate(structId, i, .offset, [o]) }
    }
    /// ColMajor + MatrixStride on a matrix member.
    func memberColMajor(_ structId: UInt32, _ member: Int, stride: UInt32) {
        memberDecorate(structId, member, .colMajor)
        memberDecorate(structId, member, .matrixStride, [stride])
    }

    // MARK: types

    private func lookup(_ key: [UInt32]) -> UInt32? {
        for e in cache where e.key == key { return e.id }
        return nil
    }

    /// A deduplicated result-only instruction in the type section.
    private func typeOp(_ op: SPVOp, _ operands: [UInt32]) -> UInt32 {
        let key = [op.rawValue] + operands
        if let id = lookup(key) { return id }
        let id = newId()
        put(&globals, op, [id] + operands)
        cache.append(SPVCacheEntry(key: key, id: id))
        return id
    }

    func typeVoid() -> UInt32 { typeOp(.typeVoid, []) }
    func typeBool() -> UInt32 { typeOp(.typeBool, []) }
    func typeInt(_ width: UInt32, signed: Bool) -> UInt32 { typeOp(.typeInt, [width, signed ? 1 : 0]) }
    func typeUInt32() -> UInt32 { typeInt(32, signed: false) }
    func typeInt32() -> UInt32 { typeInt(32, signed: true) }
    func typeFloat(_ width: UInt32 = 32) -> UInt32 { typeOp(.typeFloat, [width]) }
    func typeFloat32() -> UInt32 { typeFloat(32) }
    func typeVector(_ component: UInt32, _ count: UInt32) -> UInt32 { typeOp(.typeVector, [component, count]) }
    /// `column` is a vector type; the matrix has `columns` of them.
    func typeMatrix(_ column: UInt32, _ columns: UInt32) -> UInt32 { typeOp(.typeMatrix, [column, columns]) }
    /// `length` is the id of a constant. With a stride, ArrayStride is decorated once.
    func typeArray(_ element: UInt32, length: UInt32, stride: UInt32? = nil) -> UInt32 {
        let key = [SPVOp.typeArray.rawValue, element, length, stride ?? 0xFFFF_FFFF]
        if let id = lookup(key) { return id }
        let id = typeOpFresh(.typeArray, [element, length])
        if let s = stride { decorate(id, .arrayStride, [s]) }
        cache.append(SPVCacheEntry(key: key, id: id))
        return id
    }
    func typeRuntimeArray(_ element: UInt32, stride: UInt32? = nil) -> UInt32 {
        let key = [SPVOp.typeRuntimeArray.rawValue, element, stride ?? 0xFFFF_FFFF]
        if let id = lookup(key) { return id }
        let id = typeOpFresh(.typeRuntimeArray, [element])
        if let s = stride { decorate(id, .arrayStride, [s]) }
        cache.append(SPVCacheEntry(key: key, id: id))
        return id
    }
    /// Never deduplicated: decorate the result (Block, offsets).
    func typeStruct(_ members: [UInt32]) -> UInt32 { typeOpFresh(.typeStruct, members) }
    func typePointer(_ storage: SPVStorage, _ pointee: UInt32) -> UInt32 {
        typeOp(.typePointer, [storage.rawValue, pointee])
    }
    func typeFunction(_ ret: UInt32, _ params: [UInt32]) -> UInt32 { typeOp(.typeFunction, [ret] + params) }
    /// sampled: 1 = used with a sampler, 2 = storage image. format: 0 = Unknown.
    func typeImage(sampled: UInt32, dim: SPVDim = .dim2D, depth: UInt32 = 0, arrayed: Bool = false,
                   multisampled: Bool = false, sampledFlag: UInt32 = 1, format: UInt32 = 0) -> UInt32 {
        typeOp(.typeImage, [sampled, dim.rawValue, depth, arrayed ? 1 : 0, multisampled ? 1 : 0, sampledFlag, format])
    }
    func typeSampler() -> UInt32 { typeOp(.typeSampler, []) }
    func typeSampledImage(_ image: UInt32) -> UInt32 { typeOp(.typeSampledImage, [image]) }

    private func typeOpFresh(_ op: SPVOp, _ operands: [UInt32]) -> UInt32 {
        let id = newId()
        put(&globals, op, [id] + operands)
        return id
    }

    // MARK: constants and globals

    private func constOp(_ op: SPVOp, _ type: UInt32, _ operands: [UInt32]) -> UInt32 {
        let key = [op.rawValue, type] + operands
        if let id = lookup(key) { return id }
        let id = newId()
        put(&globals, op, [type, id] + operands)
        cache.append(SPVCacheEntry(key: key, id: id))
        return id
    }

    func constU32(_ v: UInt32) -> UInt32 { constOp(.constant, typeUInt32(), [v]) }
    func constI32(_ v: Int32) -> UInt32 { constOp(.constant, typeInt32(), [UInt32(bitPattern: v)]) }
    func constF32(_ v: Float) -> UInt32 { constOp(.constant, typeFloat32(), [v.bitPattern]) }
    func constBool(_ v: Bool) -> UInt32 { constOp(v ? .constantTrue : .constantFalse, typeBool(), []) }
    func constComposite(_ type: UInt32, _ parts: [UInt32]) -> UInt32 { constOp(.constantComposite, type, parts) }
    func constNull(_ type: UInt32) -> UInt32 { constOp(.constantNull, type, []) }

    /// A module-scope OpVariable (any storage class but Function). Never deduplicated.
    func variable(_ pointerType: UInt32, _ storage: SPVStorage, initializer: UInt32? = nil) -> UInt32 {
        let id = newId()
        var ops: [UInt32] = [pointerType, id, storage.rawValue]
        if let i = initializer { ops.append(i) }
        put(&globals, .variable, ops)
        return id
    }

    /// Convenience: pointer type + variable.
    func variable(_ type: UInt32, storage: SPVStorage, initializer: UInt32? = nil) -> UInt32 {
        variable(typePointer(storage, type), storage, initializer: initializer)
    }

    // MARK: functions

    func function(returnType: UInt32, params: [UInt32], name: String? = nil) -> SPVFunction {
        let ft = typeFunction(returnType, params)
        let f = SPVFunction(module: self, returnType: returnType, functionType: ft, params: params)
        if let n = name { setName(f.id, n) }
        openFunctions += 1
        return f
    }

    fileprivate func append(function words: [UInt32]) {
        functions.append(contentsOf: words)
        openFunctions -= 1
    }

    // MARK: output

    func finish() throws(SPVError) -> [UInt32] {
        if let e = failed { throw e }
        if openFunctions != 0 { throw .openFunction }
        var out: [UInt32] = [0x0723_0203, 0x0001_0300, 0, bound, 0]
        out.reserveCapacity(5 + globals.count + functions.count + 64)
        out += capabilities; out += imports; out += memoryModel; out += entryPoints
        out += execModes; out += debug; out += annotations; out += globals; out += functions
        return out
    }
}

/// Little-endian bytes of a word stream (what vkCreateShaderModule wants).
func spvBytes(_ words: [UInt32]) -> [UInt8] {
    var out: [UInt8] = []
    out.reserveCapacity(words.count * 4)
    for w in words {
        out.append(UInt8(truncatingIfNeeded: w)); out.append(UInt8(truncatingIfNeeded: w >> 8))
        out.append(UInt8(truncatingIfNeeded: w >> 16)); out.append(UInt8(truncatingIfNeeded: w >> 24))
    }
    return out
}

/// One function under construction. Start blocks with `startBlock()` (or
/// `newLabel()` + `beginBlock`, for branch targets you need before they
/// exist) and end each with a terminator; `end()` hands the function to the
/// module. Function-storage variables go to the top of the first block.
final class SPVFunction {
    unowned(unsafe) let module: SPVModule
    let id: UInt32
    let returnType: UInt32
    let params: [UInt32]
    private let header: [UInt32]
    private var body: [UInt32] = []
    private var vars: [UInt32] = []
    private var firstLabelEnd = -1      // index in body just after the first OpLabel
    private var open = false            // inside a block, not yet terminated
    private var bad = false

    fileprivate init(module: SPVModule, returnType: UInt32, functionType: UInt32, params paramTypes: [UInt32]) {
        self.module = module
        self.returnType = returnType
        id = module.newId()
        var h: [UInt32] = []
        module.put(&h, .function, [returnType, id, 0, functionType])
        var ps: [UInt32] = []
        for t in paramTypes {
            let p = module.newId()
            ps.append(p)
            module.put(&h, .functionParameter, [t, p])
        }
        params = ps
        header = h
    }

    // MARK: blocks

    func newLabel() -> UInt32 { module.newId() }

    func beginBlock(_ label: UInt32) {
        if open { bad = true }
        module.put(&body, .label, [label])
        if firstLabelEnd < 0 { firstLabelEnd = body.count }
        open = true
    }

    func startBlock() -> UInt32 { let l = newLabel(); beginBlock(l); return l }

    private func terminate(_ op: SPVOp, _ ops: [UInt32]) {
        if !open { bad = true }
        module.put(&body, op, ops)
        open = false
    }

    func branch(_ target: UInt32) { terminate(.branch, [target]) }
    func branchConditional(_ cond: UInt32, _ t: UInt32, _ f: UInt32) { terminate(.branchConditional, [cond, t, f]) }
    func returnVoid() { terminate(.return, []) }
    func returnValue(_ v: UInt32) { terminate(.returnValue, [v]) }
    func unreachable() { terminate(.unreachable, []) }

    /// Before the block's branch: the block after the construct, for if/else.
    func selectionMerge(_ merge: UInt32) { put(.selectionMerge, [merge, 0]) }
    /// Before the loop header's branch. `continueTarget` branches back to the header.
    func loopMerge(_ merge: UInt32, continueTarget: UInt32) { put(.loopMerge, [merge, continueTarget, 0]) }

    /// OpFunctionEnd and hand over to the module.
    func end() {
        if open || bad { bad = true }
        var words = header
        if firstLabelEnd >= 0 {
            words += body[0..<firstLabelEnd]; words += vars; words += body[firstLabelEnd...]
        } else { words += body; bad = true }
        module.put(&words, .functionEnd, [])
        module.append(function: words)
        if bad && module.failed == nil { module.failed = .unterminatedBlock }
    }

    // MARK: instructions

    private func put(_ op: SPVOp, _ ops: [UInt32]) {
        if !open { bad = true }
        module.put(&body, op, ops)
    }

    /// Generic result-producing instruction. Pass `id` to use a pre-allocated
    /// result id (for phi back-edge values).
    @discardableResult
    func op(_ op: SPVOp, _ type: UInt32, _ operands: [UInt32], id: UInt32? = nil) -> UInt32 {
        let r = id ?? module.newId()
        put(op, [type, r] + operands)
        return r
    }

    /// Generic instruction with no result (stores, barriers, image writes).
    func op(_ op: SPVOp, _ operands: [UInt32]) { put(op, operands) }

    // memory
    func localVariable(_ pointerType: UInt32, initializer: UInt32? = nil) -> UInt32 {
        let r = module.newId()
        var ops: [UInt32] = [pointerType, r, SPVStorage.function.rawValue]
        if let i = initializer { ops.append(i) }
        module.put(&vars, .variable, ops)
        return r
    }
    func load(_ type: UInt32, _ pointer: UInt32) -> UInt32 { op(.load, type, [pointer]) }
    func store(_ pointer: UInt32, _ value: UInt32) { put(.store, [pointer, value]) }
    func accessChain(_ pointerType: UInt32, _ base: UInt32, _ indices: [UInt32]) -> UInt32 {
        op(.accessChain, pointerType, [base] + indices)
    }

    // composites
    func compositeConstruct(_ type: UInt32, _ parts: [UInt32]) -> UInt32 { op(.compositeConstruct, type, parts) }
    func compositeExtract(_ type: UInt32, _ composite: UInt32, _ indices: [UInt32]) -> UInt32 {
        op(.compositeExtract, type, [composite] + indices)
    }
    func compositeInsert(_ type: UInt32, _ object: UInt32, _ composite: UInt32, _ indices: [UInt32]) -> UInt32 {
        op(.compositeInsert, type, [object, composite] + indices)
    }
    func vectorShuffle(_ type: UInt32, _ a: UInt32, _ b: UInt32, _ components: [UInt32]) -> UInt32 {
        op(.vectorShuffle, type, [a, b] + components)
    }

    // arithmetic
    func iAdd(_ t: UInt32, _ a: UInt32, _ b: UInt32) -> UInt32 { op(.iAdd, t, [a, b]) }
    func iSub(_ t: UInt32, _ a: UInt32, _ b: UInt32) -> UInt32 { op(.iSub, t, [a, b]) }
    func iMul(_ t: UInt32, _ a: UInt32, _ b: UInt32) -> UInt32 { op(.iMul, t, [a, b]) }
    func uDiv(_ t: UInt32, _ a: UInt32, _ b: UInt32) -> UInt32 { op(.uDiv, t, [a, b]) }
    func uMod(_ t: UInt32, _ a: UInt32, _ b: UInt32) -> UInt32 { op(.uMod, t, [a, b]) }
    func fAdd(_ t: UInt32, _ a: UInt32, _ b: UInt32) -> UInt32 { op(.fAdd, t, [a, b]) }
    func fSub(_ t: UInt32, _ a: UInt32, _ b: UInt32) -> UInt32 { op(.fSub, t, [a, b]) }
    func fMul(_ t: UInt32, _ a: UInt32, _ b: UInt32) -> UInt32 { op(.fMul, t, [a, b]) }
    func fDiv(_ t: UInt32, _ a: UInt32, _ b: UInt32) -> UInt32 { op(.fDiv, t, [a, b]) }
    func fNegate(_ t: UInt32, _ a: UInt32) -> UInt32 { op(.fNegate, t, [a]) }
    func vectorTimesScalar(_ t: UInt32, _ v: UInt32, _ s: UInt32) -> UInt32 { op(.vectorTimesScalar, t, [v, s]) }
    func matrixTimesVector(_ t: UInt32, _ m: UInt32, _ v: UInt32) -> UInt32 { op(.matrixTimesVector, t, [m, v]) }
    func matrixTimesMatrix(_ t: UInt32, _ a: UInt32, _ b: UInt32) -> UInt32 { op(.matrixTimesMatrix, t, [a, b]) }
    func dot(_ t: UInt32, _ a: UInt32, _ b: UInt32) -> UInt32 { op(.dot, t, [a, b]) }
    func shiftLeft(_ t: UInt32, _ a: UInt32, _ b: UInt32) -> UInt32 { op(.shiftLeftLogical, t, [a, b]) }
    func shiftRight(_ t: UInt32, _ a: UInt32, _ b: UInt32) -> UInt32 { op(.shiftRightLogical, t, [a, b]) }
    func bitOr(_ t: UInt32, _ a: UInt32, _ b: UInt32) -> UInt32 { op(.bitwiseOr, t, [a, b]) }
    func bitAnd(_ t: UInt32, _ a: UInt32, _ b: UInt32) -> UInt32 { op(.bitwiseAnd, t, [a, b]) }

    // conversions
    func convertUToF(_ t: UInt32, _ a: UInt32) -> UInt32 { op(.convertUToF, t, [a]) }
    func convertSToF(_ t: UInt32, _ a: UInt32) -> UInt32 { op(.convertSToF, t, [a]) }
    func convertFToU(_ t: UInt32, _ a: UInt32) -> UInt32 { op(.convertFToU, t, [a]) }
    func convertFToS(_ t: UInt32, _ a: UInt32) -> UInt32 { op(.convertFToS, t, [a]) }
    func bitcast(_ t: UInt32, _ a: UInt32) -> UInt32 { op(.bitcast, t, [a]) }

    // comparisons and logic (the result type is a bool or bool vector)
    func compare(_ cmp: SPVOp, _ boolType: UInt32, _ a: UInt32, _ b: UInt32) -> UInt32 { op(cmp, boolType, [a, b]) }
    func logicalAnd(_ t: UInt32, _ a: UInt32, _ b: UInt32) -> UInt32 { op(.logicalAnd, t, [a, b]) }
    func logicalOr(_ t: UInt32, _ a: UInt32, _ b: UInt32) -> UInt32 { op(.logicalOr, t, [a, b]) }
    func logicalNot(_ t: UInt32, _ a: UInt32) -> UInt32 { op(.logicalNot, t, [a]) }
    func select(_ t: UInt32, _ cond: UInt32, _ a: UInt32, _ b: UInt32) -> UInt32 { op(.select, t, [cond, a, b]) }

    /// `pairs`: (value, id of the predecessor block). Pass `id` for a pre-allocated result.
    func phi(_ t: UInt32, _ pairs: [(UInt32, UInt32)], id: UInt32? = nil) -> UInt32 {
        var ops: [UInt32] = []
        for p in pairs { ops.append(p.0); ops.append(p.1) }
        return op(.phi, t, ops, id: id)
    }

    func call(_ t: UInt32, _ function: UInt32, _ args: [UInt32]) -> UInt32 { op(.functionCall, t, [function] + args) }

    /// GLSL.std.450 extended instruction.
    func glsl(_ inst: SPVGLSL, _ t: UInt32, _ args: [UInt32]) -> UInt32 {
        op(.extInst, t, [module.glsl(), inst.rawValue] + args)
    }

    // images
    func sampledImage(_ sampledImageType: UInt32, _ image: UInt32, _ sampler: UInt32) -> UInt32 {
        op(.sampledImage, sampledImageType, [image, sampler])
    }
    /// Implicit-LOD sample (fragment shaders only).
    func imageSample(_ t: UInt32, _ sampled: UInt32, _ coord: UInt32) -> UInt32 {
        op(.imageSampleImplicitLod, t, [sampled, coord])
    }
    /// Explicit LOD (Lod image operand = 2).
    func imageSampleLod(_ t: UInt32, _ sampled: UInt32, _ coord: UInt32, lod: UInt32) -> UInt32 {
        op(.imageSampleExplicitLod, t, [sampled, coord, 2, lod])
    }
    func imageFetch(_ t: UInt32, _ image: UInt32, _ coord: UInt32, lod: UInt32? = nil) -> UInt32 {
        var ops = [image, coord]
        if let l = lod { ops += [2, l] }
        return op(.imageFetch, t, ops)
    }
    func imageRead(_ t: UInt32, _ image: UInt32, _ coord: UInt32) -> UInt32 { op(.imageRead, t, [image, coord]) }
    func imageWrite(_ image: UInt32, _ coord: UInt32, _ texel: UInt32) { put(.imageWrite, [image, coord, texel]) }
    func imageQuerySize(_ t: UInt32, _ image: UInt32) -> UInt32 { op(.imageQuerySize, t, [image]) }
}
