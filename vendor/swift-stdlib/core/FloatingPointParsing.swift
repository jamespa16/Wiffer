// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/FloatingPointParsing.swift.gyb", line: 1)
//===----------------------------------------------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2014 - 2019 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for the list of Swift project authors
//
//===----------------------------------------------------------------------===//
//
// This defines the public APIs for parsing floating point numbers.
//
// The backing implementation is in `FloatingPointFromString.swift`
//
//===----------------------------------------------------------------------===//


import SwiftShims

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/FloatingPointParsing.swift.gyb", line: 39)

/// Returns `true` if isspace(u) would return nonzero when the current
/// locale is the C locale; otherwise, returns false.
@inlinable // FIXME(sil-serialize-all)
internal func _isspace_clocale(_ u: UTF16.CodeUnit) -> Bool {
  return "\t\n\u{b}\u{c}\r ".utf16.contains(u)
}

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/FloatingPointParsing.swift.gyb", line: 49)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/FloatingPointParsing.swift.gyb", line: 53)
#if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/FloatingPointParsing.swift.gyb", line: 55)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/FloatingPointParsing.swift.gyb", line: 57)
@available(SwiftStdlib 5.3, *)
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/FloatingPointParsing.swift.gyb", line: 59)
extension Float16: LosslessStringConvertible {
  /// Creates a new instance from the given string.
  ///
  /// The string passed as `text` can represent a real number in decimal or
  /// hexadecimal format or can be in a special format representing infinity
  /// or NaN ("not a number"). If `text` is not in a recognized format,
  /// the optional initializer will fail and return `nil`.
  ///
  /// The `text` string consists of an optional
  /// plus or minus sign character (`+` or `-`)
  /// followed by one of the following:
  ///
  /// - A *decimal string* contains a significand consisting of one
  ///   or more decimal digits that may include a decimal point:
  ///
  ///       let c = Float16("-1.0")
  ///       // c == -1.0
  ///
  ///       let d = Float16("28.375")
  ///       // d == 28.375
  ///
  ///   A decimal string may also include an exponent following the
  ///   significand, indicating the power of 10 by which the significand should
  ///   be multiplied. If included, the exponent is separated by a single
  ///   character, `e` or `E`, and consists of an optional plus or minus sign
  ///   character and a sequence of decimal digits.
  ///
  ///       let e = Float16("2837.5e-2")
  ///       // e == 28.375
  ///
  /// - A *hexadecimal string* contains a significand consisting of
  ///   `0X` or `0x` followed by one or more hexadecimal digits that may
  ///   include a decimal point.
  ///
  ///       let f = Float16("0x1c.6")
  ///       // f == 28.375
  ///
  ///   A hexadecimal string may also include an exponent
  ///   indicating the power of 2 by which the significand should
  ///   be multiplied. If included, the exponent is separated by a single
  ///   character, `p` or `P`, and consists of an optional plus or minus sign
  ///   character and a sequence of decimal digits.
  ///
  ///       let g = Float16("0x1.c6p4")
  ///       // g == 28.375
  ///
  /// - The input strings `"inf"` or `"infinity"` (case insensitive)
  ///   are converted to an infinite result:
  ///
  ///       let i = Float16("inf")
  ///       // i == Float16.infinity
  ///
  ///       let j = Float16("-Infinity")
  ///       // j == -Float16.infinity
  ///
  /// - An input string of `"nan"` (case insensitive) is converted
  ///   into a *NaN* value:
  ///
  ///       let n = Float16("-nan")
  ///       // n?.isNaN == true
  ///       // n?.sign == .minus
  ///
  ///   A NaN string may also include a payload in parentheses following the
  ///   `"nan"` keyword. The payload consists of a sequence of decimal digits,
  ///   or the characters `0X` or `0x` followed by a sequence of hexadecimal
  ///   digits. If the payload contains any other characters, it is ignored.
  ///   If the value of the payload is larger than can be stored as the
  ///   payload of a `Float16.nan`, the least significant bits are used.
  ///
  ///       let p = Float16("nan(0x10)")
  ///       // p?.isNaN == true
  ///       // String(p!) == "nan(0x10)"
  ///
  /// - An input string of `"snan"` (case insensitive) is converted
  ///   into a *signaling NaN* value.  This form permits an optional
  ///   payload in the same format as for a non-signaling NaN.
  ///
  /// A string in any other format than those described above
  /// or containing additional characters
  /// results in a `nil` value. For example, the following conversions
  /// result in `nil`:
  ///
  ///       Float16(" 5.0")      // Includes whitespace
  ///       Float16("±2.0")      // Invalid character
  ///       Float16("0x1.25e4")  // Incorrect exponent format
  ///
  /// A decimal or hexadecimal string is converted to a `Float16`
  /// instance using the IEEE 754 roundTiesToEven (default) rounding
  /// attribute.
  /// Values with absolute value smaller than one-half of `Float16.leastNonzeroMagnitude`
  /// are rounded to plus or minus zero.
  /// Values with absolute value larger than `Float16.greatestFiniteMagnitude`
  /// are rounded to plus or minus infinity.
  ///
  ///       let y = Float16("1.23e-9999")
  ///       // y == 0.0
  ///       // y?.sign == .plus
  ///
  ///       let z = Float16("-7.89e-7206")
  ///       // z == -0.0
  ///       // z?.sign == .minus
  ///
  ///       let r = Float16("1.23e17802")
  ///       // r == Float16.infinity
  ///
  ///       let s = Float16("-7.89e7206")
  ///       // s == Float16.-infinity
  ///
  /// - Note:  Prior to Swift 5.4, a decimal or
  /// hexadecimal input string whose value was too large to represent
  /// as a finite `Float16` instance returned `nil` instead of
  /// `Float16.infinity`.
  ///
  /// - Parameter text: An input string to convert to a `Float16?` instance.
  ///
  @inlinable
  // This is inlinable because the unspecialized generic takes a protocol
  // argument; inlining might be able to specialize away the existential.
  public init?<S: StringProtocol>(_ text: S) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/FloatingPointParsing.swift.gyb", line: 179)
    // Float16 has only been supported since Swift 5.3, so it can
    // unconditionally delegate to init(_:Substring)
    self.init(Substring(text))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/FloatingPointParsing.swift.gyb", line: 221)
  }

  // Various entry points that take concrete types.  Note that these
  // are deliberately NOT inlinable:
  // * There is no performance advantage to inlining
  // * There is a code size disadvantage to inlining
  // * We don't want to use the `StringProtocol` API for these common cases as
  //   that pessimizes either performance or code size depending on whether it
  //   gets inlined.

  // TODO: Expose a concrete `String` API to optimize the common case
  /*
  @available(SwiftStdlib 6.4, *)
  public init?(_ text: String) {
    if let d = parse_float(text.utf8.span) {
      self = d
    } else {
      return nil
    }
  }
  */

  // TODO: Expose Span-taking API publicly
  // TODO: Some applications would like to restrict the patterns supported
  // here. We could do that by adding an option set here that indicates
  // the supported patterns, or we could expose additional entry points to
  // support common use cases (e.g., JSON).
  /*
  @available(SwiftStdlib 6.4, *)
  public init?(_ text: Span<UInt8>) {
    if let d = parse_float(text) {
      self = d
    } else {
      return nil
    }
  }
  */

  // Use the all-Swift `parse_float16()` implementation for Float16/32/64
  @available(SwiftStdlib 5.3, *)
  public init?(_ text: Substring) {
  #if _pointerBitWidth(_16)
    // Always fail on 16-bit targets
    return nil
  #else
    var mutableText = text
    let parsed: Float16?
    parsed = mutableText.withUTF8 { chars -> Float16? in
      unsafe parse_float16(chars.span)
    }

    if let parsed {
      self = parsed
    } else {
      return nil
    }
  #endif
  }
}


// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/FloatingPointParsing.swift.gyb", line: 283)
#endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/FloatingPointParsing.swift.gyb", line: 285)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/FloatingPointParsing.swift.gyb", line: 49)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/FloatingPointParsing.swift.gyb", line: 55)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/FloatingPointParsing.swift.gyb", line: 59)
extension Float: LosslessStringConvertible {
  /// Creates a new instance from the given string.
  ///
  /// The string passed as `text` can represent a real number in decimal or
  /// hexadecimal format or can be in a special format representing infinity
  /// or NaN ("not a number"). If `text` is not in a recognized format,
  /// the optional initializer will fail and return `nil`.
  ///
  /// The `text` string consists of an optional
  /// plus or minus sign character (`+` or `-`)
  /// followed by one of the following:
  ///
  /// - A *decimal string* contains a significand consisting of one
  ///   or more decimal digits that may include a decimal point:
  ///
  ///       let c = Float("-1.0")
  ///       // c == -1.0
  ///
  ///       let d = Float("28.375")
  ///       // d == 28.375
  ///
  ///   A decimal string may also include an exponent following the
  ///   significand, indicating the power of 10 by which the significand should
  ///   be multiplied. If included, the exponent is separated by a single
  ///   character, `e` or `E`, and consists of an optional plus or minus sign
  ///   character and a sequence of decimal digits.
  ///
  ///       let e = Float("2837.5e-2")
  ///       // e == 28.375
  ///
  /// - A *hexadecimal string* contains a significand consisting of
  ///   `0X` or `0x` followed by one or more hexadecimal digits that may
  ///   include a decimal point.
  ///
  ///       let f = Float("0x1c.6")
  ///       // f == 28.375
  ///
  ///   A hexadecimal string may also include an exponent
  ///   indicating the power of 2 by which the significand should
  ///   be multiplied. If included, the exponent is separated by a single
  ///   character, `p` or `P`, and consists of an optional plus or minus sign
  ///   character and a sequence of decimal digits.
  ///
  ///       let g = Float("0x1.c6p4")
  ///       // g == 28.375
  ///
  /// - The input strings `"inf"` or `"infinity"` (case insensitive)
  ///   are converted to an infinite result:
  ///
  ///       let i = Float("inf")
  ///       // i == Float.infinity
  ///
  ///       let j = Float("-Infinity")
  ///       // j == -Float.infinity
  ///
  /// - An input string of `"nan"` (case insensitive) is converted
  ///   into a *NaN* value:
  ///
  ///       let n = Float("-nan")
  ///       // n?.isNaN == true
  ///       // n?.sign == .minus
  ///
  ///   A NaN string may also include a payload in parentheses following the
  ///   `"nan"` keyword. The payload consists of a sequence of decimal digits,
  ///   or the characters `0X` or `0x` followed by a sequence of hexadecimal
  ///   digits. If the payload contains any other characters, it is ignored.
  ///   If the value of the payload is larger than can be stored as the
  ///   payload of a `Float.nan`, the least significant bits are used.
  ///
  ///       let p = Float("nan(0x10)")
  ///       // p?.isNaN == true
  ///       // String(p!) == "nan(0x10)"
  ///
  /// - An input string of `"snan"` (case insensitive) is converted
  ///   into a *signaling NaN* value.  This form permits an optional
  ///   payload in the same format as for a non-signaling NaN.
  ///
  /// A string in any other format than those described above
  /// or containing additional characters
  /// results in a `nil` value. For example, the following conversions
  /// result in `nil`:
  ///
  ///       Float(" 5.0")      // Includes whitespace
  ///       Float("±2.0")      // Invalid character
  ///       Float("0x1.25e4")  // Incorrect exponent format
  ///
  /// A decimal or hexadecimal string is converted to a `Float`
  /// instance using the IEEE 754 roundTiesToEven (default) rounding
  /// attribute.
  /// Values with absolute value smaller than one-half of `Float.leastNonzeroMagnitude`
  /// are rounded to plus or minus zero.
  /// Values with absolute value larger than `Float.greatestFiniteMagnitude`
  /// are rounded to plus or minus infinity.
  ///
  ///       let y = Float("1.23e-9999")
  ///       // y == 0.0
  ///       // y?.sign == .plus
  ///
  ///       let z = Float("-7.89e-7206")
  ///       // z == -0.0
  ///       // z?.sign == .minus
  ///
  ///       let r = Float("1.23e17802")
  ///       // r == Float.infinity
  ///
  ///       let s = Float("-7.89e7206")
  ///       // s == Float.-infinity
  ///
  /// - Note:  Prior to Swift 5.4, a decimal or
  /// hexadecimal input string whose value was too large to represent
  /// as a finite `Float` instance returned `nil` instead of
  /// `Float.infinity`.
  ///
  /// - Parameter text: An input string to convert to a `Float?` instance.
  ///
  @inlinable
  // This is inlinable because the unspecialized generic takes a protocol
  // argument; inlining might be able to specialize away the existential.
  public init?<S: StringProtocol>(_ text: S) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/FloatingPointParsing.swift.gyb", line: 183)
    #if $Embedded
      self.init(Substring(text))
    #else
    if #available(macOS 11.0, iOS 14.0, watchOS 7.0, tvOS 14.0, *) {
      // On SwiftStdlib 5.3 and later, we can just delegate to the
      // init(_:Substring) initializer:
      self.init(Substring(text))
      return
    } else {
      // When running on SwiftStdlib <5.3, we can't just delegate to
      // the init(_:Substring) initializer, so we have to inline the whole thing...

      // This means we must preserve the _swift_stdlib_strto{f,d,ld}_clocale
      // ABI for as long as we support code compiled for Swift < 5.3, which
      // includes macOS < 11.0, iOS/tvOS < 14.0, or watchOS < 7.0

      self = 0.0
      let success = unsafe _withUnprotectedUnsafeMutablePointer(to: &self) { p -> Bool in
        unsafe text.withCString { chars -> Bool in
          switch unsafe chars[0] {
          case 9, 10, 11, 12, 13, 32:
            return false // Reject leading whitespace
          case 0:
            return false // Reject empty string
          default:
            break
          }
          let endPtr = unsafe _swift_stdlib_strtof_clocale(chars, p)
          // Succeed only if endPtr points to end of C string
          return unsafe endPtr != nil && endPtr![0] == 0
        }
      }
      if !success {
        return nil
      }
    }
    #endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/FloatingPointParsing.swift.gyb", line: 221)
  }

  // Various entry points that take concrete types.  Note that these
  // are deliberately NOT inlinable:
  // * There is no performance advantage to inlining
  // * There is a code size disadvantage to inlining
  // * We don't want to use the `StringProtocol` API for these common cases as
  //   that pessimizes either performance or code size depending on whether it
  //   gets inlined.

  // TODO: Expose a concrete `String` API to optimize the common case
  /*
  @available(SwiftStdlib 6.4, *)
  public init?(_ text: String) {
    if let d = parse_float(text.utf8.span) {
      self = d
    } else {
      return nil
    }
  }
  */

  // TODO: Expose Span-taking API publicly
  // TODO: Some applications would like to restrict the patterns supported
  // here. We could do that by adding an option set here that indicates
  // the supported patterns, or we could expose additional entry points to
  // support common use cases (e.g., JSON).
  /*
  @available(SwiftStdlib 6.4, *)
  public init?(_ text: Span<UInt8>) {
    if let d = parse_float(text) {
      self = d
    } else {
      return nil
    }
  }
  */

  // Use the all-Swift `parse_float32()` implementation for Float16/32/64
  @available(SwiftStdlib 5.3, *)
  public init?(_ text: Substring) {
  #if _pointerBitWidth(_16)
    // Always fail on 16-bit targets
    return nil
  #else
    var mutableText = text
    let parsed: Float?
    parsed = mutableText.withUTF8 { chars -> Float? in
      unsafe parse_float32(chars.span)
    }

    if let parsed {
      self = parsed
    } else {
      return nil
    }
  #endif
  }
}


// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/FloatingPointParsing.swift.gyb", line: 285)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/FloatingPointParsing.swift.gyb", line: 49)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/FloatingPointParsing.swift.gyb", line: 55)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/FloatingPointParsing.swift.gyb", line: 59)
extension Double: LosslessStringConvertible {
  /// Creates a new instance from the given string.
  ///
  /// The string passed as `text` can represent a real number in decimal or
  /// hexadecimal format or can be in a special format representing infinity
  /// or NaN ("not a number"). If `text` is not in a recognized format,
  /// the optional initializer will fail and return `nil`.
  ///
  /// The `text` string consists of an optional
  /// plus or minus sign character (`+` or `-`)
  /// followed by one of the following:
  ///
  /// - A *decimal string* contains a significand consisting of one
  ///   or more decimal digits that may include a decimal point:
  ///
  ///       let c = Double("-1.0")
  ///       // c == -1.0
  ///
  ///       let d = Double("28.375")
  ///       // d == 28.375
  ///
  ///   A decimal string may also include an exponent following the
  ///   significand, indicating the power of 10 by which the significand should
  ///   be multiplied. If included, the exponent is separated by a single
  ///   character, `e` or `E`, and consists of an optional plus or minus sign
  ///   character and a sequence of decimal digits.
  ///
  ///       let e = Double("2837.5e-2")
  ///       // e == 28.375
  ///
  /// - A *hexadecimal string* contains a significand consisting of
  ///   `0X` or `0x` followed by one or more hexadecimal digits that may
  ///   include a decimal point.
  ///
  ///       let f = Double("0x1c.6")
  ///       // f == 28.375
  ///
  ///   A hexadecimal string may also include an exponent
  ///   indicating the power of 2 by which the significand should
  ///   be multiplied. If included, the exponent is separated by a single
  ///   character, `p` or `P`, and consists of an optional plus or minus sign
  ///   character and a sequence of decimal digits.
  ///
  ///       let g = Double("0x1.c6p4")
  ///       // g == 28.375
  ///
  /// - The input strings `"inf"` or `"infinity"` (case insensitive)
  ///   are converted to an infinite result:
  ///
  ///       let i = Double("inf")
  ///       // i == Double.infinity
  ///
  ///       let j = Double("-Infinity")
  ///       // j == -Double.infinity
  ///
  /// - An input string of `"nan"` (case insensitive) is converted
  ///   into a *NaN* value:
  ///
  ///       let n = Double("-nan")
  ///       // n?.isNaN == true
  ///       // n?.sign == .minus
  ///
  ///   A NaN string may also include a payload in parentheses following the
  ///   `"nan"` keyword. The payload consists of a sequence of decimal digits,
  ///   or the characters `0X` or `0x` followed by a sequence of hexadecimal
  ///   digits. If the payload contains any other characters, it is ignored.
  ///   If the value of the payload is larger than can be stored as the
  ///   payload of a `Double.nan`, the least significant bits are used.
  ///
  ///       let p = Double("nan(0x10)")
  ///       // p?.isNaN == true
  ///       // String(p!) == "nan(0x10)"
  ///
  /// - An input string of `"snan"` (case insensitive) is converted
  ///   into a *signaling NaN* value.  This form permits an optional
  ///   payload in the same format as for a non-signaling NaN.
  ///
  /// A string in any other format than those described above
  /// or containing additional characters
  /// results in a `nil` value. For example, the following conversions
  /// result in `nil`:
  ///
  ///       Double(" 5.0")      // Includes whitespace
  ///       Double("±2.0")      // Invalid character
  ///       Double("0x1.25e4")  // Incorrect exponent format
  ///
  /// A decimal or hexadecimal string is converted to a `Double`
  /// instance using the IEEE 754 roundTiesToEven (default) rounding
  /// attribute.
  /// Values with absolute value smaller than one-half of `Double.leastNonzeroMagnitude`
  /// are rounded to plus or minus zero.
  /// Values with absolute value larger than `Double.greatestFiniteMagnitude`
  /// are rounded to plus or minus infinity.
  ///
  ///       let y = Double("1.23e-9999")
  ///       // y == 0.0
  ///       // y?.sign == .plus
  ///
  ///       let z = Double("-7.89e-7206")
  ///       // z == -0.0
  ///       // z?.sign == .minus
  ///
  ///       let r = Double("1.23e17802")
  ///       // r == Double.infinity
  ///
  ///       let s = Double("-7.89e7206")
  ///       // s == Double.-infinity
  ///
  /// - Note:  Prior to Swift 5.4, a decimal or
  /// hexadecimal input string whose value was too large to represent
  /// as a finite `Double` instance returned `nil` instead of
  /// `Double.infinity`.
  ///
  /// - Parameter text: An input string to convert to a `Double?` instance.
  ///
  @inlinable
  // This is inlinable because the unspecialized generic takes a protocol
  // argument; inlining might be able to specialize away the existential.
  public init?<S: StringProtocol>(_ text: S) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/FloatingPointParsing.swift.gyb", line: 183)
    #if $Embedded
      self.init(Substring(text))
    #else
    if #available(macOS 11.0, iOS 14.0, watchOS 7.0, tvOS 14.0, *) {
      // On SwiftStdlib 5.3 and later, we can just delegate to the
      // init(_:Substring) initializer:
      self.init(Substring(text))
      return
    } else {
      // When running on SwiftStdlib <5.3, we can't just delegate to
      // the init(_:Substring) initializer, so we have to inline the whole thing...

      // This means we must preserve the _swift_stdlib_strto{f,d,ld}_clocale
      // ABI for as long as we support code compiled for Swift < 5.3, which
      // includes macOS < 11.0, iOS/tvOS < 14.0, or watchOS < 7.0

      self = 0.0
      let success = unsafe _withUnprotectedUnsafeMutablePointer(to: &self) { p -> Bool in
        unsafe text.withCString { chars -> Bool in
          switch unsafe chars[0] {
          case 9, 10, 11, 12, 13, 32:
            return false // Reject leading whitespace
          case 0:
            return false // Reject empty string
          default:
            break
          }
          let endPtr = unsafe _swift_stdlib_strtod_clocale(chars, p)
          // Succeed only if endPtr points to end of C string
          return unsafe endPtr != nil && endPtr![0] == 0
        }
      }
      if !success {
        return nil
      }
    }
    #endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/FloatingPointParsing.swift.gyb", line: 221)
  }

  // Various entry points that take concrete types.  Note that these
  // are deliberately NOT inlinable:
  // * There is no performance advantage to inlining
  // * There is a code size disadvantage to inlining
  // * We don't want to use the `StringProtocol` API for these common cases as
  //   that pessimizes either performance or code size depending on whether it
  //   gets inlined.

  // TODO: Expose a concrete `String` API to optimize the common case
  /*
  @available(SwiftStdlib 6.4, *)
  public init?(_ text: String) {
    if let d = parse_float(text.utf8.span) {
      self = d
    } else {
      return nil
    }
  }
  */

  // TODO: Expose Span-taking API publicly
  // TODO: Some applications would like to restrict the patterns supported
  // here. We could do that by adding an option set here that indicates
  // the supported patterns, or we could expose additional entry points to
  // support common use cases (e.g., JSON).
  /*
  @available(SwiftStdlib 6.4, *)
  public init?(_ text: Span<UInt8>) {
    if let d = parse_float(text) {
      self = d
    } else {
      return nil
    }
  }
  */

  // Use the all-Swift `parse_float64()` implementation for Float16/32/64
  @available(SwiftStdlib 5.3, *)
  public init?(_ text: Substring) {
  #if _pointerBitWidth(_16)
    // Always fail on 16-bit targets
    return nil
  #else
    var mutableText = text
    let parsed: Double?
    parsed = mutableText.withUTF8 { chars -> Double? in
      unsafe parse_float64(chars.span)
    }

    if let parsed {
      self = parsed
    } else {
      return nil
    }
  #endif
  }
}


// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/FloatingPointParsing.swift.gyb", line: 285)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/FloatingPointParsing.swift.gyb", line: 49)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/FloatingPointParsing.swift.gyb", line: 51)
#if !(os(Windows) || os(Android) || ($Embedded && !os(Linux) && !os(anyAppleOS))) && (arch(i386) || arch(x86_64))
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/FloatingPointParsing.swift.gyb", line: 55)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/FloatingPointParsing.swift.gyb", line: 59)
extension Float80: LosslessStringConvertible {
  /// Creates a new instance from the given string.
  ///
  /// The string passed as `text` can represent a real number in decimal or
  /// hexadecimal format or can be in a special format representing infinity
  /// or NaN ("not a number"). If `text` is not in a recognized format,
  /// the optional initializer will fail and return `nil`.
  ///
  /// The `text` string consists of an optional
  /// plus or minus sign character (`+` or `-`)
  /// followed by one of the following:
  ///
  /// - A *decimal string* contains a significand consisting of one
  ///   or more decimal digits that may include a decimal point:
  ///
  ///       let c = Float80("-1.0")
  ///       // c == -1.0
  ///
  ///       let d = Float80("28.375")
  ///       // d == 28.375
  ///
  ///   A decimal string may also include an exponent following the
  ///   significand, indicating the power of 10 by which the significand should
  ///   be multiplied. If included, the exponent is separated by a single
  ///   character, `e` or `E`, and consists of an optional plus or minus sign
  ///   character and a sequence of decimal digits.
  ///
  ///       let e = Float80("2837.5e-2")
  ///       // e == 28.375
  ///
  /// - A *hexadecimal string* contains a significand consisting of
  ///   `0X` or `0x` followed by one or more hexadecimal digits that may
  ///   include a decimal point.
  ///
  ///       let f = Float80("0x1c.6")
  ///       // f == 28.375
  ///
  ///   A hexadecimal string may also include an exponent
  ///   indicating the power of 2 by which the significand should
  ///   be multiplied. If included, the exponent is separated by a single
  ///   character, `p` or `P`, and consists of an optional plus or minus sign
  ///   character and a sequence of decimal digits.
  ///
  ///       let g = Float80("0x1.c6p4")
  ///       // g == 28.375
  ///
  /// - The input strings `"inf"` or `"infinity"` (case insensitive)
  ///   are converted to an infinite result:
  ///
  ///       let i = Float80("inf")
  ///       // i == Float80.infinity
  ///
  ///       let j = Float80("-Infinity")
  ///       // j == -Float80.infinity
  ///
  /// - An input string of `"nan"` (case insensitive) is converted
  ///   into a *NaN* value:
  ///
  ///       let n = Float80("-nan")
  ///       // n?.isNaN == true
  ///       // n?.sign == .minus
  ///
  ///   A NaN string may also include a payload in parentheses following the
  ///   `"nan"` keyword. The payload consists of a sequence of decimal digits,
  ///   or the characters `0X` or `0x` followed by a sequence of hexadecimal
  ///   digits. If the payload contains any other characters, it is ignored.
  ///   If the value of the payload is larger than can be stored as the
  ///   payload of a `Float80.nan`, the least significant bits are used.
  ///
  ///       let p = Float80("nan(0x10)")
  ///       // p?.isNaN == true
  ///       // String(p!) == "nan(0x10)"
  ///
  /// - An input string of `"snan"` (case insensitive) is converted
  ///   into a *signaling NaN* value.  This form permits an optional
  ///   payload in the same format as for a non-signaling NaN.
  ///
  /// A string in any other format than those described above
  /// or containing additional characters
  /// results in a `nil` value. For example, the following conversions
  /// result in `nil`:
  ///
  ///       Float80(" 5.0")      // Includes whitespace
  ///       Float80("±2.0")      // Invalid character
  ///       Float80("0x1.25e4")  // Incorrect exponent format
  ///
  /// A decimal or hexadecimal string is converted to a `Float80`
  /// instance using the IEEE 754 roundTiesToEven (default) rounding
  /// attribute.
  /// Values with absolute value smaller than one-half of `Float80.leastNonzeroMagnitude`
  /// are rounded to plus or minus zero.
  /// Values with absolute value larger than `Float80.greatestFiniteMagnitude`
  /// are rounded to plus or minus infinity.
  ///
  ///       let y = Float80("1.23e-9999")
  ///       // y == 0.0
  ///       // y?.sign == .plus
  ///
  ///       let z = Float80("-7.89e-7206")
  ///       // z == -0.0
  ///       // z?.sign == .minus
  ///
  ///       let r = Float80("1.23e17802")
  ///       // r == Float80.infinity
  ///
  ///       let s = Float80("-7.89e7206")
  ///       // s == Float80.-infinity
  ///
  /// - Note:  Prior to Swift 5.4, a decimal or
  /// hexadecimal input string whose value was too large to represent
  /// as a finite `Float80` instance returned `nil` instead of
  /// `Float80.infinity`.
  ///
  /// - Parameter text: An input string to convert to a `Float80?` instance.
  ///
  @inlinable
  // This is inlinable because the unspecialized generic takes a protocol
  // argument; inlining might be able to specialize away the existential.
  public init?<S: StringProtocol>(_ text: S) {
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/FloatingPointParsing.swift.gyb", line: 183)
    #if $Embedded
      self.init(Substring(text))
    #else
    if #available(macOS 11.0, iOS 14.0, watchOS 7.0, tvOS 14.0, *) {
      // On SwiftStdlib 5.3 and later, we can just delegate to the
      // init(_:Substring) initializer:
      self.init(Substring(text))
      return
    } else {
      // When running on SwiftStdlib <5.3, we can't just delegate to
      // the init(_:Substring) initializer, so we have to inline the whole thing...

      // This means we must preserve the _swift_stdlib_strto{f,d,ld}_clocale
      // ABI for as long as we support code compiled for Swift < 5.3, which
      // includes macOS < 11.0, iOS/tvOS < 14.0, or watchOS < 7.0

      self = 0.0
      let success = unsafe _withUnprotectedUnsafeMutablePointer(to: &self) { p -> Bool in
        unsafe text.withCString { chars -> Bool in
          switch unsafe chars[0] {
          case 9, 10, 11, 12, 13, 32:
            return false // Reject leading whitespace
          case 0:
            return false // Reject empty string
          default:
            break
          }
          let endPtr = unsafe _swift_stdlib_strtold_clocale(chars, p)
          // Succeed only if endPtr points to end of C string
          return unsafe endPtr != nil && endPtr![0] == 0
        }
      }
      if !success {
        return nil
      }
    }
    #endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/FloatingPointParsing.swift.gyb", line: 221)
  }

  // Various entry points that take concrete types.  Note that these
  // are deliberately NOT inlinable:
  // * There is no performance advantage to inlining
  // * There is a code size disadvantage to inlining
  // * We don't want to use the `StringProtocol` API for these common cases as
  //   that pessimizes either performance or code size depending on whether it
  //   gets inlined.

  // TODO: Expose a concrete `String` API to optimize the common case
  /*
  @available(SwiftStdlib 6.4, *)
  public init?(_ text: String) {
    if let d = parse_float(text.utf8.span) {
      self = d
    } else {
      return nil
    }
  }
  */

  // TODO: Expose Span-taking API publicly
  // TODO: Some applications would like to restrict the patterns supported
  // here. We could do that by adding an option set here that indicates
  // the supported patterns, or we could expose additional entry points to
  // support common use cases (e.g., JSON).
  /*
  @available(SwiftStdlib 6.4, *)
  public init?(_ text: Span<UInt8>) {
    if let d = parse_float(text) {
      self = d
    } else {
      return nil
    }
  }
  */

  // Use the all-Swift `parse_float80()` implementation for Float16/32/64
  @available(SwiftStdlib 5.3, *)
  public init?(_ text: Substring) {
  #if _pointerBitWidth(_16)
    // Always fail on 16-bit targets
    return nil
  #else
    var mutableText = text
    let parsed: Float80?
    parsed = mutableText.withUTF8 { chars -> Float80? in
      unsafe parse_float80(chars.span)
    }

    if let parsed {
      self = parsed
    } else {
      return nil
    }
  #endif
  }
}


// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/FloatingPointParsing.swift.gyb", line: 283)
#endif
// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/FloatingPointParsing.swift.gyb", line: 285)

// ###sourceLocation(file: "/private/tmp/claude-501/s/663784702632/scratchpad/swift/stdlib/public/core/FloatingPointParsing.swift.gyb", line: 287)

// Local Variables:
// eval: (read-only-mode 1)
// End:
