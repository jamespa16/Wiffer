#!/usr/bin/env bash
# Build the host wld driver (lib/wld + tools/wld/main.swift) as an Embedded
# Swift host binary, like the --hosttest runners. Usage: build-wld.sh <out>
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT="${1:-build/tools/wld}"
mkdir -p "$(dirname "$OUT")"
RES="$(swiftc -print-target-info | sed -n 's/.*"runtimeResourcePath": "\(.*\)".*/\1/p')"
TRIPLE="$(swiftc -print-target-info | sed -n 's/.*"unversionedTriple": "\(.*\)".*/\1/p' | head -1)"
case "$TRIPLE" in
  *apple*) EMB="$RES/embedded/$(echo "$TRIPLE" | sed 's/-apple-.*/-apple-macos/')" ;;
  *) EMB="$RES/embedded/$TRIPLE" ;;
esac
swiftc -enable-experimental-feature Embedded -wmo -parse-as-library -O \
  -Xfrontend -disable-swift-specific-llvm-optzns -import-objc-header tools/wld/wld_host.h \
  lib/wld/*.swift tools/wld/main.swift hosttest/runtime.swift \
  "$EMB/libswiftUnicodeDataTables.a" "$EMB/libswiftEmbeddedPlatformPOSIX.a" -o "$OUT"
