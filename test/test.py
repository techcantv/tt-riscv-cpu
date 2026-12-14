# SPDX-License-Identifier: Apache-2.0
# Boots the CPU from the flash model, runs hello.c, decodes the UART on uo[4] and checks the text + halt pin.
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, RisingEdge, FallingEdge

UDIV = 3          # hello_tb.hex is built with -DUDIV=3: 4 clocks per bit
EXPECT = "Hello from a RISC-V CPU on Tiny Tapeout!\n"

@cocotb.test()
async def test_hello(dut):
    cocotb.start_soon(Clock(dut.clk, 20, unit="ns").start())
    dut.ena.value = 1
    dut.ui_in.value = 0xA5
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 10)
    dut.rst_n.value = 1
    text = ""
    bit = UDIV + 1
    for _ in range(len(EXPECT)):
        while int(dut.uo_out.value) >> 4 & 1:
            await RisingEdge(dut.clk)
        await ClockCycles(dut.clk, bit + bit // 2)
        ch = 0
        for i in range(8):
            ch |= (int(dut.uo_out.value) >> 4 & 1) << i
            await ClockCycles(dut.clk, bit)
        text += chr(ch)
        dut._log.info(f"UART: {text!r}")
    assert text == EXPECT
    for _ in range(5000):
        await RisingEdge(dut.clk)
        if int(dut.uo_out.value) >> 7 & 1:
            break
    assert int(dut.uo_out.value) >> 7 & 1, "CPU did not halt after main() returned"
    # main copies GPIO_IN to GPIO_OUT before returning: uo[3:0] = ui[3:0]
    assert int(dut.uo_out.value) & 0x0F == 0x5
