#!/usr/bin/env python3
"""Pack the libraries that differ from Arm's release, and only those.

usage: pack.py <our clang-runtimes> <Arm's toolchain> <staging dir>

Everything but libc++ must be identical to Arm's release. If it isn't, the
build isn't the one Arm made and this fails instead of packing it.
"""

import re
import shutil
import sys
from pathlib import Path

EXPECTED = re.compile(r"[^/]+/([^/]+/lib/libc\+\+(experimental)?\.a|([^/]+/)?include/c\+\+/v1/.+)")


def members(path):
    """The archive's object files; their order depends on build timing."""
    data = path.read_bytes()
    pos, found = 8, []
    while pos < len(data):
        name = data[pos : pos + 16].strip()
        size = int(data[pos + 48 : pos + 58])
        if name not in (b"/", b"//"):  # symbol table, long names
            found.append(data[pos + 60 : pos + 60 + size])
        pos += 60 + size + size % 2
    return sorted(found)


def same(ours, arms):
    if ours.read_bytes() == arms.read_bytes():
        return True
    return ours.suffix == ".a" and members(ours) == members(arms)


def files(root):
    return {p.relative_to(root).as_posix() for p in root.rglob("*") if p.is_file()}


def main():
    ours, toolchain, stage = map(Path, sys.argv[1:])
    arms = toolchain / "lib/clang-runtimes"

    our_files = files(ours)
    # llvmlibc is a separate library set that we leave as it is.
    arm_files = {f for f in files(arms) if not f.startswith("llvmlibc/")}
    built = {p.parent.parent.relative_to(ours).as_posix() for p in ours.glob("*/*/lib/libc++.a")}
    all_built = {p.parent.parent.relative_to(arms).as_posix() for p in arms.glob("*-none-*/*/lib/libc++.a")}
    if built != all_built:
        print(f"partial build: {len(built)} of {len(all_built)} variants")
        targets = {b.split("/")[0] for b in built}
        skipped = all_built - built
        arm_files = {
            f
            for f in arm_files
            if f.split("/")[0] in targets and "/".join(f.split("/")[:2]) not in skipped
        }
        our_files.discard("multilib.yaml")

    changed = {f for f in our_files if f not in arm_files or not same(ours / f, arms / f)}
    wrong = sorted(f for f in changed if not EXPECTED.fullmatch(f))
    missing = sorted(arm_files - our_files)
    for f in wrong:
        print(f"differs from Arm's release: {f}", file=sys.stderr)
    for f in missing:
        print(f"missing: {f}", file=sys.stderr)
    if not built or wrong or missing:
        sys.exit(1)

    for f in sorted(changed):
        to = stage / "lib/clang-runtimes" / f
        to.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(ours / f, to)
    headers = [f for f in sorted(changed) if not f.endswith(".a")]
    print(f"{len(built)} variants, {len(changed)} changed files, headers: {headers}")


main()
