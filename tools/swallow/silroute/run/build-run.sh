#!/usr/bin/env bash
# Builds the host tool `slwrun` (main.swift): a /bin program in an interpreter.
# Usage: build-run.sh [-Onone|-O] [out]
set -euo pipefail
cd "$(dirname "$0")/../../../.."
OPT=-O
if [[ "${1:-}" == -O* ]]; then OPT="$1"; shift; fi
OUT="${1:-build/tools/slwrun}"
mkdir -p "$(dirname "$OUT")"
RES="$(swiftc -print-target-info | sed -n 's/.*"runtimeResourcePath": "\(.*\)".*/\1/p')"
TRIPLE="$(swiftc -print-target-info | sed -n 's/.*"unversionedTriple": "\(.*\)".*/\1/p' | head -1)"
LINK=()
case "$TRIPLE" in
  *apple*) EMB="$RES/embedded/$(echo "$TRIPLE" | sed 's/-apple-.*/-apple-macos/')" ;;
  *) EMB="$RES/embedded/$TRIPLE" LINK=(-lm) ;; # libm is a library of its own on Linux
esac
swiftc -enable-experimental-feature Embedded -wmo -parse-as-library "$OPT" \
  -Xfrontend -disable-swift-specific-llvm-optzns \
  -module-name slwrun -import-objc-header tools/swallow/silroute/run/run.h \
  tools/swallow/silroute/run/main.swift tools/swallow/silroute/hostfiles/files.swift \
  lib/codegen/tests/x86_interp.swift hosttest/runtime.swift \
  "$EMB/libswiftUnicodeDataTables.a" "$EMB/libswiftEmbeddedPlatformPOSIX.a" ${LINK[@]+"${LINK[@]}"} -o "$OUT"
