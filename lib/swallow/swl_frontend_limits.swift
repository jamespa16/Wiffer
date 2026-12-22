// Limits on what one file can make the front end use, and why they are what they
// are. The parser and everything that walks the tree afterwards are recursive, and
// a Wiffer program has 1 MiB of stack and a guard page (fixed; SH11 is to raise it).
//
// Stack bytes for each level of nesting, the worst constructs, measured on the
// arm64 host at -Osize (WIFFER_SWALLOW_STACK=1 prints the whole table:
// tests/frontend_tests_limits.swift). The x86_64 build's frames are 1% larger on
// average over the parser's and the walks' functions of 96 bytes or more, and at
// most 29%. "levels" is what one level of nesting adds to the tree's height.
//
//   construct                  parse  #if eval  remove #if  fold  format  levels
//   throws(throws(             4432       560        1056      0    1056       5
//   switch                     4400       672        1424      0    1248       6
//   attributed types @a(b: T   4096       672        1360      0    1248       6
//   tuple types ((             3984       324         624      0     624       3
//   trailing closures          3360       448         944      0     864       4
//   array literals [[          3040       336         624      0     624       3
//   lookahead a<((             2832       287         624      0     816       3
//   if, while                  2880       614        1136      0    1056       5
//   struct A { func f() {      2336       448         896      0     816       4
//   parentheses with +         1808       560        1056   1344     864       6
//   function types a -> b      1920       159         432      0     560       2
//   a ?? b ?? c, a = b = c        0         0           0    688     304       1
//   else if                     128         0         189      0     266       1
//   a.b.c                         0         0         175      0     304       1
//   #if c && d (condition)        0      1840           0      0       0       3
//
// Diagnostics take at most 1376 a level (`@abi(var`), printing the tree 640, and
// freeing it 512 (sequences and `#if`s in it).
//
// With 96 brackets, 192 counted parser calls and a tree of height 768, that is up to
// 768 * 688 bytes = 516 KiB after parsing, and in the parser 96 * 4432 bytes = 416
// KiB in brackets, or 192 calls of about 2900 = 544 KiB for what takes one a level
// (`A<A<A<`, arrays, tuples). The tests of the limits print the most they used. In 960 files here the parser needed 48 of the 96 at most, and all but
// one 28; the tallest tree is 115.
//
// For a larger stack use `SwlLimits(stack:)`: 8 MiB allows 768 brackets and a tree
// of height 6144.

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
