# =============================================================================
# AI Landing Zone – Terraform (Simplified)
#
# Uses the Azure Verified Module for AI/ML Landing Zone.
# Designed for Platform Landing Zone integration (spoke VNet, peered to hub).
# =============================================================================

terraform {
  required_version = ">= 1.9, < 2.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.21"
    }
  }

  # Remote backend – values injected by pipeline via -backend-config
  backend "azurerm" {}
}

provider "azurerm" {
  features {
    resource_group {
      prevent_deletion_if_contains_resources = false
    }
    cognitive_account {
      purge_soft_delete_on_destroy = true
    }
  }
  subscription_id     = var.subscription_id
  storage_use_azuread = true
}
