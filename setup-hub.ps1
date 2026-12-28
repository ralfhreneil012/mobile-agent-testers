<#
.SYNOPSIS
  Multi-project & multi-provider setup for D:\Rap\mobile-agent-testers.
  Configures your own GitHub tester hub repo, RSA-4096 encryption keys, AI provider secret
  (Claude, Anthropic API, Gemini CLI, OpenAI Codex, or OpenRouter/OpenCode), and optional
  read-only SOURCE_REPO_TOKEN for testing private repositories.
#>
param(
    [string]$RepoName = "mobile-agent-testers",
    [ValidateSet("public", "private")]
    [string]$Visibility = "public"
)

$ErrorActionPreference = "Continue"
Set-Location -Path $PSScriptRoot

# 1. Ensure Git & GitHub CLI (gh) are available
if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    Write-Host "[ERROR] Git is not installed. Run: winget install --id Git.Git" -ForegroundColor Red
    exit 1
}

if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
    $ghCandidates = @(
        "$env:ProgramFiles\GitHub CLI\gh.exe",
        "${env:ProgramFiles(x86)}\GitHub CLI\gh.exe",
        "$env:LOCALAPPDATA\Programs\GitHub CLI\gh.exe"
    )
    $foundGh = $ghCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($foundGh) {
        $env:PATH = "$(Split-Path $foundGh);$env:PATH"
    } else {
        Write-Host "[MISSING] GitHub CLI (gh) is not installed." -ForegroundColor Yellow
        $install = Read-Host "Install GitHub CLI now via winget? (Y/n)"
        if ($install -eq "" -or $install -match "^[Yy]") {
            winget install --id GitHub.cli -e --accept-package-agreements --accept-source-agreements
            $foundGh = $ghCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
            if ($foundGh) { $env:PATH = "$(Split-Path $foundGh);$env:PATH" }
        }
        if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
            Write-Host "Please restart PowerShell after installing gh, then re-run .\setup-hub.ps1" -ForegroundColor Yellow
            exit 1
        }
    }
}

gh auth status *> $null
if ($LASTEXITCODE -ne 0) {
    Write-Host "`nSigning in to GitHub CLI..." -ForegroundColor Cyan
    gh auth login
    if ($LASTEXITCODE -ne 0) { exit 1 }
}

# 2. Point origin to YOUR GitHub repository (not upstream pierridotite/mobile-agent-testers)
$originUrl = (git remote get-url origin 2>$null)
if ($originUrl -match "pierridotite/mobile-agent-testers") {
    $ghUser = (gh api user -q .login).Trim()
    $targetRepo = "$ghUser/$RepoName"
    Write-Host "`nCurrent origin points to upstream ($originUrl)." -ForegroundColor Yellow
    Write-Host "Tip: A PUBLIC tester repo gets free GitHub Actions runners, and all APKs, build logs, screenshots & reports are RSA-4096 encrypted before upload." -ForegroundColor Cyan
    $visInput = Read-Host "Create/use '$targetRepo' as [public] or [private]? (default: $Visibility)"
    if ($visInput -in @("public", "private")) { $Visibility = $visInput }

    git remote remove origin
    gh repo view $targetRepo *> $null
    if ($LASTEXITCODE -ne 0) {
        Write-Host "Creating GitHub repository $targetRepo ($Visibility)..." -ForegroundColor Cyan
        gh repo create $targetRepo "--$Visibility" --source=. --remote=origin
        if ($LASTEXITCODE -ne 0) { exit 1 }
    } else {
        git remote add origin "https://github.com/$targetRepo.git"
    }
}

# Remove any leftover 'upstream' remote so gh CLI never defaults to pierridotite/mobile-agent-testers
$upstreamUrl = (git remote get-url upstream 2>$null)
if ($upstreamUrl -match "pierridotite/mobile-agent-testers") {
    git remote remove upstream 2>$null
}

$originUrl = (git remote get-url origin 2>$null).Trim()
if ($originUrl -match "github\.com[:/]([^/]+/[^/.]+?)(?:\.git)?$") {
    $repo = $Matches[1]
} else {
    $repo = (gh repo view --json nameWithOwner -q .nameWithOwner).Trim()
}
gh repo set-default $repo *> $null
Write-Host "`nConfiguring mobile-agent-testers hub for: $repo" -ForegroundColor Green

# 3. Locate OpenSSL (bundled with Git for Windows) & generate RSA-4096 keypair
$openssl = (Get-Command openssl -ErrorAction SilentlyContinue).Source
if (-not $openssl) {
    $gitDir = Split-Path (Split-Path (Get-Command git).Source)
    $openssl = @("$gitDir\usr\bin\openssl.exe", "$env:ProgramFiles\Git\usr\bin\openssl.exe") |
        Where-Object { Test-Path $_ } | Select-Object -First 1
}
if (-not $openssl) {
    Write-Error "openssl.exe not found. Ensure Git for Windows is installed."
    exit 1
}

$keyDir = Join-Path $HOME ".mobile-agent-testers"
New-Item -ItemType Directory -Force -Path $keyDir | Out-Null
$priv = Join-Path $keyDir (($repo -replace "/", "_") + ".pem")
$legacyUpstreamPriv = Join-Path $keyDir "pierridotite_mobile-agent-testers.pem"
if ((-not (Test-Path $priv)) -and (Test-Path $legacyUpstreamPriv) -and ($repo -ne "pierridotite/mobile-agent-testers")) {
    Move-Item -Path $legacyUpstreamPriv -Destination $priv -Force
    Write-Host "[OK] Migrated existing private decryption key to: $priv" -ForegroundColor Green
}
if (-not (Test-Path $priv)) {
    & $openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:4096 -out $priv 2>$null
    if ($LASTEXITCODE -ne 0) { Write-Host "[ERROR] Failed to generate RSA private key." -ForegroundColor Red; exit 1 }
    Write-Host "[OK] Created local private decryption key: $priv (NEVER share or commit this)" -ForegroundColor Green
} else {
    Write-Host "[OK] Existing local private decryption key found: $priv" -ForegroundColor Green
}
& $openssl pkey -in $priv -pubout -out results_public.pem 2>$null
if ($LASTEXITCODE -ne 0) { Write-Host "[ERROR] Failed to export public key." -ForegroundColor Red; exit 1 }

# 4. Set ARTIFACT_PASSPHRASE
$secrets = ((gh secret list -R $repo --json name -q ".[].name" 2>$null) -split "`r?`n") | Where-Object { $_ }
if ($secrets -notcontains "ARTIFACT_PASSPHRASE") {
    $bytes = New-Object byte[] 32
    [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    $passphrase = ($bytes | ForEach-Object { $_.ToString("x2") }) -join ""
    $passphrase | gh secret set ARTIFACT_PASSPHRASE -R $repo
    $setExit = $LASTEXITCODE
    Remove-Variable passphrase
    if ($setExit -ne 0) {
        Write-Host "[ERROR] Failed to set ARTIFACT_PASSPHRASE on $repo." -ForegroundColor Red
        exit 1
    }
    Write-Host "[OK] Secret ARTIFACT_PASSPHRASE configured on $repo." -ForegroundColor Green
}

# Helper for secure hidden secret input
function Set-HiddenSecret([string]$SecretName, [string]$PromptText) {
    $secure = Read-Host $PromptText -AsSecureString
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
    try {
        $plain = ([Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr)).Trim()
        if ($plain) {
            $plain | gh secret set $SecretName -R $repo
            if ($LASTEXITCODE -ne 0) {
                Write-Host "[ERROR] Failed to save secret $SecretName to $repo." -ForegroundColor Red
                return $false
            }
            Write-Host "[OK] Secret $SecretName saved to $repo." -ForegroundColor Green
            return $true
        }
        return $false
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
        if (Get-Variable plain -ErrorAction SilentlyContinue) { Remove-Variable plain }
    }
}

# 5. Configure AI Model Provider Secret
$aiSecrets = @("CLAUDE_CODE_OAUTH_TOKEN", "ANTHROPIC_API_KEY", "GEMINI_API_KEY", "OPENAI_API_KEY", "LLM_API_KEY")
$configuredAi = $aiSecrets | Where-Object { $secrets -contains $_ }
if ($configuredAi) {
    Write-Host "[OK] AI provider secret(s) already present: $($configuredAi -join ', ')" -ForegroundColor Green
    $reconfig = Read-Host "Add or update an AI provider secret anyway? (y/N)"
} else {
    $reconfig = "y"
}

if ($reconfig -match "^[Yy]") {
    Write-Host "`nSelect AI Provider for your mobile tester agents:" -ForegroundColor Cyan
    Write-Host "  1) Claude Pro/Max subscription token (CLAUDE_CODE_OAUTH_TOKEN via 'claude setup-token')"
    Write-Host "  2) Anthropic API Key (ANTHROPIC_API_KEY — default model: sonnet or haiku)"
    Write-Host "  3) Google Gemini API Key (GEMINI_API_KEY — run with -Model gemini)"
    Write-Host "  4) OpenAI API Key / Codex CLI (OPENAI_API_KEY — run with -Model codex)"
    Write-Host "  5) OpenRouter / OpenCode / Custom Anthropic-compatible API (LLM_API_KEY)"
    $choice = Read-Host "Choose 1-5"
    switch ($choice) {
        "1" { [void](Set-HiddenSecret "CLAUDE_CODE_OAUTH_TOKEN" "Paste CLAUDE_CODE_OAUTH_TOKEN (hidden)") }
        "2" { [void](Set-HiddenSecret "ANTHROPIC_API_KEY" "Paste ANTHROPIC_API_KEY (hidden)") }
        "3" { [void](Set-HiddenSecret "GEMINI_API_KEY" "Paste GEMINI_API_KEY (hidden)") }
        "4" { [void](Set-HiddenSecret "OPENAI_API_KEY" "Paste OPENAI_API_KEY (hidden)") }
        "5" { [void](Set-HiddenSecret "LLM_API_KEY" "Paste LLM_API_KEY (hidden)") }
    }
}

# 6. Optional SOURCE_REPO_TOKEN for testing private GitHub repos (ezypas, ezypos, kwikpos_lite, etc.)
if ($secrets -notcontains "SOURCE_REPO_TOKEN") {
    $ezypasVis = (gh repo view "ralfhreneil012/ezypas" --json visibility -q .visibility 2>$null)
    if ($ezypasVis -eq "PRIVATE") {
        Write-Host "`n[IMPORTANT] ralfhreneil012/ezypas is a PRIVATE GitHub repository!" -ForegroundColor Yellow
        Write-Host "GitHub Actions in $repo needs SOURCE_REPO_TOKEN to clone private app repos from source." -ForegroundColor Yellow
        Write-Host "Create a Fine-Grained Token at: https://github.com/settings/personal-access-tokens/new" -ForegroundColor Cyan
        Write-Host "  -> Repository access: select ezypas (and ezypos / ezyboh / etc.)"
        Write-Host "  -> Repository permissions -> Contents: Read-only"
    } else {
        Write-Host "`n[Optional] To build PRIVATE GitHub repositories from source, set a read-only SOURCE_REPO_TOKEN." -ForegroundColor Cyan
    }
    $addToken = Read-Host "Set SOURCE_REPO_TOKEN now? (y/N)"
    if ($addToken -match "^[Yy]") {
        [void](Set-HiddenSecret "SOURCE_REPO_TOKEN" "Paste read-only GitHub PAT for SOURCE_REPO_TOKEN (hidden)")
    }
}

# 7. Commit and push hub config + public encryption key
git add -A
git diff --cached --quiet
if ($LASTEXITCODE -ne 0) {
    git commit -m "Configure multi-project scale testing hub and results public key"
}
git push -u origin HEAD
if ($LASTEXITCODE -ne 0) {
    Write-Host "[ERROR] git push failed. Check your GitHub permissions and try again." -ForegroundColor Red
    exit 1
}

Write-Host "`n============================================================" -ForegroundColor Green
Write-Host " Multi-Project Scale Testing Hub Ready! ($repo)" -ForegroundColor Green
Write-Host "============================================================" -ForegroundColor Green
Write-Host "Examples:"
Write-Host "  .\run-scale-test.ps1 -List"
Write-Host "  .\run-scale-test.ps1 -Project ezypas"
Write-Host "  .\run-scale-test.ps1 -Project ezypos -Preset scale-android"
Write-Host "  .\run-scale-test.ps1 -ApkUrl 'https://.../app-release.apk' -AppId 'com.example.ezypas'"
Write-Host "  .\collect-run.ps1 -Dashboard"
