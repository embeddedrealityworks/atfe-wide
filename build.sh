#!/usr/bin/env bash
# Builds libc++ with wide characters for Arm Toolchain for Embedded (ATfE).
#
#   ./build.sh <ATfE version> [variant;variant...]
#
# The versions are those in versions/; the default is every picolibc variant.
# Name at least two per architecture (Arm, AArch64), or Arm's build doesn't
# split off the shared headers and pack.py fails.
#
# Uses Arm's released compiler, sources, patches and multilib build; the only
# change is LIBCXX_ENABLE_WIDE_CHARACTERS. The result is an overlay to unpack
# over Arm's release: dist/ATfE-<version>-libcxx-wide-overlay.tar.xz
#
# WIDE=OFF builds Arm's own configuration, to compare with their release.
set -euo pipefail

cd "$(dirname "$0")"
ATFE=${1:?usage: build.sh <ATfE version> [variant;variant...]}
. "./versions/$ATFE.env"
variants=${2:-all}
wide=${WIDE:-ON}
work=${WORK:-$PWD/work}/$ATFE
dist=$PWD/dist
mkdir -p "$work" "$dist"
work=$(cd "$work" && pwd)

case $(uname -m) in
  x86_64) host=x86_64 host_sha256=$ATFE_X86_64_SHA256 ;;
  aarch64) host=AArch64 host_sha256=$ATFE_AARCH64_SHA256 ;;
  *) echo "unsupported host $(uname -m)" >&2; exit 1 ;;
esac

# fetch <url> <sha256> <file>
fetch() {
  if [ ! -f "$3" ]; then
    curl -fsSL --retry 3 -o "$3.part" "$1"
    mv "$3.part" "$3"
  fi
  echo "$2  $3" | sha256sum -c -
}

release=https://github.com/arm/arm-toolchain/releases/download/release-$ATFE-ATfE
fetch "$release/ATfE-$ATFE-Linux-$host.tar.xz" "$host_sha256" "$work/atfe.tar.xz"
if [ ! -x "$work/atfe/bin/clang" ]; then
  mkdir -p "$work/atfe"
  tar -xf "$work/atfe.tar.xz" -C "$work/atfe" --strip-components=1
fi

# Arm's sources with the changes Arm's build instructions ask for, and ours.
src=$work/src
embedded=$src/arm-software/embedded
if [ ! -f "$src/.patched" ]; then
  rm -rf "$src"
  mkdir -p "$src"
  curl -fsSL --retry 3 "https://codeload.github.com/arm/arm-toolchain/tar.gz/$ATFE_COMMIT" |
    tar -xz -C "$src" --strip-components=1
  git -C "$src" init -q # git apply skips files outside its repository
  for patch in "$embedded"/patches/llvm-project/*.patch; do
    git -C "$src" apply "$patch"
  done
  # Before ATfE 23, the libraries contain the path of the sources: use Arm's.
  if [ -n "${ATFE_SOURCE_DIR:-}" ]; then
    sed -i "s|-fno-ident\"|-fno-ident -fmacro-prefix-map=$src=$ATFE_SOURCE_DIR\"|" \
      "$embedded/arm-runtimes/CMakeLists.txt"
    grep -q "prefix-map=$src=" "$embedded/arm-runtimes/CMakeLists.txt"
  fi
  touch "$src/.patched"
fi
sed -i "s/WIDE_CHARACTERS=\(OFF\|ON\)/WIDE_CHARACTERS=$wide/" "$embedded/arm-runtimes/CMakeLists.txt"
grep -q "WIDE_CHARACTERS=$wide" "$embedded/arm-runtimes/CMakeLists.txt"

build=$work/build-$wide
rm -rf "$build" # Arm's cmake would patch picolibc a second time
cmake -S "$embedded/arm-multilib" -B "$build" -G Ninja \
  -DMULTILIB_JSON="$embedded/arm-multilib/json/multilib.json" \
  -DENABLE_VARIANTS="$variants" \
  -DC_LIBRARY=picolibc \
  -DLLVM_BINARY_DIR="$work/atfe" \
  -DENABLE_QEMU_TESTING=OFF \
  -DENABLE_PARALLEL_LIB_BUILD=ON
ninja -C "$build"

# Only what differs from Arm's release; fails if anything but libc++ does.
stage=$work/stage-$wide
rm -rf "$stage"
mkdir -p "$stage"
./pack.py "$build/multilib-optimised" "$work/atfe" "$stage"
[ "$wide" = ON ] || exit 0 # nothing to pack: it's Arm's release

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

# Test what a user gets: Arm's release with the overlay unpacked over it.
# The copy is made of hard links; tar replaces files instead of writing to them.
rm -rf "$work/installed"
cp -al "$work/atfe" "$work/installed"
tar -xf "$dist/$overlay" -C "$work/installed"
if [ "$variants" = all ]; then
  ./test.py "$work/installed" "$embedded"
else
  ./test.py "$work/installed" "$embedded" ${variants//;/ }
fi
ls -l "$dist"
