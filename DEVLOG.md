# TechCan RV32IM — Tiny Tapeout RISC-V CPU (video 69)

Started 3 Dec 2026, same shape as the TechCan stepper FOC chip: design, verify,
harden on the Tiny Tapeout IHP SG13G2 template, die renders + gate-level activity film, video.

## Design (src/)
- `core.v` RV32IM, multicycle: fetch -> read rs1 -> read rs2 -> execute -> (memory | shift | mul/div).
  One register-file read port (memory latency hides the extra cycle), 31x32 flop register file,
  1-bit-per-clock shifter, M unit = one 34-bit adder, 1 bit per clock (MUL* 33 clocks, DIV/REM 35).
  ECALL/EBREAK/illegal -> halt (uo[7]). rdcycle/mcycle read a 32-bit cycle counter; other CSRs read 0.
- `qspi.v` master for the TT QSPI Pmod (mole99/qspi-pmod: W25Q128JV flash on uio[0], APS6404L PSRAM on uio[6],
  uio[7]; SD0/1/2/3 = uio[1]/[2]/[4]/[5], SCK uio[3]). SPI-mode commands, quad address/data: read 0xEB +
  6 wait clocks (flash: 2 mode + 4 dummy = PSRAM's 6 wait), write 0x38. SCK = clk/2. Boot: 0x50 then 0x31 0x02
  (volatile QE, no flash wear: the -IM flash ships with QE=0). Fetches keep CS low; a sequential fetch is just
  8 more nibbles (16 clocks). Streaming breaks at 1 KB boundaries (PSRAM page).
- `project.v` TT top: memory map flash 0x0000_0000, RAM A 0x0100_0000, RAM B 0x0200_0000, peripherals
  0x8000_0000 (+0 UART data/busy, +4 GPIO out, +8 GPIO in, +C UART divisor, reset 433 = 115200 @ 50 MHz).
  uo[4] UART TX (TT standard), uo[7] HALTED.

## Verification (test/)
- `model/iss.py` golden ISS (own code). `test/run_tests.py` runs every program on the ISS and on the chip sim
  (iverilog, memory models in `test/qspi_mem_model.v` that also check the protocol and QE), compares the
  per-instruction trace (pc, rd, value), UART bytes and a 512-byte RAM signature.
- Official riscv-tests rv32ui (41, minus fence_i/ma_data) + rv32um (8): 49/49 with our own env (test/env).
- Random programs (ALU, M ops, shifts, loads/stores incl. misaligned, flash loads, dropped flash stores,
  peripherals, branches, jal/jalr): 300 + 2000.
- Mutation check: SRA turned into SRL -> 19/20 random programs and rv32ui-sra fail.
- C demos built with zig cc (clang, rv32im, own crt0/linker, own __mulsi3 etc. for rv32i builds):
  hello 385 instr / 13,952 clk; primes 2,487 / 93,589; mandel 40x16x24 98,416 instr / 3,335,700 clk
  (67 ms at 50 MHz, ~33.9 clk/instr = 1.5 MIPS).

## What broke on the way
1. Testbench: the memory models sat on their own wire, not on the chip's pins -> flash saw command "zz".
2. The 'msb' comments ate the `sd_oe` assignment on the same line (sed) — caught on read-back, before any run.
3. C code read uninitialised registers (callee-saved spills of x8/x9/x18.. in main's prologue): X in the
   trace. Fix: crt0 zeroes x1..x31 (the register file has no reset, like real silicon).
4. RV32I only: Mandelbrot = 3,244,273 instructions (software multiply loop) ~ 90 M clocks in sim. Added the
   M extension: 98,416 instructions, 33x fewer.
5. zig's -march is not clang's: CPU features go in -mcpu=generic_rv32+m-a-c-d-f.

## Heat (4 Dec 2026, render/thermal_prep.py)
- OpenSTA (thermal_calib.tcl) on 20,000 dense gate-level clocks mid-Mandelbrot (typical corner, SPEF): 5.00 mW =
  internal 4.20 (flip-flops 3.65, clock cells 0.48, combinational 0.07) + switching 0.79 + leakage 0.003 mW.
  My own 1/2 C V^2 count from the SPEF wire caps + liberty pin caps: 0.81 mW switching (3 % off).
- Heat model (assumptions): CPU block mid 2 x 2 mm die, 0.25 mm Si, 25 um epoxy to the QFN pad, package 0.2 J/K,
  30 K/W. Hottest spot +41 mK above ambient after the 67 ms run (die 39.5 + package 1.7 mK).
- Trap: DEF wires have "RECT ( dx1 dy1 dx2 dy2 )" patches; read as points they drew 19,714 diagonal wires.
- Film carrier = Tiny Tapeout's own breakout-ihp-qfn (Apache-2.0) exported with kicad-cli -D KICAD9_3DMODEL_DIR=...
  (their QFN-64 model is not in KiCad 10's library; ours stands in, the lid fading to the die).
- The file server gave corrupted reads of good PNGs (frame 526, then others) on 4 Dec: compose and encode from a local copy
  (RV69_FILM_DIR) and verify every frame with PIL.

## Real die (4 Dec 2026)
- It was not: the scene had an invented 2 x 2 mm die and a tile-pattern texture. Tiny Tapeout's own config
  (tt-multiplexer cfg/ihp-sg13g2.yaml): IHP 25b/26b die 3.6 x 5.0 mm (25a/26a 5.4 x 6.45), 64 bond pads 70 um,
  16 per side (top/bottom pitch 184 um, sides 272 um), tile 202.08 x 154.98 um.
- The die is now Tiny Tapeout's render of the real TTIHP26b chip (tinytapeout-chip-renders, 1 um/px; no licence
  file in that repo: credited), with this CPU drawn into its emptiest 3x2 slot (most filler, x 2282..2919,
  y 2741..3054 px; it overlaps ~70 um of a neighbour), rendered with IHP's KLayout palette (render/die_texture_tt.py)
  and colour-matched to the metal-filled neighbours by brightness rank (render/match_fill.py; geometry untouched).
  Bond wires from the 64 real pad centres to the 16 leads a side. The CPU is not on that shuttle.
- Heat re-run on the real die: hottest spot +36.9 mK (was 41.1 on the invented 2 mm die).
- Film built locally (video_local/, render/board_film_local.sh): glow-only textures (GLOW_ONLY=1) over a static
  surface, both through a gamma 1.7 (the renders are drawn on white).

## Trace flicker (4 Dec 2026)
- Two causes, measured: (1) during the run each film frame's trace glow was one 64-clock sample of ~4,400 clocks,
  so data lines jumped (SD0: mean 0.091, max 0.54 a frame); now a rolling average over ~1/3 s (k = 10 frames),
  0.009 / 0.047; the slow-motion boot stays exact. (2) thin traces shimmered as the camera moved (1,216 pixels
  changing > 60 between frames 1300 and 1301): EEVEE 64 samples, pixel filter 1.8, near clip keyed to the camera
  distance (/400), glow copper 0.035 mm above the board copper: 57 pixels.
