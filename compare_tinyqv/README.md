# This CPU vs TinyQV (Michael Bell), 8 Dec 2026
TinyQV source: github.com/MichaelBell/tt10-tinyQV commit f2a2edf (the one on Tiny Tapeout IHP 25a, 3x2 tiles). RTL simulation of both
(Icarus), same C programs, zig cc; clocks between the first and last UART byte, each run twice with the same result, outputs checked
(same Mandelbrot picture, 109 primes, sorted). TinyQV at read latency 2. Times at the target clocks (64 / 50 MHz), not measured on chips.

| program | TinyQV clocks | ms @ 64 MHz | this CPU clocks | ms @ 50 MHz |
|---|---|---|---|---|
| Mandelbrot, plain C (-Os) | 13,487,968 | 210.7 | 3,328,351 | 66.6 |
| same, multiply inlined | 6,534,168 | 102.1 | 3,328,351 | 66.6 |
| Mandelbrot tuned (no division, 32x16 multiplies) | 2,374,824 | 37.1 | 3,140,388 | 62.8 |
| primes < 600 (divisions; best of -Os/-O2) | 13,469,824 | 210.5 | 620,773 | 12.4 |
| sort 64 words in PSRAM (best of -Os/-O2) | 297,944 | 4.7 | 461,177 | 9.2 |

Yosys on sg13g2 (same script, no place and route): TinyQV with its peripherals 126,447 um2, this CPU 130,112 um2.
build.sh / run.sh expect this folder at /tmp/tqv/bench and the TinyQV clone at /tmp/tqv/tt10 (mandelt.c is built by hand, same flags).

Layouts side by side: layouts.py (TinyQV's GDS, netlist and metrics from github.com/TinyTapeout/tinytapeout-ihp-25a,
projects/tt_um_MichaelBell_tinyQV, Apache-2.0). TinyQV: registers 21 % of the cell
area (13 x 32 bits), 32 bytes of on-chip RAM 19 %; this CPU: registers 63 %. TinyQV's timing there: +0.97 ns typical, -1.13 ns slow
corner, at a 12.5 ns constraint (64 MHz needs 15.6 ns). The benchmarks above do not use TinyQV's on-chip RAM.
