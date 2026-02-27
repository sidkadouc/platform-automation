<#
.SYNOPSIS
    Creates the platform-level service connection and TF state storage.

.DESCRIPTION
    1. Creates a service principal with Owner role on the subscription
    2. Creates an ARM service connection in PlatformManagement using that SPN
    3. Creates the TF state storage account + container

    Uses az CLI + az devops REST API (the az devops CLI doesn't fully support
    ARM service connection creation with Workload Identity Federation).
#>

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\config.ps1"

$pat = $env:AZURE_DEVOPS_EXT_PAT
if (-not $pat) { throw "AZURE_DEVOPS_EXT_PAT is required." }

Write-Host ""

# =========================================================================
# 1. Create SPN with Owner role on subscription
# =========================================================================
Write-Host "[1/3] Creating Service Principal for platform..." -ForegroundColor Cyan

$spnName = "spn-$PlatformProjectName-owner"
$subscriptionScope = "/subscriptions/$AzureSubscriptionId"

# Check if SPN exists
$existingSpn = az ad sp list --display-name $spnName --query "[0]" -o json 2>$null | ConvertFrom-Json

if ($existingSpn) {
  Write-Host "  [i] SPN '$spnName' already exists (appId: $($existingSpn.appId))" -ForegroundColor Yellow
  $spnAppId  = $existingSpn.appId
  $spnId     = $existingSpn.id
} else {
  Write-Host "  Creating SPN: $spnName ..." -ForegroundColor Gray
  $spnJson = az ad sp create-for-rbac `
    --name $spnName `
    --role "Owner" `
    --scopes $subscriptionScope `
    --years 2 `
    -o json
  $spn = $spnJson | ConvertFrom-Json
  $spnAppId   = $spn.appId
  $spnSecret  = $spn.password
  $spnId      = (az ad sp show --id $spnAppId --query id -o tsv)

  Write-Host "  [+] SPN created: $spnAppId" -ForegroundColor Green
  Write-Host "  [!] Secret generated (stored temporarily — will be used for SC creation)" -ForegroundColor Yellow
}

# Ensure Owner role is assigned
$roleCheck = az role assignment list `
  --assignee $spnAppId `
  --role "Owner" `
  --scope $subscriptionScope `
  --query "[0].id" -o tsv 2>$null

if (-not $roleCheck) {
  Write-Host "  Assigning Owner role on subscription..." -ForegroundColor Gray
  az role assignment create `
    --assignee $spnAppId `
    --role "Owner" `
    --scope $subscriptionScope `
    --only-show-errors | Out-Null
  Write-Host "  [+] Owner role assigned" -ForegroundColor Green
} else {
  Write-Host "  [i] Owner role already assigned" -ForegroundColor Yellow
}

# -------------------------------------------------------------------------
# Grant Microsoft Graph API permissions (needed for Entra ID group mgmt)
# -------------------------------------------------------------------------
Write-Host ""
Write-Host "  Granting Microsoft Graph API permissions to SPN..." -ForegroundColor Gray

# Microsoft Graph Service Principal — well-known appId
$graphAppId = "00000003-0000-0000-c000-000000000000"
$graphSpId  = az ad sp show --id $graphAppId --query id -o tsv 2>$null

# Required application permissions (appRoles):
#   Group.ReadWrite.All           = 62a82d76-70ea-41e2-9197-370581804d09
#   User.Read.All                 = df021288-bdef-4463-88db-98f22de89214
#   Application.ReadWrite.OwnedBy = 18a4783c-866b-4cc7-a460-3d5e5662c884
$requiredRoles = @(
  @{ name = "Group.ReadWrite.All";           id = "62a82d76-70ea-41e2-9197-370581804d09" }
  @{ name = "User.Read.All";                 id = "df021288-bdef-4463-88db-98f22de89214" }
  @{ name = "Application.ReadWrite.OwnedBy"; id = "18a4783c-866b-4cc7-a460-3d5e5662c884" }
)

foreach ($role in $requiredRoles) {
  # Check if already granted
  $existing = az rest --method GET `
    --uri "https://graph.microsoft.com/v1.0/servicePrincipals/$spnId/appRoleAssignments" `
    --query "value[?appRoleId=='$($role.id)'].id | [0]" -o tsv 2>$null

  if ($existing) {
    Write-Host "  [i] $($role.name) already granted" -ForegroundColor Yellow
  } else {
    $bodyObj = @{
      principalId = $spnId
      resourceId  = $graphSpId
      appRoleId   = $role.id
    }
    $bodyFile = Join-Path $env:TEMP "graph-role-$(Get-Random).json"
    $bodyObj | ConvertTo-Json | Set-Content -Path $bodyFile -Encoding UTF8

    $assignResult = az rest --method POST `
      --uri "https://graph.microsoft.com/v1.0/servicePrincipals/$spnId/appRoleAssignments" `
      --headers "Content-Type=application/json" `
      --body "@$bodyFile" -o json 2>&1

    Remove-Item -Force $bodyFile -ErrorAction SilentlyContinue

    if ($LASTEXITCODE -eq 0) {
      Write-Host "  [+] Granted: $($role.name)" -ForegroundColor Green
    } else {
      Write-Host "  [!] Failed to grant $($role.name) — you may need Global Admin or Privileged Role Administrator" -ForegroundColor Red
      Write-Host "      $assignResult" -ForegroundColor DarkGray
    }
  }
}

Write-Host "  [+] Graph API permissions configured" -ForegroundColor Green

# =========================================================================
# 2. Create ARM Service Connection in PlatformManagement
# =========================================================================
Write-Host ""
Write-Host "[2/3] Creating Service Connection in $PlatformProjectName..." -ForegroundColor Cyan

# Get project ID
$projectId = az devops project show --project $PlatformProjectName --query id -o tsv

# Check if SC exists
$existingSc = az devops service-endpoint list `
  --project $PlatformProjectName `
  --query "[?name=='$PlatformServiceConnectionName'].id" -o tsv 2>$null

if ($existingSc) {
  Write-Host "  [i] Service connection '$PlatformServiceConnectionName' already exists" -ForegroundColor Yellow
} else {
  # If we just created the SPN, we have the secret. Otherwise prompt.
  if (-not $spnSecret) {
    Write-Host "  [!] SPN secret not available (SPN was pre-existing)." -ForegroundColor Yellow
    $secureSecret = Read-Host "  Enter the SPN secret/password for $spnAppId" -AsSecureString
    $spnSecret = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
      [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureSecret))
  }

  # Use az devops service-endpoint create with a config file
  # (the az CLI extension supports this approach)
  $scConfigFile = Join-Path $env:TEMP "sc-config-$(Get-Random).json"
  
  $scConfig = @{
    data = @{
      subscriptionId   = $AzureSubscriptionId
      subscriptionName = $AzureSubscriptionName
      environment      = "AzureCloud"
      scopeLevel       = "Subscription"
      creationMode     = "Manual"
    }
    name          = $PlatformServiceConnectionName
    type          = "azurerm"
    url           = "https://management.azure.com/"
    authorization = @{
      parameters = @{
        tenantid            = $AzureTenantId
        serviceprincipalid  = $spnAppId
        authenticationType  = "spnKey"
        serviceprincipalkey = $spnSecret
      }
      scheme = "ServicePrincipal"
    }
    isShared = $false
    serviceEndpointProjectReferences = @(
      @{
        projectReference = @{
          id   = $projectId
          name = $PlatformProjectName
        }
        name        = $PlatformServiceConnectionName
        description = "Owner role on subscription $AzureSubscriptionId"
      }
    )
  } | ConvertTo-Json -Depth 10

  $scConfig | Set-Content -Path $scConfigFile -Encoding UTF8

  Write-Host "  Creating service connection via REST API..." -ForegroundColor Gray

  $orgClean = $AdoOrgUrl.TrimEnd('/')
  $scUrl = "$orgClean/$PlatformProjectName/_apis/serviceendpoint/endpoints?api-version=7.1"

  $headers = @{
    Authorization  = "Basic " + [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes(":$pat"))
    'Content-Type' = 'application/json'
  }

  $scResult = Invoke-RestMethod -Uri $scUrl -Method Post -Headers $headers -Body $scConfig
  Write-Host "  [+] Service connection created: $PlatformServiceConnectionName (id: $($scResult.id))" -ForegroundColor Green

  # Grant pipeline access to the SC (so all pipelines in PlatformManagement can use it)
  $grantUrl = "$orgClean/$PlatformProjectName/_apis/pipelines/pipelinePermissions/endpoint/$($scResult.id)?api-version=7.1-preview.1"
  $grantBody = @{
    allPipelines = @{
      authorized = $true
    }
  } | ConvertTo-Json -Depth 5
  
  Invoke-RestMethod -Uri $grantUrl -Method Patch -Headers $headers -Body $grantBody | Out-Null
  Write-Host "  [+] Pipeline access granted to all pipelines" -ForegroundColor Green

  # Cleanup
  Remove-Item -Force $scConfigFile -ErrorAction SilentlyContinue
  
  # Clear secret from memory
  $spnSecret = $null
}

# =========================================================================
# 3. Create TF State Storage Account
# =========================================================================
Write-Host ""
Write-Host "[3/3] Creating Terraform State storage..." -ForegroundColor Cyan

az account set --subscription $AzureSubscriptionId | Out-Null

# Resource Group
$rgExists = az group show --name $TfStateResourceGroup --query name -o tsv 2>$null
if (-not $rgExists) {
  Write-Host "  Creating RG: $TfStateResourceGroup ..." -ForegroundColor Gray
  az group create `
    --name $TfStateResourceGroup `
    --location $AzureLocation `
    --tags ManagedBy=PlatformBootstrap Purpose=TerraformState `
    --only-show-errors | Out-Null
  Write-Host "  [+] RG created" -ForegroundColor Green
} else {
  Write-Host "  [i] RG already exists: $TfStateResourceGroup" -ForegroundColor Yellow
}

# Storage Account
$saExists = az storage account show --name $TfStateStorageAccount --resource-group $TfStateResourceGroup --query name -o tsv 2>$null
if (-not $saExists) {
  Write-Host "  Creating Storage Account: $TfStateStorageAccount ..." -ForegroundColor Gray
  az storage account create `
    --name $TfStateStorageAccount `
    --resource-group $TfStateResourceGroup `
    --location $AzureLocation `
    --sku Standard_LRS `
    --kind StorageV2 `
    --min-tls-version TLS1_2 `
    --allow-blob-public-access false `
    --only-show-errors | Out-Null
  Write-Host "  [+] Storage Account created" -ForegroundColor Green
} else {
  Write-Host "  [i] Storage Account already exists: $TfStateStorageAccount" -ForegroundColor Yellow
}

# Container
Write-Host "  Ensuring container '$TfStateContainer' exists ..." -ForegroundColor Gray
az storage container create `
  --name $TfStateContainer `
  --account-name $TfStateStorageAccount `
  --auth-mode login `
  --only-show-errors 2>$null | Out-Null
Write-Host "  [+] Container '$TfStateContainer' ready" -ForegroundColor Green

# Grant SPN access to TF state (Storage Blob Data Contributor)
Write-Host "  Granting SPN blob access to TF state ..." -ForegroundColor Gray
$saId = az storage account show --name $TfStateStorageAccount --resource-group $TfStateResourceGroup --query id -o tsv
az role assignment create `
  --assignee $spnAppId `
  --role "Storage Blob Data Contributor" `
  --scope $saId `
  --only-show-errors 2>$null | Out-Null
Write-Host "  [+] SPN granted Storage Blob Data Contributor on TF state" -ForegroundColor Green

Write-Host ""
Write-Host "[+] Service connections + TF state ready ✓" -ForegroundColor Green
Write-Host ""
