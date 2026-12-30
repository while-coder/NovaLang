# Nova (`novac`) — Pure Self-Hosting, 4+2 Dual-Track, AI-Native Statically Typed Language

**Nova** (`.nv`) is a statically typed, **100% pure self-hosting** programming language (zero external host-language Stage 0 compiler) built on a **4+2 Dual-Track Compiler Architecture**:

- **Track 4 (Primary Self-Hosted Optimizing Native Backend)**:
  - **IR Optimizer (`opt.nv`)**: Multi-pass constant folding, algebraic simplification, constant branch folding, jump threading, redundant stack elimination, and unreachable DCE (`--no-opt` to disable for A/B testing).
  - **Register-Allocating x86-64 Codegen (`x64.nv`)**: 4-way universal callee-saved register allocation (`rbx, r12, r13, r14` across both Windows x64 and System V AMD64) + peephole super-instruction fusion (in-place `+=`/`-=`, direct `cmp+jcc`, local arithmetic/return/call fusion).
  - **Zero-Dependency Native Targets**: Standalone Windows PE64 (`--target windows-x64`), Linux static ELF64 (`--target linux-x64`), FreeBSD static ELF64 (`--target freebsd-x64`), plus native RWX JIT (`jit` / `test --jit`).
  - **Differential Fuzzing Safety Net (`tests/fuzz_diff.py`)**: Unoptimized Bytecode VM (`interp`) acts as the golden oracle, continuously cross-checking randomized programs across `interp`, `jit --no-opt`, `jit` (Track 4), and `aot` (Track 4).
- **Track 2 (Universal Platform & Peak-Optimization Escape Hatches)**:
  - **`--target c` (`cgen.nv`)**: Zero-dependency single-file portable C99 output — compiles cleanly on **macOS (Apple Silicon & Intel), iOS, Android NDK, Linux, FreeBSD, Windows, ARM64, and RISC-V** via `clang`/`gcc`/`cl`.
  - **`--target llvm` (`llvm.nv`)**: Modern opaque-pointer **LLVM IR (`.ll`)** (mem2reg-ready scalar allocas, strict SSA & CFG, compatible with LLVM 15–20 `clang -O3` / `opt` / `llc`, linked with `runtime/nova_rt.c`).
- **AI-Native Verifiable & Sandboxed Execution (`interp` / `test`)**:
  - Zero-trust `--sandbox` (`--allow-read`/`--allow-write` with `..` traversal rejection), deterministic `--fuel <N>`, `--mem-limit <bytes>`, safe VM traps (`E_DIV_ZERO`, `E_INDEX_OOB`, `E_ASSERT_FAIL`), first-class `test "..."` blocks, and machine-readable `--json-diag`.

## Architecture

```
  .nv source files (with `import`)
         │
         ▼
  Lexer & Parser  ──►  Flat Arena AST  ──►  Static Type Checker (i8..u64, compact & packed structs)
         │
         ▼
  NovaIR Lowerer (41-opcode stack bytecode + deduplicated string pool)
         │
         ├──► interp / test        : Golden-Oracle Sandboxed Bytecode VM (--sandbox, --fuel, --mem-limit)
         │
         └──► opt.nv (Track 4 IR Optimizer: ConstFold, Identities, JumpThread, DCE)
                │
                ├── [Track 4: Self-Hosted Native Engine]
                │     ├── jit                  : RegAlloc + Fused x86-64 ──► Native RWX execution
                │     ├── --target windows-x64 : RegAlloc + Fused x86-64 ──► Standalone PE64 .exe
                │     ├── --target linux-x64   : RegAlloc + Fused x86-64 ──► Static Linux ELF64
                │     └── --target freebsd-x64 : RegAlloc + Fused x86-64 ──► Static FreeBSD ELF64
                │
                └── [Track 2: Universal / Peak-Opt Backends]
                      ├── --target c           : Single-File Portable C99 ──► clang/gcc/cl (All OS/Arch)
                      └── --target llvm        : Standard Opaque-Ptr LLVM IR (.ll) + runtime/nova_rt.c
```

## Project Layout

- `bootstrap/nova.exe` — Checked-in pure Nova seed compiler (`322,048` bytes; zero Stage 0 host language).
- `src_nova/` — Pure Nova self-hosted compiler across 14 modules:
  `token.nv`, `lexer.nv`, `ast.nv`, `parser.nv`, `checker.nv`, `ir.nv`, `opt.nv`, `interp.nv`, `x64.nv`, `pe64.nv`, `elf64.nv`, `cgen.nv`, `llvm.nv`, `main.nv`.
- `runtime/nova_rt.c` — Portable C99 runtime library for linking `--target llvm` `.ll` modules (`clang -O3 out.ll runtime/nova_rt.c -o app`).
- `examples/` — Example programs (`hello.nv`, `bench.nv`).
- `tests/` — Full 9-section automated verification suite (`run_all.ps1`, `fuzz_diff.py`, `verify_elf64.py`, `verify_llvm_ir.py`, `smoke.nv`, `full_runtime.nv`, `fixed_and_compact.nv`, `inline_tests.nv`).
- `build.ps1` — Pure Nova 3-stage bootstrap fixpoint & seed promotion script (`bootstrap` / `promote`).

## Quick Start

```powershell
# 1. Pure Nova 3-stage bootstrap: Seed -> Stage 1 -> Stage 2 -> Stage 3
.\build.ps1 bootstrap

# 2. Run the full 9-section verification suite (fixpoint, 3-mode parity, Meta-JIT, 40x differential fuzz, 5 AOT targets, sandbox, benchmark)
.\tests\run_all.ps1

# 3. Promote newly verified build\nova.exe -> bootstrap\nova.exe after compiler edits
.\build.ps1 promote

# 4. Run & Cross-Compile (Track 4 & Track 2)
.\build\nova.exe interp examples\hello.nv
.\build\nova.exe test   tests\inline_tests.nv --sandbox --fuel 50000 --mem-limit 65536 --json-diag
.\build\nova.exe jit    examples\bench.nv
.\build\nova.exe aot    examples\bench.nv -o build\bench.exe                        # Track 4: Windows x64 PE64
.\build\nova.exe aot    examples\bench.nv --target linux-x64   -o build\bench_linux # Track 4: Linux x64 static ELF64
.\build\nova.exe aot    examples\bench.nv --target freebsd-x64 -o build\bench_bsd   # Track 4: FreeBSD x64 static ELF64
.\build\nova.exe aot    src_nova\main.nv  --target c           -o build\nova.c      # Track 2: Portable C99 (macOS/iOS/Android/ARM64/...)
.\build\nova.exe aot    src_nova\main.nv  --target llvm        -o build\nova.ll     # Track 2: LLVM IR (.ll)
```

Bootstrap natively on macOS, Linux, FreeBSD, Android, ARM64, or RISC-V from Track 2 outputs:

```sh
# Via Track 2 C99
cc -O2 -std=c99 nova.c -o nova

# Via Track 2 LLVM IR
clang -O3 nova.ll runtime/nova_rt.c -o nova
```

## Verified Results

- **Pure Nova Self-Hosting Fixpoint (6-Way Bit-Identical)**:
  `SHA256(bootstrap/nova.exe) == SHA256(stage1.exe) == SHA256(stage2.exe) == SHA256(stage3.exe) == SHA256(meta_jit.exe) == SHA256(stage_from_c.exe)` (`322,048` bytes, `425C32178FF44EB23F2F8A16877A6B2F6F5B2B36CDC0212941A09B2D3F980D48`).
- **Track 4 Code Size & Speedup**:
  - Self-hosted PE64 compiler binary shrank **-16.8%** (`387,072 B` unoptimized → `322,048 B` Track 4 optimized); Linux/FreeBSD ELF64 compiler shrank to `319,488 B`.
  - Heavy compute stress (`fib(36) + 50,000,000 loop`): Track 4 Native AOT **`128.5 ms`** vs unoptimized baseline `204.9 ms` (**1.6× faster**), outperforming even C99 MSVC `/O2` (`180.2 ms`) on recursive calls!
  - Self-hosted interpreter (`bench.nv`): sped up **23%** (`2047 ms` → `1578 ms`) from Track 4 compiling the interpreter itself.
- **Differential Fuzzing**: `40/40` randomized multi-local, recursive, fixed-width, compact/packed-struct stress programs 100% identical across `interp`, `jit --no-opt`, `jit` (Track 4), and `aot` (Track 4).
- **Track 2 Verification**:
  - `--target c`: Zero MSVC `/O2 /W3` warnings; bit-identical cross-backend self-hosting (`stage_from_c.exe == stage2.exe`, `nova_linux_from_c == nova_linux`, `nova_from_c.ll == nova.ll`).
  - `--target llvm`: `fc.ll`, `fr.ll`, and full self-hosted compiler `nova.ll` (`106,615` lines, `236` functions, `766` strings) pass strict SSA single-assignment & CFG terminator verification; `runtime/nova_rt.c` compiles cleanly with zero `/W3` warnings.
