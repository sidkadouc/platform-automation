# PlatformManagement - Admin Provisioning Project

**Admin-only** Azure DevOps project that orchestrates the full self-service
provisioning workflow triggered by Jira tickets.

## What It Does

When a Jira ticket is created requesting a new AI project, this pipeline:

1. **Creates Entra ID (AAD) security groups** for the team
2. **Deploys Azure infrastructure** via Terraform (RG, VNet, RBAC, tags)
3. **Creates a new Azure DevOps project** with starter repos
4. **Creates service connections** scoped to the new Resource Group
5. **Updates the Jira ticket** with provisioned resource details

## Structure

```
PlatformManagement/
├── pipelines/
│   ├── provision-project.yaml          # Main orchestration pipeline
│   └── templates/
│       ├── create-aad-groups.yaml      # Create Entra ID groups
│       ├── deploy-infra.yaml           # Deploy RG + VNet + RBAC
│       └── create-ado-project.yaml     # Create ADO project + repos
├── terraform/
│   ├── main.tf                         # RG + VNet + RBAC + tags
│   ├── variables.tf
│   ├── outputs.tf
│   └── versions.tf
├── scripts/
│   ├── New-AdoProject.ps1              # Create ADO project + repos
│   ├── New-ServiceConnection.ps1       # Create ARM service connection
│   ├── New-AadGroups.ps1               # Create Entra ID groups
│   └── Update-JiraTicket.ps1           # Post results back to Jira
└── README.md
```

## Service Connection Required

This project needs a service connection with **Owner** role at subscription level:
- Name: `sc-platform-owner`
- Used for: RG creation, RBAC assignments, VNet peering

## Pipeline Parameters

The pipeline accepts parameters from Jira (or manual trigger):

| Parameter | Example | Description |
|-----------|---------|-------------|
| `project_name` | `payai01` | Short project identifier |
| `team_name` | `payments-ai` | Team display name |
| `environment` | `dev` | Target environment |
| `location` | `swedencentral` | Azure region |
| `vnet_address_space` | `192.168.2.0/23` | Spoke VNet CIDR |
| `deploy_ai_foundry` | `true` | Feature toggles |
| `jira_ticket_id` | `INFRA-1234` | Jira ticket to update |
| `team_owners` | `user1@ingenico.com` | Team owners (for RBAC) |
| `team_members` | `user2@ingenico.com` | Team members (for RBAC) |
