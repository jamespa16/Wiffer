#!/usr/bin/env python3
"""Instructions per function, of one program compiled by two compilers.

    profile.py <slwrun> <ours> <upstream's> <workdir> [argument...]

Runs both in the interpreter with the same arguments and prints the functions that differ
most (a `rep` counts as one instruction), then the totals. What a compiler inlined counts
for the caller, so look at a function's callers as well.
"""
import array, bisect, os, subprocess, sys


def run(slwrun, exe, foreign, workdir, args):
    counts = os.path.join(workdir, 'counts')
    p = subprocess.run([slwrun] + (['--foreign'] if foreign else []) + ['--profile', counts, exe] + args, capture_output=True, text=True, errors='replace')
    said = p.stdout.strip().split('\n')
    a = array.array('I')
    with open(counts, 'rb') as f:
        a.frombytes(f.read())
    os.remove(counts)
    names = []
    for l in subprocess.run(['llvm-nm', '-n', exe], capture_output=True, text=True).stdout.split('\n'):
        w = l.split(' ', 2)
        if len(w) == 3 and w[1] in 'tTwW':
            names.append((int(w[0], 16), w[2]))
    starts, base, by, calls = [x[0] for x in names], 0x100_0000_0000, {}, {}
    for k, n in enumerate(a):
        if n:
            i = bisect.bisect_right(starts, base + k) - 1
            name = names[i][1] if i >= 0 else '?'
            by[name] = by.get(name, 0) + n
            if i >= 0 and starts[i] == base + k:
                calls[name] = n
    return by, calls, said


def main():
    slwrun, ours, theirs, workdir = sys.argv[1:5]
    a, ac, said = run(slwrun, ours, False, workdir, sys.argv[5:])
    b, bc, said2 = run(slwrun, theirs, True, workdir, sys.argv[5:])
    print('ours:', ' | '.join(said[-4:])[-300:])
    print('upstream:', ' | '.join(said2[-4:])[-300:])
    x, y = sum(a.values()), sum(b.values())
    print('%14d %14d  %.2f' % (x, y, x / max(1, y)))
    for n in sorted(set(a) | set(b), key=lambda n: -abs(a.get(n, 0) - b.get(n, 0)))[:45]:
        print('%14d %14d  calls %10d %10d  %s' % (a.get(n, 0), b.get(n, 0), ac.get(n, 0), bc.get(n, 0), n[:150]))


main()
