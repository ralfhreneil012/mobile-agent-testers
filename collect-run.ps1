<#
.SYNOPSIS
  Download, decrypt, and summarize screenshots & bug reports from a mobile-agent-testers run on Windows.
  Optionally opens the interactive screen-map dashboard in your browser.

.EXAMPLE
  .\collect-run.ps1
  .\collect-run.ps1 -RunId 12345678901 -Dashboard
#>
param(
    [string]$RunId = "",
    [switch]$Dashboard
)

$ErrorActionPreference = "Continue"
Set-Location -Path $PSScriptRoot

if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
    $ghCandidate = @("$env:ProgramFiles\GitHub CLI\gh.exe", "${env:ProgramFiles(x86)}\GitHub CLI\gh.exe", "$env:LOCALAPPDATA\Programs\GitHub CLI\gh.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($ghCandidate) { $env:PATH = "$(Split-Path $ghCandidate);$env:PATH" }
}

$bashCandidates = @(
    "$env:ProgramFiles\Git\bin\bash.exe",
    "$env:ProgramFiles\Git\usr\bin\bash.exe"
)
$bashExe = $bashCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $bashExe) {
    Write-Error "Git Bash not found. Install Git for Windows (winget install --id Git.Git)."
    exit 1
}

$upstreamUrl = (git remote get-url upstream 2>$null)
if ($upstreamUrl -match "pierridotite/mobile-agent-testers") {
    git remote remove upstream 2>$null
}
$originUrl = (git remote get-url origin 2>$null)
if ($originUrl -and ($originUrl.Trim() -match "github\.com[:/]([^/]+/[^/.]+?)(?:\.git)?$")) {
    $hubRepo = $Matches[1]
    gh repo set-default $hubRepo *> $null
}

if (-not $RunId) {
    Write-Host "Fetching latest agent-testers.yml run ID..." -ForegroundColor Cyan
    $RunId = (gh run list --workflow agent-testers.yml -L 1 --json databaseId -q ".[0].databaseId").Trim()
    if (-not $RunId) {
        Write-Error "No workflow runs found for agent-testers.yml."
        exit 1
    }
}

# Ensure python3 resolves cleanly inside Git Bash on Windows (bypassing Microsoft Store python3 stub)
$pyCmd = Get-Command python -ErrorAction SilentlyContinue
$shimDir = Join-Path $env:TEMP "mat-py3-shim"
if ($pyCmd) {
    New-Item -ItemType Directory -Force -Path $shimDir | Out-Null
    $pyPosix = ($pyCmd.Source -replace "\\", "/") -replace "^([A-Za-z]):", { "/" + $_.Groups[1].Value.ToLower() }
    $shimContent = "#!/usr/bin/env bash`nexec `"$pyPosix`" `"`$@`"`n"
    [System.IO.File]::WriteAllText((Join-Path $shimDir "python3"), $shimContent, (New-Object System.Text.UTF8Encoding($false)))
    $env:PATH = "$shimDir;$env:PATH"
}

Write-Host "Downloading and decrypting results for run $RunId..." -ForegroundColor Cyan
& $bashExe "scripts/collect.sh" $RunId
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

$summaryFile = Join-Path $PSScriptRoot "runs\$RunId\SUMMARY.md"
if (Test-Path $summaryFile) {
    Write-Host "`n[OK] Consolidated Report: $summaryFile" -ForegroundColor Green
}

if ($Dashboard -and $pyCmd) {
    Write-Host "Starting local visual screen-map dashboard..." -ForegroundColor Cyan
    & $pyCmd.Source "scripts/dashboard.py" "runs/$RunId"
}
