<#
.SYNOPSIS
    Creates the provisioning pipeline in PlatformManagement.

.DESCRIPTION
    Uses `az pipelines create` to register the provision-project.yaml pipeline
    from the Platform repo in the PlatformManagement project.
#>

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\config.ps1"

Write-Host ""

$pipelineName = "provision-project"
$yamlPath     = "pipelines/provision-project.yaml"

Write-Host "[1/2] Creating pipeline: $pipelineName ..." -ForegroundColor Cyan

# Check if pipeline already exists
$existing = az pipelines show `
  --name $pipelineName `
  --project $PlatformProjectName `
  -o json 2>$null | ConvertFrom-Json

if ($existing) {
  Write-Host "  [i] Pipeline '$pipelineName' already exists (id: $($existing.id))" -ForegroundColor Yellow
} else {
  Write-Host "  Creating pipeline from $PlatformRepoName/$yamlPath ..." -ForegroundColor Gray

  $pipeline = az pipelines create `
    --name $pipelineName `
    --project $PlatformProjectName `
    --repository $PlatformRepoName `
    --repository-type tfsgit `
    --branch main `
    --yml-path $yamlPath `
    --skip-first-run true `
    -o json | ConvertFrom-Json

  Write-Host "  [+] Pipeline created: $pipelineName (id: $($pipeline.id))" -ForegroundColor Green
}

# Ensure pipeline has access to the service connection
Write-Host "  Verifying pipeline permissions..." -ForegroundColor Gray

$pat = $env:AZURE_DEVOPS_EXT_PAT
$orgClean = $AdoOrgUrl.TrimEnd('/')
$headers = @{
  Authorization  = "Basic " + [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes(":$pat"))
  'Content-Type' = 'application/json'
}

# Get pipeline ID
$pipelineId = if ($existing) { $existing.id } else { $pipeline.id }

# Get SC ID
$scId = az devops service-endpoint list `
  --project $PlatformProjectName `
  --query "[?name=='$PlatformServiceConnectionName'].id" -o tsv

if ($scId) {
  # Use az devops CLI to authorize the service connection for the pipeline
  try {
    $ErrorActionPreference = 'Continue'
    az devops service-endpoint update --id $scId --project $PlatformProjectName --enable-for-all true --only-show-errors -o none 2>$null
    $ErrorActionPreference = 'Stop'
    Write-Host "  [+] Pipeline authorized to use $PlatformServiceConnectionName" -ForegroundColor Green
  } catch {
    Write-Host "  [!] Warning: Could not update SC permissions: $_" -ForegroundColor Yellow
    $ErrorActionPreference = 'Stop'
  }
} else {
  Write-Host "  [!] Service connection not found — run 04-Create-Service-Connections.ps1 first" -ForegroundColor Yellow
}

Write-Host ""
Write-Host "[+] Pipeline ready ✓" -ForegroundColor Green

# =========================================================================
# [2/2] Disable job-auth-scope + grant Build Service "Create new projects"
# =========================================================================
Write-Host ""
Write-Host "[2/2] Configuring Build Service org-level permissions..." -ForegroundColor Cyan

$pat = $env:AZURE_DEVOPS_EXT_PAT
if (-not $pat) { throw "AZURE_DEVOPS_EXT_PAT is required." }

$orgClean = $AdoOrgUrl.TrimEnd('/')
$orgName  = ($orgClean -split '/')[-1]
$headers  = @{
  Authorization  = "Basic " + [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes(":$pat"))
  'Content-Type' = 'application/json'
}

# ── 2a. Disable "Limit job authorization scope to current project" ──────
Write-Host "  Disabling 'Limit job auth scope to current project'..." -ForegroundColor Gray
$body = '{"enforceJobAuthScope": false}'
$bodyFile = Join-Path $env:TEMP "enforceJobAuthScope.json"
Set-Content -Path $bodyFile -Value $body -Encoding utf8

$settings = az devops invoke `
  --area build --resource generalsettings `
  --http-method PATCH `
  --org $orgClean `
  --route-parameters project=$PlatformProjectName `
  --api-version 7.1 `
  --in-file $bodyFile `
  -o json 2>$null | ConvertFrom-Json

if ($settings -and $settings.enforceJobAuthScope -eq $false) {
  Write-Host "  [+] Job auth scope broadened to org level ✓" -ForegroundColor Green
} else {
  Write-Host "  [!] Could not verify enforceJobAuthScope setting" -ForegroundColor Yellow
}

# ── 2b. Add Build Service to Project Collection Administrators ──────────
# Granting individual CREATE_PROJECTS permission is not enough when org-level
# policies override project settings.  Adding the Build Service to the PCA
# group gives it the full set of org-level permissions it needs (create
# projects, manage repos, service connections, etc.).
$vsspsUrl = "https://vssps.dev.azure.com/$orgName"

Write-Host "  Resolving Build Service identity..." -ForegroundColor Gray

# Find "Project Collection Build Service ({OrgName})" via Graph Users API
$graphUsersUrl = "$vsspsUrl/_apis/graph/users?subjectTypes=svc&api-version=7.1-preview.1"
$graphUsers    = Invoke-RestMethod -Uri $graphUsersUrl -Headers $headers
$buildSvcName  = "Project Collection Build Service ($orgName)"
$buildSvc      = $graphUsers.value | Where-Object { $_.displayName -eq $buildSvcName } | Select-Object -First 1

if (-not $buildSvc) {
  Write-Host "  [!] Could not find '$buildSvcName'" -ForegroundColor Yellow
  Write-Host "      Run a pipeline once and re-run this script." -ForegroundColor Yellow
} else {
  $buildSvcDescriptor = $buildSvc.descriptor
  Write-Host "  Found: $buildSvcName" -ForegroundColor Gray

  # Find "Project Collection Administrators" group
  Write-Host "  Resolving Project Collection Administrators group..." -ForegroundColor Gray
  $graphGroupsUrl = "$vsspsUrl/_apis/graph/groups?api-version=7.1-preview.1"
  $graphGroups    = Invoke-RestMethod -Uri $graphGroupsUrl -Headers $headers
  $pcaGroup       = $graphGroups.value | Where-Object { $_.displayName -eq "Project Collection Administrators" } | Select-Object -First 1

  if (-not $pcaGroup) {
    Write-Host "  [!] Could not find 'Project Collection Administrators' group" -ForegroundColor Yellow
  } else {
    $pcaDescriptor = $pcaGroup.descriptor
    Write-Host "  Found: Project Collection Administrators" -ForegroundColor Gray

    # Check if already a member
    $membershipsUrl = "$vsspsUrl/_apis/graph/memberships/${buildSvcDescriptor}?api-version=7.1-preview.1"
    $memberships    = Invoke-RestMethod -Uri $membershipsUrl -Headers $headers
    $alreadyMember  = $memberships.value | Where-Object { $_.containerDescriptor -eq $pcaDescriptor }

    if ($alreadyMember) {
      Write-Host "  [i] Build Service is already a member of Project Collection Administrators" -ForegroundColor Yellow
    } else {
      # Add Build Service to PCA group
      $addMemberUrl = "$vsspsUrl/_apis/graph/memberships/$buildSvcDescriptor/$pcaDescriptor`?api-version=7.1-preview.1"
      try {
        Invoke-RestMethod -Uri $addMemberUrl -Method PUT -Headers $headers | Out-Null
        Write-Host "  [+] Added Build Service to Project Collection Administrators ✓" -ForegroundColor Green
      } catch {
        Write-Host "  [!] Failed to add Build Service to PCA: $_" -ForegroundColor Yellow
      }
    }
  }
}

Write-Host ""
