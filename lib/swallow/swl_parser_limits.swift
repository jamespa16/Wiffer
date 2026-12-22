// Limits on the vendored parser's own recursion and work
// (vendor/swift-syntax/PATCHES.md patch 15).
//
// Upstream's `maximumNestingLevel` counts open brackets, and is checked where
// bracketed constructs start. Much of the parser recurses without a bracket
// (`- - - x`, `try try x`, `else if` chains, `a -> b -> c`, `a ? b ? c`), or
// brackets it never checks (`A<A<A<`), and its lookahead, which decides what a
// token starts, isn't limited at all. So every cycle of calls in the parser goes
// through a function that counts itself in `LookaheadTracker.recursionLevel`, which
// lookahead shares.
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

    var isOverLimit: Bool { lexemes.lookaheadTracker.pointee.isOverLimit }

    /// Counts a call that can recurse. Pair with `leaveRecursion()` in a `defer`.
    /// Past the limit it skips to the end of the file, so call it before looking
    /// at the current token.
    @inline(__always)
    mutating func enterRecursion() {
        countRecursion()
        if isOverLimit { giveUp() }
    }

    /// Only counts: for calls that check the limit themselves, their own way.
    @inline(__always)
    func countRecursion() { lexemes.lookaheadTracker.pointee.recursionLevel += 1 }

    @inline(__always)
    func leaveRecursion() { lexemes.lookaheadTracker.pointee.recursionLevel -= 1 }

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
    func enterRecursion() -> Bool {
        lexemes.lookaheadTracker.pointee.recursionLevel += 1
        return !lexemes.lookaheadTracker.pointee.isOverLimit
    }

    @inline(__always)
    func leaveRecursion() { lexemes.lookaheadTracker.pointee.recursionLevel -= 1 }
}

extension LookaheadTracker {
    var isOverLimit: Bool { steps > maximumSteps || recursionLevel > maximumRecursionLevel }
}
