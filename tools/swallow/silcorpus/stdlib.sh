#!/usr/bin/env bash
# stdlib.sh: the vendored embedded standard library (vendor/swift-stdlib/core) as
# module Swift, compiled by the pinned swiftc to raw SIL. Its header declares
# every type of the library with stored properties and cases, which the SIL of a
# program never does: lib/siltext's StxTypeTable reads both. Writes
#   build/silcorpus/Stdlib/Swift.sil.zst       everything
#   build/silcorpus/Stdlib/Swift.decls         the header alone
# About 10 s and 600 MB of memory.
set -euo pipefail
cd "$(dirname "$0")/../../.."
D=build/silcorpus/Stdlib; mkdir -p "$D"
FILES=(); while IFS= read -r f; do FILES+=("$f"); done < <(find vendor/swift-stdlib/core -name '*.swift' | sort)
# Upstream's build defines the availability macros (utils/availability-macros.def,
# not vendored). Bare metal has no availability, so any definition does: one for
# each that the sources use.
AV=(); while IFS= read -r m; do AV+=(-Xfrontend -define-availability -Xfrontend "$m:macOS 10.9"); done < <(
  grep -hoE '\b(SwiftStdlib|StdlibDeploymentTarget|SwiftCompatibilitySpan) [0-9]+(\.[0-9]+)?' "${FILES[@]}" | sort -u)
# The conditions that the toolchain's own x86_64-unknown-none-elf module was built with: it
# has _swift_typedAllocate, _swift_writeToStandardOutput and readLine, and no putchar.
CONDITIONS=(-D SWIFT_USE_EMBEDDED_SWIFT_PLATFORM -D SWIFT_STDLIB_HAS_STDIN)
F=(); for f in Macros FreestandingMacros Extern BitwiseCopyable ValueGenerics AddressableParameters AddressableTypes \
    AllowUnsafeAttribute SuppressedAssociatedTypesWithDefaults Reparenting Lifetimes BorrowAndMutateAccessors BorrowInout RawLayout; do
  F+=(-enable-experimental-feature $f); done
tools/swallow/timed.sh "$D/time" swiftc -target x86_64-unknown-none-elf -enable-experimental-feature Embedded -wmo -parse-stdlib \
  -module-name Swift -nostdimport -parse-as-library -enforce-exclusivity=unchecked "${CONDITIONS[@]}" "${F[@]}" "${AV[@]}" -Xcc -ffreestanding \
  -suppress-warnings -emit-silgen -o "$D/Swift.sil" "${FILES[@]}"
# The declarations end where the first SIL item (or its comment) begins.
awk '/^(\/\/ |sil |sil_[a-rt-z])/{exit} {print}' "$D/Swift.sil" > "$D/Swift.decls"
printf 'Stdlib: %s bytes, header %s lines, %s\n' "$(wc -c < "$D/Swift.sil" | tr -d ' ')" "$(wc -l < "$D/Swift.decls" | tr -d ' ')" \
  "$(awk '/ real/{t=$1} /maximum resident/{r=$1/1048576} END{printf "%.1f s, %d MB", t, r}' "$D/time")"
zstd -q -f --rm "$D/Swift.sil"; rm -f "$D/time"
