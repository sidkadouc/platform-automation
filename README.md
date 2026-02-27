# AI Landing Zone - Self-Service Platform Automation

This folder contains the two Azure DevOps project structures needed to implement
the Jira-driven self-service workflow for AI application provisioning at Ingenico.

## Architecture Overview

```
┌──────────┐  webhook   ┌──────────────┐  trigger   ┌─────────────────────────────┐
│  Jira    │ ─────────► │  Logic App / │ ─────────► │  PlatformManagement         │
│  Ticket  │            │  Script      │            │  (ADO Project – Admin only) │
└──────────┘            └──────────────┘            └─────────────┬───────────────┘
                                                                  │
                        ┌─────────────────────────────────────────┤
                        │                                         │
                        ▼                                         ▼
              ┌───────────────────┐                 ┌───────────────────────┐
              │ Azure Resources   │                 │ New ADO Project       │
              │ • Resource Group  │                 │ • Code starter repo   │
              │ • VNet (spoke)    │                 │ • Infra repo (TF)     │
              │ • RBAC            │                 │ • Pipeline (YAML)     │
              │ • Policies/Tags   │                 │ • Service connections │
              └───────────────────┘                 └───────────────────────┘
                                                          │
                                                          │ references
                                                          ▼
                                                    ┌───────────────────────┐
                                                    │ ProjectTemplates      │
                                                    │ (Shared ADO Project)  │
                                                    │ • YAML templates      │
                                                    │ • Terraform modules   │
                                                    │ • Sample Dockerfile   │
                                                    └───────────────────────┘
```

## Two ADO Projects

| Project | Purpose | Access |
|---------|---------|--------|
| **ProjectTemplates** | Reusable YAML pipeline templates + Terraform modules for AI Landing Zones | All developers (read), Infra team (contribute) |
| **PlatformManagement** | Provisioning orchestrator – creates RG, VNet, RBAC, ADO projects, service connections | Admins / Infra team only |

## Service Connections

| Name | Scope | Role | Used by |
|------|-------|------|---------|
| `sc-platform-owner` | Subscription | **Owner** | PlatformManagement – for RBAC assignments, RG creation |
| `sc-<project>-contributor` | Resource Group | **Contributor** | Each team project – for deploying app resources |

## Workflow (Jira → Azure)

1. **Dev** creates Jira ticket with project name, team, environment, AI services needed
2. **Jira webhook** triggers PlatformManagement pipeline (or a Logic App calls the ADO REST API)
3. **PlatformManagement pipeline** runs:
   - Creates Entra ID (AAD) security groups
   - Creates Resource Group with tags
   - Deploys spoke VNet (peered to hub)
   - Assigns RBAC roles
   - Creates a new ADO project with repos from ProjectTemplates
   - Creates service connections scoped to the new RG
4. **Dev** gets the new ADO project URL back in Jira and starts building

## Quick Start

See each subfolder's README for detailed setup instructions.
