<#
.SYNOPSIS
  Launch parallel AI scale & responsive UI tests against ANY project (registered in projects.json,
  any GitHub repo, any prebuilt APK URL, or any mobile web URL).

.EXAMPLE
  .\run-scale-test.ps1 -List
  .\run-scale-test.ps1 -Project ezypas
  .\run-scale-test.ps1 -Project ezypos -Preset scale-android
  .\run-scale-test.ps1 -Project ezypas -SyncDotEnvFromProject
  .\run-scale-test.ps1 -Repo "owner/my-new-app" -AppId "com.owner.newapp"
  .\run-scale-test.ps1 -ApkUrl "https://.../EzyPAS-App-1.0.0.apk" -AppId "com.example.ezypas"
  .\run-scale-test.ps1 -WebUrl "https://staging.example.com" -WebPersonas "tom,amelie"
#>
param(
    [string]$Project = "",
    [string]$Preset = "scale-quick",
    [string]$Repo = "",
    [string]$Ref = "",
    [string]$AppId = "",
    [string]$AppDir = ".",
    [string]$Framework = "auto",
    [string]$FlutterVersion = "",
    [string]$ApkUrl = "",
    [string]$WebUrl = "",
    [string]$AndroidPersonas = "",
    [string]$IosPersonas = "",
    [string]$WebPersonas = "",
    [string]$Brief = "",
    [string]$Model = "",
    [string]$LlmBaseUrl = "",
    [string]$BuildArgs = "",
    [switch]$RecordVideo,
    [switch]$SyncDotEnvFromProject,
    [switch]$List,
    [switch]$DryRun
)

$ErrorActionPreference = "Continue"
Set-Location -Path $PSScriptRoot

if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
    $ghCandidate = @("$env:ProgramFiles\GitHub CLI\gh.exe", "${env:ProgramFiles(x86)}\GitHub CLI\gh.exe", "$env:LOCALAPPDATA\Programs\GitHub CLI\gh.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($ghCandidate) { $env:PATH = "$(Split-Path $ghCandidate);$env:PATH" }
}

$configPath = Join-Path $PSScriptRoot "projects.json"
$config = Get-Content -Path $configPath -Raw | ConvertFrom-Json

if ($List) {
    Write-Host "`n=== Registered Projects (projects.json) ===" -ForegroundColor Cyan
    foreach ($prop in $config.projects.PSObject.Properties) {
        $p = $prop.Value
        Write-Host ("  {0,-16} -> {1} ({2}) | app_id: {3}" -f $prop.Name, $p.source_repo, $p.ref, $p.app_id)
    }
    Write-Host "`n=== Scale & Exploration Presets ===" -ForegroundColor Cyan
    foreach ($prop in $config.presets.PSObject.Properties) {
        $pr = $prop.Value
        Write-Host ("  {0,-21} -> android: [{1}] | ios: [{2}] | brief: {3}" -f $prop.Name, $pr.android_personas, $pr.ios_personas, $pr.brief)
        Write-Host ("                        {0}" -f $pr.description) -ForegroundColor DarkGray
    }
    Write-Host "`nAd-hoc usage for ANY other project:" -ForegroundColor Yellow
    Write-Host "  .\run-scale-test.ps1 -Repo owner/repo -AppId com.company.app"
    Write-Host "  .\run-scale-test.ps1 -ApkUrl https://.../app.apk -AppId com.company.app`n"
    exit 0
}

# 1. Resolve Preset defaults
$presetObj = $config.presets.$Preset
if (-not $presetObj) {
    Write-Error "Unknown preset '$Preset'. Run .\run-scale-test.ps1 -List to see available presets."
    exit 1
}
if (-not $AndroidPersonas) { $AndroidPersonas = $presetObj.android_personas }
if (-not $IosPersonas)     { $IosPersonas     = $presetObj.ios_personas }
if (-not $Brief)           { $Brief           = $presetObj.brief }

# 2. Resolve Project defaults (if -Project was provided)
$localProjectPath = ""
if ($Project) {
    $projObj = $config.projects.$Project
    if (-not $projObj) {
        Write-Error "Project '$Project' is not in projects.json. Add it to projects.json or pass -Repo / -ApkUrl and -AppId directly."
        exit 1
    }
    if (-not $Repo -and -not $ApkUrl) { $Repo = $projObj.source_repo }
    if (-not $Ref -and $projObj.ref)  { $Ref  = $projObj.ref }
    if (-not $AppId)                  { $AppId = $projObj.app_id }
    if ($Framework -eq "auto" -and $projObj.framework) { $Framework = $projObj.framework }
    if ($projObj.local_path)          { $localProjectPath = $projObj.local_path }
}

# Web-only mode adjustments
if ($WebUrl) {
    if (-not $WebPersonas) { $WebPersonas = "tom,amelie" }
    if (-not $PSBoundParameters.ContainsKey("AndroidPersonas")) { $AndroidPersonas = "none" }
    if (-not $PSBoundParameters.ContainsKey("IosPersonas"))     { $IosPersonas     = "none" }
} elseif (-not $Repo -and -not $ApkUrl) {
    Write-Error "Specify -Project <name>, -Repo <owner/repo>, -ApkUrl <https://...>, or -WebUrl <https://...>. Run with -List to view presets."
    exit 1
}

if (-not $WebUrl -and -not $AppId) {
    $AppId = "com.example.app"
}

# Resolve hub repository from origin remote (ignoring any upstream remote)
$hubRepo = ""
$originUrl = (git remote get-url origin 2>$null)
if ($originUrl) { $originUrl = $originUrl.Trim() }
if ($originUrl -match "github\.com[:/]([^/]+/[^/.]+?)(?:\.git)?$") {
    $hubRepo = $Matches[1]
}

if (-not $DryRun) {
    if (-not $hubRepo -or $hubRepo -eq "pierridotite/mobile-agent-testers") {
        Write-Host "`n[SETUP REQUIRED] Your hub repo still points to upstream ($originUrl)." -ForegroundColor Yellow
        Write-Host "Run setup-hub.cmd once first to create your own GitHub tester repo & encryption key:" -ForegroundColor Cyan
        Write-Host "  .\setup-hub.cmd`n" -ForegroundColor White
        exit 1
    }
    $repoSecrets = ((gh secret list -R $hubRepo --json name -q ".[].name" 2>$null) -split "`r?`n") | Where-Object { $_ }
    if (-not $Model) {
        $hasClaude = ($repoSecrets -contains "CLAUDE_CODE_OAUTH_TOKEN") -or ($repoSecrets -contains "ANTHROPIC_API_KEY")
        if (-not $hasClaude) {
            if ($repoSecrets -contains "GEMINI_API_KEY") {
                $Model = "gemini"
                Write-Host "[Auto-Model] Detected GEMINI_API_KEY on $hubRepo -> using -Model gemini" -ForegroundColor DarkCyan
            } elseif ($repoSecrets -contains "OPENAI_API_KEY") {
                $Model = "codex"
                Write-Host "[Auto-Model] Detected OPENAI_API_KEY on $hubRepo -> using -Model codex" -ForegroundColor DarkCyan
            }
        }
    }
    if ($Repo -and (-not $ApkUrl) -and ($repoSecrets -notcontains "SOURCE_REPO_TOKEN")) {
        $targetVis = (gh repo view $Repo --json visibility -q .visibility 2>$null)
        if ($targetVis -eq "PRIVATE") {
            Write-Host "`n[BLOCKED] '$Repo' is a PRIVATE GitHub repository, and SOURCE_REPO_TOKEN is not set on $hubRepo." -ForegroundColor Yellow
            Write-Host "Either:" -ForegroundColor Cyan
            Write-Host "  1) Re-run .\setup-hub.cmd and set a read-only GitHub PAT as SOURCE_REPO_TOKEN, OR"
            Write-Host "  2) Test via a prebuilt APK URL: .\run-scale-test.cmd -ApkUrl 'https://.../app.apk' -AppId '$AppId'`n"
            exit 1
        }
    }
}

# 3. Optional: Sync local .env from project workspace to GitHub Secret APP_DOTENV
if ($SyncDotEnvFromProject) {
    if (-not $localProjectPath) {
        Write-Error "-SyncDotEnvFromProject requires a project with 'local_path' in projects.json."
        exit 1
    }
    $envFile = Join-Path $localProjectPath ".env"
    if (-not (Test-Path $envFile)) {
        Write-Error "No .env found at $envFile"
        exit 1
    }
    $envContent = Get-Content -Path $envFile -Raw
    $activeEnvLines = (Get-Content -Path $envFile | Where-Object { $_ -notmatch "^\s*#" }) -join "`n"
    if ($activeEnvLines -match "127\.0\.0\.1|localhost|10\.0\.2\.2|192\.168\.") {
        Write-Warning "$envFile has an active local/LAN URL. Cloud GitHub Actions emulators cannot reach your local LAN!"
        $cont = Read-Host "Continue uploading APP_DOTENV anyway? (y/N)"
        if ($cont -notmatch "^[Yy]") { exit 1 }
    }
    if (-not $DryRun) {
        $envContent | gh secret set APP_DOTENV -R $hubRepo
        if ($LASTEXITCODE -ne 0) { Write-Error "Failed to set APP_DOTENV on $hubRepo"; exit 1 }
        Write-Host "[OK] Uploaded $envFile to GitHub Secret APP_DOTENV on $hubRepo." -ForegroundColor Green
    }
    Remove-Variable envContent
}

# 4. Assemble workflow_dispatch inputs
$wfArgs = @("workflow", "run", "agent-testers.yml")
if ($hubRepo) { $wfArgs += @("-R", $hubRepo) }
$wfArgs += @("-f", "android_personas=$AndroidPersonas")
$wfArgs += @("-f", "ios_personas=$IosPersonas")
$wfArgs += @("-f", "brief=$Brief")

if ($WebUrl) {
    $wfArgs += @("-f", "web_personas=$WebPersonas", "-f", "web_url=$WebUrl")
} else {
    $wfArgs += @("-f", "app_id=$AppId")
    if ($ApkUrl) {
        if ($ApkUrl -notmatch "^https://[^\s'""]+$") {
            Write-Error "-ApkUrl must be a clean https:// URL without spaces or quotes."
            exit 1
        }
        $wfArgs += @("-f", "app_dir=.")
        $wfArgs += @("-f", "android_build=curl -fsSL --retry 3 '$ApkUrl' -o prebuilt.apk")
        $wfArgs += @("-f", "apk_path=prebuilt.apk")
    } else {
        $wfArgs += @("-f", "source_repo=$Repo")
        $wfArgs += @("-f", "app_dir=$AppDir")
        $wfArgs += @("-f", "framework=$Framework")
        if ($Ref) { $wfArgs += @("-f", "ref=$Ref") }
        if (-not $FlutterVersion -and ($Framework -in @("auto", "flutter"))) {
            $flCmd = (Get-Command flutter -ErrorAction SilentlyContinue).Source
            if ($flCmd) {
                $verJsonPath = Join-Path (Split-Path (Split-Path $flCmd)) "bin\cache\flutter.version.json"
                if (Test-Path $verJsonPath) {
                    $verObj = Get-Content $verJsonPath -Raw | ConvertFrom-Json
                    if ($verObj.flutterVersion -match "^[0-9]+\.[0-9]+\.[0-9]+$") {
                        $FlutterVersion = $verObj.flutterVersion
                    }
                }
            }
        }
        if ($FlutterVersion -and (-not $DryRun) -and $hubRepo) {
            $curVar = (gh variable get FLUTTER_VERSION -R $hubRepo 2>$null)
            if ($curVar) { $curVar = $curVar.Trim() }
            if ($curVar -ne $FlutterVersion) {
                gh variable set FLUTTER_VERSION --body $FlutterVersion -R $hubRepo *> $null
            }
        }
    }
}

if ($Model)       { $wfArgs += @("-f", "model=$Model") }
if ($LlmBaseUrl)  { $wfArgs += @("-f", "llm_base_url=$LlmBaseUrl") }
if ($BuildArgs)   { $wfArgs += @("-f", "build_args=$BuildArgs") }
if ($RecordVideo) { $wfArgs += @("-f", "record_video=true") }

Write-Host "`n=== Triggering Mobile Agent Scale Test ===" -ForegroundColor Cyan
Write-Host "Target:           $(if ($WebUrl) { $WebUrl } elseif ($ApkUrl) { $ApkUrl } else { "$Repo ($Ref)" })"
Write-Host "App ID:           $AppId"
Write-Host "Preset / Brief:   $Preset ($Brief)"
if ($FlutterVersion) { Write-Host "Flutter SDK Pin:  $FlutterVersion (matched to local SDK)" }
Write-Host "Android Personas: $AndroidPersonas"
Write-Host "iOS Personas:     $IosPersonas"
if ($Model) { Write-Host "Model Override:   $Model" }

if ($DryRun) {
    Write-Host "`n[DryRun] gh $($wfArgs -join ' ')" -ForegroundColor Yellow
    exit 0
}

& gh @wfArgs
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Start-Sleep -Seconds 3
$runId = (gh run list -R $hubRepo --workflow agent-testers.yml -L 1 --json databaseId -q ".[0].databaseId" 2>$null)
Write-Host "`n[STARTED] GitHub Actions Run ID: $runId" -ForegroundColor Green
Write-Host "Watch live progress:   gh run watch $runId -R $hubRepo"
Write-Host "Collect & open report: .\collect-run.cmd -RunId $runId -Dashboard"
