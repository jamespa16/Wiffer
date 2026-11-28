#!/usr/bin/env python3
"""Generate rootfs/share/intl.dat: lib/js's Intl data file (JS_ROADMAP T12).

    lib/js/tools/fetch_intl_data.sh [--sizes]      (fetches, then runs this)
    python3 -I lib/js/tools/gen_js_intl_data.py --cldr cldr-49.0.0-json-full.zip \\
        --cldr-version 49.0.0 --tzdata tzdata2026f.tar.gz --tzdata-version 2026f \\
        --out rootfs/share/intl.dat [--sizes] [--locales en,de,...]

Inputs are read straight from the release archives (never extracted into the
repository). tzdata is compiled with the system `zic` (slim TZif output) from
ziguard.awk's main-format data with PACKRATDATA=backzone PACKRATLIST=zone.tab,
the build ECMA-402 recommends: every zone.tab entry is a Zone with its own
history, the remaining Links resolve to their target.

en-US formatting stays built into lib/js. This file holds what every locale
needs (aliases, likely subtags, locale info, time zones) plus CLDR data for
the locale set, loaded by the engine on demand (JSRuntime.intlDataLoader;
jsintl_data.swift reads it in place, every read bounds-checked).

Format (little-endian):

  header   "WJSI" u16 version(1) u16 nsections u32 filelength u32 0
           nsections x { tag[4] u32 offset u32 length }
  list     u32 n; u32 end[n] (end of entry i, relative to the bytes that
           follow the end array); bytes.  Entry i = bytes[end[i-1] ..< end[i]]
  map      a list sorted bytewise by key, entries "key\\0value"
  u16s     u32 n; n x u16

Sections:

  VERS list   "cldr <v>", "tzdata <v>", "zic <v>", "locales <ids>"
  TZNM map    lowercase identifier -> identifier (every Zone and Link)
  TZPR u16s   per TZNM entry: TZNM index of its primary identifier
  TZRX u16s   per TZNM entry: TZRU index of its rules
  TZRU list   rules: u8 ntypes, u8 0, u16 ntrans; ntypes x {i32 utoff s,
              u8 isdst}; ntrans x i64 UTC s; ntrans x u8 type; then the
              POSIX TZ footer (for instants after the last transition).
              Instants before the first transition use type 0.
  TZPL list   primary identifiers, sorted (Intl.supportedValuesOf)
  TZRG map    region (ISO 3166) -> its zone.tab identifiers, space-separated
  TZCL map    primary identifier -> CLDR zone id, where they differ
  MZNM list   CLDR metazone ids, sorted
  MZZN map    identifier -> "mz,from,to;..." (MZNM index, epoch seconds or
              empty = open); identifiers sharing a CLDR zone share the value
  LALI map    language alias (lowercase, "-") -> replacement (UTS 35 C.1)
  SALI map    script alias (lowercase) -> replacement
  RALI map    region alias (lowercase) -> replacement(s), space-separated
  VALI map    variant alias -> replacement
  SDAL map    subdivision alias -> replacement(s)
  UVAL map    "key:value" -> canonical value, for -u- and -t- keys
  LIKE map    likely subtags: lowercase "und-arab" -> "ar-Arab-EG"
  CALP map    region -> preferred calendars (BCP 47 ids), space-separated
  HOUR map    region or lang-REGION -> "preferred allowed..." (timeData)
  WEEK map    region -> "firstDay minDays weekendStart weekendEnd"
  DFNU map    locale -> default numbering system (only where not latn)
  NUMS map    numbering system -> digits (UTF-8), numeric systems only
  RTLS list   right-to-left scripts, sorted (scriptMetadata rtl YES)
  LTRS list   left-to-right scripts, sorted (rtl NO; any other is unknown)
  CURR list   ISO 4217 currency codes, sorted
  LOCS list   CLDR locales with data, sorted ("und" is root)
  LPAR map    locale -> parent locale
  LPTH list   data paths, sorted ("numbers/symbols-numberSystem-latn/decimal")
  LVAL list   distinct data values
  LENT        u32 n (= LOCS count); u32 end[n] (cumulative entry counts);
              entries {u16 path, u32 value} sorted by path. A locale stores
              only what differs from its parent; lookups walk LPAR to "und".
  DPRU map    language -> CLDR day period rules (T12 Intl part 2a, dates;
              see build_date_extras)
  LPXT map    CLDR locale outside the set -> its ancestor in the set, where
              dropping subtags would give another one (en-AU -> en-001)

Sections are found by tag, so adding one keeps the format version (1): a
reader ignores tags it does not know and treats a missing one as no data.

The script checks the archive versions against --cldr-version and
--tzdata-version and fails on a mismatch.
"""
import argparse, io, json, os, re, struct, subprocess, sys, tarfile, tempfile, zipfile

# The locale set (JS_ROADMAP T12, Decision 1: Claude's default, for the user
# to confirm). CLDR ids: "pt" is Brazilian Portuguese, "zh" is zh-Hans.
DEFAULT_LOCALES = ["en", "en-GB", "de", "fr", "es", "it", "pt", "pt-PT", "nl", "sv", "pl", "ru", "uk",
                   "tr", "ar", "he", "hi", "ja", "ko", "zh", "zh-Hant"]

# CLDR packages/files per data category (main/<locale>/<file>).
CATEGORIES = [
    ("numbers", "cldr-numbers-full", "numbers.json"),
    ("currencies", "cldr-numbers-full", "currencies.json"),
    ("gregorian", "cldr-dates-full", "ca-gregorian.json"),
    ("dateFields", "cldr-dates-full", "dateFields.json"),
    ("timeZoneNames", "cldr-dates-full", "timeZoneNames.json"),
    ("listPatterns", "cldr-misc-full", "listPatterns.json"),
    ("layout", "cldr-misc-full", "layout.json"),
    ("units", "cldr-units-full", "units.json"),
    ("languages", "cldr-localenames-full", "languages.json"),
    ("territories", "cldr-localenames-full", "territories.json"),
    ("scripts", "cldr-localenames-full", "scripts.json"),
    ("localeDisplayNames", "cldr-localenames-full", "localeDisplayNames.json"),
]
DEFAULT_CATEGORIES = [c[0] for c in CATEGORIES] + ["plurals"]

CAL_BCP47 = {"gregorian": "gregory", "ethiopic-amete-alem": "ethioaa"}

# ECMA-402's sanctioned single units (IsSanctionedSingleUnitIdentifier):
# the only CLDR units kept, with the compound and duration patterns.
SANCTIONED_UNITS = set("""acre bit byte celsius centimeter day degree fahrenheit fluid-ounce foot gallon gigabit
gigabyte gram hectare hour inch kilobit kilobyte kilogram kilometer liter megabit megabyte meter microsecond mile
mile-scandinavian milliliter millimeter millisecond minute month nanosecond ounce percent petabyte pound second
stone terabit terabyte week yard year""".split())


def keep_path(cat, path, ctx):
    """The trims that keep the file web-sized (Decision 1): units are the
    sanctioned ones; currencies those in use somewhere today; time zone
    names without exemplar cities; language names for CLDR's modern-coverage
    languages; locale display names only patterns, keys and calendar names."""
    f = path.split("/")
    if cat == "units":
        return keep_unit(path)
    if cat == "currencies":
        return len(f) < 3 or f[2] in ctx["currencies"]
    if cat == "timeZoneNames":
        return f[-1] != "exemplarCity"
    if cat == "languages":
        return len(f) < 3 or f[2].split("-")[0] in ctx["languages"]
    if cat == "localeDisplayNames":
        return len(f) > 1 and (f[1] in ("localeDisplayPattern", "codePatterns", "keys")
                               or (f[1] == "types" and len(f) > 2 and f[2] == "calendar"))
    return True


def keep_unit(path):
    """units/<width>/<category-unit>/...: sanctioned units, per/times, durationUnit."""
    f = path.split("/")
    if len(f) < 3 or f[0] != "units":
        return True
    if f[1].startswith("durationUnit"):
        return True
    u = f[2]
    if u in ("per", "times"):
        return True
    return "-" in u and u.split("-", 1)[1] in SANCTIONED_UNITS


def die(msg):
    sys.stderr.write("error: " + msg + "\n")
    sys.exit(1)


# ---------------------------------------------------------------- encoding

def enc_list(items):
    items = [x if isinstance(x, bytes) else x.encode("utf-8") for x in items]
    out = bytearray(struct.pack("<I", len(items)))
    end = 0
    for x in items:
        end += len(x)
        out += struct.pack("<I", end)
    for x in items:
        out += x
    return bytes(out)


def enc_map(d):
    keys = sorted(d, key=lambda k: k.encode("utf-8"))
    return enc_list([k.encode("utf-8") + b"\0" + d[k].encode("utf-8") for k in keys]), keys


def enc_u16s(xs):
    return struct.pack("<I", len(xs)) + b"".join(struct.pack("<H", x) for x in xs)


# ---------------------------------------------------------------- tzdata

def build_tz(tgz_path, want_version):
    tmp = tempfile.mkdtemp(prefix="wiffer-tz-")
    src = os.path.join(tmp, "src")
    os.mkdir(src)
    with tarfile.open(tgz_path) as t:
        for m in t.getmembers():
            if not m.isfile() or "/" in m.name or m.name.startswith("."):
                continue
            with open(os.path.join(src, m.name), "wb") as f:
                f.write(t.extractfile(m).read())
    with open(os.path.join(src, "version")) as f:
        version = f.read().strip()
    if version != want_version:
        die("tzdata archive is %s, expected %s" % (version, want_version))
    files = ["africa", "antarctica", "asia", "australasia", "europe", "northamerica", "southamerica",
             "etcetera", "factory", "backward", "backzone"]
    zi = packrat_main(src, files).encode("utf-8")
    with open(os.path.join(src, "main.zi"), "wb") as f:
        f.write(zi)
    out = os.path.join(tmp, "out")
    subprocess.run(["zic", "-b", "slim", "-d", out, "main.zi"], cwd=src, check=True)
    zicv = subprocess.run(["zic", "--version"], capture_output=True, text=True).stdout.strip()
    zones, links = [], {}
    for line in zi.decode("utf-8").split("\n"):
        f = line.split("#")[0].split()
        if not f:
            continue
        if f[0] == "Zone":
            zones.append(f[1])
        elif f[0] == "Link":
            links[f[2]] = f[1]
    zones = [z for z in zones if z != "Factory"]
    zonetab = {}
    with open(os.path.join(src, "zone.tab")) as fh:
        for line in fh:
            if line.startswith("#") or not line.strip():
                continue
            cols = line.rstrip("\n").split("\t")
            zonetab.setdefault(cols[0], []).append(cols[2])
    rules = {}
    for z in zones:
        with open(os.path.join(out, z), "rb") as f:
            rules[z] = parse_tzif(f.read(), z)
    return version, zicv, zones, links, zonetab, rules


def packrat_main(src, files):
    """What tzdata's ziguard.awk makes of the files with DATAFORM=main
    PACKRATDATA=backzone PACKRATLIST=zone.tab (main.zi), redone here so no
    script from the archive runs: backzone Zones not in zone.tab are
    commented out, '#PACKRATLIST zone.tab' lines are enabled, and a Link
    overridden by a later Zone or Link of the same name is dropped."""
    packrat = set()
    with open(os.path.join(src, "zone.tab"), encoding="utf-8") as f:
        for line in f:
            if not line.startswith("#") and line.strip():
                packrat.add(line.split()[2])
    lines, linkline = [], {}
    ignored = False
    for fn in files:
        with open(os.path.join(src, fn), encoding="utf-8") as f:
            for line in f.read().split("\n"):
                if fn == "backzone" and re.match(r"#PACKRATLIST[\t ]+zone\.tab[\t ]", line):
                    line = re.sub(r"^#PACKRATLIST[\t ]+[^\t ]+[\t ]+", "", line)
                fl = line.split()
                if line.startswith("Zone"):
                    ignored = fn == "backzone" and fl[1] not in packrat
                if ignored and not line.startswith("Rule"):
                    line = "#" + line
                fl = line.split()
                if line.startswith("Zone") and fl[1] in linkline:
                    lines[linkline.pop(fl[1])] = ""
                if line.startswith("Link"):
                    if fl[2] in linkline:
                        lines[linkline[fl[2]]] = ""
                    linkline[fl[2]] = len(lines)
                lines.append(line)
    return "\n".join(lines) + "\n"


def parse_tzif(b, name):
    if b[:4] != b"TZif" or b[4] not in (0x32, 0x33, 0x34):
        die("%s: not TZif v2+" % name)

    def counts(off):
        return struct.unpack(">6I", b[off + 20:off + 44])
    isut, isstd, leap, timecnt, typecnt, charcnt = counts(0)
    off = 44 + timecnt * 5 + typecnt * 6 + charcnt + leap * 8 + isstd + isut
    isut, isstd, leap, timecnt, typecnt, charcnt = counts(off)
    p = off + 44
    times = list(struct.unpack(">%dq" % timecnt, b[p:p + 8 * timecnt]))
    p += 8 * timecnt
    idx = list(b[p:p + timecnt])
    p += timecnt
    types = []
    for i in range(typecnt):
        ut, dst, _ = struct.unpack(">iBB", b[p:p + 6])
        types.append((ut, dst))
        p += 6
    p += charcnt + leap * 12 + isstd + isut
    footer = b[p:].strip(b"\n").decode("ascii")
    # Canonical type list: (utoff, isdst) pairs, type 0 first; drop
    # transitions that change nothing we use.
    tl = [types[0]]
    out_t, out_i = [], []
    cur = types[0]
    for t, i in zip(times, idx):
        ty = types[i]
        if ty == cur:
            continue
        if ty not in tl:
            tl.append(ty)
        out_t.append(t)
        out_i.append(tl.index(ty))
        cur = ty
    if len(tl) > 255 or len(out_t) > 65535:
        die("%s: too many types/transitions" % name)
    blob = bytearray(struct.pack("<BBH", len(tl), 0, len(out_t)))
    for ut, dst in tl:
        blob += struct.pack("<iB", ut, dst)
    for t in out_t:
        blob += struct.pack("<q", t)
    blob += bytes(out_i)
    blob += footer.encode("ascii")
    return bytes(blob)


def primary_of(name, zones, links):
    """AvailableNamedTimeZoneIdentifiers' primary for an IANA name."""
    p = name
    if name != "UTC":
        seen = 0
        while p in links:
            p = links[p]
            seen += 1
            if seen > 10:
                die("link loop at " + name)
    if p in ("Etc/UTC", "Etc/GMT", "GMT"):
        p = "UTC"
    return p


# ---------------------------------------------------------------- CLDR

class CLDR:
    def __init__(self, path, want_version):
        self.z = zipfile.ZipFile(path)
        v = json.loads(self.z.read("cldr-core/package.json"))["version"]
        if v != want_version:
            die("CLDR archive is %s, expected %s" % (v, want_version))
        self.version = v
        self.names = set(self.z.namelist())

    def json(self, name):
        return json.loads(self.z.read(name))

    def supp(self, name):
        return self.json("cldr-core/supplemental/%s.json" % name)["supplemental"]

    def main(self, pkg, loc, fname):
        p = "%s/main/%s/%s" % (pkg, loc, fname)
        if p not in self.names:
            return None
        return self.json(p)["main"][loc]


def flatten(o, prefix, out):
    if isinstance(o, dict):
        for k, v in o.items():
            flatten(v, prefix + "/" + k if prefix else k, out)
    elif isinstance(o, list):
        for i, v in enumerate(o):
            flatten(v, "%s/%d" % (prefix, i), out)
    else:
        out[prefix] = str(o)


def is_uvalue(s):
    return re.fullmatch(r"[0-9a-z]{3,8}(-[0-9a-z]{3,8})*", s) is not None


def build_cldr(c, locales, cats, zones, links, primaries):
    sec = {}
    sizes = {}
    al = c.supp("aliases")["metadata"]["alias"]
    sec["LALI"] = {k.lower().replace("_", "-"): v["_replacement"] for k, v in al["languageAlias"].items()}
    sec["SALI"] = {k.lower(): v["_replacement"] for k, v in al["scriptAlias"].items()}
    sec["RALI"] = {k.lower(): v["_replacement"] for k, v in al["territoryAlias"].items()}
    sec["VALI"] = {k.lower(): v["_replacement"] for k, v in al["variantAlias"].items()}
    sec["SDAL"] = {k.lower(): v["_replacement"] for k, v in al["subdivisionAlias"].items()}
    # -u- / -t- value aliases from the BCP 47 data: deprecated -> preferred,
    # and alias names that are well-formed values -> the type name.
    uval = {}
    for n in sorted(x for x in c.names if x.startswith("cldr-bcp47/bcp47/") and x.endswith(".json")):
        kw = c.json(n).get("keyword", {})
        for ext in ("u", "t"):
            for key, types in kw.get(ext, {}).items():
                if not isinstance(types, dict):
                    continue
                names = {t for t, i in types.items() if not t.startswith("_") and isinstance(i, dict)}
                for tname, info in types.items():
                    if tname not in names:
                        continue
                    if info.get("_deprecated") in (True, "true") and info.get("_preferred"):
                        uval[key + ":" + tname] = info["_preferred"]
                for tname, info in types.items():
                    if tname not in names or info.get("_deprecated") in (True, "true"):
                        continue
                    for a in info.get("_alias", "").split():
                        a = a.lower()
                        if a not in names and is_uvalue(a) and (key + ":" + a) not in uval:
                            uval[key + ":" + a] = tname
    sec["UVAL"] = uval
    sec["LIKE"] = {k.lower(): v for k, v in c.supp("likelySubtags")["likelySubtags"].items()}
    cp = c.supp("calendarPreferenceData")["calendarPreferenceData"]
    sec["CALP"] = {k: " ".join(CAL_BCP47.get(x, x) for x in v) for k, v in cp.items()}
    td = c.supp("timeData")["timeData"]
    sec["HOUR"] = {k: v["_preferred"] + " " + v["_allowed"] for k, v in td.items()}
    wd = c.supp("weekData")["weekData"]
    regions = set(wd["firstDay"]) | set(wd["minDays"]) | set(wd["weekendStart"]) | set(wd["weekendEnd"])
    week = {}
    for r in regions:
        if "-alt-" in r:
            continue
        week[r] = " ".join([wd["firstDay"].get(r, wd["firstDay"]["001"]), wd["minDays"].get(r, wd["minDays"]["001"]),
                            wd["weekendStart"].get(r, wd["weekendStart"]["001"]),
                            wd["weekendEnd"].get(r, wd["weekendEnd"]["001"])])
    sec["WEEK"] = week
    ns = c.supp("numberingSystems")["numberingSystems"]
    sec["NUMS"] = {k: v["_digits"] for k, v in ns.items() if v.get("_type") == "numeric"}
    dfnu = {}
    for n in c.names:
        m = re.fullmatch(r"cldr-numbers-full/main/([^/]+)/numbers.json", n)
        if m:
            d = c.json(n)["main"][m.group(1)]["numbers"]
            if d.get("defaultNumberingSystem", "latn") != "latn":
                dfnu[m.group(1)] = d["defaultNumberingSystem"]
    sec["DFNU"] = dfnu
    sm = c.json("cldr-core/scriptMetadata.json")["scriptMetadata"]
    sec["RTLS"] = sorted(k for k, v in sm.items() if v.get("rtl") == "YES")
    sec["LTRS"] = sorted(k for k, v in sm.items() if v.get("rtl") == "NO")
    cur = c.json("cldr-bcp47/bcp47/currency.json")["keyword"]["u"]["cu"]
    sec["CURR"] = sorted(k.upper() for k, v in cur.items()
                         if not k.startswith("_") and len(k) == 3 and isinstance(v, dict))
    # Metazones, keyed by IANA identifier through the BCP 47 tz aliases.
    mzj = c.supp("metaZones")["metaZones"]
    info = {}

    def walk(o, pre):
        for k, v in o.items():
            if isinstance(v, list):
                info[pre + k] = v
            else:
                walk(v, pre + k + "/")
    walk(mzj["metazoneInfo"]["timezone"], "")
    mznames = sorted({u["usesMetazone"]["_mzone"] for v in info.values() for u in v})
    mzix = {m: i for i, m in enumerate(mznames)}

    def seconds(s):
        if not s:
            return ""
        m = re.fullmatch(r"(\d+)-(\d+)-(\d+) (\d+):(\d+)(?::(\d+))?", s)
        if m is None:
            die("metazone time " + s)
        y, mo, d, h, mi = map(int, m.groups()[:5])
        import datetime
        e = datetime.datetime(y, mo, d, h, mi, int(m.group(6) or 0)) - datetime.datetime(1970, 1, 1)
        return str(int(e.total_seconds()))
    tzb = c.json("cldr-bcp47/bcp47/timezone.json")["keyword"]["u"]["tz"]
    cldr_id = {}
    for k, v in tzb.items():
        if k.startswith("_") or not isinstance(v, dict):
            continue
        al_ = v.get("_alias", "").split()
        for a in al_:
            cldr_id[a] = al_[0]
    sec["TZCL"] = {p: cldr_id[p] for p in primaries if cldr_id.get(p, p) != p}
    mzzn = {}
    for name in primaries:
        cid = cldr_id.get(name, name)
        if cid not in info:
            continue
        mzzn[name] = ";".join("%d,%s,%s" % (mzix[u["usesMetazone"]["_mzone"]], seconds(u["usesMetazone"].get("_from")),
                                            seconds(u["usesMetazone"].get("_to"))) for u in info[cid])
    sec["MZNM"] = mznames
    sec["MZZN"] = mzzn
    # Locales: the set plus every parent up to root.
    par = c.supp("parentLocales")["parentLocales"]["parentLocale"]

    def parent(loc):
        if loc in par:
            return par[loc]
        if "-" in loc:
            return loc.rsplit("-", 1)[0]
        return "und"
    all_locs = []
    for l in locales:
        x = l
        while True:
            if x not in all_locs:
                all_locs.append(x)
            if x == "und":
                break
            x = parent(x)
    all_locs.sort(key=lambda s: s.encode())
    sec["LOCS"] = all_locs
    sec["LPAR"] = {l: parent(l) for l in all_locs if l != "und"}
    # Data, per category, flattened; each locale keeps only what differs
    # from its (resolved) parent.
    plur = {}
    if "plurals" in cats:
        for typ in ("cardinal", "ordinal"):
            fname = "plurals" if typ == "cardinal" else "ordinals"
            d = c.supp(fname)["plurals-type-" + typ]
            plur[typ] = d
    cd = c.supp("currencyData")["currencyData"]
    ctx = {"currencies": {cu for es in cd["region"].values() for e in es for cu, i in e.items()
                          if "_to" not in i and i.get("_tender") != "false"},
           "languages": {k.split("-")[0] for k, v in c.json("cldr-core/coverageLevels.json")["coverageLevels"].items()
                         if v == "modern"}}
    resolved = {}
    for l in all_locs:
        flat = {}
        for cat, pkg, fname in CATEGORIES:
            if cat not in cats:
                continue
            m = c.main(pkg, l, fname)
            if m is None:
                continue
            m = dict(m)
            m.pop("identity", None)
            f = {}
            flatten(m, "", f)
            for k, v in f.items():
                if not keep_path(cat, k, ctx):
                    continue
                flat[k] = (cat, v)
        lang = l.split("-")[0]
        for typ, d in plur.items():
            if lang in d and (l == lang or l == "und"):
                for k, v in d[lang].items():
                    flat["plurals/%s/%s" % (typ, k.replace("pluralRule-count-", ""))] = ("plurals", v)
        resolved[l] = flat
    stored = {}

    def depth(l):
        n = 0
        while l != "und":
            l = sec["LPAR"][l]
            n += 1
        return n
    for l in sorted(all_locs, key=depth):
        mine = resolved[l]
        if l == "und":
            stored[l] = mine
            continue
        # resolved value of the parent chain
        chain = []
        x = sec["LPAR"][l]
        while True:
            chain.append(x)
            if x == "und":
                break
            x = sec["LPAR"][x]
        def inherited(k):
            for p in chain:
                if k in stored[p]:
                    return stored[p][k][1]
            return None
        stored[l] = {k: v for k, v in mine.items() if inherited(k) != v[1]}
    paths = sorted({k for s in stored.values() for k in s}, key=lambda s: s.encode())
    if len(paths) > 65535:
        die("too many paths")
    pix = {p: i for i, p in enumerate(paths)}
    vals, vix = [], {}
    ents = []
    for l in all_locs:
        e = []
        for k in sorted(stored[l], key=lambda s: s.encode()):
            v = stored[l][k][1]
            if v not in vix:
                vix[v] = len(vals)
                vals.append(v)
            e.append((pix[k], vix[v], stored[l][k][0]))
        ents.append(e)
    # size per category (entries + their share of paths/values)
    for cat in cats:
        n = sum(1 for e in ents for x in e if x[2] == cat)
        pb = sum(len(p.encode()) + 4 for p in paths if any(stored[l].get(p, ("",))[0] == cat for l in all_locs))
        sizes[cat] = (n, n * 6 + pb)
    sec["LPTH"] = paths
    sec["LVAL"] = vals
    lent = bytearray(struct.pack("<I", len(all_locs)))
    tot = 0
    for e in ents:
        tot += len(e)
        lent += struct.pack("<I", tot)
    for e in ents:
        for p, v, _ in e:
            lent += struct.pack("<HI", p, v)
    sec["LENT"] = bytes(lent)
    return sec, sizes


# ---------------------------------------------------------------- T12 Intl part 2a: dates

def build_date_extras(c, locales):
    """DateTimeFormat data beyond the per-locale Gregorian calendar (which
    is in the locale data already). Sections:

      DPRU map  language (CLDR dayPeriodRuleSet key, "-" for "_") ->
                "name:from-before;..." in minutes after midnight ("before"
                may be 1440), or "name@at" for the at-rules (midnight,
                noon). The flexible day periods of the "B" pattern letter.
      LPXT map  CLDR locale outside the set -> the set locale it inherits
                from, where that is not the truncation fallback (en-AU ->
                en-001): the data locale of a requested tag.
    """
    sec = {}
    rules = c.supp("dayPeriods")["dayPeriodRuleSet"]
    langs = set()
    for l in locales:
        langs.add(l)
        langs.add(l.split("-")[0])

    def minutes(s):
        h, m = s.split(":")
        return int(h) * 60 + int(m)
    dpru = {}
    for k, v in rules.items():
        key = k.replace("_", "-")
        if key not in langs:
            continue
        items = []
        for name in sorted(v):
            r = v[name]
            if "_at" in r:
                items.append("%s@%d" % (name, minutes(r["_at"])))
            else:
                items.append("%s:%d-%d" % (name, minutes(r["_from"]), minutes(r["_before"])))
        dpru[key] = ";".join(items)
    sec["DPRU"] = dpru
    # LPXT: CLDR locales outside the set whose nearest ancestor in the set
    # is not what dropping subtags gives (en-AU -> en-001, pt-AO -> pt-PT).
    par = c.supp("parentLocales")["parentLocales"]["parentLocale"]
    inset = set(locales) | {"en-001"}

    def parent(loc):
        if loc in par:
            return par[loc]
        if "-" in loc:
            return loc.rsplit("-", 1)[0]
        return "und"

    def first_in_set(loc, chain):
        x = loc
        for _ in range(10):
            if x in inset:
                return x
            if x in ("und", "root"):
                return None
            x = chain(x)
        return None
    every = sorted({n.split("/")[2] for n in c.names if n.startswith("cldr-dates-full/main/")})
    lpxt = {}
    for l in every:
        if l in inset or l.split("-")[0] not in langs:
            continue
        p = first_in_set(l, parent)
        q = first_in_set(l, lambda x: x.rsplit("-", 1)[0] if "-" in x else "und")
        if p is not None and p != q:
            lpxt[l] = p
    sec["LPXT"] = lpxt
    return sec


# ---------------------------------------------------------------- main

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cldr", required=True)
    ap.add_argument("--cldr-version", required=True)
    ap.add_argument("--tzdata", required=True)
    ap.add_argument("--tzdata-version", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--locales", default=",".join(DEFAULT_LOCALES))
    ap.add_argument("--categories", default=",".join(DEFAULT_CATEGORIES))
    ap.add_argument("--sizes", action="store_true")
    a = ap.parse_args()
    locales = [x for x in a.locales.split(",") if x]
    cats = [x for x in a.categories.split(",") if x]

    tzv, zicv, zones, links, zonetab, rules = build_tz(a.tzdata, a.tzdata_version)
    names = sorted(set(zones) | set(links), key=lambda s: (s.lower().encode(), s.encode()))
    lower = [n.lower() for n in names]
    if len(set(lower)) != len(lower):
        die("time zone names differ only in case")
    prim = {n: primary_of(n, zones, links) for n in names}
    primaries = sorted(set(prim.values()), key=lambda s: s.encode())
    for p in primaries:
        if p != "UTC" and p not in rules:
            die("primary %s has no rules" % p)
    rule_names = sorted(set(primaries) - {"UTC"} | {"Etc/UTC"}, key=lambda s: s.encode())
    rix = {n: i for i, n in enumerate(rule_names)}
    nix = {n: i for i, n in enumerate(names)}
    sec = {}
    sec["TZNM"] = enc_list([l.encode() + b"\0" + n.encode() for l, n in zip(lower, names)])
    sec["TZPR"] = enc_u16s([nix[prim[n]] for n in names])
    sec["TZRX"] = enc_u16s([rix["Etc/UTC" if prim[n] == "UTC" else prim[n]] for n in names])
    sec["TZRU"] = enc_list([rules[n] for n in rule_names])
    sec["TZPL"] = enc_list(primaries)
    sec["TZRG"] = enc_map({k: " ".join(sorted(v)) for k, v in zonetab.items()})[0]

    c = CLDR(a.cldr, a.cldr_version)
    cs, sizes = build_cldr(c, locales, cats, zones, links, primaries)
    for k, v in cs.items():
        if k in ("LENT",):
            sec[k] = v
        elif isinstance(v, dict):
            sec[k] = enc_map(v)[0]
        else:
            sec[k] = enc_list(v)
    # T12 Intl part 2a (dates): extra sections, each a map.
    for k, v in build_date_extras(c, locales).items():
        sec[k] = enc_map(v)[0]
    sec["VERS"] = enc_list(["cldr " + c.version, "tzdata " + tzv, "zic " + zicv.split("\n")[0],
                            "locales " + " ".join(locales)])
    order = ["VERS"] + sorted(k for k in sec if k != "VERS")
    head = 16 + 12 * len(order)
    body = bytearray()
    dirs = bytearray()
    for k in order:
        while (head + len(body)) % 4:
            body += b"\0"
        dirs += k.encode() + struct.pack("<II", head + len(body), len(sec[k]))
        body += sec[k]
    total = head + len(body)
    data = b"WJSI" + struct.pack("<HHII", 1, len(order), total, 0) + bytes(dirs) + bytes(body)
    os.makedirs(os.path.dirname(a.out) or ".", exist_ok=True)
    with open(a.out, "wb") as f:
        f.write(data)
    print("%s: %d bytes (cldr %s, tzdata %s; %d identifiers, %d primary, %d rule sets; %d locales)" % (
        a.out, total, c.version, tzv, len(names), len(primaries), len(rule_names), len(cs["LOCS"])))
    if a.sizes:
        for k in order:
            print("  %s %8d" % (k, len(sec[k])))
        tzsum = sum(len(sec[k]) for k in order if k.startswith("TZ"))
        mzsum = sum(len(sec[k]) for k in ("MZNM", "MZZN"))
        locsum = sum(len(sec[k]) for k in ("LOCS", "LPAR", "LPTH", "LVAL", "LENT"))
        print("  time zones %d, metazones %d, locale data %d, other %d" % (
            tzsum, mzsum, locsum, total - tzsum - mzsum - locsum))
        for cat, (n, b) in sizes.items():
            print("  category %-20s %6d entries, ~%d bytes of entries+paths" % (cat, n, b))


if __name__ == "__main__":
    main()
