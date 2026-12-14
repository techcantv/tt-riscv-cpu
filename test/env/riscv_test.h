// Minimal riscv-tests environment for the TechCan RV32I chip (bare metal, no traps).
// Pass: word 1 at 0x01010000; fail: (TESTNUM << 8) | 0xF. Then EBREAK halts the core.
#pragma once
#define RVTEST_RV32U .macro init; .endm
#define RVTEST_RV64U RVTEST_RV32U
#define TESTNUM gp
#define RVTEST_CODE_BEGIN .section .text.start; .globl _start; _start: \
    la a0, _data_lma; la a1, _data_start; la a2, _data_end; \
1001: bgeu a1, a2, 1002f; lw t0, 0(a0); sw t0, 0(a1); addi a0, a0, 4; addi a1, a1, 4; j 1001b; 1002: \
    li TESTNUM, 0;
#define RVTEST_CODE_END
#define RVTEST_PASS li t0, 0x01010000; li t1, 1; sw t1, 0(t0); ebreak;
#define RVTEST_FAIL li t0, 0x01010000; slli t1, TESTNUM, 8; ori t1, t1, 0xF; sw t1, 0(t0); ebreak;
#define RVTEST_DATA_BEGIN .data; .align 4;
#define RVTEST_DATA_END
