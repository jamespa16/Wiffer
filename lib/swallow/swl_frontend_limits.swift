/// What the front end refuses to go beyond.
public struct SwlLimits {
    /// Open brackets around any point of a file; also, times
    /// `Parser.recursionPerNestingLevel`, the depth of the parser's own calls.
    public var nesting = 96
    /// Height of the tree that `#if` removal and operator folding will leave.
    public var treeHeight = 768
    /// Bytes in one file. (Tree positions are 32-bit.)
    public var fileSize = 64 << 20
    /// Diagnostics for one file; then one more says so. A fix-it can take memory in
    /// proportion to the file until it is reported.
    public var diagnostics = 200

    public init() {}

    /// Limits for a stack of `stack` bytes; the defaults are for 1 MiB.
    public init(stack: Int) {
        let kilobytes = max(stack >> 10, 64)
        nesting = max(8, nesting * kilobytes >> 10)
        treeHeight = max(64, treeHeight * kilobytes >> 10)
    }
}
