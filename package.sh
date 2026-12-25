#!/usr/bin/env bash
# Compares what build.sh built with Arm's release and packs the overlay:
# dist/ATfE-<version>-libcxx-wide-overlay.tar.xz
#
#   ./package.sh <ATfE version>
#
# Only what differs from Arm's release; fails if anything but libc++ does.
set -euo pipefail

cd "$(dirname "$0")"
ATFE=${1:?usage: package.sh <ATfE version>}
. "./versions/$ATFE.env"
wide=${WIDE:-ON}
work=${WORK:-$PWD/work}/$ATFE
dist=$PWD/dist
mkdir -p "$dist"

stage=$work/stage-$wide
rm -rf "$stage"
mkdir -p "$stage"
./pack.py "$work/build-$wide/multilib-optimised" "$work/atfe" "$stage"
[ "$wide" = ON ] || exit 0 # only compared: it's Arm's release

mkdir -p "$stage/third-party-licenses"
cp "$work"/atfe/third-party-licenses/LIBCXX{,ABI}-LICENSE.txt "$stage/third-party-licenses/"
cat > "$stage/LIBCXX-WIDE-OVERLAY.txt" <<EOF
libc++ with wide characters for Arm Toolchain for Embedded $ATFE (picolibc).
Unofficial: not made or supported by Arm. Unpack over Arm's release.

https://github.com/embeddedrealityworks/atfe-wide
Built from https://github.com/arm/arm-toolchain commit $ATFE_COMMIT
with LIBCXX_ENABLE_WIDE_CHARACTERS=ON.
EOF

overlay=ATfE-$ATFE-libcxx-wide-overlay.tar.xz
tar --sort=name --owner=0 --group=0 --numeric-owner --mtime=@0 -cJf "$dist/$overlay" \
  -C "$stage" LIBCXX-WIDE-OVERLAY.txt lib third-party-licenses
(cd "$dist" && sha256sum "$overlay" > "$overlay.sha256")

# What a user gets, for test.py: Arm's release with the overlay unpacked over it.
# The copy is made of hard links; tar replaces files instead of writing to them.
rm -rf "$work/installed"
cp -al "$work/atfe" "$work/installed"
tar -xf "$dist/$overlay" -C "$work/installed"
ls -l "$dist"
