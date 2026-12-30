#!/usr/bin/env python3
"""label_requirements.py <positions> <in.sil >out.sil

SIL text names a requirement without its argument labels, so the three requirements
`BinaryInteger.init(_:)`, `init(clamping:)` and `init(truncatingIfNeeded:)` print alike. This
puts the labels back for lib/silload: `#BinaryInteger.init!allocator!labels.truncatingIfNeeded`.

They are read from the sources (a file that is where the position says, or else the library's of
that name, vendor/swift-stdlib/core), at the position that each
witness_method has. <positions> is the same SIL text printed with -sil-print-debuginfo, or only
its witness_method lines. A call whose position isn't a call stays as it is, and is counted on
stderr."""
import re, sys, collections

NAME = "#BinaryInteger.init!allocator"
LOC = re.compile(r'loc (?:\* )?"([^"]+\.swift)":(\d+):(\d+)')
# What a transparent function brings along has the position of that function's call. The
# transparent functions with such calls (comparisons and masking shifts of integers of two types,
# the integer initialisers `init(_:)` and `init(exactly:)`, smart shifts) all truncate.
INLINED = "truncatingIfNeeded"
sources = {}

def source(name):
    if name not in sources:
        import glob, os
        root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../../vendor/swift-stdlib/core")
        found = [name] if os.path.isfile(name) else glob.glob(os.path.join(root, "**", os.path.basename(name)), recursive=True)
        sources[name] = open(found[0], encoding="utf-8").read().split("\n") if len(found) == 1 else None
    return sources[name]

def labels(line):
    """The labels of the call that the line makes, or None."""
    m = LOC.search(line)
    text = m and source(m[1])
    if not text or int(m[2]) > len(text): return None
    # Columns count bytes.
    rest = text[int(m[2]) - 1].encode()[int(m[3]) - 1:].decode("utf-8", "replace") + "\n" + "\n".join(text[int(m[2]):int(m[2]) + 3])
    c = re.match(r"((?:\w+\.)*[A-Z]\w*|(?:self)?\.init|numericCast)\s*\(\s*(?:([A-Za-z_]\w*)\s*:(?!:))?", rest)
    type = re.search(r"= witness_method \$([^,]*), ", line)[1].split(".")[-1]
    # `Int(rhs)` with a witness of `Other`: that comes from inside of Int's initialiser.
    if not c or c[1][0].isupper() and c[1].split(".")[-1] not in ("Self", type): return INLINED
    return c[2] if c[2] in ("truncatingIfNeeded", "clamping") else "_" if not c[2] else INLINED

def main():
    # Both prints have the calls in the same order: each line must be the other plus a position.
    with open(sys.argv[1], encoding="utf-8", errors="replace") as f: calls = [l for l in f if NAME in l and " = witness_method " in l]
    text = sys.stdin.readlines()
    mine = [i for i, l in enumerate(text) if NAME in l and " = witness_method " in l]
    if len(calls) != len(mine): sys.exit(f"{len(mine)} calls here, {len(calls)} with positions")
    result = collections.Counter()
    for i, call in zip(mine, calls):
        l = text[i]
        if not call.startswith(l.split("//")[0].rstrip()): sys.exit(f"line {i + 1} isn't in the positions at its place: {l}")
        label = labels(call)
        result[label or "no call there"] += 1
        if label: text[i] = l.replace(NAME, NAME + "!labels." + label, 1)
    sys.stdout.writelines(text)
    print("labels:", ", ".join(f"{k} {v}" for k, v in result.most_common()), file=sys.stderr)

if __name__ == "__main__": main()
