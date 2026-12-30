# Nova (`novac`) — A Pure Self-Hosting, Multi-Platform, AI-Native Statically Typed Language

**Nova** (`.nv`) is a statically typed, **100% pure self-hosting** programming language (zero external host-language Stage 0 compiler) supporting **three execution modes** and **four AOT cross-compilation targets** from a single unified 41-opcode IR:

1. **Interpreted Execution (`interp` / `test`)** — Safe, arena-based 41-opcode Bytecode VM with zero-trust `--sandbox`, `--fuel`, `--mem-limit`, safe VM traps, first-class `test "..."` blocks, and `--json-diag`.
2. **JIT Execution (`jit` / `test --jit`)** — Direct x86-64 machine code compilation into RWX memory, executed natively on the CPU (including Meta-JIT self-compilation!).
3. **Multi-Platform AOT Compilation (`aot --target ...`)**:
   - `--target windows-x64` (default): Standalone Windows x86-64 PE64 `.exe` (imports only `kernel32.dll`, zero linker / C runtime / .NET / LLVM).
   - `--target linux-x64`: Standalone static Linux x86-64 ELF64 binary (direct Linux syscalls, zero libc / linker).
   - `--target freebsd-x64`: Standalone static FreeBSD x86-64 ELF64 binary (direct FreeBSD syscalls, zero libc / linker).
   - `--target c`: Portable, zero-dependency single-file C99 output — compiles cleanly on **macOS (Apple Silicon & Intel), iOS, Android NDK, Linux, FreeBSD, Windows, ARM64, and RISC-V** via `clang`/`gcc`/`cl`.

## Architecture

```
  .nv source files (with `import`)
         │
         ▼
  Lexer & Parser  ──►  Flat Arena AST
         │
         ▼
  Static Type Checker (fixed-width i8..u64, compact & packed structs, sizeof/alignof/offsetof)
         │
         ▼
  NovaIR Lowerer (41-opcode stack bytecode + deduplicated string pool)
         │
         ├──► interp / test        : Sandboxed Bytecode VM (fuel, mem-limit, capability checks)
         ├──► jit                  : Shared x86-64 Codegen ──► Native RWX execution
         └──► aot --target <t>
                ├── windows-x64    : Shared x86-64 (Win64 ABI) + 39-fn Runtime ──► PE64 .exe
                ├── linux-x64      : Shared x86-64 (SysV ABI)  + 39-fn Syscalls ──► Static ELF64
                ├── freebsd-x64    : Shared x86-64 (SysV ABI)  + 39-fn Syscalls ──► Static ELF64
                └── c              : Portable Single-File C99 + 39-fn Runtime   ──► macOS/iOS/Android/ARM64/RISC-V/x64
```

### Runtime ABI (`r15` Runtime Table & Zero-Header Allocator)
- Non-volatile register `r15` (callee-saved on both Windows x64 and System V AMD64) holds `&g_rt_table[0]` with 39 runtime primitives (`rt_alloc`, I/O, strings, `[T]`, `bytes`, file I/O, CLI args, monotonic clock, `jit_exec`, `heap_bytes`, `uint_to_str`, `assert`).
- Structs use a zero-header 1 MB bump-pointer pool (`struct { x: i32, y: i32 }` consumes exactly 8 bytes; `packed struct` has zero padding).
- String literals are deduplicated and embedded directly in `StrObj` layout (`[len: i64][bytes...][0u8]`).

## Project Layout

- `bootstrap/nova.exe` — Checked-in pure Nova seed compiler (`322,560` bytes; zero C#/Rust/C Stage 0 remains).
- `src_nova/` — Pure Nova self-hosted compiler across 12 modules:
  `token.nv`, `lexer.nv`, `ast.nv`, `parser.nv`, `checker.nv`, `ir.nv`, `interp.nv`, `x64.nv`, `pe64.nv`, `elf64.nv`, `cgen.nv`, `main.nv`.
- `examples/` — Example programs (`hello.nv`, `bench.nv`).
- `tests/` — Full automated verification suite (`run_all.ps1`, `verify_elf64.py`, `smoke.nv`, `full_runtime.nv`, `fixed_and_compact.nv`, `inline_tests.nv`).
- `build.ps1` — Pure Nova 3-stage bootstrap fixpoint & seed promotion script (`bootstrap` / `promote`).

## Quick Start

```powershell
# 1. Pure Nova self-hosting bootstrap: Seed -> Stage 1 -> Stage 2 -> Stage 3
.\build.ps1 bootstrap

# 2. Run the full verification suite (fixpoint, 3-mode parity, Meta-JIT, C99 cross-backend self-host, ELF64, sandbox, benchmark)
.\tests\run_all.ps1

# 3. Promote newly verified build\nova.exe -> bootstrap\nova.exe after compiler changes
.\build.ps1 promote

# 4. Run & Cross-Compile
.\build\nova.exe interp examples\hello.nv
.\build\nova.exe test   tests\inline_tests.nv --sandbox --fuel 50000 --mem-limit 65536 --json-diag
.\build\nova.exe jit    examples\bench.nv
.\build\nova.exe aot    examples\bench.nv -o build\bench.exe                        # Windows x64 PE64
.\build\nova.exe aot    examples\bench.nv --target linux-x64   -o build\bench_linux # Linux x64 static ELF64
.\build\nova.exe aot    examples\bench.nv --target freebsd-x64 -o build\bench_bsd   # FreeBSD x64 static ELF64
.\build\nova.exe aot    src_nova\main.nv  --target c           -o build\nova.c      # Portable C99 (macOS/iOS/Android/ARM64/...)
```

To bootstrap Nova natively on macOS, Linux, FreeBSD, Android, or ARM64/RISC-V using the single-file C99 output:

```sh
cc -O2 -std=c99 nova.c -o nova
./nova aot src_nova/main.nv --target linux-x64 -o nova-linux   # or --target c for any arch
```

## Verified Results

- **Pure Nova Self-Hosting Fixpoint (6-Way Bit-Identical)**:
  `SHA256(bootstrap/nova.exe) == SHA256(stage1.exe) == SHA256(stage2.exe) == SHA256(stage3.exe) == SHA256(meta_jit.exe) == SHA256(stage_from_c.exe)` (`322,560` bytes, `B1CB8B92E7C9F9B728ADE4F3C920AA9E186996A4ACE09B89C0E77F697D525217`).
- **Cross-Platform Targets**:
  - `--target c`: Zero warnings under MSVC `cl /O2 /W3`, 100% runtime parity (including `heap_bytes()` zero-header layout & native `jit_exec`), and C99-compiled `nova_from_c.exe` reproduces bit-identical PE64 and ELF64 compilers.
  - `--target linux-x64` / `--target freebsd-x64`: Verified static ELF64 headers, `EI_OSABI` (`0`/`9`), `PT_LOAD` segments, `_start` entry, `g_rt_table` RIP-relative relocation (39/39 slots), and OS exit syscalls (`231`/`1`); `nova_linux` is bit-identical across PE64 and C99 host compilers (`323,584` bytes).
- **Benchmark (`fib(32) + count_primes(50000)`)**:
  - `interp`: ~2047 ms
  - `jit`: ~16 ms (~128× faster than interpreter)
  - `aot (PE64)`: ~16 ms (~128× faster than interpreter)
  - `aot (--target c` + `cl /O2)`: < 1 ms
