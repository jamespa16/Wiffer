#!/usr/bin/env bash
# Build the host wbuild (lib/build + tools/wbuild) as an Embedded Swift host
# binary, like tools/wld/build-wld.sh. Usage: build-wbuild.sh [out]
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT="${1:-build/tools/wbuild}"
mkdir -p "$(dirname "$OUT")"
RES="$(swiftc -print-target-info | sed -n 's/.*"runtimeResourcePath": "\(.*\)".*/\1/p')"
TRIPLE="$(swiftc -print-target-info | sed -n 's/.*"unversionedTriple": "\(.*\)".*/\1/p' | head -1)"
LINK=()
case "$TRIPLE" in
  *apple*) EMB="$RES/embedded/$(echo "$TRIPLE" | sed 's/-apple-.*/-apple-macos/')" ;;
  *) EMB="$RES/embedded/$TRIPLE" LINK=(-lm) ;; # libm is a library of its own on Linux
esac
swiftc -enable-experimental-feature Embedded -wmo -parse-as-library -O \
  -Xfrontend -disable-swift-specific-llvm-optzns -import-objc-header tools/wbuild/wbuild_host.h \
  lib/build/*.swift lib/crypto/*.swift lib/bytes/*.swift tools/wbuild/*.swift hosttest/runtime.swift \
  "$EMB/libswiftUnicodeDataTables.a" "$EMB/libswiftEmbeddedPlatformPOSIX.a" ${LINK[@]+"${LINK[@]}"} -o "$OUT.new"
# It may be this very program that runs us.
mv "$OUT.new" "$OUT"
