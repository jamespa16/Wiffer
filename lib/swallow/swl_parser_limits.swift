// Limits on the vendored parser's own recursion and work
// (vendor/swift-syntax/PATCHES.md patch 15).
//
// Upstream's `maximumNestingLevel` counts open brackets, and is checked where
// bracketed constructs start. Much of the parser recurses without a bracket
// (`- - - x`, `try try x`, `else if` chains, `a -> b -> c`, `a ? b ? c`), or
// brackets it never checks (`A<A<A<`), and its lookahead, which decides what a
// token starts, isn't limited at all. So every cycle of calls in the parser goes
// through a function that counts itself in `recursionLevel`, and lookahead
// inherits the count.
//
// The lookahead also backtracks: `actor actor actor ...` takes time exponential in
// its length, and one unclosed bracket per line quadratic time.
// `LookaheadTracker.steps` counts tokens looked at, and a parse that looks at far
// more of them than the file can hold is given up.
//
// Giving up means: the rest of the file becomes unexpected nodes before the end
// of file token, marked as upstream marks a nesting overflow, and the parser winds
// down as at the end of a truncated file. The tree still prints back exactly.

extension Parser {
    /// Counted calls allowed for each level of `maximumNestingLevel`. Some
    /// constructs take one a level, some four, so it is this limit that ends most
    /// deep nesting (swl_frontend_limits.swift).
    static var recursionPerNestingLevel: Int { 2 }

    /// Tokens the parse and its lookahead may look at in a file of `byteCount`. No
    /// file in this repo of any size needs more than one a byte.
    static func maximumSteps(forSourceOf byteCount: Int) -> Int { byteCount &* 8 &+ 65536 }

    /// `maximumNestingLevel` as a limit on `recursionLevel`.
    var maximumRecursionLevel: Int { maximumNestingLevel &* Parser.recursionPerNestingLevel }

    var isOverLimit: Bool {
        recursionLevel > maximumRecursionLevel || lexemes.lookaheadTracker.pointee.isOverLimit
    }

    /// Counts a call that can recurse. Pair with `leaveRecursion()` in a `defer`.
    /// Past the limit it skips to the end of the file, so call it before looking
    /// at the current token.
    @inline(__always)
    mutating func enterRecursion() {
        recursionLevel += 1
        if isOverLimit { giveUp() }
    }

    @inline(__always)
    mutating func leaveRecursion() { recursionLevel -= 1 }

    @inline(never)
    private mutating func giveUp() {
        if at(.endOfFile) { return }
        skippedTokens = consumeRemainingTokens()
    }
}

extension Parser.Lookahead {
    /// Counts a call that can recurse. False past the limit: the caller must
    /// return at once (still leaving).
    @inline(__always)
    mutating func enterRecursion() -> Bool {
        recursionLevel += 1
        return recursionLevel <= maximumRecursionLevel && !lexemes.lookaheadTracker.pointee.isOverLimit
    }

    @inline(__always)
    mutating func leaveRecursion() { recursionLevel -= 1 }
}

extension LookaheadTracker {
    var isOverLimit: Bool { steps > maximumSteps }
}
