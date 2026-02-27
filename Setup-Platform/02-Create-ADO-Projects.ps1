<#
.SYNOPSIS
    Creates the two Azure DevOps projects (ProjectTemplates + PlatformManagement).

.DESCRIPTION
    Uses `az devops project create` to create both projects.
    Skips if they already exist.
#>

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\config.ps1"

Write-Host ""

# ---- Helper ----
function New-AdoProjectIfNotExists {
  param([string]$Name, [string]$Description, [string]$Visibility = "private")

  Write-Host "  Checking project: $Name ..." -ForegroundColor Gray
  $existing = az devops project show --project $Name -o json 2>$null | ConvertFrom-Json
  if ($existing) {
    Write-Host "  [i] Project '$Name' already exists (id: $($existing.id))" -ForegroundColor Yellow
    return $existing
  }

  Write-Host "  Creating project: $Name ..." -ForegroundColor Cyan
  $project = az devops project create `
    --name $Name `
    --description $Description `
    --visibility $Visibility `
    --source-control git `
    --process Agile `
    -o json | ConvertFrom-Json

  Write-Host "  [+] Created: $Name (id: $($project.id))" -ForegroundColor Green
  return $project
}

# ---- Create ProjectTemplates ----
Write-Host "[1/2] ProjectTemplates project" -ForegroundColor Cyan
$null = New-AdoProjectIfNotExists `
  -Name $TemplatesProjectName `
  -Description "Shared YAML pipeline templates and Terraform modules for AI Landing Zones. Read access for all developers."

# ---- Create PlatformManagement ----
Write-Host ""
Write-Host "[2/2] PlatformManagement project" -ForegroundColor Cyan
$null = New-AdoProjectIfNotExists `
  -Name $PlatformProjectName `
  -Description "Admin-only provisioning automation. Creates RG, VNet, RBAC, ADO projects from Jira requests."

Write-Host ""
Write-Host "[+] Both projects exist ✓" -ForegroundColor Green
Write-Host ""
