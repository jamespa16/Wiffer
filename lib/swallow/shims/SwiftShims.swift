// The C declarations that the vendored standard library sees when it says
// `import SwiftShims`, written as the Swift that swiftc imports them as. Swallow
// reads no C headers: it's given this file as module SwiftShims. Not part of the
// library itself.
//
// The types are swiftc's for each name the type-checked library refers to, the
// values are clang's for x86_64 (the toolchain's usr/lib/swift/shims).

import Swift

@frozen public struct _SwiftArrayBodyStorage {
    public var count: Int
    public var _capacityAndFlags: UInt
    public init() { count = 0; _capacityAndFlags = 0 }
    public init(count: Int, _capacityAndFlags: UInt) {
        self.count = count
        self._capacityAndFlags = _capacityAndFlags
    }
}

@frozen public struct _SwiftHashingParameters {
    public var seed0: UInt64
    public var seed1: UInt64
    public var deterministic: Bool
    public init() { seed0 = 0; seed1 = 0; deterministic = false }
    public init(seed0: UInt64, seed1: UInt64, deterministic: Bool) {
        self.seed0 = seed0
        self.seed1 = seed1
        self.deterministic = deterministic
    }
}

@frozen public struct _SwiftStdlibVersion {
    public var _value: UInt32
    public init() { _value = 0 }
    public init(_value: UInt32) { self._value = _value }
}

@frozen public struct HeapObject {
    public var metadata: UnsafeRawPointer
    public var embeddedRefcount: UInt
}

public var _SwiftKeyPathBufferHeader_HasReferencePrefixFlag: UInt32 { 0x40000000 }
public var _SwiftKeyPathBufferHeader_IsSingleComponentFlag: UInt32 { 0x20000000 }
public var _SwiftKeyPathBufferHeader_ReservedMask: UInt32 { 0x1f000000 }
public var _SwiftKeyPathBufferHeader_SizeMask: UInt32 { 0xffffff }
public var _SwiftKeyPathBufferHeader_TrivialFlag: UInt32 { 0x80000000 }
public var _SwiftKeyPathComponentHeader_ClassTag: UInt32 { 0x3 }
public var _SwiftKeyPathComponentHeader_ComputedHasArgumentsFlag: UInt32 { 0x80000 }
public var _SwiftKeyPathComponentHeader_ComputedIDByStoredPropertyFlag: UInt32 { 0x200000 }
public var _SwiftKeyPathComponentHeader_ComputedIDByVTableOffsetFlag: UInt32 { 0x100000 }
public var _SwiftKeyPathComponentHeader_ComputedIDResolutionMask: UInt32 { 0xf }
public var _SwiftKeyPathComponentHeader_ComputedIDResolved: UInt32 { 0x0 }
public var _SwiftKeyPathComponentHeader_ComputedIDResolvedAbsolute: UInt32 { 0x3 }
public var _SwiftKeyPathComponentHeader_ComputedIDUnresolvedFunctionCall: UInt32 { 0x1 }
public var _SwiftKeyPathComponentHeader_ComputedIDUnresolvedIndirectPointer: UInt32 { 0x2 }
public var _SwiftKeyPathComponentHeader_ComputedInstantiatedFromExternalWithArgumentsFlag: UInt32 { 0x10 }
public var _SwiftKeyPathComponentHeader_ComputedMutatingFlag: UInt32 { 0x800000 }
public var _SwiftKeyPathComponentHeader_ComputedSettableFlag: UInt32 { 0x400000 }
public var _SwiftKeyPathComponentHeader_ComputedTag: UInt32 { 0x2 }
public var _SwiftKeyPathComponentHeader_DiscriminatorMask: UInt32 { 0x7f000000 }
public var _SwiftKeyPathComponentHeader_DiscriminatorShift: UInt32 { 0x18 }
public var _SwiftKeyPathComponentHeader_EndOfReferencePrefixFlag: UInt32 { 0x80000000 }
public var _SwiftKeyPathComponentHeader_ExternalTag: UInt32 { 0x0 }
public var _SwiftKeyPathComponentHeader_MaximumOffsetPayload: UInt32 { 0x7ffffc }
public var _SwiftKeyPathComponentHeader_OptionalChainPayload: UInt32 { 0x0 }
public var _SwiftKeyPathComponentHeader_OptionalForcePayload: UInt32 { 0x2 }
public var _SwiftKeyPathComponentHeader_OptionalTag: UInt32 { 0x4 }
public var _SwiftKeyPathComponentHeader_OptionalWrapPayload: UInt32 { 0x1 }
public var _SwiftKeyPathComponentHeader_OutOfLineOffsetPayload: UInt32 { 0x7fffff }
public var _SwiftKeyPathComponentHeader_PayloadMask: UInt32 { 0xffffff }
public var _SwiftKeyPathComponentHeader_StoredMutableFlag: UInt32 { 0x800000 }
public var _SwiftKeyPathComponentHeader_StoredOffsetPayloadMask: UInt32 { 0x7fffff }
public var _SwiftKeyPathComponentHeader_StructTag: UInt32 { 0x1 }
public var _SwiftKeyPathComponentHeader_TrivialPropertyDescriptorMarker: UInt32 { 0x0 }
public var _SwiftKeyPathComponentHeader_UnresolvedFieldOffsetPayload: UInt32 { 0x7ffffe }
public var _SwiftKeyPathComponentHeader_UnresolvedIndirectOffsetPayload: UInt32 { 0x7ffffd }
public var _SwiftKeyPath_ptrauth_ArgumentCopy: UInt16 { 0x6f66 }
public var _SwiftKeyPath_ptrauth_ArgumentDestroy: UInt16 { 0x7072 }
public var _SwiftKeyPath_ptrauth_ArgumentEquals: UInt16 { 0x756e }
public var _SwiftKeyPath_ptrauth_ArgumentHash: UInt16 { 0x6374 }
public var _SwiftKeyPath_ptrauth_ArgumentInit: UInt16 { 0x6275 }
public var _SwiftKeyPath_ptrauth_ArgumentLayout: UInt16 { 0x6373 }
public var _SwiftKeyPath_ptrauth_Getter: UInt16 { 0x6f72 }
public var _SwiftKeyPath_ptrauth_MetadataAccessor: UInt16 { 0x7474 }
public var _SwiftKeyPath_ptrauth_MutatingSetter: UInt16 { 0x7469 }
public var _SwiftKeyPath_ptrauth_NonmutatingSetter: UInt16 { 0x6f70 }
public var _swift_BridgeObject_TaggedPointerBits: UInt64 { 0x8000000000000000 }
public var _swift_MinAllocationAlignment: Int { 0x10 }
public var _swift_abi_LeastValidPointerValue: Int32 { 0x1000 }
public var _swift_abi_ObjCReservedBitsMask: UInt64 { 0x1 }
public var _swift_abi_ObjCReservedLowBits: Int32 { 0x1 }
public var _swift_abi_SwiftSpareBitsMask: UInt64 { 0xff00000000000007 }

@_extern(c) public func __swift_keyPathGenericWitnessTable_addr() -> UnsafeRawPointer
@_extern(c) public func _stdlib_remainder(_: Double, _: Double) -> Double
@_extern(c) public func _stdlib_remainderf(_: Float, _: Float) -> Float
@_extern(c) public func _swift_embedded_error_store_destroy(_: UnsafeMutablePointer<UnsafeMutableRawPointer?>)
@_extern(c) public func _swift_embedded_get_heap_object_metadata_pointer(_: UnsafeMutableRawPointer) -> UnsafeRawPointer
@_extern(c) public func _swift_embedded_initialize_box(_: UnsafeMutableRawPointer, _: UnsafeMutableRawPointer, _: UnsafeMutableRawPointer)
@_extern(c) public func _swift_embedded_invoke_box_destroy(_: UnsafeMutableRawPointer)
@_extern(c) public func _swift_embedded_invoke_heap_object_destroy(_: UnsafeMutableRawPointer)
@_extern(c) public func _swift_embedded_invoke_heap_object_optional_ivardestroyer(_: UnsafeMutableRawPointer, _: UnsafeRawPointer)
@_extern(c) public func _swift_embedded_kp_invokeGetter(_: UnsafeMutableRawPointer, _: UnsafeMutableRawPointer, _: UnsafeRawPointer, _: UnsafeRawPointer?, _: Int)
@_extern(c) public func _swift_embedded_kp_invokeSetter(_: UnsafeMutableRawPointer, _: UnsafeRawPointer, _: UnsafeMutableRawPointer, _: UnsafeRawPointer?, _: Int)
@_extern(c) public func _swift_embedded_metadata_destroy(_: UnsafeRawPointer, _: UnsafeMutableRawPointer)
@_extern(c) public func _swift_embedded_metadata_get_align_mask(_: UnsafeRawPointer) -> Int
@_extern(c) public func _swift_embedded_metadata_get_enum_tag_single_payload(_: UnsafeRawPointer, _: UnsafeRawPointer, _: UInt32) -> UInt32
@_extern(c) public func _swift_embedded_metadata_get_size(_: UnsafeRawPointer) -> Int
@_extern(c) public func _swift_embedded_metadata_get_vwt_flags(_: UnsafeRawPointer) -> UInt32
@_extern(c) public func _swift_embedded_metadata_initialize_with_copy(_: UnsafeRawPointer, _: UnsafeMutableRawPointer, _: UnsafeRawPointer)
@_extern(c) public func _swift_embedded_metadata_initialize_with_take(_: UnsafeRawPointer, _: UnsafeMutableRawPointer, _: UnsafeMutableRawPointer)
@_extern(c) public func _swift_embedded_metadata_store_enum_tag_single_payload(_: UnsafeRawPointer, _: UnsafeMutableRawPointer, _: UInt32, _: UInt32)
@_extern(c) public func _swift_embedded_set_heap_object_metadata_pointer(_: UnsafeMutableRawPointer, _: UnsafeRawPointer)
@_extern(c) public func _swift_stdlib_free(_: UnsafeMutableRawPointer?)
@_extern(c) public func _swift_stdlib_get_return_address() -> UnsafeRawPointer?
@_extern(c) public func _swift_stdlib_malloc_size(_: UnsafeRawPointer) -> Int
@_extern(c) public func _swift_stdlib_memcmp(_: UnsafeRawPointer, _: UnsafeRawPointer, _: Int) -> Int32
@_extern(c) public func _swift_stdlib_reportFatalError(_: UnsafePointer<UInt8>, _: Int32, _: UnsafePointer<UInt8>, _: Int32, _: UInt32)
@_extern(c) public func _swift_stdlib_strlen(_: UnsafePointer<Int8>) -> Int
@_extern(c) public func _swift_stdlib_strlen_unsigned(_: UnsafePointer<UInt8>) -> Int
@_extern(c) public func swift_stdlib_readLine_stdin(_: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>) -> Int
