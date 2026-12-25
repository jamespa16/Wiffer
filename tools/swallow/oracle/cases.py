#!/usr/bin/env python3
"""Runs the declaration checker and swiftc over upstream's Embedded test cases.

  cases.py SWALLOW-FACTS STDLIB.list OUTDIR [--only NAME]

Each file of vendor/swift-tests/embedded that is one module with only the stdlib is
compared (oracle.py). The others are counted by why they aren't.
"""
import collections, glob, io, os, re, subprocess, sys, contextlib
import oracle

HERE = os.path.dirname(os.path.abspath(__file__))

def reason(text):
    if 'split-file' in text or '%{python}' in text: return 'several files in one'
    runs = [l for l in text.split('\n') if 'RUN:' in l]
    if not any('%s' in l for l in runs): return 'no compile of the file itself'
    if '-parse-stdlib' in text or '-parse-as-library -module-name Swift' in text: return 'without the stdlib'
    if '-import-objc-header' in text or '-import-bridging-header' in text or 'cxx-interop' in text: return 'needs a C header'
    for m in re.findall(r'^\s*(?:@\w+(?:\(\w+\))?\s+)*(?:public )?import (?:\w+ )?(\w+)', text, re.M):
        if m not in ('Swift', 'Builtin'): return 'imports another module'
    return None

def main():
    tool, stdlib, out = sys.argv[1:4]
    only = sys.argv[5] if len(sys.argv) > 5 else None
    skipped, totals, bad = collections.Counter(), collections.Counter(), []
    for path in sorted(glob.glob('vendor/swift-tests/embedded/*.swift')):
        name = os.path.basename(path)[:-6]
        if only and name != only: continue
        text = open(path).read()
        why = reason(text)
        if why: skipped[why] += 1; continue
        flags = []
        for f in sorted(set(re.findall(r'-enable-experimental-feature (\w+)', '\n'.join(l for l in text.split('\n') if 'RUN:' in l))) - {'Embedded', 'Extern'}): flags += ['--flag=-enable-experimental-feature', '--flag=' + f]
        if '-parse-as-library' in text or '@main' in text: flags.append('--flag=-parse-as-library')
        err = io.StringIO()
        want, got = '%s/%s.oracle' % (out, name), '%s/%s.facts' % (out, name)
        if not os.path.exists(want):
            try:
                with contextlib.redirect_stderr(err), contextlib.redirect_stdout(io.StringIO()): oracle.facts([want, '--module', 'main'] + flags + [path])
            except Exception as e: err.write('swiftc: %s' % e)
            if 'swiftc:' in err.getvalue():
                if os.path.exists(want): os.remove(want)
                skipped['swiftc has errors'] += 1; continue
        r = subprocess.run([tool, '-D', 'SWIFT_USE_EMBEDDED_SWIFT_PLATFORM', '-D', 'SWIFT_STDLIB_HAS_STDIN', '--facts', 'main', '--module', 'SwiftShims',
                            'lib/swallow/shims/SwiftShims.swift', '--module', 'Swift', '@' + stdlib, '--module', 'main', path], capture_output=True, text=True, timeout=60)
        open(got, 'w').write(r.stdout)
        errors = [l for l in r.stderr.split('\n') if ' error: ' in l]
        if errors and all("isn't supported" in l for l in errors): skipped['uses what swallow rejects'] += 1; continue
        text = io.StringIO()
        with contextlib.redirect_stdout(text): oracle.diff([want, got, '--show', '6', '--allow', HERE + '/allow.txt'])
        m = re.search(r'(\d+) same, (\d+) different', text.getvalue())
        totals['files'] += 1; totals['same'] += int(m[1]); totals['different'] += int(m[2]); totals['errors'] += len(errors)
        totals['need the expression checker'] += r.stderr.count('needs-SH8')
        if r.returncode or int(m[2]) or errors:
            bad.append(name)
            print('--- %s: %s\n%s' % (name, 'exit %d' % r.returncode if r.returncode else m[0], '\n'.join(errors[:4])))
            print('\n'.join(l for l in text.getvalue().split('\n') if l.startswith(('vendor/', '    s'))))
    print('compared:', dict(totals), len(bad), 'files differ')
    print('not compared:', dict(skipped))

if __name__ == '__main__': main()
