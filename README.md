# RV32I Single Cycle CPU

SystemVerilog로 설계한 RISC-V RV32I 싱글사이클 CPU입니다.
한 클럭 안에 명령어 인출, 해석, 실행, 메모리 접근, 레지스터 쓰기를 모두 끝내는 구조이고, RV32I 기본 명령어 중 37개(R / I / Load / Store / Branch / U / J)를 지원합니다.
이 CPU를 멀티사이클로 바꾸고 APB 주변장치를 붙인 다음 단계는 [RV32I Multi-Cycle CPU + UVM](https://github.com/gurwn031107-web/proj_rv32i_multi_cycle_cpu) 팀 프로젝트로 이어졌습니다.

| 항목 | 내용 |
|---|---|
| 구분 | 수업 개인 실습 (RTL 설계, 테스트벤치 작성) |
| 언어 / 도구 | SystemVerilog, Vivado, Verilator 5.020 |
| 지원 명령어 | 37개: R 10, I 9, Load 5, Store 3, Branch 6, U 2, J 2 (FENCE, ECALL, EBREAK 제외) |
| 메모리 | 명령어 ROM 16워드, 데이터 메모리 128워드(512B), 바이트 단위 주소 |
| 검증 | 테스트벤치 3개(프로그램 실행, U 타입 / 분기, JAL / JALR 경계값) 모두 PASS |

## 구조

![RV32I Single Cycle CPU 스케매틱](docs/rv32i_single_cycle_schematic.png)

- Control Unit이 명령어의 opcode, funct3, funct7을 보고 레지스터 쓰기(`rf_we`), 분기(`branch`), 점프(`JAL`, `JALR`), ALU 입력 선택(`alusrc_sel`), ALU 동작(`alu_control`), 쓰기 데이터 선택(`rf_srcsel`), 메모리 쓰기(`dwe`, `itype`) 신호를 만듭니다.
- ALU 두 번째 입력은 `alusrc_sel`로 RS2와 즉시값 중에서 고르고, 분기 비교 결과는 `b_taken`으로 나옵니다.
- 다음 PC는 평소에는 PC + 4이고, `JAL`, `JALR`이거나 `branch`와 `b_taken`이 모두 1이면 점프 주소로 바뀝니다. 점프 주소는 `JALR`일 때 RS1 + imm, 아닐 때 PC + imm입니다.
- 레지스터에 쓰는 값(`rf_srcsel`): 0 ALU 결과, 1 메모리 읽기 값, 2 LUI(imm), 3 AUIPC(PC + imm), 4 JAL / JALR(PC + 4)

| 모듈 | 파일 | 하는 일 |
|---|---|---|
| `rv32i_top` | `rv32i_cpu.sv` | CPU, 명령어 ROM, 데이터 메모리 연결 |
| `rv32i_cpu` | `rv32i_cpu.sv` | Control Unit과 Datapath 연결 |
| `control_unit` | `control_unit.sv` | opcode, funct3, funct7로 제어 신호 생성 |
| `datapath` | `datapath.sv` | 레지스터 파일, ALU, 즉시값 확장, PC, MUX 2개(ALU 입력, 레지스터 쓰기 값) |
| `data_mem` | `data_memory.sv` | 바이트 / 하프워드 / 워드 쓰기, 부호 / 무부호 읽기 |
| `instruction_rom` | `instruction_rom.sv` | 테스트 프로그램 (LUI, AUIPC, 함수 호출 / 복귀, SW / LW, 분기) |
| `rv32i_pkg` | `pkg/rv32i_pkg.sv`, `define.svh` | opcode, ALU 연산, 명령어 이름을 enum으로 정의 |

## 명령어별 제어 신호

| 타입 | opcode | rf_we | alusrc_sel | alu_control | rf_srcsel | dwe | 기타 |
|---|---|---|---|---|---|---|---|
| R | `0110011` | 1 | 0 (RS2) | {funct7[5], funct3} | 0 ALU | 0 | |
| I (연산) | `0010011` | 1 | 1 (imm) | {0, funct3}, 시프트(funct3 = 101)만 {funct7[5], funct3} | 0 ALU | 0 | |
| Load | `0000011` | 1 | 1 (imm) | ADD (주소 계산) | 1 메모리 | 0 | itype = funct3 |
| Store | `0100011` | 0 | 1 (imm) | ADD (주소 계산) | - | 1 | itype = funct3 |
| Branch | `1100011` | 0 | 0 (RS2) | {0, funct3} | - | 0 | branch = 1 |
| LUI | `0110111` | 1 | - | - | 2 imm | 0 | |
| AUIPC | `0010111` | 1 | - | - | 3 PC + imm | 0 | |
| JAL | `1101111` | 1 | - | - | 4 PC + 4 | 0 | jal = 1 |
| JALR | `1100111` | 1 | - | - | 4 PC + 4 | 0 | jalr = 1 (funct3 = 000일 때만) |

### ALU 연산 (`alu_control` = {funct7[5], funct3})

| 값 | 연산 | 값 | 연산 |
|---|---|---|---|
| `0000` | ADD | `0101` | SRL |
| `1000` | SUB | `1101` | SRA (산술 시프트) |
| `0001` | SLL | `0110` | OR |
| `0010` | SLT (부호 비교) | `0111` | AND |
| `0011` | SLTU (무부호 비교) | `0100` | XOR |

분기는 같은 ALU 안에서 따로 `b_taken`을 만듭니다. BEQ, BNE, BLT, BGE는 부호 있는 비교, BLTU, BGEU는 부호 없는 비교입니다.

### 즉시값 확장

| 타입 | 비트 구성 (sext = 부호 확장) |
|---|---|
| I / Load / JALR | sext(inst[31:20]) |
| S | sext({inst[31:25], inst[11:7]}) |
| B | sext({inst[31], inst[7], inst[30:25], inst[11:8], 0}) |
| U | {inst[31:12], 12'b0} |
| J | sext({inst[31], inst[19:12], inst[20], inst[30:21], 0}) |

B, J 타입은 명령어 안에 즉시값 비트가 흩어져 있고 최하위 비트가 항상 0이라, 비트를 다시 모은 뒤 0을 붙여 2바이트 단위 오프셋을 만듭니다.

## 설계하면서 신경 쓴 부분

1. **ALU 제어 신호를 4비트 하나로 통일**
   R 타입과 I 타입 연산이 같은 funct3를 쓰는 점을 이용해 `alu_control = {funct7[5], funct3}`로 만들었습니다. 다만 I 타입에서 inst[30]은 즉시값의 일부라서, ADDI의 즉시값 비트가 SUB로 잘못 해석되지 않도록 시프트 명령(funct3 = 101, SRLI / SRAI 구분)일 때만 inst[30]을 보고 나머지는 0으로 고정했습니다.

2. **PC 덧셈기 하나를 여러 명령이 같이 사용**
   분기, JAL, AUIPC는 PC + imm, JALR은 RS1 + imm이 필요합니다. 덧셈기 앞에 `JALR`로 고르는 MUX(PC / RS1)를 하나 두고, 그 결과를 다음 PC와 AUIPC 쓰기 값에 같이 썼습니다. JALR 목적지는 RISC-V 규칙대로 최하위 비트를 0으로 만듭니다.

3. **레지스터 파일: 비동기 읽기, 동기 쓰기, x0 고정**
   싱글사이클에서는 한 클럭 안에 읽고 결과를 써야 해서, 읽기는 조합 회로로, 쓰기는 클럭 상승 에지에 했습니다. 그래서 `jalr x6, 0(x6)`처럼 rd와 rs1이 같아도 에지 전에 이전 값을 읽고 에지에 복귀 주소를 씁니다. x0은 배열에서 아예 빼고(x1 ~ x31), 읽으면 0, 쓰기는 무시합니다.

4. **데이터 메모리의 바이트 / 하프워드 처리**
   메모리는 32비트 워드 배열이고, 주소의 상위 비트(daddr[31:2])로 워드를, 하위 2비트(daddr[1:0])로 그 안의 바이트 위치를 고릅니다. SB / SH는 해당 바이트만 바꾸고, LB / LH는 부호 확장, LBU / LHU는 0으로 확장합니다. Control Unit은 Load / Store의 funct3를 그대로 `itype`으로 넘깁니다.

5. **디버깅을 쉽게 하기 위한 처리**
   opcode와 명령어 이름을 enum으로 정의해서 파형에서 숫자 대신 `OP_RTYPE`, `R_ADD`처럼 보이게 했습니다. 시뮬레이션에서는 리셋 때 xi 레지스터에 i를 넣어서(x5 = 5) 테스트 기대값을 바로 계산할 수 있게 했습니다.

## 검증

### 테스트벤치

| 테스트벤치 | 방식 | 확인 내용 |
|---|---|---|
| `tb_rom` | ROM 프로그램 실행 | 14클럭 동안 PC가 기대한 순서로 바뀌는지 매 클럭 비교, 끝난 뒤 레지스터와 메모리 값 7개 확인 |
| `tb_u_type` | 명령어를 하나씩 직접 넣음 | LUI / AUIPC(즉시값 0, 음수, 최상위 비트 1), x0에 쓰기 무시, 앞 결과를 쓰는 ADDI / ADD, LW 쓰기, 분기(앞으로 / 안 함 / 뒤로) |
| `tb_jump` | 명령어를 하나씩 직접 넣음 | JAL 호출 / 뒤로 점프 / 링크 없는 점프, JALR 복귀, rd = rs1, 음수 오프셋, 최하위 비트 0 처리, J 즉시값 최대 / 최소, 잘못된 funct3의 JALR 무시 |

기대값과 다르면 `$fatal`로 바로 멈추고 어느 명령어에서 틀렸는지 출력하며, 모두 맞으면 `PASS`를 출력합니다.

### 테스트 프로그램 실행 순서 (`tb_rom`)

| PC | 명령어 | 결과 |
|---|---|---|
| 0 | `lui x10, 0x12345` | x10 = 0x12345000 |
| 4 | `auipc x11, 0x12345` | x11 = 0x12345004 |
| 8 | `jal x1, +16` | 24로 점프, x1 = 12 (복귀 주소) |
| 24 | `addi x13, x0, 7` | x13 = 7 |
| 28 | `jalr x0, 0(x1)` | 12로 복귀 |
| 12 | `addi x12, x0, 1` | x12 = 1 (복귀 확인) |
| 16 | `jal x0, +20` | 36으로 점프 |
| 36 | `sw x13, 0(x0)` | mem[0] = 7 |
| 40 | `lw x14, 0(x0)` | x14 = 7 |
| 44 | `beq x13, x14, +8` | 같으므로 52로 점프 (48 건너뜀) |
| 52 | `addi x15, x0, 1` | x15 = 1 (분기 확인) |
| 56 | `jal x0, 0` | 제자리 반복 (종료) |

### 결과

```
$ ./sim/run_verilator.sh
== tb_rom
PASS: ROM + CPU + data memory, U-type, call/return, branch
== tb_u_type
PASS: U-type, ADD/ADDI/LW and branch regression
== tb_jump
PASS: JAL/JALR call/return, signed offsets, rd=rs1, x0, bit0, immediate boundaries
```

## 한계와 다음 단계

- 싱글사이클이라 가장 긴 경로(Load: ROM 읽기, 레지스터 읽기, ALU 주소 계산, 메모리 읽기, 레지스터 쓰기)가 한 클럭 안에 끝나야 하고, 클럭 속도가 이 경로로 정해집니다. 그래서 다음 단계에서 명령어를 FETCH, DECODE, EXECUTE, MEM, WB 단계로 나눈 멀티사이클 구조로 바꿨습니다.
- FENCE, ECALL, EBREAK, CSR 명령어와 정렬되지 않은 주소에 대한 예외 처리는 구현하지 않았습니다.
- 명령어 ROM과 데이터 메모리는 시뮬레이션용 배열입니다. 보드에 올리려면 BRAM으로 바꾸고 프로그램을 파일에서 읽도록 해야 합니다.

## 폴더 구조

```
rtl/
├── pkg/rv32i_pkg.sv      # opcode enum, define.svh 포함
├── define.svh            # ALU 연산, 분기, Load / Store, U / J 명령어 인코딩
├── rv32i_cpu.sv          # rv32i_top, rv32i_cpu
├── control_unit.sv
├── datapath.sv           # reg_file, alu, imm_extend, program_counter, mux
├── data_memory.sv
└── instruction_rom.sv
tb/
├── tb_rom.sv
├── tb_u_type.sv
└── tb_jump.sv
sim/run_verilator.sh      # Verilator로 테스트벤치 실행
docs/                     # 스케매틱
```

## 실행

**Vivado**: 새 프로젝트에 `rtl/` 아래 파일(패키지 `rtl/pkg/rv32i_pkg.sv` 포함)과 `tb/` 파일 하나를 추가하고 Behavioral Simulation을 실행합니다.

**Verilator** (5.0 이상):

```bash
./sim/run_verilator.sh            # 3개 모두
./sim/run_verilator.sh tb_jump    # 하나만
```
