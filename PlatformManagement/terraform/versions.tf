# =============================================================================
# Platform Management – Terraform
# Creates the foundational resources for a new AI project:
#   - Resource Group (with tags)
#   - Spoke VNet (peered to hub)
#   - RBAC role assignments
#   - TF state storage (if needed)
# =============================================================================

terraform {
  required_version = ">= 1.9, < 2.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.21"
    }
    azuread = {
      source  = "hashicorp/azuread"
      version = "~> 3.0"
    }
  }

  backend "azurerm" {}
}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

provider "azuread" {}
