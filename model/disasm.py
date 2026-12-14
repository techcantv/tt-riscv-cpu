"""Tiny RV32IM disassembler (ABI register names) for the video HUD."""
ABI = ["zero", "ra", "sp", "gp", "tp", "t0", "t1", "t2", "s0", "s1"] + [f"a{i}" for i in range(8)] + \
      [f"s{i}" for i in range(2, 12)] + ["t3", "t4", "t5", "t6"]


def sx(v, b):
    v &= (1 << b) - 1
    return v - (1 << b) if v >> (b - 1) else v


def dis(ins, pc=0):
    op = ins & 0x7F; rd = ABI[(ins >> 7) & 31]; f3 = (ins >> 12) & 7
    r1 = ABI[(ins >> 15) & 31]; r2 = ABI[(ins >> 20) & 31]; f7 = ins >> 25
    ii = sx(ins >> 20, 12)
    if op == 0x37: return f"lui   {rd}, 0x{ins >> 12:x}"
    if op == 0x17: return f"auipc {rd}, 0x{ins >> 12:x}"
    if op == 0x6F:
        j = sx((((ins >> 31) & 1) << 20) | (((ins >> 12) & 255) << 12) | (((ins >> 20) & 1) << 11) | (((ins >> 21) & 1023) << 1), 21)
        return f"jal   {rd}, 0x{(pc + j) & 0xFFFFFFFF:x}" if rd != "zero" else f"j     0x{(pc + j) & 0xFFFFFFFF:x}"
    if op == 0x67: return "ret" if (rd, r1, ii) == ("zero", "ra", 0) else f"jalr  {rd}, {ii}({r1})"
    if op == 0x63:
        b = sx((((ins >> 31) & 1) << 12) | (((ins >> 7) & 1) << 11) | (((ins >> 25) & 63) << 5) | (((ins >> 8) & 15) << 1), 13)
        n = {0: "beq", 1: "bne", 4: "blt", 5: "bge", 6: "bltu", 7: "bgeu"}.get(f3, "b?")
        return f"{n:5s} {r1}, {r2}, 0x{(pc + b) & 0xFFFFFFFF:x}"
    if op == 0x03:
        n = {0: "lb", 1: "lh", 2: "lw", 4: "lbu", 5: "lhu"}.get(f3, "l?")
        return f"{n:5s} {rd}, {ii}({r1})"
    if op == 0x23:
        s = sx(((ins >> 25) << 5) | ((ins >> 7) & 31), 12)
        return f"{['sb', 'sh', 'sw'][f3] if f3 < 3 else 's?':5s} {r2}, {s}({r1})"
    if op == 0x13:
        if f3 == 0 and r1 == "zero": return f"li    {rd}, {ii}"
        if f3 == 0 and ii == 0: return f"mv    {rd}, {r1}"
        if f3 in (1, 5):
            n = "slli" if f3 == 1 else ("srai" if (ins >> 30) & 1 else "srli")
            return f"{n:5s} {rd}, {r1}, {(ins >> 20) & 31}"
        n = {0: "addi", 2: "slti", 3: "sltiu", 4: "xori", 6: "ori", 7: "andi"}[f3]
        return f"{n:5s} {rd}, {r1}, {ii}"
    if op == 0x33:
        if f7 == 1:
            n = ["mul", "mulh", "mulhsu", "mulhu", "div", "divu", "rem", "remu"][f3]
        else:
            n = ["sub" if f7 == 32 else "add", "sll", "slt", "sltu", "xor", "sra" if f7 == 32 else "srl", "or", "and"][f3]
        return f"{n:5s} {rd}, {r1}, {r2}"
    if op == 0x0F: return "fence"
    if op == 0x73:
        if f3 == 0: return "ebreak" if ins >> 20 else "ecall"
        return f"csrr  {rd}, {'cycle' if (ins >> 20) == 0xC00 else hex(ins >> 20)}"
    return f".word 0x{ins:08x}"


if __name__ == "__main__":
    import sys
    data = open(sys.argv[1], "rb").read()
    for a in range(0, min(len(data), int(sys.argv[2]) if len(sys.argv) > 2 else 400), 4):
        w = int.from_bytes(data[a:a + 4], "little")
        print(f"{a:08x}: {w:08x}  {dis(w, a)}")
