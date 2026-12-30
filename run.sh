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
#   ./run.sh --gpu     a virtio-gpu (2D) in place of the default VGA:
#                      -vga none -device virtio-vga (VGA-compatible, so Limine
#                      still gets a boot framebuffer; the kernel then moves
#                      the screen to the virtio-gpu scanout, VK2); works with
#                      --test (env WIFFER_GPU=1: adds the harness's `gpu` and
#                      `gpu-desktop` sections)
#   ./run.sh --venus   a virtio-gpu with 3D and Venus (Vulkan): -vga none
#                      -device virtio-vga-gl,hostmem=1G,blob=true,venus=true on a
#                      memfd-backed (shareable) guest RAM, with a GL display
#                      (sdl,gl=on: QEMU's gtk,gl=on window gets no mouse
#                      motion on a Wayland host; WIFFER_GL_DISPLAY=gtk picks it
#                      anyway; egl-headless,gl=on with --nographic/--test).
#                      Needs QEMU with virglrenderer (Linux host recipe, or
#                      tools/build-qemu-venus-mac.sh on macOS:
#                      VENUS_ROADMAP.md VK0); works with --test (env
#                      WIFFER_VENUS=1: the `venus` section, SKIP without host
#                      support). Host Vulkan driver: VK_DRIVER_FILES=... (e.g.
#                      /usr/share/vulkan/icd.d/lvp_icd.json for lavapipe)
#   ./run.sh --nousb   no USB. By default (USB7) every run has a USB 3 (xHCI)
#                      controller with a tablet and keyboard: -device
#                      qemu-xhci,id=xhci -device usb-tablet,bus=xhci.0
#                      -device usb-kbd,bus=xhci.0 (USB_ROADMAP.md), on any
#                      display and with --gpu / --venus / --uefi. The tablet
#                      gives the pointer absolute positions (no click-to-grab);
#                      the usb-kbd takes the window's keys; the PS/2 mouse and
#                      keyboard stay too. With --test (env WIFFER_USB=1,
#                      =0 with --nousb) every harness machine gets the
#                      devices, bound to its display, plus the `usb` section.
#                      --usb is accepted and does nothing (the old opt-in)
#   ./run.sh --usbdisk IMG   also a USB disk: the raw image IMG as a
#                      usb-storage device on the xHCI (USB8); the kernel
#                      names it sda (sdb, ... for more --usbdisk) and
#                      `mkdir /usb; mount sda /usb` mounts its FAT32. A
#                      missing IMG is made: 64 MiB FAT32, label USBDISK.
#                      Repeatable; not with --nousb or --test (the harness
#                      makes its own)
#   ./run.sh --nodisk  no virtio disk (default: build/disk.img, 64 MiB FAT32,
#                      mounted at /disk; made by tests/fat32.py if missing,
#                      never touched if present); with --test the harness's
#                      main session boots without its scratch disk too
#   ./run.sh --selfhost   boot the self-host machine (SH11): from its own GPT
#                      disk, build/selfhost.img (8 GiB, sparse), not the ISO,
#                      with 8 GiB of RAM, and KVM where /dev/kvm is usable.
#                      tools/selfhost/mkimage.py makes the image and brings it
#                      up to date on every start: Limine, kernel and rootfs at
#                      /boot, the checkout's tracked files in
#                      /disk/src/wiffer. What `wbuild install` put into /boot
#                      stays until the host builds another kernel. Boots with
#                      UEFI if OVMF is found, else BIOS; --bios or --uefi
#                      decides. `reboot` works, and Limine's menu (3 s) has
#                      `wiffer-previous`. Works with --nographic, --nodesktop,
#                      --smp...; with --test (BIOS unless --uefi, as always) it
#                      adds the harness's `selfhost` sections, on images of
#                      their own; after WIFFER_STAGE1=1 ./build.sh, or with it
#                      set, Wiffer builds /bin/hello there, too
#   ./run.sh --bios    BIOS boot (SeaBIOS): the default except for --selfhost
#   ./run.sh --mem SIZE   guest RAM, QEMU's syntax (default 1G; 8G with
#                      --selfhost, or env WIFFER_MEM). Not for --test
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
TEST=0 UEFI=0 BIOS=0 NODESKTOP=0 NOGRAPHIC=0 NODISK=0 NONET=0 PCAP=0 GPU=0 VENUS=0 SELFHOST=0 USB=1
USBDISKS=()
MEM=""
SMP="${WIFFER_SMP:-4}"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --test) TEST=1 ;;
    --uefi) UEFI=1 ;;
    --bios) BIOS=1 ;;
    --nographic) NOGRAPHIC=1 ;;
    --nodesktop) NODESKTOP=1 ;;
    --nodisk) NODISK=1 ;;
    --nonet) NONET=1 ;;
    --pcap) PCAP=1 ;;
    --gpu) GPU=1 ;;
    --venus) VENUS=1 ;;
    --usb) USB=1 ;; # the default since USB7
    --nousb) USB=0 ;;
    --usbdisk)
      [[ $# -ge 2 ]] || { echo "--usbdisk needs an image path" >&2; exit 1; }
      USBDISKS+=("$2"); shift ;;
    --usbdisk=*) USBDISKS+=("${1#--usbdisk=}") ;;
    --kvm) KVM=1 ;;
    --selfhost) SELFHOST=1 ;;
    --mem)
      [[ $# -ge 2 ]] || { echo "--mem needs a size" >&2; exit 1; }
      MEM="$2"; shift ;;
    --mem=*) MEM="${1#--mem=}" ;;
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
(( UEFI && BIOS )) && { echo "--uefi and --bios are exclusive" >&2; exit 1; }
if (( SELFHOST )); then
  MEM="${MEM:-${WIFFER_MEM:-8G}}"
  [[ "${WIFFER_KVM:-}" != 0 && -r /dev/kvm && -w /dev/kvm ]] && KVM=1
  (( NODISK || VENUS )) && { echo "--selfhost boots from its disk, without --venus" >&2; exit 1; }
fi
MEM="${MEM:-1G}"
[[ "$MEM" =~ ^[1-9][0-9]*[MG]$ ]] || { echo "invalid --mem size: $MEM (like 512M or 8G)" >&2; exit 1; }
# (With --test both may be given: each is its own harness section.)
if (( ${#USBDISKS[@]} )); then
  (( USB )) || { echo "--usbdisk needs USB (not with --nousb)" >&2; exit 1; }
  (( TEST || TEST262_QEMU )) && { echo "--usbdisk is for interactive runs (the harness makes its own USB disk)" >&2; exit 1; }
fi
(( GPU && VENUS && ! TEST )) && { echo "--gpu and --venus are exclusive outside --test" >&2; exit 1; }

# The QEMU binary: WIFFER_QEMU, else qemu-system-x86_64 from PATH. --venus
# uses WIFFER_VENUS_QEMU, else that one; on macOS, when it has no
# virtio-vga-gl, the one tools/build-qemu-venus-mac.sh installs
# (VENUS_ROADMAP.md, "VK0 macOS host recipe"). The harness reads both.
QEMU="${WIFFER_QEMU:-qemu-system-x86_64}"
# VK0: the GPU devices must exist in this QEMU (`-device help`).
qemu_has_device() {
  "${2:-$QEMU}" -device help 2>/dev/null | grep -q "name \"$1\""
}
VENUS_QEMU="${WIFFER_VENUS_QEMU:-$QEMU}"
MAC_VENUS_QEMU="$HOME/.local/opt/qemu-venus/bin/qemu-system-x86_64"
if (( VENUS )) && [[ -z "${WIFFER_VENUS_QEMU:-}" && "$(uname -s)" == Darwin && -x "$MAC_VENUS_QEMU" ]] &&
   ! qemu_has_device virtio-vga-gl "$VENUS_QEMU"; then
  VENUS_QEMU="$MAC_VENUS_QEMU"
fi
export WIFFER_VENUS_QEMU="$VENUS_QEMU"
if (( GPU )) && ! qemu_has_device virtio-vga; then
  echo "--gpu: $QEMU has no virtio-vga device" >&2; exit 1
fi
if (( VENUS )) && ! qemu_has_device virtio-vga-gl "$VENUS_QEMU" && (( ! TEST )); then
  echo "--venus: $VENUS_QEMU has no virtio-vga-gl device (QEMU built" >&2
  echo "  without virglrenderer/OpenGL); see VENUS_ROADMAP.md VK0 for the Linux recipe," >&2
  echo "  or tools/build-qemu-venus-mac.sh on macOS" >&2
  exit 1
fi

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
# SH12: the self-host machine boots with UEFI where it can.
if (( SELFHOST && ! TEST && ! UEFI && ! BIOS )); then
  if [[ -f "${WIFFER_OVMF:-}" ]]; then
    UEFI=1
  else
    echo "--selfhost: no UEFI firmware found (OVMF; set WIFFER_OVMF): booting with BIOS instead" >&2
  fi
fi
if (( UEFI )) && [[ ! -f "${WIFFER_OVMF:-}" ]]; then
  echo "--uefi: no UEFI firmware at '${WIFFER_OVMF:-}' (OVMF; set WIFFER_OVMF)" >&2; exit 1
fi
if [[ "$KVM" == 1 ]]; then
  [[ -r /dev/kvm && -w /dev/kvm ]] || { echo "--kvm: /dev/kvm is not accessible" >&2; exit 1; }
  export WIFFER_KVM=1
else
  unset WIFFER_KVM
fi

if (( TEST262_QEMU )); then
  export WIFFER_SMP="$SMP"
  export WIFFER_USB="$USB"
  (( UEFI )) && export WIFFER_UEFI=1
  exec python3 tests/serial_session.py --test262
fi
if (( TEST )); then
  export WIFFER_SMP="$SMP"
  (( UEFI )) && export WIFFER_UEFI=1
  (( NODISK )) && export WIFFER_NODISK=1
  (( NONET )) && export WIFFER_NONET=1
  (( GPU )) && export WIFFER_GPU=1
  (( VENUS )) && export WIFFER_VENUS=1
  export WIFFER_USB="$USB"
  (( SELFHOST )) && export WIFFER_SELFHOST=1
  exec python3 tests/serial_session.py
fi

ISO=build/wiffer.iso
(( NODESKTOP )) && ISO=build/wiffer-nodesktop.iso
EXTRA=()
DISPLAY_ARGS=(-serial stdio)
[[ "$KVM" == 1 ]] && EXTRA+=(-accel kvm)
(( UEFI )) && EXTRA+=(-drive "if=pflash,format=raw,readonly=on,file=$WIFFER_OVMF")
(( NOGRAPHIC )) && DISPLAY_ARGS=(-nographic)
# VK0: --gpu swaps the default VGA for virtio-vga; --venus for virtio-vga-gl
# (3D, blob resources, Venus), which needs shareable guest RAM and a GL
# display. -nographic means display none, which GL refuses: egl-headless.
MEM_ARGS=(-m "$MEM")
if (( GPU )); then
  EXTRA+=(-vga none -device virtio-vga)
elif (( VENUS )); then
  QEMU="$VENUS_QEMU"
  MEM_ARGS=(-m "$MEM" -object "memory-backend-memfd,id=mem,size=$MEM,share=on" -machine memory-backend=mem)
  EXTRA+=(-vga none -device virtio-vga-gl,hostmem=1G,blob=true,venus=true)
  if [[ "$(uname -s)" == Darwin ]]; then
    # macOS: no memfd (POSIX shm instead); GL is ANGLE (GL ES only).
    MEM_ARGS=(-m "$MEM" -object "memory-backend-shm,id=mem,size=$MEM,share=on" -machine memory-backend=mem)
    # virgl_render_server dlopens libMoltenVK.dylib by bare name, which dyld
    # doesn't look for in Homebrew's lib.
    export DYLD_FALLBACK_LIBRARY_PATH="$(brew --prefix)/lib${DYLD_FALLBACK_LIBRARY_PATH:+:$DYLD_FALLBACK_LIBRARY_PATH}"
    if (( NOGRAPHIC )); then
      DISPLAY_ARGS=(-display egl-headless,gl=es -serial mon:stdio)
    else
      DISPLAY_ARGS=(-display "${WIFFER_GL_DISPLAY:-cocoa},gl=es" -serial stdio)
    fi
  elif (( NOGRAPHIC )); then
    DISPLAY_ARGS=(-display egl-headless,gl=on -serial mon:stdio)
  else
    DISPLAY_ARGS=(-display "${WIFFER_GL_DISPLAY:-sdl},gl=on" -serial stdio)
  fi
fi
# USB0/USB7: an xHCI controller with QEMU's tablet and keyboard (default;
# --nousb leaves them out). Unbound: the window's pointer and keys go to
# them (the harness binds them to its display instead, see USB_ROADMAP.md
# USB0). The PS/2 mouse and keyboard stay (Decision 2).
(( USB )) && EXTRA+=(-device qemu-xhci,id=xhci -device usb-tablet,bus=xhci.0 -device usb-kbd,bus=xhci.0)
# USB8: --usbdisk images as usb-storage devices (sda, sdb, ... in the guest).
for i in "${!USBDISKS[@]}"; do
  img="${USBDISKS[$i]}"
  if [[ ! -f "$img" ]]; then
    echo "creating $img (64 MiB FAT32, label USBDISK)"
    python3 tests/fat32.py mkfs "$img" --size 64M --label USBDISK
  fi
  EXTRA+=(-drive "file=$img,if=none,id=usbdisk$i,format=raw" -device "usb-storage,bus=xhci.0,drive=usbdisk$i")
done
# Phase V: the virtio disk. VK1: virtio 1.x only (disable-legacy=on).
DISK=build/disk.img
# A reset ends QEMU (a crash loop would hide the crash), except with
# --selfhost, where `reboot` has to work.
BOOT_ARGS=(-cdrom "$ISO" -boot d -no-reboot)
if (( SELFHOST )); then # SH11
  DISK=build/selfhost.img
  CMDLINE=""
  (( NODESKTOP )) && CMDLINE=nodesktop
  python3 tools/selfhost/mkimage.py "$DISK" --cmdline "$CMDLINE"
  BOOT_ARGS=()
fi
if (( ! NODISK )); then
  # Phase Y: a new image is formatted FAT32 (by the host tool) with a README.
  if [[ ! -f "$DISK" ]]; then
    echo "creating $DISK (64 MiB FAT32, label WIFFER)"
    python3 tests/fat32.py mkfs "$DISK" --size 64M --label WIFFER
    printf 'Wiffer disk\n\nThis FAT32 volume is mounted at /disk. Files written there survive a reboot.\n' |
      python3 tests/fat32.py put "$DISK" - /README.TXT
  fi
  EXTRA+=(-drive "file=$DISK,if=none,id=vd0,format=raw" -device virtio-blk-pci,drive=vd0,disable-legacy=on)
fi
# Part 7 (Phase 7A): virtio-net on QEMU's user-mode network (SLIRP); VK1:
# virtio 1.x only.
if (( ! NONET )); then
  EXTRA+=(-netdev user,id=n0 -device virtio-net-pci,netdev=n0,disable-legacy=on)
  (( PCAP )) && EXTRA+=(-object filter-dump,id=f0,netdev=n0,file=build/net.pcap)
fi
exec "$QEMU" -M q35 "${MEM_ARGS[@]}" -cpu max -smp "$SMP" ${BOOT_ARGS[@]+"${BOOT_ARGS[@]}"} -no-shutdown \
  ${EXTRA[@]+"${EXTRA[@]}"} "${DISPLAY_ARGS[@]}"
