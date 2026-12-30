#!/bin/sh
# Rebuilds the checked-in clang objects and answers in lib/codegen/fixtures.
# Needs clang (x86_64 target) and a host that can run its own programs.
set -e
cd "$(dirname "$0")"
F="-target x86_64-unknown-none-elf -ffreestanding -fno-pic -mno-red-zone -fno-stack-protector -fno-asynchronous-unwind-tables -mcmodel=small -fno-math-errno"
for o in 0 1 2 s; do clang $F -O$o -fno-vectorize -fno-slp-vectorize -c xcheck.c -o ../xcheck-O$o.o; done
T=$(mktemp -d)
clang -O1 -ffp-contract=off -DHOST xcheck.c -o "$T/xcheck"
"$T/xcheck" > ../xcheck.txt
rm -r "$T"
[ -f cabi.c ] && for o in 0 2; do clang $F -O$o -fno-vectorize -fno-slp-vectorize -c cabi.c -o ../cabi-O$o.o; done
[ -f boot.S ] && clang $F -c boot.S -o ../boot.o && clang $F -O1 -mno-sse -c driver.c -o ../driver.o
ls -l ..
