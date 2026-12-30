#!/usr/bin/env bash
# Embedded Swift can't cast arrays ([(A, B)] to [(x: A, y: B)] is one, too), and swiftc says so
# only at the end of the Embedded build, without a place. This finds them within a minute in
# the unoptimised SIL of lib/silgen and its test. After build.sh. Exit 1: there are some.
set -euo pipefail
cd "$(dirname "$0")/../../.."
# Only macOS has an SDK to name.
SDK=(); if command -v xcrun > /dev/null; then SDK=(-sdk "$(xcrun --show-sdk-path)"); fi
O=${OUT:-build/silgen}; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
for f in lib/silgen/*.swift lib/silgen/tests/*.swift hosttest/harness.swift; do
  { printf '%s' "@_spi(RawSyntax) @_spi(ExperimentalLanguageFeatures) @_spi(Compiler) @testable import SwlFront; @testable import SwlMiddle; "
    sed 's/#if !hasFeature(Embedded)/#if false/; s/#if hasFeature(Embedded)/#if true/' "$f"; } > "$T/$(basename "$f")"
done
swiftc -wmo -parse-as-library -package-name swallow -swift-version 5 ${SDK[@]+"${SDK[@]}"} -I "$O" -import-objc-header hosttest/host.h \
  -emit-silgen -module-name silgentest "$T"/*.swift -o "$T/sil" 2> "$T/log" || { grep error: "$T/log"; exit 2; }
awk '/^sil / { f = $0 } /function_ref .*(_arrayForceCast|_arrayConditionalCast|_dictionaryUpCast|_setUpCast)/ { print f; n++ }
  END { print n + 0 " casts of collections"; exit n > 0 }' "$T/sil" | grep -o '@\$[^ ]*\|^[0-9].*' | swift demangle
[[ ${PIPESTATUS[0]} == 0 ]]
