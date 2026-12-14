#!/usr/bin/env python3
"""Verification runner: every program runs on the golden ISS and on the chip simulation (RTL or gate level),
then the per-instruction trace (RTL only), the UART output and the RAM signature must match exactly.

  run_tests.py riscv          official riscv-tests rv32ui (assembled with our env)
  run_tests.py random N       N random-instruction programs
  run_tests.py c              C programs in sw/
  options: --gl (gate-level netlist; no trace), -j N
"""
import argparse, os, pathlib, random, re, subprocess, sys, shutil
from concurrent.futures import ProcessPoolExecutor
ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "model")); sys.path.insert(0, str(ROOT / "sw"))
from iss import ISS
from build import build
EDA = os.environ.get("EDA", "/opt/eda")  # env with iverilog/yosys and the IHP sg13g2 PDK
os.environ["PATH"] = f"{EDA}/bin:" + os.environ["PATH"]
PDK = f"{EDA}/share/pdk/ihp-sg13g2/libs.ref"
WORK = ROOT / "test" / "work"
SIG_LO, SIG_HI = 0x10000, 0x101FF

def compile_sim(gl):
    out = WORK / ("gl.vvp" if gl else "rtl.vvp")
    WORK.mkdir(exist_ok=True)
    if gl:
        srcs = [f"{PDK}/sg13g2_stdcell/verilog/sg13g2_stdcell.v", str(ROOT / "test/gate_level_netlist.v")]
        defs = ["-DGL_TEST", "-DFUNCTIONAL", "-DSIM", "-DUNIT_DELAY=#1"]
    else:
        srcs = [str(ROOT / f"src/{f}") for f in ("project.v", "core.v", "qspi.v")]
        defs = []
    subprocess.run(["iverilog", "-g2012", *defs, "-o", str(out), f"-I{ROOT}/src", *srcs,
                    str(ROOT / "test/qspi_mem_model.v"), str(ROOT / "test/tb_core.v")], check=True)
    return out

def iss_run(binfile, max_steps, oracle=None):
    s = ISS(pathlib.Path(binfile).read_bytes(), gpio_in=0x5A)
    s.trace = []
    if oracle is not None: s.cycle_oracle = oracle
    s.run(max_steps)
    sig = bytes(s.mem[1][SIG_LO:SIG_HI + 1])
    return s, sig

def sim_run(vvp, hexfile, d, udiv, maxcyc, trace):
    d.mkdir(parents=True, exist_ok=True)
    args = ["vvp", "-n", str(vvp), f"+prog={hexfile}", f"+uartdiv={udiv}", f"+maxcyc={maxcyc}", "+sig=sig.hex"]
    if trace: args.append("+trace=trace.txt")
    r = subprocess.run(args, cwd=d, capture_output=True, text=True, timeout=7200)
    m = re.search(r"\[tb\]\s+(\w+) after (\d+) cycles, (\d+) retired, model errors (\d+)/(\d+)/(\d+), contention (\d+)", r.stdout)
    sig = bytearray()
    for line in (d / "sig.hex").read_text().split("\n"):
        line = line.split("//")[0].strip()
        if line: sig.append(int(line, 16) if "x" not in line.lower() else 0xEE)
    tr = []
    if trace:
        for line in (d / "trace.txt").read_text().split("\n"):
            if line.strip():
                pc, rd, val, cyc = line.split()
                tr.append((int(pc, 16), int(rd), int(val, 16) if int(rd) else None))
    uart = (d / "uart.out").read_bytes() if (d / "uart.out").exists() else b""
    return dict(status=m.group(1), cycles=int(m.group(2)), errors=sum(int(m.group(i)) for i in (4, 5, 6)),
                contention=int(m.group(7)), sig=bytes(sig), trace=tr, uart=uart, stdout=r.stdout)

def check(name, binfile, hexfile, vvp, gl, udiv=3, maxcyc=3_000_000, max_steps=2_000_000, expect_pass_word=False):
    r = sim_run(vvp, hexfile, WORK / ("gl" if gl else "rtl") / name, udiv, maxcyc, not gl)
    oracle = (lambda i: r["trace"][i][2] if i < len(r["trace"]) and r["trace"][i][2] is not None else 0) if not gl else None
    s, isig = iss_run(binfile, max_steps, oracle)
    problems = []
    if not s.halted: problems.append("ISS did not halt")
    if r["status"] != "HALTED": problems.append("chip did not halt")
    if r["errors"]: problems.append(f"memory model errors {r['errors']}")
    if r["contention"]: problems.append(f"bus contention {r['contention']}")
    if r["sig"] != isig:
        i = next(i for i in range(len(isig)) if i >= len(r["sig"]) or r["sig"][i] != isig[i])
        problems.append(f"signature differs at +0x{i:x}")
    if r["uart"] != bytes(s.uart): problems.append(f"UART differs: chip {r['uart'][:40]!r} iss {bytes(s.uart[:40])!r}")
    if not gl:
        for i, (a, b) in enumerate(zip(s.trace, r["trace"])):
            if a != b:
                problems.append(f"trace #{i}: iss pc={a[0]:08x} x{a[1]}={a[2]} chip pc={b[0]:08x} x{b[1]}={b[2]}")
                break
        else:
            if len(s.trace) != len(r["trace"]): problems.append(f"retired {len(r['trace'])} vs iss {len(s.trace)}")
    if expect_pass_word and isig[:4] != b"\x01\0\0\0": problems.append(f"test reports FAIL in ISS too (word {isig[:4].hex()})")
    return name, problems, r["cycles"], s.instret

# ---------------- random programs ----------------
ALU_R = ["add", "sub", "sll", "slt", "sltu", "xor", "srl", "sra", "or", "and"]
MULDIV = ["mul", "mulh", "mulhsu", "mulhu", "div", "divu", "rem", "remu"]
ALU_I = ["addi", "slti", "sltiu", "xori", "ori", "andi"]
SH_I = ["slli", "srli", "srai"]
LOADS = ["lb", "lh", "lw", "lbu", "lhu"]
STORES = ["sb", "sh", "sw"]
BR = ["beq", "bne", "blt", "bge", "bltu", "bgeu"]

def rand_program(seed, n=300):
    R = random.Random(seed)
    regs = [f"x{i}" for i in range(1, 30)]          # x30 = flash pointer, x31 = data pointer
    interesting = [0, 1, 2, 0x7FFFFFFF, 0x80000000, 0xFFFFFFFF, 0xFFFFFFFE, 31, 32, 0x55555555]
    L = [".section .text.start", ".globl _start", "_start:", "li x31, 0x01010000", "li x30, 0x00000100"]
    for r in regs:
        L.append(f"li {r}, {R.choice(interesting) if R.random() < 0.3 else R.getrandbits(32)}")
    for k in range(64):
        L.append(f"sw {R.choice(regs)}, {4*k}(x31)")
    lab = 0
    pending = []                                     # (countdown, label)
    for i in range(n):
        t = R.random()
        rd, rs1, rs2 = R.choice(regs), R.choice(regs + ["x0"]), R.choice(regs + ["x0"])
        if t < 0.22: L.append(f"{R.choice(ALU_R)} {rd}, {rs1}, {rs2}")
        elif t < 0.30: L.append(f"{R.choice(MULDIV)} {rd}, {rs1}, {rs2}")
        elif t < 0.48: L.append(f"{R.choice(ALU_I)} {rd}, {rs1}, {R.randint(-2048, 2047)}")
        elif t < 0.56: L.append(f"{R.choice(SH_I)} {rd}, {rs1}, {R.randint(0, 31)}")
        elif t < 0.60: L.append(f"lui {rd}, {R.getrandbits(20)}")
        elif t < 0.62: L.append(f"auipc {rd}, {R.getrandbits(20)}")
        elif t < 0.72: L.append(f"{R.choice(LOADS)} {rd}, {R.randint(0, 250)}(x31)")
        elif t < 0.74: L.append(f"{R.choice(LOADS)} {rd}, {R.randint(0, 250)}(x30)")
        elif t < 0.83: L.append(f"{R.choice(STORES)} {rs2}, {R.randint(0, 250)}(x31)")
        elif t < 0.84:
            L += ["li x29, 0x80000000", f"sw {rs2}, 4(x29)", f"{R.choice(LOADS)} {rd}, {R.choice([4, 8, 12])}(x29)"]
        elif t < 0.85: L.append(f"{R.choice(STORES)} {rs2}, {R.randint(0, 250)}(x30)")   # dropped flash store
        elif t < 0.95:
            lab += 1; L.append(f"{R.choice(BR)} {rs1}, {rs2}, L{lab}"); pending.append([R.randint(0, 4), f"L{lab}"])
        elif t < 0.97:
            lab += 1; L.append(f"jal {rd}, L{lab}"); pending.append([R.randint(0, 4), f"L{lab}"])
        else:
            lab += 1; L += [f"la x29, L{lab}", f"jalr {rd}, {R.randint(0, 0)}(x29)"]; pending.append([R.randint(0, 3), f"L{lab}"])
        for p in pending: p[0] -= 1
        for p in [p for p in pending if p[0] < 0]: L.append(f"{p[1]}:"); pending.remove(p)
    for p in pending: L.append(f"{p[1]}:")
    for i in range(1, 32):
        L.append(f"sw x{i}, {0x100 + 4*i}(x31)")
    L.append("ebreak")
    return "\n".join(L) + "\n"

def job(args):
    kind, name, src, gl, vvp, extra = args
    try:
        if kind == "riscv":
            b = build(src, out=WORK / "bin" / name, crt=False,
                      incs=[ROOT / "test/env", ROOT / "ext/riscv-tests/isa/macros/scalar"])
            return check(name, b, b.with_suffix(".hex"), vvp, gl, expect_pass_word=True)
        if kind == "random":
            p = WORK / "src" / f"{name}.S"; p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text(rand_program(extra))
            b = build(p, out=WORK / "bin" / name, crt=False)
            return check(name, b, b.with_suffix(".hex"), vvp, gl)
        if kind == "c":
            b = build(src, defs=["-DUDIV=3"], out=WORK / "bin" / name)
            return check(name, b, b.with_suffix(".hex"), vvp, gl, maxcyc=extra or 20_000_000, max_steps=5_000_000)
    except Exception as e:
        return name, [f"exception {e!r}"], 0, 0

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("what", choices=["riscv", "random", "c"])
    ap.add_argument("n", nargs="?", type=int, default=50)
    ap.add_argument("--gl", action="store_true")
    ap.add_argument("-j", type=int, default=8)
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--only", default=None)
    a = ap.parse_args()
    vvp = compile_sim(a.gl)
    jobs = []
    if a.what == "riscv":
        skip = {"fence_i", "ma_data"}
        for suite in ("rv32ui", "rv32um"):
            for f in sorted((ROOT / f"ext/riscv-tests/isa/{suite}").glob("*.S")):
                if f.stem not in skip and (a.only is None or a.only == f.stem):
                    jobs.append(("riscv", f"{suite}-{f.stem}", f, a.gl, vvp, None))
    elif a.what == "random":
        jobs = [("random", f"rand{a.seed + i:04d}", None, a.gl, vvp, a.seed + i) for i in range(a.n)]
    else:
        for f in sorted(f for f in (ROOT / "sw").glob("*.c") if f.stem != "rt"):
            if a.only is None or a.only == f.stem:
                jobs.append(("c", f.stem, f, a.gl, vvp, None))
    bad = 0
    with ProcessPoolExecutor(a.j) as ex:
        for name, problems, cyc, ins in ex.map(job, jobs):
            print(f"{'PASS' if not problems else 'FAIL'} {name:24s} {ins:8d} instr {cyc:10d} cycles  {'; '.join(problems)}", flush=True)
            bad += bool(problems)
    print(f"{len(jobs) - bad}/{len(jobs)} passed")
    sys.exit(1 if bad else 0)
