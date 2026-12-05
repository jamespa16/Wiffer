// lib/spirv host tests: structure, golden words, dedup, spirv-val.

/// Structural check: header, every result id defined once and < bound,
/// logical layout order. Returns a problem description or nil.
private func spvStructure(_ w: [UInt32]) -> String? {
    if w.count < 5 { return "short" }
    if w[0] != 0x0723_0203 { return "magic" }
    if w[1] != 0x0001_0300 { return "version" }
    if w[4] != 0 { return "schema" }
    let bound = w[3]
    var defined = [Bool](repeating: false, count: Int(bound))
    var i = 5
    var rank = 0, inFunction = false
    while i < w.count {
        let op = w[i] & 0xFFFF, wc = Int(w[i] >> 16)
        if wc == 0 || i + wc > w.count { return "bad word count at \(i)" }
        var r = -1
        var resultAt = 0
        switch op {
        case 17: r = 0                                  // Capability
        case 11: r = 1; resultAt = 1                    // ExtInstImport
        case 14: r = 2                                  // MemoryModel
        case 15: r = 3                                  // EntryPoint
        case 16: r = 4                                  // ExecutionMode
        case 5, 6: r = 5                                // Name, MemberName
        case 71, 72: r = 6                              // (Member)Decorate
        case 19...39, 41...44, 46: r = 7; resultAt = (op >= 41 ? 2 : 1)
        case 59 where !inFunction: r = 7; resultAt = 2
        case 54: r = 8; inFunction = true; resultAt = 2
        case 56: r = 8; inFunction = false
        default:
            if !inFunction { return "unexpected op \(op) outside a function" }
            r = 8
            switch op {
            case 62, 246, 247, 249, 250, 253, 254, 255, 99, 224: resultAt = 0
            case 248: resultAt = 1
            default: resultAt = 2
            }
        }
        if r < rank { return "section order: op \(op) at \(i)" }
        rank = r
        if resultAt > 0 {
            if wc <= resultAt { return "no result id op \(op)" }
            let id = w[i + resultAt]
            if id == 0 || id >= bound { return "id \(id) out of range" }
            if defined[Int(id)] { return "id \(id) defined twice" }
            defined[Int(id)] = true
        }
        i += wc
    }
    if inFunction { return "unterminated function" }
    return nil
}

private func spvValidate(_ t: Tests, _ name: String, _ words: [UInt32]) {
    t.check(!words.isEmpty, "\(name): built")
    if let p = spvStructure(words) { t.check(false, "\(name): structure", p) }
    if !spvValAvailable { return }
    let path = "build/hosttest/spv_\(name).spv"
    if !hostWriteFile(path, spvBytes(words)) { t.check(false, "\(name): write"); return }
    let cmd = "spirv-val --target-env vulkan1.1 \(path) 2>&1"
    guard let p = host_popen(cmd) else { t.check(false, "\(name): popen"); return }
    var out: [UInt8] = []
    var buf = [UInt8](repeating: 0, count: 4096)
    while true {
        let n = buf.withUnsafeMutableBytes { fread($0.baseAddress, 1, 4096, p) }
        if n <= 0 { break }
        out.append(contentsOf: buf[0..<n])
    }
    let rc = host_pclose(p)
    t.check(rc == 0, "\(name): spirv-val", String(decoding: out.prefix(600), as: UTF8.self))
}

private var spvValAvailable: Bool {
    host_system("command -v spirv-val >/dev/null 2>&1") == 0
}

func libTests(_ t: Tests) {
    t.section("golden minimal module")
    do {
        let m = SPVModule()
        m.addCapability(.shader)
        let void = m.typeVoid()            // %1
        let f = m.function(returnType: void, params: [])   // fn type %2, function %3
        _ = f.startBlock()                 // %4
        f.returnVoid()
        f.end()
        m.addEntryPoint(.glCompute, f.id, "main", interface: [])
        m.addExecutionMode(f.id, .localSize, [1, 1, 1])
        let want: [UInt32] = [
            0x0723_0203, 0x0001_0300, 0, 5, 0,
            0x0002_0011, 1,                                   // OpCapability Shader
            0x0003_000E, 0, 1,                                // OpMemoryModel Logical GLSL450
            0x0005_000F, 5, 3, 0x6E69_616D, 0,                // OpEntryPoint GLCompute %3 "main"
            0x0006_0010, 3, 17, 1, 1, 1,                      // OpExecutionMode %3 LocalSize 1 1 1
            0x0002_0013, 1,                                   // %1 = OpTypeVoid
            0x0003_0021, 2, 1,                                // %2 = OpTypeFunction %1
            0x0005_0036, 1, 3, 0, 2,                          // %3 = OpFunction %1 None %2
            0x0002_00F8, 4,                                   // %4 = OpLabel
            0x0001_00FD,                                      // OpReturn
            0x0001_0038,                                      // OpFunctionEnd
        ]
        do throws(SPVError) {
            let got = try m.finish()
            t.check(got == want, "words", "got \(got.map { String($0, radix: 16) })")
            let bytes = spvBytes(got)
            t.equal(bytes.count, got.count * 4, "byte count")
            t.equal(Array(bytes[0..<4]), [0x03, 0x02, 0x23, 0x07], "little-endian magic")
        } catch { t.check(false, "finish") }
    }

    t.section("golden types and constants")
    do {
        let m = SPVModule()
        let f32 = m.typeFloat32()          // %1
        let v3 = m.typeVector(f32, 3)      // %2
        let c = m.constF32(1.0)            // %3
        let k = m.constComposite(v3, [c, c, c])   // %4
        _ = k
        do throws(SPVError) {
            let got = try m.finish()
            let want: [UInt32] = [
                0x0723_0203, 0x0001_0300, 0, 5, 0,
                0x0003_000E, 0, 1,
                0x0003_0016, 1, 32,
                0x0004_0017, 2, 1, 3,
                0x0004_002B, 1, 3, 0x3F80_0000,
                0x0006_002C, 2, 4, 3, 3, 3,
            ]
            t.check(got == want, "words", "got \(got.map { String($0, radix: 16) })")
        } catch { t.check(false, "finish") }
    }

    t.section("dedup")
    do {
        let m = SPVModule()
        let a = m.typeFloat32(), b = m.typeFloat(32)
        t.check(a == b, "float")
        t.check(m.typeInt32() != m.typeUInt32(), "signedness differs")
        t.check(m.typeUInt32() == m.typeInt(32, signed: false), "uint")
        let v = m.typeVector(a, 4)
        t.check(v == m.typeVector(b, 4) && v != m.typeVector(a, 3), "vector")
        t.check(m.typeMatrix(v, 4) == m.typeMatrix(v, 4), "matrix")
        t.check(m.constU32(7) == m.constU32(7) && m.constU32(7) != m.constU32(8), "const u32")
        t.check(m.constI32(7) != m.constU32(7), "const i32 vs u32")
        t.check(m.constF32(0.5) == m.constF32(0.5), "const f32")
        t.check(m.constBool(true) == m.constBool(true) && m.constBool(true) != m.constBool(false), "bool")
        t.check(m.typePointer(.input, v) == m.typePointer(.input, v) && m.typePointer(.input, v) != m.typePointer(.output, v), "pointer")
        t.check(m.typeStruct([a]) != m.typeStruct([a]), "structs are distinct")
        let r1 = m.typeRuntimeArray(a, stride: 4)
        t.check(r1 == m.typeRuntimeArray(a, stride: 4) && r1 != m.typeRuntimeArray(a, stride: 8), "runtime array")
        t.check(m.glsl() == m.glsl(), "glsl import once")
        t.check(m.constComposite(v, [m.constF32(0), m.constF32(0), m.constF32(0), m.constF32(1)])
                == m.constComposite(v, [m.constF32(0), m.constF32(0), m.constF32(0), m.constF32(1)]), "composite")
        do throws(SPVError) {
            let w = try m.finish()
            if let p = spvStructure(w) { t.check(false, "structure", p) }
            // one OpExtInstImport
            var n = 0, i = 5
            while i < w.count { if w[i] & 0xFFFF == 11 { n += 1 }; i += Int(w[i] >> 16) }
            t.equal(n, 1, "one ExtInstImport")
        } catch { t.check(false, "finish") }
    }

    t.section("errors")
    do {
        let m = SPVModule()
        let f = m.function(returnType: m.typeVoid(), params: [])
        _ = f
        do throws(SPVError) { _ = try m.finish(); t.check(false, "open function accepted") } catch {
            t.check(error == .openFunction, "open function")
        }
        let m2 = SPVModule()
        let f2 = m2.function(returnType: m2.typeVoid(), params: [])
        _ = f2.startBlock()
        f2.end()    // no terminator
        do throws(SPVError) { _ = try m2.finish(); t.check(false, "unterminated accepted") } catch {
            t.check(error == .unterminatedBlock, "unterminated block")
        }
        let m3 = SPVModule()
        m3.setName(1, String(repeating: "x", count: 300_000))
        do throws(SPVError) { _ = try m3.finish(); t.check(false, "long accepted") } catch {
            t.check(error == .instructionTooLong, "instruction too long")
        }
    }

    t.section("demo shaders")
    if !spvValAvailable { print("note spirv: spirv-val not found; skipping external validation") }
    spvValidate(t, "compute_fill", spvComputeFillShader())
    spvValidate(t, "mandelbrot", spvMandelbrotShader())
    spvValidate(t, "triangle_vert", spvTriangleVertexShader())
    spvValidate(t, "triangle_frag", spvTriangleFragmentShader())
    spvValidate(t, "mesh_vert", spvMeshVertexShader())
    spvValidate(t, "mesh_frag", spvMeshFragmentShader())

    t.section("builder coverage")
    do {
        // Local variable, function call, select, sampled image: a textured fragment shader.
        let m = SPVModule()
        m.addCapability(.shader)
        let void = m.typeVoid(), f32 = m.typeFloat32(), bool = m.typeBool()
        let vec2 = m.typeVector(f32, 2), vec4 = m.typeVector(f32, 4)
        let img = m.typeImage(sampled: f32)
        let sampledTy = m.typeSampledImage(img)
        let tex = m.variable(sampledTy, storage: .uniformConstant)
        m.decorateBinding(tex, set: 0, binding: 1)
        let uv = m.variable(vec2, storage: .input); m.decorateLocation(uv, 0)
        let out = m.variable(vec4, storage: .output); m.decorateLocation(out, 0)

        let half = m.function(returnType: f32, params: [f32], name: "half")
        _ = half.startBlock()
        half.returnValue(half.fMul(f32, half.params[0], m.constF32(0.5)))
        half.end()

        let f = m.function(returnType: void, params: [], name: "main")
        let slot = f.localVariable(m.typePointer(.function, f32), initializer: m.constF32(1))
        _ = f.startBlock()
        let s = f.imageSample(vec4, f.load(sampledTy, tex), f.load(vec2, uv))
        let a = f.compositeExtract(f32, s, [3])
        let h = f.call(f32, half.id, [a])
        f.store(slot, h)
        let cond = f.compare(.fOrdGreaterThan, bool, f.load(f32, slot), m.constF32(0.25))
        let pick = f.select(f32, cond, a, m.constF32(0))
        f.store(out, f.vectorTimesScalar(vec4, s, pick))
        f.returnVoid()
        f.end()
        m.addEntryPoint(.fragment, f.id, "main", interface: [uv, out])
        m.addExecutionMode(f.id, .originUpperLeft)
        do throws(SPVError) { spvValidate(t, "coverage_frag", try m.finish()) } catch { t.check(false, "finish") }
    }
}
