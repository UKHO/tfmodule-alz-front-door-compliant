#Requires -Version 7.4
<#
.SYNOPSIS
    Runs Layer 1 (plan-only) Terraform tests for every module that has them.
.DESCRIPTION
    For each module in the modules/ directory that contains a tests/plan/ folder, runs
    'terraform init -backend=false' then 'terraform test -test-directory=tests/plan'.
    Plan tests use mock providers, so no Azure credentials are required.
    Exits non-zero if any module's tests fail.
.PARAMETER ModulesDir
    Path to the directory containing Terraform modules. Defaults to modules/ relative to the scripts directory.
.EXAMPLE
    ./Invoke-PlanTests.ps1
    ./Invoke-PlanTests.ps1 -ModulesDir /path/to/modules
#>
[CmdletBinding()]
param(
    [string]$ModulesDir = (Join-Path $PSScriptRoot ".." "modules")
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$ModulesDir = Resolve-Path $ModulesDir
$failed = $false
$ran = 0

foreach ($moduleDir in (Get-ChildItem -Path $ModulesDir -Directory)) {
    $planTestsDir = Join-Path $moduleDir.FullName "tests" "plan"
    if (-not (Test-Path $planTestsDir)) {
        Write-Host "==> plan tests: $($moduleDir.Name) (none, skipped)" -ForegroundColor Gray
        continue
    }

    Write-Host "==> plan tests: $($moduleDir.Name)" -ForegroundColor Cyan

    Write-Host "    Initialising (no backend)..." -ForegroundColor Gray
    terraform -chdir="$($moduleDir.FullName)" init -backend=false -input=false

    if ($LASTEXITCODE -ne 0) {
        Write-Host "plan tests: FAIL (init failed for $($moduleDir.Name))" -ForegroundColor Red
        $failed = $true
        continue
    }

    terraform -chdir="$($moduleDir.FullName)" test -test-directory="tests/plan"

    if ($LASTEXITCODE -ne 0) {
        Write-Host "plan tests: FAIL ($($moduleDir.Name))" -ForegroundColor Red
        $failed = $true
        continue
    }

    $ran++
    Write-Host "plan tests: PASS ($($moduleDir.Name))" -ForegroundColor Green
}

if ($failed) {
    exit 1
}

Write-Host "plan tests: $ran module(s) tested" -ForegroundColor Green
exit 0
