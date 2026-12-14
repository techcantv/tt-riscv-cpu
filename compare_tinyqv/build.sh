R=$(cd "$(dirname "$0")/.." && pwd); Z="$R/.venv/bin/python -m ziglang"; S=$R/sw
C="-ffreestanding -nostdlib -fno-builtin -I. -T $S/link.ld -mno-relax -g0 -w"
for p in mandel primes sort; do for o in Os O2; do
 $Z cc -target riscv32-freestanding-none -mcpu=generic_rv32+m-a-c-d-f -$o $C $S/crt0.S $S/rt.c $p.c -o mine_${p}_$o.elf
 $Z cc -target riscv32-freestanding-none -mcpu=generic_rv32+e+c+zca+zcb+zicond-m-a-d-f -mabi=ilp32e -$o $C -DTINYQV crtq.S rtq.c $p.c -o tqv_${p}_$o.elf
 $Z cc -target riscv32-freestanding-none -mcpu=generic_rv32+e+c+zca+zcb+zicond-m-a-d-f -mabi=ilp32e -$o $C -DTINYQV -DINLINE_MUL crtq.S rtq.c $p.c -o tqv_${p}_${o}_inl.elf
done; done
for e in *.elf; do b=${e%.elf}; $Z objcopy -O binary $e $b.bin; python3 -c "
d=open('$b.bin','rb').read(); open('$b.hex','w').write('\n'.join('%02x'%b for b in d)+'\n'); print('$b',len(d),'bytes')"; done
