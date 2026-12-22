#!/usr/bin/env bash
# upstream.sh [name...]: upstream's own SIL tests (vendor/swift-tests/SILOptimizer)
# as the pinned swiftc prints them after parsing: an oracle for lib/siltext over
# far more instruction kinds than our programs use. Writes
#   build/silcorpus/Upstream/<name>.sil.zst      printed as usual
#   build/silcorpus/UpstreamLoc/<name>.sil.zst   with -sil-print-debuginfo
# Tests that swiftc can't parse without lit's setup (modules built from Inputs,
# other targets' features) are listed in build/silcorpus/upstream-failed.txt.
set -uo pipefail
cd "$(dirname "$0")/../../.."
OUT=build/silcorpus
mkdir -p "$OUT/Upstream" "$OUT/UpstreamLoc"
SDK="$(xcrun --show-sdk-path 2>/dev/null || true)"
one() {
  local f="$1" name flags form extra
  name="$(basename "$f" .sil)"
  # The test's own language features.
  flags="$(grep -m1 'RUN:.*%target-sil-opt\|RUN:.*%target-swift-frontend' "$f" |
    grep -oE -- '-enable-(experimental|upcoming)-feature +[A-Za-z]+|-enable-experimental-[a-z-]+|-parse-stdlib|-swift-version +[0-9]+' | tr '\n' ' ')"
  for form in Upstream UpstreamLoc; do
    extra=""; [[ $form == UpstreamLoc ]] && extra="-Xllvm -sil-print-debuginfo"
    # shellcheck disable=SC2086
    if swiftc -frontend -parse-sil -emit-silgen "$f" -module-name "t_${name//[^a-zA-Z0-9]/_}" ${SDK:+-sdk "$SDK"} \
         -target arm64-apple-macos15 -I vendor/swift-tests/SILOptimizer/Inputs -disable-objc-attr-requires-foundation-module \
         $flags $extra -o "$OUT/$form/$name.sil" 2>"$OUT/$form/$name.err"; then
      zstd -q -f --rm "$OUT/$form/$name.sil"; rm -f "$OUT/$form/$name.err"
    else
      echo "$name: $(grep -m1 'error:' "$OUT/$form/$name.err" | sed 's/.*error: //')"
      rm -f "$OUT/$form/$name.sil" "$OUT/$form/$name.err"; return
    fi
  done
}
export -f one; export OUT SDK
if [[ $# -gt 0 ]]; then for n in "$@"; do one "vendor/swift-tests/SILOptimizer/$n.sil"; done; exit; fi
find vendor/swift-tests/SILOptimizer -name '*.sil' | sort | xargs -P "${JOBS:-4}" -I{} bash -c 'one {}' | sort > "$OUT/upstream-failed.txt"
echo "$(ls "$OUT/Upstream" | wc -l) printed, $(wc -l < "$OUT/upstream-failed.txt") failed"
sed 's/^[^:]*: //; s/'"'[^']*'"'/X/g' "$OUT/upstream-failed.txt" | sort | uniq -c | sort -rn | head -40
