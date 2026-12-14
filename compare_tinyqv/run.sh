export PATH=${EDA:?set EDA}/bin:$PATH; cd /tmp/tqv/bench; mkdir -p res; rm -f res/*
j() { for r in 1 2; do echo "$1|$2|$r"; done; }
{ for p in mandel primes sort; do for o in Os O2; do j m mine_${p}_$o; j q tqv_${p}_$o; j q tqv_${p}_${o}_inl; done; done; } | xargs -P 8 -I{} bash -c 'IFS="|" read k n r <<< "{}"; if [ $k = m ]; then timeout 3000 vvp -n m.vvp +prog=$n.hex +uartdiv=15 +maxcyc=20000000; else timeout 3000 vvp -n q.vvp +prog=$n.hex +lat=2; fi > res/$n.$r.txt 2>&1'
for f in res/*.1.txt; do b=${f%.1.txt}; printf "%-26s %s | %s\n" $(basename $b) "$(grep -a CLOCKS $f)" "$(grep -a CLOCKS $b.2.txt)"; done; echo ALLDONE
