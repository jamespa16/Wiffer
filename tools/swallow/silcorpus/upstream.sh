#!/usr/bin/env bash
# upstream.sh [-d DIR -n NAME]: upstream's own SIL tests (vendor/swift-tests/SILOptimizer)
# as the pinned swiftc prints them after parsing: an oracle for lib/siltext over
# far more instruction kinds than our programs use. Writes
#   build/silcorpus/Upstream/<name>.sil.zst      printed as usual
#   build/silcorpus/UpstreamLoc/<name>.sil.zst   with -sil-print-debuginfo
# With -d and -n, the .sil files under DIR (e.g. a checkout of upstream's
# test/SIL, which isn't vendored) go to NAME and NAMELoc instead.
# Tests that swiftc can't parse without lit's setup (modules built from Inputs,
# other targets' features) are listed in build/silcorpus/<NAME>-failed.txt.
set -uo pipefail
cd "$(dirname "$0")/../../.."
OUT=build/silcorpus; DIR=vendor/swift-tests/SILOptimizer; NAME=Upstream
while getopts d:n: o; do case $o in d) DIR="$OPTARG" ;; n) NAME="$OPTARG" ;; *) exit 2 ;; esac; done
mkdir -p "$OUT/$NAME" "$OUT/${NAME}Loc"
SDK="$(xcrun --show-sdk-path 2>/dev/null || true)"
# Only macOS's toolchain has the standard library for macOS; elsewhere it is the host's.
TARGET=""; [[ "$(uname -s)" != Darwin ]] || TARGET=arm64-apple-macos15
one() {
  local f="$1" name flags form extra why
  name="$(basename "$f" .sil)"
  # The test's own language features.
  flags="$(grep -m1 'RUN:.*%target-sil-opt\|RUN:.*%target-swift-frontend' "$f" |
    grep -oE -- '-enable-(experimental|upcoming)-feature +[A-Za-z]+|-enable-experimental-[a-z-]+|-enable-sil-opaque-values|-parse-stdlib|-swift-version +[0-9]+' | tr '\n' ' ')"
  for form in "$NAME" "${NAME}Loc"; do
    extra=""; [[ $form == *Loc ]] && extra="-Xllvm -sil-print-debuginfo"
    # shellcheck disable=SC2086
    if swiftc -frontend -parse-sil -emit-silgen "$f" -module-name "t_${name//[^a-zA-Z0-9]/_}" ${SDK:+-sdk "$SDK"} \
         ${TARGET:+-target "$TARGET"} -I "$DIR/Inputs" -disable-objc-attr-requires-foundation-module \
         $flags $extra -o "$OUT/$form/$name.sil" 2>"$OUT/$form/$name.err"; then
      zstd -q -f --rm "$OUT/$form/$name.sil"; rm -f "$OUT/$form/$name.err"
    else
      why="$(grep -m1 "error:" "$OUT/$form/$name.err" | sed "s/.*error: //")"
      echo "$name: ${why:-swiftc crashed: $(grep -m1 "Assertion failed" "$OUT/$form/$name.err" | cut -c1-120)}"
      rm -f "$OUT/$form/$name.sil" "$OUT/$form/$name.err"; return
    fi
  done
}
export -f one; export OUT SDK TARGET DIR NAME
find "$DIR" -name '*.sil' | sort | xargs -P "${JOBS:-4}" -I{} bash -c 'one {}' | sort > "$OUT/$NAME-failed.txt"
echo "$(ls "$OUT/$NAME" | wc -l) printed, $(wc -l < "$OUT/$NAME-failed.txt") failed"
sed 's/^[^:]*: //; s/'"'[^']*'"'/X/g' "$OUT/$NAME-failed.txt" | sort | uniq -c | sort -rn | head -40
