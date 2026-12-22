// The Swift side of upstream's include/swift/Basic/BasicBridging.h.

public struct BridgedArrayRef {
  public let data: UnsafeRawPointer?
  public let count: Int
  public init() { data = nil; count = 0 }
  public init(data: UnsafeRawPointer?, count: Int) { self.data = data; self.count = count }
  public var isEmpty: Bool { count == 0 }
}

/// Bytes that someone else owns: a literal, or a context's interned string.
public struct BridgedStringRef {
  public let data: UnsafePointer<UInt8>?
  public let count: Int
  public init() { data = nil; count = 0 }
  public init(data: UnsafePointer<UInt8>?, count: Int) { self.data = data; self.count = count }
  public init(_ s: StaticString) { data = s.utf8Start; count = s.utf8CodeUnitCount }
  public var isEmpty: Bool { count == 0 }

  public func write(_ os: BridgedOStream) { os.write(self) }

  func isSame(_ other: BridgedStringRef) -> Bool {
    if count != other.count { return false }
    if data == other.data { return true }
    for i in 0 ..< count where data![i] != other.data![i] { return false }
    return true
  }
}

/// Upstream hands out malloc'ed C strings here; ours is a Swift string.
public struct BridgedOwnedString {
  let string: String
  init(_ s: String) { string = s }
  public var isEmpty: Bool { string.isEmpty }
  public func destroy() {}
}

/// Where `BridgedOStream.write` goes: text collected in memory.
public final class NsilTextStream {
  public private(set) var text = ""
  public init() {}
  public func append(_ s: String) { text += s }
}

public struct BridgedOStream {
  let stream: NsilTextStream?   // nil: the debug stream, which prints
  public init(_ stream: NsilTextStream) { self.stream = stream }
  fileprivate init() { stream = nil }

  public func write(_ s: BridgedStringRef) {
    if let stream { stream.append(String(s)) } else { print(String(s), terminator: "") }
  }
  public func newLine() {
    if let stream { stream.append("\n") } else { print("") }
  }
  public func flush() {}
}

public func Bridged_dbgs() -> BridgedOStream { BridgedOStream() }
public func Bridged_isDebugFlagEnabled() -> Bool { false }
public func Bridged_isCurrentDebugType(_ type: BridgedStringRef) -> Bool { false }

public struct BridgedOptionalInt: ExpressibleByNilLiteral {
  public let value: Int
  public let hasValue: Bool
  public init(nilLiteral: ()) { value = 0; hasValue = false }
  public init(_ v: Int) { value = v; hasValue = true }
}

public typealias SwiftInt = Int

/// The C++ namespace, as upstream's Swift code spells it.
public enum swift {
  /// A position in a source file. 0 is invalid; clients choose what the number means
  /// (lib/nativesil only stores it).
  public struct SourceLoc: Equatable {
    public let position: UInt64
    public init() { position = 0 }
    public init(position: UInt64) { self.position = position }
    public func isValid() -> Bool { position != 0 }
    /// Passes compare this; nobody may read through it.
    public var raw: UnsafeRawPointer? { UnsafeRawPointer(bitPattern: UInt(truncatingIfNeeded: position)) }
  }

  public struct SourceRange {
    public let start: SourceLoc
    public let end: SourceLoc
    public init(start: SourceLoc) { self.start = start; end = start }
  }

  /// An interned name: equal names of one context have equal pointers.
  public struct Identifier: Equatable, Hashable, CustomStringConvertible {
    let ptr: UnsafePointer<UInt8>?
    let length: Int
    public init() { ptr = nil; length = 0 }
    init(interned s: BridgedStringRef) { ptr = s.isEmpty ? nil : s.data; length = s.count }
    public var raw: UnsafeRawPointer? { UnsafeRawPointer(ptr) }
    public func empty() -> Bool { length == 0 }
    public var isEmpty: Bool { length == 0 }
    public func str() -> BridgedStringRef { BridgedStringRef(data: ptr, count: length) }
    public var description: String { String(str()) }
    public static func == (a: Identifier, b: Identifier) -> Bool { a.ptr == b.ptr }
    public func hash(into hasher: inout Hasher) { hasher.combine(ptr) }
  }

  public enum AccessLevel: UInt8 { case Private, FilePrivate, Internal, Package, Public, Open }
  public enum GenericTypeParamKind: UInt8 { case type, pack, value }
  /// How often a closure may be called. Absent: any number of times.
  public enum ExecutionSemantics: UInt8 { case atMostOnce, once }

  /// Diagnostics are identified by upstream's names; see nsil_diagnostics.swift.
  public typealias DiagID = NsilDiagID
}

public struct BridgedOptionalExecutionSemantics {
  public let hasValue: Bool
  public let value: swift.ExecutionSemantics
  init(_ v: swift.ExecutionSemantics?) { hasValue = v != nil; value = v ?? .atMostOnce }
}
