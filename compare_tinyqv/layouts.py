"""TinyQV's manufactured IHP 25a layout next to this CPU's, same scale, coloured by block.
python layouts.py TQV.gds TQV.v CELLS.npz OUT_PREFIX     (needs gdstk, numpy, pillow)
Flip-flops are grouped by the name of the net they drive; every other cell takes the majority block of its 7 nearest
flip-flops (cells.py's method, as in the video): the shares are estimates at the block borders.
"""
import os, re, sys
import gdstk, numpy as np
from PIL import Image, ImageDraw, ImageFont
gds, net, cellsf, out = sys.argv[1:5]
FD = os.environ.get("FONT_DIR", "fonts/")  # folder holding SpaceGrotesk-wght.ttf
def F(s, b=False):
    f = ImageFont.truetype(FD + "SpaceGrotesk-wght.ttf", s); f.set_variation_by_axes([700 if b else 400]); return f
C = dict(reg=(255, 215, 70), ins=(240, 240, 240), alu=(90, 200, 255), mul=(255, 80, 80), ctl=(200, 120, 255), cnt=(120, 255, 120),
         qspi=(80, 255, 220), per=(255, 90, 200), ram=(255, 150, 50))
G = [("ram", "On-chip RAM (32 bytes)", r"i_latch_mem"), ("reg", "Registers (13 x 32 bits)", r"i_tinyqv\.cpu\.i_core\.i_registers"),
     ("cnt", "Counters, timer", r"(i_tinyqv\.cpu\.i_core\.(i_cycles|i_instrret|cycle_count|time_hi)|i_time|mhz_clk)"),
     ("mul", "Multiplier", r"i_tinyqv\.cpu\.i_core\.multiplier"), ("qspi", "QSPI memory bus", r"i_tinyqv\.mem"),
     ("ins", "Instruction buffer, decode", r"i_tinyqv\.cpu\.(instr|imm|alu_op|is_|rs|rd|mem_op|additional|pc|return)"),
     ("per", "Peripherals (UARTs, SPI, PWM, gamepad, GPIO)", r"(i_uart|i_debug_uart|i_spi|i_pwm|i_game|controller|gpio|debug|ui_in)"),
     ("alu", "CPU core (ALU, shifter, interrupts)", r".")]
SKIP = ("fill", "decap", "tie", "antenna")
v = open(net).read(); q = {}
for typ, inst, body in re.findall(r"^\s*(sg13g2_\w+)\s+(\\?\S+)\s*\((.*?)\);", v, re.S | re.M):
    m = re.search(r"\.Q\(\s*\\?([^\s()]+)", body)
    if "dfrb" in typ: q[inst.lstrip("\\")] = m.group(1) if m else ""
top = gdstk.read_gds(gds).top_level()[0]
X = []; kind = []
for r in top.references:
    n = r.cell.name
    if not n.startswith("sg13g2_") or any(s in n for s in SKIP): continue
    b = next(p for p in r.cell.polygons if (p.layer, p.datatype) == (189, 4)).points.copy()
    if r.x_reflection: b[:, 1] *= -1
    c, s = round(np.cos(r.rotation)), round(np.sin(r.rotation)); b = np.stack([c * b[:, 0] - s * b[:, 1], s * b[:, 0] + c * b[:, 1]], 1) + r.origin
    X.append((*b.min(0), *b.max(0))); g = -1
    if "dfrb" in n:
        name = next((p[2].rstrip(b"\0").decode() for p in r.properties if p[0] == "S_GDS_PROPERTY"), ""); nm = q.get(name.lstrip("\\"), "")
        g = next(i for i, (_, _, rx) in enumerate(G) if re.match(rx, nm or "zz"))
    kind.append(g)
X = np.array(X); kind = np.array(kind); ff = kind >= 0; mid = np.stack([(X[:, 0] + X[:, 2]) / 2, (X[:, 1] + X[:, 3]) / 2], 1); nff = [int((kind == i).sum()) for i in range(len(G))]
fi = np.where(ff)[0]
for i in np.where(~ff)[0]: kind[i] = np.bincount(kind[fi[np.argpartition(((mid[fi] - mid[i]) ** 2).sum(1), 7)[:7]]]).argmax()
area = (X[:, 2] - X[:, 0]) * (X[:, 3] - X[:, 1]); share = [100 * area[kind == i].sum() / area.sum() for i in range(len(G))]
M = np.load(cellsf); MX = np.stack([M["x"], M["y"], M["x"] + M["w"], M["y"] + M["h"]], 1); mk = M["group"]; ma = M["w"] * M["h"]
MG = [("reg", "Registers (31 x 32 bits)"), ("ins", "PC, instruction"), ("alu", "ALU operands"), ("mul", "Multiply / divide"), ("ctl", "Control"), ("cnt", "Cycle counter"), ("qspi", "QSPI memory bus"), ("per", "UART, GPIO")]
ms = [100 * ma[mk == i].sum() / ma.sum() for i in range(8)]
W, H = 636.96, 313.74; S = 2.4; pw, ph = int(W * S), int(H * S); LW = 560
img = Image.new("RGB", (pw + LW + 90, 2 * ph + 250), (12, 8, 9)); d = ImageDraw.Draw(img)
def panel(y, title, sub, cells, k, cols, rows):
    d.text((30, y), title, font=F(38, True), fill="white"); d.text((30, y + 46), sub, font=F(24), fill=(170, 160, 160)); y += 88
    d.rectangle((28, y - 2, 32 + pw, y + ph + 2), outline=(90, 80, 80), width=2)
    for (a, b, c, e), g in zip(cells, k): d.rectangle((30 + a * S + .4, y + ph - e * S + .4, 30 + c * S - .8, y + ph - b * S - .8), fill=cols[g])
    for i, (c, t, p) in enumerate(sorted(rows, key=lambda r: -r[2])):
        yy = y + 14 + i * 74; d.rounded_rectangle((pw + 62, yy + 6, pw + 92, yy + 36), 6, fill=c); d.text((pw + 108, yy), f"{p:.0f} %" if p >= 1 else "< 1 %", font=F(30, True), fill="white")
        d.text((pw + 108, yy + 36), t, font=F(22), fill=(190, 180, 180))
panel(20, "TinyQV (Michael Bell)", f"as made on Tiny Tapeout IHP 25a  ·  637 x 314 µm  ·  {len(X):,} cells", X, kind, [C[g[0]] for g in G], [(C[g[0]], g[1], p) for g, p in zip(G, share)])
panel(20 + ph + 120, "Yours (RV32IM)", f"simulated, not made  ·  637 x 314 µm  ·  {len(MX):,} cells", MX, mk, [C[g[0]] for g in MG], [(C[g[0]], g[1], p) for g, p in zip(MG, ms)])
img.save(out + "_blocks.png"); print(img.size, "flops per block", dict(zip([g[0] for g in G], nff)), "share", {g[0]: round(p, 1) for g, p in zip(G, share)}); print("mine", {g[0]: round(p, 1) for g, p in zip(MG, ms)})
