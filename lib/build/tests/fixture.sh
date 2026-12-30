#!/usr/bin/env bash
# fixture.sh <dir>: a small source tree that build.sh can build with stand-in
# tools (<dir>/bin), full of what the manifests and globs can get wrong.
# lib/build's tests run build.sh and wbuild in it and compare them. It has no
# real compiler in it, so it's fast.
set -euo pipefail
repo="$PWD"
rm -rf "$1"; mkdir -p "$1"; cd "$1"
put() { mkdir -p "$(dirname "$1")"; printf '%s\n' "${2-$1}" > "$1"; }

cp "$repo/build.sh" .
mkdir tools; cp "$repo/tools/build-key.py" tools
for f in kernel.swift Zed.swift alpha.swift alpha_two.swift heap.swift .hidden.swift \
    abi/syscalls.swift bridge.h cpu.S font.S fonts/font fonts/sub/deep fonts/sub-x fonts/.dot linker.ld \
    lib/bytes/reader.swift lib/crypto/{common,tables,sha2,chacha,drbg}.swift lib/usb/{usb_desc,usb_hid}.swift \
    lib/asm/a.swift tools/asm/driver.swift tools/asm/command.swift lib/wld/w.swift tools/wld/command.swift lib/build/b.swift lib/bytes/z.swift tools/wbuild/w.swift tools/wld/main.swift tools/wld/wld_host.h \
    lib/{codegen,nativesil,siltext,silload,sillower,silopt,silgen,swallow}/a.swift lib/swallow/shims/s.swift \
    tools/swallow/compile/main.swift tools/swallow/compile/swallow/platform.swift tools/swallow/silroute/{load,check}.swift tools/swallow/silroute/hostfiles/files.swift tools/swallow/silroute/silopt/outline.swift tools/swallow/silgen/build.sh vendor/swift-syntax/Sources/s.swift tools/swallow/silroute/silopt/a.swift lib/silopt/tests/silopt_{library,filecheck}.swift vendor/swift-compiler-sources/s.swift \
    vendor/swift-stdlib/core/s.swift vendor/swift-stdlib/core-x/s.swift vendor/swift-stdlib/core/deep/t.swift vendor/swift-stdlib/README.txt tools/swallow/silroute/main.swift tools/swallow/silcorpus/local/js.decls \
    hosttest/host.h hosttest/runtime.swift \
    user/libwiffer/{runtime,asm}.swift user/libwiffer/start.S user/libwiffer/font.S user/user.ld \
    rootfs/motd rootfs/etc/hosts rootfs/js/example lib/js/fixtures/bench/one.js limine.conf \
    tests/fixtures/fat32-lfn.sparse resources/embedded/x86_64-unknown-none-elf/libswiftUnicodeDataTables.a; do put "$f"; done
ln -s font fonts/link

# Libs whose names sort differently with a slash after them, a diamond, a lib
# without sources, and manifests with tabs, blank lines and no last newline.
for l in a a-b a_c base diamond; do put "lib/$l/$l.swift"; put "lib/$l/Upper.swift"; done
mkdir lib/empty; printf 'base' > lib/empty/DEPS
printf 'base\n\n\t a-b\n' > lib/a/DEPS
printf 'base' > lib/a-b/DEPS
printf 'a a_c empty\n' > lib/diamond/DEPS
# SRCS: globs over several levels, repeats, and files another lib lists too.
for f in vendor/x/one.swift vendor/x/b/1.swift vendor/x/b/2.swift vendor/x/b-c/1.swift vendor/x/b/.no.swift \
    vendor/x/b/deep/3.swift vendor/x/readme.txt extra.swiftpart shared/s.swift shared/u.swift; do put "$f"; done
printf 'vendor/x/*.swift\nvendor/x/*/*.swift vendor/x/*/*/?.swift\nvendor/x/b/1.swift heap.swift shared/s.swift\n' > lib/a/SRCS
printf 'vendor/x/b/[!2]*.swift vendor/[w-y]/b/[0-2].swift' > lib/base/SRCS
printf 'shared/s.swift' > lib/a_c/SRCS
printf 'shared/u.swift shared/s.swift\n' > lib/a-b/USERSRCS
printf -- '-package-name base\n-Xllvm -some-option=a,b\n' > lib/base/FLAGS
printf -- '-DLAST' > lib/a_c/FLAGS

for p in plain p p-x p_y uses-all; do put "user/$p/main.swift"; done
put "user/p/odd name.swift"; put "user/p/it's.swift"; put user/p/Big.swift; put user/p/.hidden.swift
put user/no-main/other.swift
printf 'diamond a' > user/uses-all/LIBS
printf 'a_c base a_c' > user/p_y/LIBS
printf 'shared/u.swift user/p_y/main.swift lib/base/base.swift' > user/p_y/SRCS

for f in limine-bios.sys limine-bios-cd.bin limine-uefi-cd.bin BOOTX64.EFI BOOTIA32.EFI; do put "share dir/$f"; done

mkdir bin
cat > bin/tool <<'TOOL'
#!/bin/sh
# Stands in for every tool: the output is what it was asked to do.
name=${0##*/}
case " $* " in
  *" --version "*) echo "$name stand-in 1"; exit 0 ;;
  *" -print-target-info "*)
    printf '{\n  "unversionedTriple": "x86_64-unknown-linux-gnu",\n  "runtimeResourcePath": "%s"\n}\n' "$FIXTURE/resources"
    exit 0 ;;
esac
if [ -n "${FAIL_ON:-}" ]; then
  case " $* " in *" $FAIL_ON "*) echo "$name: stand-in failure"; exit 3 ;; esac
fi
case "$name $1" in
  "llvm-nm -u") exit 0 ;;
  "llvm-nm "*) printf '0000 T kernel_main\n0001 t $s6kernel11kernelEntryyyF\n0002 T other\n0003 t x_apEnterStack_y\n'; exit 0 ;;
  "llvm-objdump "*) echo "$*" > "$FIXTURE/objdump.txt"; exit 0 ;;
  "limine "*) exit 0 ;;
esac
out=
while [ $# -gt 0 ]; do
  case "$1" in -o|-cf) out=$2; shift ;; *) args="$args $1" ;; esac
  shift
done
case "$out" in
  build/tools/*) cp "$FIXTURE/bin/tool" "$out" ;;
  ?*) echo "$name$args" > "$out" ;;
esac
TOOL
chmod +x bin/tool
for t in swallow wiffer-as wld swiftc clang ld.lld llvm-nm llvm-objdump bsdtar xorriso limine; do ln -s tool "bin/$t"; done
printf '#!/bin/sh\ncp "$FIXTURE/bin/tool" "$1"\n' > tools/wld/build-wld.sh; chmod +x tools/wld/build-wld.sh
printf '#!/bin/sh\nfor out; do :; done\ncp "$FIXTURE/bin/tool" "$out"\n' > tools/swallow/silroute/build-silroute.sh # after --silopt
# (wbuild's own commands name their output first, or alone after an option.)
cat > tools/wbuild/build-wbuild.sh <<'TOOL'
#!/bin/sh
printf '#!/bin/sh\nfor a; do case "$a" in build/*.tar|build/*.sha256) echo "wbuild $*" > "$a"; exit ;; esac; done\n' > "$1"
chmod +x "$1"
TOOL
chmod +x tools/wbuild/build-wbuild.sh
printf '#!/bin/sh\nmkdir -p build/silcorpus/Stdlib\necho decls > build/silcorpus/Stdlib/Swift.decls\n' > tools/swallow/silcorpus/stdlib.sh
printf 'plain p uses-all\np-x\n\t p_y' > tools/swallow/compile/PROGRAMS
printf 'diamond\n' > tools/swallow/compile/swallow/LIBS
printf 'tools/swallow/compile/*.swift tools/swallow/silroute/check.swift' > tools/swallow/compile/swallow/SRCS
printf '#!/bin/sh\nmkdir -p "$OUT"\ncp "$FIXTURE/bin/tool" "$OUT/swallow"\necho list > "$OUT/stdlib.list"\n' > tools/swallow/compile/build.sh
chmod +x tools/swallow/compile/build.sh tools/swallow/silroute/build-silroute.sh tools/swallow/silcorpus/stdlib.sh
