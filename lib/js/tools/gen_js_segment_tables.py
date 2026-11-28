#!/usr/bin/env python3
"""Generate lib/js/jssegmenttables.swift: UAX #29 break properties for
Intl.Segmenter (JS_ROADMAP T12, Intl part 2b).

    python3 -I lib/js/tools/gen_js_segment_tables.py UCD_DIR

UCD_DIR holds these Unicode 17.0.0 files (lib/js/tools/fetch_intl_data.sh
downloads them, pinned by SHA-256, into ~/.cache/wiffer/intl/ucd-17.0.0):

    GraphemeBreakProperty.txt WordBreakProperty.txt SentenceBreakProperty.txt
    emoji-data.txt (Extended_Pictographic) DerivedCoreProperties.txt (InCB)
    UnicodeData.txt (General_Category, for "word-like" segments)

Every code point gets one class: the tuple (Grapheme_Cluster_Break,
Word_Break, Sentence_Break, Extended_Pictographic, Indic_Conjunct_Break,
letter-or-number). The distinct tuples are listed in jsSegClasses; the code
space is a sorted list of runs in jsSegRuns, fixed-width records of 5
base64 characters (start | class << 21), so a lookup is a binary search of
the StaticString with no decoding and no heap. jsSegASCII is the class of
U+0000..U+007F (one base64 char each... two, the class may exceed 63).

With --check UCD_DIR's GraphemeBreakTest.txt, WordBreakTest.txt and
SentenceBreakTest.txt are written as compact vectors to stdout instead
(used once by hand to validate the Swift rules; not committed).
"""
import os, sys

B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

GB = ["Other", "CR", "LF", "Control", "Extend", "ZWJ", "Regional_Indicator", "Prepend", "SpacingMark",
      "L", "V", "T", "LV", "LVT"]
WB = ["Other", "CR", "LF", "Newline", "Extend", "ZWJ", "Regional_Indicator", "Format", "Katakana",
      "Hebrew_Letter", "ALetter", "Single_Quote", "Double_Quote", "MidNumLet", "MidLetter", "MidNum",
      "Numeric", "ExtendNumLet", "WSegSpace"]
SB = ["Other", "CR", "LF", "Extend", "Sep", "Format", "Sp", "Lower", "Upper", "OLetter", "Numeric",
      "ATerm", "SContinue", "STerm", "Close"]
INCB = ["None", "Linker", "Consonant", "Extend"]
N = 0x110000


def read_prop(path, names, field=1, only=None):
    out = [0] * N
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.split("#")[0].strip()
            if not line:
                continue
            cols = [c.strip() for c in line.split(";")]
            if only is not None:
                if len(cols) < 3 or cols[1] != only:
                    continue
                val = cols[2]
            else:
                val = cols[field]
            if val not in names:
                continue
            r = cols[0].split("..")
            lo = int(r[0], 16)
            hi = int(r[-1], 16)
            v = names.index(val)
            for c in range(lo, hi + 1):
                out[c] = v
    return out


def read_letters(path):
    """L* and N* code points from UnicodeData.txt (ranges via First/Last)."""
    out = [0] * N
    first = None
    with open(path, encoding="utf-8") as f:
        for line in f:
            cols = line.split(";")
            cp = int(cols[0], 16)
            gc = cols[2]
            name = cols[1]
            if name.endswith(", First>"):
                first = cp
                continue
            lo = first if name.endswith(", Last>") else cp
            first = None
            if gc[0] in "LN":
                for c in range(lo, cp + 1):
                    out[c] = 1
    return out


def check_vectors(d):
    """GraphemeBreakTest-style files as 'g|w|s hex,hex/hex...' lines ('/' = break)."""
    for kind, fn in (("g", "GraphemeBreakTest.txt"), ("w", "WordBreakTest.txt"), ("s", "SentenceBreakTest.txt")):
        with open(os.path.join(d, fn), encoding="utf-8") as f:
            for line in f:
                line = line.split("#")[0].strip()
                if not line:
                    continue
                toks = line.split()
                out = []
                for t in toks:
                    if t == "÷":
                        out.append("/")
                    elif t == "×":
                        out.append(",")
                    else:
                        out.append(t)
                print(kind + " " + "".join(out))


def main():
    args = sys.argv[1:]
    if args and args[0] == "--check":
        check_vectors(args[1])
        return
    if len(args) != 1:
        sys.exit("usage: gen_js_segment_tables.py UCD_DIR")
    d = args[0]
    for fn in ("GraphemeBreakProperty.txt", "WordBreakProperty.txt", "SentenceBreakProperty.txt"):
        with open(os.path.join(d, fn), encoding="utf-8") as f:
            head = f.readline()
        if "17.0.0" not in head:
            sys.exit("%s is not Unicode 17.0.0: %s" % (fn, head.strip()))
    gb = read_prop(os.path.join(d, "GraphemeBreakProperty.txt"), GB)
    wb = read_prop(os.path.join(d, "WordBreakProperty.txt"), WB)
    sb = read_prop(os.path.join(d, "SentenceBreakProperty.txt"), SB)
    ep = read_prop(os.path.join(d, "emoji-data.txt"), ["", "Extended_Pictographic"])
    incb = read_prop(os.path.join(d, "DerivedCoreProperties.txt"), INCB, only="InCB")
    ln = read_letters(os.path.join(d, "UnicodeData.txt"))
    classes = []
    cix = {}
    cls = [0] * N
    for c in range(N):
        t = (gb[c], wb[c], sb[c], ep[c], incb[c], ln[c])
        i = cix.get(t)
        if i is None:
            i = len(classes)
            cix[t] = i
            classes.append(t)
        cls[c] = i
    if len(classes) >= 1 << 9:
        sys.exit("too many classes")
    runs = []
    for c in range(N):
        if c == 0 or cls[c] != cls[c - 1]:
            runs.append((c, cls[c]))

    def rec(v, n):
        return "".join(B64[(v >> (6 * k)) & 63] for k in range(n))
    run_str = "".join(rec(s | (k << 21), 5) for s, k in runs)
    ascii_str = "".join(rec(cls[c], 2) for c in range(128))
    # Class tuples: gb, wb, sb, flags (1 ExtPict, 2 letter-or-number, incb << 2), one base64 char each.
    cls_str = "".join(B64[g] + B64[w] + B64[s] + B64[e | (l << 1) | (i << 2)] for g, w, s, e, i, l in classes)
    out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "jssegmenttables.swift")

    def wrap(s):
        return "\\\n".join(s[i:i + 100] for i in range(0, len(s), 100))
    with open(out, "w", encoding="utf-8") as f:
        f.write("// GENERATED by tools/gen_js_segment_tables.py from the Unicode 17.0.0 UCD. Do not edit.\n")
        f.write("// UAX #29 break properties: %d classes, %d runs (the encoding is described in the script).\n\n"
                % (len(classes), len(runs)))
        f.write("// Property value numbers (the order of the lists in the script).\n")
        for name, vals in (("GB", GB), ("WB", WB), ("SB", SB), ("InCB", INCB)):
            f.write("//   %s: %s\n" % (name, " ".join("%d=%s" % (i, v) for i, v in enumerate(vals))))
        f.write("\nlet jsSegClassCount = %d\nlet jsSegRunCount = %d\n\n" % (len(classes), len(runs)))
        f.write('let jsSegClasses: StaticString = """\n%s\n"""\n\n' % wrap(cls_str))
        f.write('let jsSegASCII: StaticString = """\n%s\n"""\n\n' % wrap(ascii_str))
        f.write('let jsSegRuns: StaticString = """\n%s\n"""\n' % wrap(run_str))
    print("%s: %d classes, %d runs, %d bytes of table" % (out, len(classes), len(runs), len(run_str)))


if __name__ == "__main__":
    main()
