<#
.SYNOPSIS
    Creates Entra ID (AAD) security groups for a project team.

.DESCRIPTION
    Creates three groups (owners, members, readers) and adds specified users.
    Standalone version of the logic in the pipeline template, for local testing.

.PARAMETER ProjectName
    Short project identifier.

.PARAMETER Environment
    Environment (dev, staging, prod).

.PARAMETER TeamOwners
    Comma-separated UPNs of team owners.

.PARAMETER TeamMembers
    Comma-separated UPNs of team members.
#>

[CmdletBinding()]
param(
  [Parameter(Mandatory)][string]$ProjectName,
  [Parameter(Mandatory)][string]$Environment,
  [string]$TeamOwners = "",
  [string]$TeamMembers = ""
)

$ErrorActionPreference = 'Stop'

$groups = @(
  @{ Suffix = "owners";  UPNs = ($TeamOwners -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ }) },
  @{ Suffix = "members"; UPNs = ($TeamMembers -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ }) },
  @{ Suffix = "readers"; UPNs = @() }
)

foreach ($group in $groups) {
  $groupName = "sg-$ProjectName-$Environment-$($group.Suffix)"
  
  Write-Host "--- Processing group: $groupName ---"
  
  # Check if exists
  $existing = az ad group list --filter "displayName eq '$groupName'" --query "[0].id" -o tsv
  
  if ($existing) {
    Write-Host "[i] Group already exists: $groupName ($existing)"
    $groupId = $existing
  }
  else {
    $groupId = az ad group create `
      --display-name $groupName `
      --mail-nickname $groupName `
      --description "$($group.Suffix) group for $ProjectName ($Environment)" `
      --query id -o tsv
    Write-Host "[+] Created group: $groupName ($groupId)"
  }
  
  # Add members
  foreach ($upn in $group.UPNs) {
    try {
      $userId = az ad user show --id $upn --query id -o tsv
      az ad group member add --group $groupId --member-id $userId 2>$null
      Write-Host "  [+] Added $upn to $groupName"
    }
    catch {
      Write-Host "  [!] Could not add $upn (may already be a member or not found)"
    }
  }
}

Write-Host ""
Write-Host "[+] All groups processed for $ProjectName ($Environment)"
