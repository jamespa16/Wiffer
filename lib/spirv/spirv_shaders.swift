// Demo shaders built with SPVModule (no glslang, no checked-in blobs).
// The interfaces (bindings, push-constant layouts, locations) are a
// contract with lib/vk and the demos: see SDK.md, section "spirv".

/// Empty array on a builder failure (cannot happen for these fixed shaders).
private func spvDone(_ m: SPVModule) -> [UInt32] {
    do throws(SPVError) { return try m.finish() } catch { return [] }
}

/// GLCompute 64x1x1. set 0 binding 0: storage buffer { uint data[]; }.
/// Push constants { uint count @0; uint seed @4 }.
/// For i = GlobalInvocationId.x, i < count: data[i] = i * 3 + seed.
func spvComputeFillShader() -> [UInt32] {
    let m = SPVModule()
    m.addCapability(.shader)
    let void = m.typeVoid(), u32 = m.typeUInt32(), uvec3 = m.typeVector(u32, 3), bool = m.typeBool()

    let data = m.typeRuntimeArray(u32, stride: 4)
    let buf = m.typeStruct([data])
    m.decorateBlock(buf, offsets: [0])
    let bufVar = m.variable(buf, storage: .storageBuffer)
    m.decorateBinding(bufVar, set: 0, binding: 0)

    let pc = m.typeStruct([u32, u32])
    m.decorateBlock(pc, offsets: [0, 4])
    let pcVar = m.variable(pc, storage: .pushConstant)

    let gid = m.variable(uvec3, storage: .input)
    m.decorateBuiltIn(gid, .globalInvocationId)

    let c0 = m.constU32(0), c1 = m.constU32(1), c3 = m.constU32(3)
    let pcU32 = m.typePointer(.pushConstant, u32)
    let sbU32 = m.typePointer(.storageBuffer, u32)

    let f = m.function(returnType: void, params: [], name: "main")
    _ = f.startBlock()
    let ids = f.load(uvec3, gid)
    let i = f.compositeExtract(u32, ids, [0])
    let count = f.load(u32, f.accessChain(pcU32, pcVar, [c0]))
    let seed = f.load(u32, f.accessChain(pcU32, pcVar, [c1]))
    let inRange = f.compare(.uLessThan, bool, i, count)
    let work = f.newLabel(), merge = f.newLabel()
    f.selectionMerge(merge)
    f.branchConditional(inRange, work, merge)
    f.beginBlock(work)
    let v = f.iAdd(u32, f.iMul(u32, i, c3), seed)
    f.store(f.accessChain(sbU32, bufVar, [c0, i]), v)
    f.branch(merge)
    f.beginBlock(merge)
    f.returnVoid()
    f.end()

    m.addEntryPoint(.glCompute, f.id, "main", interface: [gid])
    m.addExecutionMode(f.id, .localSize, [64, 1, 1])
    return spvDone(m)
}

/// GLCompute 8x8x1. set 0 binding 0: storage buffer { uint pixels[]; }.
/// Push constants { uint width @0; uint height @4; float centerX @8;
/// float centerY @12; float scale @16; uint maxIter @20 }.
/// Writes pixels[y*width+x] = 0x00RRGGBB (0 inside the set).
func spvMandelbrotShader() -> [UInt32] {
    let m = SPVModule()
    m.addCapability(.shader)
    let void = m.typeVoid(), u32 = m.typeUInt32(), f32 = m.typeFloat32()
    let uvec3 = m.typeVector(u32, 3), bool = m.typeBool()

    let pixels = m.typeRuntimeArray(u32, stride: 4)
    let buf = m.typeStruct([pixels])
    m.decorateBlock(buf, offsets: [0])
    let bufVar = m.variable(buf, storage: .storageBuffer)
    m.decorateBinding(bufVar, set: 0, binding: 0)

    let pc = m.typeStruct([u32, u32, f32, f32, f32, u32])
    m.decorateBlock(pc, offsets: [0, 4, 8, 12, 16, 20])
    let pcVar = m.variable(pc, storage: .pushConstant)

    let gid = m.variable(uvec3, storage: .input)
    m.decorateBuiltIn(gid, .globalInvocationId)

    let pcU32 = m.typePointer(.pushConstant, u32), pcF32 = m.typePointer(.pushConstant, f32)
    let sbU32 = m.typePointer(.storageBuffer, u32)
    func ci(_ v: UInt32) -> UInt32 { m.constU32(v) }
    let zero = m.constF32(0), half = m.constF32(0.5), two = m.constF32(2), four = m.constF32(4)
    let one = m.constF32(1), k255 = m.constF32(255), tau = m.constF32(6.28318530718)
    let freq = m.constF32(0.04), offG = m.constF32(0.33), offB = m.constF32(0.67)
    let u0 = ci(0), u1 = ci(1), u8 = ci(8), u16 = ci(16)

    let f = m.function(returnType: void, params: [], name: "main")
    let entry = f.startBlock()
    _ = entry
    let g = f.load(uvec3, gid)
    let x = f.compositeExtract(u32, g, [0]), y = f.compositeExtract(u32, g, [1])
    func pcU(_ i: UInt32) -> UInt32 { f.load(u32, f.accessChain(pcU32, pcVar, [ci(i)])) }
    func pcF(_ i: UInt32) -> UInt32 { f.load(f32, f.accessChain(pcF32, pcVar, [ci(i)])) }
    let width = pcU(0), height = pcU(1)
    let inside = f.logicalAnd(bool, f.compare(.uLessThan, bool, x, width), f.compare(.uLessThan, bool, y, height))
    let work = f.newLabel(), outerMerge = f.newLabel()
    f.selectionMerge(outerMerge)
    f.branchConditional(inside, work, outerMerge)

    f.beginBlock(work)
    let centerX = pcF(2), centerY = pcF(3), scale = pcF(4), maxIter = pcU(5)
    let fx = f.convertUToF(f32, x), fy = f.convertUToF(f32, y)
    let fw = f.convertUToF(f32, width), fh = f.convertUToF(f32, height)
    let dx = f.fSub(f32, fx, f.fMul(f32, fw, half))
    let dy = f.fSub(f32, fy, f.fMul(f32, fh, half))
    let cx = f.fAdd(f32, centerX, f.fMul(f32, dx, scale))
    let cy = f.fAdd(f32, centerY, f.fMul(f32, dy, scale))

    let header = f.newLabel(), check = f.newLabel(), body = f.newLabel()
    let cont = f.newLabel(), merge = f.newLabel()
    let iterNext = m.newId(), zxNext = m.newId(), zyNext = m.newId()
    f.branch(header)

    f.beginBlock(header)
    let iter = f.phi(u32, [(u0, work), (iterNext, cont)])
    let zx = f.phi(f32, [(zero, work), (zxNext, cont)])
    let zy = f.phi(f32, [(zero, work), (zyNext, cont)])
    f.loopMerge(merge, continueTarget: cont)
    f.branch(check)

    f.beginBlock(check)
    let x2 = f.fMul(f32, zx, zx), y2 = f.fMul(f32, zy, zy)
    let r2 = f.fAdd(f32, x2, y2)
    let keepGoing = f.logicalAnd(bool, f.compare(.uLessThan, bool, iter, maxIter),
                                 f.compare(.fOrdLessThanEqual, bool, r2, four))
    f.branchConditional(keepGoing, body, merge)

    f.beginBlock(body)
    f.op(.fAdd, f32, [f.fSub(f32, x2, y2), cx], id: zxNext)
    f.op(.fAdd, f32, [f.fMul(f32, two, f.fMul(f32, zx, zy)), cy], id: zyNext)
    f.branch(cont)

    f.beginBlock(cont)
    f.op(.iAdd, u32, [iter, u1], id: iterNext)
    f.branch(header)

    f.beginBlock(merge)
    let insideSet = f.compare(.iEqual, bool, iter, maxIter)
    // Smooth iteration count; clamp r2 so the logs stay finite for points in the set.
    let rr = f.glsl(.fMax, f32, [r2, four])
    let lg = f.glsl(.log2, f32, [f.fMul(f32, half, f.glsl(.log2, f32, [rr]))])
    let mu = f.fSub(f32, f.fAdd(f32, f.convertUToF(f32, iter), one), lg)
    let t = f.fMul(f32, mu, freq)
    func channel(_ off: UInt32?) -> UInt32 {
        let tt = off == nil ? t : f.fAdd(f32, t, off!)
        let c = f.glsl(.cos, f32, [f.fMul(f32, tau, tt)])
        let v = f.fAdd(f32, half, f.fMul(f32, half, c))
        let b = f.fAdd(f32, f.fMul(f32, f.glsl(.fClamp, f32, [v, zero, one]), k255), half)
        return f.convertFToU(u32, b)
    }
    let r = channel(nil), gch = channel(offG), b = channel(offB)
    let packed = f.bitOr(u32, f.bitOr(u32, f.shiftLeft(u32, r, u16), f.shiftLeft(u32, gch, u8)), b)
    let color = f.select(u32, insideSet, u0, packed)
    let index = f.iAdd(u32, f.iMul(u32, y, width), x)
    f.store(f.accessChain(sbU32, bufVar, [u0, index]), color)
    f.branch(outerMerge)

    f.beginBlock(outerMerge)
    f.returnVoid()
    f.end()

    m.addEntryPoint(.glCompute, f.id, "main", interface: [gid])
    m.addExecutionMode(f.id, .localSize, [8, 8, 1])
    return spvDone(m)
}

/// Vertex: no inputs; position and color from constant arrays indexed by
/// VertexIndex (red, green, blue). Output location 0: vec3 color.
func spvTriangleVertexShader() -> [UInt32] {
    let m = SPVModule()
    m.addCapability(.shader)
    let void = m.typeVoid(), f32 = m.typeFloat32(), i32 = m.typeInt32()
    let vec2 = m.typeVector(f32, 2), vec3 = m.typeVector(f32, 3), vec4 = m.typeVector(f32, 4)
    let three = m.constU32(3)
    let posArr = m.typeArray(vec2, length: three), colArr = m.typeArray(vec3, length: three)
    func v2(_ a: Float, _ b: Float) -> UInt32 { m.constComposite(vec2, [m.constF32(a), m.constF32(b)]) }
    func v3(_ a: Float, _ b: Float, _ c: Float) -> UInt32 {
        m.constComposite(vec3, [m.constF32(a), m.constF32(b), m.constF32(c)])
    }
    let positions = m.constComposite(posArr, [v2(0, -0.5), v2(0.5, 0.5), v2(-0.5, 0.5)])
    let colors = m.constComposite(colArr, [v3(1, 0, 0), v3(0, 1, 0), v3(0, 0, 1)])
    let posVar = m.variable(posArr, storage: .private, initializer: positions)
    let colVar = m.variable(colArr, storage: .private, initializer: colors)

    let vertexIndex = m.variable(i32, storage: .input)
    m.decorateBuiltIn(vertexIndex, .vertexIndex)
    let outPos = m.variable(vec4, storage: .output)
    m.decorateBuiltIn(outPos, .position)
    let outColor = m.variable(vec3, storage: .output)
    m.decorateLocation(outColor, 0)

    let privV2 = m.typePointer(.private, vec2), privV3 = m.typePointer(.private, vec3)
    let f = m.function(returnType: void, params: [], name: "main")
    _ = f.startBlock()
    let idx = f.load(i32, vertexIndex)
    let p = f.load(vec2, f.accessChain(privV2, posVar, [idx]))
    let c = f.load(vec3, f.accessChain(privV3, colVar, [idx]))
    let px = f.compositeExtract(f32, p, [0]), py = f.compositeExtract(f32, p, [1])
    f.store(outPos, f.compositeConstruct(vec4, [px, py, m.constF32(0), m.constF32(1)]))
    f.store(outColor, c)
    f.returnVoid()
    f.end()

    m.addEntryPoint(.vertex, f.id, "main", interface: [vertexIndex, outPos, outColor])
    return spvDone(m)
}

/// Fragment: input location 0 vec3 color; output location 0 vec4(color, 1).
func spvTriangleFragmentShader() -> [UInt32] {
    let m = SPVModule()
    m.addCapability(.shader)
    let void = m.typeVoid(), f32 = m.typeFloat32()
    let vec3 = m.typeVector(f32, 3), vec4 = m.typeVector(f32, 4)
    let inColor = m.variable(vec3, storage: .input)
    m.decorateLocation(inColor, 0)
    let outColor = m.variable(vec4, storage: .output)
    m.decorateLocation(outColor, 0)
    let f = m.function(returnType: void, params: [], name: "main")
    _ = f.startBlock()
    let c = f.load(vec3, inColor)
    let r = f.compositeExtract(f32, c, [0]), g = f.compositeExtract(f32, c, [1])
    let b = f.compositeExtract(f32, c, [2])
    f.store(outColor, f.compositeConstruct(vec4, [r, g, b, m.constF32(1)]))
    f.returnVoid()
    f.end()
    m.addEntryPoint(.fragment, f.id, "main", interface: [inColor, outColor])
    m.addExecutionMode(f.id, .originUpperLeft)
    return spvDone(m)
}

/// Vertex: inputs location 0 position, 1 normal, 2 color (vec3). Push
/// constants { mat4 mvp @0; mat4 model @64 } (ColMajor, MatrixStride 16).
/// Outputs: Position = mvp * vec4(pos, 1); location 0 color; location 1
/// world normal = (model * vec4(n, 0)).xyz.
func spvMeshVertexShader() -> [UInt32] {
    let m = SPVModule()
    m.addCapability(.shader)
    let void = m.typeVoid(), f32 = m.typeFloat32()
    let vec3 = m.typeVector(f32, 3), vec4 = m.typeVector(f32, 4), mat4 = m.typeMatrix(vec4, 4)

    let pc = m.typeStruct([mat4, mat4])
    m.decorateBlock(pc, offsets: [0, 64])
    m.memberColMajor(pc, 0, stride: 16)
    m.memberColMajor(pc, 1, stride: 16)
    let pcVar = m.variable(pc, storage: .pushConstant)

    let inPos = m.variable(vec3, storage: .input), inNormal = m.variable(vec3, storage: .input)
    let inColor = m.variable(vec3, storage: .input)
    m.decorateLocation(inPos, 0); m.decorateLocation(inNormal, 1); m.decorateLocation(inColor, 2)
    let outPos = m.variable(vec4, storage: .output)
    m.decorateBuiltIn(outPos, .position)
    let outColor = m.variable(vec3, storage: .output), outNormal = m.variable(vec3, storage: .output)
    m.decorateLocation(outColor, 0); m.decorateLocation(outNormal, 1)

    let pcMat = m.typePointer(.pushConstant, mat4)
    let f = m.function(returnType: void, params: [], name: "main")
    _ = f.startBlock()
    let mvp = f.load(mat4, f.accessChain(pcMat, pcVar, [m.constU32(0)]))
    let model = f.load(mat4, f.accessChain(pcMat, pcVar, [m.constU32(1)]))
    let pos = f.load(vec3, inPos), nrm = f.load(vec3, inNormal)
    func xyz(_ v: UInt32) -> [UInt32] { (0..<3).map { f.compositeExtract(f32, v, [UInt32($0)]) } }
    let one = m.constF32(1), zero = m.constF32(0)
    f.store(outPos, f.matrixTimesVector(vec4, mvp, f.compositeConstruct(vec4, xyz(pos) + [one])))
    let wn = f.matrixTimesVector(vec4, model, f.compositeConstruct(vec4, xyz(nrm) + [zero]))
    f.store(outNormal, f.vectorShuffle(vec3, wn, wn, [0, 1, 2]))
    f.store(outColor, f.load(vec3, inColor))
    f.returnVoid()
    f.end()

    m.addEntryPoint(.vertex, f.id, "main", interface: [inPos, inNormal, inColor, outPos, outColor, outNormal])
    return spvDone(m)
}

/// Fragment: inputs location 0 color, 1 normal; output location 0 vec4:
/// color * (0.2 + 0.8 * max(dot(normalize(n), normalize(L)), 0)), alpha 1,
/// with the fixed light direction L = (0.4, 0.8, 0.5).
func spvMeshFragmentShader() -> [UInt32] {
    let m = SPVModule()
    m.addCapability(.shader)
    let void = m.typeVoid(), f32 = m.typeFloat32()
    let vec3 = m.typeVector(f32, 3), vec4 = m.typeVector(f32, 4)
    let inColor = m.variable(vec3, storage: .input), inNormal = m.variable(vec3, storage: .input)
    m.decorateLocation(inColor, 0); m.decorateLocation(inNormal, 1)
    let outColor = m.variable(vec4, storage: .output)
    m.decorateLocation(outColor, 0)
    let light = m.constComposite(vec3, [m.constF32(0.4), m.constF32(0.8), m.constF32(0.5)])
    let f = m.function(returnType: void, params: [], name: "main")
    _ = f.startBlock()
    let color = f.load(vec3, inColor), n = f.load(vec3, inNormal)
    let nn = f.glsl(.normalize, vec3, [n]), ln = f.glsl(.normalize, vec3, [light])
    let diff = f.glsl(.fMax, f32, [f.dot(f32, nn, ln), m.constF32(0)])
    let k = f.fAdd(f32, m.constF32(0.2), f.fMul(f32, m.constF32(0.8), diff))
    let lit = f.vectorTimesScalar(vec3, color, k)
    let r = f.compositeExtract(f32, lit, [0]), g = f.compositeExtract(f32, lit, [1])
    let b = f.compositeExtract(f32, lit, [2])
    f.store(outColor, f.compositeConstruct(vec4, [r, g, b, m.constF32(1)]))
    f.returnVoid()
    f.end()
    m.addEntryPoint(.fragment, f.id, "main", interface: [inColor, inNormal, outColor])
    m.addExecutionMode(f.id, .originUpperLeft)
    return spvDone(m)
}
