// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 1)
//===--- SIMDIntegerConcreteOperations.swift ------------------*- swift -*-===//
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 19)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD2 where Scalar == UInt8 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec2xInt8) {
    _storage = UInt8.SIMD2Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD2<UInt8>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt8) {
    let asVector = Builtin.insertelement_Vec2xInt8_Int8_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec2xInt8_Vec2xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return UInt8(Builtin.int_vector_reduce_umin_Vec2xInt8(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return UInt8(Builtin.int_vector_reduce_umax_Vec2xInt8(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec2xInt1_Vec2xInt8(
      Builtin.cmp_eq_Vec2xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec2xInt1_Vec2xInt8(
      Builtin.cmp_ne_Vec2xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec2xInt1_Vec2xInt8(
      Builtin.cmp_ult_Vec2xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec2xInt1_Vec2xInt8(
      Builtin.cmp_ule_Vec2xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec2xInt1_Vec2xInt8(
      Builtin.cmp_uge_Vec2xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec2xInt1_Vec2xInt8(
      Builtin.cmp_ugt_Vec2xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec2xInt8(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec2xInt8(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec2xInt8(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD4 where Scalar == UInt8 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec4xInt8) {
    _storage = UInt8.SIMD4Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD4<UInt8>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt8) {
    let asVector = Builtin.insertelement_Vec4xInt8_Int8_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec4xInt8_Vec4xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return UInt8(Builtin.int_vector_reduce_umin_Vec4xInt8(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return UInt8(Builtin.int_vector_reduce_umax_Vec4xInt8(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD4<UInt8>()
  /// for i in 0..<2 {
  ///   result[i] = lowHalf[i]
  ///   result[2+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD2<UInt8>,
    highHalf: SIMD2<UInt8>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt8(
      Builtin.cmp_eq_Vec4xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt8(
      Builtin.cmp_ne_Vec4xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt8(
      Builtin.cmp_ult_Vec4xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt8(
      Builtin.cmp_ule_Vec4xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt8(
      Builtin.cmp_uge_Vec4xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt8(
      Builtin.cmp_ugt_Vec4xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec4xInt8(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec4xInt8(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec4xInt8(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD8 where Scalar == UInt8 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec8xInt8) {
    _storage = UInt8.SIMD8Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD8<UInt8>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt8) {
    let asVector = Builtin.insertelement_Vec8xInt8_Int8_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec8xInt8_Vec8xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return UInt8(Builtin.int_vector_reduce_umin_Vec8xInt8(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return UInt8(Builtin.int_vector_reduce_umax_Vec8xInt8(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD8<UInt8>()
  /// for i in 0..<4 {
  ///   result[i] = lowHalf[i]
  ///   result[4+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD4<UInt8>,
    highHalf: SIMD4<UInt8>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec8xInt1_Vec8xInt8(
      Builtin.cmp_eq_Vec8xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec8xInt1_Vec8xInt8(
      Builtin.cmp_ne_Vec8xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec8xInt1_Vec8xInt8(
      Builtin.cmp_ult_Vec8xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec8xInt1_Vec8xInt8(
      Builtin.cmp_ule_Vec8xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec8xInt1_Vec8xInt8(
      Builtin.cmp_uge_Vec8xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec8xInt1_Vec8xInt8(
      Builtin.cmp_ugt_Vec8xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec8xInt8(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec8xInt8(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec8xInt8(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD16 where Scalar == UInt8 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec16xInt8) {
    _storage = UInt8.SIMD16Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD16<UInt8>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt8) {
    let asVector = Builtin.insertelement_Vec16xInt8_Int8_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec16xInt8_Vec16xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return UInt8(Builtin.int_vector_reduce_umin_Vec16xInt8(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return UInt8(Builtin.int_vector_reduce_umax_Vec16xInt8(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD16<UInt8>()
  /// for i in 0..<8 {
  ///   result[i] = lowHalf[i]
  ///   result[8+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD8<UInt8>,
    highHalf: SIMD8<UInt8>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec16xInt1_Vec16xInt8(
      Builtin.cmp_eq_Vec16xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec16xInt1_Vec16xInt8(
      Builtin.cmp_ne_Vec16xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec16xInt1_Vec16xInt8(
      Builtin.cmp_ult_Vec16xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec16xInt1_Vec16xInt8(
      Builtin.cmp_ule_Vec16xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec16xInt1_Vec16xInt8(
      Builtin.cmp_uge_Vec16xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec16xInt1_Vec16xInt8(
      Builtin.cmp_ugt_Vec16xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec16xInt8(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec16xInt8(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec16xInt8(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD32 where Scalar == UInt8 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec32xInt8) {
    _storage = UInt8.SIMD32Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD32<UInt8>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt8) {
    let asVector = Builtin.insertelement_Vec32xInt8_Int8_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec32xInt8_Vec32xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return UInt8(Builtin.int_vector_reduce_umin_Vec32xInt8(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return UInt8(Builtin.int_vector_reduce_umax_Vec32xInt8(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD32<UInt8>()
  /// for i in 0..<16 {
  ///   result[i] = lowHalf[i]
  ///   result[16+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD16<UInt8>,
    highHalf: SIMD16<UInt8>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec32xInt1_Vec32xInt8(
      Builtin.cmp_eq_Vec32xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec32xInt1_Vec32xInt8(
      Builtin.cmp_ne_Vec32xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec32xInt1_Vec32xInt8(
      Builtin.cmp_ult_Vec32xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec32xInt1_Vec32xInt8(
      Builtin.cmp_ule_Vec32xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec32xInt1_Vec32xInt8(
      Builtin.cmp_uge_Vec32xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec32xInt1_Vec32xInt8(
      Builtin.cmp_ugt_Vec32xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec32xInt8(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec32xInt8(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec32xInt8(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD64 where Scalar == UInt8 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec64xInt8) {
    _storage = UInt8.SIMD64Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD64<UInt8>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt8) {
    let asVector = Builtin.insertelement_Vec64xInt8_Int8_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec64xInt8_Vec64xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return UInt8(Builtin.int_vector_reduce_umin_Vec64xInt8(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return UInt8(Builtin.int_vector_reduce_umax_Vec64xInt8(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD64<UInt8>()
  /// for i in 0..<32 {
  ///   result[i] = lowHalf[i]
  ///   result[32+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD32<UInt8>,
    highHalf: SIMD32<UInt8>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec64xInt1_Vec64xInt8(
      Builtin.cmp_eq_Vec64xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec64xInt1_Vec64xInt8(
      Builtin.cmp_ne_Vec64xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec64xInt1_Vec64xInt8(
      Builtin.cmp_ult_Vec64xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec64xInt1_Vec64xInt8(
      Builtin.cmp_ule_Vec64xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec64xInt1_Vec64xInt8(
      Builtin.cmp_uge_Vec64xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec64xInt1_Vec64xInt8(
      Builtin.cmp_ugt_Vec64xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec64xInt8(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec64xInt8(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec64xInt8(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD3 where Scalar == UInt8 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec4xInt8) {
    _storage = UInt8.SIMD4Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD3<UInt8>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt8) {
    let asVector = Builtin.insertelement_Vec4xInt8_Int8_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec4xInt8_Vec4xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 54)
    self.init(Builtin.insertelement_Vec4xInt8_Int8_Int32(
      repeated, Builtin.zeroInitializer(), Int32(3)._value
    ))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt8(
      Builtin.cmp_eq_Vec4xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt8(
      Builtin.cmp_ne_Vec4xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt8(
      Builtin.cmp_ult_Vec4xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt8(
      Builtin.cmp_ule_Vec4xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt8(
      Builtin.cmp_uge_Vec4xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt8(
      Builtin.cmp_ugt_Vec4xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec4xInt8(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec4xInt8(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec4xInt8(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD2 where Scalar == Int8 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec2xInt8) {
    _storage = Int8.SIMD2Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD2<Int8>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int8) {
    let asVector = Builtin.insertelement_Vec2xInt8_Int8_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec2xInt8_Vec2xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return Int8(Builtin.int_vector_reduce_smin_Vec2xInt8(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return Int8(Builtin.int_vector_reduce_smax_Vec2xInt8(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec2xInt1_Vec2xInt8(
      Builtin.cmp_eq_Vec2xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec2xInt1_Vec2xInt8(
      Builtin.cmp_ne_Vec2xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec2xInt1_Vec2xInt8(
      Builtin.cmp_slt_Vec2xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec2xInt1_Vec2xInt8(
      Builtin.cmp_sle_Vec2xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec2xInt1_Vec2xInt8(
      Builtin.cmp_sge_Vec2xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec2xInt1_Vec2xInt8(
      Builtin.cmp_sgt_Vec2xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec2xInt8(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec2xInt8(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec2xInt8(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD4 where Scalar == Int8 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec4xInt8) {
    _storage = Int8.SIMD4Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD4<Int8>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int8) {
    let asVector = Builtin.insertelement_Vec4xInt8_Int8_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec4xInt8_Vec4xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return Int8(Builtin.int_vector_reduce_smin_Vec4xInt8(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return Int8(Builtin.int_vector_reduce_smax_Vec4xInt8(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD4<Int8>()
  /// for i in 0..<2 {
  ///   result[i] = lowHalf[i]
  ///   result[2+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD2<Int8>,
    highHalf: SIMD2<Int8>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt8(
      Builtin.cmp_eq_Vec4xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt8(
      Builtin.cmp_ne_Vec4xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt8(
      Builtin.cmp_slt_Vec4xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt8(
      Builtin.cmp_sle_Vec4xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt8(
      Builtin.cmp_sge_Vec4xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt8(
      Builtin.cmp_sgt_Vec4xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec4xInt8(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec4xInt8(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec4xInt8(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD8 where Scalar == Int8 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec8xInt8) {
    _storage = Int8.SIMD8Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD8<Int8>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int8) {
    let asVector = Builtin.insertelement_Vec8xInt8_Int8_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec8xInt8_Vec8xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return Int8(Builtin.int_vector_reduce_smin_Vec8xInt8(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return Int8(Builtin.int_vector_reduce_smax_Vec8xInt8(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD8<Int8>()
  /// for i in 0..<4 {
  ///   result[i] = lowHalf[i]
  ///   result[4+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD4<Int8>,
    highHalf: SIMD4<Int8>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec8xInt1_Vec8xInt8(
      Builtin.cmp_eq_Vec8xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec8xInt1_Vec8xInt8(
      Builtin.cmp_ne_Vec8xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec8xInt1_Vec8xInt8(
      Builtin.cmp_slt_Vec8xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec8xInt1_Vec8xInt8(
      Builtin.cmp_sle_Vec8xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec8xInt1_Vec8xInt8(
      Builtin.cmp_sge_Vec8xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec8xInt1_Vec8xInt8(
      Builtin.cmp_sgt_Vec8xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec8xInt8(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec8xInt8(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec8xInt8(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD16 where Scalar == Int8 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec16xInt8) {
    _storage = Int8.SIMD16Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD16<Int8>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int8) {
    let asVector = Builtin.insertelement_Vec16xInt8_Int8_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec16xInt8_Vec16xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return Int8(Builtin.int_vector_reduce_smin_Vec16xInt8(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return Int8(Builtin.int_vector_reduce_smax_Vec16xInt8(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD16<Int8>()
  /// for i in 0..<8 {
  ///   result[i] = lowHalf[i]
  ///   result[8+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD8<Int8>,
    highHalf: SIMD8<Int8>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec16xInt1_Vec16xInt8(
      Builtin.cmp_eq_Vec16xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec16xInt1_Vec16xInt8(
      Builtin.cmp_ne_Vec16xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec16xInt1_Vec16xInt8(
      Builtin.cmp_slt_Vec16xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec16xInt1_Vec16xInt8(
      Builtin.cmp_sle_Vec16xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec16xInt1_Vec16xInt8(
      Builtin.cmp_sge_Vec16xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec16xInt1_Vec16xInt8(
      Builtin.cmp_sgt_Vec16xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec16xInt8(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec16xInt8(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec16xInt8(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD32 where Scalar == Int8 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec32xInt8) {
    _storage = Int8.SIMD32Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD32<Int8>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int8) {
    let asVector = Builtin.insertelement_Vec32xInt8_Int8_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec32xInt8_Vec32xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return Int8(Builtin.int_vector_reduce_smin_Vec32xInt8(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return Int8(Builtin.int_vector_reduce_smax_Vec32xInt8(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD32<Int8>()
  /// for i in 0..<16 {
  ///   result[i] = lowHalf[i]
  ///   result[16+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD16<Int8>,
    highHalf: SIMD16<Int8>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec32xInt1_Vec32xInt8(
      Builtin.cmp_eq_Vec32xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec32xInt1_Vec32xInt8(
      Builtin.cmp_ne_Vec32xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec32xInt1_Vec32xInt8(
      Builtin.cmp_slt_Vec32xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec32xInt1_Vec32xInt8(
      Builtin.cmp_sle_Vec32xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec32xInt1_Vec32xInt8(
      Builtin.cmp_sge_Vec32xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec32xInt1_Vec32xInt8(
      Builtin.cmp_sgt_Vec32xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec32xInt8(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec32xInt8(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec32xInt8(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD64 where Scalar == Int8 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec64xInt8) {
    _storage = Int8.SIMD64Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD64<Int8>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int8) {
    let asVector = Builtin.insertelement_Vec64xInt8_Int8_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec64xInt8_Vec64xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return Int8(Builtin.int_vector_reduce_smin_Vec64xInt8(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return Int8(Builtin.int_vector_reduce_smax_Vec64xInt8(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD64<Int8>()
  /// for i in 0..<32 {
  ///   result[i] = lowHalf[i]
  ///   result[32+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD32<Int8>,
    highHalf: SIMD32<Int8>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec64xInt1_Vec64xInt8(
      Builtin.cmp_eq_Vec64xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec64xInt1_Vec64xInt8(
      Builtin.cmp_ne_Vec64xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec64xInt1_Vec64xInt8(
      Builtin.cmp_slt_Vec64xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec64xInt1_Vec64xInt8(
      Builtin.cmp_sle_Vec64xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec64xInt1_Vec64xInt8(
      Builtin.cmp_sge_Vec64xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec64xInt1_Vec64xInt8(
      Builtin.cmp_sgt_Vec64xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec64xInt8(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec64xInt8(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec64xInt8(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD3 where Scalar == Int8 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec4xInt8) {
    _storage = Int8.SIMD4Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD3<Int8>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int8) {
    let asVector = Builtin.insertelement_Vec4xInt8_Int8_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec4xInt8_Vec4xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 54)
    self.init(Builtin.insertelement_Vec4xInt8_Int8_Int32(
      repeated, Builtin.zeroInitializer(), Int32(3)._value
    ))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt8(
      Builtin.cmp_eq_Vec4xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt8(
      Builtin.cmp_ne_Vec4xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt8(
      Builtin.cmp_slt_Vec4xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt8(
      Builtin.cmp_sle_Vec4xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt8(
      Builtin.cmp_sge_Vec4xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
    SIMDMask<MaskStorage>(Builtin.sext_Vec4xInt1_Vec4xInt8(
      Builtin.cmp_sgt_Vec4xInt8(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec4xInt8(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec4xInt8(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec4xInt8(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD2 where Scalar == UInt16 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec2xInt16) {
    _storage = UInt16.SIMD2Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD2<UInt16>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt16) {
    let asVector = Builtin.insertelement_Vec2xInt16_Int16_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec2xInt16_Vec2xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return UInt16(Builtin.int_vector_reduce_umin_Vec2xInt16(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return UInt16(Builtin.int_vector_reduce_umax_Vec2xInt16(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec2xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec2xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ult_Vec2xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ule_Vec2xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_uge_Vec2xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ugt_Vec2xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec2xInt16(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec2xInt16(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec2xInt16(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD4 where Scalar == UInt16 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec4xInt16) {
    _storage = UInt16.SIMD4Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD4<UInt16>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt16) {
    let asVector = Builtin.insertelement_Vec4xInt16_Int16_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec4xInt16_Vec4xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return UInt16(Builtin.int_vector_reduce_umin_Vec4xInt16(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return UInt16(Builtin.int_vector_reduce_umax_Vec4xInt16(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD4<UInt16>()
  /// for i in 0..<2 {
  ///   result[i] = lowHalf[i]
  ///   result[2+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD2<UInt16>,
    highHalf: SIMD2<UInt16>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec4xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec4xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ult_Vec4xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ule_Vec4xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_uge_Vec4xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ugt_Vec4xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec4xInt16(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec4xInt16(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec4xInt16(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD8 where Scalar == UInt16 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec8xInt16) {
    _storage = UInt16.SIMD8Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD8<UInt16>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt16) {
    let asVector = Builtin.insertelement_Vec8xInt16_Int16_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec8xInt16_Vec8xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return UInt16(Builtin.int_vector_reduce_umin_Vec8xInt16(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return UInt16(Builtin.int_vector_reduce_umax_Vec8xInt16(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD8<UInt16>()
  /// for i in 0..<4 {
  ///   result[i] = lowHalf[i]
  ///   result[4+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD4<UInt16>,
    highHalf: SIMD4<UInt16>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec8xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec8xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ult_Vec8xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ule_Vec8xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_uge_Vec8xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ugt_Vec8xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec8xInt16(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec8xInt16(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec8xInt16(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD16 where Scalar == UInt16 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec16xInt16) {
    _storage = UInt16.SIMD16Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD16<UInt16>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt16) {
    let asVector = Builtin.insertelement_Vec16xInt16_Int16_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec16xInt16_Vec16xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return UInt16(Builtin.int_vector_reduce_umin_Vec16xInt16(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return UInt16(Builtin.int_vector_reduce_umax_Vec16xInt16(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD16<UInt16>()
  /// for i in 0..<8 {
  ///   result[i] = lowHalf[i]
  ///   result[8+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD8<UInt16>,
    highHalf: SIMD8<UInt16>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec16xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec16xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ult_Vec16xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ule_Vec16xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_uge_Vec16xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ugt_Vec16xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec16xInt16(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec16xInt16(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec16xInt16(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD32 where Scalar == UInt16 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec32xInt16) {
    _storage = UInt16.SIMD32Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD32<UInt16>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt16) {
    let asVector = Builtin.insertelement_Vec32xInt16_Int16_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec32xInt16_Vec32xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return UInt16(Builtin.int_vector_reduce_umin_Vec32xInt16(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return UInt16(Builtin.int_vector_reduce_umax_Vec32xInt16(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD32<UInt16>()
  /// for i in 0..<16 {
  ///   result[i] = lowHalf[i]
  ///   result[16+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD16<UInt16>,
    highHalf: SIMD16<UInt16>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec32xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec32xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ult_Vec32xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ule_Vec32xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_uge_Vec32xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ugt_Vec32xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec32xInt16(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec32xInt16(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec32xInt16(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD64 where Scalar == UInt16 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec64xInt16) {
    _storage = UInt16.SIMD64Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD64<UInt16>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt16) {
    let asVector = Builtin.insertelement_Vec64xInt16_Int16_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec64xInt16_Vec64xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return UInt16(Builtin.int_vector_reduce_umin_Vec64xInt16(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return UInt16(Builtin.int_vector_reduce_umax_Vec64xInt16(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD64<UInt16>()
  /// for i in 0..<32 {
  ///   result[i] = lowHalf[i]
  ///   result[32+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD32<UInt16>,
    highHalf: SIMD32<UInt16>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec64xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec64xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ult_Vec64xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ule_Vec64xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_uge_Vec64xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ugt_Vec64xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec64xInt16(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec64xInt16(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec64xInt16(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD3 where Scalar == UInt16 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec4xInt16) {
    _storage = UInt16.SIMD4Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD3<UInt16>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt16) {
    let asVector = Builtin.insertelement_Vec4xInt16_Int16_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec4xInt16_Vec4xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 54)
    self.init(Builtin.insertelement_Vec4xInt16_Int16_Int32(
      repeated, Builtin.zeroInitializer(), Int32(3)._value
    ))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec4xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec4xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ult_Vec4xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ule_Vec4xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_uge_Vec4xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ugt_Vec4xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec4xInt16(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec4xInt16(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec4xInt16(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD2 where Scalar == Int16 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec2xInt16) {
    _storage = Int16.SIMD2Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD2<Int16>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int16) {
    let asVector = Builtin.insertelement_Vec2xInt16_Int16_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec2xInt16_Vec2xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return Int16(Builtin.int_vector_reduce_smin_Vec2xInt16(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return Int16(Builtin.int_vector_reduce_smax_Vec2xInt16(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec2xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec2xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_slt_Vec2xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sle_Vec2xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sge_Vec2xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sgt_Vec2xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec2xInt16(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec2xInt16(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec2xInt16(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD4 where Scalar == Int16 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec4xInt16) {
    _storage = Int16.SIMD4Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD4<Int16>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int16) {
    let asVector = Builtin.insertelement_Vec4xInt16_Int16_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec4xInt16_Vec4xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return Int16(Builtin.int_vector_reduce_smin_Vec4xInt16(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return Int16(Builtin.int_vector_reduce_smax_Vec4xInt16(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD4<Int16>()
  /// for i in 0..<2 {
  ///   result[i] = lowHalf[i]
  ///   result[2+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD2<Int16>,
    highHalf: SIMD2<Int16>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec4xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec4xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_slt_Vec4xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sle_Vec4xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sge_Vec4xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sgt_Vec4xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec4xInt16(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec4xInt16(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec4xInt16(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD8 where Scalar == Int16 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec8xInt16) {
    _storage = Int16.SIMD8Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD8<Int16>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int16) {
    let asVector = Builtin.insertelement_Vec8xInt16_Int16_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec8xInt16_Vec8xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return Int16(Builtin.int_vector_reduce_smin_Vec8xInt16(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return Int16(Builtin.int_vector_reduce_smax_Vec8xInt16(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD8<Int16>()
  /// for i in 0..<4 {
  ///   result[i] = lowHalf[i]
  ///   result[4+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD4<Int16>,
    highHalf: SIMD4<Int16>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec8xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec8xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_slt_Vec8xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sle_Vec8xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sge_Vec8xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sgt_Vec8xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec8xInt16(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec8xInt16(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec8xInt16(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD16 where Scalar == Int16 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec16xInt16) {
    _storage = Int16.SIMD16Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD16<Int16>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int16) {
    let asVector = Builtin.insertelement_Vec16xInt16_Int16_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec16xInt16_Vec16xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return Int16(Builtin.int_vector_reduce_smin_Vec16xInt16(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return Int16(Builtin.int_vector_reduce_smax_Vec16xInt16(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD16<Int16>()
  /// for i in 0..<8 {
  ///   result[i] = lowHalf[i]
  ///   result[8+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD8<Int16>,
    highHalf: SIMD8<Int16>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec16xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec16xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_slt_Vec16xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sle_Vec16xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sge_Vec16xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sgt_Vec16xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec16xInt16(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec16xInt16(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec16xInt16(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD32 where Scalar == Int16 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec32xInt16) {
    _storage = Int16.SIMD32Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD32<Int16>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int16) {
    let asVector = Builtin.insertelement_Vec32xInt16_Int16_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec32xInt16_Vec32xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return Int16(Builtin.int_vector_reduce_smin_Vec32xInt16(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return Int16(Builtin.int_vector_reduce_smax_Vec32xInt16(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD32<Int16>()
  /// for i in 0..<16 {
  ///   result[i] = lowHalf[i]
  ///   result[16+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD16<Int16>,
    highHalf: SIMD16<Int16>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec32xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec32xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_slt_Vec32xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sle_Vec32xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sge_Vec32xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sgt_Vec32xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec32xInt16(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec32xInt16(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec32xInt16(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD64 where Scalar == Int16 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec64xInt16) {
    _storage = Int16.SIMD64Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD64<Int16>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int16) {
    let asVector = Builtin.insertelement_Vec64xInt16_Int16_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec64xInt16_Vec64xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return Int16(Builtin.int_vector_reduce_smin_Vec64xInt16(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return Int16(Builtin.int_vector_reduce_smax_Vec64xInt16(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD64<Int16>()
  /// for i in 0..<32 {
  ///   result[i] = lowHalf[i]
  ///   result[32+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD32<Int16>,
    highHalf: SIMD32<Int16>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec64xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec64xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_slt_Vec64xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sle_Vec64xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sge_Vec64xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sgt_Vec64xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec64xInt16(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec64xInt16(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec64xInt16(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD3 where Scalar == Int16 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec4xInt16) {
    _storage = Int16.SIMD4Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD3<Int16>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int16) {
    let asVector = Builtin.insertelement_Vec4xInt16_Int16_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec4xInt16_Vec4xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 54)
    self.init(Builtin.insertelement_Vec4xInt16_Int16_Int32(
      repeated, Builtin.zeroInitializer(), Int32(3)._value
    ))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec4xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec4xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_slt_Vec4xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sle_Vec4xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sge_Vec4xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sgt_Vec4xInt16(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec4xInt16(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec4xInt16(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec4xInt16(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD2 where Scalar == UInt32 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec2xInt32) {
    _storage = UInt32.SIMD2Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD2<UInt32>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt32) {
    let asVector = Builtin.insertelement_Vec2xInt32_Int32_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec2xInt32_Vec2xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return UInt32(Builtin.int_vector_reduce_umin_Vec2xInt32(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return UInt32(Builtin.int_vector_reduce_umax_Vec2xInt32(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec2xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec2xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ult_Vec2xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ule_Vec2xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_uge_Vec2xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ugt_Vec2xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec2xInt32(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec2xInt32(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec2xInt32(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD4 where Scalar == UInt32 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec4xInt32) {
    _storage = UInt32.SIMD4Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD4<UInt32>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt32) {
    let asVector = Builtin.insertelement_Vec4xInt32_Int32_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec4xInt32_Vec4xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return UInt32(Builtin.int_vector_reduce_umin_Vec4xInt32(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return UInt32(Builtin.int_vector_reduce_umax_Vec4xInt32(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD4<UInt32>()
  /// for i in 0..<2 {
  ///   result[i] = lowHalf[i]
  ///   result[2+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD2<UInt32>,
    highHalf: SIMD2<UInt32>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec4xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec4xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ult_Vec4xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ule_Vec4xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_uge_Vec4xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ugt_Vec4xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec4xInt32(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec4xInt32(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec4xInt32(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD8 where Scalar == UInt32 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec8xInt32) {
    _storage = UInt32.SIMD8Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD8<UInt32>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt32) {
    let asVector = Builtin.insertelement_Vec8xInt32_Int32_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec8xInt32_Vec8xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return UInt32(Builtin.int_vector_reduce_umin_Vec8xInt32(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return UInt32(Builtin.int_vector_reduce_umax_Vec8xInt32(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD8<UInt32>()
  /// for i in 0..<4 {
  ///   result[i] = lowHalf[i]
  ///   result[4+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD4<UInt32>,
    highHalf: SIMD4<UInt32>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec8xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec8xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ult_Vec8xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ule_Vec8xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_uge_Vec8xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ugt_Vec8xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec8xInt32(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec8xInt32(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec8xInt32(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD16 where Scalar == UInt32 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec16xInt32) {
    _storage = UInt32.SIMD16Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD16<UInt32>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt32) {
    let asVector = Builtin.insertelement_Vec16xInt32_Int32_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec16xInt32_Vec16xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return UInt32(Builtin.int_vector_reduce_umin_Vec16xInt32(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return UInt32(Builtin.int_vector_reduce_umax_Vec16xInt32(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD16<UInt32>()
  /// for i in 0..<8 {
  ///   result[i] = lowHalf[i]
  ///   result[8+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD8<UInt32>,
    highHalf: SIMD8<UInt32>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec16xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec16xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ult_Vec16xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ule_Vec16xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_uge_Vec16xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ugt_Vec16xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec16xInt32(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec16xInt32(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec16xInt32(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD32 where Scalar == UInt32 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec32xInt32) {
    _storage = UInt32.SIMD32Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD32<UInt32>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt32) {
    let asVector = Builtin.insertelement_Vec32xInt32_Int32_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec32xInt32_Vec32xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return UInt32(Builtin.int_vector_reduce_umin_Vec32xInt32(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return UInt32(Builtin.int_vector_reduce_umax_Vec32xInt32(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD32<UInt32>()
  /// for i in 0..<16 {
  ///   result[i] = lowHalf[i]
  ///   result[16+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD16<UInt32>,
    highHalf: SIMD16<UInt32>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec32xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec32xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ult_Vec32xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ule_Vec32xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_uge_Vec32xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ugt_Vec32xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec32xInt32(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec32xInt32(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec32xInt32(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD64 where Scalar == UInt32 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec64xInt32) {
    _storage = UInt32.SIMD64Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD64<UInt32>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt32) {
    let asVector = Builtin.insertelement_Vec64xInt32_Int32_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec64xInt32_Vec64xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return UInt32(Builtin.int_vector_reduce_umin_Vec64xInt32(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return UInt32(Builtin.int_vector_reduce_umax_Vec64xInt32(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD64<UInt32>()
  /// for i in 0..<32 {
  ///   result[i] = lowHalf[i]
  ///   result[32+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD32<UInt32>,
    highHalf: SIMD32<UInt32>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec64xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec64xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ult_Vec64xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ule_Vec64xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_uge_Vec64xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ugt_Vec64xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec64xInt32(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec64xInt32(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec64xInt32(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD3 where Scalar == UInt32 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec4xInt32) {
    _storage = UInt32.SIMD4Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD3<UInt32>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt32) {
    let asVector = Builtin.insertelement_Vec4xInt32_Int32_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec4xInt32_Vec4xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 54)
    self.init(Builtin.insertelement_Vec4xInt32_Int32_Int32(
      repeated, Builtin.zeroInitializer(), Int32(3)._value
    ))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec4xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec4xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ult_Vec4xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ule_Vec4xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_uge_Vec4xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ugt_Vec4xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec4xInt32(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec4xInt32(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec4xInt32(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD2 where Scalar == Int32 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec2xInt32) {
    _storage = Int32.SIMD2Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD2<Int32>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int32) {
    let asVector = Builtin.insertelement_Vec2xInt32_Int32_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec2xInt32_Vec2xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return Int32(Builtin.int_vector_reduce_smin_Vec2xInt32(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return Int32(Builtin.int_vector_reduce_smax_Vec2xInt32(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec2xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec2xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_slt_Vec2xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sle_Vec2xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sge_Vec2xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sgt_Vec2xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec2xInt32(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec2xInt32(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec2xInt32(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD4 where Scalar == Int32 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec4xInt32) {
    _storage = Int32.SIMD4Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD4<Int32>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int32) {
    let asVector = Builtin.insertelement_Vec4xInt32_Int32_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec4xInt32_Vec4xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return Int32(Builtin.int_vector_reduce_smin_Vec4xInt32(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return Int32(Builtin.int_vector_reduce_smax_Vec4xInt32(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD4<Int32>()
  /// for i in 0..<2 {
  ///   result[i] = lowHalf[i]
  ///   result[2+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD2<Int32>,
    highHalf: SIMD2<Int32>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec4xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec4xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_slt_Vec4xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sle_Vec4xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sge_Vec4xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sgt_Vec4xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec4xInt32(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec4xInt32(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec4xInt32(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD8 where Scalar == Int32 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec8xInt32) {
    _storage = Int32.SIMD8Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD8<Int32>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int32) {
    let asVector = Builtin.insertelement_Vec8xInt32_Int32_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec8xInt32_Vec8xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return Int32(Builtin.int_vector_reduce_smin_Vec8xInt32(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return Int32(Builtin.int_vector_reduce_smax_Vec8xInt32(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD8<Int32>()
  /// for i in 0..<4 {
  ///   result[i] = lowHalf[i]
  ///   result[4+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD4<Int32>,
    highHalf: SIMD4<Int32>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec8xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec8xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_slt_Vec8xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sle_Vec8xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sge_Vec8xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sgt_Vec8xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec8xInt32(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec8xInt32(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec8xInt32(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD16 where Scalar == Int32 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec16xInt32) {
    _storage = Int32.SIMD16Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD16<Int32>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int32) {
    let asVector = Builtin.insertelement_Vec16xInt32_Int32_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec16xInt32_Vec16xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return Int32(Builtin.int_vector_reduce_smin_Vec16xInt32(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return Int32(Builtin.int_vector_reduce_smax_Vec16xInt32(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD16<Int32>()
  /// for i in 0..<8 {
  ///   result[i] = lowHalf[i]
  ///   result[8+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD8<Int32>,
    highHalf: SIMD8<Int32>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec16xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec16xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_slt_Vec16xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sle_Vec16xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sge_Vec16xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sgt_Vec16xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec16xInt32(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec16xInt32(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec16xInt32(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD32 where Scalar == Int32 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec32xInt32) {
    _storage = Int32.SIMD32Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD32<Int32>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int32) {
    let asVector = Builtin.insertelement_Vec32xInt32_Int32_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec32xInt32_Vec32xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return Int32(Builtin.int_vector_reduce_smin_Vec32xInt32(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return Int32(Builtin.int_vector_reduce_smax_Vec32xInt32(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD32<Int32>()
  /// for i in 0..<16 {
  ///   result[i] = lowHalf[i]
  ///   result[16+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD16<Int32>,
    highHalf: SIMD16<Int32>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec32xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec32xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_slt_Vec32xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sle_Vec32xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sge_Vec32xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sgt_Vec32xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec32xInt32(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec32xInt32(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec32xInt32(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD64 where Scalar == Int32 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec64xInt32) {
    _storage = Int32.SIMD64Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD64<Int32>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int32) {
    let asVector = Builtin.insertelement_Vec64xInt32_Int32_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec64xInt32_Vec64xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return Int32(Builtin.int_vector_reduce_smin_Vec64xInt32(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return Int32(Builtin.int_vector_reduce_smax_Vec64xInt32(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD64<Int32>()
  /// for i in 0..<32 {
  ///   result[i] = lowHalf[i]
  ///   result[32+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD32<Int32>,
    highHalf: SIMD32<Int32>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec64xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec64xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_slt_Vec64xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sle_Vec64xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sge_Vec64xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sgt_Vec64xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec64xInt32(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec64xInt32(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec64xInt32(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD3 where Scalar == Int32 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec4xInt32) {
    _storage = Int32.SIMD4Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD3<Int32>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int32) {
    let asVector = Builtin.insertelement_Vec4xInt32_Int32_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec4xInt32_Vec4xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 54)
    self.init(Builtin.insertelement_Vec4xInt32_Int32_Int32(
      repeated, Builtin.zeroInitializer(), Int32(3)._value
    ))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec4xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec4xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_slt_Vec4xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sle_Vec4xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sge_Vec4xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sgt_Vec4xInt32(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec4xInt32(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec4xInt32(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec4xInt32(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD2 where Scalar == UInt64 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec2xInt64) {
    _storage = UInt64.SIMD2Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD2<UInt64>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt64) {
    let asVector = Builtin.insertelement_Vec2xInt64_Int64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec2xInt64_Vec2xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return UInt64(Builtin.int_vector_reduce_umin_Vec2xInt64(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return UInt64(Builtin.int_vector_reduce_umax_Vec2xInt64(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec2xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec2xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ult_Vec2xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ule_Vec2xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_uge_Vec2xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ugt_Vec2xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec2xInt64(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec2xInt64(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec2xInt64(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD4 where Scalar == UInt64 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec4xInt64) {
    _storage = UInt64.SIMD4Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD4<UInt64>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt64) {
    let asVector = Builtin.insertelement_Vec4xInt64_Int64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec4xInt64_Vec4xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return UInt64(Builtin.int_vector_reduce_umin_Vec4xInt64(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return UInt64(Builtin.int_vector_reduce_umax_Vec4xInt64(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD4<UInt64>()
  /// for i in 0..<2 {
  ///   result[i] = lowHalf[i]
  ///   result[2+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD2<UInt64>,
    highHalf: SIMD2<UInt64>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ult_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ule_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_uge_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ugt_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec4xInt64(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec4xInt64(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec4xInt64(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD8 where Scalar == UInt64 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec8xInt64) {
    _storage = UInt64.SIMD8Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD8<UInt64>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt64) {
    let asVector = Builtin.insertelement_Vec8xInt64_Int64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec8xInt64_Vec8xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return UInt64(Builtin.int_vector_reduce_umin_Vec8xInt64(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return UInt64(Builtin.int_vector_reduce_umax_Vec8xInt64(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD8<UInt64>()
  /// for i in 0..<4 {
  ///   result[i] = lowHalf[i]
  ///   result[4+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD4<UInt64>,
    highHalf: SIMD4<UInt64>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec8xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec8xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ult_Vec8xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ule_Vec8xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_uge_Vec8xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ugt_Vec8xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec8xInt64(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec8xInt64(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec8xInt64(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD16 where Scalar == UInt64 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec16xInt64) {
    _storage = UInt64.SIMD16Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD16<UInt64>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt64) {
    let asVector = Builtin.insertelement_Vec16xInt64_Int64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec16xInt64_Vec16xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return UInt64(Builtin.int_vector_reduce_umin_Vec16xInt64(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return UInt64(Builtin.int_vector_reduce_umax_Vec16xInt64(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD16<UInt64>()
  /// for i in 0..<8 {
  ///   result[i] = lowHalf[i]
  ///   result[8+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD8<UInt64>,
    highHalf: SIMD8<UInt64>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec16xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec16xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ult_Vec16xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ule_Vec16xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_uge_Vec16xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ugt_Vec16xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec16xInt64(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec16xInt64(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec16xInt64(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD32 where Scalar == UInt64 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec32xInt64) {
    _storage = UInt64.SIMD32Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD32<UInt64>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt64) {
    let asVector = Builtin.insertelement_Vec32xInt64_Int64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec32xInt64_Vec32xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return UInt64(Builtin.int_vector_reduce_umin_Vec32xInt64(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return UInt64(Builtin.int_vector_reduce_umax_Vec32xInt64(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD32<UInt64>()
  /// for i in 0..<16 {
  ///   result[i] = lowHalf[i]
  ///   result[16+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD16<UInt64>,
    highHalf: SIMD16<UInt64>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec32xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec32xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ult_Vec32xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ule_Vec32xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_uge_Vec32xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ugt_Vec32xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec32xInt64(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec32xInt64(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec32xInt64(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD64 where Scalar == UInt64 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec64xInt64) {
    _storage = UInt64.SIMD64Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD64<UInt64>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt64) {
    let asVector = Builtin.insertelement_Vec64xInt64_Int64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec64xInt64_Vec64xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return UInt64(Builtin.int_vector_reduce_umin_Vec64xInt64(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return UInt64(Builtin.int_vector_reduce_umax_Vec64xInt64(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD64<UInt64>()
  /// for i in 0..<32 {
  ///   result[i] = lowHalf[i]
  ///   result[32+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD32<UInt64>,
    highHalf: SIMD32<UInt64>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec64xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec64xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ult_Vec64xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ule_Vec64xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_uge_Vec64xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ugt_Vec64xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec64xInt64(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec64xInt64(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec64xInt64(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD3 where Scalar == UInt64 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec4xInt64) {
    _storage = UInt64.SIMD4Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD3<UInt64>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt64) {
    let asVector = Builtin.insertelement_Vec4xInt64_Int64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec4xInt64_Vec4xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 54)
    self.init(Builtin.insertelement_Vec4xInt64_Int64_Int32(
      repeated, Builtin.zeroInitializer(), Int32(3)._value
    ))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ult_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ule_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_uge_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ugt_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec4xInt64(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec4xInt64(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec4xInt64(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD2 where Scalar == Int64 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec2xInt64) {
    _storage = Int64.SIMD2Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD2<Int64>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int64) {
    let asVector = Builtin.insertelement_Vec2xInt64_Int64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec2xInt64_Vec2xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return Int64(Builtin.int_vector_reduce_smin_Vec2xInt64(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return Int64(Builtin.int_vector_reduce_smax_Vec2xInt64(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec2xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec2xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_slt_Vec2xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sle_Vec2xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sge_Vec2xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sgt_Vec2xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec2xInt64(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec2xInt64(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec2xInt64(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD4 where Scalar == Int64 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec4xInt64) {
    _storage = Int64.SIMD4Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD4<Int64>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int64) {
    let asVector = Builtin.insertelement_Vec4xInt64_Int64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec4xInt64_Vec4xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return Int64(Builtin.int_vector_reduce_smin_Vec4xInt64(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return Int64(Builtin.int_vector_reduce_smax_Vec4xInt64(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD4<Int64>()
  /// for i in 0..<2 {
  ///   result[i] = lowHalf[i]
  ///   result[2+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD2<Int64>,
    highHalf: SIMD2<Int64>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_slt_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sle_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sge_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sgt_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec4xInt64(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec4xInt64(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec4xInt64(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD8 where Scalar == Int64 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec8xInt64) {
    _storage = Int64.SIMD8Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD8<Int64>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int64) {
    let asVector = Builtin.insertelement_Vec8xInt64_Int64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec8xInt64_Vec8xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return Int64(Builtin.int_vector_reduce_smin_Vec8xInt64(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return Int64(Builtin.int_vector_reduce_smax_Vec8xInt64(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD8<Int64>()
  /// for i in 0..<4 {
  ///   result[i] = lowHalf[i]
  ///   result[4+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD4<Int64>,
    highHalf: SIMD4<Int64>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec8xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec8xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_slt_Vec8xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sle_Vec8xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sge_Vec8xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sgt_Vec8xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec8xInt64(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec8xInt64(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec8xInt64(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD16 where Scalar == Int64 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec16xInt64) {
    _storage = Int64.SIMD16Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD16<Int64>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int64) {
    let asVector = Builtin.insertelement_Vec16xInt64_Int64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec16xInt64_Vec16xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return Int64(Builtin.int_vector_reduce_smin_Vec16xInt64(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return Int64(Builtin.int_vector_reduce_smax_Vec16xInt64(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD16<Int64>()
  /// for i in 0..<8 {
  ///   result[i] = lowHalf[i]
  ///   result[8+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD8<Int64>,
    highHalf: SIMD8<Int64>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec16xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec16xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_slt_Vec16xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sle_Vec16xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sge_Vec16xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sgt_Vec16xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec16xInt64(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec16xInt64(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec16xInt64(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD32 where Scalar == Int64 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec32xInt64) {
    _storage = Int64.SIMD32Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD32<Int64>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int64) {
    let asVector = Builtin.insertelement_Vec32xInt64_Int64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec32xInt64_Vec32xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return Int64(Builtin.int_vector_reduce_smin_Vec32xInt64(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return Int64(Builtin.int_vector_reduce_smax_Vec32xInt64(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD32<Int64>()
  /// for i in 0..<16 {
  ///   result[i] = lowHalf[i]
  ///   result[16+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD16<Int64>,
    highHalf: SIMD16<Int64>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec32xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec32xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_slt_Vec32xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sle_Vec32xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sge_Vec32xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sgt_Vec32xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec32xInt64(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec32xInt64(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec32xInt64(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD64 where Scalar == Int64 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec64xInt64) {
    _storage = Int64.SIMD64Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD64<Int64>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int64) {
    let asVector = Builtin.insertelement_Vec64xInt64_Int64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec64xInt64_Vec64xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return Int64(Builtin.int_vector_reduce_smin_Vec64xInt64(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return Int64(Builtin.int_vector_reduce_smax_Vec64xInt64(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD64<Int64>()
  /// for i in 0..<32 {
  ///   result[i] = lowHalf[i]
  ///   result[32+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD32<Int64>,
    highHalf: SIMD32<Int64>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec64xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec64xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_slt_Vec64xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sle_Vec64xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sge_Vec64xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sgt_Vec64xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec64xInt64(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec64xInt64(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec64xInt64(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD3 where Scalar == Int64 {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec4xInt64) {
    _storage = Int64.SIMD4Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD3<Int64>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int64) {
    let asVector = Builtin.insertelement_Vec4xInt64_Int64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec4xInt64_Vec4xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 54)
    self.init(Builtin.insertelement_Vec4xInt64_Int64_Int32(
      repeated, Builtin.zeroInitializer(), Int32(3)._value
    ))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_slt_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sle_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sge_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sgt_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec4xInt64(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec4xInt64(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec4xInt64(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD2 where Scalar == UInt {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec2xInt64) {
    _storage = UInt.SIMD2Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD2<UInt>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt) {
    let asVector = Builtin.insertelement_Vec2xInt64_Int64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec2xInt64_Vec2xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return UInt(Builtin.int_vector_reduce_umin_Vec2xInt64(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return UInt(Builtin.int_vector_reduce_umax_Vec2xInt64(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec2xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec2xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ult_Vec2xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ule_Vec2xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_uge_Vec2xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ugt_Vec2xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec2xInt64(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec2xInt64(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec2xInt64(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD4 where Scalar == UInt {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec4xInt64) {
    _storage = UInt.SIMD4Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD4<UInt>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt) {
    let asVector = Builtin.insertelement_Vec4xInt64_Int64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec4xInt64_Vec4xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return UInt(Builtin.int_vector_reduce_umin_Vec4xInt64(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return UInt(Builtin.int_vector_reduce_umax_Vec4xInt64(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD4<UInt>()
  /// for i in 0..<2 {
  ///   result[i] = lowHalf[i]
  ///   result[2+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD2<UInt>,
    highHalf: SIMD2<UInt>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ult_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ule_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_uge_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ugt_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec4xInt64(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec4xInt64(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec4xInt64(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD8 where Scalar == UInt {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec8xInt64) {
    _storage = UInt.SIMD8Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD8<UInt>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt) {
    let asVector = Builtin.insertelement_Vec8xInt64_Int64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec8xInt64_Vec8xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return UInt(Builtin.int_vector_reduce_umin_Vec8xInt64(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return UInt(Builtin.int_vector_reduce_umax_Vec8xInt64(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD8<UInt>()
  /// for i in 0..<4 {
  ///   result[i] = lowHalf[i]
  ///   result[4+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD4<UInt>,
    highHalf: SIMD4<UInt>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec8xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec8xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ult_Vec8xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ule_Vec8xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_uge_Vec8xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ugt_Vec8xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec8xInt64(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec8xInt64(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec8xInt64(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD16 where Scalar == UInt {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec16xInt64) {
    _storage = UInt.SIMD16Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD16<UInt>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt) {
    let asVector = Builtin.insertelement_Vec16xInt64_Int64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec16xInt64_Vec16xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return UInt(Builtin.int_vector_reduce_umin_Vec16xInt64(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return UInt(Builtin.int_vector_reduce_umax_Vec16xInt64(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD16<UInt>()
  /// for i in 0..<8 {
  ///   result[i] = lowHalf[i]
  ///   result[8+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD8<UInt>,
    highHalf: SIMD8<UInt>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec16xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec16xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ult_Vec16xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ule_Vec16xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_uge_Vec16xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ugt_Vec16xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec16xInt64(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec16xInt64(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec16xInt64(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD32 where Scalar == UInt {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec32xInt64) {
    _storage = UInt.SIMD32Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD32<UInt>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt) {
    let asVector = Builtin.insertelement_Vec32xInt64_Int64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec32xInt64_Vec32xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return UInt(Builtin.int_vector_reduce_umin_Vec32xInt64(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return UInt(Builtin.int_vector_reduce_umax_Vec32xInt64(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD32<UInt>()
  /// for i in 0..<16 {
  ///   result[i] = lowHalf[i]
  ///   result[16+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD16<UInt>,
    highHalf: SIMD16<UInt>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec32xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec32xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ult_Vec32xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ule_Vec32xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_uge_Vec32xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ugt_Vec32xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec32xInt64(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec32xInt64(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec32xInt64(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD64 where Scalar == UInt {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec64xInt64) {
    _storage = UInt.SIMD64Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD64<UInt>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt) {
    let asVector = Builtin.insertelement_Vec64xInt64_Int64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec64xInt64_Vec64xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return UInt(Builtin.int_vector_reduce_umin_Vec64xInt64(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return UInt(Builtin.int_vector_reduce_umax_Vec64xInt64(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD64<UInt>()
  /// for i in 0..<32 {
  ///   result[i] = lowHalf[i]
  ///   result[32+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD32<UInt>,
    highHalf: SIMD32<UInt>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec64xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec64xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ult_Vec64xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ule_Vec64xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_uge_Vec64xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ugt_Vec64xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec64xInt64(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec64xInt64(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec64xInt64(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD3 where Scalar == UInt {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec4xInt64) {
    _storage = UInt.SIMD4Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD3<UInt>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: UInt) {
    let asVector = Builtin.insertelement_Vec4xInt64_Int64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec4xInt64_Vec4xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 54)
    self.init(Builtin.insertelement_Vec4xInt64_Int64_Int32(
      repeated, Builtin.zeroInitializer(), Int32(3)._value
    ))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ult_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ule_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_uge_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ugt_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec4xInt64(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec4xInt64(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec4xInt64(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD2 where Scalar == Int {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec2xInt64) {
    _storage = Int.SIMD2Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD2<Int>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int) {
    let asVector = Builtin.insertelement_Vec2xInt64_Int64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec2xInt64_Vec2xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return Int(Builtin.int_vector_reduce_smin_Vec2xInt64(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return Int(Builtin.int_vector_reduce_smax_Vec2xInt64(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec2xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec2xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_slt_Vec2xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sle_Vec2xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sge_Vec2xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sgt_Vec2xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec2xInt64(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec2xInt64(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec2xInt64(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD4 where Scalar == Int {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec4xInt64) {
    _storage = Int.SIMD4Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD4<Int>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int) {
    let asVector = Builtin.insertelement_Vec4xInt64_Int64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec4xInt64_Vec4xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return Int(Builtin.int_vector_reduce_smin_Vec4xInt64(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return Int(Builtin.int_vector_reduce_smax_Vec4xInt64(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD4<Int>()
  /// for i in 0..<2 {
  ///   result[i] = lowHalf[i]
  ///   result[2+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD2<Int>,
    highHalf: SIMD2<Int>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_slt_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sle_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sge_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sgt_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec4xInt64(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec4xInt64(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec4xInt64(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD8 where Scalar == Int {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec8xInt64) {
    _storage = Int.SIMD8Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD8<Int>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int) {
    let asVector = Builtin.insertelement_Vec8xInt64_Int64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec8xInt64_Vec8xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return Int(Builtin.int_vector_reduce_smin_Vec8xInt64(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return Int(Builtin.int_vector_reduce_smax_Vec8xInt64(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD8<Int>()
  /// for i in 0..<4 {
  ///   result[i] = lowHalf[i]
  ///   result[4+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD4<Int>,
    highHalf: SIMD4<Int>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec8xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec8xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_slt_Vec8xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sle_Vec8xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sge_Vec8xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sgt_Vec8xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec8xInt64(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec8xInt64(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec8xInt64(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD16 where Scalar == Int {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec16xInt64) {
    _storage = Int.SIMD16Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD16<Int>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int) {
    let asVector = Builtin.insertelement_Vec16xInt64_Int64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec16xInt64_Vec16xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return Int(Builtin.int_vector_reduce_smin_Vec16xInt64(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return Int(Builtin.int_vector_reduce_smax_Vec16xInt64(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD16<Int>()
  /// for i in 0..<8 {
  ///   result[i] = lowHalf[i]
  ///   result[8+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD8<Int>,
    highHalf: SIMD8<Int>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec16xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec16xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_slt_Vec16xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sle_Vec16xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sge_Vec16xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sgt_Vec16xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec16xInt64(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec16xInt64(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec16xInt64(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD32 where Scalar == Int {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec32xInt64) {
    _storage = Int.SIMD32Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD32<Int>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int) {
    let asVector = Builtin.insertelement_Vec32xInt64_Int64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec32xInt64_Vec32xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return Int(Builtin.int_vector_reduce_smin_Vec32xInt64(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return Int(Builtin.int_vector_reduce_smax_Vec32xInt64(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD32<Int>()
  /// for i in 0..<16 {
  ///   result[i] = lowHalf[i]
  ///   result[16+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD16<Int>,
    highHalf: SIMD16<Int>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec32xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec32xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_slt_Vec32xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sle_Vec32xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sge_Vec32xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sgt_Vec32xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec32xInt64(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec32xInt64(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec32xInt64(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD64 where Scalar == Int {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec64xInt64) {
    _storage = Int.SIMD64Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD64<Int>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int) {
    let asVector = Builtin.insertelement_Vec64xInt64_Int64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec64xInt64_Vec64xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 52)
    self.init(repeated)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 61)
  @export(implementation) @_transparent
  public func min() -> Scalar {
    return Int(Builtin.int_vector_reduce_smin_Vec64xInt64(_storage._value))
  }

  @export(implementation) @_transparent
  public func max() -> Scalar {
    return Int(Builtin.int_vector_reduce_smax_Vec64xInt64(_storage._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 73)
  /// A vector formed by concatenating lowHalf and highHalf.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD64<Int>()
  /// for i in 0..<32 {
  ///   result[i] = lowHalf[i]
  ///   result[32+i] = highHalf[i]
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(
    lowHalf: SIMD32<Int>,
    highHalf: SIMD32<Int>
  ) {
    self = unsafe unsafeBitCast((lowHalf, highHalf), to: Self.self)
  }
  
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec64xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec64xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_slt_Vec64xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sle_Vec64xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sge_Vec64xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sgt_Vec64xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec64xInt64(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec64xInt64(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec64xInt64(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 28)
extension SIMD3 where Scalar == Int {
  @export(implementation) @_transparent
  internal init(_ _builtin: Builtin.Vec4xInt64) {
    _storage = Int.SIMD4Storage(_builtin)
  }
  
  /// A vector with the specified scalar in all lanes.
  ///
  /// Equivalent to:
  /// ```
  /// var result = SIMD3<Int>()
  /// for i in result.indices {
  ///   result[i] = scalar
  /// }
  /// ```
  @export(implementation) @_transparent
  public init(repeating scalar: Int) {
    let asVector = Builtin.insertelement_Vec4xInt64_Int64_Int32(
      Builtin.zeroInitializer(), scalar._value, Builtin.zeroInitializer()
    )
    let repeated = Builtin.shufflevector_Vec4xInt64_Vec4xInt32(
      asVector, Builtin.zeroInitializer(), Builtin.zeroInitializer()
    )
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 54)
    self.init(Builtin.insertelement_Vec4xInt64_Int64_Int32(
      repeated, Builtin.zeroInitializer(), Int32(3)._value
    ))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 58)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_eq_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise equal to comparison.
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

  /// A vector mask with the result of a pointwise equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_ne_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise not equal to comparison.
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

  /// A vector mask with the result of a pointwise not equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_slt_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than comparison.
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

  /// A vector mask with the result of a pointwise less than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sle_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

  /// A vector mask with the result of a pointwise less than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sge_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

  /// A vector mask with the result of a pointwise greater than or equal to comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 104)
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
      Builtin.cmp_sgt_Vec4xInt64(a._storage._value, b._storage._value)
    ))
  }
  
  /// A vector mask with the result of a pointwise greater than comparison.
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

  /// A vector mask with the result of a pointwise greater than comparison.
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

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/SIMDIntegerConcreteOperations.swift.gyb", line: 158)

  /// The wrapping sum of two vectors.
  @export(implementation)
  public static func &+(a: Self, b: Self) -> Self {
    Self(Builtin.add_Vec4xInt64(a._storage._value, b._storage._value))
  }
    
  /// The wrapping difference of two vectors.
  @export(implementation)
  public static func &-(a: Self, b: Self) -> Self {
    Self(Builtin.sub_Vec4xInt64(a._storage._value, b._storage._value))
  }
    
  /// The pointwise wrapping product of two vectors.
  @export(implementation)
  public static func &*(a: Self, b: Self) -> Self {
    Self(Builtin.mul_Vec4xInt64(a._storage._value, b._storage._value))
  }
        
  /// Updates the left hand side with the wrapping sum of the two
  /// vectors.
  @export(implementation)
  public static func &+=(a: inout Self, b: Self) { a = a &+ b }
    
  /// Updates the left hand side with the wrapping difference of the two
  /// vectors.
  @export(implementation)
  public static func &-=(a: inout Self, b: Self) { a = a &- b }
    
  /// Updates the left hand side with the pointwise wrapping product of two
  /// vectors.
  @export(implementation)
  public static func &*=(a: inout Self, b: Self) { a = a &* b }
}

