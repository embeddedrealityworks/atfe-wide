#!/usr/bin/env python3
"""Link wide_test.cpp for every library variant, and run it where QEMU can.

usage: test.py <toolchain with the overlay> <Arm's embedded sources> [variant...]

The compiler has to pick each variant's libraries itself, from the flags in
Arm's description of the variant. Variants that need Arm's FVP models are only
linked.
"""

import json
import os
import subprocess
import sys
import tempfile
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

toolchain, embedded, only = Path(sys.argv[1]).resolve(), Path(sys.argv[2]), sys.argv[3:]
source = Path(__file__).with_name("wide_test.cpp").resolve()


def flags(variant, args):
    arch, compile_flags = args["TARGET_ARCH"], args["COMPILE_FLAGS"].split()
    if arch.startswith("aarch64"):
        target = "aarch64-none-elf"
    else:
        target = "arm-none-eabihf" if "-mfloat-abi=hard" in compile_flags else "arm-none-eabi"
    result = [f"--target={target}", *compile_flags]
    if args.get("ENABLE_EXCEPTIONS") != "ON":
        result.append("-fno-exceptions")
    if args.get("ENABLE_RTTI") != "ON":
        result.append("-fno-rtti")
    result.append("-Os" if variant.endswith("_size") else "-O2")
    return result


def check(variant, args, tmp):
    clang = [str(toolchain / "bin/clang++"), *flags(variant, args), "-std=c++23"]
    selected = subprocess.run(
        [*clang, "-print-multi-directory"], capture_output=True, text=True
    ).stdout.split()
    if not any(s.endswith("/" + variant) for s in selected):
        return "failed", f"compiler selects {selected}"

    fvp = args["TEST_EXECUTOR"] == "fvp"
    image = tmp / variant
    link = ["-nostartfiles", "-lcrt0-semihost" + ("-fvp" if fvp else ""), "-lsemihost"]
    # Since ATfE 23, for the architectures without lock-free atomics.
    if list(toolchain.glob(f"lib/clang-runtimes/*/{variant}/lib/libatomic-fallback.a")):
        link.append("-latomic-fallback")
    built = subprocess.run(
        [*clang, str(source), *link, "-T", "picolibcpp.ld", "-o", str(image)],
        capture_output=True, text=True,
    )
    if built.returncode:
        return "failed", built.stderr[:1500]
    if fvp:
        return "linked", ""

    machine = args["QEMU_MACHINE"]
    qemu = "qemu-system-aarch64" if args["TARGET_ARCH"].startswith("aarch64") else "qemu-system-arm"
    load = ["-nic", "none", "-kernel", str(image)] if machine == "virt" else ["-device", f"loader,file={image},cpu-num=0"]
    try:
        run = subprocess.run(
            [qemu, "-M", machine, "-cpu", args["QEMU_CPU"], *args.get("QEMU_PARAMS", "").split(),
             "-chardev", "stdio,mux=on,id=stdio0", "-semihosting-config", "enable=on,chardev=stdio0",
             "-monitor", "none", "-serial", "none", "-nographic", *load],
            capture_output=True, text=True, timeout=60, stdin=subprocess.DEVNULL,
        )
    except subprocess.TimeoutExpired:
        return "failed", "timed out in QEMU"
    if run.returncode or "wide 42 1.5" not in run.stdout:
        return "failed", f"exit {run.returncode}: {run.stdout[:300]!r} {run.stderr[:500]}"
    return "ran", ""


def main():
    multilib = json.loads((embedded / "arm-multilib/json/multilib.json").read_text())
    variants = {}
    for lib in multilib["libs"]:
        if "json" in lib and (not only or lib["variant"] in only):
            description = json.loads((embedded / "arm-multilib/json/variants" / lib["json"]).read_text())
            variants[lib["variant"]] = description["args"]["common"]

    with tempfile.TemporaryDirectory() as tmp, ThreadPoolExecutor(os.cpu_count()) as pool:
        results = list(pool.map(lambda v: check(*v, Path(tmp)), variants.items()))
    for variant, (result, why) in zip(variants, results):
        if result == "failed":
            print(f"{variant}: {why}", file=sys.stderr)
    count = Counter(result for result, _ in results)
    print(f"{len(results)} variants: {dict(count)}")
    sys.exit(not results or count["failed"] > 0)


main()
