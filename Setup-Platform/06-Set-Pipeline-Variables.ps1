<#
.SYNOPSIS
    Creates variable groups for the provisioning pipeline.

.DESCRIPTION
    Creates two variable groups in PlatformManagement:
    1. platform-config  — TF state settings, org defaults (non-secret)
    2. jira-secrets     — Jira API token, URL, email (secrets)

    Links both groups to the provision-project pipeline.
#>

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\config.ps1"

$pat = $env:AZURE_DEVOPS_EXT_PAT
if (-not $pat) { throw "AZURE_DEVOPS_EXT_PAT is required." }

$orgClean = $AdoOrgUrl.TrimEnd('/')
$headers = @{
  Authorization  = "Basic " + [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes(":$pat"))
  'Content-Type' = 'application/json'
}

Write-Host ""

# =========================================================================
# Helper: Create or update variable group
# =========================================================================
function Set-VariableGroup {
  param(
    [string]$Name,
    [string]$Description,
    [hashtable]$Variables  # key => @{ value="..."; isSecret=$false }
  )

  # Check if exists
  $existing = az pipelines variable-group list `
    --project $PlatformProjectName `
    --group-name $Name `
    -o json 2>$null | ConvertFrom-Json

  if ($existing -and $existing.Count -gt 0) {
    Write-Host "  [i] Variable group '$Name' already exists (id: $($existing[0].id))" -ForegroundColor Yellow
    return $existing[0].id
  }

  # Build variables payload
  $varPayload = @{}
  foreach ($key in $Variables.Keys) {
    $varPayload[$key] = @{
      value    = $Variables[$key].value
      isSecret = $Variables[$key].isSecret
    }
  }

  # Resolve project ID for the variable group reference
  $projectInfo = az devops project show --project $PlatformProjectName -o json 2>$null | ConvertFrom-Json
  $projectId = $projectInfo.id

  $body = @{
    name        = $Name
    description = $Description
    type        = "Vsts"
    variables   = $varPayload
    variableGroupProjectReferences = @(
      @{
        name             = $Name
        description      = $Description
        projectReference = @{
          id   = $projectId
          name = $PlatformProjectName
        }
      }
    )
  } | ConvertTo-Json -Depth 5

  $url = "$orgClean/$PlatformProjectName/_apis/distributedtask/variablegroups?api-version=7.1"
  $result = Invoke-RestMethod -Uri $url -Method Post -Headers $headers -Body $body
  Write-Host "  [+] Created variable group: $Name (id: $($result.id))" -ForegroundColor Green
  return $result.id
}

# =========================================================================
# Helper: Link variable group to pipeline
# =========================================================================
function Grant-VariableGroupToPipeline {
  param([int]$GroupId)

  $url = "$orgClean/$PlatformProjectName/_apis/pipelines/pipelinePermissions/variablegroup/$GroupId`?api-version=7.1-preview.1"
  $body = @{
    allPipelines = @{ authorized = $true }
  } | ConvertTo-Json -Depth 3

  Invoke-RestMethod -Uri $url -Method Patch -Headers $headers -Body $body | Out-Null
  Write-Host "  [+] Variable group $GroupId authorized for all pipelines" -ForegroundColor Green
}

# =========================================================================
# 1. platform-config (non-secret)
# =========================================================================
Write-Host "[1/2] Creating variable group: platform-config" -ForegroundColor Cyan

$platformConfigId = Set-VariableGroup `
  -Name "platform-config" `
  -Description "Platform configuration: TF state, hub settings, defaults" `
  -Variables @{
    tf_state_resource_group  = @{ value = $TfStateResourceGroup;   isSecret = $false }
    tf_state_storage_account = @{ value = $TfStateStorageAccount;  isSecret = $false }
    tf_state_container       = @{ value = $TfStateContainer;       isSecret = $false }
    hub_vnet_resource_id     = @{ value = $HubVnetResourceId;      isSecret = $false }
    hub_firewall_private_ip  = @{ value = $HubFirewallPrivateIp;   isSecret = $false }
    default_location         = @{ value = $AzureLocation;          isSecret = $false }
    subscription_id          = @{ value = $AzureSubscriptionId;    isSecret = $false }
    templates_project        = @{ value = $TemplatesProjectName;   isSecret = $false }
    templates_repo           = @{ value = $TemplatesRepoName;      isSecret = $false }
  }

Grant-VariableGroupToPipeline -GroupId $platformConfigId

# =========================================================================
# 2. jira-secrets (secrets)
# =========================================================================
Write-Host ""
Write-Host "[2/2] Creating variable group: jira-secrets" -ForegroundColor Cyan

$jiraToken = ""
if ($JiraBaseUrl) {
  Write-Host "  Jira integration detected. Enter the API token:" -ForegroundColor Yellow
  $secureToken = Read-Host "  Jira API Token" -AsSecureString
  $jiraToken = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
    [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureToken))
}

$jiraSecretsId = Set-VariableGroup `
  -Name "jira-secrets" `
  -Description "Jira integration credentials (secrets)" `
  -Variables @{
    jira_base_url  = @{ value = $JiraBaseUrl;    isSecret = $false }
    jira_user_email = @{ value = $JiraUserEmail; isSecret = $false }
    jira_api_token = @{ value = $jiraToken;      isSecret = $true  }
  }

Grant-VariableGroupToPipeline -GroupId $jiraSecretsId

# Clear secret from memory
$jiraToken = $null

Write-Host ""
Write-Host "[+] Variable groups ready ✓" -ForegroundColor Green
Write-Host ""
