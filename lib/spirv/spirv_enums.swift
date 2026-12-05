// SPIR-V numeric constants (SPIR-V 1.3 unified spec; only what the builder
// and the demo shaders use, plus a few neighbours).

enum SPVOp: UInt32 {
    case nop = 0, undef = 1
    case extInstImport = 11, extInst = 12
    case memoryModel = 14, entryPoint = 15, executionMode = 16, capability = 17
    case typeVoid = 19, typeBool = 20, typeInt = 21, typeFloat = 22, typeVector = 23
    case typeMatrix = 24, typeImage = 25, typeSampler = 26, typeSampledImage = 27
    case typeArray = 28, typeRuntimeArray = 29, typeStruct = 30, typePointer = 32
    case typeFunction = 33
    case constantTrue = 41, constantFalse = 42, constant = 43, constantComposite = 44
    case constantNull = 46
    case function = 54, functionParameter = 55, functionEnd = 56, functionCall = 57
    case variable = 59, load = 61, store = 62, accessChain = 65
    case decorate = 71, memberDecorate = 72
    case vectorShuffle = 79, compositeConstruct = 80, compositeExtract = 81
    case compositeInsert = 82, transpose = 84
    case sampledImage = 86, imageSampleImplicitLod = 87, imageSampleExplicitLod = 88
    case imageFetch = 95, imageRead = 98, imageWrite = 99, image = 100, imageQuerySize = 104
    case convertFToU = 109, convertFToS = 110, convertSToF = 111, convertUToF = 112
    case uConvert = 113, sConvert = 114, fConvert = 115, bitcast = 124
    case sNegate = 126, fNegate = 127
    case iAdd = 128, fAdd = 129, iSub = 130, fSub = 131, iMul = 132, fMul = 133
    case uDiv = 134, sDiv = 135, fDiv = 136, uMod = 137, sRem = 138, sMod = 139
    case fRem = 140, fMod = 141
    case vectorTimesScalar = 142, matrixTimesScalar = 143, vectorTimesMatrix = 144
    case matrixTimesVector = 145, matrixTimesMatrix = 146, dot = 148
    case logicalOr = 166, logicalAnd = 167, logicalNot = 168, select = 169
    case iEqual = 170, iNotEqual = 171, uGreaterThan = 172, sGreaterThan = 173
    case uGreaterThanEqual = 174, sGreaterThanEqual = 175, uLessThan = 176
    case sLessThan = 177, uLessThanEqual = 178, sLessThanEqual = 179
    case fOrdEqual = 180, fOrdNotEqual = 182, fOrdLessThan = 184, fOrdGreaterThan = 186
    case fOrdLessThanEqual = 188, fOrdGreaterThanEqual = 190
    case shiftRightLogical = 194, shiftRightArithmetic = 195, shiftLeftLogical = 196
    case bitwiseOr = 197, bitwiseXor = 198, bitwiseAnd = 199, not = 200
    case controlBarrier = 224
    case phi = 245, loopMerge = 246, selectionMerge = 247, label = 248
    case branch = 249, branchConditional = 250
    case `return` = 253, returnValue = 254, unreachable = 255
    case name = 5, memberName = 6
}

enum SPVCapability: UInt32 {
    case matrix = 0, shader = 1, sampled1D = 43, image1D = 44, imageQuery = 50
    case storageImageExtendedFormats = 49
}

enum SPVExecutionModel: UInt32 { case vertex = 0, fragment = 4, glCompute = 5 }

enum SPVExecutionMode: UInt32 { case originUpperLeft = 7, localSize = 17 }

enum SPVStorage: UInt32 {
    case uniformConstant = 0, input = 1, uniform = 2, output = 3, workgroup = 4
    case crossWorkgroup = 5, `private` = 6, function = 7, pushConstant = 9
    case image = 11, storageBuffer = 12
}

enum SPVDecoration: UInt32 {
    case block = 2, colMajor = 5, arrayStride = 6, matrixStride = 7, builtIn = 11
    case flat = 14, nonWritable = 24, nonReadable = 25, location = 30, binding = 33
    case descriptorSet = 34, offset = 35
}

enum SPVBuiltIn: UInt32 {
    case position = 0, fragCoord = 15, vertexIndex = 42, instanceIndex = 43
    case globalInvocationId = 28, localInvocationId = 27, workgroupId = 26
}

enum SPVDim: UInt32 { case dim1D = 0, dim2D = 1, dim3D = 2, cube = 3 }

/// GLSL.std.450 extended instruction numbers.
enum SPVGLSL: UInt32 {
    case round = 1, trunc = 3, fAbs = 4, sAbs = 5, floor = 8, ceil = 9, fract = 10
    case sin = 13, cos = 14, pow = 26, exp = 27, log = 28, exp2 = 29, log2 = 30
    case sqrt = 31, inverseSqrt = 32, fMin = 37, uMin = 38, sMin = 39
    case fMax = 40, uMax = 41, sMax = 42, fClamp = 43, uClamp = 44, sClamp = 45
    case fMix = 46, step = 48, smoothStep = 49, length = 66, distance = 67
    case cross = 68, normalize = 69
}

enum SPVError: Error {
    /// A function was started with `SPVModule.function` and never `end()`ed.
    case openFunction
    /// A block has no terminator, or one function was ended twice.
    case unterminatedBlock
    /// An instruction exceeded 65535 words.
    case instructionTooLong
}
