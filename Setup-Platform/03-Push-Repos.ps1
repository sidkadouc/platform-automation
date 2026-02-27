<#
.SYNOPSIS
    Pushes local repo contents to the Azure DevOps repos.

.DESCRIPTION
    - ProjectTemplates/  → ProjectTemplates / AI-Landing-Zone repo
    - PlatformManagement/ → PlatformManagement / Platform repo

    Uses git + the PAT for authentication. Creates the repos if needed via az CLI.
#>

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\config.ps1"

# Resolve PAT for git credential
$pat = $env:AZURE_DEVOPS_EXT_PAT
if (-not $pat) { throw "AZURE_DEVOPS_EXT_PAT is required." }

# Build plain clone URL: https://dev.azure.com/org/project/_git/repo
function Get-PlainGitUrl {
  param([string]$Project, [string]$Repo)
  $orgBase = $AdoOrgUrl.TrimEnd('/')
  return "${orgBase}/${Project}/_git/${Repo}"
}

# Build the base64-encoded authorization header for git
function Get-GitAuthHeader {
  $b64 = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes(":$pat"))
  return "AUTHORIZATION: Basic $b64"
}

function Ensure-RepoExists {
  param([string]$Project, [string]$RepoName)

  $existing = az repos show --repository $RepoName --project $Project -o json 2>$null | ConvertFrom-Json
  if ($existing) {
    Write-Host "  [i] Repo '$RepoName' already exists in $Project" -ForegroundColor Yellow
    return
  }

  Write-Host "  Creating repo: $RepoName in $Project ..." -ForegroundColor Cyan
  az repos create --name $RepoName --project $Project -o json | Out-Null
  Write-Host "  [+] Created repo: $RepoName" -ForegroundColor Green
}

function Push-LocalToRemote {
  param(
    [string]$LocalPath,
    [string]$Project,
    [string]$RepoName,
    [string]$CommitMessage = "Initial commit from Setup-Platform bootstrap"
  )

  $remoteUrl = Get-PlainGitUrl -Project $Project -Repo $RepoName
  $authHeader = Get-GitAuthHeader
  $tempDir = Join-Path $env:TEMP "push-$(Get-Random)"

  Write-Host "  Preparing push: $LocalPath → $Project/$RepoName" -ForegroundColor Gray

  # Copy source to temp (to avoid touching the original .git)
  Copy-Item -Path $LocalPath -Destination $tempDir -Recurse -Force

  Push-Location $tempDir
  try {
    # Clean any existing .git
    if (Test-Path ".git") { Remove-Item -Recurse -Force ".git" }

    git init --initial-branch=main 2>&1 | Out-Null
    git config user.email "platform-bootstrap@ingenico.com"
    git config user.name "Platform Bootstrap"
    git add -A
    git commit -m $CommitMessage 2>&1 | Out-Null

    # Force push (initial seed — overwrites empty repo)
    Write-Host "  Pushing to $Project/$RepoName ..." -ForegroundColor Cyan
    git remote add origin $remoteUrl
    # Use extraheader for auth and disable credential helper to avoid interference
    $env:GIT_CONFIG_NOSYSTEM = "1"
    $pushOutput = git -c "credential.helper=" -c "http.extraheader=$authHeader" push -u origin main --force 2>&1
    $env:GIT_CONFIG_NOSYSTEM = $null
    
    if ($LASTEXITCODE -ne 0) {
      Write-Host "  [!] git push output: $pushOutput" -ForegroundColor Yellow
      throw "git push failed with exit code $LASTEXITCODE"
    }

    Write-Host "  [+] Pushed successfully ✓" -ForegroundColor Green
  }
  finally {
    Pop-Location
    Remove-Item -Recurse -Force $tempDir -ErrorAction SilentlyContinue
  }
}

Write-Host ""

# ---- 1. ProjectTemplates / AI-Landing-Zone ----
Write-Host "[1/2] Push ProjectTemplates → $TemplatesProjectName/$TemplatesRepoName" -ForegroundColor Cyan

Ensure-RepoExists -Project $TemplatesProjectName -RepoName $TemplatesRepoName

# If the default repo has same name as project AND it's different from our target repo, delete it to avoid confusion
$defaultRepo = az repos show --repository $TemplatesProjectName --project $TemplatesProjectName -o json 2>$null | ConvertFrom-Json
if ($defaultRepo -and $defaultRepo.name -eq $TemplatesProjectName -and $TemplatesRepoName -ne $TemplatesProjectName) {
  Write-Host "  Deleting default repo '$TemplatesProjectName' (replaced by $TemplatesRepoName)" -ForegroundColor Gray
  az repos delete --id $defaultRepo.id --project $TemplatesProjectName --yes 2>$null
}

Push-LocalToRemote `
  -LocalPath $TemplatesLocalPath `
  -Project $TemplatesProjectName `
  -RepoName $TemplatesRepoName

Write-Host ""

# ---- 2. PlatformManagement / Platform ----
Write-Host "[2/2] Push PlatformManagement → $PlatformProjectName/$PlatformRepoName" -ForegroundColor Cyan

Ensure-RepoExists -Project $PlatformProjectName -RepoName $PlatformRepoName

$defaultRepo = az repos show --repository $PlatformProjectName --project $PlatformProjectName -o json 2>$null | ConvertFrom-Json
if ($defaultRepo -and $defaultRepo.name -eq $PlatformProjectName -and $PlatformRepoName -ne $PlatformProjectName) {
  Write-Host "  Deleting default repo '$PlatformProjectName' (replaced by $PlatformRepoName)" -ForegroundColor Gray
  az repos delete --id $defaultRepo.id --project $PlatformProjectName --yes 2>$null
}

Push-LocalToRemote `
  -LocalPath $PlatformLocalPath `
  -Project $PlatformProjectName `
  -RepoName $PlatformRepoName

Write-Host ""
Write-Host "[+] All repos pushed ✓" -ForegroundColor Green
Write-Host ""
