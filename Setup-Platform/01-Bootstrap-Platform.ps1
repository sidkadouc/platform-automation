<#
.SYNOPSIS
    Master bootstrap — runs all setup steps in order.

.DESCRIPTION
    Creates both ADO projects, pushes repos, creates service connections,
    creates the provisioning pipeline, and sets up variable groups.

    Edit config.ps1 before running this script.

.EXAMPLE
    .\01-Bootstrap-Platform.ps1
    .\01-Bootstrap-Platform.ps1 -SkipRepoPush   # if repos already pushed
#>

[CmdletBinding()]
param(
  [switch]$SkipRepoPush,
  [switch]$SkipVariableGroups
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

# Load config
. "$PSScriptRoot\config.ps1"

Write-Host ""
Write-Host "================================================================" -ForegroundColor Cyan
Write-Host "  AI Landing Zone — Platform Bootstrap" -ForegroundColor Cyan
Write-Host "================================================================" -ForegroundColor Cyan
Write-Host ""

# ---------------------------------------------------------------------------
# Pre-flight checks
# ---------------------------------------------------------------------------
Write-Host "[0] Pre-flight checks..." -ForegroundColor Yellow

# Azure CLI
$azVersion = az --version 2>&1 | Select-Object -First 1
Write-Host "  Azure CLI: $azVersion" -ForegroundColor Gray

# Azure DevOps extension
$adoExt = az extension show -n azure-devops --query version -o tsv 2>$null
if (-not $adoExt) {
  Write-Host "  Installing azure-devops CLI extension..." -ForegroundColor Yellow
  az extension add -n azure-devops --only-show-errors
  $adoExt = az extension show -n azure-devops --query version -o tsv
}
Write-Host "  ADO extension: $adoExt" -ForegroundColor Gray

# Git
$gitVersion = git --version 2>&1
Write-Host "  Git: $gitVersion" -ForegroundColor Gray

# PAT
if (-not $env:AZURE_DEVOPS_EXT_PAT) {
  Write-Host ""
  Write-Host "  [!] AZURE_DEVOPS_EXT_PAT not set." -ForegroundColor Yellow
  $pat = Read-Host "  Enter your Azure DevOps PAT (Full Access)" -AsSecureString
  $env:AZURE_DEVOPS_EXT_PAT = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
    [Runtime.InteropServices.Marshal]::SecureStringToBSTR($pat))
}
Write-Host "  PAT: set ✓" -ForegroundColor Green

# Azure auth
$account = az account show --query "{name:name, id:id}" -o json 2>$null | ConvertFrom-Json
if (-not $account) {
  Write-Host "  [!] Not logged into Azure CLI. Running az login..." -ForegroundColor Yellow
  az login
  $account = az account show --query "{name:name, id:id}" -o json | ConvertFrom-Json
}
Write-Host "  Azure account: $($account.name) ($($account.id))" -ForegroundColor Gray

# Set default org for az devops commands
az devops configure --defaults organization=$AdoOrgUrl

Write-Host ""
Write-Host "[0] Pre-flight OK ✓" -ForegroundColor Green
Write-Host ""

# ---------------------------------------------------------------------------
# Step 1: Create ADO Projects
# ---------------------------------------------------------------------------
Write-Host "================================================================" -ForegroundColor Cyan
Write-Host "  Step 1/5: Create ADO Projects" -ForegroundColor Cyan
Write-Host "================================================================" -ForegroundColor Cyan
& "$PSScriptRoot\02-Create-ADO-Projects.ps1"

# ---------------------------------------------------------------------------
# Step 2: Push Repos
# ---------------------------------------------------------------------------
if (-not $SkipRepoPush) {
  Write-Host ""
  Write-Host "================================================================" -ForegroundColor Cyan
  Write-Host "  Step 2/5: Push Repos" -ForegroundColor Cyan
  Write-Host "================================================================" -ForegroundColor Cyan
  & "$PSScriptRoot\03-Push-Repos.ps1"
} else {
  Write-Host ""
  Write-Host "[i] Skipping repo push (SkipRepoPush)" -ForegroundColor Yellow
}

# ---------------------------------------------------------------------------
# Step 3: Create Service Connections
# ---------------------------------------------------------------------------
Write-Host ""
Write-Host "================================================================" -ForegroundColor Cyan
Write-Host "  Step 3/5: Create Service Connections + TF State" -ForegroundColor Cyan
Write-Host "================================================================" -ForegroundColor Cyan
& "$PSScriptRoot\04-Create-Service-Connections.ps1"

# ---------------------------------------------------------------------------
# Step 4: Create Pipeline
# ---------------------------------------------------------------------------
Write-Host ""
Write-Host "================================================================" -ForegroundColor Cyan
Write-Host "  Step 4/5: Create Provisioning Pipeline" -ForegroundColor Cyan
Write-Host "================================================================" -ForegroundColor Cyan
& "$PSScriptRoot\05-Create-Pipeline.ps1"

# ---------------------------------------------------------------------------
# Step 5: Set Variable Groups
# ---------------------------------------------------------------------------
if (-not $SkipVariableGroups) {
  Write-Host ""
  Write-Host "================================================================" -ForegroundColor Cyan
  Write-Host "  Step 5/5: Set Pipeline Variable Groups" -ForegroundColor Cyan
  Write-Host "================================================================" -ForegroundColor Cyan
  & "$PSScriptRoot\06-Set-Pipeline-Variables.ps1"
} else {
  Write-Host ""
  Write-Host "[i] Skipping variable groups (SkipVariableGroups)" -ForegroundColor Yellow
}

# ---------------------------------------------------------------------------
# Done
# ---------------------------------------------------------------------------
Write-Host ""
Write-Host "================================================================" -ForegroundColor Green
Write-Host "  Bootstrap Complete!" -ForegroundColor Green
Write-Host "================================================================" -ForegroundColor Green
Write-Host ""
Write-Host "  ADO Org:               $AdoOrgUrl" -ForegroundColor White
Write-Host "  Templates Project:     $TemplatesProjectName" -ForegroundColor White
Write-Host "  Platform Project:      $PlatformProjectName" -ForegroundColor White
Write-Host "  Service Connection:    $PlatformServiceConnectionName" -ForegroundColor White
Write-Host "  TF State Storage:      $TfStateStorageAccount" -ForegroundColor White
Write-Host ""
Write-Host "  Next: Run .\99-Test-Trigger-Provision.ps1 to do a dry-run" -ForegroundColor Yellow
Write-Host ""
