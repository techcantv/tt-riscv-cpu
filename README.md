# TechCan RV32IM: a RISC-V CPU for Tiny Tapeout

A small RV32IM RISC-V CPU for [Tiny Tapeout](https://tinytapeout.com) on the IHP SG13G2 130 nm process.
It runs C from the QSPI Pmod's flash and keeps its data in the Pmod's PSRAM. It has a UART and GPIO.

Video: https://youtu.be/0CsV2TGciOA (TechCan, https://www.youtube.com/@TechCanTV)

Designed and verified with Claude Code (AI-assisted). It has not been made on a real chip yet: every number
here comes from simulation and from the hardening flow.

## Results
- Hardened in 3x2 tiles: +6.78 ns slack at 50 MHz (slow corner), DRC and LVS clean.
- Official riscv-tests rv32ui and rv32um pass (49 of 49). 2,300 random programs and 3 C demos match a
  golden instruction-set simulator instruction by instruction. 252 programs also pass on the routed gate-level netlist.
- Mandelbrot 40x16 (24 iterations): 98,416 instructions, 3.34 M clocks = 67 ms at 50 MHz (about 1.5 MIPS).
- Compared with TinyQV: see [compare_tinyqv/README.md](compare_tinyqv/README.md).

## Layout
| path | what |
|---|---|
| `src/core.v` | RV32IM core: multicycle, 31x32 flip-flop register file, 1-bit-per-clock shifter and multiply/divide |
| `src/qspi.v` | quad SPI master for the TT QSPI Pmod (W25Q128 flash + 2x APS6404L PSRAM) |
| `src/project.v` | Tiny Tapeout top (`tt_um_techcan_rv32i`), memory map, UART, GPIO |
| `model/iss.py`, `model/disasm.py` | golden instruction-set simulator and disassembler |
| `test/run_tests.py` | runs programs on the ISS and on the Verilog (or `--gl` gates) and compares the trace |
| `sw/` | crt0, linker script, runtime and C demos (built with `zig cc`) |
| `info.yaml` | Tiny Tapeout project info and pinout |
| `DEVLOG.md` | design notes, numbers and what broke along the way |

Memory map: flash `0x0000_0000`, RAM A `0x0100_0000`, RAM B `0x0200_0000`, peripherals `0x8000_0000`
(+0 UART data/busy, +4 GPIO out, +8 GPIO in, +C UART divisor; reset value 433 = 115200 baud at 50 MHz).
`uo[4]` is UART TX and `uo[7]` goes high when the CPU halts (ECALL, EBREAK or an illegal instruction).

## Running the tests
You need Python 3, Icarus Verilog and, for the gate-level runs, the IHP sg13g2 PDK. C programs are built with
the `ziglang` pip package in `.venv` at the repo root.

```sh
python3 -m venv .venv && .venv/bin/pip install ziglang
export EDA=/path/to/env      # its bin/ holds iverilog; share/pdk/ihp-sg13g2 the PDK (gate level only)
python3 test/run_tests.py c            # C demos
python3 test/run_tests.py random 200   # random programs
python3 test/run_tests.py riscv        # needs github.com/riscv-software-src/riscv-tests cloned in ext/riscv-tests
python3 test/run_tests.py c --gl       # on the gate-level netlist
```

To harden, copy `src/` and `info.yaml` into a clone of
[ttihp-verilog-template](https://github.com/TinyTapeout/ttihp-verilog-template) and run `EDA=... ./harden.sh <that clone>`.

## License
Apache-2.0, see [LICENSE](LICENSE).
