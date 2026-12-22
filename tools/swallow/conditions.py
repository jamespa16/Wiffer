#!/usr/bin/env python3
"""Asks the installed swiftc, run with build.sh's flags for /bin programs, what it
answers for every distinct `#if` condition in the tree, the vendored stdlib and
vendor/swift-syntax, plus some the tree doesn't use, and writes
lib/swallow/fixtures/conditions.txt ("1 <condition>" if active, else "0"). The
host tests check lib/swallow/swl_frontend_config.swift against it. Rerun when a new
kind of condition appears or the pinned toolchain moves.

  conditions.py            write the fixture
  conditions.py --names    print the features and attributes swiftc has on, for the
                           tables in swl_frontend_config.swift (every string in the
                           compiler's binary is tried: about a minute)"""
import os, pathlib, re, subprocess, sys, tempfile

root = pathlib.Path(__file__).resolve().parents[2]
FLAGS = ["-target", "x86_64-unknown-none-elf", "-enable-experimental-feature", "Embedded",
         "-enable-experimental-feature", "Extern", "-wmo", "-Osize"]
KERNEL = ["-enable-experimental-feature", "SymbolLinkageMarkers"]
EXTRA = """
$Extern $SymbolLinkageMarkers $NoSuchFeature hasFeature(Extern) hasFeature(NoSuchFeature) hasFeature(Lifetimes)
hasAttribute(inline) hasAttribute(_extern) hasAttribute(noSuchAttribute) canImport(Swift) canImport(Builtin)
canImport(Foundation) os(none) os(macOS) targetEnvironment(simulator) targetEnvironment(macCatalyst) arch(i386)
_runtime(_Native) _ptrauth(_none) objectFormat(ELF) objectFormat(MachO) _hasAtomicBitWidth(_8)
_hasAtomicBitWidth(_64) _hasAtomicBitWidth(_128) _hasAtomicBitWidth(_256) true !true
compiler(>=5) compiler(>=6) compiler(>=6.0) compiler(>=6.5) compiler(<6.5) compiler(>=6.5.1) compiler(>=6.6) compiler(>=7)
swift(>=4.2) swift(>=5) swift(>=5.9) swift(>=5.10) swift(>=5.10.1) swift(>=5.11) swift(<6) swift(>=6) swift(>=6.0)
""".split()

def active(conditions, flags=[]):
    """The subset swiftc compiles, found by a #warning in each."""
    with tempfile.TemporaryDirectory() as d:
        src = pathlib.Path(d) / "c.swift"
        src.write_text("".join(f'#if {c}\n#warning("A{i}A")\n#endif\n' for i, c in enumerate(conditions)))
        r = subprocess.run(["swiftc", "-typecheck", "-diagnostic-style=llvm", *FLAGS, *flags, str(src)],
                           capture_output=True, text=True)
        errors = [l for l in r.stderr.splitlines() if " error: " in l]
        if errors:
            sys.exit("\n".join(errors))
        return {conditions[int(n)] for n in re.findall(r"warning: A(\d+)A", r.stderr)}

def tree_conditions():
    files = subprocess.run(["git", "ls-files", "*.swift"], cwd=root, capture_output=True, text=True).stdout.split()
    files = [f for f in files if not f.startswith("vendor/") or f.startswith(("vendor/swift-stdlib/", "vendor/swift-syntax/Sources/"))]
    found = set()
    for f in files:
        for m in re.finditer(r"^[ \t]*#(?:else)?if\b(.*)$", (root / f).read_text(errors="replace"), re.M):
            # Conditions in our own test strings (lib/swallow/tests) are for the tests.
            if not f.startswith("lib/swallow/tests/"):
                found.add(re.sub(r"\s+", " ", m[1].split("//")[0]).strip())
    return found

def names():
    info = subprocess.run(["swiftc", "-print-target-info"], capture_output=True, text=True).stdout
    binary = pathlib.Path(re.search(r'"runtimeResourcePath": "(.*?)"', info)[1]).parents[1] / "bin/swift-frontend"
    words = sorted({w.decode() for w in re.findall(rb"(?<![A-Za-z0-9_])[A-Za-z_][A-Za-z0-9_]{2,44}(?=\0)", binary.read_bytes())})
    keywords = set("""class struct enum func let var if else for while do try as is in init deinit import return switch case
        default guard where self Self super true false nil protocol extension static throw throws rethrows operator
        precedencegroup typealias associatedtype subscript inout repeat break continue fallthrough defer catch Any internal
        public private fileprivate""".split())
    words = [w for w in words if w not in keywords and not w.startswith(("_Z", "__cxa", "llvm", "LLVM", "clang", "swift_"))]
    for fn, some in (("hasFeature", [w for w in words if w[0].isupper()]), ("hasAttribute", words)):
        on = set()
        for i in range(0, len(some), 3000):  # swiftc is quadratic in the number of directives
            on |= active([f"{fn}({w})" for w in some[i:i + 3000]])
        print(fn, len(on), " ".join(sorted(c[len(fn) + 1:-1] for c in on)))

if sys.argv[1:] == ["--names"]:
    names(); sys.exit()
conditions = sorted(tree_conditions() | set(EXTRA))
on = active(conditions)
if on != active(conditions, KERNEL):
    sys.exit("the kernel's flags give different answers: swl_frontend_config.swift assumes they don't")
out = root / "lib/swallow/fixtures/conditions.txt"
out.write_text("".join(f"{int(c in on)} {c}\n" for c in conditions))
print(f"{out.relative_to(root)}: {len(conditions)} conditions, {len(on)} active")
