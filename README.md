# Nova (`novac`) — Pure Self-Hosting, Portable Bytecode (`.nvb`), 4+2 Dual-Track, AI-Native Language

**Nova** (`.nv`) is a statically typed, **100% pure self-hosting** programming language (zero external host-language Stage 0 compiler) featuring **portable `.nvb` bytecode distribution** (like `.jar` / `.wasm`) and a **4+2 Dual-Track Compiler Architecture**:

- **Portable Bytecode Module (`.nvb` / `NVBC` v1, `bc.nv`)**:
  - Pack multi-file `.nv` projects into a single compact, platform-independent binary **`app.nvb`** (`nova pack app.nv -o app.nvb` or `--target nvb`).
  - Built-in **FNV-1a integrity checksum + JVM/Wasm-style strict Bytecode Verifier** (opcode range, operand bounds, call/runtime arity checks, and abstract operand-stack balance verification — rejects corrupted or forged `.nvb` with `E_BYTECODE`).
  - All modes (`interp`, `jit`, `test`, `aot`, `check`, `disasm`) **auto-detect `.nvb`** — run the exact same `app.nvb` inside a zero-trust sandbox (`interp --sandbox`), at native machine-code speed with zero disk writes (`jit`), or compile it **without source files** into standalone native executables (`aot app.nvb -o app.exe` / `--target linux-x64|freebsd-x64|c|llvm`).
- **Track 4 (Primary Self-Hosted Optimizing Native Backend)**:
  - **IR Optimizer (`opt.nv`)**: Constant folding, algebraic simplification, constant branch folding, jump threading, redundant stack elimination, and unreachable DCE (`--no-opt` for A/B testing).
  - **Register-Allocating x86-64 Codegen (`x64.nv`)**: 4-way universal callee-saved register allocation (`rbx, r12, r13, r14` across Windows x64 & System V AMD64) + peephole super-instruction fusion.
  - **Zero-Dependency Native Targets**: Windows PE64 (`--target windows-x64`), Linux static ELF64 (`--target linux-x64`), FreeBSD static ELF64 (`--target freebsd-x64`), plus native RWX JIT (`jit` / `test --jit`).
  - **Differential Fuzzing Safety Net (`tests/fuzz_diff.py`)**: Unoptimized Bytecode VM (`interp`) continuously cross-checks randomized programs against `jit --no-opt`, `jit` (Track 4), and `aot` (Track 4).
- **Track 2 (Universal Platform & Peak-Optimization Escape Hatches)**:
  - **`--target c` (`cgen.nv`)**: Zero-dependency single-file portable C99 output (covers **macOS, iOS, Android NDK, Linux, FreeBSD, Windows, ARM64, RISC-V** via `clang`/`gcc`/`cl`).
  - **`--target llvm` (`llvm.nv`)**: Modern opaque-pointer **LLVM IR (`.ll`)** (mem2reg-ready scalar allocas, strict SSA & CFG, linked with `runtime/nova_rt.c`).
- **AI-Native Verifiable & Sandboxed Execution (`interp` / `test`)**:
  - Zero-trust `--sandbox` (`--allow-read`/`--allow-write` with `..` traversal rejection), deterministic `--fuel <N>`, `--mem-limit <bytes>`, safe VM traps (`E_DIV_ZERO`, `E_INDEX_OOB`, `E_ASSERT_FAIL`), first-class `test "..."` blocks, and machine-readable `--json-diag`.

## Architecture

```
  Multi-file .nv sources  ──►  Lexer / Parser / Static Type Checker  ──►  NovaIR (41 opcodes)
                                                                                 │
                              ┌───────────────────────── nova pack ──────────────┤
                              ▼                                                  │
                    app.nvb (Portable NVBC v1)                                   │
                     + FNV-1a Checksum & Verifier ───────────────────────────────┤
                                                                                 ▼
         ┌──► interp / test        : Golden-Oracle Sandboxed Bytecode VM (--sandbox, --fuel, --mem-limit)
         │
         └──► opt.nv (Track 4 IR Optimizer: ConstFold, Identities, JumpThread, DCE)
                ├── [Track 4: Self-Hosted Native Engine]
                │     ├── jit                  : RegAlloc + Fused x86-64 ──► In-memory RWX execution
                │     ├── --target windows-x64 : RegAlloc + Fused x86-64 ──► Standalone PE64 .exe
                │     ├── --target linux-x64   : RegAlloc + Fused x86-64 ──► Static Linux ELF64
                │     └── --target freebsd-x64 : RegAlloc + Fused x86-64 ──► Static FreeBSD ELF64
                └── [Track 2: Universal / Peak-Opt Backends]
                      ├── --target c           : Single-File Portable C99 ──► clang/gcc/cl (All OS/Arch)
                      └── --target llvm        : Standard Opaque-Ptr LLVM IR (.ll) + runtime/nova_rt.c
```

## Project Layout

- `bootstrap/nova.exe` — Checked-in pure Nova seed compiler (`353,280` bytes; zero Stage 0 host language).
- `src_nova/` — Pure Nova self-hosted compiler across 15 modules:
  `token.nv`, `lexer.nv`, `ast.nv`, `parser.nv`, `checker.nv`, `ir.nv`, `bc.nv`, `opt.nv`, `interp.nv`, `x64.nv`, `pe64.nv`, `elf64.nv`, `cgen.nv`, `llvm.nv`, `main.nv`.
- `runtime/nova_rt.c` — Portable C99 runtime library for linking `--target llvm` `.ll` modules.
- `examples/` — Example programs (`hello.nv`, `bench.nv`).
- `tests/` — Full automated verification suite (`run_all.ps1`, `fuzz_diff.py`, `test_nvb_security.py`, `verify_elf64.py`, `verify_llvm_ir.py`, `smoke.nv`, `full_runtime.nv`, `fixed_and_compact.nv`, `inline_tests.nv`).
- `build.ps1` — Pure Nova 3-stage bootstrap fixpoint & seed promotion script (`bootstrap` / `promote`).

## Quick Start

```powershell
# 1. Pure Nova 3-stage bootstrap: Seed -> Stage 1 -> Stage 2 -> Stage 3
.\build.ps1 bootstrap

# 2. Run the full verification suite (8-way fixpoint, .nvb security, 40x differential fuzz, 5 AOT targets, sandbox, benchmark)
.\tests\run_all.ps1

# 3. Pack once into portable .nvb, then run via Interp / JIT / Test / Sourceless AOT
.\build\nova.exe pack   examples\bench.nv -o build\bench.nvb
.\build\nova.exe interp build\bench.nvb --sandbox --fuel 5000000
.\build\nova.exe jit    build\bench.nvb
.\build\nova.exe aot    build\bench.nvb -o build\bench.exe
.\build\nova.exe aot    build\bench.nvb --target linux-x64   -o build\bench_linux
.\build\nova.exe aot    build\bench.nvb --target freebsd-x64 -o build\bench_bsd
.\build\nova.exe aot    build\bench.nvb --target c           -o build\bench.c
.\build\nova.exe aot    build\bench.nvb --target llvm        -o build\bench.ll
```

## Verified Results

- **8-Way Bit-Identical Pure Nova Self-Hosting Fixpoint** (`353,280` bytes, `CEDAA8C60EA008F46DB0666C47CD13E2533617A22689E4AA5328EA2784D6D81B`):
  `bootstrap/nova.exe == stage1.exe == stage2.exe == stage3.exe == stage_meta_jit.exe == stage_from_c.exe == stage_aot_nvb.exe == stage_jit_nvb.exe`.
- **Portable `.nvb` Bytecode**:
  - Full 15-module self-hosted compiler packs into a single `287,790` B `nova.nvb` (`257` funcs, `826` strings); both sourceless `aot nova.nvb` and in-memory `jit nova.nvb` reproduce `stage2.exe` bit-for-bit.
  - Bytecode verifier rejects tampered checksums, operand stack underflow, out-of-bounds local slots, and mismatched runtime call arities (`E_BYTECODE`).
- **Differential Fuzzing**: `40/40` randomized multi-local, recursive, fixed-width, compact/packed-struct programs 100% identical across `interp`, `jit --no-opt`, `jit` (Track 4), and `aot` (Track 4).
- **Track 2 Targets**: `--target c` & `runtime/nova_rt.c` compile cleanly under MSVC `/O2 /W3` with zero warnings; `--target llvm` emits strict SSA/CFG-verified `.ll` (`nova.ll`: `116,089` lines, `258` funcs).
