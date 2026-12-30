#!/usr/bin/env bash
# run.sh [folder for its files]: main.swift with the driver's system functions of the host, and with
# those of Wiffer in the interpreter (slwrun). Both must say the same. The interpreter has a stack of
# 1 MB somewhere else: the part about the stack runs only on the host here. `run.py`: all of it, in QEMU.
set -euo pipefail
cd "$(dirname "$0")/../../../../.."
D=${1:-build/swallow-platform} T=tools/swallow/compile/swallow
mkdir -p "$D"
# Only macOS has an SDK to name.
SDK=(); if command -v xcrun > /dev/null; then SDK=(-sdk "$(xcrun --show-sdk-path)"); fi
[[ -x "$D/slwrun" ]] || tools/swallow/silroute/run/build-run.sh "$D/slwrun"
[[ -x "$D/wld" ]] || tools/wld/build-wld.sh "$D/wld"
swiftc -O -wmo -D HOST -enable-experimental-feature Extern -import-objc-header hosttest/host.h ${SDK[@]+"${SDK[@]}"} \
  -module-name platform $T/test/main.swift tools/swallow/silroute/hostfiles/*.swift -o "$D/host"
RESOURCES="$(swiftc -print-target-info -target x86_64-unknown-none-elf | sed -n 's/.*"runtimeResourcePath": "\(.*\)".*/\1/p')"
swiftc -target x86_64-unknown-none-elf -enable-experimental-feature Embedded -enable-experimental-feature Extern -wmo -Osize \
  -Xfrontend -disable-stack-protector -Xfrontend -disable-swift-specific-llvm-optzns -module-name platform -emit-ir \
  $T/test/main.swift $T/platform.swift user/libwiffer/*.swift abi/*.swift heap.swift -o "$D/wiffer.ll"
clang -target x86_64-unknown-none-elf -O2 -ffunction-sections -fdata-sections -fPIC -Wno-override-module -c "$D/wiffer.ll" -o "$D/wiffer.o"
for f in start font; do clang -target x86_64-unknown-none-elf -c user/libwiffer/$f.S -o "$D/$f.o"; done
"$D/wld" -T user/user.ld --gc-sections -z max-page-size=0x1000 -z stack-size=0x800000 "$D/wiffer.o" "$D/start.o" "$D/font.o" \
  "$RESOURCES/embedded/x86_64-unknown-none-elf/libswiftUnicodeDataTables.a" -o "$D/wiffer"
"$D/host" lib SDK.md > "$D/all.txt" && "$D/host" lib SDK.md nostack > "$D/host.txt" || { echo "FAIL: the host's: exit $?"; exit 1; }
"$D/slwrun" --foreign "$D/wiffer" lib SDK.md nostack > "$D/wiffer.txt" || { echo "FAIL: Wiffer's: exit $?"; tail -3 "$D/wiffer.txt"; exit 1; }
cat "$D/all.txt"
# The interpreter has no sysinfo (44), and says so: hostPeakMemory is 0 there.
grep -vxF -e '[exit 0]' -e '[system call 44 is not known here]' "$D/wiffer.txt" | diff "$D/host.txt" - || { echo "FAIL: they differ"; exit 1; }
[[ "$(grep -c false "$D/all.txt")" == 1 ]] || { echo "FAIL: only one of these is false"; exit 1; } # writing
echo "OK: both say the same"
