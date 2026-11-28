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
DEFAULT_LOCALES = ["en", "en-GB", "en-IN", "de", "fr", "es", "it", "pt", "pt-PT", "nl", "sv", "pl", "ru", "uk",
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
DEFAULT_CATEGORIES = [c[0] for c in CATEGORIES] + ["plurals", "pluralRanges"]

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
    if "-" not in u:
        return False
    name = u.split("-", 1)[1]
    if name in SANCTIONED_UNITS:
        return True
    # T12 part 2b: CLDR's own names for sanctioned "x-per-y" compounds
    # (kilometer-per-hour, mile-per-gallon, ...), used before composing.
    xy = name.split("-per-")
    return len(xy) == 2 and xy[0] in SANCTIONED_UNITS and xy[1] in SANCTIONED_UNITS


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
            pk = l if l in d else lang   # T12 part 2b: pt-PT has its own rules
            if pk in d and (l == pk or l == "und"):
                for k, v in d[pk].items():
                    flat["plurals/%s/%s" % (typ, k.replace("pluralRule-count-", ""))] = ("plurals", v)
        flat.update(part2b_locale_paths(c, l, cats))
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
    sec.update(part2b_sections(c))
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


# ---------------------------------------------------------------- T12 part 2b
# NumberFormat / PluralRules / Collator data (JS_ROADMAP T12, Intl part 2b),
# kept in its own section so the other part-2 generator work merges cleanly.

_PLURAL_RANGES = {}


# Root's own symbols for numbering systems other than latn (arab, arabext,
# ...), from CLDR's common/main/root.xml: cldr-json's und has only latn, but
# ICU (and test262) use them for any locale without its own, so
# en-u-nu-arab has the decimal sign U+066B. Filled by main() when
# --cldr-common is given.
_ROOT_SYMBOLS = {}


def root_numbering_symbols(cldr_common):
    doc = zipfile.ZipFile(cldr_common).read("common/main/root.xml").decode("utf-8")
    out = {}
    for m in re.finditer(r'<symbols numberSystem="(\w+)">(.*?)</symbols>', doc, re.S):
        nu, body = m.groups()
        if nu == "latn" or "<alias" in body:
            continue
        for e in re.finditer(r"<(\w+)>([^<]*)</\1>", body):
            out["numbers/symbols-numberSystem-%s/%s" % (nu, e.group(1))] = e.group(2)
    return out


def part2b_locale_paths(c, l, cats):
    """Extra per-locale paths: pluralRanges/<start>-<end> -> category, from
    CLDR's supplemental pluralRanges (keyed by language or locale); root's
    numbering-system symbols (_ROOT_SYMBOLS) for und."""
    out = {}
    if l == "und" and "numbers" in cats:
        for k, v in _ROOT_SYMBOLS.items():
            out[k] = ("numbers", v)
    if "pluralRanges" in cats:
        if not _PLURAL_RANGES:
            _PLURAL_RANGES.update(c.supp("pluralRanges")["plurals"])
        key = l if l in _PLURAL_RANGES else l.split("-")[0]
        if key in _PLURAL_RANGES and (l == key or l == "und"):
            for k, v in _PLURAL_RANGES[key].items():
                m = re.fullmatch(r"pluralRange-start-(\w+)-end-(\w+)", k)
                if m:
                    out["pluralRanges/%s-%s" % m.groups()] = ("pluralRanges", v)
    return out


def part2b_sections(c):
    """Locale-independent sections added by part 2b:
       CURD map  ISO 4217 code -> fraction digits, where not 2 (currencyData)"""
    sec = {}
    fr = c.supp("currencyData")["currencyData"]["fractions"]
    sec["CURD"] = {k: v["_digits"] for k, v in fr.items() if k != "DEFAULT" and v.get("_digits", "2") != "2"}
    # PLRL map  "<lang>:c" / "<lang>:o" -> "one\x02<rule>\x03few\x02<rule>..."
    #           every CLDR language's cardinal / ordinal rules, samples
    #           stripped (PluralRules serves every language CLDR has rules for)
    plrl = {}
    for typ, fname, tag in (("cardinal", "plurals", "c"), ("ordinal", "ordinals", "o")):
        for lang, rules in c.supp(fname)["plurals-type-" + typ].items():
            items = []
            for k, v in rules.items():
                cat = k.replace("pluralRule-count-", "")
                if cat != "other":
                    items.append(cat + "\x02" + v.split("@")[0].strip())
            plrl[lang + ":" + tag] = "\x03".join(items)
    sec["PLRL"] = plrl
    return sec


# ------------------------------------------------- T12 part 2b: collation
# The root collation is the DUCET of Unicode 17.0 (allkeys.txt; CLDR 49's
# own allkeys_CLDR.txt is UCA 18). Tailorings are CLDR 49's
# common/collation/<lang>.xml rules, compiled here into weights.
#
# Weights. A root collation element (CE) is packed in a u32: primary bits
# 0-15, secondary 16-24, tertiary 25-29, bit 30 variable. Tailored CEs are
# "expanded" (the engine expands root CEs the same way): P = p << 16 | sub,
# S = s << 8 | sub, T = t << 8 | sub (+ bit 31 variable, bit 30 "second
# implicit CE"), so a tailoring inserts up to 65535 / 255 / 255 items after
# a weight without touching the root's.
#
#   COLR  u32 n; n x {u32 first cp | (count-1) << 21 ... see below}
#         runs of single-CE code points: u32 start, u32 count << 16 | 0,
#         u32 CE; consecutive code points whose primaries step by one share
#         a run (CE of start + k: primary + k)
#   COLM  u32 n; n x {u32 cp, u32 CE index | count << 24} multi-CE singles,
#         CEs in COLC
#   COLC  u32 n; n x u32 packed CEs
#   COLX  map  contraction (UTF-8 of the NFD sequence) -> expanded CEs
#         (12 bytes each: P, S, T); key "root\x01<seq>" or "<tailoring>\x01<seq>"
#   COLS  u32 n; sorted code points that start a contraction (any tailoring)
#   COLT  map  "<lang>[-<Script>]/<type>" -> settings "alternate=shifted;
#         caseFirst=upper;maxlen=3;reorder=lo:hi:new,...;"; single-code-point
#         tailored CEs are COLX entries of one code point
#   COLI  u32 n; Unified_Ideograph ranges (start, end) for implicit weights
#   COLW  u32 n; @implicitweights (start, end, base)

UCA_SKIP_LOCALES = {"zh", "zh-Hant"}   # pinyin / stroke orders: ~40k Han each


def uca_parse(path):
    single, multi = {}, {}
    implicit = []
    version = None
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.rstrip("\n")
            if line.startswith("@version"):
                version = line.split()[1]
                continue
            if line.startswith("@implicitweights"):
                m = re.match(r"@implicitweights\s+([0-9A-F]+)\.\.([0-9A-F]+);\s*([0-9A-F]+)", line)
                implicit.append((int(m.group(1), 16), int(m.group(2), 16), int(m.group(3), 16)))
                continue
            line = line.split("#")[0].strip()
            if not line or ";" not in line:
                continue
            k, v = line.split(";", 1)
            cps = tuple(int(x, 16) for x in k.split())
            ces = []
            for m in re.finditer(r"\[([.*])([0-9A-F]{4})\.([0-9A-F]{4})\.([0-9A-F]{4})\]", v):
                ces.append((int(m.group(2), 16), int(m.group(3), 16), int(m.group(4), 16), m.group(1) == "*"))
            (single if len(cps) == 1 else multi)[cps if len(cps) > 1 else cps[0]] = ces
    return version, single, multi, implicit


def uca_ranges(path, prop):
    out = []
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.split("#")[0].strip()
            if not line:
                continue
            a, b = [x.strip() for x in line.split(";")[:2]]
            if b != prop:
                continue
            r = a.split("..")
            out.append((int(r[0], 16), int(r[-1], 16)))
    return sorted(out)


def uca_scripts(path):
    sc = {}
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.split("#")[0].strip()
            if not line:
                continue
            a, b = [x.strip() for x in line.split(";")[:2]]
            r = a.split("..")
            for c in range(int(r[0], 16), int(r[-1], 16) + 1):
                sc[c] = b
    return sc


# ISO 15924 codes used in [reorder] -> Scripts.txt names.
UCA_SCRIPT_CODES = {"Latn": "Latin", "Cyrl": "Cyrillic", "Hebr": "Hebrew", "Arab": "Arabic", "Deva": "Devanagari",
                    "Beng": "Bengali", "Guru": "Gurmukhi", "Gujr": "Gujarati", "Orya": "Oriya", "Taml": "Tamil",
                    "Telu": "Telugu", "Knda": "Kannada", "Mlym": "Malayalam", "Sinh": "Sinhala", "Thai": "Thai",
                    "Grek": "Greek", "Hang": "Hangul", "Hani": "Han", "Kana": "Katakana", "Hira": "Hiragana",
                    "Bopo": "Bopomofo", "Armn": "Armenian", "Geor": "Georgian", "Ethi": "Ethiopic"}


class UCA:
    def __init__(self, path, ucd):
        self.version, self.single, self.multi, self.implicit = uca_parse(path)
        self.unified = uca_ranges(os.path.join(ucd, "PropList.txt"), "Unified_Ideograph")
        self.script = uca_scripts(os.path.join(ucd, "Scripts.txt"))

    def implicit_ces(self, c):
        for a, b, base in self.implicit:
            if a <= c <= b:
                return [(base, 0x20, 2, False), ((c - a) | 0x8000, 0, 0, False)]
        uni = any(a <= c <= b for a, b in self.unified)
        core = (0x4E00 <= c <= 0x9FFF) or (0xF900 <= c <= 0xFAFF)
        base = 0xFB40 if uni and core else (0xFB80 if uni else 0xFBC0)
        return [(base + (c >> 15), 0x20, 2, False), ((c & 0x7FFF) | 0x8000, 0, 0, False)]

    def ces(self, seq):
        """Root CEs of an NFD code point sequence (longest contraction match)."""
        out = []
        i = 0
        while i < len(seq):
            for L in range(min(4, len(seq) - i), 1, -1):
                t = tuple(seq[i:i + L])
                if t in self.multi:
                    out += self.multi[t]
                    i += L
                    break
            else:
                c = seq[i]
                out += self.single.get(c) or self.implicit_ces(c)
                i += 1
        return out


def uca_expand(ce, second_implicit=False):
    p, s, t, v = ce
    return (p << 16, s << 8, (t << 8) | (0x80000000 if v else 0) | (0x40000000 if second_implicit else 0))


def uca_nfd(s):
    import unicodedata
    return [ord(ch) for ch in unicodedata.normalize("NFD", s)]


def uca_rule_tokens(text):
    """Tokens of a CLDR collation rule string: ('set', str) | ('reset', before, str)
    | ('rel', level, star, prefix, str, extension)."""
    # Unescape \\uXXXX and quotes, keeping operators distinguishable: quoted
    # or escaped characters are marked with a private flag.
    chars = []   # (char, literal?)
    i = 0
    n = len(text)
    while i < n:
        c = text[i]
        if c == "#":
            while i < n and text[i] != "\n":
                i += 1
            continue
        if c == "\\" and i + 1 < n:
            if text[i + 1] == "u":
                chars.append((chr(int(text[i + 2:i + 6], 16)), True)); i += 6; continue
            if text[i + 1] == "U":
                chars.append((chr(int(text[i + 2:i + 10], 16)), True)); i += 10; continue
            chars.append((text[i + 1], True)); i += 2; continue
        if c == "'":
            j = text.find("'", i + 1)
            if j == i + 1:
                chars.append(("'", True)); i += 2; continue
            for ch in text[i + 1:j]:
                chars.append((ch, True))
            i = j + 1
            continue
        chars.append((c, False))
        i += 1
    toks = []
    k = 0
    m = len(chars)

    def skipws():
        nonlocal k
        while k < m and not chars[k][1] and chars[k][0].isspace():
            k += 1

    def text_item():
        nonlocal k
        out = ""
        while k < m:
            ch, lit = chars[k]
            if not lit and (ch.isspace() or ch in "<=&|/[]"):
                break
            out += ch
            k += 1
        return out

    def bracket():
        nonlocal k
        depth = 0
        out = ""
        while k < m:
            ch, lit = chars[k]
            if not lit and ch == "[":
                depth += 1
            if not lit and ch == "]":
                depth -= 1
                if depth == 0:
                    k += 1
                    return out[1:]
            out += ch
            k += 1
        return out[1:]
    while True:
        skipws()
        if k >= m:
            break
        ch, lit = chars[k]
        if not lit and ch == "[":
            toks.append(("set", bracket().strip()))
        elif not lit and ch == "&":
            k += 1
            skipws()
            before = 0
            if k < m and chars[k] == ("[", False):
                b = bracket().strip()
                mm = re.fullmatch(r"before\s+(\d)", b)
                if mm:
                    before = int(mm.group(1))
                    skipws()
                    if k < m and chars[k] == ("[", False):
                        toks.append(("reset", before, "[" + bracket().strip() + "]"))
                        continue
                else:
                    toks.append(("reset", 0, "[" + b + "]"))
                    continue
            toks.append(("reset", before, text_item()))
        elif not lit and ch in "<=":
            level = 0
            if ch == "=":
                k += 1
            else:
                while k < m and chars[k] == ("<", False):
                    level += 1
                    k += 1
            star = k < m and chars[k] == ("*", False)
            if star:
                k += 1
            skipws()
            item = text_item()
            prefix = ""
            skipws()
            if k < m and chars[k] == ("|", False):
                k += 1
                skipws()
                prefix, item = item, text_item()
                skipws()
            ext = ""
            if k < m and chars[k] == ("/", False):
                k += 1
                skipws()
                ext = text_item()
            toks.append(("rel", min(level, 3), star, prefix, item, ext))
        else:
            k += 1   # stray character
    return toks


def uca_star_items(s):
    """'a-c' ranges inside a star list."""
    out = []
    i = 0
    while i < len(s):
        if i + 2 < len(s) and s[i + 1] == "-":
            for c in range(ord(s[i]), ord(s[i + 2]) + 1):
                out.append(chr(c))
            i += 3
        else:
            out.append(s[i])
            i += 1
    return out


class UCATailoring:
    """One compiled tailoring: settings and sequence -> expanded CEs."""

    def __init__(self, uca, last_regular):
        self.uca = uca
        self.last_regular = last_regular
        self.map = {}          # tuple(cps) -> [expanded CE]
        self.settings = {}
        self.reorder = []
        self.used = {}         # (level, weight-tuple) -> next sub for chained inserts

    def expanded(self, seq):
        """Current CEs (tailored or root) of a sequence."""
        out = []
        i = 0
        while i < len(seq):
            for L in range(min(6, len(seq) - i), 0, -1):
                t = tuple(seq[i:i + L])
                if t in self.map:
                    out += self.map[t]
                    i += L
                    break
                if L > 1 and t in self.uca.multi:
                    out += [uca_expand(x) for x in self.uca.multi[t]]
                    i += L
                    break
            else:
                c = seq[i]
                r = self.uca.single.get(c)
                if r:
                    out += [uca_expand(x) for x in r]
                else:
                    a, b = self.uca.implicit_ces(c)
                    out += [uca_expand(a), uca_expand(b, True)]
                i += 1
        return out

    def apply(self, rules, importer):
        pos = None   # current CE list
        for tok in uca_rule_tokens(rules):
            if tok[0] == "set":
                self.setting(tok[1], importer)
                continue
            if tok[0] == "reset":
                _, before, text = tok
                if text == "[last regular]":
                    pos = [(self.last_regular << 16 | 0xFF00, 0x20 << 8, 2 << 8)]
                elif text.startswith("["):
                    pos = None
                    continue
                else:
                    pos = list(self.expanded(uca_nfd(text)))
                    if before and pos:
                        # Just below the reset at that level.
                        i = len(pos) - 1
                        p, s, t = pos[i]
                        if before == 1:
                            pos[i] = ((p & ~0xFFFF) - 0x8000, 0x20 << 8, 2 << 8)
                        elif before == 2:
                            pos[i] = (p, (s & ~0xFF) - 0x80, 2 << 8)
                        else:
                            pos[i] = (p, s, (t & ~0xFF) - 0x80)
                continue
            _, level, star, prefix, item, ext = tok
            if pos is None:
                continue
            items = uca_star_items(item) if star else [item]
            for it in items:
                if not it:
                    continue
                # Han reorderings (ja JIS kanji order, ko hanja by reading)
                # are not compiled: ~580 KB for two locales; Han keeps the
                # root (radical-stroke implicit) order there.
                if all(any(a <= ord(ch) <= b for a, b in self.uca.unified) for ch in it):
                    continue
                if level == 0:
                    new = list(pos)
                else:
                    new = list(pos)
                    i = len(new) - 1
                    while i > 0 and ((level == 1 and new[i][0] == 0) or (level == 2 and new[i][1] == 0)):
                        i -= 1
                    p, s, t = new[i]
                    flags = t & 0xC0000000
                    t &= 0xFFFFFF
                    if level == 1:
                        new[i] = (p + 1, 0x20 << 8, 2 << 8)
                    elif level == 2:
                        new[i] = (p, s + 1, 2 << 8)
                    else:
                        new[i] = (p, s, (t + 1) | flags)
                    new = new[:i + 1]
                pos = new
                key = uca_nfd(prefix + it)
                ces = list(new)
                if prefix:
                    ces = list(self.expanded(uca_nfd(prefix))) + ces
                if ext:
                    ces = ces + list(self.expanded(uca_nfd(ext)))
                self.map[tuple(key)] = ces

    def setting(self, s, importer):
        f = s.split()
        if not f:
            return
        if f[0] == "import":
            importer(self, f[1])
        elif f[0] == "alternate":
            self.settings["alternate"] = f[1]
        elif f[0] == "caseFirst":
            self.settings["caseFirst"] = f[1]
        elif f[0] == "backwards":
            self.settings["backwards"] = f[1]
        elif f[0] == "reorder":
            self.reorder = f[1:]


def uca_reorder_map(uca, codes):
    """[reorder ...]: primary-range moves (16-bit) as (lo, hi, newlo)."""
    first = uca.single[ord("a")][0][0]
    # Script of each root primary from the first code point that has it.
    prim_script = {}
    for c in sorted(uca.single):
        ces = uca.single[c]
        if not ces or ces[0][0] < first:
            continue
        p = ces[0][0]
        if p not in prim_script:
            prim_script[p] = uca.script.get(c, "Unknown")
    prims = sorted(prim_script)
    blocks = []   # (lo, hi, script) contiguous
    for p in prims:
        s = prim_script[p]
        if s in ("Common", "Inherited", "Unknown") and blocks:
            s = blocks[-1][2]
        if blocks and blocks[-1][2] == s:
            blocks[-1] = (blocks[-1][0], p, s)
        else:
            if blocks:
                blocks[-1] = (blocks[-1][0], p - 1, blocks[-1][2])
            blocks.append((p, p, s))
    if blocks:
        blocks[-1] = (blocks[-1][0], 0xFAFF, blocks[-1][2])
    blocks.append((0xFB00, 0xFFFF, "Han"))
    want = []
    for code in codes:
        name = UCA_SCRIPT_CODES.get(code)
        if name and name not in want:
            want.append(name)
        if code == "Hani" and "Han" not in want:
            want.append("Han")
    order = [b for w in want for b in blocks if b[2] == w] + [b for b in blocks if b[2] not in want]
    out = []
    nxt = first
    for lo, hi, _ in order:
        if lo != nxt:
            out.append((lo, hi, nxt))
        nxt += hi - lo + 1
    return out


def build_collation(c, uca_path, ucd_dir, cldr_common, locales):
    uca = UCA(uca_path, ucd_dir)
    if uca.version != "17.0.0":
        die("allkeys.txt is UCA %s, expected 17.0.0" % uca.version)
    z = zipfile.ZipFile(cldr_common)
    regular = [ce[0] for v in uca.single.values() for ce in v if ce and ce[0] < 0xFB00]
    last_regular = max(regular)
    sec = {}
    # Root singles: runs.
    runs = []      # (start, count, packed CE)
    multi_single = []
    colc = []

    def pack(ce):
        p, s, t, v = ce
        return p | (s << 16) | (t << 25) | (0x40000000 if v else 0)
    for cp in sorted(uca.single):
        ces = uca.single[cp]
        if len(ces) == 1:
            pk = pack(ces[0])
            if runs and runs[-1][0] + runs[-1][1] == cp and (runs[-1][2] & 0xFFFF0000) == (pk & 0xFFFF0000) \
                    and ces[0][0] != 0 and (runs[-1][2] & 0xFFFF) + runs[-1][1] == ces[0][0] and runs[-1][1] < 0xFFFF:
                runs[-1] = (runs[-1][0], runs[-1][1] + 1, runs[-1][2])
            else:
                runs.append((cp, 1, pk))
        else:
            multi_single.append((cp, len(colc), len(ces)))
            colc += [pack(x) for x in ces]
    sec["COLR"] = struct.pack("<I", len(runs)) + b"".join(struct.pack("<III", a, b, ce) for a, b, ce in runs)
    sec["COLM"] = struct.pack("<I", len(multi_single)) + b"".join(
        struct.pack("<II", cp, ix | (n << 24)) for cp, ix, n in multi_single)
    sec["COLC"] = struct.pack("<I", len(colc)) + b"".join(struct.pack("<I", x) for x in colc)
    sec["COLI"] = struct.pack("<I", len(uca.unified)) + b"".join(struct.pack("<II", a, b) for a, b in uca.unified)
    sec["COLW"] = struct.pack("<I", len(uca.implicit)) + b"".join(struct.pack("<III", a, b, w) for a, b, w in uca.implicit)

    def enc_ces(ces):
        return b"".join(struct.pack("<III", p & 0xFFFFFFFF, s & 0xFFFFFFFF, t & 0xFFFFFFFF) for p, s, t in ces)

    def key_of(name, seq):
        return name + "\x01" + "".join(chr(x) for x in seq)
    colx = {}
    starters = set()
    for seq, ces in uca.multi.items():
        colx[key_of("root", seq)] = enc_ces([uca_expand(x) for x in ces])
        starters.add(seq[0])
    # Tailorings.
    xml = {}

    def rules_of(lang, typ):
        name = "common/collation/%s.xml" % lang
        if lang not in xml:
            xml[lang] = z.read(name).decode("utf-8") if name in z.namelist() else ""
        doc = xml[lang]
        for m in re.finditer(r'<collation\s+([^>]*)>(?:\s|<!--.*?-->)*<cr><!\[CDATA\[(.*?)\]\]></cr>', doc, re.S):
            attrs = m.group(1)
            if 'type="%s"' % typ in attrs and "alt=" not in attrs:
                return m.group(2)
        return None

    def importer(t, spec):
        m = re.fullmatch(r"([a-zA-Z]+(?:-[A-Za-z]{4})?)(?:-u-co-([a-z0-9-]+))?", spec)
        if not m:
            return
        lang = "root" if m.group(1) == "und" else m.group(1)
        typ = m.group(2) or "standard"
        if typ == "phonebk":
            typ = "phonebook"
        elif typ == "trad":
            typ = "traditional"
        r = rules_of(lang, typ)
        if r:
            t.apply(r, importer)
    colt = {}
    langs = sorted({l.split("-")[0] if not l.startswith("zh") else l for l in locales} - UCA_SKIP_LOCALES)
    # Every CLDR collation language gets its settings ([alternate], [caseFirst],
    # [reorder]); the locale set's languages get their rules too.
    all_langs = sorted(n[len("common/collation/"):-4] for n in z.namelist()
                       if n.startswith("common/collation/") and n.endswith(".xml"))
    bcp = {"phonebook": "phonebk", "traditional": "trad", "standard": "standard"}
    for lang in all_langs:
        if lang == "root" or lang in UCA_SKIP_LOCALES or lang.startswith("zh"):
            continue
        full = lang in langs
        doc = rules_of(lang, "standard") is not None or True
        for typ in ("standard", "phonebook", "traditional", "eor", "search"):
            r = rules_of(lang, typ)
            if r is None:
                if typ != "standard":
                    continue
                r = ""
            if typ == "search":
                if not full:
                    continue
                # Root's search rules are not compiled; a language's search
                # collation keeps its own imports (de: phonebook).
                r = re.sub(r"\[import und-u-co-search\]", "", r)
            t = UCATailoring(uca, last_regular)
            if full:
                t.apply(r, importer)
            else:
                for tok in uca_rule_tokens(r):
                    if tok[0] == "set" and not tok[1].startswith("import"):
                        t.setting(tok[1], importer)
                if not t.settings and not t.reorder:
                    continue
            name = lang + "/" + bcp.get(typ, typ)
            st = "".join("%s=%s;" % kv for kv in sorted(t.settings.items()))
            maxlen = 1
            for seq, ces in t.map.items():
                colx[key_of(name, seq)] = enc_ces(ces)
                if len(seq) > 1:
                    starters.add(seq[0])
                maxlen = max(maxlen, len(seq))
            st += "maxlen=%d;n=%d;" % (maxlen, len(t.map))
            if t.reorder:
                st += "reorder=" + ",".join("%d:%d:%d" % x for x in uca_reorder_map(uca, t.reorder)) + ";"
            colt[name] = st
    sec["COLT"] = colt
    # Contraction / tailoring map: keys are UTF-8 (code points as chars).
    keys = sorted(colx, key=lambda k: k.encode("utf-8", "surrogatepass"))
    sec["COLX"] = enc_list([k.encode("utf-8", "surrogatepass") + b"\0" + colx[k] for k in keys])
    st = sorted(starters)
    sec["COLS"] = struct.pack("<I", len(st)) + b"".join(struct.pack("<I", x) for x in st)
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
    # T12 part 2b: collation inputs (all three, or no collation sections).
    ap.add_argument("--uca", help="Unicode 17.0.0 uca/allkeys.txt (DUCET)")
    ap.add_argument("--ucd", help="Unicode 17.0.0 ucd directory (PropList.txt, Scripts.txt)")
    ap.add_argument("--cldr-common", help="cldr-common-<v>.zip (common/collation/*.xml)")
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
    if a.cldr_common:
        _ROOT_SYMBOLS.update(root_numbering_symbols(a.cldr_common))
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
    vers = ["cldr " + c.version, "tzdata " + tzv, "zic " + zicv.split("\n")[0], "locales " + " ".join(locales)]
    if a.uca and a.ucd and a.cldr_common:   # T12 part 2b
        for k, v in build_collation(c, a.uca, a.ucd, a.cldr_common, locales).items():
            sec[k] = enc_map(v)[0] if isinstance(v, dict) else v
        vers.append("uca 17.0.0")
    sec["VERS"] = enc_list(vers)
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
