#!/usr/bin/env python3
"""pick.py <out.sil> <in.sil[.zst]>...: a small file of printed SIL items that
together have every instruction kind, attribute, top-level form and piece of
type syntax that occurs in the inputs. Made lib/siltext/fixtures/*.sil."""
import re
import subprocess
import sys

COMPONENTS = {
    "for<>": " for <", "box": "{ var ", "box let": "{ let ", "any": "$any ", "in any": " any ", "each": "each ", "repeat": "repeat ",
    "inverse": "~", "and": " & ", "variadic": "...", "typed throws": " throws(", "async": " async ", "yields": " yields ",
    "metatype": ".Type", "protocol": ".Protocol", "optional": "?", "array": "$[", "where": " where ", "same type": " == ",
    "undef": "undef", "negative": ", -", "escape": "\\\\", "typedefs": "type-defs:", "ownership": "ownership:", "loop": "// Loop header",
    "transform": ", transform {", "expr": ", expr ", "argno": "argno", "specialize": ": specialize <", "inherit": ": inherit (",
    "dependent": "dependent", "initval": "%initval", "multi": ") = ", "deep signature": "><", "tail": "[tail_elems",
    "default case": "// #", "backtick": "`", "infinity": "Inf", "exponent": "E+", "operator name": '."', "auto loc": "loc * ",
    "inlined": "inlined_at", "alternate": "(alternate)", "inherited": "[inherited]", "override": "[override]", "nil": ": nil",
    "clang": "// clang name", "abstract function": "<abstract function>", "anonymous": "<anonymous",
}


def items(text):
    """(text, trailing newlines) per item, split as lib/siltext/reader.swift does."""
    lines = text.split("\n")
    i, out = 0, []
    while i < len(lines):
        if not lines[i]:
            i += 1
            continue
        start = i
        lead = "\n" if re.match(r"// .*, (loc .*, )?scope \d+$", lines[start]) else ""
        if lines[i].startswith("/*"):
            while not lines[i].endswith("*/"):
                i += 1
        else:
            while lines[i].startswith(("//", "@")) and not lines[i].endswith("{") and i + 1 < len(lines) and lines[i + 1]:
                i += 1
            if lines[i].rstrip().endswith("{") or lines[i].startswith("sil_coverage"):
                while not lines[i].startswith("}"):
                    i += 1
            elif lines[i].startswith("import"):
                while lines[i + 1].startswith("import"):
                    i += 1
        i += 1
        body = "\n".join(lines[start:i])
        end = "\n" if body.startswith(("sil_scope", "sil_property", "/*")) else "\n\n"
        if "\nsil_global " in "\n" + body and body.endswith("}"):
            end = "\n\n\n"
        if body.startswith("// Mappings"):
            lead, end = "\n\n", "\n"
        yield lead + body + end


def features(item):
    f = set()
    head = next((l for l in item.split("\n") if l and not l.startswith("//")), "")
    m = re.match(r"(sil\w*)(?: (\w+))?", head)
    if m:
        f.add(f"top {m[1]}")
        before = head.split("@")[0]
        for a in re.findall(r"\[(\w+)", before):
            f.add(f"{m[1]} [{a}]")
        if m[2] and "[" not in m[2]:
            f.add(f"{m[1]} {m[2]}" if m[1] in ("sil", "sil_global", "sil_witness_table") else "")
        if m[1] in ("sil_vtable", "sil_witness_table", "sil_default_witness_table"):
            for l in item.split("\n")[1:]:
                w = re.match(r"  (\w+)", l)
                if w:
                    f.add(f"{m[1]} entry {w[1]}")
        if m[1] == "sil" and not head.endswith("{"):
            f.add("declaration")
    else:
        words = "class struct enum protocol extension actor func var let typealias import".split()
        f.update("top " + w for w in head.split() if w in words)
        if item.lstrip("\n").startswith(("/*", "// Mappings")):
            f.add("top comment " + item.lstrip("\n")[:4])
        return f if len(item) < 4000 else set()
    for l in item.split("\n"):
        e = re.match(r"\[(global|%\d+): (.*)\]", l)
        if e:
            f.add("effect " + e[1][:1])
            f.update("effect " + re.sub(r"\d+", "N", x) for x in re.findall(r"[a-z_]+!?|->|=>|\*\*|[sceiv]\*+|[sceib]\d+|ct", e[2]))
        o = re.match(r"\s+(?:(?:%\w+|\([^)]*\)) = )?(\w+)(.*)", l)
        if o and not l.startswith("  //"):
            f.add(f"op {o[1]}")
            f.update(f"op {o[1]} [{a}]" for a in re.findall(r" \[(\w+)[\]=]", o[2]))
    f.update("type @" + a for a in re.findall(r"@([a-z_]+(?:\([a-z_]+)?)[ )](?!:)", item) if len(a) < 30)
    f.update(k for k, v in COMPONENTS.items() if v in item)
    f.discard("")
    return f


def main():
    best, seen = {}, {}
    everything = []
    for path in sys.argv[2:]:
        text = subprocess.run(["zstd", "-dcq", path], capture_output=True, check=True).stdout if path.endswith(".zst") else open(path, "rb").read()
        for it in items(text.decode()):
            if len(it) > 25000 or it in seen:
                continue
            seen[it] = 1
            k = len(everything)
            fs = features(it)
            everything.append((it, fs))
            for x in fs:
                if x not in best or len(everything[best[x]][0]) > len(it):
                    best[x] = k
    # Big items first: they cover much. An item stays if it adds something.
    chosen, covered = [], set()
    for x, k in sorted(best.items(), key=lambda b: -len(everything[b[1]][0])):
        if x not in covered:
            chosen.append(k)
            covered |= everything[k][1]
    # Drop what the others cover.
    for k in sorted(set(chosen), key=lambda k: -len(everything[k][0])):
        rest = set().union(*(everything[j][1] for j in chosen if j != k)) if len(chosen) > 1 else set()
        if everything[k][1] <= rest:
            chosen = [j for j in chosen if j != k]
    ranks = ["sil_stage", "import ", None, "sil", "/*", "\n\n// Map"]
    def rank(k):
        body = everything[k][0]
        for i, r in enumerate(ranks):
            if r and body.startswith(r):
                return i
        return 3 if re.search(r"^sil", body, re.M) else 2
    out = "".join(everything[k][0] for k in sorted(set(chosen), key=lambda k: (rank(k), k)))
    with open(sys.argv[1], "w") as f:
        f.write(out + "\n\n")
    print(f"{sys.argv[1]}: {len(chosen)} items, {len(out)} bytes, {len(best)} features")


main()
