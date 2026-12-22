// Size, stride and alignment of types, and of optionals around them, which shows how many
// patterns each has to spare. No values of these types: some aren't trivial.

@inline(never) func row<T: ~Copyable>(_ label: StaticString, _ type: T.Type) {
    puts(label)
    func put(_ a: Int, _ b: Int, _ c: Int) { puts(" "); printHex(UInt64(a) << 32 | UInt64(b) << 8 | UInt64(c)) }
    put(MemoryLayout<T>.size, MemoryLayout<T>.stride, MemoryLayout<T>.alignment)
    put(MemoryLayout<T?>.size, MemoryLayout<T?>.stride, MemoryLayout<T?>.alignment)
    put(MemoryLayout<T???>.size, MemoryLayout<T???>.stride, MemoryLayout<T???>.alignment)
    newline()
}

class Node { var next: Node? = nil; var n = 0 }
struct Empty {}
struct Tail { var a: Int, b: UInt8 }
struct AfterTail { var t: Tail, c: UInt8 }
struct Flags { var a: Bool, b: UInt16, c: Bool }
struct Holder<T> { var a: UInt8, t: T, b: Bool }
struct Resource: ~Copyable { var fd: Int32; deinit {} }
struct Bits3 { var a: Plain, b: Plain, c: Plain }
enum Plain { case a, b, c }
enum Single { case only }
enum Never2 {}
enum Two { case node(Node), other(Node) }
enum Mixed { case node(Node), number(Int), none }
enum Payload { case a(UInt8), b(Tail), c, d, e }
enum Spare { case a(Flags), b(Bool), c }
enum Deep { case a(Payload), b(Payload?), c }
indirect enum Tree { case leaf, node(Tree, Tree), number(Int) }
enum Fault: Error { case a, b(Int) }
protocol Shape: AnyObject {}

row("Bool", Bool.self)
row("Int8", Int8.self)
row("Int", Int.self)
row("Double", Double.self)
row("Float", Float.self)
row("UInt128", UInt128.self)
row("Empty", Empty.self)
row("Tail", Tail.self)
row("AfterTail", AfterTail.self)
row("Flags", Flags.self)
row("Holder<Bool>", Holder<Bool>.self)
row("Holder<Tail>", Holder<Tail>.self)
row("Holder<Node>", Holder<Node>.self)
row("Holder<UInt128>", Holder<UInt128>.self)
row("Resource", Resource.self)
row("Bits3", Bits3.self)
row("Plain", Plain.self)
row("Single", Single.self)
row("Never2", Never2.self)
row("Two", Two.self)
row("Mixed", Mixed.self)
row("Payload", Payload.self)
row("Spare", Spare.self)
row("Deep", Deep.self)
row("Tree", Tree.self)
row("Fault", Fault.self)
row("Node", Node.self)
row("Shape", (any Shape).self)
row("unmanaged", Unmanaged<Node>.self)
row("pointer", UnsafePointer<Int>.self)
row("buffer", UnsafeBufferPointer<Int>.self)
row("raw buffer", UnsafeRawBufferPointer.self)
row("String", String.self)
row("Character", Character.self)
row("Substring", Substring.self)
row("StaticString", StaticString.self)
row("Array", [Int].self)
row("Dictionary", [Int: Int].self)
row("function", (() -> Void).self)
row("C function", (@convention(c) () -> Void).self)
row("metatype", Int.Type.self)
row("tuple", (UInt8, Int32, Bool).self)
row("tuple of tuples", ((UInt8, Int32), Bool, (Bool, Bool)).self)
row("InlineArray<3, Tail>", InlineArray<3, Tail>.self)
row("InlineArray<0, Int>", InlineArray<0, Int>.self)
row("InlineArray<5, Bool>", InlineArray<5, Bool>.self)
row("SIMD4<Float>", SIMD4<Float>.self)
row("Range", Range<Int>.self)
row("ClosedRange", ClosedRange<UInt8>.self)
row("Unicode.Scalar", Unicode.Scalar.self)
