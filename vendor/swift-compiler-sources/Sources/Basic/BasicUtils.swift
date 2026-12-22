//===--- Utils.swift - Some bridging utilities ----------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2022 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for the list of Swift project authors
//
//===----------------------------------------------------------------------===//

// @_exported import BasicBridging

// The assert and precondition overloads are not vendored: Swift's own are used.

//===----------------------------------------------------------------------===//
//                            Debugging Utilities
//===----------------------------------------------------------------------===//

public func debugLog(prefix: Bool = true, _ message: @autoclosure () -> String) {
  let formatted = (prefix ? "### " : "") + message()
  formatted._withBridgedStringRef { ref in
    Bridged_dbgs().write(ref)
  }
  Bridged_dbgs().newLine()
}

/// The Swift equivalent of C++'s `LLVM_DEBUG(llvm::dbgs() << ...)`.
///
/// Checks if debugging is enabled for the given type (via `-debug-only=<type>`)
/// and if so, evaluates and prints the message.
///
/// Usage:
/// ```
/// private func log(_ message: @autoclosure () -> String) {
///   llvmDebug("my-pass-name", message())
/// }
/// ```
///
/// Or directly:
/// ```
/// llvmDebug("my-pass", "found \(thing)")
/// ```
public func llvmDebug(_ type: StaticString, _ message: @autoclosure () -> String) {
  if _slowPath(Bridged_isDebugFlagEnabled()) {
    let ref = BridgedStringRef(data: type.utf8Start, count: type.utf8CodeUnitCount)
    if Bridged_isCurrentDebugType(ref) {
      debugLog(message())
    }
  }
}

/// Let's lldb's `po` command not print any "internal" properties of the conforming type.
///
/// This is useful if the `description` already contains all the information of a type instance.
public protocol NoReflectionChildren { }

//===----------------------------------------------------------------------===//
//                              StringRef
//===----------------------------------------------------------------------===//

public struct StringRef : CustomStringConvertible, NoReflectionChildren, ExpressibleByStringLiteral {
  public let _bridged: BridgedStringRef

  public init(bridged: BridgedStringRef) { self._bridged = bridged }

  public init(stringLiteral: StaticString) {
    self._bridged = BridgedStringRef(data: stringLiteral.utf8Start, count: stringLiteral.utf8CodeUnitCount)
  }

  public var string: String { String(_bridged)  }
  public var description: String { string }

  public var count: Int {
    _bridged.count
  }

  public subscript(index: Int) -> UInt8 {
    let buffer = UnsafeBufferPointer<UInt8>(start: _bridged.data, count: count)
    return buffer[index]
  }

  public func startsWith(_ prefix: StaticString) -> Bool {
    return prefix.withUTF8Buffer { (prefixBuffer: UnsafeBufferPointer<UInt8>) in
      if count < prefixBuffer.count {
        return false
      }
      let buffer = UnsafeBufferPointer<UInt8>(start: _bridged.data, count: prefixBuffer.count)
      return buffer.elementsEqual(prefixBuffer, by: ==)
    }
  }

  /// This overload is disfavored to make sure that it's only used for cases that don't involve literals, for that
  /// `==(StringRef, StaticString) -> Bool` is preferred. Otherwise these overloads are
  /// going to be ambiguous because both StringRef, StaticString conform to `ExpressibleByStringLiteral`.
  @_disfavoredOverload
  public static func ==(lhs: StringRef, rhs: StringRef) -> Bool {
    let lhsBuffer = UnsafeBufferPointer<UInt8>(start: lhs._bridged.data, count: lhs.count)
    let rhsBuffer = UnsafeBufferPointer<UInt8>(start: rhs._bridged.data, count: rhs.count)
    if lhsBuffer.count != rhsBuffer.count { return false }
    return lhsBuffer.elementsEqual(rhsBuffer, by: ==)
  }

  public static func ==(lhs: StringRef, rhs: StaticString) -> Bool {
    let lhsBuffer = UnsafeBufferPointer<UInt8>(start: lhs._bridged.data, count: lhs.count)
    return rhs.withUTF8Buffer { (rhsBuffer: UnsafeBufferPointer<UInt8>) in
      if lhsBuffer.count != rhsBuffer.count { return false }
      return lhsBuffer.elementsEqual(rhsBuffer, by: ==)
    }
  }
  
  public static func !=(lhs: StringRef, rhs: StaticString) -> Bool { !(lhs == rhs) }
  public static func !=(lhs: StringRef, rhs: StringRef) -> Bool { !(lhs == rhs) }

  public static func ~=(pattern: StaticString, value: StringRef) -> Bool { value == pattern }
}

//===----------------------------------------------------------------------===//
//                            Bridging Utilities
//===----------------------------------------------------------------------===//

extension String {
  public func _withBridgedStringRef<T>(_ c: (BridgedStringRef) -> T) -> T {
    var str = self
    return str.withUTF8 { buffer in
      return c(BridgedStringRef(data: buffer.baseAddress, count: buffer.count))
    }
  }

  public init(_ s: BridgedStringRef) {
    let buffer = UnsafeBufferPointer<UInt8>(start: s.data, count: s.count)
    self.init(decoding: buffer, as: UTF8.self)
  }

  public init(taking s: BridgedOwnedString) {
    self = s.string
  }
}

extension Array {
  public func withBridgedArrayRef<T>(_ c: (BridgedArrayRef) -> T) -> T {
    return withUnsafeBytes { buf in
      return c(BridgedArrayRef(data: buf.baseAddress, count: count))
    }
  }
}

public typealias SwiftObject = UnsafeMutablePointer<BridgedSwiftObject>

extension UnsafeMutablePointer where Pointee == BridgedSwiftObject {
  public init<T: AnyObject>(_ object: T) {
    let ptr = unsafeBitCast(object, to: UnsafeMutableRawPointer.self)
    self = ptr.bindMemory(to: BridgedSwiftObject.self, capacity: 1)
  }

  public func getAs<T: AnyObject>(_ objectType: T.Type) -> T {
    return unsafeBitCast(self, to: T.self)
  }
}

extension Optional where Wrapped == UnsafeMutablePointer<BridgedSwiftObject> {
  public func getAs<T: AnyObject>(_ objectType: T.Type) -> T? {
    if let pointer = self {
      return pointer.getAs(objectType)
    }
    return nil
  }
}

extension BridgedArrayRef {
  public func withElements<T, R>(ofType ty: T.Type, _ c: (UnsafeBufferPointer<T>) -> R) -> R {
    let start = data?.assumingMemoryBound(to: ty)
    let buffer = UnsafeBufferPointer(start: start, count: count)
    return c(buffer)
  }
}

//===----------------------------------------------------------------------===//
//                            Sequence Utilities
//===----------------------------------------------------------------------===//

/// RandomAccessCollection which bridges to some C++ array.
///
/// It fixes the default reflection for bridged random access collections, which usually have a
/// `bridged` stored property.
/// Conforming to this protocol displays the "real" children  not just `bridged`.
public protocol BridgedRandomAccessCollection : RandomAccessCollection {
}
