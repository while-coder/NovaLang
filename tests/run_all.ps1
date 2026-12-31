$ErrorActionPreference = "Stop"

$seed   = ".\bootstrap\nova.exe"
$stage1 = ".\build\stage1.exe"
$stage2 = ".\build\stage2.exe"
$stage3 = ".\build\stage3.exe"

Write-Host "=== 1. Pure Nova Self-Hosting Binary Sizes & Fixpoint Hashes ==="
foreach ($f in @($seed, $stage1, $stage2, $stage3)) {
    $sz = (Get-Item $f).Length
    $h = (Get-FileHash $f -Algorithm SHA256).Hash
    Write-Host "$f : $sz bytes | SHA256=$h"
}

$h2 = (Get-FileHash $stage2 -Algorithm SHA256).Hash
$h3 = (Get-FileHash $stage3 -Algorithm SHA256).Hash
if ($h2 -ne $h3) {
    throw "Fixpoint hash mismatch: Stage 2 != Stage 3!"
}
Write-Host "PASS: Stage 2 == Stage 3 bit-identical pure Nova fixpoint!"

Write-Host "`n=== 2. 3-Mode Execution Parity (Interp == JIT == AOT) ==="
$fr_interp = (& $stage2 interp tests\full_runtime.nv) -join "`n"
$fr_jit    = (& $stage2 jit    tests\full_runtime.nv) -join "`n"
& $stage2 aot tests\full_runtime.nv -o build\fr_s2.exe
$fr_aot    = (& .\build\fr_s2.exe) -join "`n"
if ($fr_interp -ne $fr_jit -or $fr_interp -ne $fr_aot) {
    throw "full_runtime 3-mode parity failed!"
}

$fc_interp = (& $stage2 interp tests\fixed_and_compact.nv) -join "`n"
$fc_jit    = (& $stage2 jit    tests\fixed_and_compact.nv) -join "`n"
& $stage2 aot tests\fixed_and_compact.nv -o build\fc_s2.exe
$fc_aot    = (& .\build\fc_s2.exe) -join "`n"
if ($fc_interp -ne $fc_jit -or $fc_interp -ne $fc_aot) {
    throw "fixed_and_compact 3-mode parity failed!"
}
Write-Host $fc_aot
Write-Host "PASS: Interp == JIT == AOT identical on full_runtime.nv & fixed_and_compact.nv!"

Write-Host "`n=== 3. Meta-JIT Self-Hosting Test (Stage2 JIT-runs Compiler -> AOTs Itself) ==="
& $stage2 jit src_nova\main.nv -- aot src_nova\main.nv -o build\stage_meta_jit.exe
if ($LASTEXITCODE -ne 0) { throw "Meta-JIT failed!" }
$hm = (Get-FileHash build\stage_meta_jit.exe -Algorithm SHA256).Hash
Write-Host "Meta-JIT SHA256: $hm"
if ($hm -ne $h2) { throw "Meta-JIT binary != Stage 2!" }
Write-Host "PASS: Meta-JIT self-compilation bit-identical to Stage 2!"

Write-Host "`n=== 4. Meta-Interp -> JIT Test (Stage2 Interp-runs Compiler -> JITs smoke.nv) ==="
$meta_out = (& $stage2 interp src_nova\main.nv -- jit tests\smoke.nv meta_ok) -join "`n"
$direct_out = (& $stage2 jit tests\smoke.nv meta_ok) -join "`n"
if ($meta_out -ne $direct_out) { throw "Meta-Interp->JIT mismatch!" }
Write-Host "PASS: Stage2 Interp(novac) -> JIT(smoke.nv) matches direct JIT!"

Write-Host "`n=== 4b. Portable Bytecode (.nvb): Pack, Verify, Interp, JIT, Test, Sourceless AOT & Security ==="
& $stage2 pack tests\fixed_and_compact.nv -o build\fc.nvb | Out-Null
& $stage2 pack tests\full_runtime.nv -o build\fr.nvb | Out-Null
& $stage2 aot  tests\inline_tests.nv --target nvb -o build\inline.nvb | Out-Null
& $stage2 pack src_nova\main.nv -o build\nova.nvb | Out-Null
& $stage2 check build\nova.nvb | Out-Null
if ($LASTEXITCODE -ne 0) { throw "nova check build\nova.nvb failed!" }

$fc_nvb_i = (& $stage2 interp build\fc.nvb) -join "`n"
$fc_nvb_j = (& $stage2 jit    build\fc.nvb) -join "`n"
& $stage2 aot build\fc.nvb -o build\fc_from_nvb.exe
$fc_nvb_a = (& .\build\fc_from_nvb.exe) -join "`n"
if ($fc_nvb_i -ne $fc_interp -or $fc_nvb_j -ne $fc_interp -or $fc_nvb_a -ne $fc_interp) {
    throw ".nvb parity mismatch on fixed_and_compact!"
}

$fr_nvb_i = (& $stage2 interp build\fr.nvb) -join "`n"
$fr_nvb_j = (& $stage2 jit    build\fr.nvb) -join "`n"
if ($fr_nvb_i -ne $fr_interp -or $fr_nvb_j -ne $fr_interp) {
    throw ".nvb parity mismatch on full_runtime!"
}

$ti_src = (& $stage2 test tests\inline_tests.nv --sandbox --fuel 50000 --mem-limit 65536 --json-diag) -join ""
$ti_nvb = (& $stage2 test build\inline.nvb      --sandbox --fuel 50000 --mem-limit 65536 --json-diag) -join ""
if ($ti_src -ne $ti_nvb) { throw ".nvb sandboxed test JSON mismatch!" }
& $stage2 test build\inline.nvb --jit | Out-Null
if ($LASTEXITCODE -ne 0) { throw "nova test build\inline.nvb --jit failed!" }

# Sourceless AOT & JIT self-hosting directly from nova.nvb!
& $stage2 aot build\nova.nvb -o build\stage_aot_nvb.exe
& $stage2 jit build\nova.nvb -- aot src_nova\main.nv -o build\stage_jit_nvb.exe
$h_an = (Get-FileHash build\stage_aot_nvb.exe -Algorithm SHA256).Hash
$h_jn = (Get-FileHash build\stage_jit_nvb.exe -Algorithm SHA256).Hash
if ($h_an -ne $h2 -or $h_jn -ne $h2) {
    throw ".nvb self-hosting mismatch (aot=$h_an, jit=$h_jn, stage2=$h2)!"
}
python tests\test_nvb_security.py $stage2
if ($LASTEXITCODE -ne 0) { throw ".nvb security verifier tests failed!" }
Write-Host "PASS: .nvb pack/interp/jit/test/sourceless-AOT/JIT-self-host bit-identical ($h2) & verifier hardened!"

Write-Host "`n=== 5. Track 4 Differential Fuzzer (40 Random Programs x 4 Engines) ==="
python tests\fuzz_diff.py $stage2 40
if ($LASTEXITCODE -ne 0) { throw "Differential fuzzer failed!" }

Write-Host "`n=== 6. Track 2 Multi-Platform Targets (--target c, llvm, linux-x64, freebsd-x64) ==="
& $stage2 aot tests\fixed_and_compact.nv --target c -o build\fc.c
if ($LASTEXITCODE -ne 0) { throw "C99 emit fc.c failed" }
& $stage2 aot tests\full_runtime.nv --target c -o build\fr.c
if ($LASTEXITCODE -ne 0) { throw "C99 emit fr.c failed" }
& $stage2 aot src_nova\main.nv --target c -o build\nova_c.c
if ($LASTEXITCODE -ne 0) { throw "C99 emit nova_c.c failed" }

$vcvars = @(
    "C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools\VC\Auxiliary\Build\vcvars64.bat",
    "C:\Program Files\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat",
    "C:\Program Files\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars64.bat"
) | Where-Object { Test-Path $_ } | Select-Object -First 1

if (-not $vcvars) { throw "Could not find vcvars64.bat to compile --target c outputs" }
cmd /c "call `"$vcvars`" >nul && cl /nologo /O2 /W3 /Fo:build\ /Fe:build\fc_c.exe build\fc.c && cl /nologo /O2 /W3 /Fo:build\ /Fe:build\fr_c.exe build\fr.c && cl /nologo /O2 /W3 /Fo:build\ /Fe:build\nova_from_c.exe build\nova_c.c && cl /nologo /O2 /W3 /c /Fo:build\nova_rt.obj runtime\nova_rt.c"
if ($LASTEXITCODE -ne 0) { throw "MSVC cl.exe failed on C99 / runtime outputs" }

$fc_c_out = (& .\build\fc_c.exe) -join "`n"
$fr_c_out = (& .\build\fr_c.exe) -join "`n"
if ($fc_c_out -ne $fc_interp) { throw "--target c output mismatch on fixed_and_compact.nv!" }
if ($fr_c_out -ne $fr_interp) { throw "--target c output mismatch on full_runtime.nv!" }

# Cross-backend self-hosting: C99-compiled compiler reproduces Stage 2 bit-for-bit!
& .\build\nova_from_c.exe aot src_nova\main.nv -o build\stage_from_c.exe
if ($LASTEXITCODE -ne 0) { throw "nova_from_c.exe self-compile failed!" }
$hc = (Get-FileHash build\stage_from_c.exe -Algorithm SHA256).Hash
if ($hc -ne $h2) { throw "Cross-backend self-hosting hash mismatch ($hc != $h2)!" }
Write-Host "PASS: --target c (C99) parity + cross-backend self-hosting bit-identical ($hc)!"

# Track 2 LLVM IR (.ll) strict SSA & CFG verification
& $stage2 aot tests\fixed_and_compact.nv --target llvm -o build\fc.ll
& $stage2 aot tests\full_runtime.nv --target llvm -o build\fr.ll
& $stage2 aot src_nova\main.nv --target llvm -o build\nova.ll
& .\build\nova_from_c.exe aot src_nova\main.nv --target llvm -o build\nova_from_c.ll
if ((Get-FileHash build\nova.ll -Algorithm SHA256).Hash -ne (Get-FileHash build\nova_from_c.ll -Algorithm SHA256).Hash) {
    throw "Cross-backend LLVM IR determinism mismatch!"
}
python tests\verify_llvm_ir.py build\fc.ll
if ($LASTEXITCODE -ne 0) { throw "LLVM IR verify failed on fc.ll" }
python tests\verify_llvm_ir.py build\fr.ll
if ($LASTEXITCODE -ne 0) { throw "LLVM IR verify failed on fr.ll" }
python tests\verify_llvm_ir.py build\nova.ll
if ($LASTEXITCODE -ne 0) { throw "LLVM IR verify failed on nova.ll" }

# Standalone zero-dependency static ELF64 targets (linux-x64 & freebsd-x64)
& $stage2 aot tests\fixed_and_compact.nv --target linux-x64 -o build\fc_linux
& $stage2 aot tests\fixed_and_compact.nv --target freebsd-x64 -o build\fc_freebsd
& $stage2 aot src_nova\main.nv --target linux-x64 -o build\nova_linux
& $stage2 aot src_nova\main.nv --target freebsd-x64 -o build\nova_freebsd
& .\build\nova_from_c.exe aot src_nova\main.nv --target linux-x64 -o build\nova_linux_from_c

if ((Get-FileHash build\nova_linux -Algorithm SHA256).Hash -ne (Get-FileHash build\nova_linux_from_c -Algorithm SHA256).Hash) {
    throw "Cross-backend ELF64 determinism mismatch!"
}
python tests\verify_elf64.py linux build\fc_linux
if ($LASTEXITCODE -ne 0) { throw "ELF64 linux verify failed on fc_linux" }
python tests\verify_elf64.py freebsd build\fc_freebsd
if ($LASTEXITCODE -ne 0) { throw "ELF64 freebsd verify failed on fc_freebsd" }
python tests\verify_elf64.py linux build\nova_linux
if ($LASTEXITCODE -ne 0) { throw "ELF64 linux verify failed on nova_linux" }
python tests\verify_elf64.py freebsd build\nova_freebsd
if ($LASTEXITCODE -ne 0) { throw "ELF64 freebsd verify failed on nova_freebsd" }

$badTgtJson = (& $stage2 aot examples\hello.nv --target bogus --json-diag 2>&1) -join ""
if ($LASTEXITCODE -ne 1 -or ($badTgtJson | ConvertFrom-Json).code -ne "E_TARGET") {
    throw "Expected E_TARGET for unknown target, got: $badTgtJson"
}
Write-Host "PASS: All 5 AOT targets (windows-x64, linux-x64, freebsd-x64, c, llvm) verified & deterministic!"

Write-Host "`n=== 7. Static Type-Checker & Escape-Safety (E_ESCAPE) Negative Tests ==="
$negCases = @(
    @{ name = "type_mismatch"; code = 'fn main() { let x: int = "hello"; }' },
    @{ name = "bad_if_cond";   code = 'fn main() { if 123 { println("no"); } }' },
    @{ name = "missing_ret";   code = 'fn f(b: bool) -> int { if b { return 1; } } fn main() { f(true); }' },
    @{ name = "bad_field";     code = 'struct S { a: int } fn main() { let s = S { a: 1 }; println_int(s.b); }' },
    @{ name = "break_outside"; code = 'fn main() { break; }' },
    @{ name = "enum_vs_int";   code = 'enum E { A } fn f(x: int) {} fn main() { f(E::A); }' }
)
foreach ($tc in $negCases) {
    $tmp = "build\neg_$($tc.name).nv"
    Set-Content -Path $tmp -Value $tc.code
    & $stage2 check $tmp 2>$null | Out-Null
    if ($LASTEXITCODE -eq 0) {
        throw "Negative test '$($tc.name)' was NOT rejected!"
    }
}

$escCases = @(
    @{ name = "esc_var";      code = 'fn main() { let s = "a"; arena { s = "b" + "c"; } println(s); }' },
    @{ name = "esc_field";    code = 'struct Box { s: str } fn main() { let b = Box { s: "a" }; arena { b.s = "b" + "c"; } println(b.s); }' },
    @{ name = "esc_index";    code = 'fn main() { let a = ["x"]; arena { a[0] = "y" + "z"; } println(a[0]); }' },
    @{ name = "esc_return";   code = 'fn bad() -> str { arena { return "a" + "b"; } } fn main() { println(bad()); }' },
    @{ name = "esc_push";     code = 'fn main() { let a = [1]; arena { push(a, 2); } println_int(len(a)); }' },
    @{ name = "esc_set_args"; code = 'fn main() { arena { set_args(["x"]); } }' },
    @{ name = "esc_indirect"; code = 'struct Box { s: str } fn stash(b: Box, v: str) { b.s = v; } fn main() { let b = Box { s: "a" }; arena { stash(b, "x" + "y"); } println(b.s); }' },
    @{ name = "esc_method";   code = 'struct Box { s: str } impl Box { fn set_s(self, v: str) { self.s = v; } } fn main() { let b = Box { s: "a" }; arena { b.set_s("x" + "y"); } println(b.s); }' }
)
foreach ($tc in $escCases) {
    $tmp = "build\esc_$($tc.name).nv"
    Set-Content -Path $tmp -Value $tc.code
    $ej = (& $stage2 check $tmp --json-diag 2>&1) -join ""
    if ($LASTEXITCODE -eq 0) { throw "Escape test '$($tc.name)' was NOT rejected!" }
    $eo = $ej | ConvertFrom-Json
    if ($eo.ok -ne $false -or $eo.code -ne "E_ESCAPE") {
        throw "Escape test '$($tc.name)' expected E_ESCAPE, got: $ej"
    }
}
Write-Host "PASS: All $($negCases.Count) type errors + $($escCases.Count) compile-time E_ESCAPE dangling-pointer traps rejected!"

Write-Host "`n=== 7b. Automatic Escape-Analyzed Memory Reclamation & Scoped Arena Parity ==="
$ar_i = (& $stage2 interp tests\arena_memory.nv) -join "`n"
$ar_j = (& $stage2 jit    tests\arena_memory.nv) -join "`n"
& $stage2 aot tests\arena_memory.nv -o build\arena_aot.exe
$ar_a = (& .\build\arena_aot.exe) -join "`n"
& $stage2 aot tests\arena_memory.nv --target c -o build\arena_c.c
cmd /c "call `"$vcvars`" >nul && cl /nologo /O2 /W3 /Fo:build\ /Fe:build\arena_c.exe build\arena_c.c >nul"
$ar_c = (& .\build\arena_c.exe) -join "`n"
if ($ar_i -ne $ar_j -or $ar_i -ne $ar_a -or $ar_i -ne $ar_c) {
    throw "Arena memory parity mismatch across Interp/JIT/AOT/C99!"
}
# Multi-slab (>50MB cumulative) OS VirtualFree stress test
$multiCode = @'
fn work(n: int) -> int { let v: [int] = []; for i in 0..n { push(v, i); } return len(v); }
fn main() -> int {
    let l0 = live_bytes(); let h0 = heap_bytes(); let tot = 0;
    for k in 0..15 { tot += work(200000); }
    assert(live_bytes() == l0, "multi-slab leak");
    assert(heap_bytes() - h0 > 30000000, "expected >30MB cumulative");
    println("multi_slab_59mb=ok tot=" + int_to_str(tot) + " live_delta=0");
    return 0;
}
'@
Set-Content -Path "build\multi_slab.nv" -Value $multiCode
& $stage2 aot build\multi_slab.nv -o build\multi_slab.exe
$msOut = (& .\build\multi_slab.exe) -join ""
if ($LASTEXITCODE -ne 0 -or $msOut -notmatch "live_delta=0") { throw "Multi-slab VirtualFree test failed: $msOut" }
Write-Host "  $msOut"
# 8KB sandbox --mem-limit reclamation test (1,000 requests > 200KB cumulative inside 8KB cap!)
$sbReclaim = @'
fn req(i: int) -> int { let s = "hello-" + int_to_str(i); let a = [i, len(s), i * 2]; return a[0] + a[1] + a[2]; }
fn main() -> int { let sum = 0; for i in 0..1000 { sum += req(i); } println("sandbox_8kb=ok sum=" + int_to_str(sum)); return 0; }
'@
Set-Content -Path "build\sb_reclaim.nv" -Value $sbReclaim
$sbrOut = (& $stage2 interp build\sb_reclaim.nv --sandbox --mem-limit 8192) -join ""
if ($LASTEXITCODE -ne 0 -or $sbrOut -ne "sandbox_8kb=ok sum=1507390") { throw "Sandbox 8KB reclaim failed: $sbrOut" }
Write-Host "  $sbrOut"
Write-Host "PASS: Auto-reclaimed functions, arena {}, multi-slab OS VirtualFree & 8KB sandbox quota reclaim verified!"

Write-Host "`n=== 7c. Zero-Overhead impl Methods & Associated Functions Parity ==="
$im_i = (& $stage2 interp examples\impl_methods.nv) -join "`n"
$im_j = (& $stage2 jit    examples\impl_methods.nv) -join "`n"
& $stage2 aot examples\impl_methods.nv -o build\impl_aot.exe
$im_a = (& .\build\impl_aot.exe) -join "`n"
& $stage2 aot examples\impl_methods.nv --target c -o build\impl_c.c
cmd /c "call `"$vcvars`" >nul && cl /nologo /O2 /W3 /Fo:build\ /Fe:build\impl_c.exe build\impl_c.c >nul"
$im_c = (& .\build\impl_c.exe) -join "`n"
if ($im_i -ne $im_j -or $im_i -ne $im_a -or $im_i -ne $im_c) {
    throw "impl_methods parity mismatch across Interp/JIT/AOT/C99!"
}
& $stage2 test examples\impl_methods.nv --sandbox --json-diag | Out-Null
if ($LASTEXITCODE -ne 0) { throw "impl_methods sandbox tests failed!" }
& $stage2 test examples\impl_methods.nv --jit | Out-Null
if ($LASTEXITCODE -ne 0) { throw "impl_methods jit tests failed!" }
Write-Host "  $im_a"
Write-Host "PASS: impl methods (struct & enum, Self, chaining, UFCS, zero header) verified across all backends!"

Write-Host "`n=== 8. AI-Native Sandbox, Quotas, Safety Guards, Inline Tests & JSON Diag ==="
$tj2 = (& $stage2 test tests\inline_tests.nv --sandbox --fuel 50000 --mem-limit 65536 --json-diag) -join ""
$parsedTest = $tj2 | ConvertFrom-Json
if (-not $parsedTest.ok -or $parsedTest.passed -ne 3 -or $parsedTest.failed -ne 0) {
    throw "Expected 3 passed inline tests, got: $tj2"
}
Write-Host "  Inline tests JSON: $tj2"

& $stage2 test tests\inline_tests.nv --jit | Out-Null
if ($LASTEXITCODE -ne 0) { throw "nova test --jit failed!" }

$trapCases = @(
    @{ name = "fuel";      code = 'fn main() { let i = 0; while true { i += 1; } }';                  flags = @("--fuel", "500");                       expect = "E_FUEL_EXCEEDED" },
    @{ name = "mem_limit"; code = 'fn main() { let a: [int] = []; for i in 0..500 { push(a, i); } }'; flags = @("--mem-limit", "1024");                 expect = "E_MEM_LIMIT" },
    @{ name = "sb_read";   code = 'fn main() { let s = read_file("README.md"); println(s); }';        flags = @("--sandbox");                           expect = "E_SANDBOX_DENIED" },
    @{ name = "sb_trav";   code = 'fn main() { let s = read_file("examples/../README.md"); println(s); }'; flags = @("--sandbox", "--allow-read", "examples"); expect = "E_SANDBOX_DENIED" },
    @{ name = "sb_write";  code = 'fn main() { write_file("build/evil.txt", "x"); }';                 flags = @("--sandbox");                           expect = "E_SANDBOX_DENIED" },
    @{ name = "div_zero";  code = 'fn main() { let x = 0; println_int(10 / x); }';                    flags = @();                                      expect = "E_DIV_ZERO" },
    @{ name = "arr_oob";   code = 'fn main() { let a = [1, 2, 3]; println_int(a[5]); }';              flags = @();                                      expect = "E_INDEX_OOB" },
    @{ name = "assert_f";  code = 'fn main() { assert(1 == 2, "math broken"); }';                     flags = @();                                      expect = "E_ASSERT_FAIL" }
)
foreach ($tc in $trapCases) {
    $tmp = "build\trap_$($tc.name).nv"
    Set-Content -Path $tmp -Value $tc.code
    $errJson = (& $stage2 interp $tmp @($tc.flags) --json-diag 2>&1) -join ""
    $rc = $LASTEXITCODE
    if ($rc -ne 2) { throw "Trap '$($tc.name)' expected rc=2, got $rc ($errJson)" }
    $obj = $errJson | ConvertFrom-Json
    if ($obj.ok -ne $false -or $obj.code -ne $tc.expect) {
        throw "Trap '$($tc.name)' expected code=$($tc.expect), got: $errJson"
    }
}

Set-Content -Path "build\sb_allow_ok.nv" -Value 'fn main() { let s = read_file("examples/hello.nv"); assert(len(s) > 0); println("allow_read=ok"); }'
$allowOut = (& $stage2 interp build\sb_allow_ok.nv --sandbox --allow-read examples) -join ""
if ($LASTEXITCODE -ne 0 -or $allowOut -ne "allow_read=ok") { throw "Whitelisted --allow-read failed: $allowOut" }

Set-Content -Path "build\diag_bad.nv" -Value 'fn main() { let x: int = "oops"; }'
$diagJson = (& $stage2 check build\diag_bad.nv --json-diag 2>&1) -join ""
if ($LASTEXITCODE -eq 0) { throw "Expected diag_bad.nv to fail check" }
$diagObj = $diagJson | ConvertFrom-Json
if ($diagObj.ok -ne $false -or $diagObj.line -ne 1) { throw "Bad JSON diag: $diagJson" }
Write-Host "  Compile JSON diag: $diagJson"

Set-Content -Path "build\mixed_tests.nv" -Value @'
test "will pass 1" { assert(2 + 2 == 4); }
test "will fail assert" { assert(2 + 2 == 5, "bad sum"); }
test "will trap oob" { let a = [10]; let x = a[9]; assert(x == 0); }
test "will pass 2" { assert(true); }
'@
$mtJson = (& $stage2 test build\mixed_tests.nv --sandbox --fuel 10000 --json-diag) -join ""
if ($LASTEXITCODE -ne 1) { throw "mixed_tests expected exit code 1" }
$mtObj = $mtJson | ConvertFrom-Json
if ($mtObj.passed -ne 2 -or $mtObj.failed -ne 2 -or $mtObj.tests[1].code -ne "E_ASSERT_FAIL" -or $mtObj.tests[2].code -ne "E_INDEX_OOB") {
    throw "Unexpected mixed_tests JSON: $mtJson"
}
Write-Host "PASS: All sandbox, fuel, mem-limit, traversal, OOB, div-zero, assert, inline-test & JSON-diag tests passed!"

Write-Host "`n=== 9. Performance Benchmark (Interp vs Baseline vs Track 4 vs Track 2 C99) ==="
Write-Host -NoNewline "[Interp      ] "
& $stage2 interp examples\bench.nv
Write-Host -NoNewline "[JIT --no-opt] "
& $stage2 jit examples\bench.nv --no-opt
Write-Host -NoNewline "[JIT Track 4 ] "
& $stage2 jit examples\bench.nv
& $stage2 aot examples\bench.nv --no-opt -o build\bench_noopt.exe
& $stage2 aot examples\bench.nv -o build\bench.exe
& $stage2 aot examples\bench.nv --target c -o build\bench.c
cmd /c "call `"$vcvars`" >nul && cl /nologo /O2 /W3 /Fo:build\ /Fe:build\bench_c.exe build\bench.c >nul"
Write-Host -NoNewline "[AOT --no-opt] "
& .\build\bench_noopt.exe
Write-Host -NoNewline "[AOT Track 4 ] "
& .\build\bench.exe
Write-Host -NoNewline "[C99 Track 2 ] "
& .\build\bench_c.exe
