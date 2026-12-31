# Nova (`novac`) — Pure Self-Hosting, Escape-Safe Region Memory, `.nvb` Bytecode, 4+2 Dual-Track Language

**Nova** (`.nv`) is a statically typed, **100% pure self-hosting** programming language (zero external host-language Stage 0 compiler) featuring **automatic escape-analyzed region memory reclamation** (zero manual `free()`, zero GC pauses, zero per-object headers, compile-time dangling-pointer prevention), **portable `.nvb` bytecode** (like `.jar` / `.wasm`), and a **4+2 Dual-Track Compiler Architecture**:

- **Automatic Escape-Analyzed Memory Management (Zero Manual Pointers, Zero GC Pauses, Zero Object Headers)**:
  - **Automatic Non-Escaping Function Reclamation**: The static escape analyzer (`checker.nv`) automatically classifies non-escaping allocating functions (including `count_primes`, request handlers, parsers) and wraps them with $O(1)$ arena checkpoints — no manual `free()` and no `arena {}` boilerplate needed.
  - **Scoped `arena { ... }` Blocks**: Bulk-reclaims all temporary `struct`, `str`, `[T]`, and `bytes` allocations on exit (including across nested `break`, `continue`, and `return`), returning overflow slabs (`> 1 MB`) directly to the OS (`VirtualFree` / `munmap` / `free`) and crediting reclaimed bytes back to `--sandbox --mem-limit`.
  - **Compile-Time Dangling-Pointer Prevention (`E_ESCAPE`)**: Statically rejects escaping heap assignments to outer variables, outer struct fields, outer arrays, `return`, outer container growth (`push`/`bytes_push`/`bytes_append`), `set_args`, and indirect escapes through mutating callees.
  - **Zero-Header Compact Layout Preserved**: `struct { x: i32, y: i32 }` still occupies exactly **8 bytes** (`heap_bytes()` cumulative + `live_bytes()` real-time active heap telemetry).
- **Portable Bytecode Module (`.nvb` / `NVBC` v1, `bc.nv`)**:
  - Pack multi-file `.nv` projects into a single compact binary **`app.nvb`** (`nova pack app.nv -o app.nvb` or `--target nvb`).
  - Built-in **FNV-1a integrity checksum + JVM/Wasm-style strict Bytecode Verifier** (opcode bounds, call/runtime arity, and abstract operand-stack balance checks — rejects corrupted/forged bytecode with `E_BYTECODE`).
  - All modes (`interp`, `jit`, `test`, `aot`, `check`, `disasm`) **auto-detect `.nvb`** for sandboxed interpretation, zero-disk native JIT, or sourceless AOT.
- **Track 4 (Self-Hosted Optimizing Native Backend)**:
  - Multi-pass IR optimizer (`opt.nv`) + 4-way callee-saved register allocation (`rbx, r12, r13, r14`) & peephole instruction fusion (`x64.nv`) + standalone PE64 (`windows-x64`), Linux/FreeBSD static ELF64 (`linux-x64`, `freebsd-x64`), native RWX JIT, and differential fuzzer (`tests/fuzz_diff.py`).
- **Track 2 (Universal Platform & Peak-Optimization Escape Hatches)**:
  - `--target c` (`cgen.nv`): Single-file portable C99 covering **macOS, iOS, Android, Linux, FreeBSD, Windows, ARM64, RISC-V**.
  - `--target llvm` (`llvm.nv`): Modern opaque-pointer **LLVM IR (`.ll`)** + `runtime/nova_rt.c`.
- **AI-Native Verifiable & Sandboxed Execution (`interp` / `test`)**:
  - Zero-trust `--sandbox` (`--allow-read`/`--allow-write` with `..` traversal rejection), deterministic `--fuel <N>`, `--mem-limit <bytes>`, safe VM traps (`E_DIV_ZERO`, `E_INDEX_OOB`, `E_ASSERT_FAIL`), first-class `test "..."` blocks, and `--json-diag`.

## Quick Start

```powershell
# 1. Pure Nova 3-stage bootstrap: Seed -> Stage 1 -> Stage 2 -> Stage 3
.\build.ps1 bootstrap

# 2. Run the full 11-section verification suite
.\tests\run_all.ps1

# 3. Pack once into portable .nvb, then run via Interp / JIT / Sourceless AOT
.\build\nova.exe pack   tests\arena_memory.nv -o build\arena.nvb
.\build\nova.exe interp build\arena.nvb --sandbox --mem-limit 32768
.\build\nova.exe jit    build\arena.nvb
.\build\nova.exe aot    build\arena.nvb -o build\arena.exe
.\build\nova.exe aot    build\arena.nvb --target linux-x64   -o build\arena_linux
.\build\nova.exe aot    build\arena.nvb --target freebsd-x64 -o build\arena_bsd
.\build\nova.exe aot    build\arena.nvb --target c           -o build\arena.c
.\build\nova.exe aot    build\arena.nvb --target llvm        -o build\arena.ll
```

## Examples (`examples/`)

Every example below runs identically via `interp`, `jit`, `aot`, and packed `.nvb` (and includes inline `test "..."` blocks runnable via `nova test examples/<file>.nv --sandbox`):

| Example | Highlights |
|---|---|
| `examples/hello.nv` | Minimal Hello World |
| `examples/bench.nv` | Recursive `fib(32)` + Prime Sieve (`50,000`) benchmark |
| `examples/binary_protocol.nv` | `packed struct` 12-byte network header, big-endian wire codec, CRC-16, zero-header `sizeof`/`offsetof` |
| `examples/arena_server_sim.nv` | 10,000 simulated HTTP requests (`5.68 MB` cumulative) with `arena {}` + auto-reclaimed handler (`live_bytes_delta=0`) |
| `examples/json_parser.nv` | Pure-Nova recursive-descent JSON validator & nested object/array key extractor |
| `examples/crypto_fnv_sha.nv` | True unsigned `u64` FNV-1a 64-bit, SplitMix64, and RFC 4648 Base64 encode/decode |
| `examples/algorithms.nv` | QuickSort, Binary Search, Graph BFS shortest path, and 0/1 Knapsack DP |
| `examples/mini_vm.nv` | Mini arithmetic expression compiler + stack bytecode VM written in ~130 lines of Nova |
| `examples/cli_wordcount.nv` | Practical `wc`-style line/word/byte CLI tool (works standalone or under `--sandbox --allow-read`) |
| `examples/impl_methods.nv` | Zero-overhead `impl` methods & associated functions (`Self`, chaining, `enum` methods, UFCS, zero header) |
| `examples/memory_lifecycle.nv` | Long-lived `List<[Entity]>` held across 200 frames & freed mid-program, auto-freed local `List`, and zero-realloc reusable `List` pool |

## Verified Results

- **8-Way Bit-Identical Pure Nova Self-Hosting Fixpoint** (`386,560` bytes, `7C84C4656255F721D60082439EBFE5C0118E9D9A22ABBB1FAC19EE67464135CB`):
  `bootstrap/nova.exe == stage1 == stage2 == stage3 == stage_meta_jit == stage_from_c == stage_aot_nvb == stage_jit_nvb`.
- **Zero-Overhead `impl` Methods & Escape Safety**:
  - `impl Type { fn new(...) -> Self; fn method(self, ...) }` works for both `struct` and `enum` with zero object header (`sizeof(Vec2) == 8`), method chaining, UFCS (`Vec2::norm_sq(p)`), and full `E_ESCAPE` protection on mutating method calls inside `arena {}`.
  - `tests/arena_memory.nv` 100% identical across `interp`, `jit`, `aot`, and `--target c` (`live_delta=0` on auto-reclaimed functions, `arena {}` loops with `break`/`continue`, nested early `return`, and slab recycling).
  - Multi-slab OS reclamation stress (`59 MB` cumulative across 15 calls) frees OS slabs cleanly via `VirtualFree`/`munmap`/`free` with `live_delta=0`.
  - `1,000` allocating requests (`> 200 KB` cumulative) succeed inside an **8 KB** `--sandbox --mem-limit 8192` ceiling.
  - All 8 compile-time `E_ESCAPE` dangling-pointer patterns (direct, indirect via mutating callees, and mutating `impl` methods) statically rejected.
- **Differential Fuzzing & Cross-Target Determinism**: `40/40` randomized programs 100% identical across 4 engines; all 42 runtime slots verified on Windows PE64, Linux/FreeBSD ELF64, C99, and LLVM IR (`nova.ll`: `124,761` lines, `266` funcs).
