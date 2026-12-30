// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 1)
//===--- SIMDFloatConcreteOperations.swift --------------------*- swift -*-===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2021-2025 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for the list of Swift project authors
//
//===----------------------------------------------------------------------===//

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 19)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 28)
#if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
@available(SwiftStdlib 5.3, *)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 31)
extension SIMD2 where Scalar == Float16 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec2xFPIEEE16) {
    _storage = Float16.SIMD2Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD2<Float16>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Float16) {
    let asVector = Builtin.insertelement_Vec2xFPIEEE16_FPIEEE16_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec2xFPIEEE16_Vec2xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 55)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 61)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .==(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec2xInt1_Vec2xInt16(
      Builtin.fcmp_oeq_Vec2xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] == b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .== Self(repeating: b)
  }

  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if a is equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .== b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .!=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec2xInt1_Vec2xInt16(
      Builtin.fcmp_une_Vec2xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] != b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .!= Self(repeating: b)
  }

  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if a is not equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .!= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec2xInt1_Vec2xInt16(
      Builtin.fcmp_olt_Vec2xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] < b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .< Self(repeating: b)
  }

  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if a is less than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .< b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec2xInt1_Vec2xInt16(
      Builtin.fcmp_ole_Vec2xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] <= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .<= Self(repeating: b)
  }

  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if a is less than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .<= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec2xInt1_Vec2xInt16(
      Builtin.fcmp_oge_Vec2xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] >= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .>= Self(repeating: b)
  }

  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if a is greater than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .>= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec2xInt1_Vec2xInt16(
      Builtin.fcmp_ogt_Vec2xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] > b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .> Self(repeating: b)
  }

  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if a is greater than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .> b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 148)
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 150)
#endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 152)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 28)
#if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
@available(SwiftStdlib 5.3, *)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 31)
extension SIMD4 where Scalar == Float16 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec4xFPIEEE16) {
    _storage = Float16.SIMD4Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD4<Float16>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Float16) {
    let asVector = Builtin.insertelement_Vec4xFPIEEE16_FPIEEE16_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec4xFPIEEE16_Vec4xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 55)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 61)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 64)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD4<Float16>()
  /// for i in 0..<2 {
  ///   result[i] = lowHalf[i]
  ///   result[2+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD2<Float16>,
    highHalf: SIMD2<Float16>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .==(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt16(
      Builtin.fcmp_oeq_Vec4xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] == b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .== Self(repeating: b)
  }

  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if a is equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .== b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .!=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt16(
      Builtin.fcmp_une_Vec4xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] != b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .!= Self(repeating: b)
  }

  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if a is not equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .!= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt16(
      Builtin.fcmp_olt_Vec4xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] < b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .< Self(repeating: b)
  }

  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if a is less than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .< b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt16(
      Builtin.fcmp_ole_Vec4xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] <= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .<= Self(repeating: b)
  }

  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if a is less than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .<= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt16(
      Builtin.fcmp_oge_Vec4xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] >= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .>= Self(repeating: b)
  }

  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if a is greater than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .>= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt16(
      Builtin.fcmp_ogt_Vec4xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] > b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .> Self(repeating: b)
  }

  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if a is greater than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .> b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 148)
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 150)
#endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 152)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 28)
#if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
@available(SwiftStdlib 5.3, *)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 31)
extension SIMD8 where Scalar == Float16 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec8xFPIEEE16) {
    _storage = Float16.SIMD8Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD8<Float16>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Float16) {
    let asVector = Builtin.insertelement_Vec8xFPIEEE16_FPIEEE16_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec8xFPIEEE16_Vec8xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 55)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 61)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 64)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD8<Float16>()
  /// for i in 0..<4 {
  ///   result[i] = lowHalf[i]
  ///   result[4+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD4<Float16>,
    highHalf: SIMD4<Float16>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .==(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec8xInt1_Vec8xInt16(
      Builtin.fcmp_oeq_Vec8xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] == b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .== Self(repeating: b)
  }

  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if a is equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .== b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .!=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec8xInt1_Vec8xInt16(
      Builtin.fcmp_une_Vec8xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] != b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .!= Self(repeating: b)
  }

  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if a is not equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .!= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec8xInt1_Vec8xInt16(
      Builtin.fcmp_olt_Vec8xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] < b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .< Self(repeating: b)
  }

  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if a is less than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .< b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec8xInt1_Vec8xInt16(
      Builtin.fcmp_ole_Vec8xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] <= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .<= Self(repeating: b)
  }

  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if a is less than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .<= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec8xInt1_Vec8xInt16(
      Builtin.fcmp_oge_Vec8xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] >= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .>= Self(repeating: b)
  }

  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if a is greater than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .>= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec8xInt1_Vec8xInt16(
      Builtin.fcmp_ogt_Vec8xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] > b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .> Self(repeating: b)
  }

  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if a is greater than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .> b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 148)
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 150)
#endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 152)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 28)
#if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
@available(SwiftStdlib 5.3, *)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 31)
extension SIMD16 where Scalar == Float16 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec16xFPIEEE16) {
    _storage = Float16.SIMD16Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD16<Float16>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Float16) {
    let asVector = Builtin.insertelement_Vec16xFPIEEE16_FPIEEE16_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec16xFPIEEE16_Vec16xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 55)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 61)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 64)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD16<Float16>()
  /// for i in 0..<8 {
  ///   result[i] = lowHalf[i]
  ///   result[8+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD8<Float16>,
    highHalf: SIMD8<Float16>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .==(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec16xInt1_Vec16xInt16(
      Builtin.fcmp_oeq_Vec16xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] == b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .== Self(repeating: b)
  }

  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if a is equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .== b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .!=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec16xInt1_Vec16xInt16(
      Builtin.fcmp_une_Vec16xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] != b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .!= Self(repeating: b)
  }

  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if a is not equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .!= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec16xInt1_Vec16xInt16(
      Builtin.fcmp_olt_Vec16xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] < b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .< Self(repeating: b)
  }

  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if a is less than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .< b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec16xInt1_Vec16xInt16(
      Builtin.fcmp_ole_Vec16xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] <= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .<= Self(repeating: b)
  }

  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if a is less than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .<= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec16xInt1_Vec16xInt16(
      Builtin.fcmp_oge_Vec16xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] >= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .>= Self(repeating: b)
  }

  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if a is greater than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .>= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec16xInt1_Vec16xInt16(
      Builtin.fcmp_ogt_Vec16xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] > b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .> Self(repeating: b)
  }

  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if a is greater than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .> b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 148)
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 150)
#endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 152)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 28)
#if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
@available(SwiftStdlib 5.3, *)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 31)
extension SIMD32 where Scalar == Float16 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec32xFPIEEE16) {
    _storage = Float16.SIMD32Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD32<Float16>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Float16) {
    let asVector = Builtin.insertelement_Vec32xFPIEEE16_FPIEEE16_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec32xFPIEEE16_Vec32xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 55)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 61)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 64)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD32<Float16>()
  /// for i in 0..<16 {
  ///   result[i] = lowHalf[i]
  ///   result[16+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD16<Float16>,
    highHalf: SIMD16<Float16>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .==(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec32xInt1_Vec32xInt16(
      Builtin.fcmp_oeq_Vec32xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] == b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .== Self(repeating: b)
  }

  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if a is equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .== b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .!=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec32xInt1_Vec32xInt16(
      Builtin.fcmp_une_Vec32xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] != b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .!= Self(repeating: b)
  }

  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if a is not equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .!= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec32xInt1_Vec32xInt16(
      Builtin.fcmp_olt_Vec32xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] < b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .< Self(repeating: b)
  }

  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if a is less than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .< b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec32xInt1_Vec32xInt16(
      Builtin.fcmp_ole_Vec32xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] <= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .<= Self(repeating: b)
  }

  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if a is less than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .<= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec32xInt1_Vec32xInt16(
      Builtin.fcmp_oge_Vec32xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] >= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .>= Self(repeating: b)
  }

  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if a is greater than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .>= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec32xInt1_Vec32xInt16(
      Builtin.fcmp_ogt_Vec32xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] > b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .> Self(repeating: b)
  }

  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if a is greater than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .> b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 148)
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 150)
#endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 152)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 28)
#if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
@available(SwiftStdlib 5.3, *)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 31)
extension SIMD64 where Scalar == Float16 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec64xFPIEEE16) {
    _storage = Float16.SIMD64Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD64<Float16>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Float16) {
    let asVector = Builtin.insertelement_Vec64xFPIEEE16_FPIEEE16_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec64xFPIEEE16_Vec64xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 55)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 61)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 64)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD64<Float16>()
  /// for i in 0..<32 {
  ///   result[i] = lowHalf[i]
  ///   result[32+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD32<Float16>,
    highHalf: SIMD32<Float16>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .==(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec64xInt1_Vec64xInt16(
      Builtin.fcmp_oeq_Vec64xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] == b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .== Self(repeating: b)
  }

  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if a is equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .== b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .!=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec64xInt1_Vec64xInt16(
      Builtin.fcmp_une_Vec64xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] != b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .!= Self(repeating: b)
  }

  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if a is not equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .!= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec64xInt1_Vec64xInt16(
      Builtin.fcmp_olt_Vec64xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] < b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .< Self(repeating: b)
  }

  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if a is less than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .< b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec64xInt1_Vec64xInt16(
      Builtin.fcmp_ole_Vec64xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] <= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .<= Self(repeating: b)
  }

  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if a is less than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .<= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec64xInt1_Vec64xInt16(
      Builtin.fcmp_oge_Vec64xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] >= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .>= Self(repeating: b)
  }

  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if a is greater than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .>= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec64xInt1_Vec64xInt16(
      Builtin.fcmp_ogt_Vec64xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] > b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .> Self(repeating: b)
  }

  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if a is greater than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .> b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 148)
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 150)
#endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 152)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 28)
#if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
@available(SwiftStdlib 5.3, *)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 31)
extension SIMD3 where Scalar == Float16 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec4xFPIEEE16) {
    _storage = Float16.SIMD4Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD3<Float16>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Float16) {
    let asVector = Builtin.insertelement_Vec4xFPIEEE16_FPIEEE16_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec4xFPIEEE16_Vec4xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 57)
    self.init(Builtin.insertelement_Vec4xFPIEEE16_FPIEEE16_Int32(
      repeated, Builtin.zeroInitializer(), Int32(3)._value
    ))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 61)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .==(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt16(
      Builtin.fcmp_oeq_Vec4xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] == b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .== Self(repeating: b)
  }

  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if a is equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .== b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .!=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt16(
      Builtin.fcmp_une_Vec4xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] != b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .!= Self(repeating: b)
  }

  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if a is not equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .!= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt16(
      Builtin.fcmp_olt_Vec4xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] < b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .< Self(repeating: b)
  }

  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if a is less than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .< b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt16(
      Builtin.fcmp_ole_Vec4xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] <= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .<= Self(repeating: b)
  }

  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if a is less than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .<= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt16(
      Builtin.fcmp_oge_Vec4xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] >= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .>= Self(repeating: b)
  }

  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if a is greater than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .>= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt16(
      Builtin.fcmp_ogt_Vec4xFPIEEE16(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] > b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .> Self(repeating: b)
  }

  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if a is greater than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .> b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 148)
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 150)
#endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 152)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 31)
extension SIMD2 where Scalar == Float {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec2xFPIEEE32) {
    _storage = Float.SIMD2Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD2<Float>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Float) {
    let asVector = Builtin.insertelement_Vec2xFPIEEE32_FPIEEE32_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec2xFPIEEE32_Vec2xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 55)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 61)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .==(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec2xInt1_Vec2xInt32(
      Builtin.fcmp_oeq_Vec2xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] == b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .== Self(repeating: b)
  }

  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if a is equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .== b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .!=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec2xInt1_Vec2xInt32(
      Builtin.fcmp_une_Vec2xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] != b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .!= Self(repeating: b)
  }

  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if a is not equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .!= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec2xInt1_Vec2xInt32(
      Builtin.fcmp_olt_Vec2xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] < b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .< Self(repeating: b)
  }

  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if a is less than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .< b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec2xInt1_Vec2xInt32(
      Builtin.fcmp_ole_Vec2xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] <= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .<= Self(repeating: b)
  }

  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if a is less than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .<= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec2xInt1_Vec2xInt32(
      Builtin.fcmp_oge_Vec2xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] >= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .>= Self(repeating: b)
  }

  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if a is greater than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .>= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec2xInt1_Vec2xInt32(
      Builtin.fcmp_ogt_Vec2xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] > b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .> Self(repeating: b)
  }

  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if a is greater than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .> b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 148)
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 152)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 31)
extension SIMD4 where Scalar == Float {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec4xFPIEEE32) {
    _storage = Float.SIMD4Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD4<Float>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Float) {
    let asVector = Builtin.insertelement_Vec4xFPIEEE32_FPIEEE32_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec4xFPIEEE32_Vec4xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 55)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 61)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 64)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD4<Float>()
  /// for i in 0..<2 {
  ///   result[i] = lowHalf[i]
  ///   result[2+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD2<Float>,
    highHalf: SIMD2<Float>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .==(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt32(
      Builtin.fcmp_oeq_Vec4xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] == b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .== Self(repeating: b)
  }

  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if a is equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .== b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .!=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt32(
      Builtin.fcmp_une_Vec4xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] != b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .!= Self(repeating: b)
  }

  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if a is not equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .!= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt32(
      Builtin.fcmp_olt_Vec4xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] < b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .< Self(repeating: b)
  }

  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if a is less than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .< b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt32(
      Builtin.fcmp_ole_Vec4xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] <= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .<= Self(repeating: b)
  }

  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if a is less than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .<= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt32(
      Builtin.fcmp_oge_Vec4xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] >= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .>= Self(repeating: b)
  }

  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if a is greater than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .>= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt32(
      Builtin.fcmp_ogt_Vec4xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] > b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .> Self(repeating: b)
  }

  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if a is greater than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .> b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 148)
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 152)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 31)
extension SIMD8 where Scalar == Float {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec8xFPIEEE32) {
    _storage = Float.SIMD8Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD8<Float>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Float) {
    let asVector = Builtin.insertelement_Vec8xFPIEEE32_FPIEEE32_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec8xFPIEEE32_Vec8xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 55)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 61)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 64)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD8<Float>()
  /// for i in 0..<4 {
  ///   result[i] = lowHalf[i]
  ///   result[4+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD4<Float>,
    highHalf: SIMD4<Float>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .==(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec8xInt1_Vec8xInt32(
      Builtin.fcmp_oeq_Vec8xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] == b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .== Self(repeating: b)
  }

  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if a is equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .== b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .!=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec8xInt1_Vec8xInt32(
      Builtin.fcmp_une_Vec8xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] != b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .!= Self(repeating: b)
  }

  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if a is not equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .!= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec8xInt1_Vec8xInt32(
      Builtin.fcmp_olt_Vec8xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] < b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .< Self(repeating: b)
  }

  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if a is less than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .< b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec8xInt1_Vec8xInt32(
      Builtin.fcmp_ole_Vec8xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] <= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .<= Self(repeating: b)
  }

  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if a is less than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .<= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec8xInt1_Vec8xInt32(
      Builtin.fcmp_oge_Vec8xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] >= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .>= Self(repeating: b)
  }

  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if a is greater than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .>= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec8xInt1_Vec8xInt32(
      Builtin.fcmp_ogt_Vec8xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] > b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .> Self(repeating: b)
  }

  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if a is greater than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .> b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 148)
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 152)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 31)
extension SIMD16 where Scalar == Float {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec16xFPIEEE32) {
    _storage = Float.SIMD16Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD16<Float>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Float) {
    let asVector = Builtin.insertelement_Vec16xFPIEEE32_FPIEEE32_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec16xFPIEEE32_Vec16xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 55)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 61)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 64)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD16<Float>()
  /// for i in 0..<8 {
  ///   result[i] = lowHalf[i]
  ///   result[8+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD8<Float>,
    highHalf: SIMD8<Float>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .==(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec16xInt1_Vec16xInt32(
      Builtin.fcmp_oeq_Vec16xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] == b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .== Self(repeating: b)
  }

  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if a is equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .== b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .!=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec16xInt1_Vec16xInt32(
      Builtin.fcmp_une_Vec16xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] != b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .!= Self(repeating: b)
  }

  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if a is not equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .!= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec16xInt1_Vec16xInt32(
      Builtin.fcmp_olt_Vec16xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] < b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .< Self(repeating: b)
  }

  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if a is less than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .< b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec16xInt1_Vec16xInt32(
      Builtin.fcmp_ole_Vec16xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] <= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .<= Self(repeating: b)
  }

  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if a is less than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .<= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec16xInt1_Vec16xInt32(
      Builtin.fcmp_oge_Vec16xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] >= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .>= Self(repeating: b)
  }

  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if a is greater than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .>= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec16xInt1_Vec16xInt32(
      Builtin.fcmp_ogt_Vec16xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] > b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .> Self(repeating: b)
  }

  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if a is greater than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .> b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 148)
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 152)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 31)
extension SIMD32 where Scalar == Float {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec32xFPIEEE32) {
    _storage = Float.SIMD32Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD32<Float>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Float) {
    let asVector = Builtin.insertelement_Vec32xFPIEEE32_FPIEEE32_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec32xFPIEEE32_Vec32xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 55)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 61)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 64)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD32<Float>()
  /// for i in 0..<16 {
  ///   result[i] = lowHalf[i]
  ///   result[16+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD16<Float>,
    highHalf: SIMD16<Float>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .==(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec32xInt1_Vec32xInt32(
      Builtin.fcmp_oeq_Vec32xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] == b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .== Self(repeating: b)
  }

  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if a is equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .== b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .!=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec32xInt1_Vec32xInt32(
      Builtin.fcmp_une_Vec32xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] != b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .!= Self(repeating: b)
  }

  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if a is not equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .!= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec32xInt1_Vec32xInt32(
      Builtin.fcmp_olt_Vec32xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] < b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .< Self(repeating: b)
  }

  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if a is less than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .< b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec32xInt1_Vec32xInt32(
      Builtin.fcmp_ole_Vec32xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] <= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .<= Self(repeating: b)
  }

  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if a is less than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .<= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec32xInt1_Vec32xInt32(
      Builtin.fcmp_oge_Vec32xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] >= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .>= Self(repeating: b)
  }

  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if a is greater than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .>= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec32xInt1_Vec32xInt32(
      Builtin.fcmp_ogt_Vec32xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] > b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .> Self(repeating: b)
  }

  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if a is greater than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .> b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 148)
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 152)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 31)
extension SIMD64 where Scalar == Float {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec64xFPIEEE32) {
    _storage = Float.SIMD64Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD64<Float>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Float) {
    let asVector = Builtin.insertelement_Vec64xFPIEEE32_FPIEEE32_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec64xFPIEEE32_Vec64xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 55)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 61)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 64)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD64<Float>()
  /// for i in 0..<32 {
  ///   result[i] = lowHalf[i]
  ///   result[32+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD32<Float>,
    highHalf: SIMD32<Float>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .==(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec64xInt1_Vec64xInt32(
      Builtin.fcmp_oeq_Vec64xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] == b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .== Self(repeating: b)
  }

  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if a is equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .== b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .!=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec64xInt1_Vec64xInt32(
      Builtin.fcmp_une_Vec64xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] != b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .!= Self(repeating: b)
  }

  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if a is not equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .!= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec64xInt1_Vec64xInt32(
      Builtin.fcmp_olt_Vec64xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] < b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .< Self(repeating: b)
  }

  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if a is less than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .< b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec64xInt1_Vec64xInt32(
      Builtin.fcmp_ole_Vec64xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] <= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .<= Self(repeating: b)
  }

  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if a is less than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .<= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec64xInt1_Vec64xInt32(
      Builtin.fcmp_oge_Vec64xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] >= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .>= Self(repeating: b)
  }

  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if a is greater than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .>= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec64xInt1_Vec64xInt32(
      Builtin.fcmp_ogt_Vec64xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] > b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .> Self(repeating: b)
  }

  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if a is greater than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .> b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 148)
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 152)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 31)
extension SIMD3 where Scalar == Float {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec4xFPIEEE32) {
    _storage = Float.SIMD4Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD3<Float>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Float) {
    let asVector = Builtin.insertelement_Vec4xFPIEEE32_FPIEEE32_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec4xFPIEEE32_Vec4xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 57)
    self.init(Builtin.insertelement_Vec4xFPIEEE32_FPIEEE32_Int32(
      repeated, Builtin.zeroInitializer(), Int32(3)._value
    ))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 61)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .==(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt32(
      Builtin.fcmp_oeq_Vec4xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] == b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .== Self(repeating: b)
  }

  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if a is equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .== b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .!=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt32(
      Builtin.fcmp_une_Vec4xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] != b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .!= Self(repeating: b)
  }

  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if a is not equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .!= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt32(
      Builtin.fcmp_olt_Vec4xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] < b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .< Self(repeating: b)
  }

  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if a is less than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .< b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt32(
      Builtin.fcmp_ole_Vec4xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] <= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .<= Self(repeating: b)
  }

  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if a is less than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .<= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt32(
      Builtin.fcmp_oge_Vec4xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] >= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .>= Self(repeating: b)
  }

  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if a is greater than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .>= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt32(
      Builtin.fcmp_ogt_Vec4xFPIEEE32(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] > b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .> Self(repeating: b)
  }

  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if a is greater than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .> b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 148)
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 152)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 31)
extension SIMD2 where Scalar == Double {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec2xFPIEEE64) {
    _storage = Double.SIMD2Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD2<Double>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Double) {
    let asVector = Builtin.insertelement_Vec2xFPIEEE64_FPIEEE64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec2xFPIEEE64_Vec2xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 55)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 61)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .==(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec2xInt1_Vec2xInt64(
      Builtin.fcmp_oeq_Vec2xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] == b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .== Self(repeating: b)
  }

  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if a is equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .== b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .!=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec2xInt1_Vec2xInt64(
      Builtin.fcmp_une_Vec2xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] != b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .!= Self(repeating: b)
  }

  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if a is not equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .!= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec2xInt1_Vec2xInt64(
      Builtin.fcmp_olt_Vec2xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] < b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .< Self(repeating: b)
  }

  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if a is less than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .< b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec2xInt1_Vec2xInt64(
      Builtin.fcmp_ole_Vec2xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] <= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .<= Self(repeating: b)
  }

  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if a is less than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .<= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec2xInt1_Vec2xInt64(
      Builtin.fcmp_oge_Vec2xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] >= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .>= Self(repeating: b)
  }

  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if a is greater than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .>= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec2xInt1_Vec2xInt64(
      Builtin.fcmp_ogt_Vec2xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a[i] > b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .> Self(repeating: b)
  }

  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if a is greater than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<2 {
  ///   result[i] = (a > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .> b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 148)
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 152)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 31)
extension SIMD4 where Scalar == Double {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec4xFPIEEE64) {
    _storage = Double.SIMD4Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD4<Double>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Double) {
    let asVector = Builtin.insertelement_Vec4xFPIEEE64_FPIEEE64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec4xFPIEEE64_Vec4xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 55)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 61)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 64)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD4<Double>()
  /// for i in 0..<2 {
  ///   result[i] = lowHalf[i]
  ///   result[2+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD2<Double>,
    highHalf: SIMD2<Double>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .==(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt64(
      Builtin.fcmp_oeq_Vec4xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] == b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .== Self(repeating: b)
  }

  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if a is equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .== b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .!=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt64(
      Builtin.fcmp_une_Vec4xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] != b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .!= Self(repeating: b)
  }

  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if a is not equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .!= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt64(
      Builtin.fcmp_olt_Vec4xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] < b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .< Self(repeating: b)
  }

  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if a is less than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .< b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt64(
      Builtin.fcmp_ole_Vec4xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] <= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .<= Self(repeating: b)
  }

  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if a is less than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .<= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt64(
      Builtin.fcmp_oge_Vec4xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] >= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .>= Self(repeating: b)
  }

  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if a is greater than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .>= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt64(
      Builtin.fcmp_ogt_Vec4xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a[i] > b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .> Self(repeating: b)
  }

  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if a is greater than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<4 {
  ///   result[i] = (a > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .> b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 148)
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 152)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 31)
extension SIMD8 where Scalar == Double {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec8xFPIEEE64) {
    _storage = Double.SIMD8Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD8<Double>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Double) {
    let asVector = Builtin.insertelement_Vec8xFPIEEE64_FPIEEE64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec8xFPIEEE64_Vec8xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 55)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 61)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 64)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD8<Double>()
  /// for i in 0..<4 {
  ///   result[i] = lowHalf[i]
  ///   result[4+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD4<Double>,
    highHalf: SIMD4<Double>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .==(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec8xInt1_Vec8xInt64(
      Builtin.fcmp_oeq_Vec8xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] == b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .== Self(repeating: b)
  }

  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if a is equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .== b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .!=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec8xInt1_Vec8xInt64(
      Builtin.fcmp_une_Vec8xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] != b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .!= Self(repeating: b)
  }

  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if a is not equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .!= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec8xInt1_Vec8xInt64(
      Builtin.fcmp_olt_Vec8xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] < b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .< Self(repeating: b)
  }

  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if a is less than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .< b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec8xInt1_Vec8xInt64(
      Builtin.fcmp_ole_Vec8xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] <= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .<= Self(repeating: b)
  }

  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if a is less than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .<= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec8xInt1_Vec8xInt64(
      Builtin.fcmp_oge_Vec8xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] >= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .>= Self(repeating: b)
  }

  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if a is greater than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .>= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec8xInt1_Vec8xInt64(
      Builtin.fcmp_ogt_Vec8xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a[i] > b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .> Self(repeating: b)
  }

  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if a is greater than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<8 {
  ///   result[i] = (a > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .> b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 148)
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 152)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 31)
extension SIMD16 where Scalar == Double {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec16xFPIEEE64) {
    _storage = Double.SIMD16Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD16<Double>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Double) {
    let asVector = Builtin.insertelement_Vec16xFPIEEE64_FPIEEE64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec16xFPIEEE64_Vec16xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 55)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 61)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 64)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD16<Double>()
  /// for i in 0..<8 {
  ///   result[i] = lowHalf[i]
  ///   result[8+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD8<Double>,
    highHalf: SIMD8<Double>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .==(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec16xInt1_Vec16xInt64(
      Builtin.fcmp_oeq_Vec16xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] == b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .== Self(repeating: b)
  }

  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if a is equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .== b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .!=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec16xInt1_Vec16xInt64(
      Builtin.fcmp_une_Vec16xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] != b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .!= Self(repeating: b)
  }

  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if a is not equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .!= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec16xInt1_Vec16xInt64(
      Builtin.fcmp_olt_Vec16xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] < b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .< Self(repeating: b)
  }

  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if a is less than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .< b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec16xInt1_Vec16xInt64(
      Builtin.fcmp_ole_Vec16xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] <= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .<= Self(repeating: b)
  }

  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if a is less than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .<= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec16xInt1_Vec16xInt64(
      Builtin.fcmp_oge_Vec16xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] >= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .>= Self(repeating: b)
  }

  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if a is greater than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .>= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec16xInt1_Vec16xInt64(
      Builtin.fcmp_ogt_Vec16xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a[i] > b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .> Self(repeating: b)
  }

  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if a is greater than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<16 {
  ///   result[i] = (a > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .> b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 148)
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 152)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 31)
extension SIMD32 where Scalar == Double {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec32xFPIEEE64) {
    _storage = Double.SIMD32Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD32<Double>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Double) {
    let asVector = Builtin.insertelement_Vec32xFPIEEE64_FPIEEE64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec32xFPIEEE64_Vec32xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 55)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 61)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 64)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD32<Double>()
  /// for i in 0..<16 {
  ///   result[i] = lowHalf[i]
  ///   result[16+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD16<Double>,
    highHalf: SIMD16<Double>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .==(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec32xInt1_Vec32xInt64(
      Builtin.fcmp_oeq_Vec32xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] == b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .== Self(repeating: b)
  }

  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if a is equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .== b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .!=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec32xInt1_Vec32xInt64(
      Builtin.fcmp_une_Vec32xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] != b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .!= Self(repeating: b)
  }

  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if a is not equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .!= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec32xInt1_Vec32xInt64(
      Builtin.fcmp_olt_Vec32xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] < b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .< Self(repeating: b)
  }

  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if a is less than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .< b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec32xInt1_Vec32xInt64(
      Builtin.fcmp_ole_Vec32xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] <= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .<= Self(repeating: b)
  }

  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if a is less than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .<= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec32xInt1_Vec32xInt64(
      Builtin.fcmp_oge_Vec32xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] >= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .>= Self(repeating: b)
  }

  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if a is greater than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .>= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec32xInt1_Vec32xInt64(
      Builtin.fcmp_ogt_Vec32xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a[i] > b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .> Self(repeating: b)
  }

  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if a is greater than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<32 {
  ///   result[i] = (a > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .> b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 148)
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 152)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 31)
extension SIMD64 where Scalar == Double {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec64xFPIEEE64) {
    _storage = Double.SIMD64Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD64<Double>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Double) {
    let asVector = Builtin.insertelement_Vec64xFPIEEE64_FPIEEE64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec64xFPIEEE64_Vec64xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 55)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 61)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 64)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD64<Double>()
  /// for i in 0..<32 {
  ///   result[i] = lowHalf[i]
  ///   result[32+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD32<Double>,
    highHalf: SIMD32<Double>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .==(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec64xInt1_Vec64xInt64(
      Builtin.fcmp_oeq_Vec64xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] == b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .== Self(repeating: b)
  }

  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if a is equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .== b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .!=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec64xInt1_Vec64xInt64(
      Builtin.fcmp_une_Vec64xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] != b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .!= Self(repeating: b)
  }

  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if a is not equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .!= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec64xInt1_Vec64xInt64(
      Builtin.fcmp_olt_Vec64xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] < b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .< Self(repeating: b)
  }

  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if a is less than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .< b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec64xInt1_Vec64xInt64(
      Builtin.fcmp_ole_Vec64xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] <= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .<= Self(repeating: b)
  }

  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if a is less than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .<= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec64xInt1_Vec64xInt64(
      Builtin.fcmp_oge_Vec64xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] >= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .>= Self(repeating: b)
  }

  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if a is greater than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .>= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec64xInt1_Vec64xInt64(
      Builtin.fcmp_ogt_Vec64xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a[i] > b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .> Self(repeating: b)
  }

  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if a is greater than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<64 {
  ///   result[i] = (a > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .> b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 148)
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 152)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 31)
extension SIMD3 where Scalar == Double {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec4xFPIEEE64) {
    _storage = Double.SIMD4Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD3<Double>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Double) {
    let asVector = Builtin.insertelement_Vec4xFPIEEE64_FPIEEE64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec4xFPIEEE64_Vec4xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 57)
    self.init(Builtin.insertelement_Vec4xFPIEEE64_FPIEEE64_Int32(
      repeated, Builtin.zeroInitializer(), Int32(3)._value
    ))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 61)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .==(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt64(
      Builtin.fcmp_oeq_Vec4xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if that lane of a is equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] == b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .== Self(repeating: b)
  }

  /// Pointwise compare equal to.
  ///
  /// Each lane of the result is true if a is equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a == b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .==(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .== b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .!=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt64(
      Builtin.fcmp_une_Vec4xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if that lane of a is not equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] != b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .!= Self(repeating: b)
  }

  /// Pointwise compare not equal to.
  ///
  /// Each lane of the result is true if a is not equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a != b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .!=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .!= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt64(
      Builtin.fcmp_olt_Vec4xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if that lane of a is less than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] < b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .< Self(repeating: b)
  }

  /// Pointwise compare less than.
  ///
  /// Each lane of the result is true if a is less than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a < b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .< b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .<=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt64(
      Builtin.fcmp_ole_Vec4xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is less than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] <= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .<= Self(repeating: b)
  }

  /// Pointwise compare less than or equal to.
  ///
  /// Each lane of the result is true if a is less than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a <= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .<=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .<= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>=(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt64(
      Builtin.fcmp_oge_Vec4xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if that lane of a is greater than or equal to b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] >= b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .>= Self(repeating: b)
  }

  /// Pointwise compare greater than or equal to.
  ///
  /// Each lane of the result is true if a is greater than or equal to the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a >= b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>=(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .>= b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 94)
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than the
  /// corresponding lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent
  public static func .>(a: Self, b: Self) -> SIMDMask<MaskStorage> {
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt64(
      Builtin.fcmp_ogt_Vec4xFPIEEE64(a._storage._value, b._storage._value)
    ))
  }
  
  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if that lane of a is greater than b,
  /// and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a[i] > b)
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Self, b: Scalar) -> SIMDMask<MaskStorage> {
    a .> Self(repeating: b)
  }

  /// Pointwise compare greater than.
  ///
  /// Each lane of the result is true if a is greater than the corresponding
  /// lane of b, and false otherwise.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMDMask<MaskStorage>()
  /// for i in 0..<3 {
  ///   result[i] = (a > b[i])
  /// }
  /// ```
  @export(implementation) @_transparent @_disfavoredOverload
  public static func .>(a: Scalar, b: Self) -> SIMDMask<MaskStorage> {
    Self(repeating: a) .> b
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 148)
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDFloatConcreteOperations.swift.gyb", line: 152)

