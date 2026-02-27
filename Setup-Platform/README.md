# Setup-Platform

One-time setup scripts to bootstrap the entire self-service platform.

Run these **once** from your local machine (or a bootstrap pipeline) to create the
two Azure DevOps projects, push repos, create service connections, configure
pipeline variables, and validate everything works end-to-end.

## Prerequisites

| Requirement | How to check |
|---|---|
| Azure CLI | `az --version` (>= 2.60) |
| Azure DevOps CLI extension | `az extension show -n azure-devops` or `az extension add -n azure-devops` |
| PowerShell 7+ | `pwsh --version` |
| Git | `git --version` |
| Owner role on target Azure subscription | `az role assignment list --assignee <you> --scope /subscriptions/<sub>` |
| Project Collection Admin in ADO org | Needed to create projects and service connections |

## Quick Start

```powershell
# 1. Edit the config file with your actual values
code .\config.ps1

# 2. Run the full bootstrap (creates everything)
.\01-Bootstrap-Platform.ps1

# 3. Test by triggering a provisioning run
.\99-Test-Trigger-Provision.ps1 -ProjectName "testai01" -TeamOwners "admin@contoso.com"
```

## Script Inventory

| Script | Purpose |
|---|---|
| `config.ps1` | Central config file — all org URLs, subscription IDs, naming conventions |
| `01-Bootstrap-Platform.ps1` | **Main script** — runs everything in order |
| `02-Create-ADO-Projects.ps1` | Creates ProjectTemplates + PlatformManagement ADO projects |
| `03-Push-Repos.ps1` | Pushes template and platform repos to ADO |
| `04-Create-Service-Connections.ps1` | Creates `sc-platform-owner` (Owner on sub) + TF state storage |
| `05-Create-Pipeline.ps1` | Creates the provisioning pipeline in PlatformManagement |
| `06-Set-Pipeline-Variables.ps1` | Sets variable groups (Jira secrets, TF state config) |
| `99-Test-Trigger-Provision.ps1` | Triggers the provisioning pipeline with test parameters |

## What Gets Created

```
Azure DevOps Org
├── ProjectTemplates (project)
│   └── AI-Landing-Zone (repo)          ← InfraAsCode + DevOps templates
│
└── PlatformManagement (project)        ← Admin-only
    ├── Platform (repo)                 ← Terraform + scripts + pipeline YAML
    ├── sc-platform-owner (SC)          ← Owner on subscription
    ├── provision-project (pipeline)    ← Triggered by Jira or manually
    └── Variable Groups
        ├── platform-config             ← TF state, org settings
        └── jira-secrets                ← Jira API token (linked to pipeline)
```
