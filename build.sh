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
# change is LIBCXX_ENABLE_WIDE_CHARACTERS. Then run package.sh.
#
# WIDE=OFF builds Arm's own configuration, for package.sh to compare.
set -euo pipefail

cd "$(dirname "$0")"
ATFE=${1:?usage: build.sh <ATfE version> [variant;variant...]}
. "./versions/$ATFE.env"
variants=${2:-all}
wide=${WIDE:-ON}
work=${WORK:-$PWD/work}/$ATFE
mkdir -p "$work"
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
  # Arm's header script takes the variants in the order the disk lists them, and
  # which headers it shares depends on that. Sorted gives the layout Arm released.
  headers=$embedded/arm-multilib/common-headers-generate.py
  sed -i "s/in os.listdir(input_target_dir):/in sorted(os.listdir(input_target_dir)):/" "$headers"
  grep -q "in sorted(os.listdir(input_target_dir)):" "$headers"
  # libc++'s clang-tidy tests would load the host's clang libraries if they are
  # the same version as ATfE, and those can't be loaded in a cross build.
  sed -i "s/-DLIBCXX_INCLUDE_BENCHMARKS=OFF/& -DCMAKE_DISABLE_FIND_PACKAGE_Clang=ON/" \
    "$embedded/arm-runtimes/CMakeLists.txt"
  grep -q "DISABLE_FIND_PACKAGE_Clang=ON" "$embedded/arm-runtimes/CMakeLists.txt"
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
