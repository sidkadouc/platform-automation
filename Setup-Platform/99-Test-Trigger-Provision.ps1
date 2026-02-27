<#
.SYNOPSIS
    Triggers the provision-project pipeline with test parameters.

.DESCRIPTION
    Simulates what Jira (or a Logic App) would do: calls the Azure DevOps
    REST API to queue a pipeline run with all the required parameters.

    Use this to validate the full end-to-end flow without Jira.

.EXAMPLE
    # Minimal test (uses defaults from config.ps1)
    .\99-Test-Trigger-Provision.ps1 -ProjectName "testai01" -TeamOwners "admin@contoso.com"

.EXAMPLE
    # Full custom run
    .\99-Test-Trigger-Provision.ps1 `
      -ProjectName "payai02" `
      -TeamName "Payments AI v2" `
      -Environment "dev" `
      -Location "swedencentral" `
      -VnetAddressSpace "192.168.4.0/23" `
      -DeployAiFoundry $true `
      -DeployCosmosDb $true `
      -TeamOwners "alice@contoso.com,bob@contoso.com" `
      -TeamMembers "charlie@contoso.com" `
      -JiraTicketId "INFRA-999" `
      -DryRun

.EXAMPLE
    # Just print the REST API payload without triggering
    .\99-Test-Trigger-Provision.ps1 -ProjectName "testai01" -TeamOwners "me@contoso.com" -DryRun
#>

[CmdletBinding()]
param(
  # --- Required ---
  [Parameter(Mandatory)]
  [ValidatePattern('^[a-z0-9]{3,12}$')]
  [string]$ProjectName,

  [Parameter(Mandatory)]
  [string]$TeamOwners,

  # --- Optional (sensible defaults) ---
  [string]$TeamName          = "",
  [string]$Environment       = "dev",
  [string]$Location          = "",
  [string]$SubscriptionId    = "",
  [string]$VnetAddressSpace  = "192.168.2.0/23",
  [string]$HubVnetResourceId = "",
  [string]$HubFirewallIp     = "",

  # Feature toggles
  [bool]$DeployAiFoundry      = $true,
  [bool]$DeployContainerApps  = $false,
  [bool]$DeployCosmosDb       = $false,
  [bool]$DeploySearchService  = $false,

  [string]$TeamMembers  = "",
  [string]$JiraTicketId = "",

  # --- Control ---
  [switch]$DryRun,
  [switch]$WaitForCompletion
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\config.ps1"

# Apply defaults from config
if (-not $TeamName)          { $TeamName          = "$ProjectName team" }
if (-not $Location)          { $Location          = $AzureLocation }
if (-not $SubscriptionId)    { $SubscriptionId    = $AzureSubscriptionId }
if (-not $HubVnetResourceId) { $HubVnetResourceId = $script:HubVnetResourceId }
if (-not $HubFirewallIp)     { $HubFirewallIp     = $HubFirewallPrivateIp }

$pat = $env:AZURE_DEVOPS_EXT_PAT
if (-not $pat) {
  Write-Host "  [!] AZURE_DEVOPS_EXT_PAT not set." -ForegroundColor Yellow
  $secPat = Read-Host "  Enter your Azure DevOps PAT" -AsSecureString
  $pat = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
    [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secPat))
  $env:AZURE_DEVOPS_EXT_PAT = $pat
}

$orgClean = $AdoOrgUrl.TrimEnd('/')
$headers = @{
  Authorization  = "Basic " + [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes(":$pat"))
  'Content-Type' = 'application/json'
}

# ---------------------------------------------------------------------------
# Find the pipeline ID
# ---------------------------------------------------------------------------
Write-Host ""
Write-Host "================================================================" -ForegroundColor Cyan
Write-Host "  Test Trigger: provision-project pipeline" -ForegroundColor Cyan
Write-Host "================================================================" -ForegroundColor Cyan
Write-Host ""

$pipelineName = "provision-project"
$pipeline = az pipelines show `
  --name $pipelineName `
  --project $PlatformProjectName `
  -o json 2>$null | ConvertFrom-Json

if (-not $pipeline) {
  throw "Pipeline '$pipelineName' not found in $PlatformProjectName. Run 05-Create-Pipeline.ps1 first."
}

$pipelineId = $pipeline.id
Write-Host "  Pipeline: $pipelineName (id: $pipelineId)" -ForegroundColor Gray

# ---------------------------------------------------------------------------
# Build the run payload
# ---------------------------------------------------------------------------

# The pipeline expects templateParameters (not variables) for parameters defined in YAML
$runPayload = @{
  templateParameters = @{
    project_name         = $ProjectName
    team_name            = $TeamName
    environment          = $Environment
    location             = $Location
    subscription_id      = $SubscriptionId
    vnet_address_space   = $VnetAddressSpace
    hub_vnet_resource_id = $HubVnetResourceId
    hub_firewall_private_ip = $HubFirewallIp
    deploy_ai_foundry    = $DeployAiFoundry.ToString().ToLower()
    deploy_container_apps = $DeployContainerApps.ToString().ToLower()
    deploy_cosmos_db     = $DeployCosmosDb.ToString().ToLower()
    deploy_search_service = $DeploySearchService.ToString().ToLower()
    team_owners          = $TeamOwners
    team_members         = $TeamMembers
    jira_ticket_id       = $JiraTicketId
  }
  resources = @{
    repositories = @{
      self = @{
        refName = "refs/heads/main"
      }
    }
  }
} | ConvertTo-Json -Depth 10

# ---------------------------------------------------------------------------
# Display the payload
# ---------------------------------------------------------------------------
Write-Host ""
Write-Host "  Parameters:" -ForegroundColor Yellow
Write-Host "  ─────────────────────────────────────────" -ForegroundColor DarkGray
Write-Host "  project_name:          $ProjectName" -ForegroundColor White
Write-Host "  team_name:             $TeamName" -ForegroundColor White
Write-Host "  environment:           $Environment" -ForegroundColor White
Write-Host "  location:              $Location" -ForegroundColor White
Write-Host "  subscription_id:       $SubscriptionId" -ForegroundColor White
Write-Host "  vnet_address_space:    $VnetAddressSpace" -ForegroundColor White
Write-Host "  hub_vnet_resource_id:  $HubVnetResourceId" -ForegroundColor White
Write-Host "  hub_firewall_ip:       $HubFirewallIp" -ForegroundColor White
Write-Host "  deploy_ai_foundry:     $DeployAiFoundry" -ForegroundColor White
Write-Host "  deploy_container_apps: $DeployContainerApps" -ForegroundColor White
Write-Host "  deploy_cosmos_db:      $DeployCosmosDb" -ForegroundColor White
Write-Host "  deploy_search_service: $DeploySearchService" -ForegroundColor White
Write-Host "  team_owners:           $TeamOwners" -ForegroundColor White
Write-Host "  team_members:          $TeamMembers" -ForegroundColor White
Write-Host "  jira_ticket_id:        $JiraTicketId" -ForegroundColor White
Write-Host "  ─────────────────────────────────────────" -ForegroundColor DarkGray
Write-Host ""

if ($DryRun) {
  Write-Host "  [DRY RUN] Payload that would be sent:" -ForegroundColor Yellow
  Write-Host $runPayload -ForegroundColor DarkGray
  Write-Host ""
  Write-Host "  [DRY RUN] REST endpoint:" -ForegroundColor Yellow
  Write-Host "  POST $orgClean/$PlatformProjectName/_apis/pipelines/$pipelineId/runs?api-version=7.1" -ForegroundColor DarkGray
  Write-Host ""
  Write-Host "  To actually trigger, remove the -DryRun flag." -ForegroundColor Yellow
  return
}

# ---------------------------------------------------------------------------
# Trigger the pipeline
# ---------------------------------------------------------------------------
Write-Host "  Triggering pipeline run..." -ForegroundColor Cyan

# Build parameter pairs for az pipelines run --parameters key=value
$params = $runPayload | ConvertFrom-Json
$paramPairs = @()
foreach ($key in ($params.templateParameters | Get-Member -MemberType NoteProperty).Name) {
  $val = $params.templateParameters.$key
  # Skip empty string parameters — pipeline YAML rejects them as invalid
  if ([string]::IsNullOrEmpty($val)) { continue }
  $paramPairs += "$key=$val"
}

$runJson = az pipelines run `
  --id $pipelineId `
  --project $PlatformProjectName `
  --branch main `
  --parameters @paramPairs `
  -o json 2>&1

if ($LASTEXITCODE -ne 0) {
  Write-Host "  [!] az pipelines run failed: $runJson" -ForegroundColor Red
  throw "Pipeline trigger failed. Ensure your PAT has 'Build (Read & Execute)' scope."
}

$run = $runJson | ConvertFrom-Json
$runId      = $run.id
$runName    = $run.definition.name + " #" + $run.id
$webUrl     = "$orgClean/$PlatformProjectName/_build/results?buildId=$runId"

Write-Host ""
Write-Host "  ✓ Pipeline triggered!" -ForegroundColor Green
Write-Host "  Run ID:   $runId" -ForegroundColor White
Write-Host "  Run name: $runName" -ForegroundColor White
Write-Host "  URL:      $webUrl" -ForegroundColor White
Write-Host ""

# ---------------------------------------------------------------------------
# Optionally wait for completion
# ---------------------------------------------------------------------------
if ($WaitForCompletion) {
  Write-Host "  Waiting for pipeline to complete (Ctrl+C to stop watching)..." -ForegroundColor Yellow
  Write-Host ""

  $maxWait   = 1800   # 30 minutes max
  $elapsed   = 0
  $pollSec   = 15

  while ($elapsed -lt $maxWait) {
    Start-Sleep -Seconds $pollSec
    $elapsed += $pollSec

    # Use Build API for detailed status (pipeline runs API is limited)
    $buildUrl = "$orgClean/$PlatformProjectName/_apis/build/builds?definitions=$pipelineId&`$top=1&api-version=7.1"
    $builds = (Invoke-RestMethod -Uri $buildUrl -Headers $headers).value
    $latestBuild = $builds | Where-Object { $_.id -eq $runId } | Select-Object -First 1

    if (-not $latestBuild) {
      # Try run API instead
      $statusUrl = "$orgClean/$PlatformProjectName/_apis/pipelines/$pipelineId/runs/$runId`?api-version=7.1"
      $runStatus = Invoke-RestMethod -Uri $statusUrl -Headers $headers
      $state  = $runStatus.state
      $result = $runStatus.result
    } else {
      $state  = $latestBuild.status
      $result = $latestBuild.result
    }

    $mins = [math]::Floor($elapsed / 60)
    $secs = $elapsed % 60
    Write-Host "  [$mins`:$($secs.ToString('00'))] State: $state | Result: $result" -ForegroundColor Gray

    if ($state -eq "completed") {
      Write-Host ""
      if ($result -eq "succeeded") {
        Write-Host "  ✓ Pipeline completed successfully!" -ForegroundColor Green
      } elseif ($result -eq "failed") {
        Write-Host "  ✗ Pipeline FAILED. Check the run at: $webUrl" -ForegroundColor Red
      } else {
        Write-Host "  Pipeline completed with result: $result" -ForegroundColor Yellow
      }
      break
    }
  }

  if ($elapsed -ge $maxWait) {
    Write-Host "  [!] Timed out after 30 minutes. Check the run at: $webUrl" -ForegroundColor Yellow
  }
}

Write-Host ""
