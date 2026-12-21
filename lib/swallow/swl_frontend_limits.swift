/// What the front end refuses to go beyond.
public struct SwlLimits {
    /// Open brackets around any point of a file; also, times 4, the depth of the
    /// parser's own calls (swl_parser_limits.swift).
    public var nesting = 256
    /// Height of the tree `#if` removal and operator folding will leave.
    public var treeHeight = 1024
    /// Bytes in one file. (Tree positions are 32-bit.)
    public var fileSize = 64 << 20
    /// Diagnostics kept for one file.
    public var diagnostics = 1000

    public init() {}
}
