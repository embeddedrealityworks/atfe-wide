# atfe-wide

libc++ with wide characters (`std::wstring`, `std::wcout`, ...) for the
[Arm Toolchain for Embedded](https://github.com/arm/arm-toolchain) (ATfE),
which Arm ships with them turned off. Unofficial: not made or supported by Arm.

Each release has one overlay per ATfE version: 21.1.1, 22.1.0 and 23.1.0. The
same file works on every host, because the libraries run on the target. It
replaces `libc++.a` in all 120 picolibc variants (Armv4T to Armv8.1-M,
Armv7-A/R, AArch64) and turns wide characters on in libc++'s `__config_site`.
The toolchain still picks the variant from your compiler flags, so builds need
no changes. The LLVM libc and newlib libraries are not touched.

## Installing

Unpack it over Arm's release of the same version:

```sh
base=https://github.com/embeddedrealityworks/atfe-wide/releases/download/202612252
curl -fsSLO "$base/ATfE-23.1.0-libcxx-wide-overlay.tar.xz"
curl -fsSL "$base/ATfE-23.1.0-libcxx-wide-overlay.tar.xz.sha256" | sha256sum -c
tar -xf ATfE-23.1.0-libcxx-wide-overlay.tar.xz -C /path/to/ATfE-23.1.0
```

Then start from clean build directories: the new header has an old date, so
build tools don't notice that it changed.

On macOS, first copy the toolchain out of Arm's disk image, and check with
`shasum -a 256 -c`.

## Building

On Linux (x86-64 or AArch64), with clang, cmake, ninja, meson older than 1.10,
qemu-system-arm, xz, git and curl:

```sh
./build.sh 23.1.0
./package.sh 23.1.0 # compares with Arm's release, writes the overlay to dist/
./test.py work/23.1.0/installed work/23.1.0/src/arm-software/embedded
```

`./build.sh 23.1.0 'armv6m_soft_nofp_size;armv4t_size'` builds only the named
variants. Name at least two per architecture (Arm, AArch64), or Arm's build
doesn't split off the shared headers. Give `test.py` the same names, separated
by spaces.

It uses Arm's released compiler, sources, patches and build, and changes only
`LIBCXX_ENABLE_WIDE_CHARACTERS`. `pack.py` fails if anything other than libc++
differs from Arm's release. `test.py` links a program for every variant and
runs those that QEMU supports.

## Releasing

Push a tag, for example `202612252` (the date and a number). It builds and
releases the overlays for every version. For a new ATfE version, first add its
file to `versions/`, and the version to the workflow and to this page.
