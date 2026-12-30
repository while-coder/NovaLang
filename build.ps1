param(
    [Parameter(Position=0)]
    [string]$Action = "bootstrap"
)

$ErrorActionPreference = "Stop"

$seed = ".\bootstrap\nova.exe"
if (-not (Test-Path $seed)) {
    throw "Missing bootstrap seed compiler: $seed"
}

switch ($Action) {
    "bootstrap" {
        New-Item -ItemType Directory -Force "build" | Out-Null
        Write-Host "=== Seed (bootstrap\nova.exe) -> Stage 1 ==="
        & $seed aot src_nova\main.nv -o build\stage1.exe
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

        Write-Host "=== Stage 1 -> Stage 2 ==="
        & .\build\stage1.exe aot src_nova\main.nv -o build\stage2.exe
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

        Write-Host "=== Stage 2 -> Stage 3 ==="
        & .\build\stage2.exe aot src_nova\main.nv -o build\stage3.exe
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

        $h1 = (Get-FileHash build\stage1.exe -Algorithm SHA256).Hash
        $h2 = (Get-FileHash build\stage2.exe -Algorithm SHA256).Hash
        $h3 = (Get-FileHash build\stage3.exe -Algorithm SHA256).Hash
        Write-Host "Stage 1 SHA256: $h1"
        Write-Host "Stage 2 SHA256: $h2"
        Write-Host "Stage 3 SHA256: $h3"
        if ($h2 -eq $h3) {
            Copy-Item build\stage2.exe build\nova.exe -Force
            Write-Host "SUCCESS: Stage 2 == Stage 3 bit-for-bit identical self-hosting fixpoint! Output: build\nova.exe"
        } else {
            throw "FAILED: Stage 2 != Stage 3!"
        }
    }
    "promote" {
        if (-not (Test-Path "build\nova.exe")) {
            throw "Run .\build.ps1 bootstrap first"
        }
        Copy-Item build\nova.exe bootstrap\nova.exe -Force
        $h = (Get-FileHash bootstrap\nova.exe -Algorithm SHA256).Hash
        Write-Host "Promoted build\nova.exe -> bootstrap\nova.exe (SHA256=$h)"
    }
    default {
        Write-Host "Usage: .\build.ps1 [bootstrap|promote]"
    }
}
