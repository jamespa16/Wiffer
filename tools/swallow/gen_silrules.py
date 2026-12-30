#!/usr/bin/env python3
"""lib/silload/fixtures/rules.txt: what upstream's compiler says about every instruction of
its own optimizer tests and of two programs as SILGen makes them: memory behaviour, whether
it may release, the ownership that each operand asks for and that of each result.

  gen_silrules.py <swift-frontend> vendor/swift-tests/SILOptimizer lib/silload/fixtures/{module,lowering}.swift

prints it. An argument is a directory of .sil files or a program with its swiftc options.
A .sil file that upstream rejects is left out; of one where it stops half way, the last
function is. sil-opt doesn't read raw SIL of a program, so there the frontend runs the same
two passes, in place of its optimizer, on what SILGen made.

The file that is checked in is made on macOS: elsewhere swiftc rejects the tests that need
Objective-C, a tenth of the functions. The rules of the others are the same.
"""
import collections, os, re, subprocess, sys, tempfile

# Only macOS's toolchain has the standard library for macOS; elsewhere it is the host's.
FLAGS = (("-target arm64-apple-macosx14 " if sys.platform == "darwin" else "") + "-enable-experimental-move-only "
         "-enable-experimental-feature Lifetimes -enable-experimental-feature AddressableTypes").split()
MEMORY = {"None": "n", "MayRead": "r", "MayWrite": "w", "MayReadWrite": "b", "MayHaveSideEffects": "s"}
KIND = {"any": "a", "none": "n", "guaranteed": "g", "owned": "o", "unowned": "u"}

PASSES = ("basic-instruction-property-dump", "ownership-dumper")
EMBEDDED = "-target x86_64-unknown-none-elf -enable-experimental-feature Embedded -wmo -parse-as-library".split()
# No other pass, no verifier. Every function is new, and the pass manager asserts that
# something has looked for infinite loops in it.
RAW = ("-emit-sil -O -disable-diagnostic-passes -sil-verify-none -disable-sil-ownership-verifier "
       "-sil-stop-optzns-before-lowering-ownership -Xllvm -assert-continue "
       "-Xllvm -sil-disable-pass=ownership-model-eliminator").split()

def run(command, executable):
    r = subprocess.run(command, executable=executable, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    return r.stdout.decode("utf-8", "replace").split("\n"), r.returncode

def dump(frontend, path, option):
    flags = list(FLAGS)
    if b"enable-sil-opaque-values" in open(path, "rb").read(): flags.append("-enable-sil-opaque-values")
    return run([os.path.join(os.path.dirname(frontend), "sil-opt"), *flags, "-" + option, path, "-o", "/dev/null"], frontend)

def dump_raw(frontend, name, args, option, sil="/dev/null"):
    with tempfile.NamedTemporaryFile("w", suffix=".yaml") as f:
        f.write("{ name: dump, passes: [ '\"%s\"' ] }\n" % option); f.flush()
        # It may crash when the passes are done and the module is printed.
        out, _ = run([frontend, "-frontend", *RAW, *EMBEDDED, "-external-pass-pipeline-filename", f.name,
                      "-module-name", name, *args, "-o", sil], frontend)
        return out, 0

def memory(lines):
    out = collections.OrderedDict(); insts = None
    for i, l in enumerate(lines):
        if l.startswith("@") and i + 1 < len(lines) and (lines[i + 1].startswith(("Inst #:", "@")) or lines[i + 1] == ""):
            insts = out.setdefault(l[1:], [])
        elif l.startswith("    Mem Behavior: "): insts.append(MEMORY[l[18:]])
        elif l.startswith("    Release Behavior: "): insts[-1] += "r" if l.endswith("MayRelease") else "-"
    return out

def ownership(lines):
    out = collections.OrderedDict(); insts = None
    for l in lines:
        m = re.match(r"\*\*\* Dumping Function: '(.*)'$", l)
        if m: insts = out.setdefault(m[1], [])
        elif l.startswith("Visiting: "): insts.append(["", ""])
        elif l.startswith("Constraint: "):
            m = re.match(r"Constraint: <Constraint Kind:(\w+) LifetimeConstraint:(\w+)>", l)
            k = KIND[m[1]]
            insts[-1][0] += k.upper() if m[2] == "LifetimeEnding" else k
        elif l.startswith("Kind: "): insts[-1][1] += KIND[l[6:]]
    return out

def main():
    frontend, *inputs = sys.argv[1:]
    sil_out = os.environ.get("RAW_SIL")     # where the SIL of the program goes, if it's one
    files, count = [], collections.Counter()
    def add(name, dumps):
        (m, code), (o, code2) = dumps
        if code == 1: return
        m, o = memory(m), ownership(o)
        for d, c in ((m, code), (o, code2)):
            if c and d: d.popitem()
        rows = []
        for f, insts in o.items():
            have = m.get(f)
            if not insts: continue
            if have is None or len(have) != len(insts):
                print(f"{name} @{f}: {len(insts)} and {len(have or [])} instructions", file=sys.stderr); continue
            row = [f"{a}{b[0]}:{b[1]}" for a, b in zip(have, insts)]
            count.update(row); rows.append((f, row))
        if rows: files.append((name, rows))
    for i in inputs:
        if os.path.isdir(i):
            for p in sorted(os.path.join(d, f) for d, _, fs in os.walk(i) for f in fs if f.endswith(".sil")):
                add(os.path.basename(p), [dump(frontend, p, x) for x in PASSES])
        else:
            args = i.split(); name = os.path.basename(args[-1]).split(".")[0]
            add(name + ".sil", [dump_raw(frontend, name, args, x, sil_out or "/dev/null") for x in PASSES])
    print("# Generated by tools/swallow/gen_silrules.py from upstream's basic-instruction-property-dump")
    print("# and ownership-dumper. `= code rule`: memory (none, read, write, both, side effects),")
    print("# whether it may release, each operand's constraint (any, none, guaranteed, owned; upper")
    print("# case: ends the lifetime), each result's ownership. Then per file and function the codes.")
    letters = [chr(c) for c in range(0x21, 0x7f) if chr(c) not in "#=@~"]
    names = letters + ["~" + a for a in letters] + ["~~" + a + b for a in letters for b in letters]
    code = {}
    for name, (rule, _) in zip(names, count.most_common()):
        code[rule] = name; print("=", name, rule)
    for f, rows in files:
        print("@", f)
        for name, row in rows: print(name, "".join(code[r] for r in row))
    print(f"{len(files)} files, {sum(len(r) for _, r in files)} functions, {sum(count.values())} instructions, {len(count)} rules", file=sys.stderr)
main()
