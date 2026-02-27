# ProjectTemplates - AI Landing Zone

Shared repository containing reusable YAML pipeline templates and Terraform modules
for deploying AI Landing Zones. Referenced by all team projects.

## Structure

```
ProjectTemplates/
├── DevOps/
│   ├── azure-pipeline.yaml           # Main pipeline (copied into each team project)
│   └── templates/
│       ├── terraform-init.yaml        # TF init + validate
│       ├── terraform-plan.yaml        # TF plan stage
│       └── terraform-apply.yaml       # TF apply stage
├── InfraAsCode/
│   ├── main.tf                        # AI Landing Zone resources
│   ├── variables.tf                   # Input variables
│   ├── outputs.tf                     # Outputs (endpoints, IDs)
│   ├── versions.tf                    # Provider versions
│   └── terraform.tfvars.example       # Example variable values
├── Sample/
│   └── Dockerfile                     # Starter container image
├── .gitignore
└── README.md
```

## How It's Used

Team projects reference these templates via cross-project resource references:

```yaml
# In the team project's pipeline:
resources:
  repositories:
    - repository: templates
      type: git
      name: ProjectTemplates/AI-Landing-Zone
      ref: main

steps:
  - template: DevOps/templates/terraform-plan.yaml@templates
```

## Terraform Module

The `InfraAsCode/` folder uses the official
[Azure Verified Module for AI/ML Landing Zone](https://registry.terraform.io/modules/Azure/avm-ptn-aiml-landing-zone/azurerm)
with sensible defaults for platform landing zone integration (spoke VNet, private endpoints, AI Foundry).

Variables are injected at pipeline runtime from the provisioning step.
