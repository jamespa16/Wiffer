// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 1)
//===--- IntegerTypes.swift.gyb -------------------------------*- swift -*-===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2014 - 2024 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for the list of Swift project authors
//
//===----------------------------------------------------------------------===//
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 61)

//===----------------------------------------------------------------------===//
//===--- Concrete FixedWidthIntegers --------------------------------------===//
//===----------------------------------------------------------------------===//

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 76)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 84)
/// An 8-bit unsigned integer value
/// type.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 87)
@frozen
public struct UInt8
  : FixedWidthInteger, UnsignedInteger,
    _ExpressibleByBuiltinIntegerLiteral {

  /// A type that represents an integer literal.
  public typealias IntegerLiteralType = UInt8

  public var _value: Builtin.Int8

  @_transparent
  public init(_builtinIntegerLiteral x: Builtin.IntLiteral) {
    _value = Builtin.s_to_u_checked_trunc_IntLiteral_Int8(x).0
  }

  /// Creates a new instance with the same memory representation as the given
  /// value.
  ///
  /// This initializer does not perform any range or overflow checking. The
  /// resulting instance may not have the same numeric value as
  /// `bitPattern`---it is only guaranteed to use the same pattern of bits in
  /// its binary representation.
  ///
  /// - Parameter x: A value to use as the source of the new instance's binary
  ///   representation.
  @_transparent
  public init(bitPattern x: Int8) {
    _value = x._value
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 125)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 133)
#if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 157)
  @available(SwiftStdlib 5.3, *)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Float16) {
    _precondition(source.isFinite,
      "Float16 value cannot be converted to UInt8 because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -1.0,
      "Float16 value cannot be converted to UInt8 because the result would be less than UInt8.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 256.0,
      "Float16 value cannot be converted to UInt8 because the result would be greater than UInt8.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptoui_FPIEEE16_Int8(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 195)
  @available(SwiftStdlib 5.3, *)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Float16) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -1.0 && source < 256.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptoui_FPIEEE16_Int8(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 222)
#endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Float) {
    _precondition(source.isFinite,
      "Float value cannot be converted to UInt8 because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -1.0,
      "Float value cannot be converted to UInt8 because the result would be less than UInt8.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 256.0,
      "Float value cannot be converted to UInt8 because the result would be greater than UInt8.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptoui_FPIEEE32_Int8(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Float) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -1.0 && source < 256.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptoui_FPIEEE32_Int8(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Double) {
    _precondition(source.isFinite,
      "Double value cannot be converted to UInt8 because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -1.0,
      "Double value cannot be converted to UInt8 because the result would be less than UInt8.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 256.0,
      "Double value cannot be converted to UInt8 because the result would be greater than UInt8.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptoui_FPIEEE64_Int8(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Double) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -1.0 && source < 256.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptoui_FPIEEE64_Int8(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 131)
#if !(os(Windows) || os(Android) || ($Embedded && !os(Linux) && !os(anyAppleOS))) && (arch(i386) || arch(x86_64))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Float80) {
    _precondition(source.isFinite,
      "Float80 value cannot be converted to UInt8 because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -1.0,
      "Float80 value cannot be converted to UInt8 because the result would be less than UInt8.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 256.0,
      "Float80 value cannot be converted to UInt8 because the result would be greater than UInt8.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptoui_FPIEEE80_Int8(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Float80) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -1.0 && source < 256.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptoui_FPIEEE80_Int8(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 222)
#endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 226)

  @_transparent
  public static func == (lhs: UInt8, rhs: UInt8) -> Bool {
    return Bool(Builtin.cmp_eq_Int8(lhs._value, rhs._value))
  }

  @_transparent
  public static func < (lhs: UInt8, rhs: UInt8) -> Bool {
    return Bool(Builtin.cmp_ult_Int8(lhs._value, rhs._value))
  }

// See corresponding definitions in the FixedWidthInteger extension.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func +=(lhs: inout UInt8, rhs: UInt8) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 260)
    let (result, overflow) =
      Builtin.uadd_with_overflow_Int8(
        lhs._value, rhs._value, true._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = UInt8(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func -=(lhs: inout UInt8, rhs: UInt8) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 260)
    let (result, overflow) =
      Builtin.usub_with_overflow_Int8(
        lhs._value, rhs._value, true._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = UInt8(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func *=(lhs: inout UInt8, rhs: UInt8) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 260)
    let (result, overflow) =
      Builtin.umul_with_overflow_Int8(
        lhs._value, rhs._value, true._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = UInt8(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func /=(lhs: inout UInt8, rhs: UInt8) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 242)
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(rhs == (0 as UInt8)) {
      _preconditionFailure(
        "Division by zero")
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 256)
    let (result, overflow) =
      (Builtin.udiv_Int8(lhs._value, rhs._value),
      false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = UInt8(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 269)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func addingReportingOverflow(
    _ other: UInt8
  ) -> (partialValue: UInt8, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 294)

    let (newStorage, overflow) =
      Builtin.uadd_with_overflow_Int8(
        self._value, other._value, false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: UInt8(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func subtractingReportingOverflow(
    _ other: UInt8
  ) -> (partialValue: UInt8, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 294)

    let (newStorage, overflow) =
      Builtin.usub_with_overflow_Int8(
        self._value, other._value, false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: UInt8(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func multipliedReportingOverflow(
    by other: UInt8
  ) -> (partialValue: UInt8, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 294)

    let (newStorage, overflow) =
      Builtin.umul_with_overflow_Int8(
        self._value, other._value, false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: UInt8(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func dividedReportingOverflow(
    by other: UInt8
  ) -> (partialValue: UInt8, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 277)
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(other == (0 as UInt8)) {
      return (partialValue: self, overflow: true)
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 288)

    let (newStorage, overflow) = (
      Builtin.udiv_Int8(self._value, other._value),
      false._value)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: UInt8(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func remainderReportingOverflow(
    dividingBy other: UInt8
  ) -> (partialValue: UInt8, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 277)
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(other == (0 as UInt8)) {
      return (partialValue: self, overflow: true)
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 288)

    let (newStorage, overflow) = (
      Builtin.urem_Int8(self._value, other._value),
      false._value)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: UInt8(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 305)

  @_transparent
  public static func %=(lhs: inout UInt8, rhs: UInt8) {
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(rhs == (0 as UInt8)) {
      _preconditionFailure(
        "Division by zero in remainder operation")
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 320)

    let (newStorage, _) = (
      Builtin.urem_Int8(lhs._value, rhs._value),
      false._value)
    lhs = UInt8(newStorage)
  }

  @_transparent
  public init(_ _value: Builtin.Int8) {
    self._value = _value
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 333)
  @_transparent
  public static func &=(lhs: inout UInt8, rhs: UInt8) {
    lhs = UInt8(Builtin.and_Int8(lhs._value, rhs._value))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 333)
  @_transparent
  public static func |=(lhs: inout UInt8, rhs: UInt8) {
    lhs = UInt8(Builtin.or_Int8(lhs._value, rhs._value))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 333)
  @_transparent
  public static func ^=(lhs: inout UInt8, rhs: UInt8) {
    lhs = UInt8(Builtin.xor_Int8(lhs._value, rhs._value))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 338)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 340)

  @_transparent
  public static func &>>=(lhs: inout UInt8, rhs: UInt8) {
    let rhs_ = rhs & 7
    lhs = UInt8(
      Builtin.lshr_Int8(lhs._value, rhs_._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 340)

  @_transparent
  public static func &<<=(lhs: inout UInt8, rhs: UInt8) {
    let rhs_ = rhs & 7
    lhs = UInt8(
      Builtin.shl_Int8(lhs._value, rhs_._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 349)

  /// The number of bits used for the underlying binary representation of
  /// values of this type.
  ///
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 357)
  /// The bit width of an `UInt8` instance is 8.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 359)
  @_transparent
  public static var bitWidth: Int { return 8 }

  @_transparent
  public var leadingZeroBitCount: Int {
    return Int(
      UInt8(
        Builtin.int_ctlz_Int8(self._value, false._value)
      )._lowWord._value)
  }

  @_transparent
  public var trailingZeroBitCount: Int {
    return Int(
      UInt8(
        Builtin.int_cttz_Int8(self._value, false._value)
      )._lowWord._value)
  }

  @_transparent
  public var nonzeroBitCount: Int {
    return Int(
      UInt8(
        Builtin.int_ctpop_Int8(self._value)
      )._lowWord._value)
  }

  /// A type that represents the words of this integer.
  @frozen
  public struct Words: RandomAccessCollection, Sendable {
    public typealias Indices = Range<Int>
    public typealias SubSequence = Slice<UInt8.Words>

    @usableFromInline
    internal var _value: UInt8

    @inlinable
    public init(_ value: UInt8) {
      self._value = value
    }

    @inlinable
    public var count: Int {
      return (8 + 64 - 1) / 64
    }

    @inlinable
    public var startIndex: Int { return 0 }

    @inlinable
    public var endIndex: Int { return count }

    @inlinable
    public var indices: Indices { return startIndex ..< endIndex }

    @_transparent
    public func index(after i: Int) -> Int { return i + 1 }

    @_transparent
    public func index(before i: Int) -> Int { return i - 1 }

    @inlinable
    public subscript(position: Int) -> UInt {
      get {
        _precondition(position >= 0, "Negative word index")
        _precondition(position < endIndex, "Word index out of range")
        let shift = UInt(position._value) &* 64
        _internalInvariant(shift < UInt(_value.bitWidth._value))
        return (_value &>> UInt8(_truncatingBits: shift))._lowWord
      }
    }
  }

  /// A collection containing the words of this value's binary
  /// representation, in order from the least significant to most significant.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 439)
  @_transparent
  public var words: Words {
    return Words(self)
  }

  @_transparent
  public // transparent
  var _lowWord: UInt {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 448)
    return UInt(
      Builtin.zextOrBitCast_Int8_Int64(_value)
    )
  }

  @_transparent
  public // transparent
  init(_truncatingBits bits: UInt) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 457)
    self.init(
      Builtin.truncOrBitCast_Int64_Int8(bits._value))
  }

  /// A type that can represent the absolute value of any possible value of
  /// this type.
  public typealias Magnitude = UInt8

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 472)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 483)
  @inlinable
  public func multipliedFullWidth(by other: UInt8)
    -> (high: UInt8, low: UInt8.Magnitude) {
    // FIXME(integers): tests
    let lhs_ = Builtin.zext_Int8_Int16(self._value)
    let rhs_ = Builtin.zext_Int8_Int16(other._value)

    let res = Builtin.mul_Int16(lhs_, rhs_)
    let low = UInt8.Magnitude(Builtin.truncOrBitCast_Int16_Int8(res))
    let shift = Builtin.zextOrBitCast_Int8_Int16(UInt8(8)._value)
    let shifted = Builtin.ashr_Int16(res, shift)
    let high = UInt8(Builtin.truncOrBitCast_Int16_Int8(shifted))
    return (high: high, low: low)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 500)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 506)
  /// Returns a tuple containing the quotient and remainder of dividing the
  /// given value by this value.
  ///
  /// The resulting quotient must be representable within the bounds of the
  /// type. If the quotient of dividing `dividend` by this value is too large
  /// to represent in the type, a runtime error will occur.
  ///
  /// - Parameter dividend: A tuple containing the high and low parts of a
  ///   double-width integer. The `high` component of the value carries the
  ///   sign, if the type is signed.
  /// - Returns: A tuple containing the quotient and remainder of `dividend`
  ///   divided by this value.
  @inlinable
  public func dividingFullWidth(
    _ dividend: (high: UInt8, low: UInt8.Magnitude)
  ) -> (quotient: UInt8, remainder: UInt8) {
    _precondition(self != 0, "Division by zero")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 524)
    _precondition(self > dividend.high, "Quotient is not representable")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 528)
    let a = UInt16(dividend.high) &<< 8 |
            UInt16(dividend.low)
    let b = UInt16(self)
    let (q, r) = a.quotientAndRemainder(dividingBy: b)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 540)
    // quotient and remainder are both guaranteed to be representable by
    // the precondition we enforced above and the definition of division.
    return (UInt8(truncatingIfNeeded: q), UInt8(truncatingIfNeeded: r))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 570)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 574)

  @_transparent
  public var byteSwapped: UInt8 {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 578)
    return self
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 582)
  }

  // Implementation details

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 611)

  @inlinable
  @inline(__always)
  public func signum() -> UInt8 {
    let isPositive = UInt8(Builtin.zext_Int1_Int8(
      (self > (0 as UInt8))._value))
    return isPositive | (self &>> 7)
  }
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 621)

extension UInt8: Hashable {
  /// Hashes the essential components of this value by feeding them into the
  /// given hasher.
  ///
  /// - Parameter hasher: The hasher to use when combining the components
  ///   of this instance.
  @inlinable
  public func hash(into hasher: inout Hasher) {
    hasher._combine(UInt8(_value))
  }

  @inlinable
  public func _rawHashValue(seed: Int) -> Int {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 640)
    return Hasher._hash(
      seed: seed,
      bytes: UInt64(truncatingIfNeeded: UInt8(_value)),
      count: 1)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 645)
  }
}

@_unavailableInEmbedded
extension UInt8: _HasCustomAnyHashableRepresentation {
  // Not @inlinable
  public func _toCustomAnyHashable() -> AnyHashable? {
    return AnyHashable(_box: _IntegerAnyHashableBox(self))
  }
}

// FIXME(integers): this section here is to help the typechecker,
// as it seems to have problems with a pattern where the nonmutating operation
// is defined on a protocol in terms of a mutating one that is itself defined
// on concrete types.
extension UInt8 {

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func &(lhs: UInt8, rhs: UInt8) -> UInt8 {
    var lhs = lhs
    lhs &= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func |(lhs: UInt8, rhs: UInt8) -> UInt8 {
    var lhs = lhs
    lhs |= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func ^(lhs: UInt8, rhs: UInt8) -> UInt8 {
    var lhs = lhs
    lhs ^= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func &>>(lhs: UInt8, rhs: UInt8) -> UInt8 {
    var lhs = lhs
    lhs &>>= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func &<<(lhs: UInt8, rhs: UInt8) -> UInt8 {
    var lhs = lhs
    lhs &<<= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func +(lhs: UInt8, rhs: UInt8) -> UInt8 {
    var lhs = lhs
    lhs += rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func -(lhs: UInt8, rhs: UInt8) -> UInt8 {
    var lhs = lhs
    lhs -= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func *(lhs: UInt8, rhs: UInt8) -> UInt8 {
    var lhs = lhs
    lhs *= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func /(lhs: UInt8, rhs: UInt8) -> UInt8 {
    var lhs = lhs
    lhs /= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func %(lhs: UInt8, rhs: UInt8) -> UInt8 {
    var lhs = lhs
    lhs %= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 672)

  // IMPORTANT: The following four apparently unnecessary overloads of
  // comparison operations are necessary for literal comparands to be
  // inferred as the desired type.
  //
  // Absent these, an expression like `Int8.min != 1 << 7` would have
  // two candidates for `!=`: the heterogeneous generic operator defined
  // on BinaryInteger, and the homogeneous generic operator defined on
  // Equatable. The heterogeneous one is chosen because it is "more
  // specialized," which results in `1 << 7` being given the type `Int`
  // and the value 128, which compares not-equal to `Int8.min`.
  //
  // However, there is necessarily a homogeneous concrete `==` operator
  // because it is a customization point for Equatable, so the expression
  // `Int8.min == 1 << 7` types `1 << 7` as `Int8` with value -128, which
  // compares equal to `Int8.min`.
  //
  // This inconsistency can be resolved by ensuring that we have
  // concrete overloads of every comparison operation. It's still possible
  // to get literal expression comparands typed Int in generic contexts,
  // but there's also a pretty straightforward workaround (adding an
  // explicit type).
  @_transparent @export(implementation)
  public static func !=(lhs: UInt8, rhs: UInt8) -> Bool {
    return !(lhs == rhs)
  }

  @_transparent
  public static func <= (lhs: UInt8, rhs: UInt8) -> Bool {
    return !(rhs < lhs)
  }

  @_transparent
  public static func >= (lhs: UInt8, rhs: UInt8) -> Bool {
    return !(lhs < rhs)
  }

  @_transparent
  public static func > (lhs: UInt8, rhs: UInt8) -> Bool {
    return rhs < lhs
  }
}


extension UInt8: Sendable { }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 728)

//===--- end of FIXME(integers) -------------------------------------------===//

extension UInt8: ConvertibleToBytes, ConvertibleFromBytes {}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 76)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 84)
/// An 8-bit signed integer value
/// type.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 87)
@frozen
public struct Int8
  : FixedWidthInteger, SignedInteger,
    _ExpressibleByBuiltinIntegerLiteral {

  /// A type that represents an integer literal.
  public typealias IntegerLiteralType = Int8

  public var _value: Builtin.Int8

  @_transparent
  public init(_builtinIntegerLiteral x: Builtin.IntLiteral) {
    _value = Builtin.s_to_s_checked_trunc_IntLiteral_Int8(x).0
  }

  /// Creates a new instance with the same memory representation as the given
  /// value.
  ///
  /// This initializer does not perform any range or overflow checking. The
  /// resulting instance may not have the same numeric value as
  /// `bitPattern`---it is only guaranteed to use the same pattern of bits in
  /// its binary representation.
  ///
  /// - Parameter x: A value to use as the source of the new instance's binary
  ///   representation.
  @_transparent
  public init(bitPattern x: UInt8) {
    _value = x._value
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 125)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 133)
#if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 157)
  @available(SwiftStdlib 5.3, *)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Float16) {
    _precondition(source.isFinite,
      "Float16 value cannot be converted to Int8 because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -129.0,
      "Float16 value cannot be converted to Int8 because the result would be less than Int8.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 128.0,
      "Float16 value cannot be converted to Int8 because the result would be greater than Int8.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptosi_FPIEEE16_Int8(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 195)
  @available(SwiftStdlib 5.3, *)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Float16) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -129.0 && source < 128.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptosi_FPIEEE16_Int8(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 222)
#endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Float) {
    _precondition(source.isFinite,
      "Float value cannot be converted to Int8 because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -129.0,
      "Float value cannot be converted to Int8 because the result would be less than Int8.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 128.0,
      "Float value cannot be converted to Int8 because the result would be greater than Int8.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptosi_FPIEEE32_Int8(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Float) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -129.0 && source < 128.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptosi_FPIEEE32_Int8(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Double) {
    _precondition(source.isFinite,
      "Double value cannot be converted to Int8 because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -129.0,
      "Double value cannot be converted to Int8 because the result would be less than Int8.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 128.0,
      "Double value cannot be converted to Int8 because the result would be greater than Int8.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptosi_FPIEEE64_Int8(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Double) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -129.0 && source < 128.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptosi_FPIEEE64_Int8(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 131)
#if !(os(Windows) || os(Android) || ($Embedded && !os(Linux) && !os(anyAppleOS))) && (arch(i386) || arch(x86_64))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Float80) {
    _precondition(source.isFinite,
      "Float80 value cannot be converted to Int8 because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -129.0,
      "Float80 value cannot be converted to Int8 because the result would be less than Int8.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 128.0,
      "Float80 value cannot be converted to Int8 because the result would be greater than Int8.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptosi_FPIEEE80_Int8(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Float80) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -129.0 && source < 128.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptosi_FPIEEE80_Int8(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 222)
#endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 226)

  @_transparent
  public static func == (lhs: Int8, rhs: Int8) -> Bool {
    return Bool(Builtin.cmp_eq_Int8(lhs._value, rhs._value))
  }

  @_transparent
  public static func < (lhs: Int8, rhs: Int8) -> Bool {
    return Bool(Builtin.cmp_slt_Int8(lhs._value, rhs._value))
  }

// See corresponding definitions in the FixedWidthInteger extension.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func +=(lhs: inout Int8, rhs: Int8) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 260)
    let (result, overflow) =
      Builtin.sadd_with_overflow_Int8(
        lhs._value, rhs._value, true._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = Int8(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func -=(lhs: inout Int8, rhs: Int8) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 260)
    let (result, overflow) =
      Builtin.ssub_with_overflow_Int8(
        lhs._value, rhs._value, true._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = Int8(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func *=(lhs: inout Int8, rhs: Int8) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 260)
    let (result, overflow) =
      Builtin.smul_with_overflow_Int8(
        lhs._value, rhs._value, true._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = Int8(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func /=(lhs: inout Int8, rhs: Int8) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 242)
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(rhs == (0 as Int8)) {
      _preconditionFailure(
        "Division by zero")
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 249)
    if _slowPath(
      lhs == Int8.min && rhs == (-1 as Int8)
    ) {
      _preconditionFailure(
        "Division results in an overflow")
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 256)
    let (result, overflow) =
      (Builtin.sdiv_Int8(lhs._value, rhs._value),
      false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = Int8(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 269)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func addingReportingOverflow(
    _ other: Int8
  ) -> (partialValue: Int8, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 294)

    let (newStorage, overflow) =
      Builtin.sadd_with_overflow_Int8(
        self._value, other._value, false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: Int8(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func subtractingReportingOverflow(
    _ other: Int8
  ) -> (partialValue: Int8, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 294)

    let (newStorage, overflow) =
      Builtin.ssub_with_overflow_Int8(
        self._value, other._value, false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: Int8(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func multipliedReportingOverflow(
    by other: Int8
  ) -> (partialValue: Int8, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 294)

    let (newStorage, overflow) =
      Builtin.smul_with_overflow_Int8(
        self._value, other._value, false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: Int8(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func dividedReportingOverflow(
    by other: Int8
  ) -> (partialValue: Int8, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 277)
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(other == (0 as Int8)) {
      return (partialValue: self, overflow: true)
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 283)
    if _slowPath(self == Int8.min && other == (-1 as Int8)) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 285)
      return (partialValue: self, overflow: true)
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 288)

    let (newStorage, overflow) = (
      Builtin.sdiv_Int8(self._value, other._value),
      false._value)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: Int8(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func remainderReportingOverflow(
    dividingBy other: Int8
  ) -> (partialValue: Int8, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 277)
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(other == (0 as Int8)) {
      return (partialValue: self, overflow: true)
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 283)
    if _slowPath(self == Int8.min && other == (-1 as Int8)) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 285)
      return (partialValue: 0, overflow: true)
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 288)

    let (newStorage, overflow) = (
      Builtin.srem_Int8(self._value, other._value),
      false._value)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: Int8(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 305)

  @_transparent
  public static func %=(lhs: inout Int8, rhs: Int8) {
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(rhs == (0 as Int8)) {
      _preconditionFailure(
        "Division by zero in remainder operation")
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 315)
    if _slowPath(lhs == Int8.min && rhs == (-1 as Int8)) {
      _preconditionFailure(
        "Division results in an overflow in remainder operation")
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 320)

    let (newStorage, _) = (
      Builtin.srem_Int8(lhs._value, rhs._value),
      false._value)
    lhs = Int8(newStorage)
  }

  @_transparent
  public init(_ _value: Builtin.Int8) {
    self._value = _value
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 333)
  @_transparent
  public static func &=(lhs: inout Int8, rhs: Int8) {
    lhs = Int8(Builtin.and_Int8(lhs._value, rhs._value))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 333)
  @_transparent
  public static func |=(lhs: inout Int8, rhs: Int8) {
    lhs = Int8(Builtin.or_Int8(lhs._value, rhs._value))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 333)
  @_transparent
  public static func ^=(lhs: inout Int8, rhs: Int8) {
    lhs = Int8(Builtin.xor_Int8(lhs._value, rhs._value))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 338)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 340)

  @_transparent
  public static func &>>=(lhs: inout Int8, rhs: Int8) {
    let rhs_ = rhs & 7
    lhs = Int8(
      Builtin.ashr_Int8(lhs._value, rhs_._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 340)

  @_transparent
  public static func &<<=(lhs: inout Int8, rhs: Int8) {
    let rhs_ = rhs & 7
    lhs = Int8(
      Builtin.shl_Int8(lhs._value, rhs_._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 349)

  /// The number of bits used for the underlying binary representation of
  /// values of this type.
  ///
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 357)
  /// The bit width of an `Int8` instance is 8.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 359)
  @_transparent
  public static var bitWidth: Int { return 8 }

  @_transparent
  public var leadingZeroBitCount: Int {
    return Int(
      Int8(
        Builtin.int_ctlz_Int8(self._value, false._value)
      )._lowWord._value)
  }

  @_transparent
  public var trailingZeroBitCount: Int {
    return Int(
      Int8(
        Builtin.int_cttz_Int8(self._value, false._value)
      )._lowWord._value)
  }

  @_transparent
  public var nonzeroBitCount: Int {
    return Int(
      Int8(
        Builtin.int_ctpop_Int8(self._value)
      )._lowWord._value)
  }

  /// A type that represents the words of this integer.
  @frozen
  public struct Words: RandomAccessCollection, Sendable {
    public typealias Indices = Range<Int>
    public typealias SubSequence = Slice<Int8.Words>

    @usableFromInline
    internal var _value: Int8

    @inlinable
    public init(_ value: Int8) {
      self._value = value
    }

    @inlinable
    public var count: Int {
      return (8 + 64 - 1) / 64
    }

    @inlinable
    public var startIndex: Int { return 0 }

    @inlinable
    public var endIndex: Int { return count }

    @inlinable
    public var indices: Indices { return startIndex ..< endIndex }

    @_transparent
    public func index(after i: Int) -> Int { return i + 1 }

    @_transparent
    public func index(before i: Int) -> Int { return i - 1 }

    @inlinable
    public subscript(position: Int) -> UInt {
      get {
        _precondition(position >= 0, "Negative word index")
        _precondition(position < endIndex, "Word index out of range")
        let shift = UInt(position._value) &* 64
        _internalInvariant(shift < UInt(_value.bitWidth._value))
        return (_value &>> Int8(_truncatingBits: shift))._lowWord
      }
    }
  }

  /// A collection containing the words of this value's binary
  /// representation, in order from the least significant to most significant.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 435)
  ///
  /// Negative values are returned in two's complement representation,
  /// regardless of the type's underlying implementation.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 439)
  @_transparent
  public var words: Words {
    return Words(self)
  }

  @_transparent
  public // transparent
  var _lowWord: UInt {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 448)
    return UInt(
      Builtin.sextOrBitCast_Int8_Int64(_value)
    )
  }

  @_transparent
  public // transparent
  init(_truncatingBits bits: UInt) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 457)
    self.init(
      Builtin.truncOrBitCast_Int64_Int8(bits._value))
  }

  /// A type that can represent the absolute value of any possible value of
  /// this type.
  public typealias Magnitude = UInt8

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 466)
  @_transparent
  public var magnitude: UInt8 {
    let base = UInt8(_value)
    return self < (0 as Int8) ? ~base &+ 1 : base
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 472)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 483)
  @inlinable
  public func multipliedFullWidth(by other: Int8)
    -> (high: Int8, low: Int8.Magnitude) {
    // FIXME(integers): tests
    let lhs_ = Builtin.sext_Int8_Int16(self._value)
    let rhs_ = Builtin.sext_Int8_Int16(other._value)

    let res = Builtin.mul_Int16(lhs_, rhs_)
    let low = Int8.Magnitude(Builtin.truncOrBitCast_Int16_Int8(res))
    let shift = Builtin.zextOrBitCast_Int8_Int16(UInt8(8)._value)
    let shifted = Builtin.ashr_Int16(res, shift)
    let high = Int8(Builtin.truncOrBitCast_Int16_Int8(shifted))
    return (high: high, low: low)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 500)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 506)
  /// Returns a tuple containing the quotient and remainder of dividing the
  /// given value by this value.
  ///
  /// The resulting quotient must be representable within the bounds of the
  /// type. If the quotient of dividing `dividend` by this value is too large
  /// to represent in the type, a runtime error will occur.
  ///
  /// - Parameter dividend: A tuple containing the high and low parts of a
  ///   double-width integer. The `high` component of the value carries the
  ///   sign, if the type is signed.
  /// - Returns: A tuple containing the quotient and remainder of `dividend`
  ///   divided by this value.
  @inlinable
  public func dividingFullWidth(
    _ dividend: (high: Int8, low: Int8.Magnitude)
  ) -> (quotient: Int8, remainder: Int8) {
    _precondition(self != 0, "Division by zero")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 528)
    let a = Int16(dividend.high) &<< 8 |
            Int16(dividend.low)
    let b = Int16(self)
    let (q, r) = a.quotientAndRemainder(dividingBy: b)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 533)
    // remainder is guaranteed representable, but the quotient might not be
    // so we need to use a conversion that will check for us:
    guard let quotient = Int8(exactly: q) else {
      _preconditionFailure("Quotient is not representable")
    }
    return (quotient, Int8(truncatingIfNeeded: r))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 570)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 574)

  @_transparent
  public var byteSwapped: Int8 {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 578)
    return self
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 582)
  }

  // Implementation details

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 611)

  @inlinable
  @inline(__always)
  public func signum() -> Int8 {
    let isPositive = Int8(Builtin.zext_Int1_Int8(
      (self > (0 as Int8))._value))
    return isPositive | (self &>> 7)
  }
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 621)

extension Int8: Hashable {
  /// Hashes the essential components of this value by feeding them into the
  /// given hasher.
  ///
  /// - Parameter hasher: The hasher to use when combining the components
  ///   of this instance.
  @inlinable
  public func hash(into hasher: inout Hasher) {
    hasher._combine(UInt8(_value))
  }

  @inlinable
  public func _rawHashValue(seed: Int) -> Int {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 640)
    return Hasher._hash(
      seed: seed,
      bytes: UInt64(truncatingIfNeeded: UInt8(_value)),
      count: 1)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 645)
  }
}

@_unavailableInEmbedded
extension Int8: _HasCustomAnyHashableRepresentation {
  // Not @inlinable
  public func _toCustomAnyHashable() -> AnyHashable? {
    return AnyHashable(_box: _IntegerAnyHashableBox(self))
  }
}

// FIXME(integers): this section here is to help the typechecker,
// as it seems to have problems with a pattern where the nonmutating operation
// is defined on a protocol in terms of a mutating one that is itself defined
// on concrete types.
extension Int8 {

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func &(lhs: Int8, rhs: Int8) -> Int8 {
    var lhs = lhs
    lhs &= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func |(lhs: Int8, rhs: Int8) -> Int8 {
    var lhs = lhs
    lhs |= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func ^(lhs: Int8, rhs: Int8) -> Int8 {
    var lhs = lhs
    lhs ^= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func &>>(lhs: Int8, rhs: Int8) -> Int8 {
    var lhs = lhs
    lhs &>>= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func &<<(lhs: Int8, rhs: Int8) -> Int8 {
    var lhs = lhs
    lhs &<<= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func +(lhs: Int8, rhs: Int8) -> Int8 {
    var lhs = lhs
    lhs += rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func -(lhs: Int8, rhs: Int8) -> Int8 {
    var lhs = lhs
    lhs -= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func *(lhs: Int8, rhs: Int8) -> Int8 {
    var lhs = lhs
    lhs *= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func /(lhs: Int8, rhs: Int8) -> Int8 {
    var lhs = lhs
    lhs /= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func %(lhs: Int8, rhs: Int8) -> Int8 {
    var lhs = lhs
    lhs %= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 672)

  // IMPORTANT: The following four apparently unnecessary overloads of
  // comparison operations are necessary for literal comparands to be
  // inferred as the desired type.
  //
  // Absent these, an expression like `Int8.min != 1 << 7` would have
  // two candidates for `!=`: the heterogeneous generic operator defined
  // on BinaryInteger, and the homogeneous generic operator defined on
  // Equatable. The heterogeneous one is chosen because it is "more
  // specialized," which results in `1 << 7` being given the type `Int`
  // and the value 128, which compares not-equal to `Int8.min`.
  //
  // However, there is necessarily a homogeneous concrete `==` operator
  // because it is a customization point for Equatable, so the expression
  // `Int8.min == 1 << 7` types `1 << 7` as `Int8` with value -128, which
  // compares equal to `Int8.min`.
  //
  // This inconsistency can be resolved by ensuring that we have
  // concrete overloads of every comparison operation. It's still possible
  // to get literal expression comparands typed Int in generic contexts,
  // but there's also a pretty straightforward workaround (adding an
  // explicit type).
  @_transparent @export(implementation)
  public static func !=(lhs: Int8, rhs: Int8) -> Bool {
    return !(lhs == rhs)
  }

  @_transparent
  public static func <= (lhs: Int8, rhs: Int8) -> Bool {
    return !(rhs < lhs)
  }

  @_transparent
  public static func >= (lhs: Int8, rhs: Int8) -> Bool {
    return !(lhs < rhs)
  }

  @_transparent
  public static func > (lhs: Int8, rhs: Int8) -> Bool {
    return rhs < lhs
  }
}


extension Int8: Sendable { }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 719)
// TODO: Consider removing the underscore.
/// Returns the argument and specifies that the value is not negative.
/// It has only an effect if the argument is a load or call.
@_transparent
public func _assumeNonNegative(_ x: Int8) -> Int8 {
  _internalInvariant(x >= (0 as Int8))
  return Int8(Builtin.assumeNonNegative_Int8(x._value))
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 728)

//===--- end of FIXME(integers) -------------------------------------------===//

extension Int8: ConvertibleToBytes, ConvertibleFromBytes {}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 76)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 84)
/// A 16-bit unsigned integer value
/// type.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 87)
@frozen
public struct UInt16
  : FixedWidthInteger, UnsignedInteger,
    _ExpressibleByBuiltinIntegerLiteral {

  /// A type that represents an integer literal.
  public typealias IntegerLiteralType = UInt16

  public var _value: Builtin.Int16

  @_transparent
  public init(_builtinIntegerLiteral x: Builtin.IntLiteral) {
    _value = Builtin.s_to_u_checked_trunc_IntLiteral_Int16(x).0
  }

  /// Creates a new instance with the same memory representation as the given
  /// value.
  ///
  /// This initializer does not perform any range or overflow checking. The
  /// resulting instance may not have the same numeric value as
  /// `bitPattern`---it is only guaranteed to use the same pattern of bits in
  /// its binary representation.
  ///
  /// - Parameter x: A value to use as the source of the new instance's binary
  ///   representation.
  @_transparent
  public init(bitPattern x: Int16) {
    _value = x._value
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 125)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 133)
#if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 157)
  @available(SwiftStdlib 5.3, *)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Float16) {
    _precondition(source.isFinite,
      "Float16 value cannot be converted to UInt16 because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -1.0,
      "Float16 value cannot be converted to UInt16 because the result would be less than UInt16.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 170)
    // A Float16 value, if greater than -1 and finite, is always in-range for
    // 16-, 32-, and 64-bit unsigned integer types.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptoui_FPIEEE16_Int16(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 195)
  @available(SwiftStdlib 5.3, *)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Float16) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 207)
    // A Float16 value, if greater than -1 and finite, is always in-range for
    // 16-, 32-, and 64-bit unsigned integer types.
    guard source > -1.0 && source.isFinite else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptoui_FPIEEE16_Int16(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 222)
#endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Float) {
    _precondition(source.isFinite,
      "Float value cannot be converted to UInt16 because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -1.0,
      "Float value cannot be converted to UInt16 because the result would be less than UInt16.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 65536.0,
      "Float value cannot be converted to UInt16 because the result would be greater than UInt16.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptoui_FPIEEE32_Int16(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Float) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -1.0 && source < 65536.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptoui_FPIEEE32_Int16(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Double) {
    _precondition(source.isFinite,
      "Double value cannot be converted to UInt16 because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -1.0,
      "Double value cannot be converted to UInt16 because the result would be less than UInt16.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 65536.0,
      "Double value cannot be converted to UInt16 because the result would be greater than UInt16.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptoui_FPIEEE64_Int16(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Double) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -1.0 && source < 65536.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptoui_FPIEEE64_Int16(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 131)
#if !(os(Windows) || os(Android) || ($Embedded && !os(Linux) && !os(anyAppleOS))) && (arch(i386) || arch(x86_64))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Float80) {
    _precondition(source.isFinite,
      "Float80 value cannot be converted to UInt16 because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -1.0,
      "Float80 value cannot be converted to UInt16 because the result would be less than UInt16.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 65536.0,
      "Float80 value cannot be converted to UInt16 because the result would be greater than UInt16.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptoui_FPIEEE80_Int16(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Float80) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -1.0 && source < 65536.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptoui_FPIEEE80_Int16(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 222)
#endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 226)

  @_transparent
  public static func == (lhs: UInt16, rhs: UInt16) -> Bool {
    return Bool(Builtin.cmp_eq_Int16(lhs._value, rhs._value))
  }

  @_transparent
  public static func < (lhs: UInt16, rhs: UInt16) -> Bool {
    return Bool(Builtin.cmp_ult_Int16(lhs._value, rhs._value))
  }

// See corresponding definitions in the FixedWidthInteger extension.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func +=(lhs: inout UInt16, rhs: UInt16) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 260)
    let (result, overflow) =
      Builtin.uadd_with_overflow_Int16(
        lhs._value, rhs._value, true._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = UInt16(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func -=(lhs: inout UInt16, rhs: UInt16) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 260)
    let (result, overflow) =
      Builtin.usub_with_overflow_Int16(
        lhs._value, rhs._value, true._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = UInt16(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func *=(lhs: inout UInt16, rhs: UInt16) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 260)
    let (result, overflow) =
      Builtin.umul_with_overflow_Int16(
        lhs._value, rhs._value, true._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = UInt16(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func /=(lhs: inout UInt16, rhs: UInt16) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 242)
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(rhs == (0 as UInt16)) {
      _preconditionFailure(
        "Division by zero")
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 256)
    let (result, overflow) =
      (Builtin.udiv_Int16(lhs._value, rhs._value),
      false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = UInt16(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 269)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func addingReportingOverflow(
    _ other: UInt16
  ) -> (partialValue: UInt16, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 294)

    let (newStorage, overflow) =
      Builtin.uadd_with_overflow_Int16(
        self._value, other._value, false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: UInt16(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func subtractingReportingOverflow(
    _ other: UInt16
  ) -> (partialValue: UInt16, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 294)

    let (newStorage, overflow) =
      Builtin.usub_with_overflow_Int16(
        self._value, other._value, false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: UInt16(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func multipliedReportingOverflow(
    by other: UInt16
  ) -> (partialValue: UInt16, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 294)

    let (newStorage, overflow) =
      Builtin.umul_with_overflow_Int16(
        self._value, other._value, false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: UInt16(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func dividedReportingOverflow(
    by other: UInt16
  ) -> (partialValue: UInt16, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 277)
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(other == (0 as UInt16)) {
      return (partialValue: self, overflow: true)
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 288)

    let (newStorage, overflow) = (
      Builtin.udiv_Int16(self._value, other._value),
      false._value)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: UInt16(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func remainderReportingOverflow(
    dividingBy other: UInt16
  ) -> (partialValue: UInt16, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 277)
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(other == (0 as UInt16)) {
      return (partialValue: self, overflow: true)
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 288)

    let (newStorage, overflow) = (
      Builtin.urem_Int16(self._value, other._value),
      false._value)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: UInt16(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 305)

  @_transparent
  public static func %=(lhs: inout UInt16, rhs: UInt16) {
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(rhs == (0 as UInt16)) {
      _preconditionFailure(
        "Division by zero in remainder operation")
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 320)

    let (newStorage, _) = (
      Builtin.urem_Int16(lhs._value, rhs._value),
      false._value)
    lhs = UInt16(newStorage)
  }

  @_transparent
  public init(_ _value: Builtin.Int16) {
    self._value = _value
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 333)
  @_transparent
  public static func &=(lhs: inout UInt16, rhs: UInt16) {
    lhs = UInt16(Builtin.and_Int16(lhs._value, rhs._value))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 333)
  @_transparent
  public static func |=(lhs: inout UInt16, rhs: UInt16) {
    lhs = UInt16(Builtin.or_Int16(lhs._value, rhs._value))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 333)
  @_transparent
  public static func ^=(lhs: inout UInt16, rhs: UInt16) {
    lhs = UInt16(Builtin.xor_Int16(lhs._value, rhs._value))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 338)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 340)

  @_transparent
  public static func &>>=(lhs: inout UInt16, rhs: UInt16) {
    let rhs_ = rhs & 15
    lhs = UInt16(
      Builtin.lshr_Int16(lhs._value, rhs_._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 340)

  @_transparent
  public static func &<<=(lhs: inout UInt16, rhs: UInt16) {
    let rhs_ = rhs & 15
    lhs = UInt16(
      Builtin.shl_Int16(lhs._value, rhs_._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 349)

  /// The number of bits used for the underlying binary representation of
  /// values of this type.
  ///
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 357)
  /// The bit width of a `UInt16` instance is 16.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 359)
  @_transparent
  public static var bitWidth: Int { return 16 }

  @_transparent
  public var leadingZeroBitCount: Int {
    return Int(
      UInt16(
        Builtin.int_ctlz_Int16(self._value, false._value)
      )._lowWord._value)
  }

  @_transparent
  public var trailingZeroBitCount: Int {
    return Int(
      UInt16(
        Builtin.int_cttz_Int16(self._value, false._value)
      )._lowWord._value)
  }

  @_transparent
  public var nonzeroBitCount: Int {
    return Int(
      UInt16(
        Builtin.int_ctpop_Int16(self._value)
      )._lowWord._value)
  }

  /// A type that represents the words of this integer.
  @frozen
  public struct Words: RandomAccessCollection, Sendable {
    public typealias Indices = Range<Int>
    public typealias SubSequence = Slice<UInt16.Words>

    @usableFromInline
    internal var _value: UInt16

    @inlinable
    public init(_ value: UInt16) {
      self._value = value
    }

    @inlinable
    public var count: Int {
      return (16 + 64 - 1) / 64
    }

    @inlinable
    public var startIndex: Int { return 0 }

    @inlinable
    public var endIndex: Int { return count }

    @inlinable
    public var indices: Indices { return startIndex ..< endIndex }

    @_transparent
    public func index(after i: Int) -> Int { return i + 1 }

    @_transparent
    public func index(before i: Int) -> Int { return i - 1 }

    @inlinable
    public subscript(position: Int) -> UInt {
      get {
        _precondition(position >= 0, "Negative word index")
        _precondition(position < endIndex, "Word index out of range")
        let shift = UInt(position._value) &* 64
        _internalInvariant(shift < UInt(_value.bitWidth._value))
        return (_value &>> UInt16(_truncatingBits: shift))._lowWord
      }
    }
  }

  /// A collection containing the words of this value's binary
  /// representation, in order from the least significant to most significant.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 439)
  @_transparent
  public var words: Words {
    return Words(self)
  }

  @_transparent
  public // transparent
  var _lowWord: UInt {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 448)
    return UInt(
      Builtin.zextOrBitCast_Int16_Int64(_value)
    )
  }

  @_transparent
  public // transparent
  init(_truncatingBits bits: UInt) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 457)
    self.init(
      Builtin.truncOrBitCast_Int64_Int16(bits._value))
  }

  /// A type that can represent the absolute value of any possible value of
  /// this type.
  public typealias Magnitude = UInt16

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 472)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 483)
  @inlinable
  public func multipliedFullWidth(by other: UInt16)
    -> (high: UInt16, low: UInt16.Magnitude) {
    // FIXME(integers): tests
    let lhs_ = Builtin.zext_Int16_Int32(self._value)
    let rhs_ = Builtin.zext_Int16_Int32(other._value)

    let res = Builtin.mul_Int32(lhs_, rhs_)
    let low = UInt16.Magnitude(Builtin.truncOrBitCast_Int32_Int16(res))
    let shift = Builtin.zextOrBitCast_Int8_Int32(UInt8(16)._value)
    let shifted = Builtin.ashr_Int32(res, shift)
    let high = UInt16(Builtin.truncOrBitCast_Int32_Int16(shifted))
    return (high: high, low: low)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 500)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 506)
  /// Returns a tuple containing the quotient and remainder of dividing the
  /// given value by this value.
  ///
  /// The resulting quotient must be representable within the bounds of the
  /// type. If the quotient of dividing `dividend` by this value is too large
  /// to represent in the type, a runtime error will occur.
  ///
  /// - Parameter dividend: A tuple containing the high and low parts of a
  ///   double-width integer. The `high` component of the value carries the
  ///   sign, if the type is signed.
  /// - Returns: A tuple containing the quotient and remainder of `dividend`
  ///   divided by this value.
  @inlinable
  public func dividingFullWidth(
    _ dividend: (high: UInt16, low: UInt16.Magnitude)
  ) -> (quotient: UInt16, remainder: UInt16) {
    _precondition(self != 0, "Division by zero")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 524)
    _precondition(self > dividend.high, "Quotient is not representable")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 528)
    let a = UInt32(dividend.high) &<< 16 |
            UInt32(dividend.low)
    let b = UInt32(self)
    let (q, r) = a.quotientAndRemainder(dividingBy: b)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 540)
    // quotient and remainder are both guaranteed to be representable by
    // the precondition we enforced above and the definition of division.
    return (UInt16(truncatingIfNeeded: q), UInt16(truncatingIfNeeded: r))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 570)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 574)

  @_transparent
  public var byteSwapped: UInt16 {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 580)
    return UInt16(Builtin.int_bswap_Int16(_value))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 582)
  }

  // Implementation details

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 611)

  @inlinable
  @inline(__always)
  public func signum() -> UInt16 {
    let isPositive = UInt16(Builtin.zext_Int1_Int16(
      (self > (0 as UInt16))._value))
    return isPositive | (self &>> 15)
  }
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 621)

extension UInt16: Hashable {
  /// Hashes the essential components of this value by feeding them into the
  /// given hasher.
  ///
  /// - Parameter hasher: The hasher to use when combining the components
  ///   of this instance.
  @inlinable
  public func hash(into hasher: inout Hasher) {
    hasher._combine(UInt16(_value))
  }

  @inlinable
  public func _rawHashValue(seed: Int) -> Int {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 640)
    return Hasher._hash(
      seed: seed,
      bytes: UInt64(truncatingIfNeeded: UInt16(_value)),
      count: 2)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 645)
  }
}

@_unavailableInEmbedded
extension UInt16: _HasCustomAnyHashableRepresentation {
  // Not @inlinable
  public func _toCustomAnyHashable() -> AnyHashable? {
    return AnyHashable(_box: _IntegerAnyHashableBox(self))
  }
}

// FIXME(integers): this section here is to help the typechecker,
// as it seems to have problems with a pattern where the nonmutating operation
// is defined on a protocol in terms of a mutating one that is itself defined
// on concrete types.
extension UInt16 {

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func &(lhs: UInt16, rhs: UInt16) -> UInt16 {
    var lhs = lhs
    lhs &= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func |(lhs: UInt16, rhs: UInt16) -> UInt16 {
    var lhs = lhs
    lhs |= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func ^(lhs: UInt16, rhs: UInt16) -> UInt16 {
    var lhs = lhs
    lhs ^= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func &>>(lhs: UInt16, rhs: UInt16) -> UInt16 {
    var lhs = lhs
    lhs &>>= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func &<<(lhs: UInt16, rhs: UInt16) -> UInt16 {
    var lhs = lhs
    lhs &<<= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func +(lhs: UInt16, rhs: UInt16) -> UInt16 {
    var lhs = lhs
    lhs += rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func -(lhs: UInt16, rhs: UInt16) -> UInt16 {
    var lhs = lhs
    lhs -= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func *(lhs: UInt16, rhs: UInt16) -> UInt16 {
    var lhs = lhs
    lhs *= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func /(lhs: UInt16, rhs: UInt16) -> UInt16 {
    var lhs = lhs
    lhs /= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func %(lhs: UInt16, rhs: UInt16) -> UInt16 {
    var lhs = lhs
    lhs %= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 672)

  // IMPORTANT: The following four apparently unnecessary overloads of
  // comparison operations are necessary for literal comparands to be
  // inferred as the desired type.
  //
  // Absent these, an expression like `Int8.min != 1 << 7` would have
  // two candidates for `!=`: the heterogeneous generic operator defined
  // on BinaryInteger, and the homogeneous generic operator defined on
  // Equatable. The heterogeneous one is chosen because it is "more
  // specialized," which results in `1 << 7` being given the type `Int`
  // and the value 128, which compares not-equal to `Int8.min`.
  //
  // However, there is necessarily a homogeneous concrete `==` operator
  // because it is a customization point for Equatable, so the expression
  // `Int8.min == 1 << 7` types `1 << 7` as `Int8` with value -128, which
  // compares equal to `Int8.min`.
  //
  // This inconsistency can be resolved by ensuring that we have
  // concrete overloads of every comparison operation. It's still possible
  // to get literal expression comparands typed Int in generic contexts,
  // but there's also a pretty straightforward workaround (adding an
  // explicit type).
  @_transparent @export(implementation)
  public static func !=(lhs: UInt16, rhs: UInt16) -> Bool {
    return !(lhs == rhs)
  }

  @_transparent
  public static func <= (lhs: UInt16, rhs: UInt16) -> Bool {
    return !(rhs < lhs)
  }

  @_transparent
  public static func >= (lhs: UInt16, rhs: UInt16) -> Bool {
    return !(lhs < rhs)
  }

  @_transparent
  public static func > (lhs: UInt16, rhs: UInt16) -> Bool {
    return rhs < lhs
  }
}


extension UInt16: Sendable { }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 728)

//===--- end of FIXME(integers) -------------------------------------------===//

extension UInt16: ConvertibleToBytes, ConvertibleFromBytes {}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 76)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 84)
/// A 16-bit signed integer value
/// type.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 87)
@frozen
public struct Int16
  : FixedWidthInteger, SignedInteger,
    _ExpressibleByBuiltinIntegerLiteral {

  /// A type that represents an integer literal.
  public typealias IntegerLiteralType = Int16

  public var _value: Builtin.Int16

  @_transparent
  public init(_builtinIntegerLiteral x: Builtin.IntLiteral) {
    _value = Builtin.s_to_s_checked_trunc_IntLiteral_Int16(x).0
  }

  /// Creates a new instance with the same memory representation as the given
  /// value.
  ///
  /// This initializer does not perform any range or overflow checking. The
  /// resulting instance may not have the same numeric value as
  /// `bitPattern`---it is only guaranteed to use the same pattern of bits in
  /// its binary representation.
  ///
  /// - Parameter x: A value to use as the source of the new instance's binary
  ///   representation.
  @_transparent
  public init(bitPattern x: UInt16) {
    _value = x._value
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 125)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 133)
#if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 157)
  @available(SwiftStdlib 5.3, *)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Float16) {
    _precondition(source.isFinite,
      "Float16 value cannot be converted to Int16 because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -32800.0,
      "Float16 value cannot be converted to Int16 because the result would be less than Int16.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 32768.0,
      "Float16 value cannot be converted to Int16 because the result would be greater than Int16.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptosi_FPIEEE16_Int16(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 195)
  @available(SwiftStdlib 5.3, *)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Float16) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -32800.0 && source < 32768.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptosi_FPIEEE16_Int16(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 222)
#endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Float) {
    _precondition(source.isFinite,
      "Float value cannot be converted to Int16 because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -32769.0,
      "Float value cannot be converted to Int16 because the result would be less than Int16.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 32768.0,
      "Float value cannot be converted to Int16 because the result would be greater than Int16.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptosi_FPIEEE32_Int16(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Float) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -32769.0 && source < 32768.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptosi_FPIEEE32_Int16(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Double) {
    _precondition(source.isFinite,
      "Double value cannot be converted to Int16 because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -32769.0,
      "Double value cannot be converted to Int16 because the result would be less than Int16.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 32768.0,
      "Double value cannot be converted to Int16 because the result would be greater than Int16.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptosi_FPIEEE64_Int16(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Double) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -32769.0 && source < 32768.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptosi_FPIEEE64_Int16(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 131)
#if !(os(Windows) || os(Android) || ($Embedded && !os(Linux) && !os(anyAppleOS))) && (arch(i386) || arch(x86_64))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Float80) {
    _precondition(source.isFinite,
      "Float80 value cannot be converted to Int16 because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -32769.0,
      "Float80 value cannot be converted to Int16 because the result would be less than Int16.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 32768.0,
      "Float80 value cannot be converted to Int16 because the result would be greater than Int16.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptosi_FPIEEE80_Int16(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Float80) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -32769.0 && source < 32768.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptosi_FPIEEE80_Int16(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 222)
#endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 226)

  @_transparent
  public static func == (lhs: Int16, rhs: Int16) -> Bool {
    return Bool(Builtin.cmp_eq_Int16(lhs._value, rhs._value))
  }

  @_transparent
  public static func < (lhs: Int16, rhs: Int16) -> Bool {
    return Bool(Builtin.cmp_slt_Int16(lhs._value, rhs._value))
  }

// See corresponding definitions in the FixedWidthInteger extension.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func +=(lhs: inout Int16, rhs: Int16) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 260)
    let (result, overflow) =
      Builtin.sadd_with_overflow_Int16(
        lhs._value, rhs._value, true._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = Int16(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func -=(lhs: inout Int16, rhs: Int16) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 260)
    let (result, overflow) =
      Builtin.ssub_with_overflow_Int16(
        lhs._value, rhs._value, true._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = Int16(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func *=(lhs: inout Int16, rhs: Int16) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 260)
    let (result, overflow) =
      Builtin.smul_with_overflow_Int16(
        lhs._value, rhs._value, true._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = Int16(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func /=(lhs: inout Int16, rhs: Int16) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 242)
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(rhs == (0 as Int16)) {
      _preconditionFailure(
        "Division by zero")
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 249)
    if _slowPath(
      lhs == Int16.min && rhs == (-1 as Int16)
    ) {
      _preconditionFailure(
        "Division results in an overflow")
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 256)
    let (result, overflow) =
      (Builtin.sdiv_Int16(lhs._value, rhs._value),
      false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = Int16(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 269)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func addingReportingOverflow(
    _ other: Int16
  ) -> (partialValue: Int16, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 294)

    let (newStorage, overflow) =
      Builtin.sadd_with_overflow_Int16(
        self._value, other._value, false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: Int16(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func subtractingReportingOverflow(
    _ other: Int16
  ) -> (partialValue: Int16, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 294)

    let (newStorage, overflow) =
      Builtin.ssub_with_overflow_Int16(
        self._value, other._value, false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: Int16(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func multipliedReportingOverflow(
    by other: Int16
  ) -> (partialValue: Int16, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 294)

    let (newStorage, overflow) =
      Builtin.smul_with_overflow_Int16(
        self._value, other._value, false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: Int16(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func dividedReportingOverflow(
    by other: Int16
  ) -> (partialValue: Int16, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 277)
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(other == (0 as Int16)) {
      return (partialValue: self, overflow: true)
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 283)
    if _slowPath(self == Int16.min && other == (-1 as Int16)) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 285)
      return (partialValue: self, overflow: true)
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 288)

    let (newStorage, overflow) = (
      Builtin.sdiv_Int16(self._value, other._value),
      false._value)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: Int16(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func remainderReportingOverflow(
    dividingBy other: Int16
  ) -> (partialValue: Int16, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 277)
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(other == (0 as Int16)) {
      return (partialValue: self, overflow: true)
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 283)
    if _slowPath(self == Int16.min && other == (-1 as Int16)) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 285)
      return (partialValue: 0, overflow: true)
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 288)

    let (newStorage, overflow) = (
      Builtin.srem_Int16(self._value, other._value),
      false._value)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: Int16(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 305)

  @_transparent
  public static func %=(lhs: inout Int16, rhs: Int16) {
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(rhs == (0 as Int16)) {
      _preconditionFailure(
        "Division by zero in remainder operation")
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 315)
    if _slowPath(lhs == Int16.min && rhs == (-1 as Int16)) {
      _preconditionFailure(
        "Division results in an overflow in remainder operation")
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 320)

    let (newStorage, _) = (
      Builtin.srem_Int16(lhs._value, rhs._value),
      false._value)
    lhs = Int16(newStorage)
  }

  @_transparent
  public init(_ _value: Builtin.Int16) {
    self._value = _value
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 333)
  @_transparent
  public static func &=(lhs: inout Int16, rhs: Int16) {
    lhs = Int16(Builtin.and_Int16(lhs._value, rhs._value))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 333)
  @_transparent
  public static func |=(lhs: inout Int16, rhs: Int16) {
    lhs = Int16(Builtin.or_Int16(lhs._value, rhs._value))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 333)
  @_transparent
  public static func ^=(lhs: inout Int16, rhs: Int16) {
    lhs = Int16(Builtin.xor_Int16(lhs._value, rhs._value))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 338)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 340)

  @_transparent
  public static func &>>=(lhs: inout Int16, rhs: Int16) {
    let rhs_ = rhs & 15
    lhs = Int16(
      Builtin.ashr_Int16(lhs._value, rhs_._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 340)

  @_transparent
  public static func &<<=(lhs: inout Int16, rhs: Int16) {
    let rhs_ = rhs & 15
    lhs = Int16(
      Builtin.shl_Int16(lhs._value, rhs_._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 349)

  /// The number of bits used for the underlying binary representation of
  /// values of this type.
  ///
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 357)
  /// The bit width of a `Int16` instance is 16.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 359)
  @_transparent
  public static var bitWidth: Int { return 16 }

  @_transparent
  public var leadingZeroBitCount: Int {
    return Int(
      Int16(
        Builtin.int_ctlz_Int16(self._value, false._value)
      )._lowWord._value)
  }

  @_transparent
  public var trailingZeroBitCount: Int {
    return Int(
      Int16(
        Builtin.int_cttz_Int16(self._value, false._value)
      )._lowWord._value)
  }

  @_transparent
  public var nonzeroBitCount: Int {
    return Int(
      Int16(
        Builtin.int_ctpop_Int16(self._value)
      )._lowWord._value)
  }

  /// A type that represents the words of this integer.
  @frozen
  public struct Words: RandomAccessCollection, Sendable {
    public typealias Indices = Range<Int>
    public typealias SubSequence = Slice<Int16.Words>

    @usableFromInline
    internal var _value: Int16

    @inlinable
    public init(_ value: Int16) {
      self._value = value
    }

    @inlinable
    public var count: Int {
      return (16 + 64 - 1) / 64
    }

    @inlinable
    public var startIndex: Int { return 0 }

    @inlinable
    public var endIndex: Int { return count }

    @inlinable
    public var indices: Indices { return startIndex ..< endIndex }

    @_transparent
    public func index(after i: Int) -> Int { return i + 1 }

    @_transparent
    public func index(before i: Int) -> Int { return i - 1 }

    @inlinable
    public subscript(position: Int) -> UInt {
      get {
        _precondition(position >= 0, "Negative word index")
        _precondition(position < endIndex, "Word index out of range")
        let shift = UInt(position._value) &* 64
        _internalInvariant(shift < UInt(_value.bitWidth._value))
        return (_value &>> Int16(_truncatingBits: shift))._lowWord
      }
    }
  }

  /// A collection containing the words of this value's binary
  /// representation, in order from the least significant to most significant.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 435)
  ///
  /// Negative values are returned in two's complement representation,
  /// regardless of the type's underlying implementation.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 439)
  @_transparent
  public var words: Words {
    return Words(self)
  }

  @_transparent
  public // transparent
  var _lowWord: UInt {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 448)
    return UInt(
      Builtin.sextOrBitCast_Int16_Int64(_value)
    )
  }

  @_transparent
  public // transparent
  init(_truncatingBits bits: UInt) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 457)
    self.init(
      Builtin.truncOrBitCast_Int64_Int16(bits._value))
  }

  /// A type that can represent the absolute value of any possible value of
  /// this type.
  public typealias Magnitude = UInt16

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 466)
  @_transparent
  public var magnitude: UInt16 {
    let base = UInt16(_value)
    return self < (0 as Int16) ? ~base &+ 1 : base
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 472)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 483)
  @inlinable
  public func multipliedFullWidth(by other: Int16)
    -> (high: Int16, low: Int16.Magnitude) {
    // FIXME(integers): tests
    let lhs_ = Builtin.sext_Int16_Int32(self._value)
    let rhs_ = Builtin.sext_Int16_Int32(other._value)

    let res = Builtin.mul_Int32(lhs_, rhs_)
    let low = Int16.Magnitude(Builtin.truncOrBitCast_Int32_Int16(res))
    let shift = Builtin.zextOrBitCast_Int8_Int32(UInt8(16)._value)
    let shifted = Builtin.ashr_Int32(res, shift)
    let high = Int16(Builtin.truncOrBitCast_Int32_Int16(shifted))
    return (high: high, low: low)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 500)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 506)
  /// Returns a tuple containing the quotient and remainder of dividing the
  /// given value by this value.
  ///
  /// The resulting quotient must be representable within the bounds of the
  /// type. If the quotient of dividing `dividend` by this value is too large
  /// to represent in the type, a runtime error will occur.
  ///
  /// - Parameter dividend: A tuple containing the high and low parts of a
  ///   double-width integer. The `high` component of the value carries the
  ///   sign, if the type is signed.
  /// - Returns: A tuple containing the quotient and remainder of `dividend`
  ///   divided by this value.
  @inlinable
  public func dividingFullWidth(
    _ dividend: (high: Int16, low: Int16.Magnitude)
  ) -> (quotient: Int16, remainder: Int16) {
    _precondition(self != 0, "Division by zero")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 528)
    let a = Int32(dividend.high) &<< 16 |
            Int32(dividend.low)
    let b = Int32(self)
    let (q, r) = a.quotientAndRemainder(dividingBy: b)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 533)
    // remainder is guaranteed representable, but the quotient might not be
    // so we need to use a conversion that will check for us:
    guard let quotient = Int16(exactly: q) else {
      _preconditionFailure("Quotient is not representable")
    }
    return (quotient, Int16(truncatingIfNeeded: r))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 570)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 574)

  @_transparent
  public var byteSwapped: Int16 {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 580)
    return Int16(Builtin.int_bswap_Int16(_value))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 582)
  }

  // Implementation details

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 611)

  @inlinable
  @inline(__always)
  public func signum() -> Int16 {
    let isPositive = Int16(Builtin.zext_Int1_Int16(
      (self > (0 as Int16))._value))
    return isPositive | (self &>> 15)
  }
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 621)

extension Int16: Hashable {
  /// Hashes the essential components of this value by feeding them into the
  /// given hasher.
  ///
  /// - Parameter hasher: The hasher to use when combining the components
  ///   of this instance.
  @inlinable
  public func hash(into hasher: inout Hasher) {
    hasher._combine(UInt16(_value))
  }

  @inlinable
  public func _rawHashValue(seed: Int) -> Int {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 640)
    return Hasher._hash(
      seed: seed,
      bytes: UInt64(truncatingIfNeeded: UInt16(_value)),
      count: 2)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 645)
  }
}

@_unavailableInEmbedded
extension Int16: _HasCustomAnyHashableRepresentation {
  // Not @inlinable
  public func _toCustomAnyHashable() -> AnyHashable? {
    return AnyHashable(_box: _IntegerAnyHashableBox(self))
  }
}

// FIXME(integers): this section here is to help the typechecker,
// as it seems to have problems with a pattern where the nonmutating operation
// is defined on a protocol in terms of a mutating one that is itself defined
// on concrete types.
extension Int16 {

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func &(lhs: Int16, rhs: Int16) -> Int16 {
    var lhs = lhs
    lhs &= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func |(lhs: Int16, rhs: Int16) -> Int16 {
    var lhs = lhs
    lhs |= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func ^(lhs: Int16, rhs: Int16) -> Int16 {
    var lhs = lhs
    lhs ^= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func &>>(lhs: Int16, rhs: Int16) -> Int16 {
    var lhs = lhs
    lhs &>>= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func &<<(lhs: Int16, rhs: Int16) -> Int16 {
    var lhs = lhs
    lhs &<<= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func +(lhs: Int16, rhs: Int16) -> Int16 {
    var lhs = lhs
    lhs += rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func -(lhs: Int16, rhs: Int16) -> Int16 {
    var lhs = lhs
    lhs -= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func *(lhs: Int16, rhs: Int16) -> Int16 {
    var lhs = lhs
    lhs *= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func /(lhs: Int16, rhs: Int16) -> Int16 {
    var lhs = lhs
    lhs /= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func %(lhs: Int16, rhs: Int16) -> Int16 {
    var lhs = lhs
    lhs %= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 672)

  // IMPORTANT: The following four apparently unnecessary overloads of
  // comparison operations are necessary for literal comparands to be
  // inferred as the desired type.
  //
  // Absent these, an expression like `Int8.min != 1 << 7` would have
  // two candidates for `!=`: the heterogeneous generic operator defined
  // on BinaryInteger, and the homogeneous generic operator defined on
  // Equatable. The heterogeneous one is chosen because it is "more
  // specialized," which results in `1 << 7` being given the type `Int`
  // and the value 128, which compares not-equal to `Int8.min`.
  //
  // However, there is necessarily a homogeneous concrete `==` operator
  // because it is a customization point for Equatable, so the expression
  // `Int8.min == 1 << 7` types `1 << 7` as `Int8` with value -128, which
  // compares equal to `Int8.min`.
  //
  // This inconsistency can be resolved by ensuring that we have
  // concrete overloads of every comparison operation. It's still possible
  // to get literal expression comparands typed Int in generic contexts,
  // but there's also a pretty straightforward workaround (adding an
  // explicit type).
  @_transparent @export(implementation)
  public static func !=(lhs: Int16, rhs: Int16) -> Bool {
    return !(lhs == rhs)
  }

  @_transparent
  public static func <= (lhs: Int16, rhs: Int16) -> Bool {
    return !(rhs < lhs)
  }

  @_transparent
  public static func >= (lhs: Int16, rhs: Int16) -> Bool {
    return !(lhs < rhs)
  }

  @_transparent
  public static func > (lhs: Int16, rhs: Int16) -> Bool {
    return rhs < lhs
  }
}


extension Int16: Sendable { }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 719)
// TODO: Consider removing the underscore.
/// Returns the argument and specifies that the value is not negative.
/// It has only an effect if the argument is a load or call.
@_transparent
public func _assumeNonNegative(_ x: Int16) -> Int16 {
  _internalInvariant(x >= (0 as Int16))
  return Int16(Builtin.assumeNonNegative_Int16(x._value))
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 728)

//===--- end of FIXME(integers) -------------------------------------------===//

extension Int16: ConvertibleToBytes, ConvertibleFromBytes {}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 76)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 84)
/// A 32-bit unsigned integer value
/// type.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 87)
@frozen
public struct UInt32
  : FixedWidthInteger, UnsignedInteger,
    _ExpressibleByBuiltinIntegerLiteral {

  /// A type that represents an integer literal.
  public typealias IntegerLiteralType = UInt32

  public var _value: Builtin.Int32

  @_transparent
  public init(_builtinIntegerLiteral x: Builtin.IntLiteral) {
    _value = Builtin.s_to_u_checked_trunc_IntLiteral_Int32(x).0
  }

  /// Creates a new instance with the same memory representation as the given
  /// value.
  ///
  /// This initializer does not perform any range or overflow checking. The
  /// resulting instance may not have the same numeric value as
  /// `bitPattern`---it is only guaranteed to use the same pattern of bits in
  /// its binary representation.
  ///
  /// - Parameter x: A value to use as the source of the new instance's binary
  ///   representation.
  @_transparent
  public init(bitPattern x: Int32) {
    _value = x._value
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 125)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 133)
#if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 157)
  @available(SwiftStdlib 5.3, *)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Float16) {
    _precondition(source.isFinite,
      "Float16 value cannot be converted to UInt32 because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -1.0,
      "Float16 value cannot be converted to UInt32 because the result would be less than UInt32.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 170)
    // A Float16 value, if greater than -1 and finite, is always in-range for
    // 16-, 32-, and 64-bit unsigned integer types.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptoui_FPIEEE16_Int32(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 195)
  @available(SwiftStdlib 5.3, *)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Float16) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 207)
    // A Float16 value, if greater than -1 and finite, is always in-range for
    // 16-, 32-, and 64-bit unsigned integer types.
    guard source > -1.0 && source.isFinite else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptoui_FPIEEE16_Int32(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 222)
#endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Float) {
    _precondition(source.isFinite,
      "Float value cannot be converted to UInt32 because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -1.0,
      "Float value cannot be converted to UInt32 because the result would be less than UInt32.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 4294967296.0,
      "Float value cannot be converted to UInt32 because the result would be greater than UInt32.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptoui_FPIEEE32_Int32(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Float) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -1.0 && source < 4294967296.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptoui_FPIEEE32_Int32(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Double) {
    _precondition(source.isFinite,
      "Double value cannot be converted to UInt32 because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -1.0,
      "Double value cannot be converted to UInt32 because the result would be less than UInt32.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 4294967296.0,
      "Double value cannot be converted to UInt32 because the result would be greater than UInt32.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptoui_FPIEEE64_Int32(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Double) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -1.0 && source < 4294967296.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptoui_FPIEEE64_Int32(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 131)
#if !(os(Windows) || os(Android) || ($Embedded && !os(Linux) && !os(anyAppleOS))) && (arch(i386) || arch(x86_64))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Float80) {
    _precondition(source.isFinite,
      "Float80 value cannot be converted to UInt32 because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -1.0,
      "Float80 value cannot be converted to UInt32 because the result would be less than UInt32.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 4294967296.0,
      "Float80 value cannot be converted to UInt32 because the result would be greater than UInt32.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptoui_FPIEEE80_Int32(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Float80) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -1.0 && source < 4294967296.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptoui_FPIEEE80_Int32(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 222)
#endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 226)

  @_transparent
  public static func == (lhs: UInt32, rhs: UInt32) -> Bool {
    return Bool(Builtin.cmp_eq_Int32(lhs._value, rhs._value))
  }

  @_transparent
  public static func < (lhs: UInt32, rhs: UInt32) -> Bool {
    return Bool(Builtin.cmp_ult_Int32(lhs._value, rhs._value))
  }

// See corresponding definitions in the FixedWidthInteger extension.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func +=(lhs: inout UInt32, rhs: UInt32) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 260)
    let (result, overflow) =
      Builtin.uadd_with_overflow_Int32(
        lhs._value, rhs._value, true._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = UInt32(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func -=(lhs: inout UInt32, rhs: UInt32) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 260)
    let (result, overflow) =
      Builtin.usub_with_overflow_Int32(
        lhs._value, rhs._value, true._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = UInt32(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func *=(lhs: inout UInt32, rhs: UInt32) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 260)
    let (result, overflow) =
      Builtin.umul_with_overflow_Int32(
        lhs._value, rhs._value, true._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = UInt32(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func /=(lhs: inout UInt32, rhs: UInt32) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 242)
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(rhs == (0 as UInt32)) {
      _preconditionFailure(
        "Division by zero")
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 256)
    let (result, overflow) =
      (Builtin.udiv_Int32(lhs._value, rhs._value),
      false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = UInt32(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 269)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func addingReportingOverflow(
    _ other: UInt32
  ) -> (partialValue: UInt32, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 294)

    let (newStorage, overflow) =
      Builtin.uadd_with_overflow_Int32(
        self._value, other._value, false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: UInt32(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func subtractingReportingOverflow(
    _ other: UInt32
  ) -> (partialValue: UInt32, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 294)

    let (newStorage, overflow) =
      Builtin.usub_with_overflow_Int32(
        self._value, other._value, false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: UInt32(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func multipliedReportingOverflow(
    by other: UInt32
  ) -> (partialValue: UInt32, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 294)

    let (newStorage, overflow) =
      Builtin.umul_with_overflow_Int32(
        self._value, other._value, false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: UInt32(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func dividedReportingOverflow(
    by other: UInt32
  ) -> (partialValue: UInt32, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 277)
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(other == (0 as UInt32)) {
      return (partialValue: self, overflow: true)
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 288)

    let (newStorage, overflow) = (
      Builtin.udiv_Int32(self._value, other._value),
      false._value)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: UInt32(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func remainderReportingOverflow(
    dividingBy other: UInt32
  ) -> (partialValue: UInt32, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 277)
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(other == (0 as UInt32)) {
      return (partialValue: self, overflow: true)
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 288)

    let (newStorage, overflow) = (
      Builtin.urem_Int32(self._value, other._value),
      false._value)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: UInt32(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 305)

  @_transparent
  public static func %=(lhs: inout UInt32, rhs: UInt32) {
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(rhs == (0 as UInt32)) {
      _preconditionFailure(
        "Division by zero in remainder operation")
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 320)

    let (newStorage, _) = (
      Builtin.urem_Int32(lhs._value, rhs._value),
      false._value)
    lhs = UInt32(newStorage)
  }

  @_transparent
  public init(_ _value: Builtin.Int32) {
    self._value = _value
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 333)
  @_transparent
  public static func &=(lhs: inout UInt32, rhs: UInt32) {
    lhs = UInt32(Builtin.and_Int32(lhs._value, rhs._value))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 333)
  @_transparent
  public static func |=(lhs: inout UInt32, rhs: UInt32) {
    lhs = UInt32(Builtin.or_Int32(lhs._value, rhs._value))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 333)
  @_transparent
  public static func ^=(lhs: inout UInt32, rhs: UInt32) {
    lhs = UInt32(Builtin.xor_Int32(lhs._value, rhs._value))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 338)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 340)

  @_transparent
  public static func &>>=(lhs: inout UInt32, rhs: UInt32) {
    let rhs_ = rhs & 31
    lhs = UInt32(
      Builtin.lshr_Int32(lhs._value, rhs_._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 340)

  @_transparent
  public static func &<<=(lhs: inout UInt32, rhs: UInt32) {
    let rhs_ = rhs & 31
    lhs = UInt32(
      Builtin.shl_Int32(lhs._value, rhs_._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 349)

  /// The number of bits used for the underlying binary representation of
  /// values of this type.
  ///
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 357)
  /// The bit width of a `UInt32` instance is 32.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 359)
  @_transparent
  public static var bitWidth: Int { return 32 }

  @_transparent
  public var leadingZeroBitCount: Int {
    return Int(
      UInt32(
        Builtin.int_ctlz_Int32(self._value, false._value)
      )._lowWord._value)
  }

  @_transparent
  public var trailingZeroBitCount: Int {
    return Int(
      UInt32(
        Builtin.int_cttz_Int32(self._value, false._value)
      )._lowWord._value)
  }

  @_transparent
  public var nonzeroBitCount: Int {
    return Int(
      UInt32(
        Builtin.int_ctpop_Int32(self._value)
      )._lowWord._value)
  }

  /// A type that represents the words of this integer.
  @frozen
  public struct Words: RandomAccessCollection, Sendable {
    public typealias Indices = Range<Int>
    public typealias SubSequence = Slice<UInt32.Words>

    @usableFromInline
    internal var _value: UInt32

    @inlinable
    public init(_ value: UInt32) {
      self._value = value
    }

    @inlinable
    public var count: Int {
      return (32 + 64 - 1) / 64
    }

    @inlinable
    public var startIndex: Int { return 0 }

    @inlinable
    public var endIndex: Int { return count }

    @inlinable
    public var indices: Indices { return startIndex ..< endIndex }

    @_transparent
    public func index(after i: Int) -> Int { return i + 1 }

    @_transparent
    public func index(before i: Int) -> Int { return i - 1 }

    @inlinable
    public subscript(position: Int) -> UInt {
      get {
        _precondition(position >= 0, "Negative word index")
        _precondition(position < endIndex, "Word index out of range")
        let shift = UInt(position._value) &* 64
        _internalInvariant(shift < UInt(_value.bitWidth._value))
        return (_value &>> UInt32(_truncatingBits: shift))._lowWord
      }
    }
  }

  /// A collection containing the words of this value's binary
  /// representation, in order from the least significant to most significant.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 439)
  @_transparent
  public var words: Words {
    return Words(self)
  }

  @_transparent
  public // transparent
  var _lowWord: UInt {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 448)
    return UInt(
      Builtin.zextOrBitCast_Int32_Int64(_value)
    )
  }

  @_transparent
  public // transparent
  init(_truncatingBits bits: UInt) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 457)
    self.init(
      Builtin.truncOrBitCast_Int64_Int32(bits._value))
  }

  /// A type that can represent the absolute value of any possible value of
  /// this type.
  public typealias Magnitude = UInt32

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 472)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 483)
  @inlinable
  public func multipliedFullWidth(by other: UInt32)
    -> (high: UInt32, low: UInt32.Magnitude) {
    // FIXME(integers): tests
    let lhs_ = Builtin.zext_Int32_Int64(self._value)
    let rhs_ = Builtin.zext_Int32_Int64(other._value)

    let res = Builtin.mul_Int64(lhs_, rhs_)
    let low = UInt32.Magnitude(Builtin.truncOrBitCast_Int64_Int32(res))
    let shift = Builtin.zextOrBitCast_Int8_Int64(UInt8(32)._value)
    let shifted = Builtin.ashr_Int64(res, shift)
    let high = UInt32(Builtin.truncOrBitCast_Int64_Int32(shifted))
    return (high: high, low: low)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 500)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 506)
  /// Returns a tuple containing the quotient and remainder of dividing the
  /// given value by this value.
  ///
  /// The resulting quotient must be representable within the bounds of the
  /// type. If the quotient of dividing `dividend` by this value is too large
  /// to represent in the type, a runtime error will occur.
  ///
  /// - Parameter dividend: A tuple containing the high and low parts of a
  ///   double-width integer. The `high` component of the value carries the
  ///   sign, if the type is signed.
  /// - Returns: A tuple containing the quotient and remainder of `dividend`
  ///   divided by this value.
  @inlinable
  public func dividingFullWidth(
    _ dividend: (high: UInt32, low: UInt32.Magnitude)
  ) -> (quotient: UInt32, remainder: UInt32) {
    _precondition(self != 0, "Division by zero")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 524)
    _precondition(self > dividend.high, "Quotient is not representable")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 528)
    let a = UInt64(dividend.high) &<< 32 |
            UInt64(dividend.low)
    let b = UInt64(self)
    let (q, r) = a.quotientAndRemainder(dividingBy: b)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 540)
    // quotient and remainder are both guaranteed to be representable by
    // the precondition we enforced above and the definition of division.
    return (UInt32(truncatingIfNeeded: q), UInt32(truncatingIfNeeded: r))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 570)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 574)

  @_transparent
  public var byteSwapped: UInt32 {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 580)
    return UInt32(Builtin.int_bswap_Int32(_value))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 582)
  }

  // Implementation details

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 611)

  @inlinable
  @inline(__always)
  public func signum() -> UInt32 {
    let isPositive = UInt32(Builtin.zext_Int1_Int32(
      (self > (0 as UInt32))._value))
    return isPositive | (self &>> 31)
  }
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 621)

extension UInt32: Hashable {
  /// Hashes the essential components of this value by feeding them into the
  /// given hasher.
  ///
  /// - Parameter hasher: The hasher to use when combining the components
  ///   of this instance.
  @inlinable
  public func hash(into hasher: inout Hasher) {
    hasher._combine(UInt32(_value))
  }

  @inlinable
  public func _rawHashValue(seed: Int) -> Int {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 640)
    return Hasher._hash(
      seed: seed,
      bytes: UInt64(truncatingIfNeeded: UInt32(_value)),
      count: 4)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 645)
  }
}

@_unavailableInEmbedded
extension UInt32: _HasCustomAnyHashableRepresentation {
  // Not @inlinable
  public func _toCustomAnyHashable() -> AnyHashable? {
    return AnyHashable(_box: _IntegerAnyHashableBox(self))
  }
}

// FIXME(integers): this section here is to help the typechecker,
// as it seems to have problems with a pattern where the nonmutating operation
// is defined on a protocol in terms of a mutating one that is itself defined
// on concrete types.
extension UInt32 {

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func &(lhs: UInt32, rhs: UInt32) -> UInt32 {
    var lhs = lhs
    lhs &= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func |(lhs: UInt32, rhs: UInt32) -> UInt32 {
    var lhs = lhs
    lhs |= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func ^(lhs: UInt32, rhs: UInt32) -> UInt32 {
    var lhs = lhs
    lhs ^= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func &>>(lhs: UInt32, rhs: UInt32) -> UInt32 {
    var lhs = lhs
    lhs &>>= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func &<<(lhs: UInt32, rhs: UInt32) -> UInt32 {
    var lhs = lhs
    lhs &<<= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func +(lhs: UInt32, rhs: UInt32) -> UInt32 {
    var lhs = lhs
    lhs += rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func -(lhs: UInt32, rhs: UInt32) -> UInt32 {
    var lhs = lhs
    lhs -= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func *(lhs: UInt32, rhs: UInt32) -> UInt32 {
    var lhs = lhs
    lhs *= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func /(lhs: UInt32, rhs: UInt32) -> UInt32 {
    var lhs = lhs
    lhs /= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func %(lhs: UInt32, rhs: UInt32) -> UInt32 {
    var lhs = lhs
    lhs %= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 672)

  // IMPORTANT: The following four apparently unnecessary overloads of
  // comparison operations are necessary for literal comparands to be
  // inferred as the desired type.
  //
  // Absent these, an expression like `Int8.min != 1 << 7` would have
  // two candidates for `!=`: the heterogeneous generic operator defined
  // on BinaryInteger, and the homogeneous generic operator defined on
  // Equatable. The heterogeneous one is chosen because it is "more
  // specialized," which results in `1 << 7` being given the type `Int`
  // and the value 128, which compares not-equal to `Int8.min`.
  //
  // However, there is necessarily a homogeneous concrete `==` operator
  // because it is a customization point for Equatable, so the expression
  // `Int8.min == 1 << 7` types `1 << 7` as `Int8` with value -128, which
  // compares equal to `Int8.min`.
  //
  // This inconsistency can be resolved by ensuring that we have
  // concrete overloads of every comparison operation. It's still possible
  // to get literal expression comparands typed Int in generic contexts,
  // but there's also a pretty straightforward workaround (adding an
  // explicit type).
  @_transparent @export(implementation)
  public static func !=(lhs: UInt32, rhs: UInt32) -> Bool {
    return !(lhs == rhs)
  }

  @_transparent
  public static func <= (lhs: UInt32, rhs: UInt32) -> Bool {
    return !(rhs < lhs)
  }

  @_transparent
  public static func >= (lhs: UInt32, rhs: UInt32) -> Bool {
    return !(lhs < rhs)
  }

  @_transparent
  public static func > (lhs: UInt32, rhs: UInt32) -> Bool {
    return rhs < lhs
  }
}


extension UInt32: Sendable { }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 728)

//===--- end of FIXME(integers) -------------------------------------------===//

extension UInt32: ConvertibleToBytes, ConvertibleFromBytes {}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 76)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 84)
/// A 32-bit signed integer value
/// type.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 87)
@frozen
public struct Int32
  : FixedWidthInteger, SignedInteger,
    _ExpressibleByBuiltinIntegerLiteral {

  /// A type that represents an integer literal.
  public typealias IntegerLiteralType = Int32

  public var _value: Builtin.Int32

  @_transparent
  public init(_builtinIntegerLiteral x: Builtin.IntLiteral) {
    _value = Builtin.s_to_s_checked_trunc_IntLiteral_Int32(x).0
  }

  /// Creates a new instance with the same memory representation as the given
  /// value.
  ///
  /// This initializer does not perform any range or overflow checking. The
  /// resulting instance may not have the same numeric value as
  /// `bitPattern`---it is only guaranteed to use the same pattern of bits in
  /// its binary representation.
  ///
  /// - Parameter x: A value to use as the source of the new instance's binary
  ///   representation.
  @_transparent
  public init(bitPattern x: UInt32) {
    _value = x._value
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 119)
  @available(*, unavailable,
    message: "Please use Int32(bitPattern: UInt32) in combination with Float.bitPattern property.")
  public init(bitPattern x: Float) {
    Builtin.unreachable()
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 125)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 133)
#if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 157)
  @available(SwiftStdlib 5.3, *)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Float16) {
    _precondition(source.isFinite,
      "Float16 value cannot be converted to Int32 because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 164)
    // A Float16 value, if finite, is always in-range for 32- and 64-bit signed
    // integer types.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptosi_FPIEEE16_Int32(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 195)
  @available(SwiftStdlib 5.3, *)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Float16) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 203)
    // A Float16 value, if finite, is always in-range for 32- and 64-bit signed
    // integer types.
    guard source.isFinite else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptosi_FPIEEE16_Int32(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 222)
#endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Float) {
    _precondition(source.isFinite,
      "Float value cannot be converted to Int32 because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -2147483904.0,
      "Float value cannot be converted to Int32 because the result would be less than Int32.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 2147483648.0,
      "Float value cannot be converted to Int32 because the result would be greater than Int32.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptosi_FPIEEE32_Int32(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Float) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -2147483904.0 && source < 2147483648.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptosi_FPIEEE32_Int32(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Double) {
    _precondition(source.isFinite,
      "Double value cannot be converted to Int32 because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -2147483649.0,
      "Double value cannot be converted to Int32 because the result would be less than Int32.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 2147483648.0,
      "Double value cannot be converted to Int32 because the result would be greater than Int32.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptosi_FPIEEE64_Int32(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Double) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -2147483649.0 && source < 2147483648.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptosi_FPIEEE64_Int32(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 131)
#if !(os(Windows) || os(Android) || ($Embedded && !os(Linux) && !os(anyAppleOS))) && (arch(i386) || arch(x86_64))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Float80) {
    _precondition(source.isFinite,
      "Float80 value cannot be converted to Int32 because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -2147483649.0,
      "Float80 value cannot be converted to Int32 because the result would be less than Int32.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 2147483648.0,
      "Float80 value cannot be converted to Int32 because the result would be greater than Int32.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptosi_FPIEEE80_Int32(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Float80) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -2147483649.0 && source < 2147483648.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptosi_FPIEEE80_Int32(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 222)
#endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 226)

  @_transparent
  public static func == (lhs: Int32, rhs: Int32) -> Bool {
    return Bool(Builtin.cmp_eq_Int32(lhs._value, rhs._value))
  }

  @_transparent
  public static func < (lhs: Int32, rhs: Int32) -> Bool {
    return Bool(Builtin.cmp_slt_Int32(lhs._value, rhs._value))
  }

// See corresponding definitions in the FixedWidthInteger extension.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func +=(lhs: inout Int32, rhs: Int32) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 260)
    let (result, overflow) =
      Builtin.sadd_with_overflow_Int32(
        lhs._value, rhs._value, true._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = Int32(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func -=(lhs: inout Int32, rhs: Int32) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 260)
    let (result, overflow) =
      Builtin.ssub_with_overflow_Int32(
        lhs._value, rhs._value, true._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = Int32(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func *=(lhs: inout Int32, rhs: Int32) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 260)
    let (result, overflow) =
      Builtin.smul_with_overflow_Int32(
        lhs._value, rhs._value, true._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = Int32(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func /=(lhs: inout Int32, rhs: Int32) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 242)
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(rhs == (0 as Int32)) {
      _preconditionFailure(
        "Division by zero")
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 249)
    if _slowPath(
      lhs == Int32.min && rhs == (-1 as Int32)
    ) {
      _preconditionFailure(
        "Division results in an overflow")
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 256)
    let (result, overflow) =
      (Builtin.sdiv_Int32(lhs._value, rhs._value),
      false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = Int32(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 269)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func addingReportingOverflow(
    _ other: Int32
  ) -> (partialValue: Int32, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 294)

    let (newStorage, overflow) =
      Builtin.sadd_with_overflow_Int32(
        self._value, other._value, false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: Int32(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func subtractingReportingOverflow(
    _ other: Int32
  ) -> (partialValue: Int32, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 294)

    let (newStorage, overflow) =
      Builtin.ssub_with_overflow_Int32(
        self._value, other._value, false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: Int32(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func multipliedReportingOverflow(
    by other: Int32
  ) -> (partialValue: Int32, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 294)

    let (newStorage, overflow) =
      Builtin.smul_with_overflow_Int32(
        self._value, other._value, false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: Int32(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func dividedReportingOverflow(
    by other: Int32
  ) -> (partialValue: Int32, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 277)
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(other == (0 as Int32)) {
      return (partialValue: self, overflow: true)
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 283)
    if _slowPath(self == Int32.min && other == (-1 as Int32)) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 285)
      return (partialValue: self, overflow: true)
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 288)

    let (newStorage, overflow) = (
      Builtin.sdiv_Int32(self._value, other._value),
      false._value)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: Int32(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func remainderReportingOverflow(
    dividingBy other: Int32
  ) -> (partialValue: Int32, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 277)
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(other == (0 as Int32)) {
      return (partialValue: self, overflow: true)
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 283)
    if _slowPath(self == Int32.min && other == (-1 as Int32)) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 285)
      return (partialValue: 0, overflow: true)
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 288)

    let (newStorage, overflow) = (
      Builtin.srem_Int32(self._value, other._value),
      false._value)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: Int32(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 305)

  @_transparent
  public static func %=(lhs: inout Int32, rhs: Int32) {
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(rhs == (0 as Int32)) {
      _preconditionFailure(
        "Division by zero in remainder operation")
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 315)
    if _slowPath(lhs == Int32.min && rhs == (-1 as Int32)) {
      _preconditionFailure(
        "Division results in an overflow in remainder operation")
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 320)

    let (newStorage, _) = (
      Builtin.srem_Int32(lhs._value, rhs._value),
      false._value)
    lhs = Int32(newStorage)
  }

  @_transparent
  public init(_ _value: Builtin.Int32) {
    self._value = _value
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 333)
  @_transparent
  public static func &=(lhs: inout Int32, rhs: Int32) {
    lhs = Int32(Builtin.and_Int32(lhs._value, rhs._value))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 333)
  @_transparent
  public static func |=(lhs: inout Int32, rhs: Int32) {
    lhs = Int32(Builtin.or_Int32(lhs._value, rhs._value))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 333)
  @_transparent
  public static func ^=(lhs: inout Int32, rhs: Int32) {
    lhs = Int32(Builtin.xor_Int32(lhs._value, rhs._value))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 338)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 340)

  @_transparent
  public static func &>>=(lhs: inout Int32, rhs: Int32) {
    let rhs_ = rhs & 31
    lhs = Int32(
      Builtin.ashr_Int32(lhs._value, rhs_._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 340)

  @_transparent
  public static func &<<=(lhs: inout Int32, rhs: Int32) {
    let rhs_ = rhs & 31
    lhs = Int32(
      Builtin.shl_Int32(lhs._value, rhs_._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 349)

  /// The number of bits used for the underlying binary representation of
  /// values of this type.
  ///
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 357)
  /// The bit width of a `Int32` instance is 32.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 359)
  @_transparent
  public static var bitWidth: Int { return 32 }

  @_transparent
  public var leadingZeroBitCount: Int {
    return Int(
      Int32(
        Builtin.int_ctlz_Int32(self._value, false._value)
      )._lowWord._value)
  }

  @_transparent
  public var trailingZeroBitCount: Int {
    return Int(
      Int32(
        Builtin.int_cttz_Int32(self._value, false._value)
      )._lowWord._value)
  }

  @_transparent
  public var nonzeroBitCount: Int {
    return Int(
      Int32(
        Builtin.int_ctpop_Int32(self._value)
      )._lowWord._value)
  }

  /// A type that represents the words of this integer.
  @frozen
  public struct Words: RandomAccessCollection, Sendable {
    public typealias Indices = Range<Int>
    public typealias SubSequence = Slice<Int32.Words>

    @usableFromInline
    internal var _value: Int32

    @inlinable
    public init(_ value: Int32) {
      self._value = value
    }

    @inlinable
    public var count: Int {
      return (32 + 64 - 1) / 64
    }

    @inlinable
    public var startIndex: Int { return 0 }

    @inlinable
    public var endIndex: Int { return count }

    @inlinable
    public var indices: Indices { return startIndex ..< endIndex }

    @_transparent
    public func index(after i: Int) -> Int { return i + 1 }

    @_transparent
    public func index(before i: Int) -> Int { return i - 1 }

    @inlinable
    public subscript(position: Int) -> UInt {
      get {
        _precondition(position >= 0, "Negative word index")
        _precondition(position < endIndex, "Word index out of range")
        let shift = UInt(position._value) &* 64
        _internalInvariant(shift < UInt(_value.bitWidth._value))
        return (_value &>> Int32(_truncatingBits: shift))._lowWord
      }
    }
  }

  /// A collection containing the words of this value's binary
  /// representation, in order from the least significant to most significant.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 435)
  ///
  /// Negative values are returned in two's complement representation,
  /// regardless of the type's underlying implementation.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 439)
  @_transparent
  public var words: Words {
    return Words(self)
  }

  @_transparent
  public // transparent
  var _lowWord: UInt {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 448)
    return UInt(
      Builtin.sextOrBitCast_Int32_Int64(_value)
    )
  }

  @_transparent
  public // transparent
  init(_truncatingBits bits: UInt) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 457)
    self.init(
      Builtin.truncOrBitCast_Int64_Int32(bits._value))
  }

  /// A type that can represent the absolute value of any possible value of
  /// this type.
  public typealias Magnitude = UInt32

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 466)
  @_transparent
  public var magnitude: UInt32 {
    let base = UInt32(_value)
    return self < (0 as Int32) ? ~base &+ 1 : base
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 472)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 483)
  @inlinable
  public func multipliedFullWidth(by other: Int32)
    -> (high: Int32, low: Int32.Magnitude) {
    // FIXME(integers): tests
    let lhs_ = Builtin.sext_Int32_Int64(self._value)
    let rhs_ = Builtin.sext_Int32_Int64(other._value)

    let res = Builtin.mul_Int64(lhs_, rhs_)
    let low = Int32.Magnitude(Builtin.truncOrBitCast_Int64_Int32(res))
    let shift = Builtin.zextOrBitCast_Int8_Int64(UInt8(32)._value)
    let shifted = Builtin.ashr_Int64(res, shift)
    let high = Int32(Builtin.truncOrBitCast_Int64_Int32(shifted))
    return (high: high, low: low)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 500)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 506)
  /// Returns a tuple containing the quotient and remainder of dividing the
  /// given value by this value.
  ///
  /// The resulting quotient must be representable within the bounds of the
  /// type. If the quotient of dividing `dividend` by this value is too large
  /// to represent in the type, a runtime error will occur.
  ///
  /// - Parameter dividend: A tuple containing the high and low parts of a
  ///   double-width integer. The `high` component of the value carries the
  ///   sign, if the type is signed.
  /// - Returns: A tuple containing the quotient and remainder of `dividend`
  ///   divided by this value.
  @inlinable
  public func dividingFullWidth(
    _ dividend: (high: Int32, low: Int32.Magnitude)
  ) -> (quotient: Int32, remainder: Int32) {
    _precondition(self != 0, "Division by zero")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 528)
    let a = Int64(dividend.high) &<< 32 |
            Int64(dividend.low)
    let b = Int64(self)
    let (q, r) = a.quotientAndRemainder(dividingBy: b)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 533)
    // remainder is guaranteed representable, but the quotient might not be
    // so we need to use a conversion that will check for us:
    guard let quotient = Int32(exactly: q) else {
      _preconditionFailure("Quotient is not representable")
    }
    return (quotient, Int32(truncatingIfNeeded: r))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 570)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 574)

  @_transparent
  public var byteSwapped: Int32 {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 580)
    return Int32(Builtin.int_bswap_Int32(_value))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 582)
  }

  // Implementation details

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 611)

  @inlinable
  @inline(__always)
  public func signum() -> Int32 {
    let isPositive = Int32(Builtin.zext_Int1_Int32(
      (self > (0 as Int32))._value))
    return isPositive | (self &>> 31)
  }
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 621)

extension Int32: Hashable {
  /// Hashes the essential components of this value by feeding them into the
  /// given hasher.
  ///
  /// - Parameter hasher: The hasher to use when combining the components
  ///   of this instance.
  @inlinable
  public func hash(into hasher: inout Hasher) {
    hasher._combine(UInt32(_value))
  }

  @inlinable
  public func _rawHashValue(seed: Int) -> Int {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 640)
    return Hasher._hash(
      seed: seed,
      bytes: UInt64(truncatingIfNeeded: UInt32(_value)),
      count: 4)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 645)
  }
}

@_unavailableInEmbedded
extension Int32: _HasCustomAnyHashableRepresentation {
  // Not @inlinable
  public func _toCustomAnyHashable() -> AnyHashable? {
    return AnyHashable(_box: _IntegerAnyHashableBox(self))
  }
}

// FIXME(integers): this section here is to help the typechecker,
// as it seems to have problems with a pattern where the nonmutating operation
// is defined on a protocol in terms of a mutating one that is itself defined
// on concrete types.
extension Int32 {

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func &(lhs: Int32, rhs: Int32) -> Int32 {
    var lhs = lhs
    lhs &= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func |(lhs: Int32, rhs: Int32) -> Int32 {
    var lhs = lhs
    lhs |= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func ^(lhs: Int32, rhs: Int32) -> Int32 {
    var lhs = lhs
    lhs ^= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func &>>(lhs: Int32, rhs: Int32) -> Int32 {
    var lhs = lhs
    lhs &>>= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func &<<(lhs: Int32, rhs: Int32) -> Int32 {
    var lhs = lhs
    lhs &<<= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func +(lhs: Int32, rhs: Int32) -> Int32 {
    var lhs = lhs
    lhs += rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func -(lhs: Int32, rhs: Int32) -> Int32 {
    var lhs = lhs
    lhs -= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func *(lhs: Int32, rhs: Int32) -> Int32 {
    var lhs = lhs
    lhs *= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func /(lhs: Int32, rhs: Int32) -> Int32 {
    var lhs = lhs
    lhs /= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func %(lhs: Int32, rhs: Int32) -> Int32 {
    var lhs = lhs
    lhs %= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 672)

  // IMPORTANT: The following four apparently unnecessary overloads of
  // comparison operations are necessary for literal comparands to be
  // inferred as the desired type.
  //
  // Absent these, an expression like `Int8.min != 1 << 7` would have
  // two candidates for `!=`: the heterogeneous generic operator defined
  // on BinaryInteger, and the homogeneous generic operator defined on
  // Equatable. The heterogeneous one is chosen because it is "more
  // specialized," which results in `1 << 7` being given the type `Int`
  // and the value 128, which compares not-equal to `Int8.min`.
  //
  // However, there is necessarily a homogeneous concrete `==` operator
  // because it is a customization point for Equatable, so the expression
  // `Int8.min == 1 << 7` types `1 << 7` as `Int8` with value -128, which
  // compares equal to `Int8.min`.
  //
  // This inconsistency can be resolved by ensuring that we have
  // concrete overloads of every comparison operation. It's still possible
  // to get literal expression comparands typed Int in generic contexts,
  // but there's also a pretty straightforward workaround (adding an
  // explicit type).
  @_transparent @export(implementation)
  public static func !=(lhs: Int32, rhs: Int32) -> Bool {
    return !(lhs == rhs)
  }

  @_transparent
  public static func <= (lhs: Int32, rhs: Int32) -> Bool {
    return !(rhs < lhs)
  }

  @_transparent
  public static func >= (lhs: Int32, rhs: Int32) -> Bool {
    return !(lhs < rhs)
  }

  @_transparent
  public static func > (lhs: Int32, rhs: Int32) -> Bool {
    return rhs < lhs
  }
}


extension Int32: Sendable { }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 719)
// TODO: Consider removing the underscore.
/// Returns the argument and specifies that the value is not negative.
/// It has only an effect if the argument is a load or call.
@_transparent
public func _assumeNonNegative(_ x: Int32) -> Int32 {
  _internalInvariant(x >= (0 as Int32))
  return Int32(Builtin.assumeNonNegative_Int32(x._value))
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 728)

//===--- end of FIXME(integers) -------------------------------------------===//

extension Int32: ConvertibleToBytes, ConvertibleFromBytes {}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 76)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 84)
/// A 64-bit unsigned integer value
/// type.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 87)
@frozen
public struct UInt64
  : FixedWidthInteger, UnsignedInteger,
    _ExpressibleByBuiltinIntegerLiteral {

  /// A type that represents an integer literal.
  public typealias IntegerLiteralType = UInt64

  public var _value: Builtin.Int64

  @_transparent
  public init(_builtinIntegerLiteral x: Builtin.IntLiteral) {
    _value = Builtin.s_to_u_checked_trunc_IntLiteral_Int64(x).0
  }

  /// Creates a new instance with the same memory representation as the given
  /// value.
  ///
  /// This initializer does not perform any range or overflow checking. The
  /// resulting instance may not have the same numeric value as
  /// `bitPattern`---it is only guaranteed to use the same pattern of bits in
  /// its binary representation.
  ///
  /// - Parameter x: A value to use as the source of the new instance's binary
  ///   representation.
  @_transparent
  public init(bitPattern x: Int64) {
    _value = x._value
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 125)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 133)
#if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 157)
  @available(SwiftStdlib 5.3, *)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Float16) {
    _precondition(source.isFinite,
      "Float16 value cannot be converted to UInt64 because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -1.0,
      "Float16 value cannot be converted to UInt64 because the result would be less than UInt64.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 170)
    // A Float16 value, if greater than -1 and finite, is always in-range for
    // 16-, 32-, and 64-bit unsigned integer types.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptoui_FPIEEE16_Int64(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 195)
  @available(SwiftStdlib 5.3, *)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Float16) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 207)
    // A Float16 value, if greater than -1 and finite, is always in-range for
    // 16-, 32-, and 64-bit unsigned integer types.
    guard source > -1.0 && source.isFinite else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptoui_FPIEEE16_Int64(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 222)
#endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Float) {
    _precondition(source.isFinite,
      "Float value cannot be converted to UInt64 because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -1.0,
      "Float value cannot be converted to UInt64 because the result would be less than UInt64.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 18446744073709551616.0,
      "Float value cannot be converted to UInt64 because the result would be greater than UInt64.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptoui_FPIEEE32_Int64(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Float) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -1.0 && source < 18446744073709551616.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptoui_FPIEEE32_Int64(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Double) {
    _precondition(source.isFinite,
      "Double value cannot be converted to UInt64 because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -1.0,
      "Double value cannot be converted to UInt64 because the result would be less than UInt64.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 18446744073709551616.0,
      "Double value cannot be converted to UInt64 because the result would be greater than UInt64.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptoui_FPIEEE64_Int64(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Double) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -1.0 && source < 18446744073709551616.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptoui_FPIEEE64_Int64(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 131)
#if !(os(Windows) || os(Android) || ($Embedded && !os(Linux) && !os(anyAppleOS))) && (arch(i386) || arch(x86_64))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Float80) {
    _precondition(source.isFinite,
      "Float80 value cannot be converted to UInt64 because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -1.0,
      "Float80 value cannot be converted to UInt64 because the result would be less than UInt64.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 18446744073709551616.0,
      "Float80 value cannot be converted to UInt64 because the result would be greater than UInt64.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptoui_FPIEEE80_Int64(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Float80) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -1.0 && source < 18446744073709551616.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptoui_FPIEEE80_Int64(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 222)
#endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 226)

  @_transparent
  public static func == (lhs: UInt64, rhs: UInt64) -> Bool {
    return Bool(Builtin.cmp_eq_Int64(lhs._value, rhs._value))
  }

  @_transparent
  public static func < (lhs: UInt64, rhs: UInt64) -> Bool {
    return Bool(Builtin.cmp_ult_Int64(lhs._value, rhs._value))
  }

// See corresponding definitions in the FixedWidthInteger extension.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func +=(lhs: inout UInt64, rhs: UInt64) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 260)
    let (result, overflow) =
      Builtin.uadd_with_overflow_Int64(
        lhs._value, rhs._value, true._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = UInt64(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func -=(lhs: inout UInt64, rhs: UInt64) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 260)
    let (result, overflow) =
      Builtin.usub_with_overflow_Int64(
        lhs._value, rhs._value, true._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = UInt64(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func *=(lhs: inout UInt64, rhs: UInt64) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 260)
    let (result, overflow) =
      Builtin.umul_with_overflow_Int64(
        lhs._value, rhs._value, true._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = UInt64(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func /=(lhs: inout UInt64, rhs: UInt64) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 242)
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(rhs == (0 as UInt64)) {
      _preconditionFailure(
        "Division by zero")
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 256)
    let (result, overflow) =
      (Builtin.udiv_Int64(lhs._value, rhs._value),
      false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = UInt64(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 269)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func addingReportingOverflow(
    _ other: UInt64
  ) -> (partialValue: UInt64, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 294)

    let (newStorage, overflow) =
      Builtin.uadd_with_overflow_Int64(
        self._value, other._value, false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: UInt64(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func subtractingReportingOverflow(
    _ other: UInt64
  ) -> (partialValue: UInt64, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 294)

    let (newStorage, overflow) =
      Builtin.usub_with_overflow_Int64(
        self._value, other._value, false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: UInt64(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func multipliedReportingOverflow(
    by other: UInt64
  ) -> (partialValue: UInt64, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 294)

    let (newStorage, overflow) =
      Builtin.umul_with_overflow_Int64(
        self._value, other._value, false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: UInt64(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func dividedReportingOverflow(
    by other: UInt64
  ) -> (partialValue: UInt64, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 277)
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(other == (0 as UInt64)) {
      return (partialValue: self, overflow: true)
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 288)

    let (newStorage, overflow) = (
      Builtin.udiv_Int64(self._value, other._value),
      false._value)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: UInt64(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func remainderReportingOverflow(
    dividingBy other: UInt64
  ) -> (partialValue: UInt64, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 277)
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(other == (0 as UInt64)) {
      return (partialValue: self, overflow: true)
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 288)

    let (newStorage, overflow) = (
      Builtin.urem_Int64(self._value, other._value),
      false._value)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: UInt64(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 305)

  @_transparent
  public static func %=(lhs: inout UInt64, rhs: UInt64) {
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(rhs == (0 as UInt64)) {
      _preconditionFailure(
        "Division by zero in remainder operation")
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 320)

    let (newStorage, _) = (
      Builtin.urem_Int64(lhs._value, rhs._value),
      false._value)
    lhs = UInt64(newStorage)
  }

  @_transparent
  public init(_ _value: Builtin.Int64) {
    self._value = _value
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 333)
  @_transparent
  public static func &=(lhs: inout UInt64, rhs: UInt64) {
    lhs = UInt64(Builtin.and_Int64(lhs._value, rhs._value))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 333)
  @_transparent
  public static func |=(lhs: inout UInt64, rhs: UInt64) {
    lhs = UInt64(Builtin.or_Int64(lhs._value, rhs._value))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 333)
  @_transparent
  public static func ^=(lhs: inout UInt64, rhs: UInt64) {
    lhs = UInt64(Builtin.xor_Int64(lhs._value, rhs._value))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 338)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 340)

  @_transparent
  public static func &>>=(lhs: inout UInt64, rhs: UInt64) {
    let rhs_ = rhs & 63
    lhs = UInt64(
      Builtin.lshr_Int64(lhs._value, rhs_._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 340)

  @_transparent
  public static func &<<=(lhs: inout UInt64, rhs: UInt64) {
    let rhs_ = rhs & 63
    lhs = UInt64(
      Builtin.shl_Int64(lhs._value, rhs_._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 349)

  /// The number of bits used for the underlying binary representation of
  /// values of this type.
  ///
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 357)
  /// The bit width of a `UInt64` instance is 64.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 359)
  @_transparent
  public static var bitWidth: Int { return 64 }

  @_transparent
  public var leadingZeroBitCount: Int {
    return Int(
      UInt64(
        Builtin.int_ctlz_Int64(self._value, false._value)
      )._lowWord._value)
  }

  @_transparent
  public var trailingZeroBitCount: Int {
    return Int(
      UInt64(
        Builtin.int_cttz_Int64(self._value, false._value)
      )._lowWord._value)
  }

  @_transparent
  public var nonzeroBitCount: Int {
    return Int(
      UInt64(
        Builtin.int_ctpop_Int64(self._value)
      )._lowWord._value)
  }

  /// A type that represents the words of this integer.
  @frozen
  public struct Words: RandomAccessCollection, Sendable {
    public typealias Indices = Range<Int>
    public typealias SubSequence = Slice<UInt64.Words>

    @usableFromInline
    internal var _value: UInt64

    @inlinable
    public init(_ value: UInt64) {
      self._value = value
    }

    @inlinable
    public var count: Int {
      return (64 + 64 - 1) / 64
    }

    @inlinable
    public var startIndex: Int { return 0 }

    @inlinable
    public var endIndex: Int { return count }

    @inlinable
    public var indices: Indices { return startIndex ..< endIndex }

    @_transparent
    public func index(after i: Int) -> Int { return i + 1 }

    @_transparent
    public func index(before i: Int) -> Int { return i - 1 }

    @inlinable
    public subscript(position: Int) -> UInt {
      get {
        _precondition(position >= 0, "Negative word index")
        _precondition(position < endIndex, "Word index out of range")
        let shift = UInt(position._value) &* 64
        _internalInvariant(shift < UInt(_value.bitWidth._value))
        return (_value &>> UInt64(_truncatingBits: shift))._lowWord
      }
    }
  }

  /// A collection containing the words of this value's binary
  /// representation, in order from the least significant to most significant.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 439)
  @_transparent
  public var words: Words {
    return Words(self)
  }

  @_transparent
  public // transparent
  var _lowWord: UInt {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 448)
    return UInt(
      Builtin.zextOrBitCast_Int64_Int64(_value)
    )
  }

  @_transparent
  public // transparent
  init(_truncatingBits bits: UInt) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 457)
    self.init(
      Builtin.truncOrBitCast_Int64_Int64(bits._value))
  }

  /// A type that can represent the absolute value of any possible value of
  /// this type.
  public typealias Magnitude = UInt64

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 472)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 475)
  #if _pointerBitWidth(_64) || arch(arm64_32)
  //  On 32b architectures we fall back on the generic implementation,
  //  because LLVM doesn't know how to codegen the 128b multiply we use.
  //
  //  Note that arm64_32 is a 64b architecture for the purposes of this
  //  check, because we have a 64x64 -> 128 multiply there (the actual
  //  ISA is AArch64).
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 483)
  @inlinable
  public func multipliedFullWidth(by other: UInt64)
    -> (high: UInt64, low: UInt64.Magnitude) {
    // FIXME(integers): tests
    let lhs_ = Builtin.zext_Int64_Int128(self._value)
    let rhs_ = Builtin.zext_Int64_Int128(other._value)

    let res = Builtin.mul_Int128(lhs_, rhs_)
    let low = UInt64.Magnitude(Builtin.truncOrBitCast_Int128_Int64(res))
    let shift = Builtin.zextOrBitCast_Int8_Int128(UInt8(64)._value)
    let shifted = Builtin.ashr_Int128(res, shift)
    let high = UInt64(Builtin.truncOrBitCast_Int128_Int64(shifted))
    return (high: high, low: low)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 498)
  #endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 500)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 502)
  #if _pointerBitWidth(_64) || arch(arm64_32)
  //  On 32b architectures we fall back on the generic implementation,
  //  because LLVM doesn't know how to codegen the 128b divide we use.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 506)
  /// Returns a tuple containing the quotient and remainder of dividing the
  /// given value by this value.
  ///
  /// The resulting quotient must be representable within the bounds of the
  /// type. If the quotient of dividing `dividend` by this value is too large
  /// to represent in the type, a runtime error will occur.
  ///
  /// - Parameter dividend: A tuple containing the high and low parts of a
  ///   double-width integer. The `high` component of the value carries the
  ///   sign, if the type is signed.
  /// - Returns: A tuple containing the quotient and remainder of `dividend`
  ///   divided by this value.
  @inlinable
  public func dividingFullWidth(
    _ dividend: (high: UInt64, low: UInt64.Magnitude)
  ) -> (quotient: UInt64, remainder: UInt64) {
    _precondition(self != 0, "Division by zero")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 524)
    _precondition(self > dividend.high, "Quotient is not representable")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 545)
    let lhsHigh = Builtin.zext_Int64_Int128(dividend.high._value)
    let shift = Builtin.zextOrBitCast_Int8_Int128(UInt8(64)._value)
    let lhsHighShifted = Builtin.shl_Int128(lhsHigh, shift)
    let lhsLow = Builtin.zext_Int64_Int128(dividend.low._value)
    let a = Builtin.or_Int128(lhsHighShifted, lhsLow)
    let b = Builtin.zext_Int64_Int128(self._value)
    
    let q = Builtin.udiv_Int128(a, b)
    let r = Builtin.urem_Int128(a, b)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 562)
    // quotient and remainder are both guaranteed to be representable by
    // the precondition we enforced above and the definition of division.
    let quotient = Builtin.truncOrBitCast_Int128_Int64(q)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 566)
    let remainder = Builtin.truncOrBitCast_Int128_Int64(r)

    return (quotient: Self(quotient), remainder: Self(remainder))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 570)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 572)
  #endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 574)

  @_transparent
  public var byteSwapped: UInt64 {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 580)
    return UInt64(Builtin.int_bswap_Int64(_value))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 582)
  }

  // Implementation details

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 611)

  @inlinable
  @inline(__always)
  public func signum() -> UInt64 {
    let isPositive = UInt64(Builtin.zext_Int1_Int64(
      (self > (0 as UInt64))._value))
    return isPositive | (self &>> 63)
  }
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 621)

extension UInt64: Hashable {
  /// Hashes the essential components of this value by feeding them into the
  /// given hasher.
  ///
  /// - Parameter hasher: The hasher to use when combining the components
  ///   of this instance.
  @inlinable
  public func hash(into hasher: inout Hasher) {
    hasher._combine(UInt64(_value))
  }

  @inlinable
  public func _rawHashValue(seed: Int) -> Int {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 636)
    return Hasher._hash(seed: seed, UInt64(_value))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 645)
  }
}

@_unavailableInEmbedded
extension UInt64: _HasCustomAnyHashableRepresentation {
  // Not @inlinable
  public func _toCustomAnyHashable() -> AnyHashable? {
    return AnyHashable(_box: _IntegerAnyHashableBox(self))
  }
}

// FIXME(integers): this section here is to help the typechecker,
// as it seems to have problems with a pattern where the nonmutating operation
// is defined on a protocol in terms of a mutating one that is itself defined
// on concrete types.
extension UInt64 {

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func &(lhs: UInt64, rhs: UInt64) -> UInt64 {
    var lhs = lhs
    lhs &= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func |(lhs: UInt64, rhs: UInt64) -> UInt64 {
    var lhs = lhs
    lhs |= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func ^(lhs: UInt64, rhs: UInt64) -> UInt64 {
    var lhs = lhs
    lhs ^= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func &>>(lhs: UInt64, rhs: UInt64) -> UInt64 {
    var lhs = lhs
    lhs &>>= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func &<<(lhs: UInt64, rhs: UInt64) -> UInt64 {
    var lhs = lhs
    lhs &<<= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func +(lhs: UInt64, rhs: UInt64) -> UInt64 {
    var lhs = lhs
    lhs += rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func -(lhs: UInt64, rhs: UInt64) -> UInt64 {
    var lhs = lhs
    lhs -= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func *(lhs: UInt64, rhs: UInt64) -> UInt64 {
    var lhs = lhs
    lhs *= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func /(lhs: UInt64, rhs: UInt64) -> UInt64 {
    var lhs = lhs
    lhs /= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func %(lhs: UInt64, rhs: UInt64) -> UInt64 {
    var lhs = lhs
    lhs %= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 672)

  // IMPORTANT: The following four apparently unnecessary overloads of
  // comparison operations are necessary for literal comparands to be
  // inferred as the desired type.
  //
  // Absent these, an expression like `Int8.min != 1 << 7` would have
  // two candidates for `!=`: the heterogeneous generic operator defined
  // on BinaryInteger, and the homogeneous generic operator defined on
  // Equatable. The heterogeneous one is chosen because it is "more
  // specialized," which results in `1 << 7` being given the type `Int`
  // and the value 128, which compares not-equal to `Int8.min`.
  //
  // However, there is necessarily a homogeneous concrete `==` operator
  // because it is a customization point for Equatable, so the expression
  // `Int8.min == 1 << 7` types `1 << 7` as `Int8` with value -128, which
  // compares equal to `Int8.min`.
  //
  // This inconsistency can be resolved by ensuring that we have
  // concrete overloads of every comparison operation. It's still possible
  // to get literal expression comparands typed Int in generic contexts,
  // but there's also a pretty straightforward workaround (adding an
  // explicit type).
  @_transparent @export(implementation)
  public static func !=(lhs: UInt64, rhs: UInt64) -> Bool {
    return !(lhs == rhs)
  }

  @_transparent
  public static func <= (lhs: UInt64, rhs: UInt64) -> Bool {
    return !(rhs < lhs)
  }

  @_transparent
  public static func >= (lhs: UInt64, rhs: UInt64) -> Bool {
    return !(lhs < rhs)
  }

  @_transparent
  public static func > (lhs: UInt64, rhs: UInt64) -> Bool {
    return rhs < lhs
  }
}


extension UInt64: Sendable { }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 728)

//===--- end of FIXME(integers) -------------------------------------------===//

extension UInt64: ConvertibleToBytes, ConvertibleFromBytes {}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 76)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 84)
/// A 64-bit signed integer value
/// type.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 87)
@frozen
public struct Int64
  : FixedWidthInteger, SignedInteger,
    _ExpressibleByBuiltinIntegerLiteral {

  /// A type that represents an integer literal.
  public typealias IntegerLiteralType = Int64

  public var _value: Builtin.Int64

  @_transparent
  public init(_builtinIntegerLiteral x: Builtin.IntLiteral) {
    _value = Builtin.s_to_s_checked_trunc_IntLiteral_Int64(x).0
  }

  /// Creates a new instance with the same memory representation as the given
  /// value.
  ///
  /// This initializer does not perform any range or overflow checking. The
  /// resulting instance may not have the same numeric value as
  /// `bitPattern`---it is only guaranteed to use the same pattern of bits in
  /// its binary representation.
  ///
  /// - Parameter x: A value to use as the source of the new instance's binary
  ///   representation.
  @_transparent
  public init(bitPattern x: UInt64) {
    _value = x._value
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 119)
  @available(*, unavailable,
    message: "Please use Int64(bitPattern: UInt64) in combination with Double.bitPattern property.")
  public init(bitPattern x: Double) {
    Builtin.unreachable()
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 125)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 133)
#if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 157)
  @available(SwiftStdlib 5.3, *)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Float16) {
    _precondition(source.isFinite,
      "Float16 value cannot be converted to Int64 because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 164)
    // A Float16 value, if finite, is always in-range for 32- and 64-bit signed
    // integer types.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptosi_FPIEEE16_Int64(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 195)
  @available(SwiftStdlib 5.3, *)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Float16) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 203)
    // A Float16 value, if finite, is always in-range for 32- and 64-bit signed
    // integer types.
    guard source.isFinite else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptosi_FPIEEE16_Int64(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 222)
#endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Float) {
    _precondition(source.isFinite,
      "Float value cannot be converted to Int64 because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -9223373136366403584.0,
      "Float value cannot be converted to Int64 because the result would be less than Int64.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 9223372036854775808.0,
      "Float value cannot be converted to Int64 because the result would be greater than Int64.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptosi_FPIEEE32_Int64(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Float) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -9223373136366403584.0 && source < 9223372036854775808.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptosi_FPIEEE32_Int64(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Double) {
    _precondition(source.isFinite,
      "Double value cannot be converted to Int64 because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -9223372036854777856.0,
      "Double value cannot be converted to Int64 because the result would be less than Int64.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 9223372036854775808.0,
      "Double value cannot be converted to Int64 because the result would be greater than Int64.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptosi_FPIEEE64_Int64(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Double) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -9223372036854777856.0 && source < 9223372036854775808.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptosi_FPIEEE64_Int64(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 131)
#if !(os(Windows) || os(Android) || ($Embedded && !os(Linux) && !os(anyAppleOS))) && (arch(i386) || arch(x86_64))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Float80) {
    _precondition(source.isFinite,
      "Float80 value cannot be converted to Int64 because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -9223372036854775809.0,
      "Float80 value cannot be converted to Int64 because the result would be less than Int64.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 9223372036854775808.0,
      "Float80 value cannot be converted to Int64 because the result would be greater than Int64.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptosi_FPIEEE80_Int64(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Float80) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -9223372036854775809.0 && source < 9223372036854775808.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptosi_FPIEEE80_Int64(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 222)
#endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 226)

  @_transparent
  public static func == (lhs: Int64, rhs: Int64) -> Bool {
    return Bool(Builtin.cmp_eq_Int64(lhs._value, rhs._value))
  }

  @_transparent
  public static func < (lhs: Int64, rhs: Int64) -> Bool {
    return Bool(Builtin.cmp_slt_Int64(lhs._value, rhs._value))
  }

// See corresponding definitions in the FixedWidthInteger extension.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func +=(lhs: inout Int64, rhs: Int64) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 260)
    let (result, overflow) =
      Builtin.sadd_with_overflow_Int64(
        lhs._value, rhs._value, true._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = Int64(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func -=(lhs: inout Int64, rhs: Int64) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 260)
    let (result, overflow) =
      Builtin.ssub_with_overflow_Int64(
        lhs._value, rhs._value, true._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = Int64(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func *=(lhs: inout Int64, rhs: Int64) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 260)
    let (result, overflow) =
      Builtin.smul_with_overflow_Int64(
        lhs._value, rhs._value, true._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = Int64(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func /=(lhs: inout Int64, rhs: Int64) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 242)
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(rhs == (0 as Int64)) {
      _preconditionFailure(
        "Division by zero")
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 249)
    if _slowPath(
      lhs == Int64.min && rhs == (-1 as Int64)
    ) {
      _preconditionFailure(
        "Division results in an overflow")
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 256)
    let (result, overflow) =
      (Builtin.sdiv_Int64(lhs._value, rhs._value),
      false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = Int64(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 269)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func addingReportingOverflow(
    _ other: Int64
  ) -> (partialValue: Int64, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 294)

    let (newStorage, overflow) =
      Builtin.sadd_with_overflow_Int64(
        self._value, other._value, false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: Int64(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func subtractingReportingOverflow(
    _ other: Int64
  ) -> (partialValue: Int64, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 294)

    let (newStorage, overflow) =
      Builtin.ssub_with_overflow_Int64(
        self._value, other._value, false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: Int64(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func multipliedReportingOverflow(
    by other: Int64
  ) -> (partialValue: Int64, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 294)

    let (newStorage, overflow) =
      Builtin.smul_with_overflow_Int64(
        self._value, other._value, false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: Int64(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func dividedReportingOverflow(
    by other: Int64
  ) -> (partialValue: Int64, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 277)
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(other == (0 as Int64)) {
      return (partialValue: self, overflow: true)
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 283)
    if _slowPath(self == Int64.min && other == (-1 as Int64)) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 285)
      return (partialValue: self, overflow: true)
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 288)

    let (newStorage, overflow) = (
      Builtin.sdiv_Int64(self._value, other._value),
      false._value)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: Int64(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func remainderReportingOverflow(
    dividingBy other: Int64
  ) -> (partialValue: Int64, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 277)
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(other == (0 as Int64)) {
      return (partialValue: self, overflow: true)
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 283)
    if _slowPath(self == Int64.min && other == (-1 as Int64)) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 285)
      return (partialValue: 0, overflow: true)
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 288)

    let (newStorage, overflow) = (
      Builtin.srem_Int64(self._value, other._value),
      false._value)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: Int64(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 305)

  @_transparent
  public static func %=(lhs: inout Int64, rhs: Int64) {
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(rhs == (0 as Int64)) {
      _preconditionFailure(
        "Division by zero in remainder operation")
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 315)
    if _slowPath(lhs == Int64.min && rhs == (-1 as Int64)) {
      _preconditionFailure(
        "Division results in an overflow in remainder operation")
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 320)

    let (newStorage, _) = (
      Builtin.srem_Int64(lhs._value, rhs._value),
      false._value)
    lhs = Int64(newStorage)
  }

  @_transparent
  public init(_ _value: Builtin.Int64) {
    self._value = _value
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 333)
  @_transparent
  public static func &=(lhs: inout Int64, rhs: Int64) {
    lhs = Int64(Builtin.and_Int64(lhs._value, rhs._value))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 333)
  @_transparent
  public static func |=(lhs: inout Int64, rhs: Int64) {
    lhs = Int64(Builtin.or_Int64(lhs._value, rhs._value))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 333)
  @_transparent
  public static func ^=(lhs: inout Int64, rhs: Int64) {
    lhs = Int64(Builtin.xor_Int64(lhs._value, rhs._value))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 338)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 340)

  @_transparent
  public static func &>>=(lhs: inout Int64, rhs: Int64) {
    let rhs_ = rhs & 63
    lhs = Int64(
      Builtin.ashr_Int64(lhs._value, rhs_._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 340)

  @_transparent
  public static func &<<=(lhs: inout Int64, rhs: Int64) {
    let rhs_ = rhs & 63
    lhs = Int64(
      Builtin.shl_Int64(lhs._value, rhs_._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 349)

  /// The number of bits used for the underlying binary representation of
  /// values of this type.
  ///
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 357)
  /// The bit width of a `Int64` instance is 64.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 359)
  @_transparent
  public static var bitWidth: Int { return 64 }

  @_transparent
  public var leadingZeroBitCount: Int {
    return Int(
      Int64(
        Builtin.int_ctlz_Int64(self._value, false._value)
      )._lowWord._value)
  }

  @_transparent
  public var trailingZeroBitCount: Int {
    return Int(
      Int64(
        Builtin.int_cttz_Int64(self._value, false._value)
      )._lowWord._value)
  }

  @_transparent
  public var nonzeroBitCount: Int {
    return Int(
      Int64(
        Builtin.int_ctpop_Int64(self._value)
      )._lowWord._value)
  }

  /// A type that represents the words of this integer.
  @frozen
  public struct Words: RandomAccessCollection, Sendable {
    public typealias Indices = Range<Int>
    public typealias SubSequence = Slice<Int64.Words>

    @usableFromInline
    internal var _value: Int64

    @inlinable
    public init(_ value: Int64) {
      self._value = value
    }

    @inlinable
    public var count: Int {
      return (64 + 64 - 1) / 64
    }

    @inlinable
    public var startIndex: Int { return 0 }

    @inlinable
    public var endIndex: Int { return count }

    @inlinable
    public var indices: Indices { return startIndex ..< endIndex }

    @_transparent
    public func index(after i: Int) -> Int { return i + 1 }

    @_transparent
    public func index(before i: Int) -> Int { return i - 1 }

    @inlinable
    public subscript(position: Int) -> UInt {
      get {
        _precondition(position >= 0, "Negative word index")
        _precondition(position < endIndex, "Word index out of range")
        let shift = UInt(position._value) &* 64
        _internalInvariant(shift < UInt(_value.bitWidth._value))
        return (_value &>> Int64(_truncatingBits: shift))._lowWord
      }
    }
  }

  /// A collection containing the words of this value's binary
  /// representation, in order from the least significant to most significant.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 435)
  ///
  /// Negative values are returned in two's complement representation,
  /// regardless of the type's underlying implementation.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 439)
  @_transparent
  public var words: Words {
    return Words(self)
  }

  @_transparent
  public // transparent
  var _lowWord: UInt {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 448)
    return UInt(
      Builtin.sextOrBitCast_Int64_Int64(_value)
    )
  }

  @_transparent
  public // transparent
  init(_truncatingBits bits: UInt) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 457)
    self.init(
      Builtin.truncOrBitCast_Int64_Int64(bits._value))
  }

  /// A type that can represent the absolute value of any possible value of
  /// this type.
  public typealias Magnitude = UInt64

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 466)
  @_transparent
  public var magnitude: UInt64 {
    let base = UInt64(_value)
    return self < (0 as Int64) ? ~base &+ 1 : base
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 472)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 475)
  #if _pointerBitWidth(_64) || arch(arm64_32)
  //  On 32b architectures we fall back on the generic implementation,
  //  because LLVM doesn't know how to codegen the 128b multiply we use.
  //
  //  Note that arm64_32 is a 64b architecture for the purposes of this
  //  check, because we have a 64x64 -> 128 multiply there (the actual
  //  ISA is AArch64).
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 483)
  @inlinable
  public func multipliedFullWidth(by other: Int64)
    -> (high: Int64, low: Int64.Magnitude) {
    // FIXME(integers): tests
    let lhs_ = Builtin.sext_Int64_Int128(self._value)
    let rhs_ = Builtin.sext_Int64_Int128(other._value)

    let res = Builtin.mul_Int128(lhs_, rhs_)
    let low = Int64.Magnitude(Builtin.truncOrBitCast_Int128_Int64(res))
    let shift = Builtin.zextOrBitCast_Int8_Int128(UInt8(64)._value)
    let shifted = Builtin.ashr_Int128(res, shift)
    let high = Int64(Builtin.truncOrBitCast_Int128_Int64(shifted))
    return (high: high, low: low)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 498)
  #endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 500)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 502)
  #if _pointerBitWidth(_64) || arch(arm64_32)
  //  On 32b architectures we fall back on the generic implementation,
  //  because LLVM doesn't know how to codegen the 128b divide we use.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 506)
  /// Returns a tuple containing the quotient and remainder of dividing the
  /// given value by this value.
  ///
  /// The resulting quotient must be representable within the bounds of the
  /// type. If the quotient of dividing `dividend` by this value is too large
  /// to represent in the type, a runtime error will occur.
  ///
  /// - Parameter dividend: A tuple containing the high and low parts of a
  ///   double-width integer. The `high` component of the value carries the
  ///   sign, if the type is signed.
  /// - Returns: A tuple containing the quotient and remainder of `dividend`
  ///   divided by this value.
  @inlinable
  public func dividingFullWidth(
    _ dividend: (high: Int64, low: Int64.Magnitude)
  ) -> (quotient: Int64, remainder: Int64) {
    _precondition(self != 0, "Division by zero")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 545)
    let lhsHigh = Builtin.sext_Int64_Int128(dividend.high._value)
    let shift = Builtin.zextOrBitCast_Int8_Int128(UInt8(64)._value)
    let lhsHighShifted = Builtin.shl_Int128(lhsHigh, shift)
    let lhsLow = Builtin.zext_Int64_Int128(dividend.low._value)
    let a = Builtin.or_Int128(lhsHighShifted, lhsLow)
    let b = Builtin.sext_Int64_Int128(self._value)
    
    let q = Builtin.sdiv_Int128(a, b)
    let r = Builtin.srem_Int128(a, b)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 556)
    // remainder is guaranteed representable, but the quotient might not be
    // so we need to check that the conversion succeeds:
    let (quotient, overflow) =
      Builtin.s_to_s_checked_trunc_Int128_Int64(q)
    _precondition(!Bool(overflow), "Quotient is not representable")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 566)
    let remainder = Builtin.truncOrBitCast_Int128_Int64(r)

    return (quotient: Self(quotient), remainder: Self(remainder))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 570)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 572)
  #endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 574)

  @_transparent
  public var byteSwapped: Int64 {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 580)
    return Int64(Builtin.int_bswap_Int64(_value))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 582)
  }

  // Implementation details

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 611)

  @inlinable
  @inline(__always)
  public func signum() -> Int64 {
    let isPositive = Int64(Builtin.zext_Int1_Int64(
      (self > (0 as Int64))._value))
    return isPositive | (self &>> 63)
  }
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 621)

extension Int64: Hashable {
  /// Hashes the essential components of this value by feeding them into the
  /// given hasher.
  ///
  /// - Parameter hasher: The hasher to use when combining the components
  ///   of this instance.
  @inlinable
  public func hash(into hasher: inout Hasher) {
    hasher._combine(UInt64(_value))
  }

  @inlinable
  public func _rawHashValue(seed: Int) -> Int {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 636)
    return Hasher._hash(seed: seed, UInt64(_value))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 645)
  }
}

@_unavailableInEmbedded
extension Int64: _HasCustomAnyHashableRepresentation {
  // Not @inlinable
  public func _toCustomAnyHashable() -> AnyHashable? {
    return AnyHashable(_box: _IntegerAnyHashableBox(self))
  }
}

// FIXME(integers): this section here is to help the typechecker,
// as it seems to have problems with a pattern where the nonmutating operation
// is defined on a protocol in terms of a mutating one that is itself defined
// on concrete types.
extension Int64 {

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func &(lhs: Int64, rhs: Int64) -> Int64 {
    var lhs = lhs
    lhs &= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func |(lhs: Int64, rhs: Int64) -> Int64 {
    var lhs = lhs
    lhs |= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func ^(lhs: Int64, rhs: Int64) -> Int64 {
    var lhs = lhs
    lhs ^= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func &>>(lhs: Int64, rhs: Int64) -> Int64 {
    var lhs = lhs
    lhs &>>= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func &<<(lhs: Int64, rhs: Int64) -> Int64 {
    var lhs = lhs
    lhs &<<= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func +(lhs: Int64, rhs: Int64) -> Int64 {
    var lhs = lhs
    lhs += rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func -(lhs: Int64, rhs: Int64) -> Int64 {
    var lhs = lhs
    lhs -= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func *(lhs: Int64, rhs: Int64) -> Int64 {
    var lhs = lhs
    lhs *= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func /(lhs: Int64, rhs: Int64) -> Int64 {
    var lhs = lhs
    lhs /= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func %(lhs: Int64, rhs: Int64) -> Int64 {
    var lhs = lhs
    lhs %= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 672)

  // IMPORTANT: The following four apparently unnecessary overloads of
  // comparison operations are necessary for literal comparands to be
  // inferred as the desired type.
  //
  // Absent these, an expression like `Int8.min != 1 << 7` would have
  // two candidates for `!=`: the heterogeneous generic operator defined
  // on BinaryInteger, and the homogeneous generic operator defined on
  // Equatable. The heterogeneous one is chosen because it is "more
  // specialized," which results in `1 << 7` being given the type `Int`
  // and the value 128, which compares not-equal to `Int8.min`.
  //
  // However, there is necessarily a homogeneous concrete `==` operator
  // because it is a customization point for Equatable, so the expression
  // `Int8.min == 1 << 7` types `1 << 7` as `Int8` with value -128, which
  // compares equal to `Int8.min`.
  //
  // This inconsistency can be resolved by ensuring that we have
  // concrete overloads of every comparison operation. It's still possible
  // to get literal expression comparands typed Int in generic contexts,
  // but there's also a pretty straightforward workaround (adding an
  // explicit type).
  @_transparent @export(implementation)
  public static func !=(lhs: Int64, rhs: Int64) -> Bool {
    return !(lhs == rhs)
  }

  @_transparent
  public static func <= (lhs: Int64, rhs: Int64) -> Bool {
    return !(rhs < lhs)
  }

  @_transparent
  public static func >= (lhs: Int64, rhs: Int64) -> Bool {
    return !(lhs < rhs)
  }

  @_transparent
  public static func > (lhs: Int64, rhs: Int64) -> Bool {
    return rhs < lhs
  }
}


extension Int64: Sendable { }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 719)
// TODO: Consider removing the underscore.
/// Returns the argument and specifies that the value is not negative.
/// It has only an effect if the argument is a load or call.
@_transparent
public func _assumeNonNegative(_ x: Int64) -> Int64 {
  _internalInvariant(x >= (0 as Int64))
  return Int64(Builtin.assumeNonNegative_Int64(x._value))
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 728)

//===--- end of FIXME(integers) -------------------------------------------===//

extension Int64: ConvertibleToBytes, ConvertibleFromBytes {}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 76)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 79)
/// An unsigned integer value type.
///
/// On 32-bit platforms, `UInt` is the same size as `UInt32`, and
/// on 64-bit platforms, `UInt` is the same size as `UInt64`.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 87)
@frozen
public struct UInt
  : FixedWidthInteger, UnsignedInteger,
    _ExpressibleByBuiltinIntegerLiteral {

  /// A type that represents an integer literal.
  public typealias IntegerLiteralType = UInt

  public var _value: Builtin.Int64

  @_transparent
  public init(_builtinIntegerLiteral x: Builtin.IntLiteral) {
    _value = Builtin.s_to_u_checked_trunc_IntLiteral_Int64(x).0
  }

  /// Creates a new instance with the same memory representation as the given
  /// value.
  ///
  /// This initializer does not perform any range or overflow checking. The
  /// resulting instance may not have the same numeric value as
  /// `bitPattern`---it is only guaranteed to use the same pattern of bits in
  /// its binary representation.
  ///
  /// - Parameter x: A value to use as the source of the new instance's binary
  ///   representation.
  @_transparent
  public init(bitPattern x: Int) {
    _value = x._value
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 125)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 133)
#if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 157)
  @available(SwiftStdlib 5.3, *)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Float16) {
    _precondition(source.isFinite,
      "Float16 value cannot be converted to UInt because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -1.0,
      "Float16 value cannot be converted to UInt because the result would be less than UInt.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 170)
    // A Float16 value, if greater than -1 and finite, is always in-range for
    // 16-, 32-, and 64-bit unsigned integer types.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptoui_FPIEEE16_Int64(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 195)
  @available(SwiftStdlib 5.3, *)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Float16) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 207)
    // A Float16 value, if greater than -1 and finite, is always in-range for
    // 16-, 32-, and 64-bit unsigned integer types.
    guard source > -1.0 && source.isFinite else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptoui_FPIEEE16_Int64(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 222)
#endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Float) {
    _precondition(source.isFinite,
      "Float value cannot be converted to UInt because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -1.0,
      "Float value cannot be converted to UInt because the result would be less than UInt.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 18446744073709551616.0,
      "Float value cannot be converted to UInt because the result would be greater than UInt.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptoui_FPIEEE32_Int64(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Float) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -1.0 && source < 18446744073709551616.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptoui_FPIEEE32_Int64(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Double) {
    _precondition(source.isFinite,
      "Double value cannot be converted to UInt because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -1.0,
      "Double value cannot be converted to UInt because the result would be less than UInt.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 18446744073709551616.0,
      "Double value cannot be converted to UInt because the result would be greater than UInt.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptoui_FPIEEE64_Int64(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Double) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -1.0 && source < 18446744073709551616.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptoui_FPIEEE64_Int64(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 131)
#if !(os(Windows) || os(Android) || ($Embedded && !os(Linux) && !os(anyAppleOS))) && (arch(i386) || arch(x86_64))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Float80) {
    _precondition(source.isFinite,
      "Float80 value cannot be converted to UInt because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -1.0,
      "Float80 value cannot be converted to UInt because the result would be less than UInt.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 18446744073709551616.0,
      "Float80 value cannot be converted to UInt because the result would be greater than UInt.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptoui_FPIEEE80_Int64(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Float80) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -1.0 && source < 18446744073709551616.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptoui_FPIEEE80_Int64(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 222)
#endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 226)

  @_transparent
  public static func == (lhs: UInt, rhs: UInt) -> Bool {
    return Bool(Builtin.cmp_eq_Int64(lhs._value, rhs._value))
  }

  @_transparent
  public static func < (lhs: UInt, rhs: UInt) -> Bool {
    return Bool(Builtin.cmp_ult_Int64(lhs._value, rhs._value))
  }

// See corresponding definitions in the FixedWidthInteger extension.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func +=(lhs: inout UInt, rhs: UInt) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 260)
    let (result, overflow) =
      Builtin.uadd_with_overflow_Int64(
        lhs._value, rhs._value, true._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = UInt(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func -=(lhs: inout UInt, rhs: UInt) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 260)
    let (result, overflow) =
      Builtin.usub_with_overflow_Int64(
        lhs._value, rhs._value, true._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = UInt(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func *=(lhs: inout UInt, rhs: UInt) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 260)
    let (result, overflow) =
      Builtin.umul_with_overflow_Int64(
        lhs._value, rhs._value, true._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = UInt(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func /=(lhs: inout UInt, rhs: UInt) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 242)
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(rhs == (0 as UInt)) {
      _preconditionFailure(
        "Division by zero")
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 256)
    let (result, overflow) =
      (Builtin.udiv_Int64(lhs._value, rhs._value),
      false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = UInt(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 269)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func addingReportingOverflow(
    _ other: UInt
  ) -> (partialValue: UInt, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 294)

    let (newStorage, overflow) =
      Builtin.uadd_with_overflow_Int64(
        self._value, other._value, false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: UInt(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func subtractingReportingOverflow(
    _ other: UInt
  ) -> (partialValue: UInt, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 294)

    let (newStorage, overflow) =
      Builtin.usub_with_overflow_Int64(
        self._value, other._value, false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: UInt(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func multipliedReportingOverflow(
    by other: UInt
  ) -> (partialValue: UInt, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 294)

    let (newStorage, overflow) =
      Builtin.umul_with_overflow_Int64(
        self._value, other._value, false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: UInt(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func dividedReportingOverflow(
    by other: UInt
  ) -> (partialValue: UInt, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 277)
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(other == (0 as UInt)) {
      return (partialValue: self, overflow: true)
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 288)

    let (newStorage, overflow) = (
      Builtin.udiv_Int64(self._value, other._value),
      false._value)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: UInt(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func remainderReportingOverflow(
    dividingBy other: UInt
  ) -> (partialValue: UInt, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 277)
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(other == (0 as UInt)) {
      return (partialValue: self, overflow: true)
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 288)

    let (newStorage, overflow) = (
      Builtin.urem_Int64(self._value, other._value),
      false._value)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: UInt(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 305)

  @_transparent
  public static func %=(lhs: inout UInt, rhs: UInt) {
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(rhs == (0 as UInt)) {
      _preconditionFailure(
        "Division by zero in remainder operation")
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 320)

    let (newStorage, _) = (
      Builtin.urem_Int64(lhs._value, rhs._value),
      false._value)
    lhs = UInt(newStorage)
  }

  @_transparent
  public init(_ _value: Builtin.Int64) {
    self._value = _value
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 333)
  @_transparent
  public static func &=(lhs: inout UInt, rhs: UInt) {
    lhs = UInt(Builtin.and_Int64(lhs._value, rhs._value))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 333)
  @_transparent
  public static func |=(lhs: inout UInt, rhs: UInt) {
    lhs = UInt(Builtin.or_Int64(lhs._value, rhs._value))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 333)
  @_transparent
  public static func ^=(lhs: inout UInt, rhs: UInt) {
    lhs = UInt(Builtin.xor_Int64(lhs._value, rhs._value))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 338)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 340)

  @_transparent
  public static func &>>=(lhs: inout UInt, rhs: UInt) {
    let rhs_ = rhs & 63
    lhs = UInt(
      Builtin.lshr_Int64(lhs._value, rhs_._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 340)

  @_transparent
  public static func &<<=(lhs: inout UInt, rhs: UInt) {
    let rhs_ = rhs & 63
    lhs = UInt(
      Builtin.shl_Int64(lhs._value, rhs_._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 349)

  /// The number of bits used for the underlying binary representation of
  /// values of this type.
  ///
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 354)
  /// The bit width of a `UInt` instance is 32 on 32-bit
  /// platforms and 64 on 64-bit platforms.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 359)
  @_transparent
  public static var bitWidth: Int { return 64 }

  @_transparent
  public var leadingZeroBitCount: Int {
    return Int(
      UInt(
        Builtin.int_ctlz_Int64(self._value, false._value)
      )._lowWord._value)
  }

  @_transparent
  public var trailingZeroBitCount: Int {
    return Int(
      UInt(
        Builtin.int_cttz_Int64(self._value, false._value)
      )._lowWord._value)
  }

  @_transparent
  public var nonzeroBitCount: Int {
    return Int(
      UInt(
        Builtin.int_ctpop_Int64(self._value)
      )._lowWord._value)
  }

  /// A type that represents the words of this integer.
  @frozen
  public struct Words: RandomAccessCollection, Sendable {
    public typealias Indices = Range<Int>
    public typealias SubSequence = Slice<UInt.Words>

    @usableFromInline
    internal var _value: UInt

    @inlinable
    public init(_ value: UInt) {
      self._value = value
    }

    @inlinable
    public var count: Int {
      return (64 + 64 - 1) / 64
    }

    @inlinable
    public var startIndex: Int { return 0 }

    @inlinable
    public var endIndex: Int { return count }

    @inlinable
    public var indices: Indices { return startIndex ..< endIndex }

    @_transparent
    public func index(after i: Int) -> Int { return i + 1 }

    @_transparent
    public func index(before i: Int) -> Int { return i - 1 }

    @inlinable
    public subscript(position: Int) -> UInt {
      get {
        _precondition(position >= 0, "Negative word index")
        _precondition(position < endIndex, "Word index out of range")
        let shift = UInt(position._value) &* 64
        _internalInvariant(shift < UInt(_value.bitWidth._value))
        return (_value &>> UInt(_truncatingBits: shift))._lowWord
      }
    }
  }

  /// A collection containing the words of this value's binary
  /// representation, in order from the least significant to most significant.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 439)
  @_transparent
  public var words: Words {
    return Words(self)
  }

  @_transparent
  public // transparent
  var _lowWord: UInt {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 448)
    return UInt(
      Builtin.zextOrBitCast_Int64_Int64(_value)
    )
  }

  @_transparent
  public // transparent
  init(_truncatingBits bits: UInt) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 457)
    self.init(
      Builtin.truncOrBitCast_Int64_Int64(bits._value))
  }

  /// A type that can represent the absolute value of any possible value of
  /// this type.
  public typealias Magnitude = UInt

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 472)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 475)
  #if _pointerBitWidth(_64) || arch(arm64_32)
  //  On 32b architectures we fall back on the generic implementation,
  //  because LLVM doesn't know how to codegen the 128b multiply we use.
  //
  //  Note that arm64_32 is a 64b architecture for the purposes of this
  //  check, because we have a 64x64 -> 128 multiply there (the actual
  //  ISA is AArch64).
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 483)
  @inlinable
  public func multipliedFullWidth(by other: UInt)
    -> (high: UInt, low: UInt.Magnitude) {
    // FIXME(integers): tests
    let lhs_ = Builtin.zext_Int64_Int128(self._value)
    let rhs_ = Builtin.zext_Int64_Int128(other._value)

    let res = Builtin.mul_Int128(lhs_, rhs_)
    let low = UInt.Magnitude(Builtin.truncOrBitCast_Int128_Int64(res))
    let shift = Builtin.zextOrBitCast_Int8_Int128(UInt8(64)._value)
    let shifted = Builtin.ashr_Int128(res, shift)
    let high = UInt(Builtin.truncOrBitCast_Int128_Int64(shifted))
    return (high: high, low: low)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 498)
  #endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 500)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 502)
  #if _pointerBitWidth(_64) || arch(arm64_32)
  //  On 32b architectures we fall back on the generic implementation,
  //  because LLVM doesn't know how to codegen the 128b divide we use.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 506)
  /// Returns a tuple containing the quotient and remainder of dividing the
  /// given value by this value.
  ///
  /// The resulting quotient must be representable within the bounds of the
  /// type. If the quotient of dividing `dividend` by this value is too large
  /// to represent in the type, a runtime error will occur.
  ///
  /// - Parameter dividend: A tuple containing the high and low parts of a
  ///   double-width integer. The `high` component of the value carries the
  ///   sign, if the type is signed.
  /// - Returns: A tuple containing the quotient and remainder of `dividend`
  ///   divided by this value.
  @inlinable
  public func dividingFullWidth(
    _ dividend: (high: UInt, low: UInt.Magnitude)
  ) -> (quotient: UInt, remainder: UInt) {
    _precondition(self != 0, "Division by zero")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 524)
    _precondition(self > dividend.high, "Quotient is not representable")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 545)
    let lhsHigh = Builtin.zext_Int64_Int128(dividend.high._value)
    let shift = Builtin.zextOrBitCast_Int8_Int128(UInt8(64)._value)
    let lhsHighShifted = Builtin.shl_Int128(lhsHigh, shift)
    let lhsLow = Builtin.zext_Int64_Int128(dividend.low._value)
    let a = Builtin.or_Int128(lhsHighShifted, lhsLow)
    let b = Builtin.zext_Int64_Int128(self._value)
    
    let q = Builtin.udiv_Int128(a, b)
    let r = Builtin.urem_Int128(a, b)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 562)
    // quotient and remainder are both guaranteed to be representable by
    // the precondition we enforced above and the definition of division.
    let quotient = Builtin.truncOrBitCast_Int128_Int64(q)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 566)
    let remainder = Builtin.truncOrBitCast_Int128_Int64(r)

    return (quotient: Self(quotient), remainder: Self(remainder))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 570)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 572)
  #endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 574)

  @_transparent
  public var byteSwapped: UInt {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 580)
    return UInt(Builtin.int_bswap_Int64(_value))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 582)
  }

  // Implementation details

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 587)
  @_transparent
  public // @testable
  init(_ _v: Builtin.Word) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 595)
    self._value = Builtin.zextOrBitCast_Word_Int64(_v)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 597)
  }

  @_transparent
  public // @testable
  var _builtinWordValue: Builtin.Word {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 607)
    return Builtin.truncOrBitCast_Int64_Word(_value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 609)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 611)

  @inlinable
  @inline(__always)
  public func signum() -> UInt {
    let isPositive = UInt(Builtin.zext_Int1_Int64(
      (self > (0 as UInt))._value))
    return isPositive | (self &>> 63)
  }
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 621)

extension UInt: Hashable {
  /// Hashes the essential components of this value by feeding them into the
  /// given hasher.
  ///
  /// - Parameter hasher: The hasher to use when combining the components
  ///   of this instance.
  @inlinable
  public func hash(into hasher: inout Hasher) {
    hasher._combine(UInt(_value))
  }

  @inlinable
  public func _rawHashValue(seed: Int) -> Int {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 636)
    return Hasher._hash(seed: seed, UInt64(_value))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 645)
  }
}

@_unavailableInEmbedded
extension UInt: _HasCustomAnyHashableRepresentation {
  // Not @inlinable
  public func _toCustomAnyHashable() -> AnyHashable? {
    return AnyHashable(_box: _IntegerAnyHashableBox(self))
  }
}

// FIXME(integers): this section here is to help the typechecker,
// as it seems to have problems with a pattern where the nonmutating operation
// is defined on a protocol in terms of a mutating one that is itself defined
// on concrete types.
extension UInt {

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func &(lhs: UInt, rhs: UInt) -> UInt {
    var lhs = lhs
    lhs &= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func |(lhs: UInt, rhs: UInt) -> UInt {
    var lhs = lhs
    lhs |= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func ^(lhs: UInt, rhs: UInt) -> UInt {
    var lhs = lhs
    lhs ^= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func &>>(lhs: UInt, rhs: UInt) -> UInt {
    var lhs = lhs
    lhs &>>= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func &<<(lhs: UInt, rhs: UInt) -> UInt {
    var lhs = lhs
    lhs &<<= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func +(lhs: UInt, rhs: UInt) -> UInt {
    var lhs = lhs
    lhs += rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func -(lhs: UInt, rhs: UInt) -> UInt {
    var lhs = lhs
    lhs -= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func *(lhs: UInt, rhs: UInt) -> UInt {
    var lhs = lhs
    lhs *= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func /(lhs: UInt, rhs: UInt) -> UInt {
    var lhs = lhs
    lhs /= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func %(lhs: UInt, rhs: UInt) -> UInt {
    var lhs = lhs
    lhs %= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 672)

  // IMPORTANT: The following four apparently unnecessary overloads of
  // comparison operations are necessary for literal comparands to be
  // inferred as the desired type.
  //
  // Absent these, an expression like `Int8.min != 1 << 7` would have
  // two candidates for `!=`: the heterogeneous generic operator defined
  // on BinaryInteger, and the homogeneous generic operator defined on
  // Equatable. The heterogeneous one is chosen because it is "more
  // specialized," which results in `1 << 7` being given the type `Int`
  // and the value 128, which compares not-equal to `Int8.min`.
  //
  // However, there is necessarily a homogeneous concrete `==` operator
  // because it is a customization point for Equatable, so the expression
  // `Int8.min == 1 << 7` types `1 << 7` as `Int8` with value -128, which
  // compares equal to `Int8.min`.
  //
  // This inconsistency can be resolved by ensuring that we have
  // concrete overloads of every comparison operation. It's still possible
  // to get literal expression comparands typed Int in generic contexts,
  // but there's also a pretty straightforward workaround (adding an
  // explicit type).
  @_transparent @export(implementation)
  public static func !=(lhs: UInt, rhs: UInt) -> Bool {
    return !(lhs == rhs)
  }

  @_transparent
  public static func <= (lhs: UInt, rhs: UInt) -> Bool {
    return !(rhs < lhs)
  }

  @_transparent
  public static func >= (lhs: UInt, rhs: UInt) -> Bool {
    return !(lhs < rhs)
  }

  @_transparent
  public static func > (lhs: UInt, rhs: UInt) -> Bool {
    return rhs < lhs
  }
}


extension UInt: Sendable { }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 728)

//===--- end of FIXME(integers) -------------------------------------------===//

extension UInt: ConvertibleToBytes, ConvertibleFromBytes {}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 76)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 79)
/// A signed integer value type.
///
/// On 32-bit platforms, `Int` is the same size as `Int32`, and
/// on 64-bit platforms, `Int` is the same size as `Int64`.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 87)
@frozen
public struct Int
  : FixedWidthInteger, SignedInteger,
    _ExpressibleByBuiltinIntegerLiteral {

  /// A type that represents an integer literal.
  public typealias IntegerLiteralType = Int

  public var _value: Builtin.Int64

  @_transparent
  public init(_builtinIntegerLiteral x: Builtin.IntLiteral) {
    _value = Builtin.s_to_s_checked_trunc_IntLiteral_Int64(x).0
  }

  /// Creates a new instance with the same memory representation as the given
  /// value.
  ///
  /// This initializer does not perform any range or overflow checking. The
  /// resulting instance may not have the same numeric value as
  /// `bitPattern`---it is only guaranteed to use the same pattern of bits in
  /// its binary representation.
  ///
  /// - Parameter x: A value to use as the source of the new instance's binary
  ///   representation.
  @_transparent
  public init(bitPattern x: UInt) {
    _value = x._value
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 125)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 133)
#if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 157)
  @available(SwiftStdlib 5.3, *)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Float16) {
    _precondition(source.isFinite,
      "Float16 value cannot be converted to Int because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 164)
    // A Float16 value, if finite, is always in-range for 32- and 64-bit signed
    // integer types.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptosi_FPIEEE16_Int64(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 195)
  @available(SwiftStdlib 5.3, *)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Float16) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 203)
    // A Float16 value, if finite, is always in-range for 32- and 64-bit signed
    // integer types.
    guard source.isFinite else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptosi_FPIEEE16_Int64(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 222)
#endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Float) {
    _precondition(source.isFinite,
      "Float value cannot be converted to Int because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -9223373136366403584.0,
      "Float value cannot be converted to Int because the result would be less than Int.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 9223372036854775808.0,
      "Float value cannot be converted to Int because the result would be greater than Int.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptosi_FPIEEE32_Int64(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Float) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -9223373136366403584.0 && source < 9223372036854775808.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptosi_FPIEEE32_Int64(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Double) {
    _precondition(source.isFinite,
      "Double value cannot be converted to Int because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -9223372036854777856.0,
      "Double value cannot be converted to Int because the result would be less than Int.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 9223372036854775808.0,
      "Double value cannot be converted to Int because the result would be greater than Int.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptosi_FPIEEE64_Int64(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Double) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -9223372036854777856.0 && source < 9223372036854775808.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptosi_FPIEEE64_Int64(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 129)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 131)
#if !(os(Windows) || os(Android) || ($Embedded && !os(Linux) && !os(anyAppleOS))) && (arch(i386) || arch(x86_64))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 135)

  /// Creates an integer from the given floating-point value, rounding toward
  /// zero.
  ///
  /// Any fractional part of the value passed as `source` is removed, rounding
  /// the value toward zero.
  ///
  ///     let x = Int(21.5)
  ///     // x == 21
  ///     let y = Int(-21.5)
  ///     // y == -21
  ///
  /// If `source` is outside the bounds of this type after rounding toward
  /// zero, a runtime error may occur.
  ///
  ///     let z = UInt(-21.5)
  ///     // Error: ...the result would be less than UInt.min
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
  ///   `source` must be representable in this type after rounding toward
  ///   zero.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 159)
  @_transparent
  public init(_ source: Float80) {
    _precondition(source.isFinite,
      "Float80 value cannot be converted to Int because it is either infinite or NaN")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 167)
    _precondition(source > -9223372036854775809.0,
      "Float80 value cannot be converted to Int because the result would be less than Int.min")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 173)
    _precondition(source < 9223372036854775808.0,
      "Float80 value cannot be converted to Int because the result would be greater than Int.max")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 177)
    self._value = Builtin.fptosi_FPIEEE80_Int64(source._value)
  }

  /// Creates an integer from the given floating-point value, if it can be
  /// represented exactly.
  ///
  /// If the value passed as `source` is not representable exactly, the result
  /// is `nil`. In the following example, the constant `x` is successfully
  /// created from a value of `21.0`, while the attempt to initialize the
  /// constant `y` from `21.5` fails:
  ///
  ///     let x = Int(exactly: 21.0)
  ///     // x == Optional(21)
  ///     let y = Int(exactly: 21.5)
  ///     // y == nil
  ///
  /// - Parameter source: A floating-point value to convert to an integer.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 197)
  @_transparent
  public init?(exactly source: Float80) {
    // The value passed as `source` must not be infinite, NaN, or exceed the
    // bounds of the integer type; the result of `fptosi` or `fptoui` is
    // undefined if it overflows.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 211)
    guard source > -9223372036854775809.0 && source < 9223372036854775808.0 else {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 213)
      return nil
    }
    guard source == source.rounded(.towardZero) else {
      return nil
    }
    self._value = Builtin.fptosi_FPIEEE80_Int64(source._value)
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 222)
#endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 224)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 226)

  @_transparent
  public static func == (lhs: Int, rhs: Int) -> Bool {
    return Bool(Builtin.cmp_eq_Int64(lhs._value, rhs._value))
  }

  @_transparent
  public static func < (lhs: Int, rhs: Int) -> Bool {
    return Bool(Builtin.cmp_slt_Int64(lhs._value, rhs._value))
  }

// See corresponding definitions in the FixedWidthInteger extension.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func +=(lhs: inout Int, rhs: Int) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 260)
    let (result, overflow) =
      Builtin.sadd_with_overflow_Int64(
        lhs._value, rhs._value, true._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = Int(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func -=(lhs: inout Int, rhs: Int) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 260)
    let (result, overflow) =
      Builtin.ssub_with_overflow_Int64(
        lhs._value, rhs._value, true._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = Int(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func *=(lhs: inout Int, rhs: Int) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 260)
    let (result, overflow) =
      Builtin.smul_with_overflow_Int64(
        lhs._value, rhs._value, true._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = Int(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 239)
  @_transparent
  public static func /=(lhs: inout Int, rhs: Int) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 242)
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(rhs == (0 as Int)) {
      _preconditionFailure(
        "Division by zero")
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 249)
    if _slowPath(
      lhs == Int.min && rhs == (-1 as Int)
    ) {
      _preconditionFailure(
        "Division results in an overflow")
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 256)
    let (result, overflow) =
      (Builtin.sdiv_Int64(lhs._value, rhs._value),
      false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 264)
    Builtin.condfail_message(overflow,
      StaticString("arithmetic overflow").unsafeRawPointer)
    lhs = Int(result)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 269)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func addingReportingOverflow(
    _ other: Int
  ) -> (partialValue: Int, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 294)

    let (newStorage, overflow) =
      Builtin.sadd_with_overflow_Int64(
        self._value, other._value, false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: Int(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func subtractingReportingOverflow(
    _ other: Int
  ) -> (partialValue: Int, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 294)

    let (newStorage, overflow) =
      Builtin.ssub_with_overflow_Int64(
        self._value, other._value, false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: Int(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func multipliedReportingOverflow(
    by other: Int
  ) -> (partialValue: Int, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 294)

    let (newStorage, overflow) =
      Builtin.smul_with_overflow_Int64(
        self._value, other._value, false._value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: Int(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func dividedReportingOverflow(
    by other: Int
  ) -> (partialValue: Int, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 277)
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(other == (0 as Int)) {
      return (partialValue: self, overflow: true)
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 283)
    if _slowPath(self == Int.min && other == (-1 as Int)) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 285)
      return (partialValue: self, overflow: true)
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 288)

    let (newStorage, overflow) = (
      Builtin.sdiv_Int64(self._value, other._value),
      false._value)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: Int(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 271)

  @_transparent
  public func remainderReportingOverflow(
    dividingBy other: Int
  ) -> (partialValue: Int, overflow: Bool) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 277)
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(other == (0 as Int)) {
      return (partialValue: self, overflow: true)
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 283)
    if _slowPath(self == Int.min && other == (-1 as Int)) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 285)
      return (partialValue: 0, overflow: true)
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 288)

    let (newStorage, overflow) = (
      Builtin.srem_Int64(self._value, other._value),
      false._value)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 299)

    return (
      partialValue: Int(newStorage),
      overflow: Bool(overflow))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 305)

  @_transparent
  public static func %=(lhs: inout Int, rhs: Int) {
    // No LLVM primitives for checking overflow of division operations, so we
    // check manually.
    if _slowPath(rhs == (0 as Int)) {
      _preconditionFailure(
        "Division by zero in remainder operation")
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 315)
    if _slowPath(lhs == Int.min && rhs == (-1 as Int)) {
      _preconditionFailure(
        "Division results in an overflow in remainder operation")
    }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 320)

    let (newStorage, _) = (
      Builtin.srem_Int64(lhs._value, rhs._value),
      false._value)
    lhs = Int(newStorage)
  }

  @_transparent
  public init(_ _value: Builtin.Int64) {
    self._value = _value
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 333)
  @_transparent
  public static func &=(lhs: inout Int, rhs: Int) {
    lhs = Int(Builtin.and_Int64(lhs._value, rhs._value))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 333)
  @_transparent
  public static func |=(lhs: inout Int, rhs: Int) {
    lhs = Int(Builtin.or_Int64(lhs._value, rhs._value))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 333)
  @_transparent
  public static func ^=(lhs: inout Int, rhs: Int) {
    lhs = Int(Builtin.xor_Int64(lhs._value, rhs._value))
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 338)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 340)

  @_transparent
  public static func &>>=(lhs: inout Int, rhs: Int) {
    let rhs_ = rhs & 63
    lhs = Int(
      Builtin.ashr_Int64(lhs._value, rhs_._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 340)

  @_transparent
  public static func &<<=(lhs: inout Int, rhs: Int) {
    let rhs_ = rhs & 63
    lhs = Int(
      Builtin.shl_Int64(lhs._value, rhs_._value))
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 349)

  /// The number of bits used for the underlying binary representation of
  /// values of this type.
  ///
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 354)
  /// The bit width of a `Int` instance is 32 on 32-bit
  /// platforms and 64 on 64-bit platforms.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 359)
  @_transparent
  public static var bitWidth: Int { return 64 }

  @_transparent
  public var leadingZeroBitCount: Int {
    return Int(
      Int(
        Builtin.int_ctlz_Int64(self._value, false._value)
      )._lowWord._value)
  }

  @_transparent
  public var trailingZeroBitCount: Int {
    return Int(
      Int(
        Builtin.int_cttz_Int64(self._value, false._value)
      )._lowWord._value)
  }

  @_transparent
  public var nonzeroBitCount: Int {
    return Int(
      Int(
        Builtin.int_ctpop_Int64(self._value)
      )._lowWord._value)
  }

  /// A type that represents the words of this integer.
  @frozen
  public struct Words: RandomAccessCollection, Sendable {
    public typealias Indices = Range<Int>
    public typealias SubSequence = Slice<Int.Words>

    @usableFromInline
    internal var _value: Int

    @inlinable
    public init(_ value: Int) {
      self._value = value
    }

    @inlinable
    public var count: Int {
      return (64 + 64 - 1) / 64
    }

    @inlinable
    public var startIndex: Int { return 0 }

    @inlinable
    public var endIndex: Int { return count }

    @inlinable
    public var indices: Indices { return startIndex ..< endIndex }

    @_transparent
    public func index(after i: Int) -> Int { return i + 1 }

    @_transparent
    public func index(before i: Int) -> Int { return i - 1 }

    @inlinable
    public subscript(position: Int) -> UInt {
      get {
        _precondition(position >= 0, "Negative word index")
        _precondition(position < endIndex, "Word index out of range")
        let shift = UInt(position._value) &* 64
        _internalInvariant(shift < UInt(_value.bitWidth._value))
        return (_value &>> Int(_truncatingBits: shift))._lowWord
      }
    }
  }

  /// A collection containing the words of this value's binary
  /// representation, in order from the least significant to most significant.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 435)
  ///
  /// Negative values are returned in two's complement representation,
  /// regardless of the type's underlying implementation.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 439)
  @_transparent
  public var words: Words {
    return Words(self)
  }

  @_transparent
  public // transparent
  var _lowWord: UInt {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 448)
    return UInt(
      Builtin.sextOrBitCast_Int64_Int64(_value)
    )
  }

  @_transparent
  public // transparent
  init(_truncatingBits bits: UInt) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 457)
    self.init(
      Builtin.truncOrBitCast_Int64_Int64(bits._value))
  }

  /// A type that can represent the absolute value of any possible value of
  /// this type.
  public typealias Magnitude = UInt

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 466)
  @_transparent
  public var magnitude: UInt {
    let base = UInt(_value)
    return self < (0 as Int) ? ~base &+ 1 : base
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 472)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 475)
  #if _pointerBitWidth(_64) || arch(arm64_32)
  //  On 32b architectures we fall back on the generic implementation,
  //  because LLVM doesn't know how to codegen the 128b multiply we use.
  //
  //  Note that arm64_32 is a 64b architecture for the purposes of this
  //  check, because we have a 64x64 -> 128 multiply there (the actual
  //  ISA is AArch64).
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 483)
  @inlinable
  public func multipliedFullWidth(by other: Int)
    -> (high: Int, low: Int.Magnitude) {
    // FIXME(integers): tests
    let lhs_ = Builtin.sext_Int64_Int128(self._value)
    let rhs_ = Builtin.sext_Int64_Int128(other._value)

    let res = Builtin.mul_Int128(lhs_, rhs_)
    let low = Int.Magnitude(Builtin.truncOrBitCast_Int128_Int64(res))
    let shift = Builtin.zextOrBitCast_Int8_Int128(UInt8(64)._value)
    let shifted = Builtin.ashr_Int128(res, shift)
    let high = Int(Builtin.truncOrBitCast_Int128_Int64(shifted))
    return (high: high, low: low)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 498)
  #endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 500)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 502)
  #if _pointerBitWidth(_64) || arch(arm64_32)
  //  On 32b architectures we fall back on the generic implementation,
  //  because LLVM doesn't know how to codegen the 128b divide we use.
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 506)
  /// Returns a tuple containing the quotient and remainder of dividing the
  /// given value by this value.
  ///
  /// The resulting quotient must be representable within the bounds of the
  /// type. If the quotient of dividing `dividend` by this value is too large
  /// to represent in the type, a runtime error will occur.
  ///
  /// - Parameter dividend: A tuple containing the high and low parts of a
  ///   double-width integer. The `high` component of the value carries the
  ///   sign, if the type is signed.
  /// - Returns: A tuple containing the quotient and remainder of `dividend`
  ///   divided by this value.
  @inlinable
  public func dividingFullWidth(
    _ dividend: (high: Int, low: Int.Magnitude)
  ) -> (quotient: Int, remainder: Int) {
    _precondition(self != 0, "Division by zero")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 545)
    let lhsHigh = Builtin.sext_Int64_Int128(dividend.high._value)
    let shift = Builtin.zextOrBitCast_Int8_Int128(UInt8(64)._value)
    let lhsHighShifted = Builtin.shl_Int128(lhsHigh, shift)
    let lhsLow = Builtin.zext_Int64_Int128(dividend.low._value)
    let a = Builtin.or_Int128(lhsHighShifted, lhsLow)
    let b = Builtin.sext_Int64_Int128(self._value)
    
    let q = Builtin.sdiv_Int128(a, b)
    let r = Builtin.srem_Int128(a, b)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 556)
    // remainder is guaranteed representable, but the quotient might not be
    // so we need to check that the conversion succeeds:
    let (quotient, overflow) =
      Builtin.s_to_s_checked_trunc_Int128_Int64(q)
    _precondition(!Bool(overflow), "Quotient is not representable")
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 566)
    let remainder = Builtin.truncOrBitCast_Int128_Int64(r)

    return (quotient: Self(quotient), remainder: Self(remainder))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 570)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 572)
  #endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 574)

  @_transparent
  public var byteSwapped: Int {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 580)
    return Int(Builtin.int_bswap_Int64(_value))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 582)
  }

  // Implementation details

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 587)
  @_transparent
  public // @testable
  init(_ _v: Builtin.Word) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 595)
    self._value = Builtin.sextOrBitCast_Word_Int64(_v)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 597)
  }

  @_transparent
  public // @testable
  var _builtinWordValue: Builtin.Word {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 607)
    return Builtin.truncOrBitCast_Int64_Word(_value)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 609)
  }
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 611)

  @inlinable
  @inline(__always)
  public func signum() -> Int {
    let isPositive = Int(Builtin.zext_Int1_Int64(
      (self > (0 as Int))._value))
    return isPositive | (self &>> 63)
  }
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 621)

extension Int: Hashable {
  /// Hashes the essential components of this value by feeding them into the
  /// given hasher.
  ///
  /// - Parameter hasher: The hasher to use when combining the components
  ///   of this instance.
  @inlinable
  public func hash(into hasher: inout Hasher) {
    hasher._combine(UInt(_value))
  }

  @inlinable
  public func _rawHashValue(seed: Int) -> Int {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 636)
    return Hasher._hash(seed: seed, UInt64(_value))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 645)
  }
}

@_unavailableInEmbedded
extension Int: _HasCustomAnyHashableRepresentation {
  // Not @inlinable
  public func _toCustomAnyHashable() -> AnyHashable? {
    return AnyHashable(_box: _IntegerAnyHashableBox(self))
  }
}

// FIXME(integers): this section here is to help the typechecker,
// as it seems to have problems with a pattern where the nonmutating operation
// is defined on a protocol in terms of a mutating one that is itself defined
// on concrete types.
extension Int {

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func &(lhs: Int, rhs: Int) -> Int {
    var lhs = lhs
    lhs &= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func |(lhs: Int, rhs: Int) -> Int {
    var lhs = lhs
    lhs |= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func ^(lhs: Int, rhs: Int) -> Int {
    var lhs = lhs
    lhs ^= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func &>>(lhs: Int, rhs: Int) -> Int {
    var lhs = lhs
    lhs &>>= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func &<<(lhs: Int, rhs: Int) -> Int {
    var lhs = lhs
    lhs &<<= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func +(lhs: Int, rhs: Int) -> Int {
    var lhs = lhs
    lhs += rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func -(lhs: Int, rhs: Int) -> Int {
    var lhs = lhs
    lhs -= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func *(lhs: Int, rhs: Int) -> Int {
    var lhs = lhs
    lhs *= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func /(lhs: Int, rhs: Int) -> Int {
    var lhs = lhs
    lhs /= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 663)

  @_transparent
  public static func %(lhs: Int, rhs: Int) -> Int {
    var lhs = lhs
    lhs %= rhs
    return lhs
  }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 672)

  // IMPORTANT: The following four apparently unnecessary overloads of
  // comparison operations are necessary for literal comparands to be
  // inferred as the desired type.
  //
  // Absent these, an expression like `Int8.min != 1 << 7` would have
  // two candidates for `!=`: the heterogeneous generic operator defined
  // on BinaryInteger, and the homogeneous generic operator defined on
  // Equatable. The heterogeneous one is chosen because it is "more
  // specialized," which results in `1 << 7` being given the type `Int`
  // and the value 128, which compares not-equal to `Int8.min`.
  //
  // However, there is necessarily a homogeneous concrete `==` operator
  // because it is a customization point for Equatable, so the expression
  // `Int8.min == 1 << 7` types `1 << 7` as `Int8` with value -128, which
  // compares equal to `Int8.min`.
  //
  // This inconsistency can be resolved by ensuring that we have
  // concrete overloads of every comparison operation. It's still possible
  // to get literal expression comparands typed Int in generic contexts,
  // but there's also a pretty straightforward workaround (adding an
  // explicit type).
  @_transparent @export(implementation)
  public static func !=(lhs: Int, rhs: Int) -> Bool {
    return !(lhs == rhs)
  }

  @_transparent
  public static func <= (lhs: Int, rhs: Int) -> Bool {
    return !(rhs < lhs)
  }

  @_transparent
  public static func >= (lhs: Int, rhs: Int) -> Bool {
    return !(lhs < rhs)
  }

  @_transparent
  public static func > (lhs: Int, rhs: Int) -> Bool {
    return rhs < lhs
  }
}


extension Int: Sendable { }

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 719)
// TODO: Consider removing the underscore.
/// Returns the argument and specifies that the value is not negative.
/// It has only an effect if the argument is a load or call.
@_transparent
public func _assumeNonNegative(_ x: Int) -> Int {
  _internalInvariant(x >= (0 as Int))
  return Int(Builtin.assumeNonNegative_Int64(x._value))
}
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 728)

//===--- end of FIXME(integers) -------------------------------------------===//

extension Int: ConvertibleToBytes, ConvertibleFromBytes {}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/IntegerTypes.swift.gyb", line: 734)

extension Int {
  /// Returns the distance from this value to the given value, expressed as a
  /// stride.
  ///
  /// For two values `x` and `y`, and a distance `n = x.distance(to: y)`,
  /// `x.advanced(by: n) == y`.
  ///
  /// - Parameter other: The value to calculate the distance to.
  /// - Returns: The distance from this value to `other`.
  @_transparent
  public func distance(to other: Int) -> Int {
    return other - self
  }

  /// Returns a value that is offset the specified distance from this value.
  ///
  /// Use the `advanced(by:)` method in generic code to offset a value by a
  /// specified distance. If you're working directly with numeric values, use
  /// the addition operator (`+`) instead of this method.
  ///
  /// For a value `x`, a distance `n`, and a value `y = x.advanced(by: n)`,
  /// `x.distance(to: y) == n`.
  ///
  /// - Parameter n: The distance to advance this value.
  /// - Returns: A value that is offset from this value by `n`.
  @_transparent
  public func advanced(by n: Int) -> Int {
    return self + n
  }
}

@_unavailableInEmbedded
internal struct _IntegerAnyHashableBox<
  Base: FixedWidthInteger
>: _AnyHashableBox {
  internal let _value: Base

  internal init(_ value: Base) {
    self._value = value
  }

  internal var _canonicalBox: _AnyHashableBox {
    // We need to follow NSNumber semantics here; the AnyHashable forms of
    // integer types holding the same mathematical value should compare equal.
    // Sign-extend value to a 64-bit integer. This will generate hash conflicts
    // between, say -1 and UInt.max, but that's fine.
    if _value < 0 {
      return _IntegerAnyHashableBox<Int64>(Int64(truncatingIfNeeded: _value))
    }
    return _IntegerAnyHashableBox<UInt64>(UInt64(truncatingIfNeeded: _value))
  }

  internal func _isEqual(to box: _AnyHashableBox) -> Bool? {
    if Base.self == UInt64.self {
      guard let box = box as? _IntegerAnyHashableBox<UInt64> else { return nil }
      return _value == box._value
    }
    if Base.self == Int64.self {
      guard let box = box as? _IntegerAnyHashableBox<Int64> else { return nil }
      return _value == box._value
    }
    _preconditionFailure("self isn't canonical")
  }

  internal var _hashValue: Int {
    _internalInvariant(Base.self == UInt64.self || Base.self == Int64.self,
      "self isn't canonical")
    return _value.hashValue
  }

  internal func _hash(into hasher: inout Hasher) {
    _internalInvariant(Base.self == UInt64.self || Base.self == Int64.self,
      "self isn't canonical")
    _value.hash(into: &hasher)
  }

  internal func _rawHashValue(_seed: Int) -> Int {
    _internalInvariant(Base.self == UInt64.self || Base.self == Int64.self,
      "self isn't canonical")
    return _value._rawHashValue(seed: _seed)
  }

  internal var _base: Any {
    return _value
  }

  internal func _unbox<T: Hashable>() -> T? {
    return _value as? T
  }

  internal func _downCastConditional<T>(
    into result: UnsafeMutablePointer<T>
  ) -> Bool {
    guard let value = _value as? T else { return false }
    unsafe result.initialize(to: value)
    return true
  }
}

// Local Variables:
// eval: (read-only-mode 1)
// End:
