<#
.SYNOPSIS
    Creates a new Azure DevOps project.

.DESCRIPTION
    Uses the Azure DevOps REST API to create a new project.
    Requires AZURE_DEVOPS_EXT_PAT environment variable.

.PARAMETER OrgUrl
    Azure DevOps organization URL (e.g. https://dev.azure.com/myorg/)

.PARAMETER ProjectName
    Name of the project to create.

.PARAMETER Description
    Project description.
#>

[CmdletBinding()]
param(
  [Parameter(Mandatory)][string]$OrgUrl,
  [Parameter(Mandatory)][string]$ProjectName,
  [string]$Description = "AI Landing Zone project"
)

$ErrorActionPreference = 'Stop'

# Ensure trailing slash
if (-not $OrgUrl.EndsWith('/')) { $OrgUrl += '/' }

$pat = $env:AZURE_DEVOPS_EXT_PAT
if (-not $pat) { throw "AZURE_DEVOPS_EXT_PAT environment variable is required." }

$headers = @{
  Authorization  = "Bearer $pat"
  'Content-Type' = 'application/json'
}

Write-Host "=== Creating ADO Project: $ProjectName ==="

# Check if project already exists
$listUrl = "${OrgUrl}_apis/projects?api-version=7.1"
$projects = (Invoke-RestMethod -Uri $listUrl -Headers $headers).value
$existing = $projects | Where-Object { $_.name -eq $ProjectName }

if ($existing) {
  Write-Host "[i] Project '$ProjectName' already exists (id: $($existing.id))"
  return
}

# Create project
$createUrl = "${OrgUrl}_apis/projects?api-version=7.1"
$body = @{
  name         = $ProjectName
  description  = $Description
  visibility   = "private"
  capabilities = @{
    versioncontrol = @{
      sourceControlType = "Git"
    }
    processTemplate = @{
      templateTypeId = "6b724908-ef14-45cf-84f8-768b5384da45"  # Agile
    }
  }
} | ConvertTo-Json -Depth 5

$response = Invoke-RestMethod -Uri $createUrl -Method Post -Headers $headers -Body $body
Write-Host "[+] Project creation initiated (operation: $($response.id))"

# Wait for project creation to complete
$operationUrl = "${OrgUrl}_apis/operations/$($response.id)?api-version=7.1"
$maxWait = 60
$elapsed = 0

while ($elapsed -lt $maxWait) {
  Start-Sleep -Seconds 3
  $elapsed += 3
  $status = Invoke-RestMethod -Uri $operationUrl -Headers $headers
  
  if ($status.status -eq 'succeeded') {
    Write-Host "[+] Project '$ProjectName' created successfully!"
    return
  }
  elseif ($status.status -eq 'failed') {
    throw "Project creation failed: $($status.resultMessage)"
  }
  
  Write-Host "  Waiting... ($($status.status))"
}

throw "Project creation timed out after ${maxWait}s"
