#!/usr/bin/env python3
"""Does Swallow's solver work much harder than swiftc's where expressions get longer?

    growth.py [WORD...]     all families, or those with one of the words in them

A family is an expression of n equal parts. Ours counts steps (`SwlExprChecker.maxWork` is
the limit), swiftc scopes (`-debug-constraints`); for 3 and for 6 parts a scope should cost
about the same number of steps. Where it doesn't, the order in which something is tried or
given up differs, which a comparison of the trees can't show: an expression that is linear
in swiftc and exponential in ours is right until it is "too complex".

Takes about ten minutes. Run from the repository after `compare.sh --part build`;
`$FACTS`: the checker (build/oracle/swallow-facts).
"""
import os
import re
import signal
import subprocess
import sys
import tempfile
import threading

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import oracle  # noqa: E402

PRELUDE = 'struct St { var a = 1, b = 2.0, s = ""; func m(_ x: Int) -> Int { x } }\n'
# Parameters and what is before, a part with `#` for its number, what is between, and after.
FAMILIES = r'''
_ i: Int, _ s: inout [UInt8]) { s[¦#¦ + ¦] = i > 1 ? 1 : 2 }
_ i: Int, _ s: inout [Int]) { s[¦i * #¦ + ¦] += 5 }
_ i: Int, _ d: inout [Int: Int]) { d[¦#¦ + ¦] = 5 }
_ i: Int, _ d: inout [String: Double]) { d["a"] = ¦#¦ + ¦ }
_ i: Int, _ d: inout [String: [Int]]) { d["a", default: []].append(¦#¦ + ¦) }
_ i: Int) { let x = [¦(#, "a", 1.5)¦, ¦]; _ = x }
_ i: Int) { let x = [¦[#, i]¦, ¦]; _ = x }
_ i: Int) { let x = [¦"a#": [#, 2.5]¦, ¦]; _ = x }
_ i: Int) { let x = [¦"a#": (#, i)¦, ¦]; _ = x }
_ i: Int) { let x: [String: (Int, Double)] = [¦"a#": (#, 1)¦, ¦]; _ = x }
_ i: Int) { let x = [¦{ $0 + # }¦, ¦] as [(Int) -> Int]; _ = x }
_ i: Int) { let x = [¦{ (a: Int) in a + # }¦, ¦]; _ = x }
_ i: Int) { _ = [1]¦.map { $0 + # }¦¦ }
_ i: Int) { _ = [1]¦.map { Double($0) * # }.map { Int($0) }¦¦ }
_ s: String) { _ = ¦s¦ + "," + ¦ }
_ s: String) { _ = ¦"\(s)#"¦ + ¦ }
_ s: String) { _ = "¦\(s.count + #)¦ ¦" }
_ i: Int) { _ = ¦min(i, #)¦ + ¦ }
_ i: Int, _ d: Double) { _ = ¦Double(i) * #.5¦ + ¦ }
_ i: Int, _ d: Double) { _ = ¦Double(i * #) / d¦ + ¦ }
_ i: Int, _ d: Double) { _ = ¦d * #¦ + ¦ }
_ i: Int, _ d: Double) { _ = ¦Int(d) * #¦ + ¦ }
_ i: Int?) { _ = ¦(i ?? #)¦ + ¦ }
_ i: Int?) { _ = ¦i¦ ?? ¦ }
_ i: Int) { _ = ¦(i == # ? 1 : 2)¦ + ¦ }
_ i: Int) { _ = ¦i == # ? 1 : ¦¦0 }
_ i: Int) { _ = ¦i == # ? "a" : ¦¦"b" }
_ i: Int) { let x = ¦i & # != 0¦ || ¦; _ = x }
_ i: UInt8) { let x: UInt64 = ¦UInt64(i) << #¦ | ¦; _ = x }
_ i: UInt8) { let x = ¦UInt64(i) << (# * 8)¦ | ¦; _ = x }
_ i: Int) { var x = 0; x = ¦-#¦ - ¦; _ = x }
_ i: Int) { let x: Float = ¦#.0¦ / ¦; _ = x }
_ i: Int) { let x: CInt = ¦#¦ * ¦; _ = x }
_ i: Int) { if ¦#¦ + ¦ == i { } }
_ i: Int) { if i == ¦#¦ + ¦ { } }
_ i: Int) { while i < ¦#¦ * ¦ { } }
_ i: Int) { for _ in 0..<(¦#¦ + ¦) { } }
_ i: Int) { for _ in stride(from: 0, to: ¦#¦ + ¦, by: 2) { } }
_ i: Int) -> [Int] { Array(repeating: 0, count: ¦#¦ + ¦) }
_ i: Int) -> [Int] { [Int](repeating: ¦#¦ + ¦, count: 5) }
_ i: St) { _ = ¦i.a * #¦ + ¦ }
_ i: St) { _ = ¦i.b * #¦ + ¦ }
_ i: St) { _ = ¦i.m(#)¦ + ¦ }
_ v: [Int]) { _ = ¦v.count * #¦ + ¦ }
_ v: [Int]) { _ = ¦v[#] * v.count¦ + ¦ }
_ v: [Int]) { _ = ¦(v.first ?? #)¦ + ¦ }
_ v: [Int]) { _ = ¦v.reduce(#, +)¦ + ¦ }
_ v: [Int]) { _ = ¦[#]¦ + ¦ }
_ v: [Int]) { _ = ¦[#]¦ + ¦ + v }
_ v: [UInt8]) -> [UInt8] { ¦[#, UInt8(v.count)]¦ + ¦ + v }
_ v: [UInt8]) -> [UInt8] { v + ¦[#]¦ + ¦ }
_ p: UnsafeRawPointer) { _ = ¦p.load(fromByteOffset: #, as: Int.self)¦ + ¦ }
_ x: Double, _ y: Double) { _ = ¦(x - #) * (x - #)¦ + ¦ }
_ x: Int, _ y: Int) { _ = ¦(x + #) % 4¦ == 1 && ¦ == 2 }
_ x: [String], _ y: Int) { _ = ¦x.contains("#")¦ && ¦ }
_ x: [String], _ y: Int) { _ = ¦x.filter { $0.count > # }.count¦ + ¦ }
_ i: Int) { _ = (¦{ i }()¦ + ¦) }
_ v: [Int]) { _ = ¦v.map { $0 + # }.count¦ + ¦ }
_ v: [Int]) { _ = ¦v.map { Double($0) }.reduce(0, +)¦ / ¦ }
_ v: [Int]) { _ = ¦v.max()!¦ - ¦ }
_ v: [Double]) { _ = ¦v.max()! * #¦ - ¦ }
_ v: [Double]) { let x: Double = ¦v.reduce(#, +) / Double(v.count)¦ - ¦; _ = x }
_ v: [Int]) { _ = ¦(v.isEmpty ? # : v[0])¦ + ¦ }
_ v: [Int]) { let x: Int = ¦(v.isEmpty ? # : 0)¦ + ¦; _ = x }
_ v: [Int]) { let x: Double = ¦(v.isEmpty ? # : 0.5)¦ * ¦; _ = x }
_ i: Int) { let x = ¦(i > # ? "a" : "")¦ + ¦; _ = x }
_ i: Int) { let x = "\(i)" + ¦(i > # ? "\(i)" : "")¦ + ¦; _ = x }
_ i: Int) { let x = ¦[i > # ? 1 : 2]¦ + ¦; _ = x }
_ i: Int) { let x = (¦i > # ? 1 : 2¦, ¦); _ = x }
_ i: Int) { let x = [¦i > # ? 1 : 2¦, ¦]; _ = x }
_ s: String) { let x = ¦s.split(separator: "a").count¦ + ¦; _ = x }
_ s: String) { let x = ¦(Int(s) ?? #)¦ + ¦; _ = x }
_ s: String) { let x = ¦Int(s)! * #¦ + ¦; _ = x }
_ s: String) { let x = ¦s.utf8.count << #¦ | ¦; _ = x }
_ s: String) { if ¦s.first == "a"¦ || ¦ { } }
_ s: String) { if ¦s == "a#"¦ || ¦ { } }
_ s: [UInt8]) { if ¦s[#] == 0x4#¦ && ¦ { } }
_ s: [UInt8]) { let x = ¦Int(s[#]) << #¦ | ¦; _ = x }
_ s: [UInt8]) { let x = Array(¦s[#...]¦) + Array(¦); _ = x }
_ s: [UInt8]) { let x = ¦s[#..<4]¦ + ¦; _ = x }
_ s: [Int]) { let x = ¦s.dropFirst(#)¦ + ¦; _ = x }
_ a: Int, _ b: Int) { let x = ¦(a, #) == (b, #)¦ && ¦; _ = x }
_ a: SIMD4<Float>, _ b: Float) { let x = ¦a * #¦ + ¦; _ = x }
_ a: Int, _ b: UInt32) { let x = ¦UInt32(a) &* # ^ b >> #¦ &+ ¦; _ = x }
_ a: Int, _ b: UInt32) { let x = ¦-a¦ * ¦; _ = x }
_ a: Int, _ b: Double) { let x = ¦-#.5 * b¦ - ¦; _ = x }
_ a: Int, _ b: Double) { let x = ¦-(b - #) / 2¦ - ¦; _ = x }
_ a: Int, _ b: Double) { let x = Int(¦b * #¦ + ¦); _ = x }
_ a: Int, _ b: Double) { let x = Int(¦#¦ + ¦) + a; _ = x }
_ a: Int, _ b: Double) { let x = Double(¦#¦ * ¦) * b; _ = x }
_ a: Int, _ b: Double) { let x = max(0, ¦a * #¦ + ¦); _ = x }
_ a: Int, _ b: Double) { let x = max(0, ¦#¦ + ¦); _ = x }
_ a: Int, _ b: Double) { let x = ¦abs(b - #)¦ + ¦; _ = x }
_ a: Int, _ b: Double) { let x = ¦(1 - b)¦ * ¦; _ = x }
_ a: [String: Int]) { let x = ¦a["#"]!¦ + ¦; _ = x }
_ a: [String: Int]) { let x = ¦a["#", default: 0]¦ + ¦; _ = x }
_ a: [String: Int]) { let x = ¦(a["#"] ?? 0)¦ + ¦; _ = x }
_ a: [String: Int]) { let x = ¦a.values.reduce(0, +)¦ + ¦; _ = x }'''.strip().split('\n')


def program(family, n):
    before, part, between, after = family.split('¦')
    return PRELUDE + 'func f(' + before + between.join(part.replace('#', str(i + 1)) for i in range(n)) + after + '\n'


def most(command, pattern, seconds=60):
    """The largest number that `pattern` finds in what a command says, which can be
    gigabytes; None without one, and whether the time was enough."""
    p = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, start_new_session=True)
    late = []
    timer = threading.Timer(seconds, lambda: (late.append(1), os.killpg(p.pid, signal.SIGKILL)))
    timer.start()
    out = None
    for line in p.stdout:
        m = pattern.search(line)
        if m:
            out = max(out or 0, int(m[1]))
    p.wait()
    timer.cancel()
    return out, not late


def main():
    os.environ['PATH'] = oracle.TOOLCHAIN + ':' + os.environ['PATH']
    os.chdir(os.path.join(HERE, '../../..'))
    bad = 0
    with tempfile.TemporaryDirectory() as folder:
        path = os.path.join(folder, 'growth.swift')
        ours = [os.environ.get('FACTS', 'build/oracle/swallow-facts'), '-D', 'SWIFT_USE_EMBEDDED_SWIFT_PLATFORM', '-D', 'SWIFT_STDLIB_HAS_STDIN',
                '--expressions', '--quiet', '--time', '--facts', 'main', '--module', 'SwiftShims', 'lib/swallow/shims/SwiftShims.swift',
                '--module', 'Swift', '@build/oracle/Swift.list', '--module', 'main', path]
        theirs = ['swiftc', '-frontend', '-typecheck', '-enable-experimental-feature', 'Embedded', '-target', 'x86_64-unknown-none-elf',
                  '-parse-as-library', '-debug-constraints', path]
        for family in FAMILIES:
            if sys.argv[1:] and not any(w in family for w in sys.argv[1:]):
                continue
            steps, scopes = [], []
            for n in (3, 6):
                with open(path, 'w') as f:
                    f.write(program(family, n))
                steps.append(most(ours, re.compile(rb'at most (\d+) for one expression'), 300)[0])
                scopes.append(most(theirs, re.compile(rb'scopes explored: (\d+)')))
            if None in steps or scopes[0][0] is None or scopes[1][0] is None:
                print('no answer:', family, steps, scopes, flush=True)
                bad += 1
                continue
            # An expression that takes swiftc too long has no number for its scopes.
            growth = steps[1] / steps[0] / (scopes[1][0] / scopes[0][0]) if scopes[1][1] else 0
            isBad = steps[1] > 20000 and growth > 3
            bad += isBad
            print('%s %5.1f  steps %d %d  scopes %d %s | %s' % ('*' if isBad else ' ', growth, *steps, scopes[0][0], scopes[1][0] if scopes[1][1] else 'too many', family.replace('¦', '|')), flush=True)
    print(bad, 'families grow faster than in swiftc, of', len(FAMILIES) if not sys.argv[1:] else 'those named')
    sys.exit(1 if bad else 0)


if __name__ == '__main__':
    main()
