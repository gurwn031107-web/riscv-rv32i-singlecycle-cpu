#!/bin/sh
# Verilator로 테스트벤치 실행
# 사용법: ./sim/run_verilator.sh [tb_rom | tb_u_type | tb_jump]   (생략하면 3개 모두)
cd "$(dirname "$0")/.." || exit 1
TBS=${1:-"tb_rom tb_u_type tb_jump"}
for TB in $TBS; do
    echo "== $TB"
    mkdir -p "build/$TB"
    verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style \
        --top-module "$TB" -Irtl --Mdir "build/$TB" \
        rtl/pkg/rv32i_pkg.sv rtl/*.sv "tb/$TB.sv" > "build_$TB.log" 2>&1 \
        || { echo "build failed: build_$TB.log"; exit 1; }
    "./build/$TB/V$TB" || exit 1
    rm -f "build_$TB.log"
done
