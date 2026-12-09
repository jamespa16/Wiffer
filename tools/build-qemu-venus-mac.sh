#!/bin/bash
# Build a qemu-system-x86_64 with virtio-gpu-gl / virtio-vga-gl and Venus for
# a macOS (Apple Silicon) host: VENUS_ROADMAP.md, "VK0 macOS host recipe".
#
# Upstream QEMU and virglrenderer don't support Venus on macOS yet. This uses
# the milesbuckton/qemu-virgl Homebrew tap's virglrenderer fork (Venus on
# MoltenVK or KosmicKrisp), ANGLE and libepoxy-angle bottles, and builds the
# tap's QEMU fork ourselves, because the tap only builds aarch64-softmmu.
#
# Prerequisites (once):
#   brew tap milesbuckton/qemu-virgl
#   brew trust --formula milesbuckton/qemu-virgl/{libangle,libepoxy-angle,kosmickrisp,gn}
#   brew install milesbuckton/qemu-virgl/virglrenderer
#
# Output: $PREFIX/bin/qemu-system-x86_64 (default ~/.local/opt/qemu-venus).
# run.sh and the harness use it when WIFFER_QEMU points at it.
set -euo pipefail

REV="${QEMU_VENUS_REV:-ea5c43aba7c5721ed1454d85f8b66f41d0f40491}"
SRC="${QEMU_VENUS_SRC:-$HOME/.cache/wiffer/qemu-venus-src}"
PREFIX="${QEMU_VENUS_PREFIX:-$HOME/.local/opt/qemu-venus}"

[[ "$(uname -s)" == Darwin ]] || { echo "macOS only (Linux: VENUS_ROADMAP.md VK0 recipe)" >&2; exit 1; }
for f in libangle libepoxy-angle virglrenderer; do
  [[ -d "$(brew --prefix "milesbuckton/qemu-virgl/$f")" ]] || {
    echo "missing milesbuckton/qemu-virgl/$f: see the prerequisites at the top of $0" >&2; exit 1; }
done
ANGLE="$(brew --prefix milesbuckton/qemu-virgl/libangle)"
EPOXY="$(brew --prefix milesbuckton/qemu-virgl/libepoxy-angle)"
VIRGL="$(brew --prefix milesbuckton/qemu-virgl/virglrenderer)"
DTC="$(brew --prefix dtc)"

if [[ ! -d "$SRC/.git" ]]; then
  mkdir -p "$(dirname "$SRC")"
  git clone https://gitlab.com/milesbuckton/qemu.git "$SRC"
fi
git -C "$SRC" fetch -q origin "$REV"
git -C "$SRC" checkout -q --detach "$REV"

mkdir -p "$SRC/build"
cd "$SRC/build"
export PKG_CONFIG_PATH="$VIRGL/lib/pkgconfig:$EPOXY/lib/pkgconfig:$ANGLE/lib/pkgconfig:${PKG_CONFIG_PATH:-}"
../configure \
  --prefix="$PREFIX" \
  --target-list=x86_64-softmmu \
  --disable-bsd-user --disable-guest-agent --disable-sdl --disable-gtk \
  --disable-docs --disable-tests --disable-pvg \
  --enable-cocoa --enable-opengl --enable-virglrenderer \
  --enable-slirp --enable-fdt=system \
  --extra-cflags="-I$ANGLE/include -I$EPOXY/include -I$VIRGL/include -I$DTC/include" \
  --extra-ldflags="-L$ANGLE/lib -L$EPOXY/lib -L$VIRGL/lib -L$DTC/lib -Wl,-rpath,$ANGLE/lib -Wl,-rpath,$EPOXY/lib -Wl,-rpath,$VIRGL/lib"
make -j"$(sysctl -n hw.ncpu)"
make install
"$PREFIX/bin/qemu-system-x86_64" -device help | grep -E 'virtio-(vga|gpu)-gl'
echo "built: $PREFIX/bin/qemu-system-x86_64  (export WIFFER_QEMU=$PREFIX/bin/qemu-system-x86_64)"
