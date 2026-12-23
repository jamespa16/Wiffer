#!/usr/bin/env python3
"""label_requirements.py <positions> <in.sil >out.sil

SIL text names a requirement without its argument labels, so the three requirements
`BinaryInteger.init(_:)`, `init(clamping:)` and `init(truncatingIfNeeded:)` print alike. This
puts the labels back for lib/silload: `#BinaryInteger.init!allocator!labels.truncatingIfNeeded`.

They are read from the library's sources (vendor/swift-stdlib/core), at the position that each
witness_method has. <positions> is the same SIL text printed with -sil-print-debuginfo, or only
its functions' first lines and witness_method lines. The two are matched by function and by the
order of the lines within one. A function whose lines don't match stays as it is, and so does a
call whose position isn't a call: both are counted on stderr."""
import re, sys, collections

NAME = "#BinaryInteger.init!allocator"
LOC = re.compile(r'loc (?:\* )?"[^"]*?([^/"]+\.swift)":(\d+):(\d+)')
FUNC = re.compile(r"^sil .*?@([^ ]+) : .*\{\s*$")
sources = {}

def source(name):
    if name not in sources:
        import glob, os
        root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../../vendor/swift-stdlib/core")
        found = glob.glob(os.path.join(root, "**", name), recursive=True)
        sources[name] = open(found[0], encoding="utf-8").read().split("\n") if len(found) == 1 else None
    return sources[name]

def labels(line):
    """The labels of the call at the line's position, or None."""
    m = LOC.search(line)
    text = m and source(m[1])
    if not text or int(m[2]) > len(text): return None
    # Columns count bytes.
    rest = text[int(m[2]) - 1].encode()[int(m[3]) - 1:].decode("utf-8", "replace") + "\n" + "\n".join(text[int(m[2]):int(m[2]) + 3])
    c = re.match(r"(?:[A-Za-z_][\w.]*|\.init)?\s*\(\s*(?:([A-Za-z_]\w*)\s*:(?!:))?", rest)
    if not c: return None
    return c[1] or "_"

def functions(lines):
    current = None
    for l in lines:
        if l.startswith("sil "):
            m = FUNC.match(l); current = m and m[1]
        elif l.startswith("}"): current = None
        yield current, l

def main():
    at = collections.defaultdict(list)
    with open(sys.argv[1], encoding="utf-8", errors="replace") as f:
        for name, l in functions(f):
            if name and NAME in l: at[name].append(labels(l))
    text = sys.stdin.readlines()
    count = collections.Counter(name for name, l in functions(text) if name and NAME in l)
    seen, result = collections.Counter(), collections.Counter()
    for name, l in functions(text):
        if name and NAME in l:
            i = seen[name]; seen[name] += 1
            label = at[name][i] if len(at[name]) == count[name] else "?"
            result[label or "no call there"] += 1
            if label and label != "?": l = l.replace(NAME, NAME + "!labels." + label, 1)
        sys.stdout.write(l)
    print("labels:", ", ".join(f"{k} {v}" for k, v in result.most_common()), file=sys.stderr)

if __name__ == "__main__": main()
