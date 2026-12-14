#!/usr/bin/env python3
"""Build a program for the chip: build.py prog.c [-DUDIV=3] -> build/<name>.{elf,bin,hex,lst}"""
import subprocess, sys, pathlib
HERE = pathlib.Path(__file__).resolve().parent
ZIG = [str(HERE.parent / ".venv/bin/python"), "-m", "ziglang"]
def build(src, defs=(), out=None, crt=True, incs=()):
    src = pathlib.Path(src)
    out = pathlib.Path(out or HERE / "build" / src.stem)
    out.parent.mkdir(parents=True, exist_ok=True)
    srcs = [str(HERE / "crt0.S"), str(HERE / "rt.c"), str(src)] if crt else [str(src)]
    cmd = ZIG + ["cc", "-target", "riscv32-freestanding-none", "-mcpu=generic_rv32+m-a-c-d-f",
                 "-Os", "-ffreestanding", "-nostdlib", "-fno-builtin", "-I", str(HERE), *[f"-I{i}" for i in incs], "-T", str(HERE / "link.ld"),
                 "-mno-relax", "-g0", *defs, *srcs, "-o", f"{out}.elf"]
    subprocess.run(cmd, check=True)
    subprocess.run(ZIG + ["objcopy", "-O", "binary", f"{out}.elf", f"{out}.bin"], check=True)
    data = pathlib.Path(f"{out}.bin").read_bytes()
    pathlib.Path(f"{out}.hex").write_text("\n".join(f"{b:02x}" for b in data) + "\n")
    return pathlib.Path(f"{out}.bin")
if __name__ == "__main__":
    a = sys.argv[1:]
    print(build(a[0], [x for x in a[1:] if x.startswith("-D")]))
