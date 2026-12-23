// The runtime's functions that calls of can appear after SIL: RuntimeFunctions.def in Swift's
// include/swift/Runtime (Apache License 2.0 with Runtime Library Exception; swift.org), those
// that the Embedded standard library has. The same as
// tools/swallow/silroute/silopt/runtime-functions.txt, and what lib/sillower calls itself.
let cmpRuntime: [StaticString] = [
    "_swift_embedded_error_destroy_impl", "_swift_exceptionPersonality", "_swift_fatalError",
    "swift_allocBox", "swift_allocBoxTyped", "swift_allocEmptyBox", "swift_allocError", "swift_allocObject",
    "swift_allocObjectTyped", "swift_allocRawTyped", "swift_bridgeObjectRelease",
    "swift_bridgeObjectRelease_n", "swift_bridgeObjectRetain", "swift_bridgeObjectRetain_n",
    "swift_clearSensitive", "swift_coroFrameAlloc", "swift_coroFrameAllocTyped",
    "swift_coroFrameDeallocTyped", "swift_deallocBox", "swift_deallocClassInstance",
    "swift_deallocClassInstanceTyped", "swift_deallocError", "swift_deallocObject",
    "swift_deallocObjectTyped", "swift_deallocPartialClassInstance", "swift_deallocPartialClassInstanceTyped",
    "swift_deallocRawTyped", "swift_deallocUninitializedObject", "swift_deallocUninitializedObjectTyped",
    "swift_deletedMethodError", "swift_dynamicCast", "swift_dynamicCastClass",
    "swift_dynamicCastClassUnconditional", "swift_dynamicCastTest", "swift_errorInMain", "swift_errorRelease",
    "swift_errorRetain", "swift_getErrorValue", "swift_getObjectType", "swift_getPlatformLayerVersion",
    "swift_initStackObject", "swift_initStaticObject", "swift_intToFloat32", "swift_intToFloat64",
    "swift_isClassType", "swift_isEscapingClosureAtFileLocation", "swift_isUniquelyReferenced_native",
    "swift_isUniquelyReferenced_nonNull_native", "swift_makeBoxUnique", "swift_makeBoxUniqueTyped",
    "swift_nonatomic_release", "swift_nonatomic_release_n", "swift_nonatomic_retain",
    "swift_nonatomic_retain_n", "swift_nonatomic_unownedRelease", "swift_nonatomic_unownedRetain",
    "swift_nonatomic_unownedRetainStrong", "swift_nonatomic_unownedRetainStrongAndRelease", "swift_once",
    "swift_release", "swift_releaseBox", "swift_releaseBoxTyped", "swift_release_n", "swift_retain",
    "swift_retainCount", "swift_retain_n", "swift_setDeallocating", "swift_slowAlloc", "swift_slowDealloc",
    "swift_unexpectedError", "swift_unownedRelease", "swift_unownedRetain", "swift_unownedRetainStrong",
    "swift_unownedRetainStrongAndRelease", "swift_weakAssign", "swift_weakCopyAssign", "swift_weakCopyInit",
    "swift_weakDestroy", "swift_weakInit", "swift_weakLoadStrong", "swift_weakTakeAssign",
    "swift_weakTakeInit", "swift_weakTakeStrong", "swift_willThrow",
]
