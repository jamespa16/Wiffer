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

# T12 Intl part 2b: Unicode 17.0.0 (the version of the other generated
# tables) for the UAX #29 break properties (gen_js_segment_tables.py ->
# lib/js/jssegmenttables.swift) and the DUCET root collation, and CLDR's
# common/ tree for the collation tailorings.
UNICODE_VERSION=17.0.0
UCD="$SRC/ucd-$UNICODE_VERSION"
UCA_DIR="$SRC/uca-$UNICODE_VERSION"
mkdir -p "$UCD" "$UCA_DIR"
U="https://www.unicode.org/Public/$UNICODE_VERSION"
fetch "$U/ucd/auxiliary/GraphemeBreakProperty.txt" "$UCD/GraphemeBreakProperty.txt" d6b51d1d2ae5c33b451b7ed994b48f1f4dc62b2272a5831e7fd418514a6bae89
fetch "$U/ucd/auxiliary/WordBreakProperty.txt" "$UCD/WordBreakProperty.txt" 72274cac1e6b919507db35655c3e175aa27274668a1ece95c28d2069f2ad9852
fetch "$U/ucd/auxiliary/SentenceBreakProperty.txt" "$UCD/SentenceBreakProperty.txt" 871c0c985ad95125e25b302414065a10839d068970bceb383ecec138f22a0a18
fetch "$U/ucd/emoji/emoji-data.txt" "$UCD/emoji-data.txt" 2cb2bb9455cda83e8481541ecf5b6dfda66a3bb89efa3fa7c5297eccf607b72b
fetch "$U/ucd/DerivedCoreProperties.txt" "$UCD/DerivedCoreProperties.txt" 24c7fed1195c482faaefd5c1e7eb821c5ee1fb6de07ecdbaa64b56a99da22c08
fetch "$U/ucd/UnicodeData.txt" "$UCD/UnicodeData.txt" 2e1efc1dcb59c575eedf5ccae60f95229f706ee6d031835247d843c11d96470c
fetch "$U/ucd/PropList.txt" "$UCD/PropList.txt" 130dcddcaadaf071008bdfce1e7743e04fdfbc910886f017d9f9ac931d8c64dd
fetch "$U/ucd/Scripts.txt" "$UCD/Scripts.txt" 9f5e50d3abaee7d6ce09480f325c706f485ae3240912527e651954d2d6b035bf
fetch "$U/uca/allkeys.txt" "$UCA_DIR/allkeys.txt" 2503d09367c2639a4fb8fd55e81aaacb0d9fb4ea26600333329bd12456b99ecd
CLDR_COMMON_URL="https://www.unicode.org/Public/cldr/${CLDR_VERSION%%.*}/cldr-common-${CLDR_VERSION%%.*}.zip"
CLDR_COMMON="$SRC/cldr-common-${CLDR_VERSION%%.*}.zip"
fetch "$CLDR_COMMON_URL" "$CLDR_COMMON" 78403d8d6fb1fed6e208bf9001bf5be00bb5abfd9f8110dae062bf49309d6a89

python3 -I lib/js/tools/gen_js_segment_tables.py "$UCD"
python3 -I lib/js/tools/gen_js_intl_data.py --cldr "$CLDR_ZIP" --cldr-version "$CLDR_VERSION" \
  --tzdata "$TZ_TGZ" --tzdata-version "$TZDATA_VERSION" --out rootfs/share/intl.dat \
  --uca "$UCA_DIR/allkeys.txt" --ucd "$UCD" --cldr-common "$CLDR_COMMON" "$@"
