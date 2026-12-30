#!/usr/bin/env bash
# Stage-0 recipe (SELF_HOST_ROADMAP.md SH0): build the vendored SwiftSyntax +
# SwiftParser as ONE Embedded Swift module with upstream swiftc, then parse
# every Swift file in the tree (and the vendored stdlib) with it.
# `./run.sh --hosttest swallow-stage0` runs this. Slow (minutes, GBs of RAM):
# it is the same compile Swallow's own build will be.
#
# The sources are patched in place (vendor/swift-syntax/PATCHES.md): no imports of
# each other, no C. One module: class metadata is not unique across modules in
# Embedded Swift, so `as! ParsingRawSyntaxArena` traps if built as two. Extra
# compiler flags come from lib/swallow/FLAGS.
# lib/swallow is this plus the companion modules: `./run.sh --hosttest swallow`.
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT=build/stage0; rm -rf "$OUT"; mkdir -p "$OUT"
SRCS=(lib/swallow/swl_cshims.swift lib/swallow/swl_parser_limits.swift $(grep -E '/Sources/(SwiftSyntax|SwiftParser)/' lib/swallow/SRCS))

RES="$(swiftc -print-target-info | sed -n 's/.*"runtimeResourcePath": "\(.*\)".*/\1/p')"
TRIPLE="$(swiftc -print-target-info | sed -n 's/.*"unversionedTriple": "\(.*\)".*/\1/p' | head -1)"
LINK=()
case "$TRIPLE" in
  *apple*) EMB="$RES/embedded/$(echo "$TRIPLE" | sed 's/-apple-.*/-apple-macos/')" ;;
  *) EMB="$RES/embedded/$TRIPLE" LINK=(-lm) ;; # libm is a library of its own on Linux
esac

START=$(date +%s)
tools/swallow/timed.sh "$OUT/time" swiftc -enable-experimental-feature Embedded -wmo -Osize \
  -Xfrontend -disable-swift-specific-llvm-optzns \
  -module-name Stage0 $(cat lib/swallow/FLAGS) \
  -import-objc-header tools/swallow/stage0/stage0.h \
  "${SRCS[@]}" tools/swallow/stage0/main.swift \
  "$EMB/libswiftUnicodeDataTables.a" "$EMB/libswiftEmbeddedPlatformPOSIX.a" ${LINK[@]+"${LINK[@]}"} \
  -o "$OUT/stage0" 2> "$OUT/build.log" || { tail -40 "$OUT/build.log"; echo "FAIL swallow-stage0: build"; exit 1; }
echo "stage0 compile: $(( $(date +%s) - START )) s; $(grep 'maximum resident' "$OUT/time" | awk '{printf "%.1f GB", $1/1073741824}') peak RSS"

# The tree's Swift files and the vendored stdlib.
{ git ls-files '*.swift' | grep -v '^vendor/'; find vendor/swift-stdlib -name '*.swift'; } | sort -u > "$OUT/files.txt"
"$OUT/stage0" < "$OUT/files.txt"
