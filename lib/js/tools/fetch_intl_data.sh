#!/usr/bin/env bash
# Fetch the pinned CLDR JSON and IANA tzdata releases (JS_ROADMAP T12, Intl)
# into a cache outside the repository, check them, and regenerate the Intl
# data file rootfs/share/intl.dat with gen_js_intl_data.py.
#
#     lib/js/tools/fetch_intl_data.sh            fetch (if needed) + generate
#     lib/js/tools/fetch_intl_data.sh --sizes    also print per-section sizes
#
# The cache is $WIFFER_INTL_SRC, default ~/.cache/wiffer/intl (the archives
# are large and never committed; the generated file is). Generation needs
# python3, awk and zic (tzcode's zone compiler; glibc ships one).
#
# Pins: bump them by hand, together with the SHA-256 sums, then rerun this
# script, ./run.sh --test262 and the hosttests, and record the new versions
# next to the test262 pin in JS_ROADMAP.md (T12) and fetch_test262.sh.
set -euo pipefail
cd "$(dirname "$0")/../../.."
CLDR_VERSION=49.0.0
CLDR_URL="https://github.com/unicode-org/cldr-json/releases/download/$CLDR_VERSION/cldr-$CLDR_VERSION-json-full.zip"
CLDR_SHA256=3b1f5d684d29c541d3acf91fe834b3fe36ae0f34775e3ee50e93558bf14ca174
TZDATA_VERSION=2026f
TZDATA_URL="https://data.iana.org/time-zones/releases/tzdata$TZDATA_VERSION.tar.gz"
TZDATA_SHA256=01b4a91cec5167ed48c11e8ab78f2048cead78ce94b0cafcad0ae8c5a3044d3d

SRC="${WIFFER_INTL_SRC:-${XDG_CACHE_HOME:-$HOME/.cache}/wiffer/intl}"
mkdir -p "$SRC"
CLDR_ZIP="$SRC/cldr-$CLDR_VERSION-json-full.zip"
TZ_TGZ="$SRC/tzdata$TZDATA_VERSION.tar.gz"

sha() { if command -v sha256sum >/dev/null; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }
fetch() {  # url file sha
  if [[ -f "$2" && "$(sha "$2")" == "$3" ]]; then return 0; fi
  echo "fetching $1"
  curl -fsSL -o "$2.part" "$1"
  [[ "$(sha "$2.part")" == "$3" ]] || { echo "error: $2: SHA-256 mismatch" >&2; rm -f "$2.part"; exit 1; }
  mv "$2.part" "$2"
}
fetch "$CLDR_URL" "$CLDR_ZIP" "$CLDR_SHA256"
fetch "$TZDATA_URL" "$TZ_TGZ" "$TZDATA_SHA256"

python3 -I lib/js/tools/gen_js_intl_data.py --cldr "$CLDR_ZIP" --cldr-version "$CLDR_VERSION" \
  --tzdata "$TZ_TGZ" --tzdata-version "$TZDATA_VERSION" --out rootfs/share/intl.dat "$@"
