#!/usr/bin/env python3
"""The oracle diff over everything that Wiffer builds (SELF_HOST_ROADMAP.md SH8, "Done when").

  tree.py [--checker FILE] [--keep] [--declarations | --expressions] [MODULE...]

Compares Swallow's checker with `swiftc -dump-ast` for the kernel, every program of /bin and our
compiler itself (`swallow`), each as one module of the files that build.sh gives the compiler
(it prints its commands for WIFFER_COMPILER=swallow WIFFER_STAGE1=1), so nothing here can be
older than the tree. What no program has of lib/ is a module by itself (`lib/wld`), and so is
the standard library (`stdlib`). For each: the facts about every declaration (oracle.py) and
about every expression, pattern and loop (expressions.py), a part of the files at a time.

Not failures, but counted: the differences that allow.txt and
allow-expressions.txt explain, by reason, and what swiftc's dump doesn't say readably.
Exit 1 if anything differs, isn't accepted, or if swiftc itself has errors.

`compare.sh build` makes the checker. All of it: 20 minutes, 2 GB of memory and 2 GB of disk
in build/oracle/tree, whose large files are removed as it goes (--keep: not).
"""
import collections, os, re, shlex, subprocess, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = 'build/oracle/tree'
CONDITIONS = ['-D', 'SWIFT_USE_EMBEDDED_SWIFT_PLATFORM', '-D', 'SWIFT_STDLIB_HAS_STDIN']
SHIMS = ['--module', 'SwiftShims', 'lib/swallow/shims/SwiftShims.swift', '--module', 'Swift', '@' + OUT + '/Swift.list']
KERNEL = ['--flag=-import-objc-header', '--flag=bridge.h', '--flag=-parse-as-library']
COMPILER = ['--flag=-parse-as-library', '--flag=-package-name', '--flag=swallow']
PART = 1_500_000  # bytes of source whose dumps are on the disk at once

def tracked(pattern): return subprocess.run(['git', 'ls-files', pattern], capture_output=True, text=True, check=True).stdout.split()

def modules():
    """name -> (its files, swiftc's flags, the checker's options)"""
    printed = subprocess.run(['./build.sh'], env=dict(os.environ, WIFFER_PRINT_COMMANDS='1', WIFFER_COMPILER='swallow', WIFFER_STAGE1='1'), capture_output=True, text=True, check=True).stdout
    out, seen = collections.OrderedDict(), set()
    for line in printed.split('\n'):
        if '/swallow ' not in line or '--stdlib' not in line: continue
        a = shlex.split(line)
        name = a[len(a) - 1 - a[::-1].index('--module') + 1]
        files = [x for x in a[len(a) - a[::-1].index('--module'):] if x.endswith('.swift')]
        if name == 'main': name, flags, options = 'kernel', KERNEL, ['--module', 'Bridge', 'lib/swallow/shims/Bridge.swift']
        elif name == 'swallow': flags, options = COMPILER, ['--package-name', 'swallow']
        else: flags, options = [], []
        out[name] = (files, flags, options)
        seen.update(files)
    left = collections.OrderedDict()
    for f in tracked('lib/*.swift'):
        if '/tests/' not in f and '/fixtures/' not in f and '/shims/' not in f and f not in seen: left.setdefault(f.split('/')[1], []).append(f)
    for lib in left:
        files, stack = [], [lib]
        while stack:
            n = stack.pop(0)
            deps = 'lib/%s/DEPS' % n
            files += [f for f in tracked('lib/%s/*.swift' % n) if f.count('/') == 2 and f not in files]
            for f in open('lib/%s/SRCS' % n).read().split() if os.path.exists('lib/%s/SRCS' % n) else []: files += [f] if f not in files else []
            if os.path.exists(deps): stack += open(deps).read().split()
        out['lib/' + lib] = (files, ['--flag=-parse-as-library'], [])
    out['stdlib'] = (tracked('vendor/swift-stdlib/*.swift'), ['--stdlib'], [])
    return out

def run(args, out=None):
    """What a tool prints; its output to a file if there is one. None if it failed."""
    if out:
        with open(out, 'w') as f: r = subprocess.run(args, stdout=f, stderr=subprocess.PIPE, text=True, errors='replace')
    else: r = subprocess.run(args, capture_output=True, text=True, errors='replace')
    return r.returncode, r.stdout or '', r.stderr or ''

class Sum:
    def __init__(self): self.same = self.different = self.unread = self.failed = 0; self.allowed = collections.Counter()
    def add(self, other):
        for k in ('same', 'different', 'unread', 'failed'): setattr(self, k, getattr(self, k) + getattr(other, k))
        self.allowed.update(other.allowed)
    def __str__(self): return '%8d same, %d different, %d allowed, %d unreadable%s' % (self.same, self.different, sum(self.allowed.values()), self.unread, ', %d FAILED' % self.failed if self.failed else '')

def read(s, what, code, out, err):
    """Takes in what a comparison printed."""
    end = re.search(r'\n(\d+) same, (\d+) different\n*$', out)
    if not end: s.failed += 1; print('  %s: no result\n%s' % (what, err[-2000:])); return
    s.same += int(end[1]); s.different += int(end[2])
    s.unread += sum(int(n) for n in re.findall(r' (\d+) unreadable$', out, re.M))
    for n, r in re.findall(r'^allowed: +(\d+) (.*)$', out, re.M): s.allowed[r] += int(n)
    if int(end[2]): print('  %s:' % what); print('\n'.join('  ' + l for l in out.split('\n') if l.startswith(('    ', '== ')) or '\t' in l))

def swiftc(s, what, args):
    code, out, err = run([sys.executable] + args)
    if code or 'swiftc:' in err: s.failed += 1; print('  %s: swiftc failed: %s' % (what, err[-1500:]))

def checked(s, what, code, err):
    """The checker accepts everything, too."""
    if code or not re.search(r'^0 errors', err, re.M):
        s.failed += 1
        print('  %s: the checker, status %d' % (what, code)); print('\n'.join('  ' + l for l in err.split('\n') if ' error: ' in l)[:3000])

def compare(name, files, flags, options, checker, keep, only):
    base = OUT + '/' + name.replace('/', '-')
    module = [] if '--stdlib' in flags else ['--module', 'main']
    with open(base + '.list', 'w') as f: f.write('\n'.join(files) + '\n')
    at, mine = '@' + base + '.list', [checker] + CONDITIONS
    package, before = (options, []) if '--package-name' in options else ([], options)
    module_of = ['--facts', 'main'] + SHIMS + before + ['--module', 'main', at] if module else ['--facts', 'Swift'] + SHIMS
    size = sum(os.path.getsize(f) for f in files)
    print('=== %s: %d files, %d KB' % (name, len(files), size // 1024), flush=True)
    declarations, bodies, start = Sum(), Sum(), time.time()
    if only != '--expressions':
        swiftc(declarations, 'declarations', [HERE + '/oracle.py', 'facts', base + '.d'] + module + flags + [at])
        code, _, err = run(mine + package + module_of, base + '.e')
        checked(declarations, 'declarations', code, err)
        read(declarations, 'declarations', *run([sys.executable, HERE + '/oracle.py', 'diff', base + '.d', base + '.e', '--show', '10', '--allow', HERE + '/allow.txt']))
        if not keep: os.remove(base + '.d'); os.remove(base + '.e')
        print('  declarations: %s (%d s)' % (declarations, time.time() - start), flush=True)
    if only != '--declarations':
        start, parts = time.time(), max(1, -(-size // PART))
        code, _, err = run(mine + package + ['--expressions'] + module_of, base + '.y')
        checked(bodies, 'expressions', code, err)
        named = ['--usrs', OUT + '/Swift.usrs']
        if parts > 1:
            swiftc(bodies, 'names', [HERE + '/expressions.py', 'usrs', base + '.usrs'] + module + flags + [at])
            named += ['--usrs', base + '.usrs']
        for p in range(parts):
            swiftc(bodies, 'expressions', [HERE + '/expressions.py', 'facts', base + '.x'] + named + module + flags + ['--part', '%d/%d' % (p + 1, parts), at])
            chosen, mine_part = set(files[p::parts]), base + '.y'
            if parts > 1:
                mine_part = base + '.z'
                with open(base + '.y') as f, open(mine_part, 'w') as g: g.writelines(l for l in f if l.split(':', 1)[0] in chosen)
            read(bodies, 'expressions', *run([sys.executable, HERE + '/expressions.py', 'diff', base + '.x', mine_part, '--show', '10', '--allow', HERE + '/allow-expressions.txt']))
        if not keep:
            for e in ('.x', '.y', '.z', '.usrs'):
                if os.path.exists(base + e): os.remove(base + e)
        print('  expressions:  %s (%d s)' % (bodies, time.time() - start), flush=True)
    return declarations, bodies

def main(argv):
    checker, keep, only, wanted = 'build/oracle/swallow-facts', False, None, []
    it = iter(argv)
    for a in it:
        if a == '--checker': checker = next(it)
        elif a == '--keep': keep = True
        elif a in ('--declarations', '--expressions'): only = a
        elif a.startswith('-'): sys.exit(__doc__)
        else: wanted.append(a)
    os.makedirs(OUT, exist_ok=True)
    with open(OUT + '/Swift.list', 'w') as f: f.write('\n'.join(tracked('vendor/swift-stdlib/*.swift')) + '\n')
    all_of = modules()
    unknown = [n for n in wanted if n not in all_of]
    if unknown: sys.exit('no such module: %s\nthere are: %s' % (' '.join(unknown), ' '.join(all_of)))
    code, out, err = run([sys.executable, HERE + '/expressions.py', 'usrs', OUT + '/Swift.usrs', '--stdlib', '@' + OUT + '/Swift.list'])
    if code or 'swiftc:' in err: sys.exit('the names of the stdlib: ' + err)
    totals = Sum(), Sum()
    chosen = wanted or list(all_of)
    for n in chosen:
        for t, s in zip(totals, compare(n, *all_of[n], checker, keep, only)): t.add(s)
    files = {f for n in chosen for f in all_of[n][0]}
    print('=== %d modules, %d files' % (len(chosen), len(files)))
    for what, t in zip(('declarations: ', 'expressions:  '), totals):
        if only and only[2:] not in what: continue
        print('  ' + what + str(t))
        for r, n in sorted(t.allowed.items()): print('    allowed: %6d %s' % (n, r))
    return 1 if any(t.different or t.failed for t in totals) else 0

if __name__ == '__main__': sys.exit(main(sys.argv[1:]))
