<#
.SYNOPSIS
    Central configuration for platform bootstrap scripts.

.DESCRIPTION
    Copy this file to  config.local.ps1  and fill in your actual values.
    All other scripts source  config.local.ps1  at runtime.

        Copy-Item config.ps1.template config.local.ps1

    NEVER commit config.local.ps1 — it is git-ignored.
#>

# =============================================================================
# AZURE DEVOPS
# =============================================================================

# Your Azure DevOps organization URL (with trailing slash)
$script:AdoOrgUrl          = "https://dev.azure.com/<YOUR_ORG>/"

# PAT with Full Access (or: Project Collection Admin + Code Read/Write + Build Read/Execute)
# Alternatively set the env var AZURE_DEVOPS_EXT_PAT before running
# $env:AZURE_DEVOPS_EXT_PAT = "your-pat-here"

# Names for the two ADO projects
$script:TemplatesProjectName   = "<YOUR_TEMPLATES_PROJECT>"
$script:PlatformProjectName    = "<YOUR_PLATFORM_PROJECT>"

# Repo names
$script:TemplatesRepoName      = "<YOUR_TEMPLATES_REPO>"
$script:PlatformRepoName       = "<YOUR_PLATFORM_REPO>"

# =============================================================================
# AZURE SUBSCRIPTION
# =============================================================================

# Subscription where the platform Owner SC will be created
$script:AzureSubscriptionId    = "<YOUR_SUBSCRIPTION_ID>"
$script:AzureSubscriptionName  = "<YOUR_SUBSCRIPTION_NAME>"
$script:AzureTenantId          = "<YOUR_TENANT_ID>"

# Region for TF state storage and default deployments
$script:AzureLocation          = "swedencentral"

# =============================================================================
# TERRAFORM STATE BACKEND
# =============================================================================

# Dedicated RG + storage account for Terraform state (created by bootstrap)
$script:TfStateResourceGroup      = "rg-platform-tfstate"
$script:TfStateStorageAccount     = "<GLOBALLY_UNIQUE_STORAGE_ACCOUNT>"
$script:TfStateContainer          = "tfstate"

# =============================================================================
# HUB / PLATFORM LANDING ZONE
# =============================================================================

# Hub VNet resource ID (for spoke peering). Leave empty if no hub yet.
$script:HubVnetResourceId         = ""
# e.g. "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Network/virtualNetworks/<vnet>"

# Hub firewall private IP (for forced tunneling UDR)
$script:HubFirewallPrivateIp      = "10.0.0.4"

# =============================================================================
# JIRA INTEGRATION (optional — set empty strings to skip)
# =============================================================================

$script:JiraBaseUrl        = ""          # e.g. "https://mycompany.atlassian.net"
$script:JiraUserEmail      = ""          # e.g. "platform-bot@company.com"
# The API token is stored in a variable group as a secret (set interactively during bootstrap)
# $script:JiraApiToken     = ""          # Do NOT hardcode — prompted during 06-Set-Pipeline-Variables.ps1

# =============================================================================
# SERVICE CONNECTION
# =============================================================================

# Name of the Owner-level service connection in PlatformManagement
$script:PlatformServiceConnectionName = "sc-platform-owner"

# =============================================================================
# LOCAL PATHS (auto-resolved — no need to change)
# =============================================================================

$script:RepoRoot               = (Resolve-Path "$PSScriptRoot/..").Path
$script:TemplatesLocalPath     = Join-Path $RepoRoot "ProjectTemplates"
$script:PlatformLocalPath      = Join-Path $RepoRoot "PlatformManagement"
