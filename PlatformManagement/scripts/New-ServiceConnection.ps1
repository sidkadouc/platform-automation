<#
.SYNOPSIS
    Creates an Azure Resource Manager service connection with Manual Workload Identity
    Federation (WIF) using the eid1 token format.

.DESCRIPTION
    Creates:
      1. Entra ID app registration + service principal
      2. ADO service connection (creationMode: Manual, no explicit issuer/subject)
      3. Reads back the SC to get ADO's auto-derived eid1 issuer/subject
      4. Creates a federated identity credential on the app reg matching those values
      5. Assigns Contributor on the project RG and Storage Blob Data Contributor on TF state storage

.NOTES
    This script must be called from an AzureCLI@2 task so that `az` is authenticated.
    The $env:AZURE_DEVOPS_EXT_PAT must contain the ADO System.AccessToken.
#>

[CmdletBinding()]
param(
  [Parameter(Mandatory)][string]$OrgUrl,
  [Parameter(Mandatory)][string]$ProjectName,
  [Parameter(Mandatory)][string]$SubscriptionId,
  [Parameter(Mandatory)][string]$ResourceGroupName,
  [Parameter(Mandatory)][string]$ServiceConnectionName,
  [Parameter(Mandatory)][string]$TenantId,
  [string]$SubscriptionName = '',
  [string]$TfStateStorageAccount = '',
  [string]$TfStateResourceGroup = ''
)

$ErrorActionPreference = 'Stop'

if (-not $OrgUrl.EndsWith('/')) { $OrgUrl += '/' }

$pat = $env:AZURE_DEVOPS_EXT_PAT
if (-not $pat) { throw "AZURE_DEVOPS_EXT_PAT environment variable is required." }

$headers = @{
  Authorization  = "Bearer $pat"
  'Content-Type' = 'application/json'
}

Write-Host "=== Creating Service Connection: $ServiceConnectionName ==="

# ── 0. Get project ID ──
$project = Invoke-RestMethod -Uri "${OrgUrl}_apis/projects/${ProjectName}?api-version=7.1" -Headers $headers
$projectId = $project.id
$subName = if ($SubscriptionName) { $SubscriptionName } else { $SubscriptionId }

# ── 0b. Check if SC already exists (includeFailed catches broken/ghost SCs) ──
$scListUrl = "${OrgUrl}${ProjectName}/_apis/serviceendpoint/endpoints?endpointNames=${ServiceConnectionName}&includeFailed=true&api-version=7.1"
$existingSc = (Invoke-RestMethod -Uri $scListUrl -Headers $headers).value
if ($existingSc -and $existingSc.Count -gt 0) {
  $sc = $existingSc[0]
  if ($sc.isReady) {
    Write-Host "[i] Service connection '$ServiceConnectionName' already exists and is ready (id: $($sc.id))"
    return
  } else {
    Write-Host "[!] Service connection exists but is NOT ready (state: $($sc.operationStatus.state)) — deleting and recreating"
    # Use org-level DELETE with projectIds — project-level DELETE fails on ghost SCs
    try {
      Invoke-RestMethod -Uri "${OrgUrl}_apis/serviceendpoint/endpoints/$($sc.id)?projectIds=${projectId}&api-version=7.1" -Method Delete -Headers $headers | Out-Null
      Write-Host "  [+] Deleted broken SC $($sc.id)"
    } catch {
      Write-Host "  [!] Could not delete via org-level API, trying project-level..."
      Invoke-RestMethod -Uri "${OrgUrl}${ProjectName}/_apis/serviceendpoint/endpoints/$($sc.id)?api-version=7.1" -Method Delete -Headers $headers | Out-Null
    }
    Start-Sleep -Seconds 2
  }
}

# ── 1. Create Entra ID App Registration ──
$appDisplayName = "spn-${ProjectName}-contributor"
Write-Host "  Creating app registration: $appDisplayName"

# Check if app already exists
$existingAppJson = az ad app list --display-name $appDisplayName --query "[0]" -o json --only-show-errors 2>$null
if ($LASTEXITCODE -eq 0 -and $existingAppJson -and ($existingAppJson -match '^\s*\{')) {
  try {
    $existingApp = $existingAppJson | ConvertFrom-Json
  } catch {
    $existingApp = $null
  }
} else {
  $existingApp = $null
}

if ($existingApp) {
  $appId = $existingApp.appId
  $appObjectId = $existingApp.id
  Write-Host "  [i] App registration already exists: appId=$appId"
} else {
  $appJson = az ad app create --display-name $appDisplayName -o json 2>&1
  if ($LASTEXITCODE -ne 0 -or -not $appJson -or ($appJson -join '') -notmatch '^\s*\{') {
    throw "az ad app create failed (exit code $LASTEXITCODE). Output: $appJson. Ensure the pipeline service principal has 'Application.ReadWrite.OwnedBy' MS Graph API permission."
  }
  try {
    $app = $appJson | ConvertFrom-Json
  } catch {
    throw "az ad app create returned invalid JSON: $appJson"
  }
  $appId = $app.appId
  $appObjectId = $app.id
  Write-Host "  [+] App registration created: appId=$appId"
}

# ── 2. Create Service Principal (if not exists) ──
$existingSpJson = az ad sp show --id $appId -o json --only-show-errors 2>$null
if ($LASTEXITCODE -eq 0 -and $existingSpJson -and ($existingSpJson -match '^\s*\{')) {
  try {
    $existingSp = $existingSpJson | ConvertFrom-Json
  } catch {
    $existingSp = $null
  }
} else {
  $existingSp = $null
}

if ($existingSp) {
  $spObjectId = $existingSp.id
  Write-Host "  [i] Service principal already exists: objectId=$spObjectId"
} else {
  # Retry with back-off — Entra ID needs time to propagate app ownership
  # after creation (required for Application.ReadWrite.OwnedBy permission)
  $spCreated = $false
  $maxRetries = 5
  for ($retry = 1; $retry -le $maxRetries; $retry++) {
    if ($retry -gt 1) {
      $waitSec = $retry * 5
      Write-Host "  [i] Waiting ${waitSec}s for Entra ID propagation (attempt $retry/$maxRetries)..." -ForegroundColor Yellow
      Start-Sleep -Seconds $waitSec
    }
    $spJson = az ad sp create --id $appId -o json 2>&1
    if ($LASTEXITCODE -eq 0 -and $spJson -and ($spJson -join '') -match '^\s*\{') {
      try {
        $sp = $spJson | ConvertFrom-Json
        $spCreated = $true
        break
      } catch {
        Write-Host "  [!] az ad sp create returned invalid JSON (attempt $retry)" -ForegroundColor Yellow
      }
    } else {
      Write-Host "  [!] az ad sp create attempt $retry failed: $($spJson -join ' ')" -ForegroundColor Yellow
    }
  }
  if (-not $spCreated) {
    throw "az ad sp create failed after $maxRetries attempts. Last output: $spJson. Ensure the pipeline service principal has 'Application.ReadWrite.OwnedBy' MS Graph API permission."
  }
  $spObjectId = $sp.id
  Write-Host "  [+] Service principal created: objectId=$spObjectId"
}

# ── 3. Create ADO Service Connection (Manual WIF, no explicit issuer/subject) ──
Write-Host "  Creating ADO service connection (Manual WIF)..."
$createUrl = "${OrgUrl}${ProjectName}/_apis/serviceendpoint/endpoints?api-version=7.1"
$scBody = @{
  name          = $ServiceConnectionName
  type          = "azurerm"
  url           = "https://management.azure.com/"
  description   = "Contributor on $ResourceGroupName (WIF Manual)"
  isShared      = $false
  owner         = "library"
  data          = @{
    subscriptionId   = $SubscriptionId
    subscriptionName = $subName
    environment      = "AzureCloud"
    scopeLevel       = "Subscription"
    creationMode     = "Manual"
  }
  authorization = @{
    scheme     = "WorkloadIdentityFederation"
    parameters = @{
      tenantid            = $TenantId
      serviceprincipalid  = $appId
    }
  }
  serviceEndpointProjectReferences = @(
    @{
      projectReference = @{
        id   = $projectId
        name = $ProjectName
      }
      name        = $ServiceConnectionName
      description = "Contributor on $ResourceGroupName"
    }
  )
} | ConvertTo-Json -Depth 10

$sc = Invoke-RestMethod -Uri $createUrl -Method Post -Headers $headers -Body $scBody
$scId = $sc.id
Write-Host "  [+] Service connection created: id=$scId"

# ── 4. Read back SC to get auto-derived eid1 issuer & subject ──
Start-Sleep -Seconds 3  # Give ADO a moment to compute WIF params
$scDetail = Invoke-RestMethod -Uri "${OrgUrl}${ProjectName}/_apis/serviceendpoint/endpoints/${scId}?api-version=7.1" -Headers $headers
$wifIssuer  = $scDetail.authorization.parameters.workloadIdentityFederationIssuer
$wifSubject = $scDetail.authorization.parameters.workloadIdentityFederationSubject

if (-not $wifIssuer -or -not $wifSubject) {
  Write-Host "  [!] WARNING: Could not retrieve WIF issuer/subject from SC. Retrying..."
  Start-Sleep -Seconds 5
  $scDetail = Invoke-RestMethod -Uri "${OrgUrl}${ProjectName}/_apis/serviceendpoint/endpoints/${scId}?api-version=7.1" -Headers $headers
  $wifIssuer  = $scDetail.authorization.parameters.workloadIdentityFederationIssuer
  $wifSubject = $scDetail.authorization.parameters.workloadIdentityFederationSubject
}

Write-Host "  WIF issuer:  $wifIssuer"
Write-Host "  WIF subject: $wifSubject"

if (-not $wifIssuer -or -not $wifSubject) {
  throw "Failed to retrieve WIF issuer/subject from the service connection. Cannot create federated credential."
}

# ── 5. Create Federated Identity Credential on App Registration ──
$credName = "ado-${ProjectName}-wif"
Write-Host "  Creating federated identity credential: $credName"

# Remove existing credential with same name (if any)
$existingCreds = az ad app federated-credential list --id $appObjectId -o json 2>$null | ConvertFrom-Json
$existingCred = $existingCreds | Where-Object { $_.name -eq $credName }
if ($existingCred) {
  Write-Host "  [i] Removing existing federated credential..."
  az ad app federated-credential delete --id $appObjectId --federated-credential-id $existingCred.id 2>&1 | Out-Null
}

$credParams = @{
  name        = $credName
  issuer      = $wifIssuer
  subject     = $wifSubject
  audiences   = @("api://AzureADTokenExchange")
  description = "ADO WIF for $ServiceConnectionName"
} | ConvertTo-Json -Depth 3

# Write JSON to temp file to avoid PowerShell→az CLI escaping issues
$credFile = [System.IO.Path]::GetTempFileName()
$credParams | Set-Content -Path $credFile -Encoding utf8
try {
  az ad app federated-credential create --id $appObjectId --parameters "@$credFile" --only-show-errors
  if ($LASTEXITCODE -ne 0) {
    throw "az ad app federated-credential create failed with exit code $LASTEXITCODE"
  }
} finally {
  Remove-Item $credFile -Force -ErrorAction SilentlyContinue
}

# Verify the credential was actually created (retry for Entra ID propagation)
$createdCred = $null
for ($vAttempt = 1; $vAttempt -le 5; $vAttempt++) {
  if ($vAttempt -gt 1) {
    $vWait = $vAttempt * 5
    Write-Host "  [i] Waiting ${vWait}s for federated credential propagation (attempt $vAttempt/5)..." -ForegroundColor Yellow
    Start-Sleep -Seconds $vWait
  }
  $verifyCredsJson = az ad app federated-credential list --id $appObjectId -o json --only-show-errors 2>$null
  if ($LASTEXITCODE -eq 0 -and $verifyCredsJson) {
    try {
      $verifyCreds = $verifyCredsJson | ConvertFrom-Json
      $createdCred = $verifyCreds | Where-Object { $_.name -eq $credName }
    } catch { $createdCred = $null }
  }
  if ($createdCred) { break }
}
if (-not $createdCred) {
  throw "Federated identity credential '$credName' was not found after creation. Check Entra ID permissions."
}
Write-Host "  [+] Federated identity credential created and verified"

# ── 6. Assign RBAC Roles ──
Write-Host "  Assigning RBAC roles..."

# Contributor on the project resource group
az role assignment create `
  --assignee-object-id $spObjectId `
  --assignee-principal-type ServicePrincipal `
  --role "Contributor" `
  --scope "/subscriptions/$SubscriptionId/resourceGroups/$ResourceGroupName" `
  --only-show-errors | Out-Null
Write-Host "  [+] Contributor on $ResourceGroupName"

# Storage Blob Data Contributor on TF state storage (if specified)
if ($TfStateStorageAccount -and $TfStateResourceGroup) {
  $storageScope = "/subscriptions/$SubscriptionId/resourceGroups/$TfStateResourceGroup/providers/Microsoft.Storage/storageAccounts/$TfStateStorageAccount"
  az role assignment create `
    --assignee-object-id $spObjectId `
    --assignee-principal-type ServicePrincipal `
    --role "Storage Blob Data Contributor" `
    --scope $storageScope `
    --only-show-errors | Out-Null
  Write-Host "  [+] Storage Blob Data Contributor on $TfStateStorageAccount"
}

# ── 7. Verify SC is ready (retry up to 30s) ──
$scReady = $false
for ($attempt = 1; $attempt -le 6; $attempt++) {
  Start-Sleep -Seconds 5
  $scFinal = Invoke-RestMethod -Uri "${OrgUrl}${ProjectName}/_apis/serviceendpoint/endpoints/${scId}?api-version=7.1" -Headers $headers
  if ($scFinal.isReady) {
    $scReady = $true
    break
  }
  Write-Host "  [i] SC not ready yet (attempt $attempt/6)..."
}

if (-not $scReady) {
  $opState = $scFinal.operationStatus.state
  $opMsg   = $scFinal.operationStatus.statusMessage
  throw "Service connection is NOT ready after 30s. State: $opState, Message: $opMsg"
}

Write-Host "  [+] SC isReady: True"
Write-Host "=== Service connection '$ServiceConnectionName' created successfully ==="
