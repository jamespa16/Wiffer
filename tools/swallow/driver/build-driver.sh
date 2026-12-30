#!/usr/bin/env bash
# Build the host `swallow` (lib/swallow + tools/swallow/driver/main.swift) as an
# Embedded Swift host binary, like the --hosttest runners. Slow (minutes, GBs of
# RAM): it compiles all of swift-syntax. Usage: build-driver.sh [out]
set -euo pipefail
cd "$(dirname "$0")/../../.."
OUT="${1:-build/tools/swallow}"
mkdir -p "$(dirname "$OUT")"
RES="$(swiftc -print-target-info | sed -n 's/.*"runtimeResourcePath": "\(.*\)".*/\1/p')"
TRIPLE="$(swiftc -print-target-info | sed -n 's/.*"unversionedTriple": "\(.*\)".*/\1/p' | head -1)"
LINK=()
case "$TRIPLE" in
  *apple*) EMB="$RES/embedded/$(echo "$TRIPLE" | sed 's/-apple-.*/-apple-macos/')" ;;
  *) EMB="$RES/embedded/$TRIPLE" LINK=(-lm) ;; # libm is a library of its own on Linux
esac
swiftc -enable-experimental-feature Embedded -wmo -parse-as-library -Osize \
  -Xfrontend -disable-swift-specific-llvm-optzns $(cat lib/swallow/FLAGS) \
  -module-name swallow -import-objc-header hosttest/host.h \
  lib/swallow/*.swift $(cat lib/swallow/SRCS) tools/swallow/driver/main.swift hosttest/runtime.swift \
  "$EMB/libswiftUnicodeDataTables.a" "$EMB/libswiftEmbeddedPlatformPOSIX.a" ${LINK[@]+"${LINK[@]}"} -o "$OUT"
