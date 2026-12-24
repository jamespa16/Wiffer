#!/usr/bin/env python3
"""test/embedded's executable tests through the SIL route (SELF_HOST_ROADMAP.md SH6).

  run.py <workdir> [-j N] [--update] [--onone] [name...]

Each test of vendor/swift-tests/embedded that runs a program is built twice from its RUN
lines: by swiftc, and by silroute from swiftc's SIL. Both are linked by wld with rt/ into a
static Linux program, run in the interpreter (slwrun --linux) and checked by the test's own
CHECK lines, and they must say the same. RUN lines that look at IR, SIL or symbols are left
out: they are about swiftc.

<workdir> needs silroute, slwrun and wld. floor.txt has every test and what came of it:
  pass
  fail <why>       swiftc's build passes, ours doesn't
  other <why>      nothing to compare: swiftc's build doesn't pass here either, or the test
                   needs what neither has
A test that passes there and doesn't now is an error; so is one that isn't there.
--update writes the file. --onone: the optimized programs without optimizing, for a quick
look; nothing is compared with the file then."""
import concurrent.futures
import glob
import os
import re
import shlex
import shutil
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from filecheck import CheckError, filecheck

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '../../..'))
HERE = os.path.join(ROOT, 'tools/swallow/embedded')
TESTS = os.path.join(ROOT, 'vendor/swift-tests/embedded')
DECLS = os.path.join(ROOT, 'build/silcorpus/Stdlib/Swift.decls')
TARGET = ['-target', 'x86_64-unknown-none-elf']
CFLAGS = TARGET + ['-O1', '-ffreestanding', '-fno-stack-protector', '-mno-red-zone', '-w', '-isystem', os.path.join(HERE, 'rt/include')]


# Why a test fails whose message doesn't say it.
CAUSES = {
    'linkage/weak_linkage_bug': 'vtable slots come from the class declaration upstream, and the SIL text of the module has only the sil_vtable',
    'sensitive': '@sensitive is not honoured: the stack is not cleared',
    'weak-basic': "the order of two releases: LLVM's Swift ARC passes move them upstream; swiftc with -disable-swift-specific-llvm-optzns releases as we do",
    'weak-box-ops': "the order of two releases: LLVM's Swift ARC passes move them upstream; swiftc with -disable-swift-specific-llvm-optzns releases as we do",
}


class Other(Exception):
    """Nothing to compare."""


class Fail(Exception):
    """Ours is wrong."""


def run(args, cwd=None, timeout=300):
    try:
        p = subprocess.run(args, cwd=cwd, stdin=subprocess.DEVNULL, capture_output=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return 124, '', 'timeout'
    return p.returncode, p.stdout.decode(errors='replace'), p.stderr.decode(errors='replace')


def first_error(s):
    for l in s.split('\n'):
        m = re.search(r'(?:fatal )?error: (.*)', l)
        if m:
            return m[1][:160]
    return (s.strip().split('\n') or [''])[-1][:160]


def run_lines(text):
    out, cur = [], ''
    for l in text.split('\n'):
        m = re.search(r'RUN:(.*)', l)
        if not m:
            continue
        cur += ' ' + m[1].strip()
        if cur.endswith('\\'):
            cur = cur[:-1]
            continue
        out.append(cur.strip())
        cur = ''
    return out


class Test:
    def __init__(self, path, work, tools):
        self.path, self.tools = path, tools
        self.name = os.path.relpath(path, TESTS)[:-6]
        self.t = os.path.join(work, self.name.replace('/', '_'))
        self.runs = 0
        self.notes = []
        self.modules = []        # SIL texts of the modules that others import

    def go(self):
        text = open(self.path, encoding='utf-8', errors='replace').read()
        self.text = text
        lines = run_lines(text)
        shutil.rmtree(self.t, ignore_errors=True)
        os.makedirs(self.t)
        joined = '\n'.join(lines)
        if re.search(r'import _Concurrency|lswift_Concurrency|libswift_Concurrency|concurrency-threading', text):
            raise Other('concurrency: async functions are not a goal')
        if 'cxx-interoperability' in joined:
            raise Other('C++ interoperability is not a goal')
        for l in lines:
            self.line(l)
        if not self.runs:
            raise Other('no program is run here (only IR, SIL or symbols are checked)')

    def expand(self, l):
        l = re.sub(r'%empty-directory\((.*?)\)', 'mkdir \\1', l)
        l = l.replace('%{python} %utils/split_file.py -o %t %s', 'split %s %t')
        l = re.sub(r'%target-(embedded-\S*shim|clang-resource-dir-opt|swift-dead-strip-opt|embedded-synchronization|embedded-observation|swift-default-executor-opt|static-resource-dir-opt)', '', l)
        l = l.replace('%lto_flags', '').replace('%module-target-triple', 'x').replace('%swift_obj_root', 'x')
        l = re.sub(r'%target-(cpu-apple-[a-z]*|swift-[a-z]*|clang|[a-z-]*|run)', '@\\1', l).replace('%FileCheck', '@FileCheck')
        return l.replace('%swift-plugin-dir', '/none').replace('%s', self.path).replace('%S', os.path.dirname(self.path)).replace('%t', self.t)

    def line(self, l):
        if '%if' in l or 'llvm-nm' in l or re.match(r'(comm|test|not|grep|sed|cat|echo|cp|sort|diff) ', l) or 'target-codesign' in l:
            return
        l = self.expand(l)
        m = re.match(r'(.*?)@run-simple-swift\((.*?)\)\s*(.*)', l)
        if m:
            args = shlex.split(m[2])
            a = os.path.join(self.t, 'simple.o')
            self.swift(args + ([] if '-c' in args else ['-c']) + [self.path, '-o', a], driver=True)
            out = os.path.join(self.t, 'simple.out')
            self.link([a, '-o', out])
            self.program([out] + (['2>&1'] if '2>&1' in m[3] else []), m[3].partition('|')[2])
            return
        command, _, rest = l.partition('|')
        w = shlex.split(command)
        if not w:
            return
        if w[0] == 'env':
            raise Other('env')
        if w[0] == 'mkdir':
            os.makedirs(w[1], exist_ok=True)
        elif w[0] in ('split', 'split-file'):
            self.split(w[1], w[2])
        elif w[0] in ('rm', '@FileCheck'):     # (of a text: no program's output)
            return
        elif w[0] in ('@swift-frontend', '@swift-emit-ir', '@swift-emit-sil', '@swiftc_driver', '@build-swift', '@swift-frontend-verify'):
            if w[0] in ('@swift-emit-ir', '@swift-emit-sil') or 'FileCheck' in rest or not any(x in w for x in ('-c', '-emit-module', '-o')):
                return
            if any(x in w for x in ('-emit-ir', '-emit-irgen', '-emit-sil', '-emit-silgen', '-typecheck', '-verify')):
                return
            if w[0] == '@build-swift':
                self.build(w[1:])
            else:
                self.swift(w[1:])
        elif w[0] == '@clang':
            args = [x for x in w[1:] if x not in ('-O0', '-O2')]
            code, _, err = run(['clang'] + CFLAGS + args, cwd=self.t)
            if code:
                raise Other('clang: ' + first_error(err))
        elif w[0] == '@embedded-link':
            self.link(w[1:])
        elif w[0] in ('@run', '@not-crash', '@crash', '@run-no-wasi-threads'):
            crash = w[0] in ('@not-crash', '@crash')
            w = [x for x in w if not x.startswith('@')]
            if w[:2] == ['not', '--crash']:
                crash, w = True, w[2:]
            self.program(w, rest, crash)
        else:
            raise Other('RUN: ' + w[0])

    def split(self, source, to):
        cur = None
        for n, l in enumerate(open(source, encoding='utf-8').read().split('\n')):
            m = re.match(r'(?://|#|;)\s*(?:---|BEGIN)\s+(\S+)', l)
            if m:
                p = os.path.join(to, m[1])
                os.makedirs(os.path.dirname(p), exist_ok=True)
                cur = open(p, 'w', encoding='utf-8')
            elif cur:
                cur.write(l + '\n')
        if cur:
            cur.close()

    # Both compilers

    def build(self, w):
        """swiftc as a driver, to a program."""
        out, args, extra, k = 'a.out', [], [], 0
        while k < len(w):
            if w[k] == '-o':
                out = w[k + 1]
                k += 2
            elif w[k] == '-Xlinker':
                extra.append(w[k + 1])
                k += 2
            else:
                args.append(w[k])
                k += 1
        self.swift(args + ['-c', '-o', out + '.o'], driver=True)
        self.link([out + '.o'] + extra + ['-o', out])

    def swift(self, w, driver=False):
        args, outs, module, k = [], [], None, 0
        emits_module = '-emit-module' in w
        while k < len(w):
            x = w[k]
            if x == '-o':
                outs.append(w[k + 1])
                k += 2
            elif x == '-target' or x == '-runtime-compatibility-version':
                k += 2
            elif x == '-emit-module-path':
                module = w[k + 1]
                k += 2
            elif x == '-num-threads':
                k += 2
            elif x.startswith('-lto=') or x in ('-c', '-emit-module', '-emit-bc', '-g'):
                k += 1
            else:
                args.append(x)
                k += 1
        if self.tools['onone']:
            args = [x for x in args if x not in ('-O', '-Osize', '-Ounchecked')]
        compile_ = '-c' in w or '-emit-bc' in w or driver
        args = ['swiftc'] + ([] if driver else ['-frontend']) + TARGET + args
        if driver and '-wmo' not in args:
            args.append('-wmo')
        silence = ['-suppress-warnings']
        # A build of several files with an object for each: one is enough here.
        if emits_module:
            path = module or (os.path.splitext(outs[0])[0] + '.swiftmodule' if compile_ else outs[0])
            name = [] if '-module-name' in args else ['-module-name', re.sub(r'\W', '_', os.path.basename(os.path.splitext(path)[0]))]
            args += name
            code, _, err = run(args + silence + ['-emit-module', '-o', path], cwd=self.t)
            if code:
                raise Other('swiftc: ' + first_error(err))
        if emits_module and (not compile_ or '-emit-empty-object-file' in w):
            decls = os.path.splitext(path)[0] + '.decls.sil'
            code, _, err = run(args + silence + ['-emit-sil', '-o', decls], cwd=self.t)
            if code:
                raise Other('swiftc -emit-sil: ' + first_error(err))
            self.modules.append(decls)
        if not compile_:
            return
        name = os.path.splitext(outs[0])[0]
        files = sum(x.endswith('.swift') for x in args)
        whole = [] if driver or files < 2 else ['-wmo'] if '-wmo' not in args else []
        code, _, err = run(args + silence + whole + ['-c', '-o', outs[0]], cwd=self.t)
        if code:
            raise Other('swiftc: ' + first_error(err))
        if '-emit-empty-object-file' in w:
            return
        code, _, err = run(args + silence + whole + ['-emit-sil', '-o', name + '.sil'], cwd=self.t)
        if code:
            raise Other('swiftc -emit-sil: ' + first_error(err))
        libs = [f for n, f in self.tools['modules'].items() if 'import ' + n in self.text]
        code, log, err = run([self.tools['silroute'], 'object', DECLS, name + '.sil', name + '.our.o', '--verify'] + [x for m in libs + self.modules for x in ('--decls', m)] +
                           (['--separate'] if self.modules or emits_module else []) +
                           ([] if any(x in ('-O', '-Osize', '-Ounchecked') for x in args) else ['--no-inline']))
        if emits_module:
            self.modules.append(name + '.sil')
        if code:
            why = [l.strip() for l in log.split('\n') if re.match(r'\s+\d+  ', l)]
            self.notes.append('not lowered: ' + (re.sub(r'^\d+  ', '', why[0])[:200] if why else (log + err).strip().split('\n')[-1][:200]))

    def link(self, w):
        out, objects, k = None, [], 0
        while k < len(w):
            if w[k] == '-o':
                out = w[k + 1]
                k += 2
                continue
            if w[k].endswith('.o'):
                objects.append(w[k])
            k += 1
        table, libs = self.tools['table'], self.tools['rt']
        for ours in (False, True):
            files = []
            for o in objects:
                p = o[:-2] + '.our.o'
                if ours and os.path.exists(o[:-2] + '.sil'):
                    if not os.path.exists(p):
                        files = None
                        break
                    files.append(p)
                elif os.path.exists(o):
                    files.append(o)
            to = out + ('.our' if ours else '')
            if files is None:
                continue
            code, log, err = run([self.tools['wld'], '-q', '-T', os.path.join(HERE, 'rt/linux.ld'), '--gc-sections', '-z', 'max-page-size=0x1000'] + files + libs + [table, '-o', to])
            if code:
                if not ours:
                    raise Other('link: ' + (log + err).strip().split('\n')[0][:160])
                self.notes.append('link: ' + (log + err).strip().split('\n')[0][:160])

    def program(self, w, rest, crash=False):
        self.runs += 1
        both = '2>&1' in w
        w = [x for x in w if x != '2>&1']
        said = []
        for ours in (False, True):
            exe = w[0] + ('.our' if ours else '')
            Bad = Fail if ours else Other
            if not os.path.exists(exe):
                raise Bad(self.notes[0] if self.notes else 'no program')
            code, out, err = run([self.tools['slwrun'], '--linux'] + ([] if ours else ['--foreign']) + [exe] + w[1:])
            where = '' if ours else 'swiftc\'s build: '
            if code == 1 and re.search(r'^\[(error|too long|system call)', err, re.M):
                raise Bad(where + re.search(r'^\[(error|too long|system call).*', err, re.M)[0][:160])
            if (code == 132) != crash or (not crash and code):
                raise Bad(where + ('traps' if code == 132 else 'exit status %d' % code if code else 'doesn\'t trap') + (': ' + out.strip().split('\n')[-1][:80] if out.strip() else ''))
            said.append(out + (err if both and code != 132 else ''))
            if 'FileCheck' in rest:
                self.check(shlex.split(rest), said[-1], Bad, where)
        a, b = (re.sub(r'0x[0-9a-f]+', '0x', s) for s in said)
        if a != b:
            d = next((x, y) for x, y in zip(a.split('\n') + [''], b.split('\n') + ['']) if x != y)
            raise Fail('says something else: "%s" for "%s"' % (d[1][:60], d[0][:60]))

    def check(self, w, out, Bad, where):
        prefixes, implicit, file, k = [], [], None, 1
        while k < len(w):
            m = re.match(r'--?check-prefix(?:es)?(?:=(.*))?$', w[k])
            if m:
                if m[1] is None:
                    k += 1
                prefixes += (m[1] or w[k]).split(',')
            elif w[k].startswith('--implicit-check-not='):
                implicit.append(w[k].split('=', 1)[1])
            elif not w[k].startswith('-'):
                file = file or w[k]
            k += 1
        text = open(file, encoding='utf-8', errors='replace').read()
        try:
            filecheck(text, out, prefixes or ['CHECK'], implicit)
        except CheckError as e:
            raise Bad(where + 'CHECK ' + str(e))


def main():
    args = sys.argv[1:]
    update = '--update' in args
    onone = '--onone' in args
    args = [a for a in args if a not in ('--update', '--onone')]
    jobs = 4
    if '-j' in args:
        k = args.index('-j')
        jobs = int(args[k + 1])
        del args[k:k + 2]
    if not args:
        sys.exit(__doc__)
    work, names = os.path.abspath(args[0]), args[1:]
    tools = {n: os.path.join(work, n) for n in ('silroute', 'slwrun', 'wld')}
    tools['onone'] = onone
    info = run(['swiftc', '-print-target-info', *TARGET])[1]
    tools['table'] = re.search(r'"runtimeResourcePath": "(.*?)"', info)[1] + '/embedded/x86_64-unknown-none-elf/libswiftUnicodeDataTables.a'
    # The declarations of the toolchain's other modules, as `--decls` wants them.
    tools['modules'] = {n: os.path.join(work, n + '.sil') for n in ('Synchronization', '_Volatile')}
    for n, out in tools['modules'].items():
        if not os.path.exists(out):
            module = re.search(r'"runtimeResourcePath": "(.*?)"', info)[1] + '/embedded/%s.swiftmodule/x86_64-unknown-none-elf.swiftmodule' % n
            code, _, err = run(['swiftc', '-frontend', *TARGET, '-enable-experimental-feature', 'Embedded', '-parse-stdlib', '-module-name', n, '-emit-sil', module, '-o', out])
            if code:
                sys.exit(err)
    tools['rt'] = [os.path.join(work, 'start.o'), os.path.join(work, 'rt.o')]
    for s, o in (('start.S', 'start.o'), ('rt.c', 'rt.o')):
        code, _, err = run(['clang'] + CFLAGS + ['-fPIC', '-c', os.path.join(HERE, 'rt', s), '-o', os.path.join(work, o)])
        if code:
            sys.exit(err)
    paths = []
    for p in sorted(glob.glob(TESTS + '/**/*.swift', recursive=True)):
        if 'Inputs' in p or 'REQUIRES: executable_test' not in open(p, encoding='utf-8', errors='replace').read():
            continue
        if not names or os.path.relpath(p, TESTS)[:-6] in names:
            paths.append(p)

    def one(p):
        t = Test(p, os.path.join(work, 't'), tools)
        try:
            t.go()
            r = 'pass'
        except Other as e:
            r = 'other ' + str(e)
        except Fail as e:
            r = 'fail ' + str(e) + (' [%s]' % CAUSES[t.name] if t.name in CAUSES else '')
        except Exception as e:
            r = 'other run.py: %s: %s' % (type(e).__name__, e)
        if not names:
            shutil.rmtree(t.t, ignore_errors=True)
        return t.name, r.replace(t.t + '/', '').replace(ROOT + '/', '').replace('\n', ' '), t.runs

    floor = os.path.join(HERE, 'floor.txt')
    old = {} if onone else dict(l.rstrip('\n').split('  ', 1) for l in open(floor) if not l.startswith('#')) if os.path.exists(floor) else {}
    results, programs = {}, 0
    with concurrent.futures.ThreadPoolExecutor(jobs) as pool:
        for name, r, n in pool.map(one, paths):
            results[name] = r
            programs += n
    worse = 0
    for name, r in results.items():
        was = old.get(name)
        mark = '    '
        if was is not None and was.split()[0] != r.split()[0]:
            mark = 'NOW '
        if not update and not onone and (was is None or was == 'pass' and r != 'pass'):
            mark, worse = 'BAD ', worse + 1
        if names or r != 'pass' or mark != '    ':
            print(mark + name + '  ' + r, flush=True)
    count = {k: sum(r.split()[0] == k for r in results.values()) for k in ('pass', 'fail', 'other')}
    print('%d tests, %d programs run: %d pass, %d fail, %d other; %d worse than floor.txt' % (len(results), programs, count['pass'], count['fail'], count['other'], worse))
    if update:
        with open(floor, 'w') as f:
            f.write('# %d pass, %d fail, %d other: tools/swallow/embedded/run.py --update\n' % (count['pass'], count['fail'], count['other']))
            for name in sorted(results):
                f.write(name + '  ' + results[name] + '\n')
    return 1 if worse else 0


if __name__ == '__main__':
    sys.exit(main())
