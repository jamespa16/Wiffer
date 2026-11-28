#!/usr/bin/env bash
# Boot the kernel ISO in QEMU. Serial output (COM1) goes to this terminal.
#   ./run.sh          BIOS boot into the desktop, with a display window
#   ./run.sh --uefi   UEFI boot (OVMF: Homebrew qemu's edk2, or Linux's ovmf)
#   ./run.sh --nographic   no window; serial only (Ctrl-A X to quit)
#   ./run.sh --nodesktop   the Part 2 full-screen shell (`nodesktop` cmdline)
#   ./run.sh --test   headless: scripted shell checks + in-kernel selftest
#   ./run.sh --test --uefi   the same, booted through OVMF
#   ./run.sh --smp N   N virtual CPUs (default 4, or env WIFFER_SMP); works with --test
#   ./run.sh --nonet   no virtio-net NIC (default: SLIRP user networking: guest
#                      10.0.2.15, gateway/host 10.0.2.2, DNS 10.0.2.3)
#   ./run.sh --kvm     hardware acceleration (Linux /dev/kvm; env WIFFER_KVM=1);
#                      works with --test and --test262-qemu. TCG stays the
#                      default so recorded timings remain comparable
#   ./run.sh --pcap    also dump the NIC's traffic to build/net.pcap
#   ./run.sh --nodisk  no virtio disk (default: build/disk.img, 64 MiB FAT32,
#                      mounted at /disk; made by tests/fat32.py if missing,
#                      never touched if present); with --test the harness's
#                      main session boots without its scratch disk too
#   ./run.sh --hosttest [lib...]   build and run the lib/ host tests (no QEMU;
#                      see hosttest/hosttest.sh); must be the first option
#   ./run.sh --test262   the full test262 execution run for lib/js (fetches the
#                      pinned test262 if needed; ~1 min; writes
#                      build/hosttest/test262-results.txt and -failures.txt;
#                      floors in lib/js/tests/test262-floor.txt); first option
#   ./run.sh --test262-staging   test/staging, report only (T13; never fails on
#                      results; build/hosttest/test262-staging-*.txt); first option
#   ./run.sh --test262-qemu [--stride N] [--uefi] [--smp N]   the gated test262
#                      sample (every Nth test per directory, default 16) run by
#                      `/bin/js test262` inside QEMU from a tarball on /disk
#                      (T13; transcript in build/test262-qemu.txt); first option
# Options may be given in any order.
set -euo pipefail
cd "$(dirname "$0")"

if [[ "${1:-}" == "--hosttest" ]]; then shift; exec hosttest/hosttest.sh "$@"; fi
if [[ "${1:-}" == "--test262" ]]; then
  shift
  lib/js/tools/fetch_test262.sh
  WIFFER_TEST262=full WIFFER_HOSTTEST_MAX_SECS="${WIFFER_HOSTTEST_MAX_SECS:-1800}" exec hosttest/hosttest.sh js "$@"
fi
if [[ "${1:-}" == "--test262-staging" ]]; then
  shift
  lib/js/tools/fetch_test262.sh
  WIFFER_TEST262=full WIFFER_TEST262_STAGING=only WIFFER_HOSTTEST_MAX_SECS="${WIFFER_HOSTTEST_MAX_SECS:-1800}" exec hosttest/hosttest.sh js "$@"
fi
TEST262_QEMU=0
if [[ "${1:-}" == "--test262-qemu" ]]; then
  shift
  TEST262_QEMU=1
  lib/js/tools/fetch_test262.sh
fi

KVM="${WIFFER_KVM:-0}"
TEST=0 UEFI=0 NODESKTOP=0 NOGRAPHIC=0 NODISK=0 NONET=0 PCAP=0
SMP="${WIFFER_SMP:-4}"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --test) TEST=1 ;;
    --uefi) UEFI=1 ;;
    --nographic) NOGRAPHIC=1 ;;
    --nodesktop) NODESKTOP=1 ;;
    --nodisk) NODISK=1 ;;
    --nonet) NONET=1 ;;
    --pcap) PCAP=1 ;;
    --kvm) KVM=1 ;;
    --stride)
      (( TEST262_QEMU )) || { echo "--stride is a --test262-qemu option" >&2; exit 1; }
      [[ $# -ge 2 && "$2" =~ ^[1-9][0-9]*$ ]] || { echo "--stride needs a count" >&2; exit 1; }
      export WIFFER_TEST262_QEMU_STRIDE="$2"; shift ;;
    --smp)
      [[ $# -ge 2 ]] || { echo "--smp needs a count" >&2; exit 1; }
      SMP="$2"; shift ;;
    --smp=*) SMP="${1#--smp=}" ;;
    *) echo "unknown option: $1" >&2; exit 1 ;;
  esac
  shift
done
[[ "$SMP" =~ ^[1-9][0-9]*$ ]] || { echo "invalid --smp count: $SMP" >&2; exit 1; }

./build.sh

# UEFI firmware: Homebrew qemu's edk2 on macOS, the ovmf package on Linux
# (or set WIFFER_OVMF).
if [[ -z "${WIFFER_OVMF:-}" ]]; then
  if command -v brew >/dev/null; then
    WIFFER_OVMF="$(brew --prefix qemu)/share/qemu/edk2-x86_64-code.fd"
  else
    for f in /usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/OVMF/OVMF_CODE.fd /usr/share/ovmf/OVMF.fd; do
      [[ -f "$f" ]] && { WIFFER_OVMF="$f"; break; }
    done
  fi
fi
export WIFFER_OVMF
if [[ "$KVM" == 1 ]]; then
  [[ -r /dev/kvm && -w /dev/kvm ]] || { echo "--kvm: /dev/kvm is not accessible" >&2; exit 1; }
  export WIFFER_KVM=1
else
  unset WIFFER_KVM
fi

if (( TEST262_QEMU )); then
  export WIFFER_SMP="$SMP"
  (( UEFI )) && export WIFFER_UEFI=1
  exec python3 tests/serial_session.py --test262
fi
if (( TEST )); then
  export WIFFER_SMP="$SMP"
  (( UEFI )) && export WIFFER_UEFI=1
  (( NODISK )) && export WIFFER_NODISK=1
  (( NONET )) && export WIFFER_NONET=1
  exec python3 tests/serial_session.py
fi

ISO=build/wiffer.iso
(( NODESKTOP )) && ISO=build/wiffer-nodesktop.iso
EXTRA=()
DISPLAY_ARGS=(-serial stdio)
[[ "$KVM" == 1 ]] && EXTRA+=(-accel kvm)
(( UEFI )) && EXTRA+=(-drive "if=pflash,format=raw,readonly=on,file=$WIFFER_OVMF")
(( NOGRAPHIC )) && DISPLAY_ARGS=(-nographic)
# Phase V: the virtio disk (legacy virtio-blk: see ROADMAP Part 5).
DISK=build/disk.img
if (( ! NODISK )); then
  # Phase Y: a new image is formatted FAT32 (by the host tool) with a README.
  if [[ ! -f "$DISK" ]]; then
    echo "creating $DISK (64 MiB FAT32, label WIFFER)"
    python3 tests/fat32.py mkfs "$DISK" --size 64M --label WIFFER
    printf 'Wiffer disk\n\nThis FAT32 volume is mounted at /disk. Files written there survive a reboot.\n' |
      python3 tests/fat32.py put "$DISK" - /README.TXT
  fi
  EXTRA+=(-drive "file=$DISK,if=none,id=vd0,format=raw" -device virtio-blk-pci,drive=vd0,disable-legacy=off,disable-modern=on)
fi
# Part 7 (Phase 7A): legacy virtio-net on QEMU's user-mode network (SLIRP).
if (( ! NONET )); then
  EXTRA+=(-netdev user,id=n0 -device virtio-net-pci,netdev=n0,disable-legacy=off,disable-modern=on)
  (( PCAP )) && EXTRA+=(-object filter-dump,id=f0,netdev=n0,file=build/net.pcap)
fi
exec qemu-system-x86_64 -M q35 -m 1G -cpu max -smp "$SMP" -cdrom "$ISO" -boot d -no-reboot -no-shutdown \
  ${EXTRA[@]+"${EXTRA[@]}"} "${DISPLAY_ARGS[@]}"
