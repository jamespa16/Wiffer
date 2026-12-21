#!/usr/bin/env bash
# Stage-0 recipe (SELF_HOST_ROADMAP.md SH0): build the vendored SwiftSyntax +
# SwiftParser as ONE Embedded Swift module with upstream swiftc, then parse
# every Swift file in the tree (and the vendored stdlib) with it.
# `./run.sh --hosttest swallow-stage0` runs this. Slow (minutes, GBs of RAM):
# it is the same compile Swallow's own build will be.
#
# Flags and patches (see vendor/swift-syntax/PATCHES.md):
#   -Xfrontend -sil-verify-none             snapshot SIL verifier rejects the
#                                           serialized key-path accessors
#   -Xllvm -sil-disable-pass=copy-propagation   ownership error in parser fns
#   one module: class metadata is not unique across modules in Embedded
#   Swift, so `as! ParsingRawSyntaxArena` traps if built as two modules.
#   Cross-module imports of SwiftSyntax/SwiftParser are stripped by sed.
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT=build/stage0; rm -rf "$OUT"; mkdir -p "$OUT/src"
V=vendor/swift-syntax/Sources

for m in SwiftSyntax SwiftParser; do
  while IFS= read -r f; do
    d="$OUT/src/$(echo "$f" | sed "s|^$V/||; s|/|__|g")"
    sed -E '/^[[:space:]]*(@[A-Za-z_]+(\([A-Za-z_, ]*\))?[[:space:]]+)*((private|public|internal|package)[[:space:]]+)?import (SwiftSyntax|SwiftParser)[[:space:]]*$/d' "$f" > "$d"
  done < <(find "$V/$m" -name '*.swift' | sort)
done

# The C shims (atomics, mutex) are plain host C for stage 0; in Swallow they
# become Swift (single-threaded: plain stores).
clang -O1 -c "$V/_SwiftSyntaxCShims/PlatformMutex.c" \
  -I "$V/_SwiftSyntaxCShims/include" -o "$OUT/mutex.o"

RES="$(swiftc -print-target-info | sed -n 's/.*"runtimeResourcePath": "\(.*\)".*/\1/p')"
TRIPLE="$(swiftc -print-target-info | sed -n 's/.*"unversionedTriple": "\(.*\)".*/\1/p' | head -1)"
case "$TRIPLE" in
  *apple*) EMB="$RES/embedded/$(echo "$TRIPLE" | sed 's/-apple-.*/-apple-macos/')" ;;
  *) EMB="$RES/embedded/$TRIPLE" ;;
esac

START=$(date +%s)
/usr/bin/time -l swiftc -enable-experimental-feature Embedded -wmo -Osize \
  -Xfrontend -disable-swift-specific-llvm-optzns \
  -Xfrontend -sil-verify-none -Xllvm -sil-disable-pass=copy-propagation \
  -module-name Stage0 -package-name swallow -I "$V/_SwiftSyntaxCShims/include" \
  -import-objc-header tools/swallow/stage0/stage0.h \
  "$OUT"/src/*.swift tools/swallow/stage0/main.swift \
  "$OUT/mutex.o" "$EMB/libswiftUnicodeDataTables.a" "$EMB/libswiftEmbeddedPlatformPOSIX.a" \
  -o "$OUT/stage0" 2> "$OUT/build.log" || { tail -40 "$OUT/build.log"; echo "FAIL swallow-stage0: build"; exit 1; }
echo "stage0 compile: $(( $(date +%s) - START )) s; $(grep 'maximum resident' "$OUT/build.log" | awk '{printf "%.1f GB", $1/1073741824}') peak RSS"

# The tree's Swift files and the vendored stdlib.
{ git ls-files '*.swift' | grep -v '^vendor/'; find vendor/swift-stdlib -name '*.swift'; } | sort -u > "$OUT/files.txt"
"$OUT/stage0" < "$OUT/files.txt"
