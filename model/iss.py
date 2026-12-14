"""Golden RV32I instruction-set simulator for the TechCan RV32I Tiny Tapeout CPU.

Memory map (same decode as the RTL):
  addr[31] = 1            peripherals: +0 UART data/status, +4 GPIO out, +8 GPIO in, +C UART divisor
  addr[25:24] = 00        QSPI flash  (CS0, read only; stores are dropped)
  addr[25:24] = 01        PSRAM A     (CS1)
  addr[25:24] = 10 / 11   PSRAM B     (CS2)
Only addr[23:0] reach a memory chip. Misaligned loads/stores are legal (the bus is byte serial).
ECALL / EBREAK / illegal opcodes halt. CSR instructions read the cycle counter for csr 0xC00/0xB00, 0 otherwise.
"""
import struct, sys

M32 = 0xFFFFFFFF

def sx(v, bits):
    v &= (1 << bits) - 1
    return v - (1 << bits) if v >> (bits - 1) else v

class ISS:
    def __init__(self, flash=b"", gpio_in=0):
        self.mem = [bytearray(1 << 24), bytearray(1 << 24), bytearray(1 << 24)]
        self.mem[0][:len(flash)] = flash
        self.x = [0] * 32
        self.pc = 0
        self.halted = False
        self.uart = bytearray()
        self.gpio_out = 0
        self.gpio_in = gpio_in
        self.uart_div = 433
        self.instret = 0
        self.cycle = 0          # filled in by a caller that knows timing; ISS counts instret only
        self.cycle_oracle = None  # f(instret) -> cycle value the chip read (lockstep compare)
        self.trace = None       # list of (pc, rd, value) per retired instruction when enabled

    def chip(self, a):
        s = (a >> 24) & 3
        return 0 if s == 0 else 1 if s == 1 else 2

    def load(self, a, n):
        if a >> 31:
            r = (a >> 2) & 3
            v = [0, self.gpio_out, self.gpio_in, self.uart_div][r]   # UART never busy in the ISS
            return v
        m = self.mem[self.chip(a)]
        return int.from_bytes(bytes(m[(a + i) & 0xFFFFFF] for i in range(n)), "little")

    def store(self, a, n, v):
        if a >> 31:
            r = (a >> 2) & 3
            if r == 0: self.uart.append(v & 0xFF)
            elif r == 1: self.gpio_out = v & 0xFF
            elif r == 3: self.uart_div = v & 0xFFF
            return
        c = self.chip(a)
        if c == 0: return
        for i in range(n):
            self.mem[c][(a + i) & 0xFFFFFF] = (v >> (8 * i)) & 0xFF

    def step(self):
        if self.halted: return
        ins = self.load(self.pc, 4)
        op = ins & 0x7F; rd = (ins >> 7) & 31; f3 = (ins >> 12) & 7
        rs1 = (ins >> 15) & 31; rs2 = (ins >> 20) & 31; f7 = ins >> 25
        a = self.x[rs1]; b = self.x[rs2]
        ii = sx(ins >> 20, 12)
        si = sx(((ins >> 25) << 5) | ((ins >> 7) & 31), 12)
        bi = sx((((ins >> 31) & 1) << 12) | (((ins >> 7) & 1) << 11) | (((ins >> 25) & 63) << 5) | (((ins >> 8) & 15) << 1), 13)
        ui = ins & 0xFFFFF000
        ji = sx((((ins >> 31) & 1) << 20) | (((ins >> 12) & 255) << 12) | (((ins >> 20) & 1) << 11) | (((ins >> 21) & 1023) << 1), 21)
        npc = (self.pc + 4) & M32
        w = None
        if op == 0x37: w = ui
        elif op == 0x17: w = (self.pc + ui) & M32
        elif op == 0x6F: w = npc; npc = (self.pc + ji) & M32
        elif op == 0x67: w = npc; npc = (a + ii) & M32 & ~1
        elif op == 0x63:
            sa, sb = sx(a, 32), sx(b, 32)
            t = {0: a == b, 1: a != b, 4: sa < sb, 5: sa >= sb, 6: a < b, 7: a >= b}.get(f3)
            if t is None: self.halted = True; return
            if t: npc = (self.pc + bi) & M32
        elif op == 0x03:
            ad = (a + ii) & M32
            if f3 == 0: w = sx(self.load(ad, 1), 8) & M32
            elif f3 == 1: w = sx(self.load(ad, 2), 16) & M32
            elif f3 == 2: w = self.load(ad, 4)
            elif f3 == 4: w = self.load(ad, 1) & 0xFF
            elif f3 == 5: w = self.load(ad, 2) & 0xFFFF
            else: self.halted = True; return
        elif op == 0x23:
            ad = (a + si) & M32
            if f3 > 2: self.halted = True; return
            self.store(ad, 1 << f3, b)
        elif op == 0x33 and f7 == 1:                            # M extension
            sa, sb = sx(a, 32), sx(b, 32)
            if f3 == 0: w = a * b
            elif f3 == 1: w = (sa * sb) >> 32
            elif f3 == 2: w = (sa * b) >> 32
            elif f3 == 3: w = (a * b) >> 32
            elif f3 == 4: w = M32 if b == 0 else (sa if (sa == -2**31 and sb == -1) else int(abs(sa) // abs(sb)) * (1 if (sa < 0) == (sb < 0) else -1))
            elif f3 == 5: w = M32 if b == 0 else a // b
            elif f3 == 6: w = a if b == 0 else (0 if (sa == -2**31 and sb == -1) else (abs(sa) % abs(sb)) * (-1 if sa < 0 else 1))
            else: w = a if b == 0 else a % b
            w &= M32
        elif op in (0x13, 0x33):
            imm = op == 0x13
            o2 = ii & M32 if imm else b
            sh = o2 & 31
            if f3 == 0: w = (a - o2) if (not imm and f7 == 0x20) else (a + o2)
            elif f3 == 1: w = a << sh
            elif f3 == 2: w = int(sx(a, 32) < sx(o2, 32))
            elif f3 == 3: w = int(a < o2)
            elif f3 == 4: w = a ^ o2
            elif f3 == 5: w = (sx(a, 32) >> sh) if (ins >> 30) & 1 else (a >> sh)
            elif f3 == 6: w = a | o2
            else: w = a & o2
            w &= M32
        elif op == 0x0F: pass                                   # FENCE: nop
        elif op == 0x73:
            if f3 == 0: self.halted = True; return             # ECALL / EBREAK
            csr = ins >> 20
            w = (self.cycle_oracle(self.instret) if self.cycle_oracle else self.cycle) & M32 if csr in (0xC00, 0xB00) else 0
        else:
            self.halted = True; return
        if w is not None and rd: self.x[rd] = w & M32
        if self.trace is not None:
            self.trace.append((self.pc, rd if (w is not None and rd) else 0, (w & M32) if (w is not None and rd) else None))
        self.pc = npc
        self.instret += 1

    def run(self, max_steps=10_000_000):
        while not self.halted and self.instret < max_steps:
            self.step()
        return self

if __name__ == "__main__":
    s = ISS(open(sys.argv[1], "rb").read()).run(int(sys.argv[2]) if len(sys.argv) > 2 else 10_000_000)
    sys.stdout.write(s.uart.decode(errors="replace"))
    print(f"\n[iss] halted={s.halted} instret={s.instret} pc={s.pc:08x}")
